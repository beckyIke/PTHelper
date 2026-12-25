import SwiftUI
import WatchKit

struct WatchWorkoutView: View {
    @Environment(WatchWorkoutStore.self) private var store
    @State private var showingEnd = false
    @State private var showingDiscard = false
    @State private var showingSkip = false

    private var player: RoutinePlayer { store.active?.player ?? RoutinePlayer(exercises: []) }
    private var exercise: WatchExercise? {
        guard let index = player.currentIndex, let items = store.active?.workout.exercises,
              items.indices.contains(index) else { return nil }
        return items[index]
    }

    var body: some View {
        Group {
            if player.finished || store.active?.invalidated == true {
                review
            } else {
                TabView {
                    GeometryReader { geometry in
                        ScrollView {
                            VStack(spacing: 4) {
                                Text(exercise?.plan.name ?? "Exercise")
                                    .font(.system(.headline, design: .rounded)).multilineTextAlignment(.center)
                                    .fixedSize(horizontal: false, vertical: true)
                                Text(exercise?.plan.stepTitle(player.currentResult?.completedSteps ?? 0) ?? "")
                                    .font(.caption2).foregroundStyle(.secondary).multilineTextAlignment(.center)
                                if let exercise {
                                    WatchDemonstrationView(exercise: exercise, isPlaying: player.isRunning && player.phase == .exercise)
                                        .frame(height: max(55, min(110, geometry.size.height * 0.36)))
                                }
                                Text(phaseLabel).font(.caption2.bold())
                                    .foregroundStyle(player.phase == .rest ? Color.green : Color.ptAccent)
                                    .multilineTextAlignment(.center)
                                    .fixedSize(horizontal: false, vertical: true)
                                Text(timerText)
                                    .font(.system(size: 36, weight: .semibold, design: .rounded)).monospacedDigit()
                                    .minimumScaleFactor(0.6).lineLimit(1)
                                    .accessibilityLabel(player.current?.isTimed == true || player.phase != .exercise
                                        ? "\(player.remaining) seconds remaining" : "\(player.currentResult?.activeSeconds ?? 0) seconds active")
                                HStack(spacing: 8) {
                                    Button {
                                        player.isRunning ? store.pause() : store.resume()
                                    } label: { Image(systemName: player.isRunning ? "pause.fill" : "play.fill").frame(minHeight: 30) }
                                        .accessibilityLabel(player.isRunning ? "Pause workout" : "Resume workout")
                                    if player.phase == .rest {
                                        Button("Next") { store.next() }.accessibilityLabel("Skip rest and continue")
                                    } else if player.canFinishSet {
                                        Button("Set done") { store.finishSet() }.accessibilityLabel("Finish repetition set")
                                    }
                                }.buttonStyle(.borderedProminent)
                            }.padding(.horizontal, 4)
                        }
                    }
                    .accessibilityIdentifier("watchWorkoutPlayer")
                    ScrollView {
                        VStack(alignment: .leading, spacing: 12) {
                            Text("Exercise \((player.currentIndex ?? 0) + 1) of \(player.exercises.count)")
                                .font(.caption).foregroundStyle(.secondary)
                            Text(exercise?.plan.name ?? "Exercise").font(.headline)
                            if let current = player.current, !current.isTimed {
                                Text("Complete \(current.reps) reps at your own pace, then tap Set done.").font(.footnote)
                            }
                            Text(exercise?.instructions.isEmpty == false ? exercise!.instructions : "Move gently and stay within a comfortable range.")
                                .font(.footnote)
                            if player.phase == .rest { Button("Add 15s rest") { store.addRest() } }
                            Button("Skip exercise") { store.pause(); showingSkip = true }
                                .disabled(player.phase == .rest)
                            Button("End workout", role: .destructive) { store.pause(); showingEnd = true }
                        }.padding(.horizontal, 6)
                    }
                }.tabViewStyle(.verticalPage)
            }
        }
        .confirmationDialog("End this workout?", isPresented: $showingEnd) {
            Button("End and review", role: .destructive) { store.end() }
            Button("Keep going", role: .cancel) { store.resume() }
        } message: { Text("Completed work will be kept. Remaining exercises will be marked not attempted.") }
        .confirmationDialog("Why skip this exercise?", isPresented: $showingSkip) {
            Button("Pain or discomfort") { store.skip(reason: "Pain or discomfort") }
            Button("Too difficult right now") { store.skip(reason: "Too difficult right now") }
            Button("Short on time") { store.skip(reason: "Short on time") }
            Button("Keep going", role: .cancel) { store.resume() }
        }
        .confirmationDialog("Discard watch progress?", isPresented: $showingDiscard) {
            Button("Discard", role: .destructive) { store.discard() }
        } message: { Text("This removes the unsynced results from this watch.") }
    }

    private var phaseLabel: String {
        if !player.isRunning { return "Paused" }
        switch player.phase {
        case .preparing: return "Get ready"
        case .rest: return "Rest · \(player.current?.name ?? "Next exercise")"
        case .exercise: return player.current?.isTimed == true ? "Hold" : "\(player.current?.reps ?? 0) reps · at your pace"
        case .finished: return "Finished"
        }
    }
    private var timerText: String {
        let seconds = player.phase == .exercise && player.current?.isTimed == false
            ? player.currentResult?.activeSeconds ?? 0 : player.remaining
        return String(format: "%d:%02d", seconds / 60, seconds % 60)
    }
    private var waitingToSync: Bool {
        store.pending.contains { $0.runID == store.active?.runID && $0.action == .finish }
    }
    private var review: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                Image(systemName: player.allCompleted ? "checkmark.circle.fill" : "list.bullet.clipboard")
                    .font(.largeTitle).foregroundStyle(Color.ptAccent)
                Text(store.active?.invalidated == true ? "Progress kept" : "Workout review").font(.title3.bold())
                Text("\(player.results.filter { $0.outcome == .completed }.count) of \(player.exercises.count) exercises completed")
                    .font(.footnote).foregroundStyle(.secondary)
                ForEach(player.exercises.indices, id: \.self) { index in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(player.exercises[index].name).font(.headline)
                        Text("\(player.results[index].outcome.rawValue) · \(player.results[index].completedSteps) sets/sides · \(player.results[index].activeSeconds)s active")
                            .font(.caption2).foregroundStyle(.secondary)
                    }
                }
                if let error = store.errorMessage { Text(error).font(.footnote).foregroundStyle(.orange) }
                if store.active?.invalidated == true {
                    Button("Sync again") { store.refresh() }
                    Button("Discard watch progress", role: .destructive) { showingDiscard = true }
                } else if store.active?.saved == true {
                    Text(waitingToSync ? "Saved on watch. Results will sync when your iPhone connects." : "Saved to your iPhone’s progress.")
                        .font(.footnote).foregroundStyle(.secondary)
                    Button(waitingToSync ? "Retry sync" : "Done") {
                        waitingToSync ? store.refresh() : store.closeReview()
                    }
                } else {
                    Button("Save workout", systemImage: "checkmark") { store.save() }.buttonStyle(.borderedProminent)
                }
            }.padding(.horizontal, 6)
        }
    }
}

private struct WatchDemonstrationView: View {
    @Environment(WatchWorkoutStore.self) private var store
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let exercise: WatchExercise
    let isPlaying: Bool
    @Environment(\.scenePhase) private var scenePhase
    @State private var clock = ExerciseAnimationClock()

    private var shouldPlay: Bool { isPlaying && !reduceMotion && scenePhase == .active }

    var body: some View {
        Group {
            if let key = exercise.generatedAnimationKey, let animation = store.generatedAnimation(key: key) {
                figure(animation)
            } else if let key = exercise.imageKey, let url = store.imageURL(key: key),
               let image = UIImage(contentsOfFile: url.path) {
                Image(uiImage: image).resizable().scaledToFit()
                    .accessibilityLabel("Example of \(exercise.plan.name)")
            } else if let name = exercise.animationName, let animation = ExerciseAnimation.named(name) {
                figure(animation)
            } else {
                VStack(spacing: 4) {
                    Image(systemName: "figure.mind.and.body").font(.title2).foregroundStyle(Color.ptAccent)
                    Text(exercise.generatedAnimationKey != nil ? "Animation syncing" : exercise.imageKey == nil ? "Follow the instructions" : "Example image syncing")
                        .font(.caption2).foregroundStyle(.secondary)
                }
            }
        }
        .id("\(exercise.sourceID)-\(store.imageRevision)")
        .clipShape(RoundedRectangle(cornerRadius: 10))
        .onAppear { clock.restart(playing: shouldPlay) }
        .onChange(of: shouldPlay) { _, playing in clock.setPlaying(playing) }
        .onChange(of: exercise.sourceID) { _, _ in clock.restart(playing: shouldPlay) }
        .onChange(of: exercise.generatedAnimationKey) { _, _ in clock.restart(playing: shouldPlay) }
        .onChange(of: store.imageRevision) { _, _ in clock.restart(playing: shouldPlay) }
    }
    private func figure(_ animation: ExerciseAnimation) -> some View {
        let renderer = ExerciseFigureRenderer(animation: animation)
        // Read the clock here so starting it updates this view; see `ExerciseFigureView`.
        let clock = clock
        return TimelineView(.animation(minimumInterval: 1.0 / 15, paused: !shouldPlay)) { context in
            Canvas { canvas, size in
                let position = reduceMotion ? Double(animation.stillFrame)
                    : animation.framePosition(at: clock.time(at: context.date))
                renderer.draw(atFrame: position, in: &canvas, size: size)
            }
        }.accessibilityLabel("Example of \(exercise.plan.name)")
    }

}
