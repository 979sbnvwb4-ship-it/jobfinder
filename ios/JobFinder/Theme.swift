import SafariServices
import SwiftUI

enum Theme {
    static let bg = Color(red: 0.04, green: 0.06, blue: 0.13)
    static let card = Color(red: 0.08, green: 0.11, blue: 0.19)
    static let field = Color(red: 0.11, green: 0.14, blue: 0.23)
    static let stroke = Color.white.opacity(0.07)
    static let accent = Color(red: 0.12, green: 0.48, blue: 1.0)
    static let secondaryText = Color(red: 0.62, green: 0.67, blue: 0.78)
}

/// SF Symbol stand-in for company logos, tinted per company.
struct CompanyBadge: View {
    let name: String
    var size: CGFloat = 56

    private static let palette: [Color] = [
        Color(red: 0.11, green: 0.25, blue: 0.56), Color(red: 0.42, green: 0.18, blue: 0.56),
        Color(red: 0.06, green: 0.42, blue: 0.36), Color(red: 0.62, green: 0.30, blue: 0.10),
        Color(red: 0.55, green: 0.13, blue: 0.25), Color(red: 0.20, green: 0.34, blue: 0.62)
    ]

    var body: some View {
        let index = name.unicodeScalars.reduce(0) { $0 + Int($1.value) } % Self.palette.count
        Image(systemName: "building.2.fill")
            .font(.system(size: size * 0.42))
            .foregroundStyle(.white.opacity(0.92))
            .frame(width: size, height: size)
            .background(Self.palette[index], in: RoundedRectangle(cornerRadius: size * 0.25, style: .continuous))
            .accessibilityHidden(true)
    }
}

struct TagChip: View {
    let text: String
    var systemImage: String?

    var body: some View {
        HStack(spacing: 5) {
            if let systemImage { Image(systemName: systemImage).font(.caption2) }
            Text(text).font(.caption.weight(.semibold))
        }
        .foregroundStyle(Color(red: 0.55, green: 0.72, blue: 1.0))
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .background(Theme.accent.opacity(0.18), in: Capsule())
    }
}

struct SafariView: UIViewControllerRepresentable {
    let url: URL
    func makeUIViewController(context: Context) -> SFSafariViewController { SFSafariViewController(url: url) }
    func updateUIViewController(_ controller: SFSafariViewController, context: Context) {}
}
