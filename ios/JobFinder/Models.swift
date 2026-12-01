import Foundation

struct Job: Codable, Identifiable, Hashable {
    let id: String
    let title: String
    let company: String
    let city: String
    let jobType: String
    let summary: String
    let requirements: [String]
    let applyUrl: String
    let postedAt: Date

    /// Only http(s) links are ever opened.
    var applyURL: URL? {
        guard let url = URL(string: applyUrl),
              let scheme = url.scheme?.lowercased(),
              ["http", "https"].contains(scheme) else { return nil }
        return url
    }

    var timeAgo: String {
        let s = max(0, Date().timeIntervalSince(postedAt))
        if s < 3600 { return "\(max(1, Int(s / 60)))m ago" }
        if s < 86_400 { return "\(Int(s / 3600))h ago" }
        return "\(Int(s / 86_400))d ago"
    }
}

struct City: Codable, Hashable, Identifiable {
    let name: String
    let slug: String
    var country: String?
    var countryCode: String?
    var count: Int?
    var id: String { slug }
    var shortName: String { name.components(separatedBy: ",").first ?? name }
}

struct Country: Identifiable, Hashable {
    let name: String
    let code: String?
    let cities: [City]
    var id: String { name }

    /// Emoji flag built from the ISO country code (e.g. "AU" -> flag).
    var flag: String {
        guard let code else { return "" }
        return code.uppercased().unicodeScalars.compactMap { UnicodeScalar(127_397 + $0.value) }
            .map { String($0) }.joined()
    }

    static func group(_ cities: [City]) -> [Country] {
        Dictionary(grouping: cities) { $0.country ?? "Other" }
            .map { name, list in
                Country(name: name, code: list.first?.countryCode, cities: list.sorted { $0.name < $1.name })
            }
            .sorted { $0.name < $1.name }
    }
}

enum JobTypes {
    static let all = ["Full-time", "Part-time", "Contract", "Internship", "Temporary"]
}

enum JobTypeFilter: String, CaseIterable, Identifiable {
    case all = "All Jobs"
    case fullTime = "Full-time"
    case partTime = "Part-time"
    case contract = "Contract"
    case internship = "Internship"
    case temporary = "Temporary"

    var id: String { rawValue }

    func matches(_ job: Job) -> Bool {
        self == .all || job.jobType.caseInsensitiveCompare(rawValue) == .orderedSame
    }
}

/// Premium: user-defined filter, also used by job alerts.
struct CustomFilter: Codable, Equatable {
    var keywords: [String] = []
    var excluded: [String] = []
    var types: [String] = []

    var isActive: Bool { !keywords.isEmpty || !excluded.isEmpty || !types.isEmpty }

    func matches(_ job: Job) -> Bool {
        let haystack = "\(job.title) \(job.company) \(job.summary) \(job.requirements.joined(separator: " "))".lowercased()
        if !keywords.isEmpty && !keywords.contains(where: { haystack.contains($0.lowercased()) }) { return false }
        if excluded.contains(where: { haystack.contains($0.lowercased()) }) { return false }
        if !types.isEmpty && !types.contains(where: { $0.caseInsensitiveCompare(job.jobType) == .orderedSame }) { return false }
        return true
    }
}

enum FeedItem: Identifiable {
    case job(Job)
    case ad(String)

    var id: String {
        switch self {
        case .job(let j): return j.id
        case .ad(let id): return id
        }
    }
}
