import Foundation
import SwiftData
import Testing
@testable import PTHelper

@MainActor
struct PublicExerciseSyncTests {
    private func container() throws -> ModelContainer {
        try ModelContainer(for: Exercise.self, Routine.self, RoutineExercise.self, ScheduledSession.self, ExerciseLog.self,
                           configurations: ModelConfiguration(isStoredInMemoryOnly: true))
    }

    private func row(_ id: UUID, creator: UUID, name: String = "Wall slide", removed: Bool = false,
                     media: String? = nil, version: Int = 1) -> PublicExerciseSync.ChangeRow {
        PublicExerciseSync.ChangeRow(
            id: id, removed: removed, updatedAt: "2026-12-04T17:00:00.000001+00:00", version: version,
            name: removed ? nil : name, description: removed ? nil : "Slide up the wall",
            category: removed ? nil : "Strength", bodyPart: removed ? nil : "Shoulder",
            defaultSets: removed ? nil : 3, defaultReps: removed ? nil : 10, defaultDurationSeconds: removed ? nil : 0,
            notes: removed ? nil : "", mediaPath: removed ? nil : media, mediaKind: removed || media == nil ? nil : "video",
            creatorId: removed ? nil : creator, creatorName: removed ? nil : "alice")
    }

    private func copies(_ context: ModelContext, owner: UUID) throws -> [Exercise] {
        try context.fetch(FetchDescriptor<Exercise>()).filter { $0.ownerID == owner && $0.isSharedCopy }
    }

    @Test func sharedExercisesArriveAsReadOnlyCopiesForTheViewer() throws {
        let context = try container().mainContext
        let viewer = UUID(), creator = UUID(), id = UUID()
        try PublicExerciseSync.apply([row(id, creator: creator)], ownerID: viewer, hiddenCreators: [], context: context)

        let copy = try #require(try copies(context, owner: viewer).first)
        #expect(copy.name == "Wall slide")
        #expect(copy.sharedCreatorName == "alice")
        #expect(copy.isListed(for: viewer))
        #expect(!copy.canEdit(as: viewer))
        #expect(!copy.isAccessible(to: UUID())) // Other accounts on the device get their own copy.

        try PublicExerciseSync.apply([row(id, creator: creator, name: "Wall slide v2", version: 2)],
                                     ownerID: viewer, hiddenCreators: [], context: context)
        #expect(try copies(context, owner: viewer).count == 1)
        #expect(copy.name == "Wall slide v2")
    }

    @Test func unsharedExerciseIsRemovedUnlessARoutineUsesIt() throws {
        let context = try container().mainContext
        let viewer = UUID(), creator = UUID(), unused = UUID(), used = UUID()
        try PublicExerciseSync.apply([row(unused, creator: creator), row(used, creator: creator, name: "Used")],
                                     ownerID: viewer, hiddenCreators: [], context: context)
        let usedCopy = try #require(try copies(context, owner: viewer).first { $0.remoteID == used })
        let routine = Routine(name: "Shoulder rehab")
        routine.ownerID = viewer
        context.insert(routine)
        routine.includePrivateExercise(usedCopy)
        let item = RoutineExercise(exercise: usedCopy, sets: 3, reps: 10)
        item.routine = routine
        context.insert(item)
        try context.save()

        try PublicExerciseSync.apply([row(unused, creator: creator, removed: true), row(used, creator: creator, removed: true)],
                                     ownerID: viewer, hiddenCreators: [], context: context)

        let remaining = try copies(context, owner: viewer)
        #expect(remaining.count == 1)
        #expect(remaining.first?.remoteID == used)
        #expect(remaining.first?.sharedRetired == true)
        #expect(remaining.first?.isListed(for: viewer) == false)
        #expect(routine.ownerID == viewer) // Adding a shared copy never hands the routine to the creator.
    }

    @Test func hiddenCreatorsAreSkippedAndOwnOriginalsAreNotDuplicated() throws {
        let context = try container().mainContext
        let viewer = UUID(), blocked = UUID(), id = UUID(), mine = UUID()
        let original = Exercise(name: "My shared exercise", category: "Strength", bodyPart: "Hip", isCustom: true)
        original.ownerID = viewer
        original.isPublic = true
        original.remoteID = mine
        context.insert(original)
        try context.save()

        try PublicExerciseSync.apply([row(id, creator: blocked), row(mine, creator: viewer)],
                                     ownerID: viewer, hiddenCreators: [blocked], context: context)

        #expect(try copies(context, owner: viewer).isEmpty)
        #expect(try context.fetchCount(FetchDescriptor<Exercise>()) == 1)
    }

    @Test func savingQueuesPublishAndMakingPrivateQueuesUnpublish() throws {
        let context = try container().mainContext
        let owner = UUID()
        defer { PublicExerciseSync.clearLocalState(ownerID: owner) }
        var draft = CustomExerciseDraft()
        draft.name = "Clamshell"
        draft.isPublic = true

        #expect(throws: CustomExerciseService.SaveError.self) {
            try CustomExerciseService.save(draft, ownerID: owner, canShare: false, context: context)
        }

        let exercise = try CustomExerciseService.save(draft, ownerID: owner, canShare: true, context: context)
        let remoteID = try #require(exercise.remoteID)
        #expect(exercise.pendingSync == PublicExerciseSync.publishPending)

        exercise.publishedMediaPath = "\(remoteID.uuidString.lowercased())/clip.mp4"
        draft.isPublic = false
        try CustomExerciseService.save(draft, editing: exercise, ownerID: owner, canShare: true, context: context)
        #expect(exercise.pendingSync == nil)
        #expect(PublicExerciseSync.pendingUnpublishes(ownerID: owner) ==
                [.init(id: remoteID, mediaPath: "\(remoteID.uuidString.lowercased())/clip.mp4")])
        #expect(exercise.remoteID == remoteID) // Re-sharing later reuses the same server record.
    }

    @Test func mediaPathsMatchTheServerFormat() {
        let id = UUID()
        let media = ExerciseMedia(ownerID: UUID(), fileName: "ABCDEF12-0000-0000-0000-000000000000.mov", kind: .video)
        #expect(PublicExerciseSync.mediaPath(remoteID: id, media: media)
                == "\(id.uuidString.lowercased())/abcdef12-0000-0000-0000-000000000000.mp4")
    }

    @Test func deletingAnExerciseKeepsHistoryNamesAndStopsSharing() throws {
        let context = try container().mainContext
        let owner = UUID()
        defer { PublicExerciseSync.clearLocalState(ownerID: owner) }
        var draft = CustomExerciseDraft()
        draft.name = "Side plank"
        draft.isPublic = true
        let exercise = try CustomExerciseService.save(draft, ownerID: owner, canShare: true, context: context)
        let remoteID = try #require(exercise.remoteID)

        let routine = Routine(name: "Core")
        routine.ownerID = owner
        context.insert(routine)
        let item = RoutineExercise(exercise: exercise, sets: 3, reps: 10)
        item.routine = routine
        context.insert(item)
        let log = ExerciseLog(exercise: exercise, setsCompleted: 3, repsCompleted: 10)
        context.insert(log)
        try context.save()

        #expect(throws: CustomExerciseService.SaveError.self) {
            try CustomExerciseService.delete(exercise, ownerID: UUID(), context: context)
        }
        try CustomExerciseService.delete(exercise, ownerID: owner, context: context)

        #expect(try context.fetchCount(FetchDescriptor<Exercise>()) == 0)
        #expect(routine.exercises.isEmpty)
        #expect(log.displayExerciseName == "Side plank")
        #expect(PublicExerciseSync.pendingUnpublishes(ownerID: owner).map(\.id) == [remoteID])
    }

    @Test func sharedCopiesCantBeDeletedLikeYourOwn() throws {
        let context = try container().mainContext
        let viewer = UUID()
        try PublicExerciseSync.apply([row(UUID(), creator: UUID())], ownerID: viewer, hiddenCreators: [], context: context)
        let copy = try #require(try copies(context, owner: viewer).first)
        #expect(throws: CustomExerciseService.SaveError.self) {
            try CustomExerciseService.delete(copy, ownerID: viewer, context: context)
        }
    }

    @Test func thumbnailPathsSitNextToTheirMedia() {
        #expect(PublicExerciseSync.thumbnailPath(forMediaPath: "abc/clip.mp4") == "abc/clip-thumb.jpg")
    }
}

