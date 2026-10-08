import Foundation
import SwiftData
import Testing
@testable import PTHelper

@MainActor
struct WorkoutRecorderTests {
    private let container: ModelContainer
    private let context: ModelContext
    private let routine: Routine
    private let entries: [RoutineExercise]
    private let now = Date(timeIntervalSince1970: 1_791_504_000)

    init() throws {
        let container = try ModelContainer(for: Exercise.self, Routine.self, RoutineExercise.self,
                                           ScheduledSession.self, ExerciseLog.self,
                                           configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        self.container = container
        let context = container.mainContext
        self.context = context
        context.autosaveEnabled = false
        let routine = Routine(name: "Manual workout")
        self.routine = routine
        let exercise = Exercise(name: "Balance", category: "Balance", bodyPart: "Ankle",
                                defaultSets: 1, defaultReps: 0, defaultDurationSeconds: 2)
        context.insert(exercise)
        context.insert(routine)
        // The same exercise may appear more than once; each entry must get its own result.
        entries = (0..<2).map { index in
            let entry = RoutineExercise(exercise: exercise, sets: 1, reps: 0,
                                        durationSeconds: 2, order: index)
            entry.routine = routine
            context.insert(entry)
            return entry
        }
    }

    private func player(completed: Bool = true) -> RoutinePlayer {
        var player = RoutinePlayer(exercises: entries.enumerated().map { index, entry in
            WorkoutExercise(id: index, name: entry.exercise!.name, sets: entry.sets, reps: entry.reps,
                            seconds: entry.durationSeconds, perSide: entry.perSide)
        })
        if completed {
            player.resume()
            for _ in 0..<20 { player.tick(settings: WorkoutSettings(setBreak: 0, exerciseBreak: 0)) }
        }
        return player
    }

    @Test func completedUnscheduledWorkoutPersistsAndCountsInProgress() throws {
        let launch = WorkoutLauncher.start(routine, context: context, now: now)
        #expect(launch.isAdHoc)
        let completed = player()
        #expect(completed.allCompleted)
        try WorkoutRecorder.save(completed, exercises: entries, session: launch.session, context: context, now: now)
        WorkoutLauncher.finish(launch, context: context)

        let reloaded = ModelContext(container)
        let sessions = try reloaded.fetch(FetchDescriptor<ScheduledSession>())
        let logs = try reloaded.fetch(FetchDescriptor<ExerciseLog>())
        let session = try #require(sessions.first)
        #expect(sessions.count == 1)
        #expect(session.fullyCompleted)
        #expect(session.completedAt == now)
        #expect(session.workoutCheckpoint == nil)
        #expect(logs.count == 2)
        #expect(Set(logs.compactMap(\.workoutExerciseIndex)) == [0, 1])
        #expect(logs.allSatisfy { $0.workoutResult?.activeSeconds == 2 && $0.hasRecordedWork })
        let stats = ProgressStats(sessions: sessions.map {
            SessionRecord(scheduledDate: $0.scheduledDate, isCompleted: $0.fullyCompleted, completedAt: $0.completedAt)
        }, logs: logs.map {
            LogRecord(completedAt: $0.completedAt, exerciseName: $0.exercise!.name,
                      setsCompleted: $0.setsCompleted, repsCompleted: $0.repsCompleted,
                      durationSeconds: $0.durationSeconds, painLevel: $0.painLevel)
        }, now: now)
        #expect(stats.sessionsThisMonth == 1)
        #expect(stats.exercisesThisMonth == 2)
        #expect(stats.perfectDaysThisWeek == 1)
    }

    @Test func reviewEditsAndRepeatedSavesDoNotDuplicateWorkoutOrChangeCompletionDate() throws {
        let launch = WorkoutLauncher.start(routine, context: context, now: now)
        var completed = player()
        try WorkoutRecorder.save(completed, exercises: entries, session: launch.session, context: context, now: now)
        let ids = Set(launch.session.logs.map(\.persistentModelID))
        completed.results[0].notes = "Felt easier today"
        completed.results[0].painLevel = 2
        for _ in 0..<2 {
            try WorkoutRecorder.save(completed, exercises: entries, session: launch.session,
                                     context: context, now: now.addingTimeInterval(86_400))
        }
        #expect(try context.fetchCount(FetchDescriptor<ExerciseLog>()) == 2)
        #expect(Set(launch.session.logs.map(\.persistentModelID)) == ids)
        #expect(launch.session.completedAt == now)
        #expect(launch.session.logs.allSatisfy { $0.completedAt == now })
        let edited = try #require(launch.session.logs.first { $0.workoutExerciseIndex == 0 })
        #expect(edited.notes == "Felt easier today")
        #expect(edited.workoutResult?.notes == edited.notes)
        #expect(edited.painLevel == 2)
        #expect(launch.session.logs.first { $0.workoutExerciseIndex == 1 }?.notes == "")
    }

    @Test func manualRunFulfillsScheduledSessionAndNextRunCreatesANewOne() throws {
        let scheduled = ScheduledSession(routine: routine, scheduledDate: now)
        context.insert(scheduled)
        try context.save()
        let launch = WorkoutLauncher.start(routine, context: context, now: now)
        #expect(launch.session === scheduled)
        try WorkoutRecorder.save(player(), exercises: entries, session: launch.session, context: context, now: now)
        WorkoutLauncher.finish(launch, context: context)
        #expect(try context.fetchCount(FetchDescriptor<ScheduledSession>()) == 1)
        #expect(scheduled.fullyCompleted)
        let next = WorkoutLauncher.start(routine, context: context, now: now)
        #expect(next.isAdHoc)
        #expect(next.session !== scheduled)
        #expect(!next.session.isCompleted)
    }

    @Test func unfinishedWorkoutDoesNotCreateCompletionRecords() throws {
        let launch = WorkoutLauncher.start(routine, context: context, now: now)
        do {
            try WorkoutRecorder.save(player(completed: false), exercises: entries,
                                     session: launch.session, context: context)
            Issue.record("An unfinished workout must not be recorded as complete")
        } catch {
            #expect(error is WorkoutRecorder.RecordingError)
        }
        #expect(!launch.session.isCompleted)
        #expect(try context.fetchCount(FetchDescriptor<ExerciseLog>()) == 0)
    }

    @Test func endingEarlyKeepsActualWorkAndSkipsSeparateFromACompletedRoutine() throws {
        let launch = WorkoutLauncher.start(routine, context: context, now: now)
        var partial = player(completed: false)
        partial.resume()
        for _ in 0..<5 { partial.tick(settings: WorkoutSettings(setBreak: 0, exerciseBreak: 0)) }
        partial.deferExercise(snooze: false, reason: "Short on time", settings: WorkoutSettings())
        #expect(partial.finished)
        #expect(!partial.allCompleted)
        try WorkoutRecorder.save(partial, exercises: entries, session: launch.session, context: context, now: now)
        #expect(!launch.session.fullyCompleted)
        #expect(launch.session.logs.filter(\.hasRecordedWork).count == 1)
        #expect(launch.session.logs.first { $0.workoutExerciseIndex == 1 }?.workoutResult?.reason == "Short on time")
    }
}
