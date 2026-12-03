import Foundation
import SwiftData
import Testing
@testable import PTHelper

@MainActor
struct AccountDataEraserTests {
    @Test func erasesOnlyTheDeletedAccountsData() throws {
        let container = try ModelContainer(for: Exercise.self, Routine.self, RoutineExercise.self, ScheduledSession.self, ExerciseLog.self,
                                           configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        let context = container.mainContext
        let deleted = UUID()
        let kept = UUID()

        let builtIn = Exercise(name: "Bridge", category: "Strength", bodyPart: "Hips", isCustom: false)
        context.insert(builtIn)
        for owner in [deleted, kept] {
            let custom = Exercise(name: "Custom \(owner)", category: "Strength", bodyPart: "Hips", isCustom: true)
            custom.ownerID = owner
            context.insert(custom)
            let routine = Routine(name: "Routine \(owner)")
            routine.ownerID = owner
            context.insert(routine)
            let item = RoutineExercise(exercise: custom, sets: 3, reps: 10)
            item.routine = routine
            context.insert(item)
            let session = ScheduledSession(routine: routine, scheduledDate: .now)
            context.insert(session)
            context.insert(ExerciseLog(exercise: custom, session: session, setsCompleted: 3, repsCompleted: 10, painLevel: 2))
        }
        try context.save()

        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }
        var locations = AccountDataEraser.Locations()
        locations.exerciseMedia = root.appendingPathComponent("media", isDirectory: true)
        locations.generatedAnimations = root.appendingPathComponent("animations", isDirectory: true)
        locations.clinical = root.appendingPathComponent("clinical", isDirectory: true)
        for owner in [deleted, kept] {
            let folder = locations.exerciseMedia.appendingPathComponent(owner.uuidString, isDirectory: true)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try Data("x".utf8).write(to: folder.appendingPathComponent("a.jpg"))
        }

        try AccountDataEraser.eraseLocalData(ownerID: deleted, context: context, locations: locations)

        #expect(try context.fetch(FetchDescriptor<Exercise>()).allSatisfy { $0.ownerID != deleted })
        #expect(try context.fetch(FetchDescriptor<Routine>()).allSatisfy { $0.ownerID != deleted })
        #expect(try context.fetch(FetchDescriptor<ScheduledSession>()).allSatisfy { $0.ownerID != deleted })
        #expect(try context.fetch(FetchDescriptor<ExerciseLog>()).allSatisfy { $0.ownerID != deleted })
        #expect(try context.fetchCount(FetchDescriptor<Exercise>()) == 2) // built-in + other account's
        #expect(try context.fetchCount(FetchDescriptor<Routine>()) == 1)
        #expect(try context.fetchCount(FetchDescriptor<ExerciseLog>()) == 1)
        #expect(!FileManager.default.fileExists(atPath: locations.exerciseMedia.appendingPathComponent(deleted.uuidString).path))
        #expect(FileManager.default.fileExists(atPath: locations.exerciseMedia.appendingPathComponent(kept.uuidString).path))
    }
}
