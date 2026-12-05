import Foundation
import SwiftData

/// Creates and refreshes the small images shown next to custom exercises in lists.
@MainActor
enum ExerciseThumbnails {
    private static var working: Set<String> = []

    static func ensure(_ exercise: Exercise, ownerID: UUID?) async {
        guard let ownerID, exercise.isCustom, exercise.ownerID == ownerID else { return }
        if exercise.isSharedCopy {
            await PublicExerciseSync.downloadThumbnailIfNeeded(exercise, ownerID: ownerID)
            return
        }
        guard let media = exercise.demonstration else {
            if exercise.thumbnailFileName != nil {
                PublicExerciseSync.removeThumbnail(exercise)
                try? exercise.modelContext?.save()
            }
            return
        }
        guard exercise.thumbnailFileName == nil || exercise.thumbnailSourceFileName != media.fileName,
              !working.contains(media.fileName) else { return }
        working.insert(media.fileName)
        defer { working.remove(media.fileName) }
        guard let thumbnail = try? await ExerciseMediaStore.shared.makeThumbnail(from: media) else { return }
        // The demonstration may have changed while the thumbnail was being made.
        guard exercise.demonstration == media else {
            await ExerciseMediaStore.shared.remove(thumbnail)
            return
        }
        let old = exercise.thumbnail
        exercise.thumbnailFileName = thumbnail.fileName
        exercise.thumbnailSourceFileName = media.fileName
        try? exercise.modelContext?.save()
        if let old { await ExerciseMediaStore.shared.remove(old) }
    }
}
