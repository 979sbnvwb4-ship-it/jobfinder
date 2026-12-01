import Foundation

enum JobService {
    enum ServiceError: LocalizedError {
        case badResponse
        var errorDescription: String? { "The server returned an unexpected response. Please try again." }
    }

    private static let session: URLSession = {
        let config = URLSessionConfiguration.default
        config.requestCachePolicy = .reloadRevalidatingCacheData
        config.timeoutIntervalForRequest = 20
        return URLSession(configuration: config)
    }()

    static func fetchCities() async throws -> [City] {
        try await get("data/cities.json")
    }

    static func fetchJobs(slug: String) async throws -> [Job] {
        let jobs: [Job] = try await get("data/\(slug).json")
        let cutoff = Date().addingTimeInterval(-14 * 86_400)
        return jobs.filter { $0.postedAt >= cutoff }.sorted { $0.postedAt > $1.postedAt }
    }

    private static func get<T: Decodable>(_ path: String) async throws -> T {
        let url = Config.baseURL.appendingPathComponent(path)
        let (data, response) = try await session.data(from: url)
        guard let http = response as? HTTPURLResponse, http.statusCode == 200 else {
            throw ServiceError.badResponse
        }
        return try Persistence.decoder.decode(T.self, from: data)
    }
}

@MainActor
final class JobStore: ObservableObject {
    enum State: Equatable { case idle, loading, loaded, failed(String) }

    @Published private(set) var jobs: [Job] = []
    @Published private(set) var state: State = .idle
    private var loadedSlug: String?

    func load(slug: String) async {
        if loadedSlug != slug { jobs = [] }
        if jobs.isEmpty { state = .loading }
        do {
            let result = try await JobService.fetchJobs(slug: slug)
            jobs = result
            loadedSlug = slug
            state = .loaded
            AlertManager.markSeen(result)
        } catch is CancellationError {
            return
        } catch let error as URLError where error.code == .cancelled {
            return
        } catch {
            state = .failed(error.localizedDescription)
        }
    }
}
