import SwiftUI
import SwiftData

struct ExerciseDetailView: View {
    @Environment(\.exerciseOwnerID) private var ownerID
    @Environment(\.isGuestExerciseOwner) private var isGuest
    @Environment(\.modelContext) private var modelContext
    @Bindable var exercise: Exercise

    @State private var showingAddToRoutine = false
    @State private var isEditing = false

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
                if exercise.ownerID != nil {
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
        }
        .sheet(isPresented: $isEditing) { AddExerciseView(exercise: exercise) }
        .sheet(isPresented: $showingAddToRoutine) {
            AddToRoutineView(exercise: exercise)
        }
        .privateExerciseContent(allowed: exercise.isAccessible(to: ownerID))
    }
}
