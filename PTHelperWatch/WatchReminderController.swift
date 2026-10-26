import SwiftUI
import WatchKit
import UserNotifications

final class WatchReminderController: WKUserNotificationHostingController<WatchReminderView> {
    override var body: WatchReminderView { WatchReminderView() }
}

struct WatchReminderView: View {
    var body: some View {
        VStack(spacing: 10) {
            Image(systemName: "figure.mind.and.body").font(.largeTitle).foregroundStyle(Color.ptAccent)
            Text("Time for your workout").font(.headline)
            Text("Start your scheduled exercises or snooze for 9 minutes.")
                .font(.footnote).foregroundStyle(.secondary).multilineTextAlignment(.center)
        }
    }
}
