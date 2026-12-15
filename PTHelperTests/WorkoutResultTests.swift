import Foundation
import SwiftData
import Testing
@testable import PTHelper

@MainActor
struct WorkoutResultTests {
    @Test func savedSkipRoundTripsWithoutCreditingWork() throws {
        let container = try ModelContainer(for: Exercise.self, Routine.self, RoutineExercise.self,
                                           ScheduledSession.self, ExerciseLog.self,
                                           configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        let context = container.mainContext
        let exercise = Exercise(name: "Balance", category: "Balance", bodyPart: "Ankle")
        let routine = Routine(name: "Daily balance")
        let session = ScheduledSession(routine: routine, scheduledDate: Date())
        context.insert(exercise); context.insert(routine); context.insert(session)
        let log = ExerciseLog(exercise: exercise, session: session, setsCompleted: 0, repsCompleted: 0)
        var result = WorkoutResult()
        result.outcome = .skipped
        result.reason = "Pain or discomfort"
        result.record("Skipped", reason: result.reason)
        log.workoutResultData = try JSONEncoder().encode(result)
        context.insert(log)
        session.isCompleted = true
        try context.save()
        let saved = try #require(context.fetch(FetchDescriptor<ExerciseLog>()).first)
        #expect(saved.workoutResult?.reason == "Pain or discomfort")
        #expect(saved.workoutResult?.history.count == 1)
        #expect(!saved.hasRecordedWork)
        #expect(!session.fullyCompleted)
        #expect(saved.resultSummary == "Skipped")
    }

    @Test func legacyLogsRetainTheirMeaning() {
        let exercise = Exercise(name: "Balance", category: "Balance", bodyPart: "Ankle")
        let log = ExerciseLog(exercise: exercise, setsCompleted: 2, repsCompleted: 0, durationSeconds: 30)
        #expect(log.workoutResult == nil)
        #expect(log.hasRecordedWork)
        #expect(log.resultSummary == "2 sets × 30s")
    }

    @Test func skippedLogsDoNotInflateExerciseCountsAndOneCompletedSideCountsItsActualReps() {
        let now = Date()
        let logs = [
            LogRecord(completedAt: now, exerciseName: "Skipped", setsCompleted: 0, repsCompleted: 0,
                      durationSeconds: 0, painLevel: 0, isPerformed: false),
            LogRecord(completedAt: now, exerciseName: "One side", setsCompleted: 0, repsCompleted: 12,
                      durationSeconds: 0, painLevel: 0, isPerformed: true, totalRepetitions: 12)
        ]
        let stats = ProgressStats(sessions: [], logs: logs, now: now)
        #expect(stats.exercisesThisMonth == 1)
        #expect(stats.repsThisMonth == 12)
        #expect(stats.personalRecords.isEmpty)
    }
}
