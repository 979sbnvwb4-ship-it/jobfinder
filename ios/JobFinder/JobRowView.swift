import SwiftUI

struct JobRowView: View {
    let job: Job
    let isSaved: Bool
    let onTap: () -> Void
    let onToggleSave: () -> Void

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            Button(action: onTap) {
                HStack(alignment: .top, spacing: 14) {
                    CompanyBadge(name: job.company, size: 60)
                    VStack(alignment: .leading, spacing: 6) {
                        Text(job.title)
                            .font(.headline)
                            .foregroundStyle(.white)
                            .multilineTextAlignment(.leading)
                            .lineLimit(2)
                        Text(job.company)
                            .font(.subheadline)
                            .foregroundStyle(.white.opacity(0.85))
                            .lineLimit(1)
                        Label(job.city, systemImage: "mappin.and.ellipse")
                            .font(.footnote)
                            .foregroundStyle(Theme.secondaryText)
                            .lineLimit(1)
                        TagChip(text: job.jobType, systemImage: "briefcase.fill")
                    }
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            VStack(alignment: .trailing) {
                Text(job.timeAgo)
                    .font(.footnote)
                    .foregroundStyle(Theme.secondaryText)
                Spacer()
                Button(action: onToggleSave) {
                    Image(systemName: isSaved ? "bookmark.fill" : "bookmark")
                        .font(.title3)
                        .foregroundStyle(isSaved ? Theme.accent : Theme.secondaryText)
                        .padding(6)
                }
                .accessibilityLabel(isSaved ? "Remove from saved" : "Save job")
            }
        }
        .padding(14)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(Theme.stroke))
    }
}
