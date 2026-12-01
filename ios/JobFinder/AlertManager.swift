import BackgroundTasks
import Foundation
import UserNotifications

/// Premium "first alert": iOS wakes the app periodically, we check the selected city's JSON
/// and post a LOCAL notification for new jobs matching the custom filter. No server, no push token.
enum AlertManager {
    static func register() {
        BGTaskScheduler.shared.register(forTaskWithIdentifier: Config.refreshTaskID, using: nil) { task in
            guard let task = task as? BGAppRefreshTask else { return }
            handle(task)
        }
    }

    static func schedule() {
        let request = BGAppRefreshTaskRequest(identifier: Config.refreshTaskID)
        request.earliestBeginDate = Date(timeIntervalSinceNow: 30 * 60)
        try? BGTaskScheduler.shared.submit(request)
    }

    static func cancel() {
        BGTaskScheduler.shared.cancel(taskRequestWithIdentifier: Config.refreshTaskID)
    }

    static func requestAuthorization() async -> Bool {
        (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge])) ?? false
    }

    /// Mark current jobs as seen so enabling alerts doesn't notify about old listings.
    static func markSeen(_ jobs: [Job]) {
        guard UserDefaults.standard.bool(forKey: Persistence.Key.alerts) else { return }
        var seen = Set(Persistence.load([String].self, key: Persistence.Key.seen) ?? [])
        jobs.forEach { seen.insert($0.id) }
        Persistence.save(Array(seen), key: Persistence.Key.seen)
    }

    static func seed(slug: String) async {
        if let jobs = try? await JobService.fetchJobs(slug: slug) {
            Persistence.save(jobs.map(\.id), key: Persistence.Key.seen)
        }
    }

    private static func handle(_ task: BGAppRefreshTask) {
        schedule() // always queue the next check
        let work = Task {
            await checkForNewJobs()
            task.setTaskCompleted(success: true)
        }
        task.expirationHandler = { work.cancel() }
    }

    static func checkForNewJobs() async {
        let defaults = UserDefaults.standard
        guard defaults.bool(forKey: Persistence.Key.alerts),
              defaults.bool(forKey: Persistence.Key.premium),
              let city = Persistence.load(City.self, key: Persistence.Key.city),
              let jobs = try? await JobService.fetchJobs(slug: city.slug) else { return }

        let filter = Persistence.load(CustomFilter.self, key: Persistence.Key.filter) ?? CustomFilter()
        let seen = Set(Persistence.load([String].self, key: Persistence.Key.seen) ?? [])
        let fresh = jobs.filter { !seen.contains($0.id) && filter.matches($0) }
        Persistence.save(jobs.map(\.id), key: Persistence.Key.seen)
        guard let first = fresh.first else { return }

        let content = UNMutableNotificationContent()
        content.title = fresh.count == 1 ? "New job in \(city.shortName)" : "\(fresh.count) new jobs in \(city.shortName)"
        content.body = "\(first.title) at \(first.company). Be one of the first to apply."
        content.sound = .default
        let request = UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil)
        try? await UNUserNotificationCenter.current().add(request)
    }
}
