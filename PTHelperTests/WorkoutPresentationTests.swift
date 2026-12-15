import SwiftUI
import SwiftData
import Testing
import UIKit
@testable import PTHelper

@MainActor
@Suite(.serialized)
struct WorkoutPresentationTests {
    /// Exercises native sheet presentation and captures real layouts for visual inspection.
    @Test func capturesPlayerStates() async throws {
        let container = try ModelContainer(for: Exercise.self, Routine.self, RoutineExercise.self,
                                           ScheduledSession.self, ExerciseLog.self,
                                           configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        let context = container.mainContext
        SeedData.seedIfNeeded(context: context)
        let library = try context.fetch(FetchDescriptor<Exercise>())
        let balance = try #require(library.first { $0.name == "Single Leg Stance" })
        let calf = try #require(library.first { $0.name == "Calf Stretch (Gastrocnemius)" })
        let routine = Routine(name: "Daily balance")
        context.insert(routine)
        for (index, exercise) in [balance, calf].enumerated() {
            let re = RoutineExercise(exercise: exercise, sets: 2, reps: 0,
                                     durationSeconds: 30, order: index, perSide: true)
            re.routine = routine
            context.insert(re)
        }
        let session = ScheduledSession(routine: routine, scheduledDate: Date())
        context.insert(session)
        let scene = try #require(UIApplication.shared.connectedScenes.first as? UIWindowScene)
        let previous = scene.windows.first { $0.isKeyWindow }
        let window = UIWindow(windowScene: scene)
        window.frame = CGRect(x: 0, y: 0, width: 393, height: 852)
        defer { window.isHidden = true; previous?.makeKeyAndVisible() }
        let directory = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("WorkoutPreviews")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        for screen in ["exercise", "rest", "instructions", "settings", "skip", "restart", "summary",
                       "large-text", "dark", "rest-dark", "rest-large-text", "settings-large-text",
                       "instructions-large-text", "small", "landscape"] {
            let largeText = screen.contains("large-text")
            let dark = screen.contains("dark")
            let state = ["rest", "settings", "instructions"].first { screen.hasPrefix($0) }
                ?? (["large-text", "dark", "small", "landscape"].contains(screen) ? "exercise" : screen)
            window.frame = CGRect(origin: .zero, size: screen == "small" ? CGSize(width: 320, height: 568)
                                  : screen == "landscape" ? CGSize(width: 852, height: 393)
                                  : CGSize(width: 393, height: 852))
            let content = SessionWorkoutView.preview(session: session,
                screen: state)
                .modelContainer(container)
                .environment(\.dynamicTypeSize, largeText ? .accessibility2 : .large)
                .environment(\.colorScheme, dark ? .dark : .light)
                .environment(\.verticalSizeClass, screen == "landscape" ? .compact : .regular)
            let controller = UIHostingController(rootView: content)
            window.rootViewController = controller
            window.makeKeyAndVisible()
            try await Task.sleep(for: .milliseconds(800))
            controller.view.layoutIfNeeded()
            let image = UIGraphicsImageRenderer(bounds: window.bounds).image { _ in
                window.drawHierarchy(in: window.bounds, afterScreenUpdates: true)
            }
            let data = try #require(image.pngData())
            try data.write(to: directory.appendingPathComponent("\(screen).png"))
            #expect(controller.view.bounds.width > 0)
        }
        print("Workout preview images: \(directory.path)")
    }
    @Test func capturesVideoAnimationEditor() async throws {
        let owner = UUID()
        let fixture = try #require(Bundle(for: VideoEditorFixtureBundle.self)
            .url(forResource: "demonstration", withExtension: "mov"))
        let media = try await ExerciseMediaStore.shared.importFile(fixture, kind: .video, ownerID: owner)
        defer { Task { await ExerciseMediaStore.shared.remove(media) } }
        let scene = try #require(UIApplication.shared.connectedScenes.first as? UIWindowScene)
        let previous = scene.windows.first { $0.isKeyWindow }
        let window = UIWindow(windowScene: scene)
        defer { window.isHidden = true; previous?.makeKeyAndVisible() }
        let directory = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("VideoAnimationPreviews")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        for variant in ["trim", "trim-dark", "trim-large-text"] {
            window.frame = CGRect(x: 0, y: 0, width: 393, height: 852)
            let content = VideoAnimationEditor(media: media, exerciseName: "My exercise") { _ in }
                .environment(\.exerciseOwnerID, owner)
                .environment(\.colorScheme, variant == "trim-dark" ? .dark : .light)
                .environment(\.dynamicTypeSize, variant == "trim-large-text" ? .accessibility2 : .large)
            let controller = UIHostingController(rootView: content)
            window.rootViewController = controller
            window.makeKeyAndVisible()
            try await Task.sleep(for: .milliseconds(700))
            controller.view.layoutIfNeeded()
            let image = UIGraphicsImageRenderer(bounds: window.bounds).image { _ in
                window.drawHierarchy(in: window.bounds, afterScreenUpdates: true)
            }
            try #require(image.pngData()).write(to: directory.appendingPathComponent("\(variant).png"))
            #expect(controller.view.bounds.width == 393)
        }
        print("Video animation previews: \(directory.path)")
    }

}

private final class VideoEditorFixtureBundle {}
