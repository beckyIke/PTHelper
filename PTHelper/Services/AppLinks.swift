import Foundation

/// Public web pages the app links to. Keep these in sync with the App Store Connect metadata.
enum AppFeatures {
    /// Guest mode is hidden for the first App Store release. Set to true to bring back "Continue as Guest".
    static let guestModeEnabled = false
}

enum AppLinks {
    static let privacyPolicy = URL(string: "https://spotlily.com/privacy/pthelper.html")!
}
