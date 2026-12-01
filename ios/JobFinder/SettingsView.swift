import SwiftUI

struct SettingsView: View {
    @EnvironmentObject private var app: AppState
    @EnvironmentObject private var store: StoreManager
    @State private var showCityPicker = false
    @State private var showPaywall = false
    @State private var showFilters = false

    private var version: String {
        let v = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0"
        let b = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "1"
        return "\(v) (\(b))"
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    if store.isPremium {
                        Label("Premium is active", systemImage: "crown.fill").foregroundStyle(.yellow)
                        Link(destination: Config.manageSubscriptionsURL) {
                            Label("Manage subscription", systemImage: "creditcard")
                        }
                    } else {
                        Button { showPaywall = true } label: {
                            Label("Go Premium", systemImage: "crown.fill")
                        }
                    }
                } footer: {
                    if !store.isPremium { Text("Remove ads, get first alerts and use custom filters.") }
                }

                Section {
                    Button { showCityPicker = true } label: {
                        HStack {
                            Label("Location", systemImage: "mappin.and.ellipse")
                            Spacer()
                            Text(app.city.map { c in c.country.map { "\(c.shortName), \($0)" } ?? c.name } ?? "Not set").foregroundStyle(Theme.secondaryText).multilineTextAlignment(.trailing)
                        }
                    }
                } footer: {
                    Text("Choose a country, then a city. The app never uses GPS.")
                }

                Section("Premium features") {
                    premiumRow(title: "First alerts", icon: "bell.badge.fill") { AlertSettingsView() }
                    Button {
                        if store.isPremium { showFilters = true } else { showPaywall = true }
                    } label: {
                        HStack {
                            Label("Custom filter", systemImage: "line.3.horizontal.decrease.circle.fill")
                            Spacer()
                            if !store.isPremium { Image(systemName: "lock.fill").foregroundStyle(Theme.secondaryText) }
                            else if app.filter.isActive { Text("On").foregroundStyle(Theme.secondaryText) }
                        }
                    }
                }

                Section("About") {
                    Link(destination: Config.privacyURL) { Label("Privacy Policy", systemImage: "hand.raised.fill") }
                    Link(destination: Config.supportURL) { Label("Support", systemImage: "questionmark.circle.fill") }
                    Button { Task { await store.restore() } } label: {
                        Label("Restore Purchases", systemImage: "arrow.clockwise")
                    }
                    HStack {
                        Text("Version")
                        Spacer()
                        Text(version).foregroundStyle(Theme.secondaryText)
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .background(Theme.bg.ignoresSafeArea())
            .navigationTitle("Settings")
            .sheet(isPresented: $showCityPicker) { CityPickerView(dismissable: true) }
            .sheet(isPresented: $showPaywall) { PaywallView() }
            .sheet(isPresented: $showFilters) { FilterSheet() }
            .alert("JobFinder", isPresented: Binding(get: { store.message != nil && !showPaywall }, set: { if !$0 { store.message = nil } })) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(store.message ?? "")
            }
        }
    }

    @ViewBuilder
    private func premiumRow<Destination: View>(title: String, icon: String, @ViewBuilder destination: () -> Destination) -> some View {
        if store.isPremium {
            NavigationLink { destination() } label: { Label(title, systemImage: icon) }
        } else {
            Button { showPaywall = true } label: {
                HStack {
                    Label(title, systemImage: icon)
                    Spacer()
                    Image(systemName: "lock.fill").foregroundStyle(Theme.secondaryText)
                }
            }
        }
    }
}

struct AlertSettingsView: View {
    @EnvironmentObject private var app: AppState
    @State private var showFilters = false
    @State private var denied = false

    var body: some View {
        Form {
            Section {
                Toggle(isOn: Binding(get: { app.alertsEnabled }, set: { on in Task { await setAlerts(on) } })) {
                    Label("First alerts", systemImage: "bell.badge.fill")
                }
            } footer: {
                Text("Get a notification when a new job in \(app.city?.shortName ?? "your city") matches your custom filter. iOS decides when background checks run, so alerts are not instant.")
            }

            Section {
                Button { showFilters = true } label: {
                    HStack {
                        Label("Edit custom filter", systemImage: "line.3.horizontal.decrease.circle.fill")
                        Spacer()
                        Text(app.filter.isActive ? "On" : "Off").foregroundStyle(Theme.secondaryText)
                    }
                }
            }

            if denied {
                Section {
                    Button("Open iOS Settings to allow notifications") {
                        if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
                    }
                }
            }
        }
        .scrollContentBackground(.hidden)
        .background(Theme.bg.ignoresSafeArea())
        .navigationTitle("First Alerts")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(isPresented: $showFilters) { FilterSheet() }
    }

    private func setAlerts(_ on: Bool) async {
        guard on else {
            app.alertsEnabled = false
            AlertManager.cancel()
            return
        }
        guard let slug = app.city?.slug, await AlertManager.requestAuthorization() else {
            denied = true
            app.alertsEnabled = false
            return
        }
        denied = false
        app.alertsEnabled = true
        await AlertManager.seed(slug: slug)
        AlertManager.schedule()
    }
}
