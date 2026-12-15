import Foundation
import SwiftData
import Testing
import UserNotifications
@testable import PTHelper

@MainActor
struct WorkoutReminderTests {
    private let container: ModelContainer
    private let context: ModelContext
    private let defaults: UserDefaults
    private let client = FakeWorkoutNotifications()
    private let clock: ReminderClock
    private let owner = UUID()
    private let routine: Routine
    private let reminders: WorkoutReminders

    init() throws {
        container = try ModelContainer(
            for: Exercise.self, Routine.self, RoutineExercise.self, ScheduledSession.self, ExerciseLog.self,
            configurations: ModelConfiguration(isStoredInMemoryOnly: true)
        )
        context = container.mainContext
        defaults = UserDefaults(suiteName: "pthelper.reminder.tests." + UUID().uuidString)!
        let testClock = ReminderClock()
        clock = testClock
        reminders = WorkoutReminders(client: client, defaults: defaults, now: { testClock.date })
        routine = Routine(name: "Private recovery plan")
        routine.ownerID = owner
        context.insert(routine)
        let exercise = Exercise(name: "Private exercise", description: "", category: "", bodyPart: "")
        context.insert(exercise)
        let item = RoutineExercise(exercise: exercise, sets: 1, reps: 1)
        item.routine = routine
        context.insert(item)
        reminders.configure(context: context)
        reminders.activate(ownerID: owner)
    }

    private func session(after seconds: TimeInterval = 60) throws -> ScheduledSession {
        let session = ScheduledSession(routine: routine, scheduledDate: clock.date.addingTimeInterval(seconds))
        context.insert(session)
        try context.save()
        return session
    }

    @Test func schedulesOnceWithStableIDAndGenericContent() async throws {
        let session = try session()
        await reminders.setEnabled(true)
        let id = try #require(session.reminderID)
        let request = try #require(client.pending[WorkoutReminders.identifier(id)])
        #expect(request.content.categoryIdentifier == WorkoutReminders.category)
        #expect(!request.content.body.contains(routine.name))
        #expect(Set(request.content.userInfo.keys.compactMap { $0 as? String }) == ["session_id", "scheduled_at", "fire_at"])
        #expect((request.trigger as? UNCalendarNotificationTrigger)?.nextTriggerDate() != nil)
        await reminders.refresh()
        #expect(client.addCount == 1)
        #expect(session.reminderID == id)
    }

    @Test func snoozesFromButtonPressAndPreservesTheWorkoutScheduleAcrossRelaunch() async throws {
        let session = try session()
        await reminders.setEnabled(true)
        let id = WorkoutReminders.identifier(try #require(session.reminderID))
        let removed = client.pending.removeValue(forKey: id)
        let original = try #require(removed)
        client.delivered = [original]
        let due = session.scheduledDate
        clock.date = due.addingTimeInterval(120)
        await reminders.handle(action: WorkoutReminders.snoozeAction, request: original)
        let snoozed = try #require(client.pending[id])
        #expect((snoozed.trigger as? UNTimeIntervalNotificationTrigger)?.timeInterval == 540)
        #expect(session.reminderSnoozedUntil == clock.date.addingTimeInterval(540))
        #expect(session.scheduledDate == due)
        #expect(reminders.requestedWorkoutID == nil)
        #expect(client.delivered.isEmpty)

        let restored = WorkoutReminders(client: client, defaults: defaults, now: { clock.date })
        restored.configure(context: context)
        await restored.refresh()
        #expect(restored.isEnabled)
        #expect(client.pending.count == 1)
        #expect(client.addCount == 2)
    }

    @Test func repeatedSnoozesReplaceTheExistingAlert() async throws {
        let session = try session()
        await reminders.setEnabled(true)
        let id = WorkoutReminders.identifier(try #require(session.reminderID))
        let original = try #require(client.pending[id])
        await reminders.handle(action: WorkoutReminders.snoozeAction, request: original)
        clock.date = clock.date.addingTimeInterval(15)
        await reminders.handle(action: WorkoutReminders.snoozeAction, request: original)
        #expect(client.pending.count == 1)
        #expect(session.reminderSnoozedUntil == clock.date.addingTimeInterval(540))
    }

    @Test func startActionRoutesToTheSessionAndCancelsItsReminder() async throws {
        let session = try session()
        await reminders.setEnabled(true)
        let id = try #require(session.reminderID)
        let request = try #require(client.pending[WorkoutReminders.identifier(id)])
        await reminders.handle(action: WorkoutReminders.startAction, request: request)
        #expect(reminders.requestedWorkoutID == id)
        #expect(client.pending.isEmpty)
        #expect(session.reminderDismissedForDate == session.scheduledDate)
        await reminders.refresh()
        #expect(client.pending.isEmpty)
        reminders.consumeWorkoutRequest()
        #expect(reminders.requestedWorkoutID == nil)
    }

    @Test func startingFromInsideTheAppAlsoCancelsASnoozedAlert() async throws {
        let session = try session()
        await reminders.setEnabled(true)
        let id = WorkoutReminders.identifier(try #require(session.reminderID))
        await reminders.handle(action: WorkoutReminders.snoozeAction, request: try #require(client.pending[id]))
        reminders.workoutStarted(session)
        await reminders.refresh()
        #expect(client.pending.isEmpty)
        #expect(session.reminderSnoozedUntil == nil)
    }

    @Test func completingDeletingAndCancellingSessionsRemovesPendingAndDeliveredAlerts() async throws {
        let completed = try session()
        let deleted = try session(after: 120)
        let cancelled = try session(after: 180)
        await reminders.setEnabled(true)
        let completedID = try #require(completed.reminderID)
        let stale = try #require(client.pending[WorkoutReminders.identifier(completedID)])
        client.delivered = [stale]
        completed.isCompleted = true
        context.delete(deleted)
        cancelled.clinicalCancelled = true
        try context.save()
        await reminders.refresh()
        #expect(client.pending.isEmpty)
        #expect(client.delivered.isEmpty)
        await reminders.handle(action: WorkoutReminders.snoozeAction, request: stale)
        #expect(client.pending.isEmpty)
        #expect(reminders.requestedWorkoutID == nil)
    }

    @Test func reschedulingClearsSnoozeAndRejectsActionsFromTheOldAlert() async throws {
        let session = try session()
        await reminders.setEnabled(true)
        let id = WorkoutReminders.identifier(try #require(session.reminderID))
        let original = try #require(client.pending[id])
        await reminders.handle(action: WorkoutReminders.snoozeAction, request: original)
        session.scheduledDate = clock.date.addingTimeInterval(3600)
        try context.save()
        await reminders.refresh()
        #expect(session.reminderSnoozedUntil == nil)
        #expect(client.pending[id]?.content.userInfo["fire_at"] as? Double == session.scheduledDate.timeIntervalSince1970)
        await reminders.handle(action: WorkoutReminders.startAction, request: original)
        #expect(reminders.requestedWorkoutID == nil)
        #expect(client.pending.count == 1)
    }

    @Test func deniedPermissionAndPermissionRevocationScheduleNothing() async throws {
        _ = try session()
        client.status = .denied
        await reminders.setEnabled(true)
        #expect(!reminders.isEnabled)
        #expect(reminders.authorization == .denied)
        #expect(client.pending.isEmpty)
        client.status = .authorized
        await reminders.setEnabled(true)
        #expect(client.pending.count == 1)
        client.status = .denied
        await reminders.refresh()
        #expect(client.pending.isEmpty)
    }

    @Test func disablingAndSigningOutCancelAlertsButPreserveTheAccountPreference() async throws {
        let session = try session()
        await reminders.setEnabled(true)
        let sessionID = try #require(session.reminderID)
        let request = try #require(client.pending[WorkoutReminders.identifier(sessionID)])
        await reminders.setEnabled(false)
        #expect(client.pending.isEmpty)
        await reminders.handle(action: WorkoutReminders.snoozeAction, request: request)
        #expect(client.pending.isEmpty)
        await reminders.setEnabled(true)
        reminders.deactivate()
        await reminders.refresh()
        #expect(client.pending.isEmpty)
        reminders.activate(ownerID: owner)
        await reminders.refresh()
        #expect(reminders.isEnabled)
        #expect(client.pending.count == 1)
    }

    @Test func accountChangesAndOrphanedRoutinesCannotExposeOrStartPrivateWorkouts() async throws {
        let session = try session()
        await reminders.setEnabled(true)
        let sessionID = try #require(session.reminderID)
        let request = try #require(client.pending[WorkoutReminders.identifier(sessionID)])
        reminders.activate(ownerID: UUID())
        await reminders.setEnabled(true)
        #expect(client.pending.isEmpty)
        await reminders.handle(action: WorkoutReminders.startAction, request: request)
        #expect(reminders.requestedWorkoutID == nil)
        reminders.activate(ownerID: owner)
        context.delete(routine)
        try context.save()
        await reminders.refresh()
        #expect(client.pending.isEmpty)
    }

    @Test func rollingQueueKeepsNearestWorkoutsWithoutRemovingOtherNotifications() async throws {
        for i in 1...70 { _ = try session(after: TimeInterval(i * 60)) }
        let content = UNMutableNotificationContent()
        let unrelated = UNNotificationRequest(identifier: "other-feature", content: content,
            trigger: UNTimeIntervalNotificationTrigger(timeInterval: 300, repeats: false))
        client.pending[unrelated.identifier] = unrelated
        await reminders.setEnabled(true)
        #expect(client.pending.count == 64)
        #expect(client.pending["other-feature"] != nil)
        let latest = client.pending.values.compactMap { $0.content.userInfo["fire_at"] as? Double }.max()
        #expect(latest == clock.date.addingTimeInterval(63 * 60).timeIntervalSince1970)
    }

    @Test func notificationFailureIsReportedAndCanBeRetried() async throws {
        _ = try session()
        client.failAdds = true
        await reminders.setEnabled(true)
        #expect(reminders.errorMessage != nil)
        client.failAdds = false
        await reminders.refresh()
        #expect(client.pending.count == 1)
        #expect(reminders.errorMessage == nil)
    }
}

@MainActor private final class ReminderClock {
    var date = Date(timeIntervalSince1970: 1_900_000_000)
}

@MainActor private final class FakeWorkoutNotifications: WorkoutNotificationClient {
    var status: UNAuthorizationStatus = .authorized
    var pending: [String: UNNotificationRequest] = [:]
    var delivered: [UNNotificationRequest] = []
    var addCount = 0
    var failAdds = false
    func authorizationStatus() async -> UNAuthorizationStatus { status }
    func requestAuthorization() async throws -> Bool { status = .authorized; return true }
    func pendingRequests() async -> [UNNotificationRequest] { Array(pending.values) }
    func deliveredRequests() async -> [UNNotificationRequest] { delivered }
    func add(_ request: UNNotificationRequest) async throws {
        if failAdds { throw NSError(domain: "Test", code: 1) }
        pending[request.identifier] = request
        addCount += 1
    }
    func removePending(_ identifiers: [String]) { identifiers.forEach { pending.removeValue(forKey: $0) } }
    func removeDelivered(_ identifiers: [String]) { delivered.removeAll { identifiers.contains($0.identifier) } }
}
