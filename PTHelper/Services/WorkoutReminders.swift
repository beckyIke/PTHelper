import Foundation
import SwiftData
import Observation
import UserNotifications

@MainActor
protocol WorkoutNotificationClient {
    func authorizationStatus() async -> UNAuthorizationStatus
    func requestAuthorization() async throws -> Bool
    func pendingRequests() async -> [UNNotificationRequest]
    func deliveredRequests() async -> [UNNotificationRequest]
    func add(_ request: UNNotificationRequest) async throws
    func removePending(_ identifiers: [String])
    func removeDelivered(_ identifiers: [String])
}

@MainActor
final class SystemWorkoutNotifications: WorkoutNotificationClient {
    private let center = UNUserNotificationCenter.current()
    // UNUserNotificationCenter holds its delegate weakly.
    private let delegate = WorkoutNotificationDelegate()

    init() {
        center.delegate = delegate
        center.setNotificationCategories([UNNotificationCategory(
            identifier: WorkoutReminders.category,
            actions: [
                UNNotificationAction(identifier: WorkoutReminders.startAction,
                                     title: "Start Workout", options: [.foreground]),
                UNNotificationAction(identifier: WorkoutReminders.snoozeAction,
                                     title: "Snooze 9 Minutes", options: []),
            ], intentIdentifiers: [], options: []
        )])
    }

    func authorizationStatus() async -> UNAuthorizationStatus { await center.notificationSettings().authorizationStatus }
    func requestAuthorization() async throws -> Bool { try await center.requestAuthorization(options: [.alert, .sound]) }
    func pendingRequests() async -> [UNNotificationRequest] { await center.pendingNotificationRequests() }
    func deliveredRequests() async -> [UNNotificationRequest] { await center.deliveredNotifications().map(\.request) }
    func add(_ request: UNNotificationRequest) async throws { try await center.add(request) }
    func removePending(_ identifiers: [String]) { center.removePendingNotificationRequests(withIdentifiers: identifiers) }
    func removeDelivered(_ identifiers: [String]) { center.removeDeliveredNotifications(withIdentifiers: identifiers) }
}

private final class WorkoutNotificationDelegate: NSObject, UNUserNotificationCenterDelegate {
    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        Task { @MainActor in
            let show = WorkoutReminders.shared.canHandle(request: notification.request)
            completionHandler(show ? [.banner, .list, .sound] : [])
        }
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse,
        withCompletionHandler completionHandler: @escaping () -> Void) {
        Task { @MainActor in
            await WorkoutReminders.shared.handle(action: response.actionIdentifier, request: response.notification.request)
            // Finish only after the replacement snooze notification has been submitted to iOS.
            completionHandler()
        }
    }
}

/// Owns device-local reminders for the personal/guest Schedule store. Clinic care uses a separate,
/// authenticated store and is deliberately never opened by a background notification action.
@Observable @MainActor
final class WorkoutReminders {
    static let shared = WorkoutReminders(client: SystemWorkoutNotifications())
    static let category = "WORKOUT_REMINDER"
    static let startAction = "START_WORKOUT"
    static let snoozeAction = "SNOOZE_WORKOUT_9_MINUTES"
    static let prefix = "pthelper.workout."
    static let snoozeInterval: TimeInterval = 9 * 60

    private(set) var isEnabled = false
    private(set) var authorization: UNAuthorizationStatus = .notDetermined
    private(set) var isUpdating = false
    private(set) var requestedWorkoutID: UUID?
    var errorMessage: String?

    private let client: any WorkoutNotificationClient
    private let defaults: UserDefaults
    private let now: () -> Date
    private var context: ModelContext?
    private var ownerID: UUID?
    private var isActive = false
    private var revision = 0
    private var refreshTask: Task<Void, Never>?
    private static let activeOwnerKey = "pthelper.reminders.activeOwner"

    init(client: any WorkoutNotificationClient, defaults: UserDefaults = .standard,
         now: @escaping () -> Date = Date.init) {
        self.client = client
        self.defaults = defaults
        self.now = now
        if let value = defaults.string(forKey: Self.activeOwnerKey), let id = UUID(uuidString: value) {
            ownerID = id
            isActive = true
            isEnabled = defaults.bool(forKey: Self.preferenceKey(id))
        }
    }

    static func identifier(_ id: UUID) -> String { prefix + id.uuidString }
    private static func preferenceKey(_ owner: UUID) -> String { "pthelper.reminders.enabled." + owner.uuidString }

    func configure(context: ModelContext) { self.context = context }

    func activate(ownerID: UUID?) {
        guard let ownerID else { deactivate(); return }
        if self.ownerID != ownerID { requestedWorkoutID = nil }
        self.ownerID = ownerID
        WatchCompanion.shared.activate(accountID: ownerID)
        isActive = true
        defaults.set(ownerID.uuidString, forKey: Self.activeOwnerKey)
        isEnabled = defaults.bool(forKey: Self.preferenceKey(ownerID))
        enqueueRefresh()
    }

    func deactivate() {
        WatchCompanion.shared.activate(accountID: nil)
        isActive = false
        ownerID = nil
        isEnabled = false
        requestedWorkoutID = nil
        defaults.removeObject(forKey: Self.activeOwnerKey)
        enqueueRefresh()
    }

    func setEnabled(_ enabled: Bool) async {
        guard let ownerID, !isUpdating else { return }
        isUpdating = true
        errorMessage = nil
        defer { isUpdating = false }
        if enabled {
            do {
                let status = await client.authorizationStatus()
                if status == .notDetermined, !(try await client.requestAuthorization()) {
                    authorization = await client.authorizationStatus()
                    return
                }
                authorization = await client.authorizationStatus()
                guard Self.permitsNotifications(authorization) else { return }
            } catch {
                errorMessage = "Couldn’t enable reminders. Please try again."
                return
            }
        }
        // An account switch while the permission sheet was open must not enable the new account.
        guard self.ownerID == ownerID, isActive else { return }
        isEnabled = enabled
        defaults.set(enabled, forKey: Self.preferenceKey(ownerID))
        await refresh()
    }

    private static func permitsNotifications(_ status: UNAuthorizationStatus) -> Bool {
        status == .authorized || status == .provisional || status == .ephemeral
    }

    func refresh() async {
        enqueueRefresh()
        await refreshTask?.value
    }

    // Serialize updates across SwiftUI query changes, permission changes and background actions.
    // A change during an awaited system call is reconciled again before the task finishes.
    private func enqueueRefresh() {
        revision += 1
        guard refreshTask == nil else { return }
        refreshTask = Task { @MainActor [weak self] in
            guard let self else { return }
            while true {
                let currentRevision = revision
                await reconcile(revision: currentRevision)
                if currentRevision == revision { break }
            }
            refreshTask = nil
        }
    }

    private func eligible(_ session: ScheduledSession) -> Bool {
        isActive && session.isAccessible(to: ownerID) && !session.isCompleted
            && session.clinicalCancelled != true && session.routine?.clinicalAssignmentID == nil
            && session.routine != nil && !(session.routine?.exercises.isEmpty ?? true)
    }

    private func sessions() throws -> [ScheduledSession] {
        guard let context else { return [] }
        return try context.fetch(FetchDescriptor<ScheduledSession>()).filter(eligible)
    }

    private func reconcile(revision currentRevision: Int) async {
        authorization = await client.authorizationStatus()
        let pending = await client.pendingRequests()
        let delivered = await client.deliveredRequests()
        guard currentRevision == revision else { return }
        errorMessage = nil
        do {
            let sessions = try sessions()
            var changed = false
            for session in sessions {
                if session.reminderID == nil { session.reminderID = UUID(); changed = true }
                if session.reminderSnoozedForDate != nil, session.reminderSnoozedForDate != session.scheduledDate {
                    session.reminderSnoozedUntil = nil
                    session.reminderSnoozedForDate = nil
                    changed = true
                }
            }
            if changed { try context?.save() }
            let enabled = isEnabled && Self.permitsNotifications(authorization)
            let currentTime = now()
            WatchCompanion.shared.publish(sessions: sessions, remindersEnabled: enabled, now: currentTime)
            let available = enabled ? sessions.filter { $0.reminderDismissedForDate != $0.scheduledDate } : []
            let validIDs = Set(available.compactMap(\.reminderID).map(Self.identifier))
            let candidates = available.compactMap { session -> (ScheduledSession, Date)? in
                let date = session.reminderSnoozedUntil ?? session.scheduledDate
                return date > currentTime ? (session, date) : nil
            }.sorted { $0.1 < $1.1 }
            // iOS keeps at most 64 pending local alerts. Leave other app notifications untouched.
            let otherCount = pending.filter { !$0.identifier.hasPrefix(Self.prefix) }.count
            let selected = Array(candidates.filter { !WatchCompanion.shared.ownsReminder(for: $0.0) }
                .prefix(max(0, 64 - otherCount)))
            let plannedIDs = Set(selected.compactMap { $0.0.reminderID }.map(Self.identifier))
            client.removePending(pending.filter { $0.identifier.hasPrefix(Self.prefix) && !plannedIDs.contains($0.identifier) }.map(\.identifier))
            // Leave an overdue, delivered alert visible so it can still be snoozed. Remove alerts for
            // deleted, completed, started, inaccessible or rescheduled sessions.
            let dates = Dictionary(uniqueKeysWithValues: available.compactMap { session in
                session.reminderID.map { (Self.identifier($0), session.scheduledDate.timeIntervalSince1970) }
            })
            client.removeDelivered(delivered.filter { request in
                request.identifier.hasPrefix(Self.prefix) && (!validIDs.contains(request.identifier)
                    || request.content.userInfo["scheduled_at"] as? Double != dates[request.identifier])
            }.map(\.identifier))
            for (session, date) in selected {
                guard currentRevision == revision, let id = session.reminderID else { return }
                let identifier = Self.identifier(id)
                if let existing = pending.first(where: { $0.identifier == identifier }),
                   existing.content.userInfo["fire_at"] as? Double == date.timeIntervalSince1970,
                   existing.content.userInfo["scheduled_at"] as? Double == session.scheduledDate.timeIntervalSince1970 { continue }
                let content = UNMutableNotificationContent()
                content.title = "Time for your workout"
                content.body = "Your scheduled workout is ready. Start now or snooze for 9 minutes."
                content.sound = .default
                content.categoryIdentifier = Self.category
                // Generic lock-screen text and an opaque ID; no routine names or medical details.
                content.userInfo = ["session_id": id.uuidString, "scheduled_at": session.scheduledDate.timeIntervalSince1970,
                                    "fire_at": date.timeIntervalSince1970]
                let trigger: UNNotificationTrigger
                if session.reminderSnoozedUntil != nil {
                    trigger = UNTimeIntervalNotificationTrigger(timeInterval: max(1, date.timeIntervalSince(now())), repeats: false)
                } else {
                    let components = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute, .second, .timeZone], from: date)
                    trigger = UNCalendarNotificationTrigger(dateMatching: components, repeats: false)
                }
                try await client.add(UNNotificationRequest(identifier: identifier, content: content, trigger: trigger))
            }
        } catch {
            errorMessage = "Some workout reminders couldn’t be updated. Please try again."
        }
    }

    private func session(for request: UNNotificationRequest) -> ScheduledSession? {
        guard isEnabled, let value = request.content.userInfo["session_id"] as? String,
              let id = UUID(uuidString: value), request.identifier == Self.identifier(id),
              let session = try? sessions().first(where: { $0.reminderID == id }),
              session.reminderDismissedForDate != session.scheduledDate,
              request.content.userInfo["scheduled_at"] as? Double == session.scheduledDate.timeIntervalSince1970 else { return nil }
        return session
    }

    func canHandle(request: UNNotificationRequest) -> Bool { session(for: request) != nil }

    func handle(action: String, request: UNNotificationRequest) async {
        guard let session = session(for: request) else {
            client.removeDelivered([request.identifier])
            await refresh()
            return
        }
        if action == Self.snoozeAction {
            let oldDate = session.reminderSnoozedUntil
            let oldSchedule = session.reminderSnoozedForDate
            session.reminderSnoozedUntil = now().addingTimeInterval(Self.snoozeInterval)
            session.reminderSnoozedForDate = session.scheduledDate
            do {
                try context?.save()
                client.removeDelivered([request.identifier])
                await refresh()
            } catch {
                session.reminderSnoozedUntil = oldDate
                session.reminderSnoozedForDate = oldSchedule
                errorMessage = "Couldn’t snooze your workout. Please try again."
            }
        } else if action == Self.startAction || action == UNNotificationDefaultActionIdentifier {
            requestedWorkoutID = session.reminderID
            workoutStarted(session)
            await refresh()
        }
    }

    func workoutStarted(_ session: ScheduledSession) {
        // Opening the phone player takes control; delayed watch writes can no longer replace its work.
        session.watchWorkoutRunID = nil
        session.watchWorkoutSequence = nil
        guard let id = session.reminderID else { return }
        session.reminderDismissedForDate = session.scheduledDate
        session.reminderSnoozedUntil = nil
        session.reminderSnoozedForDate = nil
        try? session.modelContext?.save()
        client.removePending([Self.identifier(id)])
        client.removeDelivered([Self.identifier(id)])
        enqueueRefresh()
    }

    func consumeWorkoutRequest() { requestedWorkoutID = nil }
}
