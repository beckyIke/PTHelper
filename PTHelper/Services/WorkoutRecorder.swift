import Foundation
import SwiftData

/// Records actual workout results, including runs started without a scheduled session.
/// Repeated saves update existing logs, so review edits never count the workout twice.
enum WorkoutRecorder {
    enum RecordingError: LocalizedError {
        case unfinished, changedRoutine

        var errorDescription: String? {
            switch self {
            case .unfinished: return "Finish or end the workout before saving its results."
            case .changedRoutine: return "The routine changed during this workout. Your progress has been kept for review."
            }
        }
    }

    static func save(_ player: RoutinePlayer, exercises: [RoutineExercise], session: ScheduledSession,
                     context: ModelContext, now: Date = Date()) throws {
        guard player.finished, !player.exercises.isEmpty else { throw RecordingError.unfinished }
        guard exercises.count == player.exercises.count, player.results.count == exercises.count,
              exercises.allSatisfy({ $0.exercise != nil }) else { throw RecordingError.changedRoutine }

        // Encode before touching the store, and validate that saved positions still refer to the same work.
        let data = try player.results.map { try JSONEncoder().encode($0) }
        for (index, re) in exercises.enumerated() {
            let plan = player.exercises[index]
            guard plan.name == re.exercise?.name, plan.sets == re.sets, plan.reps == re.reps,
                  plan.seconds == re.durationSeconds, plan.perSide == re.perSide else {
                throw RecordingError.changedRoutine
            }
            if let existing = session.logs.first(where: { $0.workoutExerciseIndex == index }),
               existing.exercise !== re.exercise { throw RecordingError.changedRoutine }
        }

        let previousCompletion = session.isCompleted
        let previousDate = session.completedAt
        let previousCheckpoint = session.workoutCheckpoint
        let completionDate = session.completedAt ?? now
        var inserted: [ExerciseLog] = []
        var updated: [LogSnapshot] = []
        var queueChange: ClinicalQueue.Change?
        do {
            for (index, re) in exercises.enumerated() {
                guard let exercise = re.exercise else { continue }
                let result = player.results[index]
                let plan = player.exercises[index]
                let log: ExerciseLog
                if let existing = session.logs.first(where: { $0.workoutExerciseIndex == index }) {
                    log = existing
                    updated.append(LogSnapshot(log))
                } else {
                    log = ExerciseLog(exercise: exercise, session: session, setsCompleted: 0, repsCompleted: 0)
                    context.insert(log)
                    inserted.append(log)
                }
                log.workoutExerciseIndex = index
                log.setsCompleted = result.completedSteps / plan.sides
                log.repsCompleted = plan.isTimed || result.completedSteps == 0 ? 0 : max(plan.reps, 1)
                log.durationSeconds = plan.isTimed && result.completedSteps > 0 ? plan.seconds : 0
                log.notes = result.notes
                log.painLevel = result.painLevel
                log.workoutResultData = data[index]
                log.completedAt = completionDate
            }
            session.isCompleted = true
            session.completedAt = completionDate
            session.workoutCheckpoint = nil
            queueChange = try ClinicalQueue.prepare(player, session: session, context: context, performedAt: completionDate)
            try context.save()
        } catch {
            queueChange?.undo(context: context)
            inserted.forEach {
                $0.session = nil
                $0.exercise = nil
                context.delete($0)
            }
            updated.forEach { $0.restore() }
            session.isCompleted = previousCompletion
            session.completedAt = previousDate
            session.workoutCheckpoint = previousCheckpoint
            throw error
        }
    }

    private struct LogSnapshot {
        let log: ExerciseLog
        let sets: Int
        let reps: Int
        let seconds: Int
        let notes: String
        let pain: Int
        let result: Data?
        let completedAt: Date

        init(_ log: ExerciseLog) {
            self.log = log
            sets = log.setsCompleted
            reps = log.repsCompleted
            seconds = log.durationSeconds
            notes = log.notes
            pain = log.painLevel
            result = log.workoutResultData
            completedAt = log.completedAt
        }

        func restore() {
            log.setsCompleted = sets
            log.repsCompleted = reps
            log.durationSeconds = seconds
            log.notes = notes
            log.painLevel = pain
            log.workoutResultData = result
            log.completedAt = completedAt
        }
    }
}
