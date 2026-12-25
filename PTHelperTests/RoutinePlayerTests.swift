import Foundation
import Testing
@testable import PTHelper

@MainActor
struct RoutinePlayerTests {
    private let timed = WorkoutExercise(id: 0, name: "Balance", sets: 2, reps: 0, seconds: 4, perSide: true)
    private let reps = WorkoutExercise(id: 1, name: "Heel raises", sets: 2, reps: 12, seconds: 0, perSide: false)
    private let settings = WorkoutSettings(setBreak: 2, exerciseBreak: 3)

    private func advance(_ player: inout RoutinePlayer, seconds: Int, settings: WorkoutSettings? = nil) {
        for _ in 0..<seconds { player.tick(settings: settings ?? self.settings) }
    }

    @Test func remainingTimeTracksHoldsBreaksAndSnoozedWork() {
        var player = RoutinePlayer(exercises: [timed])
        // Four 4-second holds, three 2-second breaks, and the initial preparation.
        #expect(player.remainingTimedSeconds(settings: settings) == 25)
        player.resume()
        advance(&player, seconds: 3 + 4 + 1)
        #expect(player.remainingTimedSeconds(settings: settings) == 17)
        player.addRest()
        #expect(player.remainingTimedSeconds(settings: settings) == 32)
        player.startNext()
        advance(&player, seconds: 2)
        #expect(player.remainingTimedSeconds(settings: settings) == 14)
        player.deferExercise(snooze: true, reason: "Feeling tired", settings: settings)
        // Resume the remaining 2 seconds, after an exercise break and preparation.
        #expect(player.remainingTimedSeconds(settings: settings) == 20)
        player.end()
        #expect(player.remainingTimedSeconds(settings: settings) == 0)
    }

    @Test func repetitionSetsDoNotInventARemainingTime() {
        let player = RoutinePlayer(exercises: [timed, reps])
        #expect(player.remainingTimedSeconds(settings: settings) == nil)
    }

    @Test func fullRoutineRunsEveryTimedSideAndWaitsForActualRepetitions() {
        var player = RoutinePlayer(exercises: [timed, reps])
        player.resume()
        advance(&player, seconds: 3)
        #expect(player.phase == .exercise)
        advance(&player, seconds: 4)
        #expect(player.phase == .rest)
        #expect(player.results[0].completedSteps == 1)
        advance(&player, seconds: 2 + 4 + 2 + 4 + 2 + 4)
        #expect(player.phase == .rest)
        #expect(player.currentIndex == 1)
        #expect(player.results[0].outcome == .completed)
        #expect(player.results[0].activeSeconds == 16)
        #expect(player.remaining == 3)
        advance(&player, seconds: 3 + 3 + 60)
        #expect(player.phase == .exercise)
        #expect(player.results[1].completedSteps == 0)
        player.finishRepSet(settings: settings)
        advance(&player, seconds: 2)
        player.finishRepSet(settings: settings)
        #expect(player.finished)
        #expect(player.allCompleted)
        #expect(player.results[1].completedSteps == 2)
    }

    @Test func repetitionExercisesRunEachSide() {
        let item = RoutineExercise(exercise: Exercise(name: "Clamshells", category: "Strength", bodyPart: "Hip"),
                                   sets: 2, reps: 12)
        #expect(item.displayTarget == "2 × 12 reps")
        item.perSide = true
        #expect(item.displayTarget == "2 × 12 reps each side")

        let plan = WorkoutExercise(id: 0, name: "Clamshells", sets: 2, reps: 12, seconds: 0, perSide: true)
        var player = RoutinePlayer(exercises: [plan])
        player.resume()
        advance(&player, seconds: 3)
        var titles: [String] = []
        while !player.finished && titles.count < 10 {
            titles.append(plan.stepTitle(player.results[0].completedSteps))
            player.finishRepSet(settings: settings)
            advance(&player, seconds: settings.setBreak)
        }
        #expect(titles == ["Set 1 of 2 · Left side", "Set 1 of 2 · Right side",
                           "Set 2 of 2 · Left side", "Set 2 of 2 · Right side"])
        #expect(player.allCompleted)
    }

    @Test func pauseAndRestNeverCreditExerciseTime() {
        var player = RoutinePlayer(exercises: [timed])
        advance(&player, seconds: 20)
        #expect(player.remaining == 3)
        player.resume()
        advance(&player, seconds: 3 + 2)
        player.pause()
        advance(&player, seconds: 10)
        #expect(player.remaining == 2)
        #expect(player.results[0].activeSeconds == 2)
        player.resume()
        advance(&player, seconds: 2)
        advance(&player, seconds: 2)
        #expect(player.results[0].activeSeconds == 4)
        #expect(player.results[0].completedSteps == 1)
    }

    @Test func manualFlowWaitsAfterBreakIncludingZeroLengthBreaks() {
        var player = RoutinePlayer(exercises: [timed, reps])
        var manual = settings
        manual.automatic = false
        player.resume()
        advance(&player, seconds: 3 + 4 + 2, settings: manual)
        #expect(player.phase == .rest)
        #expect(!player.isRunning)
        #expect(player.remaining == 0)
        player.startNext()
        #expect(player.phase == .exercise)
        manual.setBreak = 0
        advance(&player, seconds: 4, settings: manual)
        #expect(player.phase == .rest)
        #expect(!player.isRunning)
        player.resume()
        #expect(player.phase == .exercise)
    }

    @Test func skipRequiresReasonAndIsNeverCountedAsCompleted() {
        var player = RoutinePlayer(exercises: [timed, reps])
        let rejected = player.deferExercise(snooze: false, reason: " \n", settings: settings)
        #expect(!rejected)
        #expect(player.currentIndex == 0)
        let accepted = player.deferExercise(snooze: false, reason: "Pain or discomfort", settings: settings)
        #expect(accepted)
        #expect(player.results[0].outcome == .skipped)
        #expect(player.results[0].completedSteps == 0)
        #expect(player.results[0].history.first?.reason == "Pain or discomfort")
        #expect(player.currentIndex == 1)
        #expect(player.phase == .rest)
        #expect(WorkoutReason.other.explanation("   ") == nil)
        #expect(WorkoutReason.other.explanation("Need a chair") == "Need a chair")
    }

    @Test func snoozePreservesCompletedSidesAndUnfinishedCountdownWithoutDuplicatingResults() {
        var player = RoutinePlayer(exercises: [timed, reps])
        player.resume()
        advance(&player, seconds: 3 + 4 + 2 + 2)
        #expect(player.results[0].completedSteps == 1)
        #expect(player.remaining == 2)
        player.deferExercise(snooze: true, reason: "Feeling tired", settings: settings)
        #expect(player.queue == [1, 0])
        player.startNext()
        advance(&player, seconds: 3)
        player.deferExercise(snooze: false, reason: "No equipment", settings: settings)
        player.startNext()
        advance(&player, seconds: 3)
        #expect(player.currentIndex == 0)
        #expect(player.remaining == 2)
        #expect(player.results[0].completedSteps == 1)
        advance(&player, seconds: 2 + 2 + 4 + 2 + 4)
        #expect(player.finished)
        #expect(player.results.count == 2)
        #expect(player.results[0].completedSteps == 4)
        #expect(player.results[0].activeSeconds == 16)
        #expect(player.results[0].outcome == .completed)
        #expect(player.results[0].reason.isEmpty)
        #expect(!player.allCompleted)
    }

    @Test func snoozingLastExerciseReturnsAfterABreakAndNeverDuplicatesIt() {
        var player = RoutinePlayer(exercises: [timed])
        player.deferExercise(snooze: true, reason: "Need rest", settings: settings)
        #expect(player.queue == [0])
        #expect(player.phase == .rest)
        player.addRest()
        #expect(player.remaining == 18)
        #expect(player.results[0].completedSteps == 0)
    }

    @Test func restartArchivesAttemptAndResetsOnlyCurrentExercise() {
        var player = RoutinePlayer(exercises: [timed, reps])
        player.resume()
        advance(&player, seconds: 3 + 4 + 2 + 2)
        player.restartExercise()
        #expect(player.phase == .preparing)
        #expect(player.results[0].completedSteps == 0)
        #expect(player.results[0].activeSeconds == 0)
        #expect(player.results[0].history.last?.completedSteps == 1)
        #expect(player.results[0].history.last?.activeSeconds == 6)
        #expect(player.results[1].outcome == .pending)
        advance(&player, seconds: 3 + 2)
        player.restartHold()
        #expect(player.remaining == 4)
        #expect(!player.isRunning)
    }

    @Test func checkpointRestoresPausedWithExactQueuePhaseAndTime() throws {
        var player = RoutinePlayer(exercises: [timed, reps])
        player.resume()
        advance(&player, seconds: 3 + 2)
        player.deferExercise(snooze: true, reason: "Need equipment", settings: settings)
        let encoded = try JSONEncoder().encode(player)
        let restored = try JSONDecoder().decode(RoutinePlayer.self, from: encoded).restored()
        #expect(!restored.isRunning)
        #expect(restored.queue == [1, 0])
        #expect(restored.remaining == 3)
        #expect(restored.phase == .rest)
        #expect(restored.results[0].activeSeconds == 2)
    }

    @Test func partialEndAndRevisitKeepEarlierWorkAndAllowCorrection() {
        var player = RoutinePlayer(exercises: [timed, reps])
        player.resume()
        advance(&player, seconds: 3 + 1)
        player.end()
        #expect(player.results[0].outcome == .partial)
        #expect(player.results[1].outcome == .pending)
        #expect(player.finished)
        player.revisit(1)
        #expect(!player.finished)
        #expect(player.currentIndex == 1)
        #expect(!player.isRunning)
        #expect(player.results[0].activeSeconds == 1)
    }
}
