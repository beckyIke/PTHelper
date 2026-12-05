import Foundation
import SwiftData

/// Erases everything this device stores for one account: routines, sessions, exercise logs,
/// custom exercises, demonstration media, generated animations and the clinic cache.
/// Guest data and other accounts' data on the same device are left alone.
enum AccountDataEraser {
    struct Locations {
        var exerciseMedia = ExerciseMediaStore.shared.directory
        var generatedAnimations = GeneratedAnimationStore.shared.directory
        var clinical = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Clinical", isDirectory: true)
    }

    @MainActor
    static func eraseLocalData(ownerID: UUID, context: ModelContext, locations: Locations = Locations()) throws {
        // Logs first, then sessions and routines (routine items cascade), then exercises.
        for log in try context.fetch(FetchDescriptor<ExerciseLog>()) where log.ownerID == ownerID {
            context.delete(log)
        }
        for session in try context.fetch(FetchDescriptor<ScheduledSession>()) where session.ownerID == ownerID {
            context.delete(session)
        }
        for routine in try context.fetch(FetchDescriptor<Routine>()) where routine.ownerID == ownerID {
            context.delete(routine)
        }
        for exercise in try context.fetch(FetchDescriptor<Exercise>()) where exercise.ownerID == ownerID {
            context.delete(exercise)
        }
        try context.save()

        // Files are stored in one folder per account.
        let fileManager = FileManager.default
        for root in [locations.exerciseMedia, locations.generatedAnimations, locations.clinical] {
            let folder = root.appendingPathComponent(ownerID.uuidString, isDirectory: true)
            if fileManager.fileExists(atPath: folder.path) {
                try fileManager.removeItem(at: folder)
            }
        }

        UserDefaults.standard.removeObject(forKey: "pthelper.reminders.enabled." + ownerID.uuidString)
        PublicExerciseSync.clearLocalState(ownerID: ownerID)
        try? ClinicalKeychain().remove(key: "pthelper.clinical.auth")
    }
}
