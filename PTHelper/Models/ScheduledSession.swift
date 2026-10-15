import Foundation
import SwiftData

@Model final class ScheduledSession {
    var scheduledDate: Date
    var isCompleted: Bool
    var completedAt: Date?
    var workoutCheckpoint: Data? = nil
    var ownerID: UUID? = nil

    var routine: Routine?

    @Relationship(deleteRule: .cascade, inverse: \ExerciseLog.session)
    var logs: [ExerciseLog] = []

    init(routine: Routine, scheduledDate: Date) {
        self.routine = routine
        self.ownerID = routine.ownerID
        self.scheduledDate = scheduledDate
        self.isCompleted = false
    }
}

extension ScheduledSession {
    /// A finished session may contain skips or partial work; it isn't a fully completed routine.
    var fullyCompleted: Bool {
        isCompleted && logs.allSatisfy { $0.workoutResult.map { $0.outcome == .completed } ?? true }
    }
}
