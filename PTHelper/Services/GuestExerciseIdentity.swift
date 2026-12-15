import Foundation

/// A local owner for guest content, independent of Supabase authentication.
/// Keep this identity when leaving guest mode so returning guests retain their library.
enum GuestExerciseIdentity {
    private static let storageKey = "pthelper.guestExerciseOwnerID"

    static func ownerID(in defaults: UserDefaults = .standard) -> UUID {
        if let stored = defaults.string(forKey: storageKey), let ownerID = UUID(uuidString: stored) {
            return ownerID
        }
        let ownerID = UUID()
        defaults.set(ownerID.uuidString, forKey: storageKey)
        return ownerID
    }
}
