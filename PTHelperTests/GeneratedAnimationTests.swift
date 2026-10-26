import Foundation
import SwiftData
import Testing
@testable import PTHelper

private final class PoseVideoFixtureBundle {}

@MainActor struct GeneratedAnimationTests {
    private func samples(count: Int = 30, returning: Bool = true) -> [DetectedExercisePose] {
        let base: [String: [Double]] = [
            "root": [0.5, 0.5], "neck": [0.5, 0.8], "head": [0.5, 0.92],
            "lShoulder": [0.4, 0.78], "rShoulder": [0.6, 0.78],
            "lElbow": [0.3, 0.65], "rElbow": [0.7, 0.65], "lHand": [0.25, 0.5], "rHand": [0.75, 0.5],
            "lHip": [0.44, 0.5], "rHip": [0.56, 0.5], "lKnee": [0.43, 0.3], "rKnee": [0.57, 0.3],
            "lAnkle": [0.42, 0.08], "rAnkle": [0.58, 0.08]
        ]
        return (0..<count).map { index in
            var joints = base.mapValues { DetectedExercisePose.Point(x: $0[0], y: $0[1], confidence: 0.9) }
            let t = Double(index) / Double(count - 1)
            joints["lHand"]!.y += returning ? sin(t * .pi) * 0.25 : t * 0.25
            return DetectedExercisePose(time: Double(index) / 15, personCount: 1, joints: joints)
        }
    }

    private func payload(returning: Bool = true) throws -> GeneratedAnimationPayload {
        try PoseAnimationBuilder.build(samples: samples(returning: returning), aspectRatio: 1, name: "My arm raise")
    }

    @Test func completeRepetitionPreservesTimingMotionAndAspectRatio() throws {
        let generated = try payload()
        #expect(generated.frames.count == 30 && generated.fps == 15)
        #expect(generated.loops)
        #expect(generated.frames[15]["lHand"]![1] > generated.frames[0]["lHand"]![1] + 0.2)
        let wide = try PoseAnimationBuilder.build(samples: samples(), aspectRatio: 2, name: "Wide video")
        let standard = generated.frames[0], widened = wide.frames[0]
        let ratio = { (frame: [String: [Double]]) in
            (frame["rShoulder"]![0] - frame["lShoulder"]![0]) / (frame["neck"]![1] - frame["root"]![1])
        }
        #expect(abs(ratio(widened) / ratio(standard) - 2) < 0.00001)
        let decoded = try JSONDecoder().decode(ExerciseAnimation.self, from: generated.encoded())
        #expect(decoded.figureStyle == .fitness && decoded.loops)
        #expect(decoded.duration == 2)
    }

    @Test func shortMissingJointGapsAreFilledWithoutFlatteningTheMovement() throws {
        var input = samples()
        input[10].joints["lHand"] = nil
        input[11].joints["lHand"]?.confidence = 0.1
        let generated = try PoseAnimationBuilder.build(samples: input, aspectRatio: 1, name: "Recovered")
        #expect(generated.frames[10]["lHand"] != nil)
        #expect(generated.frames[15]["lHand"]![1] > generated.frames[0]["lHand"]![1] + 0.2)
    }

    @Test func noPersonMultiplePeopleLongGapsAndMissingEndpointsAreRejected() throws {
        var noPerson = samples()
        for i in noPerson.indices { noPerson[i].personCount = 0; noPerson[i].joints = [:] }
        #expect(throws: PoseAnimationBuilder.GenerationError.self) {
            try PoseAnimationBuilder.build(samples: noPerson, aspectRatio: 1, name: "No person")
        }
        var multiple = samples()
        multiple[12].personCount = 2
        #expect(throws: PoseAnimationBuilder.GenerationError.multiplePeople) {
            try PoseAnimationBuilder.build(samples: multiple, aspectRatio: 1, name: "Multiple")
        }
        var gaps = samples()
        for i in 10...12 { gaps[i].joints["lKnee"] = nil }
        #expect(throws: PoseAnimationBuilder.GenerationError.obscuredBody) {
            try PoseAnimationBuilder.build(samples: gaps, aspectRatio: 1, name: "Gap")
        }
        var endpoint = samples()
        endpoint[0].joints["head"] = nil
        #expect(throws: PoseAnimationBuilder.GenerationError.obscuredBody) {
            try PoseAnimationBuilder.build(samples: endpoint, aspectRatio: 1, name: "Endpoint")
        }
    }

    @Test func trackingSpikesAndNonuniformTimesAreRejected() throws {
        var input = samples()
        input[12].joints["lAnkle"]!.y = 0.99
        #expect(throws: PoseAnimationBuilder.GenerationError.unstableTracking) {
            try PoseAnimationBuilder.build(samples: input, aspectRatio: 1, name: "Spike")
        }
        input = samples()
        input[12].time += 0.5
        #expect(throws: PoseAnimationBuilder.GenerationError.unstableTracking) {
            try PoseAnimationBuilder.build(samples: input, aspectRatio: 1, name: "Timing")
        }
    }

    @Test func incompleteMovementStopsAtTheLastFrameWithoutInventingAReturn() throws {
        let generated = try payload(returning: false)
        #expect(!generated.loops)
        let animation = try JSONDecoder().decode(ExerciseAnimation.self, from: generated.encoded())
        #expect(animation.pose(at: 100) == animation.frames.last)
        #expect(animation.pose(at: -1) == animation.frames.first)
        #expect(animation.framePosition(at: .infinity) == 0)
        #expect(animation.pose(atFrame: .nan) == animation.frames.first)
    }

    @Test func malformedCoordinatesMissingJointsAndOversizedPayloadsAreRejected() throws {
        var invalid = try payload()
        invalid.frames[0]["head"] = [0.5]
        #expect(throws: GeneratedAnimationPayload.ValidationError.self) { try invalid.validate() }
        let data = try JSONEncoder().encode(invalid)
        #expect(throws: DecodingError.self) { try JSONDecoder().decode(ExerciseAnimation.self, from: data) }
        invalid = try payload()
        invalid.frames[0]["lAnkle"] = nil
        #expect(throws: GeneratedAnimationPayload.ValidationError.self) { try invalid.validate() }
        invalid = try payload()
        invalid.fps = 0
        #expect(throws: GeneratedAnimationPayload.ValidationError.self) { try invalid.validate() }
        #expect(throws: GeneratedAnimationPayload.ValidationError.self) {
            try GeneratedAnimationPayload.decode(Data(repeating: 32, count: GeneratedAnimationPayload.maximumBytes + 1))
        }
    }

    @Test func privateStoreSurvivesReopeningRejectsOtherOwnersAndExportsOnlyATemporaryCopy() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = GeneratedAnimationStore(directory: folder)
        let owner = UUID()
        let generated = try payload()
        let reference = try await store.save(generated, ownerID: owner)
        let saved = try store.url(for: reference, viewerID: owner)
        #expect(saved.deletingLastPathComponent().lastPathComponent == owner.uuidString)
        let reopened = GeneratedAnimationStore(directory: folder)
        #expect(try await reopened.load(reference, viewerID: owner) == generated)
        await #expect(throws: ExerciseMediaStore.MediaError.self) { try await reopened.load(reference, viewerID: UUID()) }
        #expect(throws: ExerciseMediaStore.MediaError.self) { try store.url(for: reference, viewerID: nil) }
        for name in ["../\(UUID()).json", "/tmp/\(UUID()).json", "animation.json", "\(UUID()).mp4"] {
            #expect(throws: GeneratedAnimationPayload.ValidationError.self) {
                try store.url(for: GeneratedExerciseAnimation(ownerID: owner, fileName: name), viewerID: owner)
            }
        }
        let export = try await store.export(reference, viewerID: owner)
        #expect(export != saved)
        try FileManager.default.removeItem(at: export)
        #expect(try await store.load(reference, viewerID: owner) == generated)
        await store.remove(reference)
        #expect(!FileManager.default.fileExists(atPath: saved.path))
    }

    @Test func canceledGenerationAndCanceledSaveLeaveNoAnimationFiles() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = GeneratedAnimationStore(directory: folder)
        let generated = try payload()
        let operation = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            return try await store.save(generated, ownerID: UUID())
        }
        await #expect(throws: CancellationError.self) { try await operation.value }
        #expect(!FileManager.default.fileExists(atPath: folder.path))
        let fixture = try #require(Bundle(for: PoseVideoFixtureBundle.self).url(forResource: "demonstration", withExtension: "mov"))
        let canceled = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            return try await VideoPoseGenerator.shared.generate(source: fixture, start: 0, end: 1, name: "Canceled") { _ in }
        }
        await #expect(throws: CancellationError.self) { try await canceled.value }
    }

    @Test func videoWithoutAPersonCannotProduceAnAnimation() async throws {
        let fixture = try #require(Bundle(for: PoseVideoFixtureBundle.self).url(forResource: "demonstration", withExtension: "mov"))
        await #expect(throws: PoseAnimationBuilder.GenerationError.self) {
            try await VideoPoseGenerator.shared.generate(source: fixture, start: 0, end: 1, name: "Empty scene") { _ in }
        }
    }

    @Test func approvedReferencePersistsAndWatchTransferIsScopedToAccountEpochAndSchedule() async throws {
        let container = try ModelContainer(for: Exercise.self, Routine.self, RoutineExercise.self, ScheduledSession.self,
            ExerciseLog.self, configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        let owner = UUID()
        let fixture = try #require(Bundle(for: PoseVideoFixtureBundle.self).url(forResource: "demonstration", withExtension: "mov"))
        let media = try await ExerciseMediaStore.shared.importFile(fixture, kind: .video, ownerID: owner)
        let reference = try await GeneratedAnimationStore.shared.save(payload(), ownerID: owner)
        defer {
            Task { await ExerciseMediaStore.shared.remove(media); await GeneratedAnimationStore.shared.remove(reference) }
        }
        var draft = CustomExerciseDraft()
        draft.name = "My approved exercise"
        draft.media = media
        draft.generatedAnimation = reference
        try CustomExerciseService.save(draft, ownerID: owner, context: container.mainContext)
        let context = ModelContext(container)
        let exercise = try #require(context.fetch(FetchDescriptor<Exercise>()).first)
        #expect(exercise.generatedAnimation == reference)
        #expect(CustomExerciseDraft(exercise).generatedAnimation == reference)
        var foreign = draft
        foreign.generatedAnimation = GeneratedExerciseAnimation(ownerID: UUID(), fileName: reference.fileName)
        #expect(throws: ExerciseMediaStore.MediaError.self) {
            try CustomExerciseService.save(foreign, editing: exercise, ownerID: owner, context: context)
        }
        #expect(exercise.generatedAnimation == reference)
        let routine = Routine(name: "Private routine")
        context.insert(routine)
        let entry = RoutineExercise(exercise: exercise, sets: 1, reps: 10)
        entry.routine = routine
        context.insert(entry)
        routine.includePrivateExercise(exercise)
        try context.save()
        let watchExercises = WatchWorkoutSync.exercises(routine)
        #expect(watchExercises.first?.generatedAnimationKey == reference.fileName)
        var schedule = WatchSchedule(generatedAt: Date(), accountID: owner, epoch: UUID(), remindersEnabled: true,
            sessions: [WatchScheduledWorkout(id: UUID(), scheduledDate: Date(), name: routine.name, exercises: watchExercises,
                dismissed: false, phoneInProgress: false)])
        #expect(GeneratedAnimationPayload.acceptsTransfer(key: reference.fileName, account: owner.uuidString, epoch: schedule.epoch.uuidString, schedule: schedule))
        #expect(!GeneratedAnimationPayload.acceptsTransfer(key: reference.fileName, account: UUID().uuidString, epoch: schedule.epoch.uuidString, schedule: schedule))
        #expect(!GeneratedAnimationPayload.acceptsTransfer(key: reference.fileName, account: owner.uuidString, epoch: UUID().uuidString, schedule: schedule))
        schedule.sessions = []
        #expect(!GeneratedAnimationPayload.acceptsTransfer(key: reference.fileName, account: owner.uuidString, epoch: schedule.epoch.uuidString, schedule: schedule))
        #expect(!exercise.isAccessible(to: UUID()))
        draft.generatedAnimation = nil
        try CustomExerciseService.save(draft, editing: exercise, ownerID: owner, context: context)
        #expect(exercise.generatedAnimation == nil && exercise.demonstration == media)
    }

    @Test func olderWatchExercisePayloadsDecodeWithoutGeneratedAnimation() throws {
        let json = """
        {"sourceID":"exercise","plan":{"id":0,"name":"Example","sets":1,"reps":10,"seconds":0,"perSide":false},"instructions":"Follow the instructions"}
        """
        let exercise = try JSONDecoder().decode(WatchExercise.self, from: Data(json.utf8))
        #expect(exercise.generatedAnimationKey == nil)
    }
    @Test func figureClockPreservesTheFrameDuringPauseAndRestartsForTheNextExercise() {
        let now = Date(timeIntervalSince1970: 10_000)
        var clock = ExerciseAnimationClock()
        clock.restart(playing: true, now: now)
        #expect(clock.time(at: now.addingTimeInterval(2)) == 2)
        clock.setPlaying(false, now: now.addingTimeInterval(2))
        #expect(clock.time(at: now.addingTimeInterval(30)) == 2)
        clock.setPlaying(true, now: now.addingTimeInterval(30))
        #expect(clock.time(at: now.addingTimeInterval(31)) == 3)
        clock.restart(playing: true, now: now.addingTimeInterval(31))
        #expect(clock.time(at: now.addingTimeInterval(32)) == 1)
    }

}
