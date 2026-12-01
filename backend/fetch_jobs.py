#!/usr/bin/env python3
"""
JobFinder backend: fetch jobs per city, rewrite NEW ones with DeepSeek, write static JSON.

Outputs
  public/data/{city-slug}.json   list of jobs for that city
  public/data/cities.json        list of cities that currently have jobs

Environment variables
  JOB_PROVIDER      "jooble" (default) or "jsearch"
  JOOBLE_API_KEY    required when JOB_PROVIDER=jooble
  RAPIDAPI_KEY      required when JOB_PROVIDER=jsearch
  DEEPSEEK_API_KEY  required
  MAX_NEW_PER_CITY  optional, max jobs to AI-rewrite per city per run (default 15)
"""
from __future__ import annotations

import hashlib
import html
import json
import logging
import os
import re
import sys
import time
from datetime import datetime, timedelta, timezone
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

MAX_AGE_DAYS = 14
MAX_JOBS_PER_CITY = 200
MAX_NEW_PER_CITY = int(os.getenv("MAX_NEW_PER_CITY", "15"))
PROVIDER = os.getenv("JOB_PROVIDER", "jooble").lower()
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


def fetch_city(city: str) -> list[dict]:
    fetcher = fetch_jsearch if PROVIDER == "jsearch" else fetch_jooble
    jobs: dict[str, dict] = {}
    for kw in SEARCH_KEYWORDS:
        try:
            for j in fetcher(city, kw):
                jobs.setdefault(j["id"], j)
        except Exception as exc:  # keep going with other keywords
            log.warning("Fetch failed for %s / %r: %s", city, kw, exc)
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


def make_client() -> OpenAI:
    return OpenAI(api_key=os.environ["DEEPSEEK_API_KEY"], base_url="https://api.deepseek.com")


def rewrite(client: OpenAI, raw: dict, city: str) -> dict | None:
    user_msg = (
        f"Job title: {raw['title']}\nCompany: {raw['company']}\nLocation: {city}\n"
        f"Employment type hint: {raw['type_hint'] or 'unknown'}\n"
        f"Description: {raw['description'][:4000]}"
    )
    for attempt in range(3):
        try:
            resp = client.chat.completions.create(
                model="deepseek-chat",
                messages=[{"role": "system", "content": SYSTEM_PROMPT},
                          {"role": "user", "content": user_msg}],
                response_format={"type": "json_object"},
                temperature=0.3,
                max_tokens=600,
            )
            data = json.loads(resp.choices[0].message.content)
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
            log.warning("Rewrite attempt %d failed for %s: %s", attempt + 1, raw["id"], exc)
            time.sleep(2 * (attempt + 1))
    return None


# ───────────────────────── pipeline ────────────────────────
def is_fresh(job: dict) -> bool:
    dt = parse_dt(job.get("posted_at"))
    return bool(dt) and dt >= NOW - timedelta(days=MAX_AGE_DAYS) and not str(job.get("id", "")).startswith("sample-")


def process_city(city: str, client: OpenAI) -> tuple[list[dict], bool]:
    path = DATA_DIR / f"{slugify(city)}.json"
    stored = load_json(path, [])
    existing = [j for j in stored if is_fresh(j)]          # 14-day cleanup
    changed = len(existing) != len(stored)
    known = {j["id"] for j in existing}                    # dedup against saved JSON

    candidates = [j for j in fetch_city(city) if j["id"] not in known and j["posted_at"] >= NOW - timedelta(days=MAX_AGE_DAYS)]
    candidates.sort(key=lambda j: j["posted_at"], reverse=True)
    log.info("%s: %d existing, %d new candidates (processing up to %d)", city, len(existing), len(candidates), MAX_NEW_PER_CITY)

    added = []
    for raw in candidates[:MAX_NEW_PER_CITY]:               # AI only for NEW ids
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
