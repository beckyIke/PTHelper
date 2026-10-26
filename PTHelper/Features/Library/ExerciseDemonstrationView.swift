import SwiftUI
import AVKit

struct ExerciseDemonstrationView: View {
    @Environment(\.exerciseOwnerID) private var ownerID
    let exercise: Exercise
    /// Nil leaves video playback under the user's control; workouts follow the routine's play/pause state.
    var isPlaying: Bool? = nil

    var body: some View {
        Group {
            if !exercise.isAccessible(to: ownerID) {
                ContentUnavailableView("Private exercise", systemImage: "lock")
            } else if let reference = exercise.generatedAnimation {
                GeneratedExerciseFigureView(reference: reference, fallback: exercise.demonstration, isPlaying: isPlaying ?? true)
            } else if let media = exercise.demonstration {
                ExerciseMediaView(media: media, isPlaying: isPlaying)
            } else if let animation = exercise.bundledAnimation {
                ExerciseFigureView(animation: animation, isPlaying: isPlaying ?? true)
            } else {
                ContentUnavailableView("No demonstration yet", systemImage: "photo.on.rectangle",
                    description: Text(exercise.canEdit(as: ownerID)
                        ? "Edit this exercise to add a photo or video." : "Follow the exercise instructions below."))
            }
        }
    }
}

struct ExerciseMediaView: View {
    @Environment(\.exerciseOwnerID) private var ownerID
    let media: ExerciseMedia
    var isPlaying: Bool? = nil

    var body: some View {
        Group {
            if let url = try? ExerciseMediaStore.shared.url(for: media, viewerID: ownerID),
               FileManager.default.fileExists(atPath: url.path) {
                if media.kind == .image {
                    ExercisePhotoView(url: url)
                } else if media.kind == .video {
                    ExerciseVideoView(url: url, isPlaying: isPlaying).id(url)
                } else {
                    unavailable
                }
            } else {
                unavailable
            }
        }
    }

    private var unavailable: some View {
        ContentUnavailableView("Demonstration unavailable", systemImage: "photo.badge.exclamationmark",
            description: Text("Edit the exercise to choose the image or video again."))
    }
}

private struct ExercisePhotoView: View {
    let url: URL
    @State private var image: UIImage?

    var body: some View {
        Group {
            if let image {
                Image(uiImage: image).resizable().scaledToFit()
                    .accessibilityLabel("Your exercise demonstration photo")
            } else {
                ContentUnavailableView("Photo unavailable", systemImage: "photo")
            }
        }.task(id: url) { image = UIImage(contentsOfFile: url.path) }
    }
}

private struct ExerciseVideoView: View {
    @Environment(\.scenePhase) private var scenePhase
    let url: URL
    let isPlaying: Bool?
    @State private var player: AVPlayer?
    @State private var muted = true

    var body: some View {
        VStack(spacing: 0) {
            VideoPlayer(player: player)
                .disabled(isPlaying == false)
                .accessibilityLabel("Your exercise demonstration video")
            HStack {
                Text("Video demonstration").font(.caption).foregroundStyle(.secondary)
                Spacer()
                Button {
                    muted.toggle()
                    player?.isMuted = muted
                } label: {
                    Image(systemName: muted ? "speaker.slash" : "speaker.wave.2")
                        .frame(width: 44, height: 44)
                }.accessibilityLabel(muted ? "Unmute demonstration" : "Mute demonstration")
            }.padding(.horizontal, 12).background(Color.ptBackground)
        }
        .onAppear {
            let video = AVPlayer(url: url)
            video.isMuted = muted
            player = video
            if isPlaying == true && scenePhase == .active { video.play() }
        }
        .onChange(of: isPlaying) { _, playing in
            if playing == true && scenePhase == .active { player?.play() } else { player?.pause() }
        }
        .onChange(of: scenePhase) { _, phase in if phase != .active { player?.pause() } }
        .onDisappear { player?.pause(); player = nil }
    }
}
