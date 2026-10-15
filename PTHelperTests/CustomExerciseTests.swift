import Foundation
import SwiftData
import Testing
@testable import PTHelper

@MainActor
struct CustomExerciseTests {
    private func container() throws -> ModelContainer {
        try ModelContainer(for: Exercise.self, Routine.self, RoutineExercise.self, ScheduledSession.self, ExerciseLog.self,
                           configurations: ModelConfiguration(isStoredInMemoryOnly: true))
    }

    private func draft(name: String = "My exercise") -> CustomExerciseDraft {
        var draft = CustomExerciseDraft()
        draft.name = name
        draft.instructions = "My private instructions"
        return draft
    }

    @Test func newExerciseRetainsOwnerAfterReloadAndRejectsOtherEditors() throws {
        let container = try container()
        let context = container.mainContext
        let owner = UUID()
        try CustomExerciseService.save(draft(), ownerID: owner, context: context)
        let reloaded = ModelContext(container)
        let exercise = try #require(reloaded.fetch(FetchDescriptor<Exercise>()).first)
        #expect(exercise.isCustom)
        #expect(exercise.ownerID == owner)
        #expect(exercise.isAccessible(to: owner))
        #expect(!exercise.isAccessible(to: UUID()))
        #expect(!exercise.isAccessible(to: nil))
        do {
            try CustomExerciseService.save(draft(name: "Changed"), editing: exercise, ownerID: UUID(), context: reloaded)
            Issue.record("Another account edited a private exercise")
        } catch { #expect(error is CustomExerciseService.SaveError) }
        #expect(exercise.name == "My exercise")
        try CustomExerciseService.save(draft(name: "My updated exercise"), editing: exercise, ownerID: owner, context: reloaded)
        #expect(exercise.name == "My updated exercise")
        #expect(try reloaded.fetchCount(FetchDescriptor<Exercise>()) == 1)
    }

    @Test func creationRequiresAnOwnerAndCannotUseAnotherOwnersMedia() throws {
        let container = try container()
        let context = container.mainContext
        do {
            try CustomExerciseService.save(draft(), ownerID: nil, context: context)
            Issue.record("A private exercise needs an owner")
        } catch { #expect(error is CustomExerciseService.SaveError) }
        var withMedia = draft()
        withMedia.media = ExerciseMedia(ownerID: UUID(), fileName: "\(UUID()).jpg", kind: .image)
        do {
            try CustomExerciseService.save(withMedia, ownerID: UUID(), context: context)
            Issue.record("Another account’s media must not be attached")
        } catch { #expect(error is ExerciseMediaStore.MediaError) }
        #expect(try context.fetchCount(FetchDescriptor<Exercise>()) == 0)
    }

    @Test func guestCanCreateAndEditAnExerciseAfterReopeningTheLocalStore() throws {
        let suite = "CustomExerciseTests.\(UUID())"
        let defaults = try #require(UserDefaults(suiteName: suite))
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer {
            defaults.removePersistentDomain(forName: suite)
            try? FileManager.default.removeItem(at: directory)
        }
        let configuration = ModelConfiguration(url: directory.appendingPathComponent("guest.store"))
        let owner = GuestExerciseIdentity.ownerID(in: defaults)
        do {
            let store = try ModelContainer(for: Exercise.self, Routine.self, RoutineExercise.self,
                                           ScheduledSession.self, ExerciseLog.self, configurations: configuration)
            try CustomExerciseService.save(draft(name: "Guest exercise"), ownerID: owner, context: store.mainContext)
        }
        let store = try ModelContainer(for: Exercise.self, Routine.self, RoutineExercise.self,
                                       ScheduledSession.self, ExerciseLog.self, configurations: configuration)
        let returningOwner = GuestExerciseIdentity.ownerID(in: try #require(UserDefaults(suiteName: suite)))
        let exercise = try #require(store.mainContext.fetch(FetchDescriptor<Exercise>()).first)
        #expect(exercise.ownerID == returningOwner)
        #expect(exercise.isAccessible(to: returningOwner))
        #expect(!exercise.isAccessible(to: UUID()))
        try CustomExerciseService.save(draft(name: "Updated guest exercise"), editing: exercise,
                                       ownerID: returningOwner, context: store.mainContext)
        #expect(exercise.name == "Updated guest exercise")
        #expect(exercise.isCustom)
    }

    @Test func privateExerciseDoesNotLeakThroughRoutinesSessionsOrHistory() throws {
        let container = try container()
        let context = container.mainContext
        let owner = UUID(), other = UUID()
        let exercise = try CustomExerciseService.save(draft(), ownerID: owner, context: context)
        let routine = Routine(name: "My routine")
        context.insert(routine)
        let session = ScheduledSession(routine: routine, scheduledDate: Date())
        context.insert(session)
        let entry = RoutineExercise(exercise: exercise, sets: 1, reps: 10)
        entry.routine = routine
        context.insert(entry)
        routine.includePrivateExercise(exercise)
        let log = ExerciseLog(exercise: exercise, session: session, setsCompleted: 1, repsCompleted: 10)
        context.insert(log)
        try context.save()
        #expect(routine.isAccessible(to: owner) && session.isAccessible(to: owner) && log.isAccessible(to: owner))
        #expect(!routine.isAccessible(to: other) && !session.isAccessible(to: other) && !log.isAccessible(to: other))
        #expect(!routine.isAccessible(to: nil) && !session.isAccessible(to: nil) && !log.isAccessible(to: nil))
        // Removing relationships must not reveal saved private names, notes or checkpoints.
        entry.exercise = nil
        log.exercise = nil
        session.routine = nil
        #expect(!session.isAccessible(to: other))
        #expect(!log.isAccessible(to: other))
    }

    @Test func publicSyncDoesNotOverwriteCustomExercisesOrCrashOnDuplicateNames() throws {
        let container = try container()
        let context = container.mainContext
        let custom = try CustomExerciseService.save(draft(name: "Plank"), ownerID: UUID(), context: context)
        let suite = "CustomExerciseTests.\(UUID())"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let guest = try CustomExerciseService.save(draft(name: "Plank"),
            ownerID: GuestExerciseIdentity.ownerID(in: defaults), context: context)
        for _ in 0..<2 { context.insert(Exercise(name: "Plank", category: "Core", bodyPart: "Core")) }
        let row = RemoteExercise(id: UUID(), name: "Plank", description: "Public instructions", category: "Core",
                                 bodyPart: "Core", defaultSets: 2, defaultReps: 0, defaultDurationSeconds: 30,
                                 notes: "Public note", isCustom: false)
        try SupabaseExerciseSync.merge([row], context: context)
        #expect(custom.exerciseDescription == "My private instructions")
        #expect(custom.defaultReps == 10)
        #expect(guest.exerciseDescription == "My private instructions")
        #expect(guest.defaultReps == 10)
        #expect(guest.ownerID == GuestExerciseIdentity.ownerID(in: defaults))
        #expect(try context.fetchCount(FetchDescriptor<Exercise>()) == 4)
        #expect(custom.bundledAnimation == nil)
    }
}
