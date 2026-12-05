import SwiftUI
import SwiftData

struct ExerciseDetailView: View {
    @Environment(\.exerciseOwnerID) private var ownerID
    @Environment(\.isGuestExerciseOwner) private var isGuest
    @Environment(\.modelContext) private var modelContext
    @Bindable var exercise: Exercise

    @State private var showingAddToRoutine = false
    @State private var isEditing = false
    @State private var showingReport = false
    @State private var reportReason = ""
    @State private var showingHideConfirmation = false
    @State private var notice: String?
    @State private var showingDeleteConfirmation = false
    @Environment(\.dismiss) private var dismiss

    var recentLogs: [ExerciseLog] {
        exercise.logs.filter { $0.isAccessible(to: ownerID) }.sorted { $0.completedAt > $1.completedAt }.prefix(5).map { $0 }
    }

    var body: some View {
        List {
            Section("Demonstration") {
                ExerciseDemonstrationView(exercise: exercise)
                    .frame(height: 280)
                    .frame(maxWidth: .infinity)
                    .padding(PTSpacing.md)
                    .ptGlass()
                    .listRowInsets(EdgeInsets())
                    .listRowBackground(Color.clear)
                    .ptEntrance()
            }

            Section("Details") {
                if exercise.isSharedCopy {
                    Label("Shared by \(exercise.sharedCreatorName ?? "a PTHelper user")", systemImage: "globe")
                        .foregroundStyle(Color.ptAccent)
                    if exercise.sharedRetired {
                        Text("The creator stopped sharing this exercise. It stays in your routines but no longer updates.")
                            .font(.footnote).foregroundStyle(.secondary)
                    }
                } else if exercise.isPublic {
                    Label("Public · Anyone signed in", systemImage: "globe")
                        .foregroundStyle(Color.ptAccent)
                    if let syncError = exercise.syncError {
                        Label(syncError, systemImage: "exclamationmark.triangle")
                            .font(.footnote).foregroundStyle(.orange)
                    } else if exercise.pendingSync != nil {
                        Text("Waiting to upload…").font(.footnote).foregroundStyle(.secondary)
                    }
                } else if exercise.ownerID != nil {
                    Label(isGuest ? "On this device" : "Private · Only you", systemImage: isGuest ? "iphone" : "lock.fill")
                        .foregroundStyle(Color.ptAccent)
                }
                LabeledContent("Category", value: exercise.category)
                LabeledContent("Body Part", value: exercise.bodyPart)
                LabeledContent("Default Sets", value: "\(exercise.defaultSets)")
                if exercise.isTimeBased {
                    LabeledContent("Duration", value: "\(exercise.defaultDurationSeconds)s per set")
                } else {
                    LabeledContent("Default Reps", value: "\(exercise.defaultReps)")
                }
            }
            .ptGlassRow()

            Section {
                ExerciseTimerView(
                    targetSeconds: exercise.isTimeBased ? exercise.defaultDurationSeconds : 0
                )
                .padding(PTSpacing.md)
                .frame(maxWidth: .infinity)
                .ptGlass()
                .listRowInsets(EdgeInsets())
                .listRowBackground(Color.clear)
            } header: {
                Text(exercise.isTimeBased ? "Timer (\(exercise.defaultDurationSeconds)s)" : "Stopwatch")
                    .font(.ptSerif(.subheadline, weight: .semibold))
            }

            if !exercise.exerciseDescription.isEmpty {
                Section("Instructions") {
                    Text(exercise.exerciseDescription)
                        .font(.body)
                        .foregroundColor(.secondary)
                }
                .ptGlassRow()
            }

            if !exercise.notes.isEmpty {
                Section("Notes") {
                    Text(exercise.notes)
                        .font(.body)
                        .foregroundColor(.secondary)
                }
                .ptGlassRow()
            }

            if !recentLogs.isEmpty {
                Section("Recent History") {
                    ForEach(recentLogs, id: \.persistentModelID) { log in
                        VStack(alignment: .leading, spacing: 4) {
                            HStack {
                                Text(log.completedAt, style: .date)
                                    .font(.caption)
                                    .foregroundColor(.secondary)
                                Spacer()
                                if log.painLevel > 0 {
                                    Label("\(log.painLevel)/10", systemImage: "waveform.path.ecg")
                                        .font(.caption)
                                        .foregroundColor(log.painLevel > 5 ? .red : .orange)
                                }
                            }
                            Text(log.resultSummary).font(.subheadline)
                            if !log.notes.isEmpty {
                                Text(log.notes)
                                    .font(.caption)
                                    .foregroundColor(.secondary)
                            }
                        }
                        .padding(.vertical, 2)
                    }
                }
                .ptGlassRow()
            }
        }
        .listRowSpacing(8)
        .ptBackground()
        .navigationTitle(exercise.name)
        .navigationBarTitleDisplayMode(.large)
        .toolbar {
            if exercise.canEdit(as: ownerID) {
                ToolbarItem(placement: .primaryAction) {
                    Button("Edit") { isEditing = true }
                }
            }
            ToolbarItem(placement: .navigationBarTrailing) {
                Button {
                    showingAddToRoutine = true
                } label: {
                    Label("Add to Routine", systemImage: "plus.rectangle.on.rectangle")
                }
            }
            if exercise.canEdit(as: ownerID) {
                ToolbarItem(placement: .secondaryAction) {
                    Button("Delete Exercise", systemImage: "trash", role: .destructive) { showingDeleteConfirmation = true }
                }
            }
            if exercise.isSharedCopy && !exercise.sharedRetired {
                ToolbarItem(placement: .secondaryAction) {
                    Button("Report Exercise", systemImage: "flag") { reportReason = ""; showingReport = true }
                }
                if exercise.sharedCreatorID != ownerID {
                    ToolbarItem(placement: .secondaryAction) {
                        Button("Hide Exercises from This Person", systemImage: "eye.slash", role: .destructive) {
                            showingHideConfirmation = true
                        }
                    }
                }
            }
        }
        .task(id: exercise.sharedMediaPath) {
            await PublicExerciseSync.downloadMediaIfNeeded(exercise, ownerID: ownerID, context: modelContext)
        }
        .alert("Report this exercise?", isPresented: $showingReport) {
            TextField("What's wrong with it?", text: $reportReason)
            Button("Report") {
                let reason = reportReason.trimmingCharacters(in: .whitespacesAndNewlines)
                Task {
                    do {
                        try await PublicExerciseSync.report(exercise, reason: reason.isEmpty ? "No reason given" : reason)
                        notice = "Thanks. We'll review this exercise."
                    } catch {
                        notice = "Your report couldn't be sent. Check your connection and try again."
                    }
                }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Reports go to the PTHelper team for review.")
        }
        .confirmationDialog("Hide everything \(exercise.sharedCreatorName ?? "this person") shares?",
                            isPresented: $showingHideConfirmation, titleVisibility: .visible) {
            Button("Hide Their Exercises", role: .destructive) {
                guard let creator = exercise.sharedCreatorID, let ownerID else { return }
                try? PublicExerciseSync.hideCreator(creator, ownerID: ownerID, context: modelContext)
                dismiss()
            }
        } message: {
            Text("Their exercises will be removed from your library. Any already in your routines stay there.")
        }
        .confirmationDialog("Delete \(exercise.name)?", isPresented: $showingDeleteConfirmation, titleVisibility: .visible) {
            Button("Delete Exercise", role: .destructive) {
                // Leave this screen first so it never shows an exercise that no longer exists.
                let exercise = exercise, context = modelContext, owner = ownerID
                dismiss()
                Task {
                    try? await Task.sleep(for: .milliseconds(400))
                    try? CustomExerciseService.delete(exercise, ownerID: owner, context: context)
                    await PublicExerciseSync.run(ownerID: owner, context: context)
                }
            }
        } message: {
            Text(CustomExerciseService.deletionSummary(exercise))
        }
        .alert(notice ?? "", isPresented: Binding(get: { notice != nil }, set: { if !$0 { notice = nil } })) {
            Button("OK") { notice = nil }
        }
        .sheet(isPresented: $isEditing) { AddExerciseView(exercise: exercise) }
        .sheet(isPresented: $showingAddToRoutine) {
            AddToRoutineView(exercise: exercise)
        }
        .privateExerciseContent(allowed: exercise.isAccessible(to: ownerID))
    }
}
