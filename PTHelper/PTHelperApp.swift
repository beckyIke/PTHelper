import SwiftUI
import SwiftData
internal import Auth

@main
struct PTHelperApp: App {
    @State private var authVM = AuthViewModel()

    init() {
        applyAppearance()
        WorkoutReminders.shared.configure(context: sharedModelContainer.mainContext)
        WatchCompanion.shared.configure(context: sharedModelContainer.mainContext)
    }

    var sharedModelContainer: ModelContainer = {
        let schema = Schema([
            Exercise.self,
            Routine.self,
            RoutineExercise.self,
            ScheduledSession.self,
            ExerciseLog.self,
        ])

        do {
            return try ModelContainer(for: schema)
        } catch {
            // Never erase a user's routines and history when loading or migrating a store fails.
            fatalError("Could not open the existing model store: \(error)")
        }
    }()

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environment(authVM)
                .onAppear {
                    let ctx = sharedModelContainer.mainContext
                    Task {
                        await SupabaseExerciseSync.sync(context: ctx)
                        RecurrenceManager.generateUpcomingSessions(context: ctx)
                    }
                }
                // Share queued public exercises and fetch other people's, on launch and after signing in.
                .task(id: authVM.isSignedIn ? authVM.currentUser?.id : nil) {
                    await PublicExerciseSync.run(ownerID: authVM.isSignedIn ? authVM.currentUser?.id : nil,
                                                 context: sharedModelContainer.mainContext)
                }
        }
        .modelContainer(sharedModelContainer)
    }
}

// MARK: - UIAppearance

/// Serif bar titles on transparent bars, so the system Liquid Glass bars and scroll-edge effects show through.
private func applyAppearance() {
    let navAppearance = UINavigationBarAppearance()
    navAppearance.configureWithTransparentBackground()

    if let serifDescriptor = UIFont.systemFont(ofSize: 34, weight: .bold)
        .fontDescriptor.withDesign(.serif) {
        navAppearance.largeTitleTextAttributes = [
            .font: UIFont(descriptor: serifDescriptor, size: 34),
            .foregroundColor: UIColor.label,
        ]
    }
    if let serifDescriptor = UIFont.systemFont(ofSize: 17, weight: .semibold)
        .fontDescriptor.withDesign(.serif) {
        navAppearance.titleTextAttributes = [
            .font: UIFont(descriptor: serifDescriptor, size: 17),
            .foregroundColor: UIColor.label,
        ]
    }

    UINavigationBar.appearance().standardAppearance   = navAppearance
    UINavigationBar.appearance().scrollEdgeAppearance = navAppearance
    UINavigationBar.appearance().compactAppearance    = navAppearance
}
