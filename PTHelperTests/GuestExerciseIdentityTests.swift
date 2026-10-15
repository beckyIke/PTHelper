import Foundation
import Testing
@testable import PTHelper

@MainActor
struct GuestExerciseIdentityTests {
    @Test func guestIdentitySurvivesRelaunchAndLeavingGuestMode() throws {
        let suite = "GuestExerciseIdentityTests.\(UUID())"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        defaults.set(true, forKey: "pthelper.isGuest")
        let owner = GuestExerciseIdentity.ownerID(in: defaults)
        // Signing in or leaving guest mode clears the mode flag, not the local identity.
        defaults.removeObject(forKey: "pthelper.isGuest")
        let reopened = try #require(UserDefaults(suiteName: suite))
        #expect(GuestExerciseIdentity.ownerID(in: reopened) == owner)
        reopened.set(true, forKey: "pthelper.isGuest")
        #expect(GuestExerciseIdentity.ownerID(in: reopened) == owner)
    }

    @Test func separateDeviceStoresHaveSeparateGuestIdentities() throws {
        let firstSuite = "GuestExerciseIdentityTests.\(UUID())"
        let secondSuite = "GuestExerciseIdentityTests.\(UUID())"
        let first = try #require(UserDefaults(suiteName: firstSuite))
        let second = try #require(UserDefaults(suiteName: secondSuite))
        defer {
            first.removePersistentDomain(forName: firstSuite)
            second.removePersistentDomain(forName: secondSuite)
        }
        #expect(GuestExerciseIdentity.ownerID(in: first) != GuestExerciseIdentity.ownerID(in: second))
    }

    @Test func guestsCanEditTheirContentWithoutAccessingAccountContent() throws {
        let suite = "GuestExerciseIdentityTests.\(UUID())"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let guest = GuestExerciseIdentity.ownerID(in: defaults)
        let account = UUID()
        #expect(ExerciseAccessPolicy.canRead(ownerID: guest, viewerID: guest))
        #expect(ExerciseAccessPolicy.canEdit(isCustom: true, ownerID: guest, viewerID: guest))
        #expect(!ExerciseAccessPolicy.canRead(ownerID: account, viewerID: guest))
        #expect(!ExerciseAccessPolicy.canRead(ownerID: guest, viewerID: account))
        #expect(!ExerciseAccessPolicy.canEdit(isCustom: true, ownerID: account, viewerID: guest))
        #expect(ExerciseAccessPolicy.canRead(ownerID: nil, viewerID: guest))
    }
}
