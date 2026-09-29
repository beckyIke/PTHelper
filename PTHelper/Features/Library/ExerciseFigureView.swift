import SwiftUI

/// Looping activity figure demonstrating an exercise, drawn live from joint data.
/// Crops to the scene's own bounds and shows a single still pose when Reduce Motion is on.
/// Both styles use the app palette; fitness figures include an adaptive background and captions.
struct ExerciseFigureView: View {
    let animation: ExerciseAnimation
    var isPlaying = true

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var startDate = Date()

    var body: some View {
        let renderer = ExerciseFigureRenderer(animation: animation)
        TimelineView(.animation(paused: !isPlaying || reduceMotion)) { context in
            let position = reduceMotion
                ? Double(animation.stillFrame)
                : animation.framePosition(at: context.date.timeIntervalSince(startDate))
            Canvas { canvas, size in
                renderer.draw(atFrame: position, in: &canvas, size: size)
            }
        }
        .aspectRatio(renderer.frame.width / max(renderer.frame.height, 0.01), contentMode: .fit)
        .clipShape(RoundedRectangle(cornerRadius: animation.figureStyle == .fitness ? 20 : 0))
        .accessibilityElement()
        .accessibilityLabel("Animation showing how to do \(animation.name)")
        .accessibilityValue(animation.cues.map(\.label).joined(separator: ". "))
        .accessibilityAddTraits(.isImage)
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
