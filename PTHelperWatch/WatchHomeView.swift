import SwiftUI

struct WatchHomeView: View {
    @Environment(WatchWorkoutStore.self) private var store
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        Group {
            if store.active != nil {
                WatchWorkoutView()
            } else {
                NavigationStack {
                    List {
                        if let error = store.errorMessage {
                            Text(error).font(.footnote).foregroundStyle(.orange)
                        }
                        if store.schedule?.accountID == nil {
                            VStack(alignment: .leading, spacing: 8) {
                                Image(systemName: "iphone.and.arrow.forward").font(.title2).foregroundStyle(Color.ptAccent)
                                Text("Your workouts, on your wrist").font(.headline)
                                Text("Open PTHelper on your iPhone and sign in or continue as a guest to sync your schedule.")
                                    .font(.footnote).foregroundStyle(.secondary)
                            }
                        } else if store.schedule?.sessions.isEmpty == true {
                            Label("No scheduled workouts", systemImage: "calendar")
                            Text("Schedule a routine in PTHelper on your iPhone.").font(.footnote).foregroundStyle(.secondary)
                        } else {
                            ForEach((store.schedule?.sessions ?? []).sorted { $0.scheduledDate < $1.scheduledDate }) { workout in
                                NavigationLink {
                                    WatchWorkoutDetail(workout: workout)
                                } label: {
                                    VStack(alignment: .leading, spacing: 4) {
                                        Text(workout.name).font(.headline)
                                        Text(workout.scheduledDate, format: .dateTime.weekday(.abbreviated).hour().minute())
                                            .font(.caption).foregroundStyle(.secondary)
                                        if workout.phoneCheckpoint != nil {
                                            Text("Paused on iPhone · resume here").font(.caption2).foregroundStyle(Color.ptAccent)
                                        } else if workout.dismissed || workout.phoneInProgress {
                                            Text("In progress · check iPhone").font(.caption2).foregroundStyle(.orange)
                                        } else {
                                            Text("\(workout.exercises.count) exercises").font(.caption2).foregroundStyle(Color.ptAccent)
                                        }
                                    }
                                }
                            }
                        }
                        Section {
                            Toggle("Watch reminders", isOn: Binding(get: { store.remindersOn },
                                set: { enabled in Task { await store.setReminders(enabled) } }))
                            if store.notificationDenied {
                                Text("Allow PTHelper notifications in your watch’s Settings.")
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                            if store.remindersOn && store.schedule?.remindersEnabled == false {
                                Text("Enable Workout reminders in your iPhone Schedule settings.")
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                            Button("Sync with iPhone", systemImage: "arrow.triangle.2.circlepath") { store.refresh() }
                            if let date = store.schedule?.generatedAt {
                                Text("Synced \(date.formatted(date: .abbreviated, time: .shortened))")
                                    .font(.caption2).foregroundStyle(.secondary)
                            }
                        }
                    }
                    .navigationTitle("PTHelper")
                }
            }
        }
        .tint(.ptAccent)
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { store.refresh() }
            // Extended physical therapy runtime keeps an active timer running with a lowered wrist.
        }
    }
}

private struct WatchWorkoutDetail: View {
    @Environment(WatchWorkoutStore.self) private var store
    let workout: WatchScheduledWorkout
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                Text(workout.name).font(.title3.bold())
                Text(workout.scheduledDate, format: .dateTime.month().day().hour().minute())
                    .font(.caption).foregroundStyle(.secondary)
                ForEach(workout.exercises) { exercise in
                    VStack(alignment: .leading, spacing: 3) {
                        Text(exercise.plan.name).font(.headline)
                        Text(exercise.plan.isTimed ? "\(exercise.plan.sets) × \(exercise.plan.seconds)s\(exercise.plan.perSide ? " each side" : "")"
                             : "\(exercise.plan.sets) × \(exercise.plan.reps) reps\(exercise.plan.perSide ? " each side" : "")")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
                let isHandoff = workout.phoneCheckpoint != nil
                let disableReason: String? = workout.dismissed ? "Reminder dismissed"
                    : (workout.phoneInProgress && !isHandoff) ? "In progress on iPhone"
                    : nil
                Button(isHandoff ? "Resume on Watch" : "Start Workout", systemImage: "play.fill") {
                    store.start(workout)
                }
                .buttonStyle(.borderedProminent)
                .disabled(disableReason != nil)
                if let reason = disableReason {
                    Text(reason).font(.caption).foregroundStyle(.orange)
                }
                if !workout.dismissed && !workout.phoneInProgress && store.schedule?.remindersEnabled == true {
                    Button("Snooze 9 Minutes", systemImage: "zzz") { store.snooze(workout) }
                }
                if let error = store.errorMessage { Text(error).font(.caption).foregroundStyle(.orange) }
            }.padding(.horizontal, 4)
        }
    }
}
