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
    }
}

enum CustomExerciseService {
    enum SaveError: LocalizedError {
        case missingOwner, notOwner, invalid
        var errorDescription: String? {
            switch self {
            case .missingOwner: return "Reopen the exercise editor from your library and try again."
            case .notOwner: return "Only the person who created this exercise can edit it."
            case .invalid: return "Enter a name and valid exercise targets."
            }
        }
    }

    @discardableResult
    static func save(_ draft: CustomExerciseDraft, editing existing: Exercise? = nil,
                     ownerID: UUID?, context: ModelContext) throws -> Exercise {
        guard let ownerID else { throw SaveError.missingOwner }
        guard draft.isValid else { throw SaveError.invalid }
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
        let exercise = existing ?? Exercise(name: draft.name, category: draft.category.rawValue,
                                            bodyPart: draft.bodyPart.rawValue, isCustom: true)
        if existing == nil {
            exercise.ownerID = ownerID
            context.insert(exercise)
        }
        draft.apply(to: exercise)
        do {
            try context.save()
            return exercise
        } catch {
            if let original { original.apply(to: exercise) }
            else { context.delete(exercise) }
            throw error
        }
    }
}
