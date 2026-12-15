import SwiftUI
import WatchKit

@main struct PTHelperWatchApp: App {
    @WKApplicationDelegateAdaptor(WatchApplicationDelegate.self) private var delegate
    @State private var store = WatchWorkoutStore.shared

    var body: some Scene {
        WindowGroup { WatchHomeView().environment(store) }
        WKNotificationScene(controller: WatchReminderController.self, category: WatchWorkoutWire.category)
    }
}

final class WatchApplicationDelegate: NSObject, WKApplicationDelegate {
    func applicationDidFinishLaunching() { _ = WatchWorkoutStore.shared }
}

extension Color {
    static let ptAccent = Color("AccentColor")
}
