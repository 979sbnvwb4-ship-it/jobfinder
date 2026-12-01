import SwiftUI

struct JobDetailView: View {
    let job: Job
    @EnvironmentObject private var app: AppState
    @State private var showSafari = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                HStack(spacing: 14) {
                    CompanyBadge(name: job.company, size: 64)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(job.title).font(.title2.bold()).foregroundStyle(.white)
                        Text(job.company).font(.headline).foregroundStyle(.white.opacity(0.85))
                    }
                }

                HStack(spacing: 10) {
                    TagChip(text: job.jobType, systemImage: "briefcase.fill")
                    Label(job.city, systemImage: "mappin.and.ellipse")
                    Label(job.timeAgo, systemImage: "clock")
                }
                .font(.footnote)
                .foregroundStyle(Theme.secondaryText)
                .labelStyle(.titleAndIcon)

                section("Summary") {
                    Text(job.summary).foregroundStyle(.white.opacity(0.9))
                }

                section("Requirements") {
                    VStack(alignment: .leading, spacing: 10) {
                        ForEach(job.requirements, id: \.self) { requirement in
                            HStack(alignment: .top, spacing: 10) {
                                Image(systemName: "checkmark.circle.fill").foregroundStyle(Theme.accent)
                                Text(requirement).foregroundStyle(.white.opacity(0.9))
                            }
                        }
                    }
                }

                HStack(alignment: .top, spacing: 10) {
                    Image(systemName: "info.circle.fill").foregroundStyle(Theme.secondaryText)
                    Text("Applications are completed on the employer's official website. JobFinder is not the employer and does not collect or process applications. Always check the full job details there before you apply.")
                        .font(.footnote)
                        .foregroundStyle(Theme.secondaryText)
                }
                .padding(14)
                .background(Theme.card, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            }
            .padding(20)
            .padding(.bottom, 80)
        }
        .background(Theme.bg.ignoresSafeArea())
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItemGroup(placement: .navigationBarTrailing) {
                if let url = job.applyURL { ShareLink(item: url) }
                Button { app.toggleSave(job) } label: {
                    Image(systemName: app.isSaved(job) ? "bookmark.fill" : "bookmark")
                }
                .accessibilityLabel(app.isSaved(job) ? "Remove from saved" : "Save job")
            }
        }
        .safeAreaInset(edge: .bottom) {
            Button { showSafari = true } label: {
                Label("Apply Now", systemImage: "arrow.up.right.square")
                    .font(.headline)
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity)
                    .frame(height: 54)
                    .background(job.applyURL == nil ? Color.gray : Theme.accent, in: Capsule())
            }
            .disabled(job.applyURL == nil)
            .padding(.horizontal, 20)
            .padding(.vertical, 10)
            .background(.ultraThinMaterial)
        }
        .fullScreenCover(isPresented: $showSafari) {
            if let url = job.applyURL { SafariView(url: url).ignoresSafeArea() }
        }
    }

    private func section<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title).font(.title3.bold()).foregroundStyle(.white)
            content()
        }
    }
}
