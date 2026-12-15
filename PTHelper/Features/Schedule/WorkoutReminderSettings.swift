import SwiftUI
import SwiftData
internal import Combine

struct WorkoutReminderSettings: View {
    @Environment(\.openURL) private var openURL
    @State private var reminders = WorkoutReminders.shared

    var body: some View {
        Section {
            Toggle("Workout reminders", isOn: Binding(
                get: { reminders.isEnabled },
                set: { enabled in Task { await reminders.setEnabled(enabled) } }
            ))
            .tint(.ptAccent)
            .disabled(reminders.isUpdating)
            if reminders.authorization == .denied {
                Button("Enable Notifications in Settings") {
                    if let url = URL(string: UIApplication.openNotificationSettingsURLString) { openURL(url) }
                }
                .foregroundStyle(Color.ptAccent)
            }
            if let error = reminders.errorMessage {
                Text(error).font(.caption).foregroundStyle(.red)
                Button("Retry reminders") { Task { await reminders.refresh() } }
            }
            if WatchCompanion.shared.isInstalled {
                Label(WatchCompanion.shared.handlesReminders ? "Reminders on Apple Watch" : "Apple Watch connected",
                      systemImage: "applewatch")
                Text("Open PTHelper on your watch to enable watch reminders and sync your scheduled workouts.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            if let error = WatchCompanion.shared.errorMessage {
                Text(error).font(.caption).foregroundStyle(.red)
                Button("Retry watch sync") { Task { await reminders.refresh() } }
            }
        } header: {
            PTSectionHeader("Reminders")
        } footer: {
            Text("Get an alert when a scheduled workout is due. Press and hold the notification to start your workout or snooze for 9 minutes.")
        }
        .ptGlassRow()
    }
}

/// Watches the entire personal schedule, including changes made outside the Schedule tab.
struct WorkoutReminderObserver: View {
    @Environment(AuthViewModel.self) private var authVM
    @Environment(\.scenePhase) private var scenePhase
    @Query private var sessions: [ScheduledSession]
    @Query private var routines: [Routine]

    private struct State: Equatable {
        let id: PersistentIdentifier
        let date: Date
        let completed: Bool
        let accessible: Bool
        let hasExercises: Bool
        let reminderID: UUID?
        let snoozedUntil: Date?
        let dismissedForDate: Date?
        let routineState: String
        let phoneInProgress: Bool
    }

    private var schedule: [State] {
        sessions.map {
            State(id: $0.persistentModelID, date: $0.scheduledDate, completed: $0.isCompleted,
                  accessible: $0.isAccessible(to: authVM.exerciseOwnerID) && $0.clinicalCancelled != true
                    && $0.routine?.clinicalAssignmentID == nil,
                  hasExercises: !($0.routine?.exercises.isEmpty ?? true), reminderID: $0.reminderID,
                  snoozedUntil: $0.reminderSnoozedUntil, dismissedForDate: $0.reminderDismissedForDate,
                  routineState: $0.routine.map { String(describing: WatchWorkoutSync.exercises($0)) + $0.name } ?? "",
                  phoneInProgress: $0.workoutCheckpoint != nil && $0.watchWorkoutRunID == nil)
        }
    }

    var body: some View {
        Color.clear.frame(width: 0, height: 0)
            .onChange(of: authVM.exerciseOwnerID, initial: true) { _, owner in
                WorkoutReminders.shared.activate(ownerID: owner)
            }
            .onChange(of: schedule, initial: true) { _, _ in
                Task { await WorkoutReminders.shared.refresh() }
            }
            .onChange(of: routines.map { "\($0.persistentModelID)/\($0.exercises.count)" }) { _, _ in
                Task { await WorkoutReminders.shared.refresh() }
            }
            .onChange(of: scenePhase) { _, phase in
                if phase == .active { Task { await WorkoutReminders.shared.refresh() } }
            }
            .onReceive(NotificationCenter.default.publisher(for: UIApplication.significantTimeChangeNotification)) { _ in
                Task { await WorkoutReminders.shared.refresh() }
            }
    }
}
