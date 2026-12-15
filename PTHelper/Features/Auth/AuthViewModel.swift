import Foundation
import SwiftData
import Supabase

@Observable
@MainActor
final class AuthViewModel {
    var session: Session?
    var profile: UserProfile?
    var isLoading = false
    var errorMessage: String?

    private(set) var isGuest: Bool
    /// The server ended the session while the app was in use (revoked or failed token refresh).
    /// The app stays open — data is local — and prompts the user to sign in again instead of
    /// replacing the whole UI with the login screen mid-workout.
    private(set) var sessionExpired = false
    /// Set while the user is signing out themselves, so that sign-out isn't treated as an expiry.
    private var isSigningOut = false
    private var expiredOwnerID: UUID?
    private let guestExerciseOwnerID = GuestExerciseIdentity.ownerID()

    var isAuthorized: Bool { isSignedIn || isGuest || sessionExpired }
    var isSignedIn: Bool { session != nil }
    var currentUser: User? { session?.user }
    /// Guest ownership survives relaunches and account switches without becoming an account record.
    /// Account ownership remains stable through a token interruption.
    var exerciseOwnerID: UUID? {
        if let userID = currentUser?.id { return userID }
        if isGuest { return guestExerciseOwnerID }
        return sessionExpired ? expiredOwnerID : nil
    }

    init() {
        isGuest = UserDefaults.standard.bool(forKey: "pthelper.isGuest")
        Task { await listenForAuthChanges() }
    }

    // MARK: - Auth state

    private func listenForAuthChanges() async {
        for await (event, session) in supabase.auth.authStateChanges {
            if event == .signedOut {
                // Only an unexpected sign-out while signed in counts as an expiry; the user's own sign-out doesn't.
                if self.session != nil && !isSigningOut {
                    expiredOwnerID = self.session?.user.id
                    sessionExpired = true
                }
                isSigningOut = false
            }
            self.session = session
            if let session {
                expiredOwnerID = nil
                sessionExpired = false
                clearGuestMode()
                await loadProfile(userId: session.user.id)
            } else {
                profile = nil
            }
        }
    }

    // MARK: - Guest

    func continueAsGuest() {
        expiredOwnerID = nil
        sessionExpired = false
        isGuest = true
        UserDefaults.standard.set(true, forKey: "pthelper.isGuest")
    }

    func clearGuestMode() {
        isGuest = false
        UserDefaults.standard.removeObject(forKey: "pthelper.isGuest")
    }

    // MARK: - Sign in / up / out

    func signIn(email: String, password: String) async {
        await run {
            try await supabase.auth.signIn(email: email, password: password)
        }
    }

    func signUp(email: String, password: String) async {
        await run {
            try await supabase.auth.signUp(email: email, password: password)
        }
    }

    func signOut() async {
        WorkoutReminders.shared.deactivate()
        expiredOwnerID = nil
        // Cleared when the resulting `.signedOut` event arrives — it's delivered asynchronously.
        isSigningOut = session != nil
        clearGuestMode()
        sessionExpired = false
        await run { try await supabase.auth.signOut() }
    }

    /// Permanently deletes the signed-in account on the server, then everything this device
    /// stores for it. The server goes first so a failed request leaves the account intact.
    /// Returns true when the account was deleted.
    @discardableResult
    func deleteAccount(context: ModelContext) async -> Bool {
        guard let userID = currentUser?.id else { return false }
        isLoading = true
        errorMessage = nil
        defer { isLoading = false }

        do {
            try await supabase.rpc("delete_my_account").execute()
        } catch {
            errorMessage = "Your account couldn't be deleted. Check your connection and try again."
            return false
        }

        WorkoutReminders.shared.deactivate()
        do {
            try AccountDataEraser.eraseLocalData(ownerID: userID, context: context)
        } catch {
            errorMessage = "Your account was deleted, but some data on this device couldn't be removed. Deleting the app removes it."
        }

        // The account no longer exists, so only the local session needs clearing.
        expiredOwnerID = nil
        isSigningOut = true
        clearGuestMode()
        sessionExpired = false
        try? await supabase.auth.signOut(scope: .local)
        return true
    }

    func resetPassword(email: String) async {
        await run { try await supabase.auth.resetPasswordForEmail(email) }
    }

    // MARK: - Profile

    func loadProfile(userId: UUID) async {
        do {
            profile = try await supabase
                .from("profiles")
                .select()
                .eq("id", value: userId.uuidString)
                .single()
                .execute()
                .value
        } catch {
            profile = UserProfile(id: userId)
        }
    }

    func saveProfile(fullName: String, username: String) async {
        guard let userId = currentUser?.id else { return }
        await run {
            try await supabase
                .from("profiles")
                .upsert([
                    "id": userId.uuidString,
                    "full_name": fullName,
                    "username": username.isEmpty ? nil : username,
                ])
                .execute()
            await loadProfile(userId: userId)
        }
    }

    // MARK: - Helpers

    private func run(_ block: () async throws -> Void) async {
        isLoading = true
        errorMessage = nil
        do {
            try await block()
        } catch {
            errorMessage = error.localizedDescription
        }
        isLoading = false
    }
}
