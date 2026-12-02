#!/usr/bin/env python3
"""
JobFinder backend: fetch jobs per city, rewrite NEW ones with DeepSeek, write static JSON.

Outputs
  public/data/{city-slug}.json   list of jobs for that city
  public/data/cities.json        list of cities that currently have jobs

Environment variables
  JOB_PROVIDER      one or more of "jooble", "jsearch", "ats", comma separated (default "jooble")
  JOOBLE_API_KEY    required when JOB_PROVIDER=jooble
  RAPIDAPI_KEY      required when JOB_PROVIDER=jsearch
  LLM_API_KEY       key for any OpenAI-compatible AI service (falls back to DEEPSEEK_API_KEY).
                    Leave empty to use only the free built-in rule-based rewrite.
  LLM_BASE_URL      default https://api.deepseek.com
  LLM_MODEL         default deepseek-chat
  MAX_NEW_PER_CITY  optional, max jobs to AI-rewrite per city per run (default 15)
"""
from __future__ import annotations

import hashlib
import html
import json
import logging
import os
import random
import re
import sys
import time
from concurrent.futures import ThreadPoolExecutor
from datetime import date, datetime, timedelta, timezone
from pathlib import Path

import requests
from openai import OpenAI

# ─────────────────────────────────────────────────────────────
# EDIT ME: target countries and their cities.
# Format: "Country name": {"code": "XX", "cities": ["City, Region", ...]}
# City strings are sent to the job API as the location query AND shown in the app,
# so make them unambiguous (e.g. "Sydney, Australia").
# ─────────────────────────────────────────────────────────────
COUNTRIES = {
    "United States": {"code": "US", "cities": [
        "New York, NY", "Los Angeles, CA", "Chicago, IL", "Houston, TX",
        "San Francisco, CA", "Seattle, WA", "Austin, TX", "Boston, MA",
    ]},
    "United Kingdom": {"code": "GB", "cities": [
        "London, UK", "Manchester, UK", "Birmingham, UK", "Edinburgh, UK",
    ]},
    "Canada": {"code": "CA", "cities": [
        "Toronto, Canada", "Vancouver, Canada", "Montreal, Canada", "Calgary, Canada",
    ]},
    "Australia": {"code": "AU", "cities": [
        "Sydney, Australia", "Melbourne, Australia", "Brisbane, Australia", "Perth, Australia",
    ]},
    "United Arab Emirates": {"code": "AE", "cities": [
        "Dubai, UAE", "Abu Dhabi, UAE", "Sharjah, UAE",
    ]},
    "Singapore": {"code": "SG", "cities": [
        "Singapore",
    ]},
}

# Flat list + lookup used by the pipeline (do not edit)
CITIES = [c for info in COUNTRIES.values() for c in info["cities"]]
COUNTRY_OF = {c: (name, info["code"]) for name, info in COUNTRIES.items() for c in info["cities"]}

# Search keywords. [""] = no keyword (all jobs). Add e.g. ["developer", "nurse"]
# to run one request per keyword per city (more API calls).
SEARCH_KEYWORDS = [""]

# Direct-to-employer sources (provider "ats"): public job boards of companies that use
# Greenhouse, Lever or Ashby. Apply links go straight to the employer's own application page.
# The board list lives in backend/ats_boards.json: {"greenhouse": [slug, ...], "lever": [...], "ashby": [...]}.
ATS_BOARDS_FILE = Path(__file__).resolve().parent / "ats_boards.json"
ATS_CACHE_FILE = Path(__file__).resolve().parent / "ats_cache.json"   # remembers dead/empty boards
ATS_WORKERS = int(os.getenv("ATS_WORKERS", "12"))                     # parallel requests
ATS_TIME_BUDGET = int(os.getenv("ATS_TIME_BUDGET", "1500"))           # seconds per run for the board scan
ATS_DEAD_DAYS = 30    # skip boards that returned 404 for this many days
ATS_EMPTY_DAYS = 7    # skip boards with no open jobs for this many days
MAX_NEW_NO_AI = int(os.getenv("MAX_NEW_NO_AI", "60"))  # per-city cap when AI is off (rewrite is free)

MAX_AGE_DAYS = 14
MAX_JOBS_PER_CITY = 200
MAX_NEW_PER_CITY = int(os.getenv("MAX_NEW_PER_CITY", "15"))
# One or more sources, comma separated: "jooble", "jsearch", "ats"  (e.g. JOB_PROVIDER=jooble,ats)
PROVIDERS = [x.strip() for x in os.getenv("JOB_PROVIDER", "jooble").lower().split(",") if x.strip()]
ALLOWED_TYPES = ["Full-time", "Part-time", "Contract", "Internship", "Temporary", "Other"]

DATA_DIR = Path(__file__).resolve().parent.parent / "public" / "data"
NOW = datetime.now(timezone.utc)

logging.basicConfig(level=logging.INFO, format="%(asctime)s %(levelname)s %(message)s")
log = logging.getLogger("jobs")


# ───────────────────────── helpers ─────────────────────────
def slugify(text: str) -> str:
    return re.sub(r"[^a-z0-9]+", "-", text.lower()).strip("-")


def strip_html(text: str | None) -> str:
    text = re.sub(r"<[^>]+>", " ", text or "")
    return re.sub(r"\s+", " ", html.unescape(text)).strip()


def parse_dt(value: str | None) -> datetime | None:
    if not value:
        return None
    try:
        dt = datetime.fromisoformat(value.replace("Z", "+00:00"))
    except ValueError:
        return None
    return dt.replace(tzinfo=timezone.utc) if dt.tzinfo is None else dt.astimezone(timezone.utc)


def iso(dt: datetime) -> str:
    return dt.astimezone(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")


def load_json(path: Path, default):
    try:
        return json.loads(path.read_text(encoding="utf-8"))
    except (FileNotFoundError, json.JSONDecodeError):
        return default


def write_json(path: Path, data) -> None:
    path.write_text(json.dumps(data, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")


def stable_id(prefix: str, raw_id, fallback_text: str) -> str:
    if raw_id not in (None, ""):
        return f"{prefix}-{raw_id}"
    return f"{prefix}-{hashlib.sha1(fallback_text.encode()).hexdigest()[:16]}"


# ───────────────────── job providers ───────────────────────
def fetch_jooble(city: str, keywords: str) -> list[dict]:
    key = os.environ["JOOBLE_API_KEY"]
    payload = {"location": city, "page": "1"}
    if keywords:
        payload["keywords"] = keywords
    resp = requests.post(f"https://jooble.org/api/{key}", json=payload, timeout=30)
    resp.raise_for_status()
    out = []
    for j in resp.json().get("jobs", []):
        link = j.get("link")
        if not link:
            continue
        out.append({
            "id": stable_id("jooble", j.get("id"), link),
            "title": strip_html(j.get("title")),
            "company": strip_html(j.get("company")) or "Confidential",
            "description": strip_html(j.get("snippet")),
            "type_hint": strip_html(j.get("type")),
            "apply_url": link,
            "posted_at": parse_dt(j.get("updated")) or NOW,
        })
    return out


def fetch_jsearch(city: str, keywords: str) -> list[dict]:
    resp = requests.get(
        "https://jsearch.p.rapidapi.com/search",
        headers={
            "X-RapidAPI-Key": os.environ["RAPIDAPI_KEY"],
            "X-RapidAPI-Host": "jsearch.p.rapidapi.com",
        },
        params={
            "query": f"{keywords or 'jobs'} in {city}",
            "page": "1",
            "num_pages": "1",
            "date_posted": "week",
        },
        timeout=30,
    )
    resp.raise_for_status()
    out = []
    for j in resp.json().get("data", []):
        link = j.get("job_apply_link")
        for option in j.get("apply_options") or []:      # prefer a direct employer link
            if option.get("is_direct") and option.get("apply_link"):
                link = option["apply_link"]
                break
        if not link:
            continue
        out.append({
            "id": stable_id("jsearch", j.get("job_id"), link),
            "title": strip_html(j.get("job_title")),
            "company": strip_html(j.get("employer_name")) or "Confidential",
            "description": strip_html(j.get("job_description")),
            "type_hint": strip_html(j.get("job_employment_type")),
            "apply_url": link,
            "posted_at": parse_dt(j.get("job_posted_at_datetime_utc")) or NOW,
        })
    return out


def clean_html(text: str | None) -> str:
    """For feeds that return HTML-escaped markup (e.g. Greenhouse)."""
    return strip_html(html.unescape(text or ""))


_SESSION = None


def http_get(url: str, **kwargs):
    global _SESSION
    if _SESSION is None:
        _SESSION = requests.Session()
        adapter = requests.adapters.HTTPAdapter(pool_connections=32, pool_maxsize=32)
        _SESSION.mount("https://", adapter)
    kwargs.setdefault("timeout", 15)
    return _SESSION.get(url, **kwargs)


def pretty_company(slug: str) -> str:
    return re.sub(r"[-_.]+", " ", slug).strip().title()


def scan_board(system: str, slug: str, needles: set[str]) -> tuple[str, list[dict]]:
    """Check one company board. Returns (status, matching jobs); status: ok | empty | dead | error."""
    try:
        if system == "greenhouse":
            r = http_get(f"https://boards-api.greenhouse.io/v1/boards/{slug}/jobs")
        elif system == "lever":
            r = http_get(f"https://api.lever.co/v0/postings/{slug}", params={"mode": "json"})
        else:
            r = http_get(f"https://api.ashbyhq.com/posting-api/job-board/{slug}")
        if r.status_code == 404:
            return "dead", []
        if r.status_code == 429:
            time.sleep(5)
            return "error", []
        r.raise_for_status()
        data = r.json()
    except Exception:
        return "error", []

    def wanted(location: str) -> bool:
        loc = location.lower()
        return any(n in loc for n in needles)

    items = data.get("jobs", []) if isinstance(data, dict) else data
    if not items:
        return "empty", []
    out: list[dict] = []
    try:
        for j in items:
            if system == "greenhouse":
                loc = (j.get("location") or {}).get("name", "")
                if not wanted(loc) or not j.get("absolute_url"):
                    continue
                out.append({
                    "id": f"gh-{slug}-{j['id']}",
                    "title": clean_html(j.get("title")),
                    "company": clean_html(j.get("company_name")) or pretty_company(slug),
                    "location": loc,
                    "description": "",  # fetched later, only for jobs we actually process
                    "type_hint": "",
                    "apply_url": j["absolute_url"],
                    "posted_at": parse_dt(j.get("updated_at")) or NOW,
                    "detail": ("greenhouse", slug, j["id"]),
                })
            elif system == "lever":
                cats = j.get("categories") or {}
                loc = " ".join([cats.get("location") or ""] + list(cats.get("allLocations") or []))
                link = j.get("hostedUrl") or j.get("applyUrl")
                if not wanted(loc) or not link:
                    continue
                created = j.get("createdAt")
                out.append({
                    "id": f"lever-{slug}-{j['id']}",
                    "title": clean_html(j.get("text")),
                    "company": pretty_company(slug),
                    "location": loc,
                    "description": clean_html(j.get("descriptionPlain")),
                    "type_hint": cats.get("commitment") or "",
                    "apply_url": link,
                    "posted_at": datetime.fromtimestamp(created / 1000, tz=timezone.utc) if created else NOW,
                })
            else:  # ashby
                loc = " ".join([j.get("location") or ""] + [x.get("location", "") for x in (j.get("secondaryLocations") or []) if isinstance(x, dict)])
                link = j.get("jobUrl") or j.get("applyUrl")
                if j.get("isListed") is False or not wanted(loc) or not link:
                    continue
                out.append({
                    "id": f"ashby-{slug}-{j['id']}",
                    "title": clean_html(j.get("title")),
                    "company": pretty_company(slug),
                    "location": loc,
                    "description": clean_html(j.get("descriptionPlain")),
                    "type_hint": j.get("employmentType") or "",
                    "apply_url": link,
                    "posted_at": parse_dt(j.get("publishedAt")) or NOW,
                })
    except Exception as exc:
        log.warning("Could not parse board %s/%s: %s", system, slug, exc)
        return "error", []
    return "ok", out


_ATS_CACHE: list[dict] | None = None


def load_ats_jobs() -> list[dict]:
    """Scan all company boards once per run (parallel), keeping only jobs in our target cities."""
    global _ATS_CACHE
    if _ATS_CACHE is not None:
        return _ATS_CACHE
    boards = load_json(ATS_BOARDS_FILE, {})
    cache = load_json(ATS_CACHE_FILE, {})
    needles = {c.split(",")[0].strip().lower() for c in CITIES}
    today = NOW.date()

    todo = []
    for system in ("greenhouse", "lever", "ashby"):
        for slug in boards.get(system, []):
            entry = cache.get(f"{system}:{slug}")
            if entry:
                try:
                    age = (today - date.fromisoformat(entry["d"])).days
                except (ValueError, KeyError):
                    age = 10**6
                if age < (ATS_DEAD_DAYS if entry.get("s") == "dead" else ATS_EMPTY_DAYS):
                    continue
            todo.append((system, slug))
    random.shuffle(todo)  # if the time budget runs out, different boards get skipped each run
    log.info("ATS: scanning %d boards (%d skipped by cache)", len(todo), sum(len(v) for v in boards.values()) - len(todo))

    deadline = time.monotonic() + ATS_TIME_BUDGET
    jobs: list[dict] = []
    counts = {"ok": 0, "empty": 0, "dead": 0, "error": 0, "skipped": 0}

    def work(item):
        if time.monotonic() > deadline:
            return None
        return scan_board(item[0], item[1], needles)

    with ThreadPoolExecutor(max_workers=ATS_WORKERS) as pool:
        for item, result in zip(todo, pool.map(work, todo)):
            key = f"{item[0]}:{item[1]}"
            if result is None:
                counts["skipped"] += 1
                continue
            status, found = result
            counts[status] += 1
            if status in ("dead", "empty"):
                cache[key] = {"s": status, "d": today.isoformat()}
            elif status == "ok":
                cache.pop(key, None)
                jobs.extend(found)

    ATS_CACHE_FILE.write_text(json.dumps(cache, separators=(",", ":"), sort_keys=True), encoding="utf-8")
    log.info("ATS scan done: %s, %d jobs in target cities", counts, len(jobs))
    _ATS_CACHE = jobs
    return jobs


def fetch_ats(city: str) -> list[dict]:
    needle = city.split(",")[0].strip().lower()
    return [dict(j) for j in load_ats_jobs() if needle and needle in j["location"].lower()]


def hydrate(raw: dict) -> None:
    """Fetch the full description for jobs whose board listing only had the basics."""
    detail = raw.get("detail")
    if not detail or raw.get("description"):
        return
    system, slug, job_id = detail
    if system == "greenhouse":
        try:
            r = http_get(f"https://boards-api.greenhouse.io/v1/boards/{slug}/jobs/{job_id}")
            if r.status_code == 200:
                raw["description"] = clean_html(r.json().get("content"))
        except Exception as exc:
            log.warning("Could not load details for %s: %s", raw["id"], exc)


def fetch_city(city: str) -> list[dict]:
    jobs: dict[str, dict] = {}
    for provider in PROVIDERS:
        if provider == "ats":
            for j in fetch_ats(city):
                jobs.setdefault(j["id"], j)
            continue
        fetcher = fetch_jsearch if provider == "jsearch" else fetch_jooble
        for kw in SEARCH_KEYWORDS:
            try:
                for j in fetcher(city, kw):
                    jobs.setdefault(j["id"], j)
            except Exception as exc:  # keep going with other keywords/providers
                log.warning("Fetch failed for %s / %s / %r: %s", provider, city, kw, exc)
            time.sleep(0.5)
    return list(jobs.values())


# ───────────────────── AI rewriting ────────────────────────
SYSTEM_PROMPT = f"""You are an editor for a job-listing app. Rewrite the job posting
professionally, neutrally and concisely. NEVER invent facts (salary, benefits, location,
skills) that are not supported by the source text.
Reply with ONE JSON object and nothing else, with exactly these keys:
{{
  "title": "clean job title, no company name, no emojis, no ALL CAPS",
  "job_type": one of {json.dumps(ALLOWED_TYPES)},
  "summary": "exactly 2 short sentences describing the role",
  "requirements": ["3 to 5 short bullet strings, no bullet symbols"]
}}"""


LLM_API_KEY = os.getenv("LLM_API_KEY") or os.getenv("DEEPSEEK_API_KEY") or ""
LLM_BASE_URL = os.getenv("LLM_BASE_URL") or "https://api.deepseek.com"
LLM_MODEL = os.getenv("LLM_MODEL") or "deepseek-chat"
AI_DISABLED = not LLM_API_KEY  # flips to True if the AI service rejects us (no balance, bad key)


def make_client() -> OpenAI | None:
    if not LLM_API_KEY:
        log.warning("No LLM_API_KEY set: using the free rule-based rewrite only.")
        return None
    return OpenAI(api_key=LLM_API_KEY, base_url=LLM_BASE_URL)


def extract_json(text: str) -> dict:
    """Parse JSON even if the model wraps it in text or code fences."""
    match = re.search(r"\{.*\}", text, re.S)
    return json.loads(match.group(0) if match else text)


def guess_type(hint: str, title: str, description: str) -> str:
    blob = f"{hint} {title} {description[:300]}".lower()
    if "intern" in blob:
        return "Internship"
    if "part-time" in blob or "part time" in blob or "parttime" in blob:
        return "Part-time"
    if "contract" in blob or "freelance" in blob:
        return "Contract"
    if "temporary" in blob or "temp " in blob or "seasonal" in blob:
        return "Temporary"
    if "full-time" in blob or "full time" in blob or "fulltime" in blob:
        return "Full-time"
    return "Other"


def shorten(text: str, limit: int) -> str:
    """Cut at a word boundary and add an ellipsis instead of chopping mid-word."""
    text = text.strip()
    if len(text) <= limit:
        return text.rstrip(" .") if text.endswith(" .") else text
    return text[:limit].rsplit(" ", 1)[0].rstrip(" ,;:.-") + "…"


def fallback_rewrite(raw: dict, city: str) -> dict:
    """Free, no-AI rewrite: clean text, 2-sentence summary, requirement-like sentences."""
    sentences = [x.strip() for x in re.split(r"(?<=[.!?])\s+", raw["description"]) if len(x.strip()) > 20]
    summary = shorten(" ".join(sentences[:2]), 300)
    if not summary:
        summary = f"{raw['title']} position at {raw['company']} in {city}. See the employer's site for full details."
    keywords = re.compile(r"\b(experience|years|degree|skills?|knowledge|ability|proficien\w*|required|must|certif\w*|bachelor|licen[sc]e)\b", re.I)
    reqs = [shorten(x, 140) for x in sentences if keywords.search(x)][:5]
    for x in sentences[2:]:
        if len(reqs) >= 3:
            break
        if shorten(x, 140) not in reqs:
            reqs.append(shorten(x, 140))
    if not reqs:
        reqs = ["See the full job details on the employer's official site"]
    title = raw["title"].title() if raw["title"].isupper() else raw["title"]
    return {
        "id": raw["id"],
        "title": title,
        "company": raw["company"],
        "city": city,
        "job_type": guess_type(raw["type_hint"], raw["title"], raw["description"]),
        "summary": summary,
        "requirements": reqs,
        "apply_url": raw["apply_url"],
        "posted_at": iso(raw["posted_at"]),
    }


def rewrite(client: OpenAI | None, raw: dict, city: str) -> dict | None:
    global AI_DISABLED
    if AI_DISABLED or client is None:
        return fallback_rewrite(raw, city)
    user_msg = (
        f"Job title: {raw['title']}\nCompany: {raw['company']}\nLocation: {city}\n"
        f"Employment type hint: {raw['type_hint'] or 'unknown'}\n"
        f"Description: {raw['description'][:4000]}"
    )
    for attempt in range(3):
        try:
            resp = client.chat.completions.create(
                model=LLM_MODEL,
                messages=[{"role": "system", "content": SYSTEM_PROMPT},
                          {"role": "user", "content": user_msg}],
                temperature=0.3,
                max_tokens=600,
            )
            data = extract_json(resp.choices[0].message.content)
            reqs = [str(r).strip().lstrip("-•* ").strip() for r in data.get("requirements", []) if str(r).strip()]
            summary = str(data.get("summary", "")).strip()
            title = str(data.get("title", "")).strip() or raw["title"]
            job_type = data.get("job_type") if data.get("job_type") in ALLOWED_TYPES else "Other"
            if len(reqs) < 3 or not summary:
                raise ValueError("incomplete AI output")
            return {
                "id": raw["id"],
                "title": title,
                "company": raw["company"],
                "city": city,
                "job_type": job_type,
                "summary": summary,
                "requirements": reqs[:5],
                "apply_url": raw["apply_url"],  # never modified
                "posted_at": iso(raw["posted_at"]),
            }
        except Exception as exc:
            if getattr(exc, "status_code", None) in (401, 402, 403):
                log.error("AI service rejected the request (%s). Using the free rewrite for the rest of this run.", exc)
                AI_DISABLED = True
                break
            log.warning("Rewrite attempt %d failed for %s: %s", attempt + 1, raw["id"], exc)
            time.sleep(4 * (attempt + 1))  # also helps with free-tier rate limits
    return fallback_rewrite(raw, city)


# ───────────────────────── pipeline ────────────────────────
def is_fresh(job: dict) -> bool:
    dt = parse_dt(job.get("posted_at"))
    return bool(dt) and dt >= NOW - timedelta(days=MAX_AGE_DAYS) and not str(job.get("id", "")).startswith("sample-")


def process_city(city: str, client: OpenAI | None) -> tuple[list[dict], bool]:
    path = DATA_DIR / f"{slugify(city)}.json"
    stored = load_json(path, [])
    existing = [j for j in stored if is_fresh(j)]          # 14-day cleanup
    changed = len(existing) != len(stored)
    known = {j["id"] for j in existing}                    # dedup against saved JSON

    candidates = [j for j in fetch_city(city) if j["id"] not in known and j["posted_at"] >= NOW - timedelta(days=MAX_AGE_DAYS)]
    candidates.sort(key=lambda j: j["posted_at"], reverse=True)
    log.info("%s: %d existing, %d new candidates", city, len(existing), len(candidates))

    added = []
    limit = MAX_NEW_NO_AI if (AI_DISABLED or client is None) else MAX_NEW_PER_CITY
    for raw in candidates[:limit]:                          # only NEW ids are processed
        hydrate(raw)
        job = rewrite(client, raw, city)
        if job:
            added.append(job)

    merged = sorted(existing + added, key=lambda j: j["posted_at"], reverse=True)[:MAX_JOBS_PER_CITY]
    if added or changed or not path.exists():
        write_json(path, merged)
        changed = True
    return merged, changed


def main() -> int:
    DATA_DIR.mkdir(parents=True, exist_ok=True)
    client = make_client()
    old_cities = {c["slug"]: c for c in load_json(DATA_DIR / "cities.json", [])}
    cities_out = []

    for city in CITIES:
        slug = slugify(city)
        try:
            jobs, changed = process_city(city, client)
        except Exception as exc:
            log.error("City %s failed: %s", city, exc)
            jobs = load_json(DATA_DIR / f"{slug}.json", [])
            changed = False
        if not jobs:
            continue
        updated_at = iso(NOW) if changed else old_cities.get(slug, {}).get("updated_at", iso(NOW))
        country, code = COUNTRY_OF[city]
        cities_out.append({
            "name": city, "slug": slug, "country": country, "country_code": code,
            "count": len(jobs), "updated_at": updated_at,
        })

    write_json(DATA_DIR / "cities.json", cities_out)

    # remove JSON files of cities no longer in CITIES
    valid = {slugify(c) for c in CITIES}
    for p in DATA_DIR.glob("*.json"):
        if p.name != "cities.json" and p.stem not in valid:
            p.unlink()
            log.info("Removed stale file %s", p.name)

    log.info("Done: %d cities written", len(cities_out))
    return 0


if __name__ == "__main__":
    sys.exit(main())
