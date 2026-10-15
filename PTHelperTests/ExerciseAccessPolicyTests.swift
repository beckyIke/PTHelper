import Foundation
import Testing
@testable import PTHelper

struct ExerciseAccessPolicyTests {
    @Test func privateExercisesAreOnlyVisibleToTheirOwner() {
        let owner = UUID(), other = UUID()
        #expect(ExerciseAccessPolicy.canRead(ownerID: owner, viewerID: owner))
        #expect(!ExerciseAccessPolicy.canRead(ownerID: owner, viewerID: other))
        #expect(!ExerciseAccessPolicy.canRead(ownerID: owner, viewerID: nil))
    }

    @Test func globalAndLegacyLibraryRemainsAvailable() {
        #expect(ExerciseAccessPolicy.canRead(ownerID: nil, viewerID: UUID()))
        #expect(ExerciseAccessPolicy.canRead(ownerID: nil, viewerID: nil))
    }

    @Test func onlyOwnersCanEditCustomExercises() {
        let owner = UUID()
        #expect(ExerciseAccessPolicy.canEdit(isCustom: true, ownerID: owner, viewerID: owner))
        #expect(!ExerciseAccessPolicy.canEdit(isCustom: true, ownerID: owner, viewerID: UUID()))
        #expect(!ExerciseAccessPolicy.canEdit(isCustom: true, ownerID: nil, viewerID: nil))
        #expect(!ExerciseAccessPolicy.canEdit(isCustom: false, ownerID: owner, viewerID: owner))
    }
}
