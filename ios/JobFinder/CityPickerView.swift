import SwiftUI

/// Manual selection: country first, then a city in that country. No GPS, no location permission.
struct CityPickerView: View {
    let dismissable: Bool
    @EnvironmentObject private var app: AppState
    @Environment(\.dismiss) private var dismiss

    @State private var countries: [Country] = []
    @State private var loading = true
    @State private var error: String?
    @State private var path: [Country] = []

    var body: some View {
        NavigationStack(path: $path) {
            Group {
                if loading {
                    ProgressView().tint(.white)
                } else if let error {
                    VStack(spacing: 12) {
                        Image(systemName: "wifi.exclamationmark").font(.largeTitle).foregroundStyle(Theme.secondaryText)
                        Text(error).multilineTextAlignment(.center).foregroundStyle(Theme.secondaryText)
                        Button("Try again") { Task { await load() } }.buttonStyle(.borderedProminent)
                    }
                    .padding(32)
                } else {
                    List(countries) { country in
                        Button { path.append(country) } label: {
                            HStack(spacing: 12) {
                                Text(country.flag).font(.title2)
                                Text(country.name).foregroundStyle(.white)
                                Spacer()
                                if app.city?.country == country.name {
                                    Image(systemName: "checkmark").foregroundStyle(Theme.accent)
                                }
                                Image(systemName: "chevron.right").font(.footnote).foregroundStyle(Theme.secondaryText)
                            }
                        }
                        .listRowBackground(Theme.card)
                    }
                    .scrollContentBackground(.hidden)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Theme.bg.ignoresSafeArea())
            .navigationTitle("Choose Country")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if dismissable {
                    ToolbarItem(placement: .cancellationAction) { Button("Close") { dismiss() } }
                }
            }
            .navigationDestination(for: Country.self) { country in
                CityList(country: country) { city in
                    app.city = city
                    if dismissable { dismiss() }
                }
            }
            .safeAreaInset(edge: .bottom) {
                Text("You pick your location yourself. JobFinder never uses GPS.")
                    .font(.footnote)
                    .foregroundStyle(Theme.secondaryText)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 24)
                    .padding(.vertical, 8)
            }
        }
        .preferredColorScheme(.dark)
        .task { await load() }
    }

    private func load() async {
        loading = true
        error = nil
        do {
            let cities = try await JobService.fetchCities()
            countries = Country.group(cities)
            if countries.isEmpty { error = "No locations are available yet. Please check back soon." }
        } catch {
            self.error = "Couldn't load the location list. Check your connection and try again."
        }
        loading = false
    }
}

private struct CityList: View {
    let country: Country
    let onSelect: (City) -> Void
    @EnvironmentObject private var app: AppState
    @State private var search = ""

    private var results: [City] {
        search.isEmpty ? country.cities : country.cities.filter { $0.name.localizedCaseInsensitiveContains(search) }
    }

    var body: some View {
        List(results) { city in
            Button { onSelect(city) } label: {
                HStack {
                    Image(systemName: "mappin.and.ellipse").foregroundStyle(Theme.accent)
                    Text(city.name).foregroundStyle(.white)
                    Spacer()
                    if let count = city.count {
                        Text("\(count) jobs").font(.footnote).foregroundStyle(Theme.secondaryText)
                    }
                    if app.city?.slug == city.slug {
                        Image(systemName: "checkmark").foregroundStyle(Theme.accent)
                    }
                }
            }
            .listRowBackground(Theme.card)
        }
        .scrollContentBackground(.hidden)
        .background(Theme.bg.ignoresSafeArea())
        .searchable(text: $search, prompt: "Search cities in \(country.name)")
        .navigationTitle("\(country.flag) \(country.name)")
        .navigationBarTitleDisplayMode(.inline)
    }
}
