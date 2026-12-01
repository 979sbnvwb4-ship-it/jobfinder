import GoogleMobileAds
import SwiftUI
import UIKit

// MARK: - Interstitial (every 3rd listing tap)

@MainActor
final class AdManager: NSObject, ObservableObject, FullScreenContentDelegate {
    private var interstitial: InterstitialAd?
    private var tapCount = 0
    private var started = false
    private var pendingAction: (() -> Void)?

    func start() {
        guard !started else { return }
        started = true
        MobileAds.shared.start(completionHandler: nil)
        loadInterstitial()
    }

    private func loadInterstitial() {
        Task {
            do {
                let ad = try await InterstitialAd.load(with: AdConfig.interstitialID, request: Request())
                ad.fullScreenContentDelegate = self
                interstitial = ad
            } catch {
                interstitial = nil
            }
        }
    }

    /// Call on every listing tap. Shows an interstitial on every 3rd tap, then runs `proceed`.
    func registerJobTap(isPremium: Bool, proceed: @escaping () -> Void) {
        guard !isPremium else { proceed(); return }
        tapCount += 1
        if tapCount % 3 == 0, let ad = interstitial, let root = UIApplication.topViewController() {
            pendingAction = proceed
            ad.present(from: root)
        } else {
            proceed()
        }
    }

    private func finishPresentation() {
        interstitial = nil
        loadInterstitial()
        pendingAction?()
        pendingAction = nil
    }

    nonisolated func adDidDismissFullScreenContent(_ ad: FullScreenPresentingAd) {
        Task { @MainActor in self.finishPresentation() }
    }

    nonisolated func ad(_ ad: FullScreenPresentingAd, didFailToPresentFullScreenContentWithError error: Error) {
        Task { @MainActor in self.finishPresentation() }
    }
}

extension UIApplication {
    static func topViewController() -> UIViewController? {
        let scene = shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first { $0.activationState == .foregroundActive }
        var top = scene?.windows.first(where: \.isKeyWindow)?.rootViewController
        while let presented = top?.presentedViewController { top = presented }
        return top
    }
}

// MARK: - Native ads

final class NativeAdModel: NSObject, ObservableObject, NativeAdLoaderDelegate {
    @Published var nativeAd: NativeAd?
    private var loader: AdLoader?

    func load() {
        guard loader == nil else { return }
        let loader = AdLoader(adUnitID: AdConfig.nativeID,
                              rootViewController: UIApplication.topViewController(),
                              adTypes: [.native],
                              options: nil)
        loader.delegate = self
        self.loader = loader
        loader.load(Request())
    }

    func adLoader(_ adLoader: AdLoader, didReceive nativeAd: NativeAd) {
        self.nativeAd = nativeAd
    }

    func adLoader(_ adLoader: AdLoader, didFailToReceiveAdWithError error: Error) {
        loader = nil
    }
}

/// One native ad slot in the feed. Collapses if no ad is available.
struct NativeAdCell: View {
    @StateObject private var model = NativeAdModel()

    var body: some View {
        Group {
            if let ad = model.nativeAd {
                NativeAdRepresentable(nativeAd: ad)
                    .frame(height: 330)
                    .clipShape(RoundedRectangle(cornerRadius: 18))
            }
        }
        .onAppear { model.load() }
    }
}

private struct NativeAdRepresentable: UIViewRepresentable {
    let nativeAd: NativeAd

    func makeUIView(context: Context) -> NativeAdContainer { NativeAdContainer() }

    func updateUIView(_ uiView: NativeAdContainer, context: Context) {
        uiView.configure(with: nativeAd)
    }
}

final class NativeAdContainer: NativeAdView {
    private let icon = UIImageView()
    private let headline = UILabel()
    private let badge = UILabel()
    private let media = MediaView()
    private let body = UILabel()
    private let cta = UIButton(type: .system)
    private let advertiser = UILabel()

    override init(frame: CGRect) {
        super.init(frame: frame)
        build()
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    private func build() {
        backgroundColor = UIColor(red: 0.08, green: 0.11, blue: 0.19, alpha: 1)

        icon.layer.cornerRadius = 10
        icon.clipsToBounds = true
        icon.contentMode = .scaleAspectFill

        headline.font = .systemFont(ofSize: 16, weight: .semibold)
        headline.textColor = .white
        headline.numberOfLines = 1

        badge.text = " Ad "
        badge.font = .systemFont(ofSize: 11, weight: .bold)
        badge.textColor = .white
        badge.backgroundColor = UIColor(red: 0.12, green: 0.48, blue: 1, alpha: 1)
        badge.layer.cornerRadius = 4
        badge.clipsToBounds = true
        badge.setContentHuggingPriority(.required, for: .horizontal)

        advertiser.font = .systemFont(ofSize: 12)
        advertiser.textColor = UIColor(white: 1, alpha: 0.6)

        let titleStack = UIStackView(arrangedSubviews: [headline, advertiser])
        titleStack.axis = .vertical
        titleStack.spacing = 2

        let top = UIStackView(arrangedSubviews: [icon, titleStack, badge])
        top.axis = .horizontal
        top.spacing = 10
        top.alignment = .center

        media.contentMode = .scaleAspectFit
        media.layer.cornerRadius = 12
        media.clipsToBounds = true

        body.font = .systemFont(ofSize: 14)
        body.textColor = UIColor(white: 1, alpha: 0.75)
        body.numberOfLines = 2

        var config = UIButton.Configuration.filled()
        config.baseBackgroundColor = UIColor(red: 0.12, green: 0.48, blue: 1, alpha: 1)
        config.baseForegroundColor = .white
        config.cornerStyle = .large
        cta.configuration = config
        cta.isUserInteractionEnabled = false // the SDK handles the tap

        let stack = UIStackView(arrangedSubviews: [top, media, body, cta])
        stack.axis = .vertical
        stack.spacing = 10
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)

        NSLayoutConstraint.activate([
            icon.widthAnchor.constraint(equalToConstant: 40),
            icon.heightAnchor.constraint(equalToConstant: 40),
            media.heightAnchor.constraint(equalToConstant: 150),
            cta.heightAnchor.constraint(equalToConstant: 40),
            stack.topAnchor.constraint(equalTo: topAnchor, constant: 14),
            stack.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 14),
            stack.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -14),
            stack.bottomAnchor.constraint(lessThanOrEqualTo: bottomAnchor, constant: -14)
        ])

        iconView = icon
        headlineView = headline
        advertiserView = advertiser
        mediaView = media
        bodyView = body
        callToActionView = cta
    }

    func configure(with ad: NativeAd) {
        headline.text = ad.headline
        body.text = ad.body
        body.isHidden = ad.body == nil
        advertiser.text = ad.advertiser
        advertiser.isHidden = ad.advertiser == nil
        icon.image = ad.icon?.image
        icon.isHidden = ad.icon == nil
        media.mediaContent = ad.mediaContent
        cta.configuration?.title = ad.callToAction
        cta.isHidden = ad.callToAction == nil
        nativeAd = ad
    }
}
