import SwiftUI

struct GeneratedExerciseFigureView: View {
    @Environment(\.exerciseOwnerID) private var ownerID
    let reference: GeneratedExerciseAnimation
    var fallback: ExerciseMedia? = nil
    var isPlaying = true
    @State private var animation: ExerciseAnimation?
    @State private var loading = true

    var body: some View {
        Group {
            if ownerID != reference.ownerID {
                ContentUnavailableView("Private exercise", systemImage: "lock")
            } else if let animation {
                ExerciseFigureView(animation: animation, isPlaying: isPlaying).id(reference.fileName)
            } else if loading {
                ProgressView("Loading animation…")
            } else if let fallback {
                ExerciseMediaView(media: fallback, isPlaying: isPlaying)
            } else {
                ContentUnavailableView("Animation unavailable", systemImage: "figure.walk",
                    description: Text("Edit this exercise to generate it again."))
            }
        }.task(id: "\(reference.fileName)-\(ownerID?.uuidString ?? "")") {
            animation = nil
            loading = true
            if let payload = try? await GeneratedAnimationStore.shared.load(reference, viewerID: ownerID),
               !Task.isCancelled, let data = try? payload.encoded() {
                animation = try? JSONDecoder().decode(ExerciseAnimation.self, from: data)
            }
            if !Task.isCancelled { loading = false }
        }
    }
}
