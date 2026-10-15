import Foundation

/// Unowned records are the existing device library. New custom exercises always have an owner.
nonisolated enum ExerciseAccessPolicy {
    static func canRead(ownerID: UUID?, viewerID: UUID?) -> Bool {
        ownerID == nil || ownerID == viewerID
    }

    static func canEdit(isCustom: Bool, ownerID: UUID?, viewerID: UUID?) -> Bool {
        isCustom && ownerID != nil && ownerID == viewerID
    }
}
