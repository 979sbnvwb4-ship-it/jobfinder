import Foundation

@MainActor
final class AppState: ObservableObject {
    @Published var city: City? {
        didSet { if let city { Persistence.save(city, key: Persistence.Key.city) } }
    }
    @Published private(set) var saved: [Job]
    @Published var filter: CustomFilter {
        didSet { Persistence.save(filter, key: Persistence.Key.filter) }
    }
    @Published var alertsEnabled: Bool {
        didSet { UserDefaults.standard.set(alertsEnabled, forKey: Persistence.Key.alerts) }
    }

    init() {
        city = Persistence.load(City.self, key: Persistence.Key.city)
        saved = Persistence.load([Job].self, key: Persistence.Key.saved) ?? []
        filter = Persistence.load(CustomFilter.self, key: Persistence.Key.filter) ?? CustomFilter()
        alertsEnabled = UserDefaults.standard.bool(forKey: Persistence.Key.alerts)
    }

    func isSaved(_ job: Job) -> Bool { saved.contains { $0.id == job.id } }

    func toggleSave(_ job: Job) {
        if let index = saved.firstIndex(where: { $0.id == job.id }) {
            saved.remove(at: index)
        } else {
            saved.insert(job, at: 0)
        }
        Persistence.save(saved, key: Persistence.Key.saved)
    }
}
