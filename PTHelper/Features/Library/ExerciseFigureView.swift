import SwiftUI

/// Looping activity figure demonstrating an exercise, drawn live from joint data.
/// Crops to the scene's own bounds and shows a single still pose when Reduce Motion is on.
/// Both styles use the app palette; fitness figures include an adaptive background and captions.
struct ExerciseFigureView: View {
    let animation: ExerciseAnimation
    var isPlaying = true

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    @State private var clock = ExerciseAnimationClock()

    private var shouldPlay: Bool { isPlaying && !reduceMotion && scenePhase == .active }

    var body: some View {
        let renderer = ExerciseFigureRenderer(animation: animation)
        // Read the clock here, not only inside the timeline's closure. Otherwise SwiftUI doesn't update this view
        // when `onAppear` starts the clock, and a figure that appears already playing stays frozen.
        let clock = clock
        TimelineView(.animation(paused: !shouldPlay)) { context in
            let position = reduceMotion
                ? Double(animation.stillFrame)
                : animation.framePosition(at: clock.time(at: context.date))
            Canvas { canvas, size in
                var r = renderer
                r.cuePosition = reduceMotion
                    ? Double(animation.stillFrame)
                    : animation.framePosition(at: clock.time(at: context.date) * 0.4)
                r.draw(atFrame: position, in: &canvas, size: size)
            }
        }
        .aspectRatio(renderer.frame.width / max(renderer.frame.height, 0.01), contentMode: .fit)
        .clipShape(RoundedRectangle(cornerRadius: animation.figureStyle == .fitness ? 20 : 0))
        .accessibilityElement()
        .accessibilityLabel("Animation showing how to do \(animation.name)")
        .accessibilityValue(animation.cues.map(\.label).joined(separator: ". "))
        .accessibilityAddTraits(.isImage)
        .onAppear { self.clock.restart(playing: shouldPlay) }
        .onChange(of: shouldPlay) { _, playing in self.clock.setPlaying(playing) }
        .onChange(of: animation.name) { _, _ in self.clock.restart(playing: shouldPlay) }
    }
}

#Preview {
    if let animation = ExerciseAnimation.named("Bird Dog") {
        ExerciseFigureView(animation: animation)
            .padding()
            .ptGlass()
            .padding()
            .background { PTAmbientBackground().ignoresSafeArea() }
    }
}
