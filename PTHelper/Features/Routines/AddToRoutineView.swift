import SwiftUI
import SwiftData

struct AddToRoutineView: View {
    @Environment(\.exerciseOwnerID) private var exerciseOwnerID
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    @Query(sort: \Routine.name) private var storedRoutines: [Routine]
    private var routines: [Routine] { storedRoutines.filter { $0.isAccessible(to: exerciseOwnerID) } }

    let exercise: Exercise
    @State private var addedTo: Set<PersistentIdentifier> = []

    var body: some View {
        NavigationStack {
            Group {
                if routines.isEmpty {
                    ContentUnavailableView(
                        "No Routines",
                        systemImage: "list.bullet.clipboard",
                        description: Text("Create a routine in the Routines tab first.")
                    )
                } else {
                    List(routines) { routine in
                        let alreadyInRoutine = routine.exercises.contains { $0.exercise?.persistentModelID == exercise.persistentModelID }
                        let justAdded = addedTo.contains(routine.persistentModelID)

                        Button {
                            guard !alreadyInRoutine && !justAdded else { return }
                            addExercise(to: routine)
                        } label: {
                            HStack {
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(routine.name)
                                        .foregroundColor(.primary)
                                    Text("\(routine.exercises.count) exercise\(routine.exercises.count == 1 ? "" : "s")")
                                        .font(.caption)
                                        .foregroundColor(.secondary)
                                }
                                Spacer()
                                if alreadyInRoutine {
                                    Text("Already added")
                                        .font(.caption)
                                        .foregroundColor(.secondary)
                                } else if justAdded {
                                    Image(systemName: "checkmark.circle.fill")
                                        .foregroundColor(.green)
                                } else {
                                    Image(systemName: "plus.circle")
                                        .foregroundColor(.ptAccent)
                                }
                            }
                        }
                    }
                }
            }
            .navigationTitle("Add to Routine")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }

    private func addExercise(to routine: Routine) {
        guard exercise.isAccessible(to: exerciseOwnerID), routine.isAccessible(to: exerciseOwnerID) else { return }
        routine.includePrivateExercise(exercise)
        let order = routine.exercises.count
        let re = RoutineExercise(
            exercise: exercise,
            sets: exercise.defaultSets,
            reps: exercise.defaultReps,
            durationSeconds: exercise.defaultDurationSeconds,
            order: order
        )
        re.routine = routine
        modelContext.insert(re)
        addedTo.insert(routine.persistentModelID)
        // Save a shared exercise's demonstration now so it's available during workouts.
        Task { await PublicExerciseSync.downloadMediaIfNeeded(exercise, ownerID: exerciseOwnerID, context: modelContext) }
    }
}
