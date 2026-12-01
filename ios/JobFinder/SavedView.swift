import SwiftUI

struct SavedView: View {
    @EnvironmentObject private var app: AppState
    @EnvironmentObject private var store: StoreManager
    @EnvironmentObject private var ads: AdManager
    @State private var path: [Job] = []

    var body: some View {
        NavigationStack(path: $path) {
            ScrollView {
                if app.saved.isEmpty {
                    VStack(spacing: 12) {
                        Image(systemName: "bookmark").font(.system(size: 44)).foregroundStyle(Theme.secondaryText)
                        Text("No saved jobs yet").font(.headline).foregroundStyle(.white)
                        Text("Tap the bookmark on any job to keep it here. Saved jobs stay on this device.")
                            .multilineTextAlignment(.center)
                            .foregroundStyle(Theme.secondaryText)
                    }
                    .padding(40)
                    .frame(maxWidth: .infinity)
                } else {
                    LazyVStack(spacing: 14) {
                        ForEach(app.saved) { job in
                            JobRowView(job: job,
                                       isSaved: true,
                                       onTap: { ads.registerJobTap(isPremium: store.isPremium) { path.append(job) } },
                                       onToggleSave: { app.toggleSave(job) })
                        }
                    }
                    .padding(16)
                }
            }
            .background(Theme.bg.ignoresSafeArea())
            .navigationTitle("Saved")
            .navigationDestination(for: Job.self) { JobDetailView(job: $0) }
        }
    }
}
