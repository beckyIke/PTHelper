import SwiftUI
import SwiftData
import PhotosUI
import UniformTypeIdentifiers

struct AddExerciseView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    @Environment(\.exerciseOwnerID) private var ownerID
    @Environment(\.isGuestExerciseOwner) private var isGuest
    var exercise: Exercise? = nil

    @State private var draft = CustomExerciseDraft()
    @State private var loaded = false
    @State private var saved = false
    @State private var selectedPhoto: PhotosPickerItem?
    @State private var showingFiles = false
    @State private var showingAnimationEditor = false
    @State private var importing = false
    @State private var importTask: Task<Void, Never>?
    @State private var errorMessage: String?
    @State private var saving = false

    private var canEdit: Bool { ownerID != nil && (exercise?.canEdit(as: ownerID) ?? true) }

    var body: some View {
        NavigationStack {
            Group {
                if canEdit { editor }
                else {
                    ContentUnavailableView("Exercise unavailable", systemImage: "lock.fill",
                        description: Text("Reopen this exercise from the account or guest library where it was created."))
                }
            }
            .navigationTitle(exercise == nil ? "New Exercise" : "Edit Exercise")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                if canEdit {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Save") { save() }.fontWeight(.semibold).disabled(!draft.isValid || importing || saving)
                    }
                }
            }
            .alert("Couldn’t save your changes", isPresented: Binding(
                get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } }
            )) { Button("OK") { errorMessage = nil } } message: { Text(errorMessage ?? "Please try again.") }
            .fileImporter(isPresented: $showingFiles, allowedContentTypes: [.image, .movie]) { result in
                switch result {
                case .success(let url):
                    let kind: ExerciseMedia.Kind = UTType(filenameExtension: url.pathExtension)?.conforms(to: .movie) == true ? .video : .image
                    importFile(url, kind: kind)
                case .failure(let error): errorMessage = error.localizedDescription
                }
            }
            .sheet(isPresented: $showingAnimationEditor) {
                if let media = draft.media, media.kind == .video {
                    VideoAnimationEditor(media: media, exerciseName: draft.name) { reference in
                        guard reference.ownerID == ownerID, draft.media == media else {
                            Task { await GeneratedAnimationStore.shared.remove(reference) }
                            return
                        }
                        discardStagedAnimation(draft.generatedAnimation)
                        draft.generatedAnimation = reference
                    }
                }
            }
            .onChange(of: ownerID) { _, _ in
                importTask?.cancel()
                discardStagedMedia(draft.media)
                discardStagedAnimation(draft.generatedAnimation)
                dismiss()
            }
            .onChange(of: selectedPhoto) { _, item in if let item { importPhoto(item) } }
            .onAppear {
                guard !loaded else { return }
                if let exercise, canEdit { draft = CustomExerciseDraft(exercise) }
                loaded = true
            }
            .onDisappear {
                importTask?.cancel()
                if !saved {
                    discardStagedMedia(draft.media)
                    discardStagedAnimation(draft.generatedAnimation)
                }
            }
        }
    }

    private var editor: some View {
        Form {
            Section {
                if isGuest {
                    Label("On this device", systemImage: "iphone").foregroundStyle(Color.ptAccent)
                } else {
                    Toggle(isOn: $draft.isPublic) {
                        Label(draft.isPublic ? "Public · Anyone signed in" : "Private · Only you",
                              systemImage: draft.isPublic ? "globe" : "lock.fill")
                            .foregroundStyle(Color.ptAccent)
                    }
                }
                if let syncError = exercise?.syncError, draft.isPublic {
                    Label(syncError, systemImage: "exclamationmark.triangle")
                        .font(.footnote).foregroundStyle(.orange)
                }
            } footer: {
                if isGuest {
                    Text("Your exercise and demonstration stay on this device in guest mode. They are not uploaded or synced to an account.")
                } else if draft.isPublic {
                    Text("Anyone signed in to PTHelper can see and use this exercise, including its photo or video. Anyone shown in your photo or video will be visible to them. Shared videos can be up to 30 seconds, and their sound is removed. If you make it private later, people who already added it to a routine keep their copy.")
                } else {
                    Text("Your custom exercise and demonstration are saved on this device for your account and aren't shared.")
                }
            }
            Section("Exercise Info") {
                TextField("Name", text: $draft.name)
                Picker("Category", selection: $draft.category) {
                    ForEach(ExerciseCategory.allCases) { Text($0.rawValue).tag($0) }
                }
                Picker("Body Part", selection: $draft.bodyPart) {
                    ForEach(BodyPart.allCases) { Text($0.rawValue).tag($0) }
                }
            }
            Section {
                if let media = draft.media {
                    ExerciseMediaView(media: media).frame(height: 240)
                        .clipShape(RoundedRectangle(cornerRadius: 16))
                }
                if let reference = draft.generatedAnimation {
                    GeneratedExerciseFigureView(reference: reference).frame(height: 240)
                    Label("Approved animation · Used during workouts", systemImage: "checkmark.circle")
                        .font(.footnote).foregroundStyle(Color.ptAccent)
                    Button("Use original video instead") {
                        discardStagedAnimation(draft.generatedAnimation)
                        draft.generatedAnimation = nil
                    }.disabled(importing)
                }
                if draft.media?.kind == .video {
                    Button { showingAnimationEditor = true } label: {
                        Label(draft.generatedAnimation == nil ? "Create stick figure from video" : "Replace stick figure animation", systemImage: "figure.flexibility")
                    }.disabled(importing)
                }
                if importing { ProgressView("Preparing demonstration…") }
                PhotosPicker(selection: $selectedPhoto, matching: .any(of: [.images, .videos])) {
                    Label(draft.media == nil ? "Choose photo or video" : "Replace photo or video", systemImage: "photo.on.rectangle")
                }.disabled(importing)
                Button { showingFiles = true } label: { Label("Choose from Files", systemImage: "folder") }
                    .disabled(importing)
                if draft.media != nil {
                    Button("Remove demonstration", role: .destructive) {
                        discardStagedMedia(draft.media)
                        discardStagedAnimation(draft.generatedAnimation)
                        draft.generatedAnimation = nil
                        draft.media = nil
                        selectedPhoto = nil
                    }.disabled(importing)
                }
            } header: { Text("Demonstration") } footer: {
                Text(draft.isPublic
                     ? "Add one image, or a video up to 30 seconds. Videos can become stick figure animations after you review and approve the movement."
                     : "Add one image or video, up to 200 MB. Videos can become stick figure animations after you review and approve the movement.")
            }
            Section("Targets") {
                Stepper("Sets: \(draft.sets)", value: $draft.sets, in: 1...20)
                Toggle("Time-Based Exercise", isOn: $draft.isTimeBased)
                if draft.isTimeBased {
                    Stepper("Duration: \(draft.seconds)s", value: $draft.seconds, in: 5...600, step: 5)
                } else {
                    Stepper("Reps: \(draft.reps)", value: $draft.reps, in: 1...100)
                }
            }
            Section("Instructions") {
                TextField("Describe how to perform this exercise", text: $draft.instructions, axis: .vertical).lineLimit(3...8)
            }
            Section("Notes") {
                TextField("Any additional notes (optional)", text: $draft.notes, axis: .vertical).lineLimit(2...4)
            }
        }
    }

    private func importPhoto(_ item: PhotosPickerItem) {
        guard let ownerID else { return }
        importTask?.cancel()
        importing = true
        importTask = Task {
            do {
                guard let picked = try await item.loadTransferable(type: ImportedExerciseFile.self) else {
                    throw ExerciseMediaStore.MediaError.unsupported
                }
                defer { try? FileManager.default.removeItem(at: picked.url) }
                let media = try await ExerciseMediaStore.shared.importFile(picked.url, kind: picked.kind, ownerID: ownerID)
                await accept(media)
            } catch {
                if !Task.isCancelled { errorMessage = error.localizedDescription }
            }
            if !Task.isCancelled { importing = false; selectedPhoto = nil }
        }
    }

    private func importFile(_ url: URL, kind: ExerciseMedia.Kind) {
        guard let ownerID else { return }
        importTask?.cancel()
        importing = true
        importTask = Task {
            do {
                let media = try await ExerciseMediaStore.shared.importFile(url, kind: kind, ownerID: ownerID)
                await accept(media)
            } catch {
                if !Task.isCancelled { errorMessage = error.localizedDescription }
            }
            if !Task.isCancelled { importing = false }
        }
    }

    private func accept(_ media: ExerciseMedia) async {
        guard !Task.isCancelled, media.ownerID == ownerID else {
            await ExerciseMediaStore.shared.remove(media)
            return
        }
        discardStagedMedia(draft.media)
        discardStagedAnimation(draft.generatedAnimation)
        draft.generatedAnimation = nil
        draft.media = media
    }

    private func discardStagedMedia(_ media: ExerciseMedia?) {
        guard let media, media != exercise?.demonstration else { return }
        Task { await ExerciseMediaStore.shared.remove(media) }
    }

    private func discardStagedAnimation(_ reference: GeneratedExerciseAnimation?) {
        guard let reference, reference != exercise?.generatedAnimation else { return }
        Task { await GeneratedAnimationStore.shared.remove(reference) }
    }

    private func save() {
        saving = true
        Task {
            defer { saving = false }
            // Check the sharing limit up front rather than failing later in the background.
            if draft.isPublic, let media = draft.media, media.kind == .video,
               let url = try? ExerciseMediaStore.shared.url(for: media, viewerID: ownerID),
               let seconds = await PublicMediaPreparer.videoDuration(url),
               seconds > PublicExerciseSync.maxVideoSeconds + 0.5 {
                errorMessage = PublicExerciseSync.SyncError.videoTooLong.localizedDescription
                return
            }
            let oldMedia = exercise?.demonstration
            let oldAnimation = exercise?.generatedAnimation
            do {
                try CustomExerciseService.save(draft, editing: exercise, ownerID: ownerID,
                                               canShare: !isGuest, context: modelContext)
                saved = true
                if let oldMedia, oldMedia != draft.media { Task { await ExerciseMediaStore.shared.remove(oldMedia) } }
                if let oldAnimation, oldAnimation != draft.generatedAnimation {
                    Task { await GeneratedAnimationStore.shared.remove(oldAnimation) }
                }
                let context = modelContext
                let owner = ownerID
                Task { await PublicExerciseSync.run(ownerID: owner, context: context) }
                dismiss()
            } catch { errorMessage = error.localizedDescription }
        }
    }
}
