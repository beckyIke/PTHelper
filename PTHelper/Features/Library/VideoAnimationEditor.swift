import SwiftUI
import AVKit

struct VideoAnimationEditor: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.exerciseOwnerID) private var ownerID
    @Environment(\.scenePhase) private var scenePhase
    let media: ExerciseMedia
    let exerciseName: String
    let onApprove: (GeneratedExerciseAnimation) -> Void

    @State private var duration: Double = 0
    @State private var start: Double = 0
    @State private var end: Double = 1
    @State private var progress: Double = 0
    @State private var working = false
    @State private var saving = false
    @State private var task: Task<Void, Never>?
    @State private var payload: GeneratedAnimationPayload?
    @State private var animation: ExerciseAnimation?
    @State private var previewID = UUID()
    @State private var errorMessage: String?

    private var source: URL? { try? ExerciseMediaStore.shared.url(for: media, viewerID: ownerID) }

    private var startRange: ClosedRange<Double> { 0...max(0.01, duration - 1) }
    private var endRange: ClosedRange<Double> {
        let minimum = start + 1
        let maximum = max(minimum + 0.01, min(duration, start + 20))
        return minimum...maximum
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Text("Select one complete repetition with one person’s whole body visible. Use a steady camera and good lighting.")
                    Text("Processing happens on your iPhone. Your video stays private.").font(.footnote).foregroundStyle(.secondary)
                }
                if let source, duration >= 1 {
                    Section("Original video") {
                        TrimmedExerciseVideoView(source: source, start: start, end: end).frame(height: 220)
                        LabeledContent("Selected segment", value: "\(start.formatted(.number.precision(.fractionLength(1))))–\(end.formatted(.number.precision(.fractionLength(1))))s")
                        VStack(alignment: .leading) {
                            Text("Start").font(.caption)
                            Slider(value: $start, in: startRange, step: 0.1)
                                .accessibilityLabel("Segment start")
                            Text("End").font(.caption)
                            Slider(value: $end, in: endRange, step: 0.1)
                                .accessibilityLabel("Segment end")
                        }.disabled(working || saving || duration <= 1)
                    }
                    Section {
                        if working {
                            ProgressView("Tracking movement…", value: progress)
                            Button("Cancel processing") { cancelProcessing() }
                        } else {
                            Button(animation == nil ? "Generate stick figure" : "Generate again", systemImage: "figure.flexibility") { generate() }
                                .disabled(saving)
                        }
                    } footer: { Text("Select 1–20 seconds. If tracking fails, try another segment or keep the original video as your demonstration.") }
                } else if errorMessage == nil {
                    ProgressView("Opening video…")
                }
                if let animation {
                    Section {
                        ExerciseFigureView(animation: animation).id(previewID).frame(height: 260)
                        Toggle("Repeat animation", isOn: Binding(get: { payload?.loops ?? false }, set: { value in
                            payload?.loops = value
                            refreshPreview()
                        })).disabled(working || saving)
                        Button("Replay preview", systemImage: "arrow.clockwise") { previewID = UUID() }
                        Text("Check the movement against your original video. Automatic tracking can miss details and does not assess exercise safety or technique.")
                            .font(.footnote).foregroundStyle(.secondary)
                        Button { approve() } label: {
                            if saving { ProgressView("Saving animation…") }
                            else { Label("Use this animation", systemImage: "checkmark.circle") }
                        }.disabled(working || saving)
                    } header: { Text("Review the animation") } footer: {
                        Text(payload?.loops == true
                             ? "The selected movement repeats. Check that the ending and starting poses connect naturally."
                             : "The ending differs from the starting pose, so this preview plays once. Select a complete repetition for a smooth repeat, or enable Repeat after reviewing it.")
                    }
                }
                if let errorMessage {
                    Section { Text(errorMessage).foregroundStyle(.orange) }
                }
            }
            .navigationTitle("Video to Stick Figure")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { task?.cancel(); dismiss() } } }
            .task {
                do {
                    guard let source else { throw ExerciseMediaStore.MediaError.wrongOwner }
                    duration = try await VideoPoseGenerator.shared.duration(of: source)
                    end = min(duration, 8)
                } catch { errorMessage = error.localizedDescription }
            }
            .onChange(of: start) { _, value in
                end = min(duration, min(value + 20, max(value + 1, end)))
                clearPreview()
            }
            .onChange(of: end) { _, _ in clearPreview() }
            .onChange(of: ownerID) { _, _ in task?.cancel(); dismiss() }
            .onChange(of: scenePhase) { _, phase in if phase != .active && working { cancelProcessing() } }
            .onDisappear { task?.cancel() }
        }
    }

    private func clearPreview() { payload = nil; animation = nil; errorMessage = nil }
    private func cancelProcessing() { task?.cancel(); working = false; saving = false }
    private func refreshPreview() {
        animation = payload.flatMap { try? $0.encoded() }.flatMap { try? JSONDecoder().decode(ExerciseAnimation.self, from: $0) }
        previewID = UUID()
    }
    private func generate() {
        guard let source, ownerID == media.ownerID else { return }
        task?.cancel()
        clearPreview()
        working = true
        progress = 0
        task = Task {
            do {
                let result = try await VideoPoseGenerator.shared.generate(source: source, start: start, end: end, name: exerciseName) { value in
                    await MainActor.run { if !Task.isCancelled { progress = value } }
                }
                guard !Task.isCancelled, ownerID == media.ownerID else { return }
                payload = result
                refreshPreview()
            } catch { if !Task.isCancelled { errorMessage = error.localizedDescription } }
            if !Task.isCancelled { working = false }
        }
    }
    private func approve() {
        guard let payload, ownerID == media.ownerID else { return }
        saving = true
        task = Task {
            do {
                let reference = try await GeneratedAnimationStore.shared.save(payload, ownerID: media.ownerID)
                guard !Task.isCancelled, ownerID == media.ownerID else {
                    await GeneratedAnimationStore.shared.remove(reference)
                    return
                }
                onApprove(reference)
                dismiss()
            } catch { if !Task.isCancelled { errorMessage = error.localizedDescription } }
            if !Task.isCancelled { saving = false }
        }
    }
}

private struct TrimmedExerciseVideoView: View {
    @Environment(\.scenePhase) private var scenePhase
    let source: URL
    let start: Double
    let end: Double
    @State private var player: AVPlayer?

    var body: some View {
        VideoPlayer(player: player)
            .accessibilityLabel("Original video for the selected segment")
            .onAppear {
                let player = AVPlayer(url: source)
                player.isMuted = true
                self.player = player
                updateRange()
            }
            .onChange(of: start) { _, _ in updateRange() }
            .onChange(of: end) { _, _ in updateRange() }
            .onChange(of: scenePhase) { _, phase in if phase != .active { player?.pause() } }
            .onDisappear { player?.pause(); player = nil }
    }
    private func updateRange() {
        player?.pause()
        player?.currentItem?.reversePlaybackEndTime = CMTime(seconds: start, preferredTimescale: 600)
        player?.currentItem?.forwardPlaybackEndTime = CMTime(seconds: end, preferredTimescale: 600)
        player?.seek(to: CMTime(seconds: start, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero)
    }
}
