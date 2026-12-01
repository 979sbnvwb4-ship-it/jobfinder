import SwiftUI

struct HomeView: View {
    @EnvironmentObject private var app: AppState
    @EnvironmentObject private var store: StoreManager
    @EnvironmentObject private var ads: AdManager
    @StateObject private var jobStore = JobStore()

    @State private var path: [Job] = []
    @State private var query = ""
    @State private var typeFilter: JobTypeFilter = .all
    @State private var showCityPicker = false
    @State private var showFilters = false
    @State private var showPaywall = false
    @State private var showAlerts = false

    private var customFilterApplies: Bool { store.isPremium && app.filter.isActive }

    private var filteredJobs: [Job] {
        jobStore.jobs.filter { job in
            guard typeFilter.matches(job) else { return false }
            if customFilterApplies && !app.filter.matches(job) { return false }
            if query.isEmpty { return true }
            return job.title.localizedCaseInsensitiveContains(query)
                || job.company.localizedCaseInsensitiveContains(query)
                || job.summary.localizedCaseInsensitiveContains(query)
        }
    }

    /// Native ad after the 2nd listing, then after every 10 listings, plus one at the bottom.
    private var feed: [FeedItem] {
        let jobs = filteredJobs
        guard !jobs.isEmpty else { return [] }
        var items: [FeedItem] = []
        var lastAdAfter = 0
        for (index, job) in jobs.enumerated() {
            items.append(.job(job))
            let n = index + 1
            if !store.isPremium && (n == 2 || (n > 2 && (n - 2) % 10 == 0)) {
                items.append(.ad("ad-\(n)"))
                lastAdAfter = n
            }
        }
        if !store.isPremium && lastAdAfter != jobs.count { items.append(.ad("ad-bottom")) }
        return items
    }

    var body: some View {
        NavigationStack(path: $path) {
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        header
                        searchBar
                        chips
                        banner(proxy: proxy)
                        listSection
                    }
                    .padding(.horizontal, 16)
                    .padding(.bottom, 24)
                }
                .background(Theme.bg.ignoresSafeArea())
                .refreshable { await reload() }
            }
            .toolbar(.hidden, for: .navigationBar)
            .navigationDestination(for: Job.self) { JobDetailView(job: $0) }
        }
        .sheet(isPresented: $showCityPicker) { CityPickerView(dismissable: true) }
        .sheet(isPresented: $showFilters) { FilterSheet() }
        .sheet(isPresented: $showPaywall) { PaywallView() }
        .sheet(isPresented: $showAlerts) { NavigationStack { AlertSettingsView() } }
        .task(id: app.city?.slug) { await reload() }
    }

    private func reload() async {
        guard let slug = app.city?.slug else { return }
        await jobStore.load(slug: slug)
    }

    // MARK: Sections

    private var header: some View {
        HStack(spacing: 12) {
            Image(systemName: "briefcase.fill")
                .font(.system(size: 26))
                .foregroundStyle(.white)
                .frame(width: 52, height: 52)
                .background(Theme.accent, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            VStack(alignment: .leading, spacing: 2) {
                (Text("Job").foregroundColor(.white) + Text("Finder").foregroundColor(Theme.accent))
                    .font(.system(size: 30, weight: .heavy, design: .rounded))
                Text("Find your dream job")
                    .font(.subheadline)
                    .foregroundStyle(Theme.secondaryText)
            }
            Spacer()
            Button {
                if store.isPremium { showAlerts = true } else { showPaywall = true }
            } label: {
                Image(systemName: app.alertsEnabled && store.isPremium ? "bell.badge.fill" : "bell")
                    .font(.title2)
                    .foregroundStyle(.white)
                    .padding(8)
            }
            .accessibilityLabel("Job alerts")
        }
        .padding(.top, 8)
    }

    private var searchBar: some View {
        HStack(spacing: 12) {
            Image(systemName: "magnifyingglass").font(.title3).foregroundStyle(Theme.secondaryText)
            TextField("", text: $query, prompt: Text("Search for jobs...").foregroundColor(Theme.secondaryText))
                .foregroundStyle(.white)
                .submitLabel(.search)
                .autocorrectionDisabled()
            if !query.isEmpty {
                Button { query = "" } label: {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(Theme.secondaryText)
                }
                .accessibilityLabel("Clear search")
            }
        }
        .padding(.horizontal, 18)
        .frame(height: 54)
        .background(Theme.field, in: Capsule())
        .overlay(Capsule().stroke(Theme.stroke))
    }

    private var chips: some View {
        HStack(spacing: 10) {
            Button { showCityPicker = true } label: {
                chip(icon: "mappin.and.ellipse", text: app.city?.shortName ?? "Select city", chevron: true)
            }
            Menu {
                ForEach(JobTypeFilter.allCases) { option in
                    Button {
                        typeFilter = option
                    } label: {
                        if option == typeFilter { Label(option.rawValue, systemImage: "checkmark") } else { Text(option.rawValue) }
                    }
                }
            } label: {
                chip(icon: "briefcase.fill", text: typeFilter.rawValue, chevron: true)
            }
            Button {
                if store.isPremium { showFilters = true } else { showPaywall = true }
            } label: {
                chip(icon: "slider.horizontal.3", text: "Filters", chevron: false, highlighted: customFilterApplies)
            }
        }
    }

    private func chip(icon: String, text: String, chevron: Bool, highlighted: Bool = false) -> some View {
        HStack(spacing: 8) {
            Image(systemName: icon).foregroundStyle(highlighted ? Theme.accent : Theme.secondaryText)
            Text(text).lineLimit(1).foregroundStyle(.white)
            if chevron { Image(systemName: "chevron.down").font(.caption.weight(.bold)).foregroundStyle(Theme.secondaryText) }
        }
        .font(.subheadline.weight(.medium))
        .padding(.horizontal, 14)
        .frame(height: 44)
        .frame(maxWidth: .infinity)
        .background(Theme.field, in: Capsule())
        .overlay(Capsule().stroke(highlighted ? Theme.accent : Theme.stroke))
    }

    private func banner(proxy: ScrollViewProxy) -> some View {
        ZStack(alignment: .topLeading) {
            LinearGradient(colors: [Color(red: 0.07, green: 0.18, blue: 0.45), Color(red: 0.22, green: 0.16, blue: 0.45)],
                           startPoint: .topLeading, endPoint: .bottomTrailing)
            Image(systemName: "building.2.crop.circle.fill")
                .font(.system(size: 120))
                .foregroundStyle(.white.opacity(0.12))
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
                .padding(12)
            VStack(alignment: .leading, spacing: 8) {
                Text("New Opportunities")
                    .font(.system(size: 26, weight: .heavy))
                    .foregroundStyle(.white)
                (Text("in ").foregroundColor(.white) + Text(app.city?.shortName ?? "your city").foregroundColor(Color(red: 0.4, green: 0.65, blue: 1)))
                    .font(.system(size: 26, weight: .heavy))
                Text("Fresh listings from the last 14 days.")
                    .font(.subheadline)
                    .foregroundStyle(.white.opacity(0.85))
                Button {
                    withAnimation { proxy.scrollTo("latest", anchor: .top) }
                } label: {
                    HStack { Text("Explore Jobs"); Image(systemName: "arrow.right") }
                        .font(.headline)
                        .foregroundStyle(.white)
                        .padding(.horizontal, 20)
                        .padding(.vertical, 12)
                        .background(Theme.accent, in: Capsule())
                }
                .padding(.top, 6)
            }
            .padding(20)
        }
        .frame(height: 220)
        .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
    }

    @ViewBuilder
    private var listSection: some View {
        HStack {
            Text("Latest Jobs").font(.title2.bold()).foregroundStyle(.white)
            Spacer()
            if jobStore.state == .loaded {
                Text("\(filteredJobs.count) jobs").font(.subheadline).foregroundStyle(Theme.secondaryText)
            }
        }
        .padding(.top, 8)
        .id("latest")

        switch jobStore.state {
        case .idle, .loading:
            ProgressView().tint(.white).frame(maxWidth: .infinity).padding(.vertical, 40)
        case .failed(let message):
            VStack(spacing: 12) {
                Image(systemName: "wifi.exclamationmark").font(.largeTitle).foregroundStyle(Theme.secondaryText)
                Text(message).multilineTextAlignment(.center).foregroundStyle(Theme.secondaryText)
                Button("Try again") { Task { await reload() } }.buttonStyle(.borderedProminent)
            }
            .frame(maxWidth: .infinity).padding(.vertical, 32)
        case .loaded:
            if feed.isEmpty {
                VStack(spacing: 10) {
                    Image(systemName: "magnifyingglass").font(.largeTitle).foregroundStyle(Theme.secondaryText)
                    Text("No jobs match your search or filters.").foregroundStyle(Theme.secondaryText)
                }
                .frame(maxWidth: .infinity).padding(.vertical, 32)
            } else {
                LazyVStack(spacing: 14) {
                    ForEach(feed) { item in
                        switch item {
                        case .job(let job):
                            JobRowView(job: job,
                                       isSaved: app.isSaved(job),
                                       onTap: { open(job) },
                                       onToggleSave: { app.toggleSave(job) })
                        case .ad:
                            NativeAdCell()
                        }
                    }
                }
            }
        }
    }

    private func open(_ job: Job) {
        ads.registerJobTap(isPremium: store.isPremium) { path.append(job) }
    }
}
