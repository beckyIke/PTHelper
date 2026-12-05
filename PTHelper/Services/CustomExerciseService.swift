import Foundation
import SwiftData

struct CustomExerciseDraft {
    var name = ""
    var instructions = ""
    var category = ExerciseCategory.strength
    var bodyPart = BodyPart.fullBody
    var sets = 3
    var reps = 10
    var isTimeBased = false
    var seconds = 30
    var notes = ""
    var media: ExerciseMedia?
    var generatedAnimation: GeneratedExerciseAnimation?
    var isPublic = false

    init() {}

    init(_ exercise: Exercise) {
        name = exercise.name
        instructions = exercise.exerciseDescription
        category = ExerciseCategory(rawValue: exercise.category) ?? .strength
        bodyPart = BodyPart(rawValue: exercise.bodyPart) ?? .fullBody
        sets = exercise.defaultSets
        reps = max(1, exercise.defaultReps)
        isTimeBased = exercise.isTimeBased
        seconds = max(5, exercise.defaultDurationSeconds)
        notes = exercise.notes
        media = exercise.demonstration
        generatedAnimation = exercise.generatedAnimation
        isPublic = exercise.isPublic
    }

    var isValid: Bool {
        !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && sets > 0 && (isTimeBased ? seconds > 0 : reps > 0)
    }

    fileprivate func apply(to exercise: Exercise) {
        exercise.name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        exercise.exerciseDescription = instructions
        exercise.category = category.rawValue
        exercise.bodyPart = bodyPart.rawValue
        exercise.defaultSets = sets
        exercise.defaultReps = isTimeBased ? 0 : reps
        exercise.defaultDurationSeconds = isTimeBased ? seconds : 0
        exercise.notes = notes
        exercise.demonstrationFileName = media?.fileName
        exercise.demonstrationKind = media?.kind.rawValue
        exercise.generatedAnimationFileName = generatedAnimation?.fileName
        exercise.isPublic = isPublic
    }
}

enum CustomExerciseService {
    enum SaveError: LocalizedError {
        case missingOwner, notOwner, invalid, cannotShare
        var errorDescription: String? {
            switch self {
            case .missingOwner: return "Reopen the exercise editor from your library and try again."
            case .notOwner: return "Only the person who created this exercise can edit it."
            case .invalid: return "Enter a name and valid exercise targets."
            case .cannotShare: return "Sign in to an account to share exercises publicly. Guest exercises stay on this device."
            }
        }
    }

    @discardableResult
    static func save(_ draft: CustomExerciseDraft, editing existing: Exercise? = nil,
                     ownerID: UUID?, canShare: Bool = false, context: ModelContext) throws -> Exercise {
        guard let ownerID else { throw SaveError.missingOwner }
        guard draft.isValid else { throw SaveError.invalid }
        if draft.isPublic && !canShare { throw SaveError.cannotShare }
        if let existing, !existing.canEdit(as: ownerID) { throw SaveError.notOwner }
        if let media = draft.media {
            let url = try ExerciseMediaStore.shared.url(for: media, viewerID: ownerID)
            guard FileManager.default.fileExists(atPath: url.path) else { throw ExerciseMediaStore.MediaError.unavailable }
        }
        if let animation = draft.generatedAnimation {
            guard draft.media?.kind == .video else { throw SaveError.invalid }
            let url = try GeneratedAnimationStore.shared.url(for: animation, viewerID: ownerID)
            let info = try FileManager.default.attributesOfItem(atPath: url.path)
            guard let size = info[.size] as? NSNumber, size.intValue <= GeneratedAnimationPayload.maximumBytes else {
                throw GeneratedAnimationPayload.ValidationError.invalid
            }
            _ = try GeneratedAnimationPayload.decode(Data(contentsOf: url))
        }
        let original = existing.map { CustomExerciseDraft($0) }
        let wasPublic = existing?.isPublic ?? false
        let exercise = existing ?? Exercise(name: draft.name, category: draft.category.rawValue,
                                            bodyPart: draft.bodyPart.rawValue, isCustom: true)
        if existing == nil {
            exercise.ownerID = ownerID
            context.insert(exercise)
        }
        draft.apply(to: exercise)
        do {
            try context.save()
            // Queue the matching server change only once the local save has succeeded.
            PublicExerciseSync.recordSave(exercise, wasPublic: wasPublic, ownerID: ownerID)
            try? context.save()
            return exercise
        } catch {
            if let original { original.apply(to: exercise) }
            else { context.delete(exercise) }
            throw error
        }
    }

    /// Permanently deletes one of your own custom exercises from this device.
    /// It's removed from your routines; past workouts keep the exercise's name.
    /// If it was public it stops being shared, but people who already use it keep their copy.
    static func delete(_ exercise: Exercise, ownerID: UUID?, context: ModelContext) throws {
        guard let ownerID else { throw SaveError.missingOwner }
        guard exercise.canEdit(as: ownerID) else { throw SaveError.notOwner }
        if let remoteID = exercise.remoteID, exercise.isPublic || exercise.publishedMediaPath != nil {
            PublicExerciseSync.queueUnpublish(id: remoteID, mediaPath: exercise.publishedMediaPath,
                                              thumbnailPath: exercise.publishedThumbnailPath, ownerID: ownerID)
        }
        for log in exercise.logs { log.exerciseNameSnapshot = exercise.name }
        let files = [exercise.demonstration, exercise.thumbnail].compactMap { $0 }
        let animation = exercise.generatedAnimation
        context.delete(exercise)
        try context.save()
        Task {
            for file in files { await ExerciseMediaStore.shared.remove(file) }
            if let animation { await GeneratedAnimationStore.shared.remove(animation) }
        }
    }

    /// Explains what deleting will do, for the confirmation prompt.
    static func deletionSummary(_ exercise: Exercise) -> String {
        var parts = ["This can't be undone."]
        let routines = Set(exercise.routineExercises.compactMap { $0.routine?.persistentModelID }).count
        if routines > 0 {
            parts.append("It will be removed from \(routines) routine\(routines == 1 ? "" : "s").")
        }
        if !exercise.logs.isEmpty { parts.append("Your past workouts will still show its name.") }
        if exercise.isPublic {
            parts.append("It will stop being shared. People who already added it to a routine keep their copy.")
        }
        return parts.joined(separator: " ")
    }
}
