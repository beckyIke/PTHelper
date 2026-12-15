import Foundation

/// A value-only copy of the personal schedule. Never transfers the phone's database or credentials.
nonisolated struct WatchSchedule: Codable, Equatable {
    var version = 1
    var deliveryID = UUID()
    var generatedAt: Date
    var accountID: UUID?
    var epoch: UUID
    var remindersEnabled: Bool
    var sessions: [WatchScheduledWorkout]
}

nonisolated struct WatchScheduledWorkout: Codable, Equatable, Identifiable {
    let id: UUID
    let scheduledDate: Date
    let name: String
    let exercises: [WatchExercise]
    var snoozedUntil: Date?
    var dismissed: Bool
    var phoneInProgress: Bool
    var watchRunID: UUID?
    /// Paused player state from the phone, present only when a handoff to the watch is available.
    var phoneCheckpoint: RoutinePlayer? = nil

    var plans: [WorkoutExercise] { exercises.map(\.plan) }
    var reminderDate: Date { snoozedUntil ?? scheduledDate }
}

nonisolated struct WatchExercise: Codable, Equatable, Identifiable {
    let sourceID: String
    let plan: WorkoutExercise
    let instructions: String
    let animationName: String?
    /// Opaque filename for a downsampled photo or still frame from a custom video.
    let imageKey: String?
    var generatedAnimationKey: String? = nil
    var id: Int { plan.id }
}

nonisolated struct WatchWorkoutCommand: Codable, Equatable, Identifiable {
    enum Action: String, Codable { case start, snooze, progress, finish }
    var id = UUID()
    let accountID: UUID
    let epoch: UUID
    let sessionID: UUID
    let scheduledDate: Date
    let plans: [WorkoutExercise]
    let exerciseIDs: [String]
    let action: Action
    let date: Date
    let runID: UUID?
    let sequence: Int
    let player: RoutinePlayer?
}

nonisolated struct WatchCommandReceipt: Codable, Equatable, Identifiable {
    let id: UUID
    let accepted: Bool
    let message: String?
}

nonisolated enum WatchWorkoutWire {
    static let schedule = "pthelper.watch.schedule"
    static let command = "pthelper.watch.command"
    static let receipt = "pthelper.watch.receipt"
    static let category = "WORKOUT_REMINDER"
    static let start = "START_WORKOUT"
    static let snooze = "SNOOZE_WORKOUT_9_MINUTES"
    static let prefix = "pthelper.workout."
    static let snoozeSeconds: TimeInterval = 9 * 60
    static func identifier(_ id: UUID) -> String { prefix + id.uuidString }
}

/// Elapsed seconds are consumed across timer callbacks, including a lowered wrist. Long gaps pause
/// the run instead of crediting an unattended workout after a terminated app or runtime expiration.
nonisolated struct WatchWorkoutClock {
    private(set) var lastDate: Date
    init(now: Date = Date()) { lastDate = now }
    mutating func reset(now: Date = Date()) { lastDate = now }
    mutating func advance(_ player: inout RoutinePlayer, now: Date, settings: WorkoutSettings) {
        guard player.isRunning else { lastDate = now; return }
        let elapsed = now.timeIntervalSince(lastDate)
        guard elapsed >= 0 else { lastDate = now; return }
        guard elapsed <= 30 else { player.pause(); lastDate = now; return }
        let seconds = Int(elapsed)
        guard seconds > 0 else { return }
        lastDate = lastDate.addingTimeInterval(Double(seconds))
        for _ in 0..<seconds { player.tick(settings: settings) }
    }
}
