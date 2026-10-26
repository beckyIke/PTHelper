import Foundation
import SwiftData
import Testing
@testable import PTHelper

@MainActor struct WatchWorkoutTests {
    private let owner = UUID()
    private let epoch = UUID()
    private let date = Date(timeIntervalSince1970: 1_900_000_000)

    private func fixture() throws -> (ModelContainer, ScheduledSession, WatchScheduledWorkout) {
        let container = try ModelContainer(for: Exercise.self, Routine.self, RoutineExercise.self,
            ScheduledSession.self, ExerciseLog.self, configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        let context = container.mainContext
        let exercise = Exercise(name: "Bird Dog", description: "Hold gently", category: "Core", bodyPart: "Core")
        let routine = Routine(name: "Morning PT")
        routine.ownerID = owner
        let item = RoutineExercise(exercise: exercise, sets: 1, reps: 0, durationSeconds: 4, perSide: true)
        routine.exercises = [item]
        context.insert(routine)
        let session = ScheduledSession(routine: routine, scheduledDate: date)
        session.reminderID = UUID()
        context.insert(session)
        try context.save()
        let workout = WatchScheduledWorkout(id: session.reminderID!, scheduledDate: date, name: routine.name,
            exercises: WatchWorkoutSync.exercises(routine), dismissed: false, phoneInProgress: false)
        return (container, session, workout)
    }

    private func command(_ workout: WatchScheduledWorkout, action: WatchWorkoutCommand.Action,
                         runID: UUID? = nil, sequence: Int = 1, player: RoutinePlayer? = nil) -> WatchWorkoutCommand {
        WatchWorkoutCommand(accountID: owner, epoch: epoch, sessionID: workout.id, scheduledDate: date,
            plans: workout.plans, exerciseIDs: workout.exercises.map(\.sourceID), action: action,
            date: date, runID: runID, sequence: sequence, player: player)
    }

    @Test func watchCompletionRecordsSidesAndNeverDuplicatesLogs() throws {
        let (container, session, workout) = try fixture()
        let context = container.mainContext
        let run = UUID()
        var player = RoutinePlayer(exercises: workout.plans)
        player.resume()
        try WatchWorkoutSync.apply(command(workout, action: .start, runID: run, player: player),
            accountID: owner, epoch: epoch, context: context, now: date)
        #expect(session.reminderDismissedForDate == date)
        #expect(session.watchWorkoutRunID == run)
        let settings = WorkoutSettings(setBreak: 0, exerciseBreak: 0)
        for _ in 0..<11 { player.tick(settings: settings) }
        #expect(player.allCompleted)
        let finish = command(workout, action: .finish, runID: run, sequence: 2, player: player)
        try WatchWorkoutSync.apply(finish, accountID: owner, epoch: epoch, context: context, now: date)
        try WatchWorkoutSync.apply(finish, accountID: owner, epoch: epoch, context: context, now: date)
        #expect(session.isCompleted)
        #expect(session.workoutCheckpoint == nil)
        #expect(session.logs.count == 1)
        #expect(session.logs.first?.workoutResult?.completedSteps == 2)
        #expect(session.logs.first?.setsCompleted == 1)
        #expect(session.logs.first?.workoutResult?.activeSeconds == 8)
    }

    @Test func snoozeUsesTheWatchActionTimeWhenDeliveryIsDelayed() throws {
        let (container, session, workout) = try fixture()
        let context = container.mainContext
        try WatchWorkoutSync.apply(command(workout, action: .snooze), accountID: owner,
            epoch: epoch, context: context, now: date.addingTimeInterval(30))
        #expect(session.reminderSnoozedUntil == date.addingTimeInterval(540))
        #expect(session.reminderSnoozedForDate == date)
    }

    @Test func accountSwitchAndOldEpochRejectOfflineActions() throws {
        let (container, session, workout) = try fixture()
        let context = container.mainContext
        let request = command(workout, action: .snooze)
        #expect(throws: WatchWorkoutSync.SyncError.self) {
            try WatchWorkoutSync.apply(request, accountID: UUID(), epoch: epoch, context: context)
        }
        #expect(throws: WatchWorkoutSync.SyncError.self) {
            try WatchWorkoutSync.apply(request, accountID: owner, epoch: UUID(), context: context)
        }
        #expect(session.reminderSnoozedUntil == nil)
    }

    @Test func deletedRescheduledAndClinicalSessionsRejectActions() throws {
        let (container, session, workout) = try fixture()
        let context = container.mainContext
        let request = command(workout, action: .snooze)
        session.scheduledDate = date.addingTimeInterval(1)
        #expect(throws: WatchWorkoutSync.SyncError.self) {
            try WatchWorkoutSync.apply(request, accountID: owner, epoch: epoch, context: context)
        }
        session.scheduledDate = date
        session.routine?.clinicalAssignmentID = UUID()
        #expect(throws: WatchWorkoutSync.SyncError.self) {
            try WatchWorkoutSync.apply(request, accountID: owner, epoch: epoch, context: context)
        }
        context.delete(session)
        try context.save()
        #expect(throws: WatchWorkoutSync.SyncError.self) {
            try WatchWorkoutSync.apply(request, accountID: owner, epoch: epoch, context: context)
        }
    }

    @Test func changedPrescriptionKeepsExistingProgress() throws {
        let (container, session, workout) = try fixture()
        let context = container.mainContext
        session.routine?.exercises.first?.sets = 3
        #expect(throws: WatchWorkoutSync.SyncError.self) {
            try WatchWorkoutSync.apply(command(workout, action: .start, runID: UUID(),
                player: RoutinePlayer(exercises: workout.plans)), accountID: owner, epoch: epoch, context: context)
        }
        #expect(session.watchWorkoutRunID == nil)
        #expect(session.logs.isEmpty)
    }

    @Test func simultaneousPhoneRunCannotBeOverwritten() throws {
        let (container, session, workout) = try fixture()
        let context = container.mainContext
        let checkpoint = Data("phone checkpoint".utf8)
        session.workoutCheckpoint = checkpoint
        #expect(throws: WatchWorkoutSync.SyncError.self) {
            try WatchWorkoutSync.apply(command(workout, action: .start, runID: UUID(),
                player: RoutinePlayer(exercises: workout.plans)), accountID: owner, epoch: epoch, context: context)
        }
        #expect(session.workoutCheckpoint == checkpoint)
        #expect(!session.isCompleted)
    }

    @Test func outOfOrderProgressCannotRewindTheWatchRun() throws {
        let (container, session, workout) = try fixture()
        let context = container.mainContext
        let run = UUID()
        var player = RoutinePlayer(exercises: workout.plans)
        player.resume()
        let start = command(workout, action: .start, runID: run, player: player)
        try WatchWorkoutSync.apply(start, accountID: owner, epoch: epoch, context: context)
        for _ in 0..<5 { player.tick(settings: WorkoutSettings()) }
        try WatchWorkoutSync.apply(command(workout, action: .progress, runID: run, sequence: 3, player: player),
            accountID: owner, epoch: epoch, context: context)
        let checkpoint = session.workoutCheckpoint
        try WatchWorkoutSync.apply(start, accountID: owner, epoch: epoch, context: context)
        #expect(session.workoutCheckpoint == checkpoint)
        #expect(session.watchWorkoutSequence == 3)
    }

    @Test func wristDownTimerConsumesElapsedSecondsWithoutInventingReps() {
        let plan = WorkoutExercise(id: 0, name: "Reps", sets: 1, reps: 10, seconds: 0, perSide: false)
        var player = RoutinePlayer(exercises: [plan])
        var clock = WatchWorkoutClock(now: date)
        player.resume()
        clock.advance(&player, now: date.addingTimeInterval(13.5), settings: WorkoutSettings())
        #expect(player.phase == .exercise)
        #expect(player.currentResult?.activeSeconds == 10)
        #expect(player.currentResult?.completedSteps == 0)
        #expect(!player.finished)
        clock.advance(&player, now: date.addingTimeInterval(14), settings: WorkoutSettings())
        #expect(player.currentResult?.activeSeconds == 11)
    }

    @Test func terminatedTimerPausesRatherThanCreditingUnattendedWork() {
        let plan = WorkoutExercise(id: 0, name: "Hold", sets: 1, reps: 0, seconds: 60, perSide: false)
        var player = RoutinePlayer(exercises: [plan])
        var clock = WatchWorkoutClock(now: date)
        player.resume()
        clock.advance(&player, now: date.addingTimeInterval(61), settings: WorkoutSettings())
        #expect(!player.isRunning)
        #expect(player.currentResult?.activeSeconds == 0)
    }

    @Test func partialWatchFinishDoesNotCreditSkippedExercises() throws {
        let (container, session, workout) = try fixture()
        let context = container.mainContext
        let run = UUID()
        var player = RoutinePlayer(exercises: workout.plans)
        player.resume()
        try WatchWorkoutSync.apply(command(workout, action: .start, runID: run, player: player),
            accountID: owner, epoch: epoch, context: context)
        for _ in 0..<5 { player.tick(settings: WorkoutSettings()) }
        player.end()
        try WatchWorkoutSync.apply(command(workout, action: .finish, runID: run, sequence: 2, player: player),
            accountID: owner, epoch: epoch, context: context)
        #expect(session.isCompleted)
        #expect(!session.fullyCompleted)
        #expect(session.logs.first?.workoutResult?.outcome == .partial)
        #expect(session.logs.first?.workoutResult?.activeSeconds == 2)
    }
}
