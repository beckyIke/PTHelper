import SwiftUI

/// Static, vector preview of the exercise's working pose, using the detail screen's figure renderer.
struct ExerciseIconView: View {
    let exerciseName: String
    var fallbackSystemImage = "figure.walk"

    var body: some View {
        Group {
            if let animation = ExerciseAnimation.icon(named: exerciseName) {
                Canvas { context, size in
                    ExerciseFigureRenderer(animation: animation, isIcon: true)
                        .draw(atFrame: 0, in: &context, size: size)
                }
            } else {
                Image(systemName: fallbackSystemImage)
                    .font(.body.weight(.semibold))
                    .foregroundStyle(Color.ptAccent)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(Color.ptAccent.opacity(0.15))
            }
        }
        .frame(width: 48, height: 48)
        .clipShape(RoundedRectangle(cornerRadius: PTRadius.sm))
        .accessibilityHidden(true) // The row already announces the exercise's name.
    }
}
