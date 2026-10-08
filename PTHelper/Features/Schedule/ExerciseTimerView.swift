import SwiftUI
internal import Combine

// MARK: - Timer

struct ExerciseTimerView: View {
    /// Pass > 0 for countdown mode; 0 for stopwatch (count-up) mode.
    let targetSeconds: Int
    /// Called with the actual elapsed seconds when a countdown finishes.
    var onComplete: ((Int) -> Void)? = nil

    @State private var elapsed: Int = 0
    @State private var isRunning = false
    @State private var isComplete = false
    @State private var completionTrigger = false

    private let clock = Timer.publish(every: 1, on: .main, in: .common).autoconnect()

    private var isCountdown: Bool { targetSeconds > 0 }
    private var displaySeconds: Int {
        isCountdown ? max(0, targetSeconds - elapsed) : elapsed
    }
    private var ringProgress: CGFloat {
        guard isCountdown, targetSeconds > 0 else { return 1 }
        return CGFloat(max(0, targetSeconds - elapsed)) / CGFloat(targetSeconds)
    }

    var body: some View {
        VStack(spacing: 16) {
            // Dial
            ZStack {
                // Track ring
                Circle()
                    .stroke(Color.primary.opacity(0.08), lineWidth: 8)
                    .frame(width: 140, height: 140)

                // Progress ring (countdown only)
                if isCountdown {
                    Circle()
                        .trim(from: 0, to: ringProgress)
                        .stroke(
                            isComplete ? Color.ptSecondary : Color.ptAccent,
                            style: StrokeStyle(lineWidth: 8, lineCap: .round)
                        )
                        .frame(width: 140, height: 140)
                        .rotationEffect(.degrees(-90))
                        .animation(.linear(duration: 1), value: elapsed)
                }

                // Time label
                VStack(spacing: 2) {
                    Text(timeString(displaySeconds))
                        .font(.system(size: 34, weight: .bold, design: .monospaced))
                        .foregroundColor(isComplete ? .ptSecondary : .primary)
                        .contentTransition(.numericText(countsDown: isCountdown))
                        .animation(.default, value: displaySeconds)
                    Text(isComplete ? "Done!" : isCountdown ? "remaining" : "elapsed")
                        .font(.caption)
                        .foregroundColor(isComplete ? .ptSecondary : .secondary)
                }
            }

            // Controls
            GlassEffectContainer(spacing: 24) {
                HStack(spacing: 24) {
                    PTGlassIconButton(systemImage: "arrow.counterclockwise", accessibilityLabel: "Reset") {
                        elapsed = 0
                        isRunning = false
                        isComplete = false
                    }

                    PTGlassIconButton(
                        systemImage: isRunning ? "pause.fill" : "play.fill",
                        size: 64,
                        prominent: true,
                        tint: isComplete ? .ptSecondary : .ptAccent,
                        accessibilityLabel: isRunning ? "Pause" : "Start"
                    ) {
                        guard !isComplete else { return }
                        isRunning.toggle()
                    }
                    .disabled(isComplete)

                    // ±30 s nudge (useful for time-based rest periods)
                    PTGlassIconButton(
                        systemImage: isCountdown ? "minus" : "plus",
                        accessibilityLabel: isCountdown ? "Subtract 30 seconds" : "Add 30 seconds"
                    ) {
                        if isCountdown {
                            elapsed = max(0, elapsed - 30)
                        } else {
                            elapsed += 30
                        }
                    }
                    .disabled(isComplete)
                }
            }

            if isCountdown {
                Text(isComplete ? "Timer complete — adjust the duration above if needed."
                               : "Timer will auto-fill duration when it reaches zero.")
                    .font(.caption)
                    .foregroundColor(.secondary)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal)
            }
        }
        .padding(.vertical, 8)
        .onReceive(clock) { _ in
            guard isRunning else { return }
            elapsed += 1
            if isCountdown && elapsed >= targetSeconds {
                isRunning = false
                isComplete = true
                completionTrigger.toggle()
                onComplete?(elapsed)
            }
        }
        .sensoryFeedback(.success, trigger: completionTrigger)
    }

    private func timeString(_ seconds: Int) -> String {
        let m = seconds / 60
        let s = seconds % 60
        return String(format: "%d:%02d", m, s)
    }
}
