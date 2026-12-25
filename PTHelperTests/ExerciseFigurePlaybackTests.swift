import SwiftUI
import Testing
import UIKit
@testable import PTHelper

/// Checks that the figure on screen really moves, not just that the clock's arithmetic is right.
@MainActor
@Suite(.serialized)
struct ExerciseFigurePlaybackTests {
    @Observable final class Playback { var isPlaying = false }

    private struct Host: View {
        let animation: ExerciseAnimation
        let playback: Playback
        var body: some View {
            ExerciseFigureView(animation: animation, isPlaying: playback.isPlaying)
                // A hosting controller outside the app's own scene doesn't report an active phase.
                .environment(\.scenePhase, .active)
        }
    }

    /// A workout shows the figure paused, then plays it when Start is tapped.
    @Test(arguments: ["Single Leg Balance with Arm Reach", "Single Leg Stance", "Bird Dog", "Glute Bridges"])
    func figureMovesOnFirstPlay(name: String) async throws {
        let animation = try #require(ExerciseAnimation.named(name))
        let scene = try #require(UIApplication.shared.connectedScenes.first as? UIWindowScene)
        let previous = scene.windows.first { $0.isKeyWindow }
        let window = UIWindow(windowScene: scene)
        window.frame = CGRect(x: 0, y: 0, width: 393, height: 600)
        defer { window.isHidden = true; previous?.makeKeyAndVisible() }

        let playback = Playback()
        window.rootViewController = UIHostingController(rootView: Host(animation: animation, playback: playback))
        window.makeKeyAndVisible()
        try await Task.sleep(for: .milliseconds(700))
        let start = snapshot(window)
        try await Task.sleep(for: .milliseconds(500))
        #expect(snapshot(window) == start, "Moved before playing")

        playback.isPlaying = true
        #expect(try await moves(window, from: start), "Did not move on first play")

        playback.isPlaying = false
        try await Task.sleep(for: .milliseconds(300))
        let paused = snapshot(window)
        try await Task.sleep(for: .milliseconds(500))
        #expect(snapshot(window) == paused, "Kept moving while paused")

        playback.isPlaying = true
        #expect(try await moves(window, from: paused), "Did not move after resuming")
    }

    /// After a break the figure is created while the workout is already running.
    @Test(arguments: ["Single Leg Balance with Arm Reach", "Bird Dog"])
    func figureMovesWhenItAppearsPlaying(name: String) async throws {
        let animation = try #require(ExerciseAnimation.named(name))
        let scene = try #require(UIApplication.shared.connectedScenes.first as? UIWindowScene)
        let previous = scene.windows.first { $0.isKeyWindow }
        let window = UIWindow(windowScene: scene)
        window.frame = CGRect(x: 0, y: 0, width: 393, height: 600)
        defer { window.isHidden = true; previous?.makeKeyAndVisible() }
        let playback = Playback()
        playback.isPlaying = true
        window.rootViewController = UIHostingController(rootView: Host(animation: animation, playback: playback))
        window.makeKeyAndVisible()
        try await Task.sleep(for: .milliseconds(500))
        #expect(try await moves(window, from: snapshot(window)), "Did not move after appearing")

        playback.isPlaying = false
        try await Task.sleep(for: .milliseconds(300))
        let paused = snapshot(window)
        playback.isPlaying = true
        #expect(try await moves(window, from: paused), "Did not move after resuming")
    }

    private func moves(_ window: UIWindow, from still: Data?) async throws -> Bool {
        for _ in 0..<12 {
            try await Task.sleep(for: .milliseconds(250))
            if snapshot(window) != still { return true }
        }
        return false
    }

    private func snapshot(_ window: UIWindow) -> Data? {
        UIGraphicsImageRenderer(bounds: window.bounds).image { _ in
            window.drawHierarchy(in: window.bounds, afterScreenUpdates: false)
        }.pngData()
    }
}
