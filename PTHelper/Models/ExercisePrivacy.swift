import SwiftUI

private struct ExerciseOwnerKey: EnvironmentKey {
    static let defaultValue: UUID? = nil
}

private struct GuestExerciseOwnerKey: EnvironmentKey {
    static let defaultValue = false
}

extension EnvironmentValues {
    var exerciseOwnerID: UUID? {
        get { self[ExerciseOwnerKey.self] }
        set { self[ExerciseOwnerKey.self] = newValue }
    }

    var isGuestExerciseOwner: Bool {
        get { self[GuestExerciseOwnerKey.self] }
        set { self[GuestExerciseOwnerKey.self] = newValue }
    }
}

private struct PrivateExerciseContent: ViewModifier {
    let allowed: Bool

    @ViewBuilder func body(content: Content) -> some View {
        if allowed { content }
        else {
            ContentUnavailableView("Private exercise", systemImage: "lock.fill",
                description: Text("Return to the account or guest mode where this content was created to access it."))
        }
    }
}

extension View {
    func privateExerciseContent(allowed: Bool) -> some View {
        modifier(PrivateExerciseContent(allowed: allowed))
    }
}

extension Exercise {
    func isAccessible(to viewerID: UUID?) -> Bool {
        ExerciseAccessPolicy.canRead(ownerID: ownerID, viewerID: viewerID)
    }

    func canEdit(as viewerID: UUID?) -> Bool {
        !isSharedCopy && ExerciseAccessPolicy.canEdit(isCustom: isCustom, ownerID: ownerID, viewerID: viewerID)
    }

    /// A read-only copy of another person's public exercise.
    var isSharedCopy: Bool { sharedCreatorID != nil }

    /// Shown in the library and exercise pickers. Retired shared copies stay only inside existing routines.
    func isListed(for viewerID: UUID?) -> Bool {
        isAccessible(to: viewerID) && !sharedRetired
    }

    var bundledAnimation: ExerciseAnimation? { isCustom ? nil : ExerciseAnimation.named(name) }
}

extension Exercise {
    var generatedAnimation: GeneratedExerciseAnimation? {
        guard isCustom, let ownerID, let generatedAnimationFileName else { return nil }
        return GeneratedExerciseAnimation(ownerID: ownerID, fileName: generatedAnimationFileName)
    }

    var thumbnail: ExerciseMedia? {
        guard let ownerID, let thumbnailFileName else { return nil }
        return ExerciseMedia(ownerID: ownerID, fileName: thumbnailFileName, kind: .image)
    }

    var demonstration: ExerciseMedia? {
        guard let ownerID, let demonstrationFileName, let demonstrationKind,
              let kind = ExerciseMedia.Kind(rawValue: demonstrationKind) else { return nil }
        return ExerciseMedia(ownerID: ownerID, fileName: demonstrationFileName, kind: kind)
    }
}


extension Routine {
    func isAccessible(to viewerID: UUID?) -> Bool {
        ExerciseAccessPolicy.canRead(ownerID: ownerID, viewerID: viewerID)
            && exercises.allSatisfy { $0.exercise?.isAccessible(to: viewerID) ?? true }
    }

    /// Keep the routine and its existing sessions private even if the exercise is later removed.
    func includePrivateExercise(_ exercise: Exercise) {
        guard let owner = exercise.ownerID else { return }
        ownerID = owner
        for session in sessions {
            session.ownerID = owner
            for log in session.logs { log.ownerID = owner }
        }
    }
}

extension ScheduledSession {
    func isAccessible(to viewerID: UUID?) -> Bool {
        ExerciseAccessPolicy.canRead(ownerID: ownerID, viewerID: viewerID)
            && (routine?.isAccessible(to: viewerID) ?? true)
            && logs.allSatisfy {
                ExerciseAccessPolicy.canRead(ownerID: $0.ownerID, viewerID: viewerID)
                    && ($0.exercise?.isAccessible(to: viewerID) ?? true)
            }
    }
}

extension ExerciseLog {
    func isAccessible(to viewerID: UUID?) -> Bool {
        ExerciseAccessPolicy.canRead(ownerID: ownerID, viewerID: viewerID)
            && (exercise?.isAccessible(to: viewerID) ?? true)
            && ExerciseAccessPolicy.canRead(ownerID: session?.ownerID, viewerID: viewerID)
            && (session?.routine?.isAccessible(to: viewerID) ?? true)
    }
}
