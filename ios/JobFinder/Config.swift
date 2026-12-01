import Foundation

enum Config {
    /// Your Cloudflare Pages URL (no trailing slash).
    static let baseURL = URL(string: "https://YOUR-PROJECT.pages.dev")!
    static let privacyURL = baseURL.appendingPathComponent("privacy.html")
    static let supportURL = baseURL.appendingPathComponent("support.html")
    static let termsURL = URL(string: "https://www.apple.com/legal/internet-services/itunes/dev/stdeula/")!
    static let manageSubscriptionsURL = URL(string: "https://apps.apple.com/account/subscriptions")!

    /// Create these two products in App Store Connect ($2.99/month, $14.99 lifetime).
    static let monthlyProductID = "com.yourcompany.jobfinder.premium.monthly"   // auto-renewable subscription
    static let lifetimeProductID = "com.yourcompany.jobfinder.premium.lifetime" // non-consumable

    /// Must match BGTaskSchedulerPermittedIdentifiers in Info.plist.
    static let refreshTaskID = "com.yourcompany.jobfinder.refresh"
}

enum AdConfig {
    #if DEBUG
    // Google's official test ad units
    static let nativeID = "ca-app-pub-3940256099942544/3986624511"
    static let interstitialID = "ca-app-pub-3940256099942544/4411468910"
    #else
    static let nativeID = "ca-app-pub-XXXXXXXXXXXXXXXX/NNNNNNNNNN"
    static let interstitialID = "ca-app-pub-XXXXXXXXXXXXXXXX/NNNNNNNNNN"
    #endif
}
