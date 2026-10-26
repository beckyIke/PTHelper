import Foundation
import SwiftData

@Model final class ScheduledSession {
    var scheduledDate: Date
    var isCompleted: Bool
    var completedAt: Date?
    var workoutCheckpoint: Data? = nil
    // Optional defaults preserve existing stores; IDs are assigned once before scheduling an alert.
    var reminderID: UUID? = nil
    var reminderSnoozedUntil: Date? = nil
    var reminderSnoozedForDate: Date? = nil
    var reminderDismissedForDate: Date? = nil
    var watchWorkoutRunID: UUID? = nil
    var watchWorkoutSequence: Int? = nil
    var ownerID: UUID? = nil
    var clinicalSessionID: UUID? = nil
    var clinicalOccurrenceID: UUID? = nil
    var clinicalSource: String? = nil
    var clinicalCancelled: Bool? = nil
    var clinicalRevision: Int? = nil
    var clinicalSyncedRevision: Int? = nil
    var clinicalLastSubmission: Data? = nil

    var routine: Routine?

    @Relationship(deleteRule: .cascade, inverse: \ExerciseLog.session)
    var logs: [ExerciseLog] = []

    init(routine: Routine, scheduledDate: Date) {
        self.routine = routine
        self.ownerID = routine.ownerID
        self.scheduledDate = scheduledDate
        self.isCompleted = false
        if routine.clinicalAssignmentID != nil {
            clinicalSessionID = UUID()
            clinicalSource = "scheduled"
        }
    }
}

extension ScheduledSession {
    /// A finished session may contain skips or partial work; it isn't a fully completed routine.
    var fullyCompleted: Bool {
        isCompleted && logs.allSatisfy { $0.workoutResult.map { $0.outcome == .completed } ?? true }
    }
}
