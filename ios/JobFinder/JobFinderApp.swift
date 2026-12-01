import AppTrackingTransparency
import SwiftUI

@main
struct JobFinderApp: App {
    @StateObject private var app = AppState()
    @StateObject private var store = StoreManager()
    @StateObject private var ads = AdManager()
    @Environment(\.scenePhase) private var scenePhase

    init() {
        AlertManager.register()
        let appearance = UITabBarAppearance()
        appearance.configureWithOpaqueBackground()
        appearance.backgroundColor = UIColor(Theme.card)
        UITabBar.appearance().standardAppearance = appearance
        UITabBar.appearance().scrollEdgeAppearance = appearance
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(app)
                .environmentObject(store)
                .environmentObject(ads)
                .preferredColorScheme(.dark)
                .tint(Theme.accent)
                .task {
                    await store.refreshEntitlements()
                    await store.loadProducts()
                    guard !store.isPremium else { return }
                    try? await Task.sleep(nanoseconds: 1_000_000_000)
                    _ = await ATTrackingManager.requestTrackingAuthorization()
                    ads.start()
                }
                .onChange(of: scenePhase) { phase in
                    if phase == .background, app.alertsEnabled, store.isPremium {
                        AlertManager.schedule()
                    }
                }
        }
    }
}

struct RootView: View {
    @EnvironmentObject private var app: AppState

    var body: some View {
        TabView {
            HomeView()
                .tabItem { Label("Home", systemImage: "house.fill") }
            SavedView()
                .tabItem { Label("Saved", systemImage: "bookmark") }
            SettingsView()
                .tabItem { Label("Settings", systemImage: "gearshape.fill") }
        }
        .fullScreenCover(isPresented: Binding(get: { app.city == nil }, set: { _ in })) {
            CityPickerView(dismissable: false)
        }
    }
}
