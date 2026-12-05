import Foundation
import SwiftData

@Model final class ExerciseLog {
    var completedAt: Date
    var setsCompleted: Int
    var repsCompleted: Int
    var durationSeconds: Int
    var notes: String
    var painLevel: Int // 0–10, 0 = no pain
    /// Optional for lightweight migration of existing logs. Older logs retain their original meaning.
    var workoutResultData: Data? = nil
    /// Position in the recorded workout, so saving review edits updates the same log.
    /// Optional to preserve existing stores and logs created outside a routine.
    var workoutExerciseIndex: Int? = nil
    var ownerID: UUID? = nil
    /// The exercise's name, kept when the exercise itself is deleted so history still reads correctly.
    var exerciseNameSnapshot: String? = nil

    var displayExerciseName: String { exercise?.name ?? exerciseNameSnapshot ?? "Unknown" }

    var exercise: Exercise?
    var session: ScheduledSession?

    init(
        exercise: Exercise,
        session: ScheduledSession? = nil,
        setsCompleted: Int,
        repsCompleted: Int,
        durationSeconds: Int = 0,
        notes: String = "",
        painLevel: Int = 0
    ) {
        self.exercise = exercise
        self.session = session
        self.ownerID = session?.ownerID ?? exercise.ownerID
        self.setsCompleted = setsCompleted
        self.repsCompleted = repsCompleted
        self.durationSeconds = durationSeconds
        self.notes = notes
        self.painLevel = painLevel
        self.completedAt = Date()
    }
}

extension ExerciseLog {
    var workoutResult: WorkoutResult? {
        guard let workoutResultData else { return nil }
        return try? JSONDecoder().decode(WorkoutResult.self, from: workoutResultData)
    }

    var hasRecordedWork: Bool {
        workoutResult.map { $0.hasWork } ?? (setsCompleted > 0 || durationSeconds > 0)
    }

    var resultSummary: String {
        guard let result = workoutResult else {
            return durationSeconds > 0 && repsCompleted == 0
                ? "\(setsCompleted) sets × \(durationSeconds)s"
                : "\(setsCompleted) sets × \(repsCompleted) reps"
        }
        if !result.hasWork { return result.outcome.rawValue }
        let work = repsCompleted > 0
            ? "\(result.completedSteps * repsCompleted) reps"
            : "\(result.activeSeconds)s active"
        return "\(result.outcome.rawValue) · \(work)"
    }
}
