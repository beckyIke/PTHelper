import SwiftUI

struct WorkoutSettingsSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Binding var countdownSound: Bool
    @Binding var spokenInstructions: Bool
    @Binding var haptics: Bool
    @Binding var automatic: Bool
    @Binding var setBreak: Int
    @Binding var exerciseBreak: Int

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                WorkoutSheetHeader(title: "Session settings")
                Text("Sound & guidance").font(.subheadline.weight(.semibold))
                settingsGroup {
                    Toggle(isOn: $countdownSound) {
                        settingLabel("Countdown sounds", detail: "Chimes for the final 3 seconds")
                    }
                    Divider()
                    Toggle(isOn: $spokenInstructions) {
                        settingLabel("Read instructions aloud", detail: "Before each exercise, while paused")
                    }
                    Divider()
                    Toggle(isOn: $haptics) {
                        settingLabel("Haptic cues", detail: "A gentle tap when phases change")
                    }
                }
                Text("Routine flow").font(.subheadline.weight(.semibold))
                settingsGroup {
                    Toggle(isOn: $automatic) {
                        settingLabel("Continue automatically", detail: "Move through the full routine")
                    }
                    Divider()
                    breakPicker("Between sets & sides", selection: $setBreak, options: [0, 5, 10, 15, 20, 30, 60])
                    Divider()
                    breakPicker("Between exercises", selection: $exerciseBreak, options: [0, 10, 15, 20, 30, 60, 90, 120])
                }
                Text("Saved for future sessions. Break changes apply to the next break. Muting countdowns doesn’t mute spoken instructions. Repetition sets wait for Set done.")
                    .font(.caption).foregroundStyle(WorkoutStyle.muted)
                Button("Done") { dismiss() }.buttonStyle(WorkoutPrimaryButton(tint: .ptAccent))
            }.padding(24)
        }.tint(.ptSecondary)
    }

    private func settingsGroup<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        VStack(spacing: 0, content: content).padding(.horizontal, 16)
            .overlay { RoundedRectangle(cornerRadius: 17).stroke(WorkoutStyle.line, lineWidth: 1) }
    }

    private func settingLabel(_ title: String, detail: String) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(title).font(.subheadline.weight(.semibold))
            Text(detail).font(.caption).foregroundStyle(WorkoutStyle.muted)
        }.fixedSize(horizontal: false, vertical: true).padding(.vertical, 14)
    }

    private func breakPicker(_ title: String, selection: Binding<Int>, options: [Int]) -> some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 8) {
                Text(title).font(.subheadline.weight(.semibold))
                Spacer(minLength: 0)
                durationMenu(title, selection: selection, options: options)
            }
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.subheadline.weight(.semibold))
                durationMenu(title, selection: selection, options: options)
            }
        }.padding(.vertical, 8)
    }

    private func durationMenu(_ title: String, selection: Binding<Int>, options: [Int]) -> some View {
        Picker(title, selection: selection) {
            ForEach(Array(Set(options + [selection.wrappedValue])).sorted(), id: \.self) { value in
                Text("\(value) sec").tag(value)
            }
        }.pickerStyle(.menu).labelsHidden().frame(minHeight: 44)
            .accessibilityLabel(title)
    }
}

struct WorkoutInstructionsSheet: View {
    let name: String
    let target: String
    let description: String
    let notes: [String]
    let cues: [String]
    let audio: WorkoutAudio
    let read: () -> Void
    let resume: () -> Void

    private var steps: [String] {
        description.components(separatedBy: ". ").map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
    }
    private var uniqueCues: [String] {
        cues.reduce(into: []) { if !$0.contains($1) { $0.append($1) } }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                WorkoutSheetHeader(title: "How to do it")
                WorkoutPill(text: [name, target].filter { !$0.isEmpty }.joined(separator: " · "))
                if let setup = steps.first {
                    Text("Get set up").font(.subheadline.weight(.semibold))
                    Text(setup).font(.subheadline).foregroundStyle(WorkoutStyle.muted)
                } else {
                    Text("No detailed instructions have been added to this exercise yet.")
                        .font(.subheadline).foregroundStyle(WorkoutStyle.muted)
                }
                ForEach(Array(steps.dropFirst().enumerated()), id: \.offset) { index, step in
                    HStack(alignment: .top, spacing: 12) {
                        Text("\(index + 1)").font(.caption.weight(.semibold))
                            .foregroundStyle(Color.ptAccent).frame(width: 26, height: 26)
                            .background(Color.ptAccent.opacity(0.08), in: Circle())
                        Text(step).font(.subheadline).fixedSize(horizontal: false, vertical: true)
                    }
                }
                if !uniqueCues.isEmpty {
                    VStack(alignment: .leading, spacing: 10) {
                        Text("Movement cues").font(.subheadline.weight(.semibold))
                        ForEach(uniqueCues, id: \.self) { cue in
                            Label(cue, systemImage: "checkmark").font(.caption)
                        }
                    }.frame(maxWidth: .infinity, alignment: .leading).padding(16)
                        .foregroundStyle(Color.ptSecondary)
                        .background(Color.ptSecondary.opacity(0.08), in: RoundedRectangle(cornerRadius: 15))
                }
                if !notes.isEmpty {
                    Text("Exercise notes").font(.subheadline.weight(.semibold))
                    ForEach(Array(notes.enumerated()), id: \.offset) { _, note in
                        Text(note).font(.subheadline).foregroundStyle(WorkoutStyle.muted)
                    }
                }
                if let message = audio.message { Text(message).font(.caption).foregroundStyle(WorkoutStyle.muted) }
            }.padding(24)
        }
        .safeAreaInset(edge: .bottom) {
            VStack(spacing: 10) {
                Button(action: read) {
                    Label(audio.isSpeaking ? "Stop reading" : "Read instructions aloud",
                          systemImage: audio.isSpeaking ? "stop.fill" : "speaker.wave.2")
                }.buttonStyle(WorkoutSecondaryButton()).disabled(steps.isEmpty && notes.isEmpty)
                Button(action: resume) { Text("Resume exercise") }
                    .buttonStyle(WorkoutPrimaryButton(tint: .ptAccent))
            }.padding(.horizontal, 24).padding(.vertical, 12).background(WorkoutStyle.card)
        }
    }
}

struct WorkoutSkipSheet: View {
    @Environment(\.dismiss) private var dismiss
    let isLast: Bool
    let confirm: (Bool, String) -> Void
    @State private var snooze = false
    @State private var reason: WorkoutReason?
    @State private var detail = ""
    private var explanation: String? { reason?.explanation(detail) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                WorkoutSheetHeader(title: "Make this work for you")
                HStack(spacing: 4) {
                    modeButton("Skip today", isSnooze: false)
                    modeButton("Snooze", isSnooze: true)
                }.padding(4).background(WorkoutStyle.soft, in: RoundedRectangle(cornerRadius: 14))
                Text(snooze
                     ? isLast ? "This is your last exercise. Take a break, then return to what’s left. You can extend the break or skip today."
                         : "Do later in this routine. Move the unfinished part to the end. Your completed work stays saved."
                     : "Leave this exercise out of today’s routine. Any completed work stays saved.")
                    .font(.subheadline).foregroundStyle(WorkoutStyle.muted)
                Text(snooze ? "Why save it for later? · Choose one" : "Why are you skipping? · Choose one")
                    .font(.subheadline.weight(.semibold))
                VStack(spacing: 2) {
                    ForEach(WorkoutReason.allCases) { option in
                        Button { reason = option } label: {
                            HStack(spacing: 12) {
                                Image(systemName: reason == option ? "largecircle.fill.circle" : "circle")
                                    .foregroundStyle(reason == option ? Color.ptAccent : WorkoutStyle.muted)
                                Text(option.rawValue).foregroundStyle(WorkoutStyle.ink)
                                Spacer(minLength: 0)
                            }.font(.subheadline).frame(minHeight: 44).contentShape(Rectangle())
                        }.buttonStyle(.plain)
                            .accessibilityAddTraits(reason == option ? .isSelected : [])
                    }
                }
                if reason == .other {
                    TextField("Tell us why (required)", text: $detail, axis: .vertical)
                        .lineLimit(3...5).padding(12)
                        .background(WorkoutStyle.soft, in: RoundedRectangle(cornerRadius: 12))
                        .onChange(of: detail) { _, value in detail = String(value.prefix(240)) }
                }
                Text("Your choice is saved with this session.").font(.caption).foregroundStyle(WorkoutStyle.muted)
                Button {
                    if let explanation { confirm(snooze, explanation) }
                } label: { Text(snooze ? "Snooze & continue" : "Skip & continue") }
                    .buttonStyle(WorkoutPrimaryButton(tint: .ptAccent)).disabled(explanation == nil)
                    .accessibilityIdentifier("workout.confirmSkip")
                Button("Keep this exercise") { dismiss() }.buttonStyle(WorkoutSecondaryButton())
            }.padding(24)
        }
    }

    private func modeButton(_ title: String, isSnooze: Bool) -> some View {
        Button { snooze = isSnooze } label: {
            Text(title).font(.subheadline.weight(.semibold))
                .frame(maxWidth: .infinity, minHeight: 44)
                .background(snooze == isSnooze ? WorkoutStyle.card : .clear,
                            in: RoundedRectangle(cornerRadius: 11))
        }.buttonStyle(.plain).accessibilityAddTraits(snooze == isSnooze ? .isSelected : [])
    }
}

struct WorkoutActionSheet<Actions: View>: View {
    @Environment(\.dismiss) private var dismiss
    let title: String
    let description: String
    @ViewBuilder let actions: () -> Actions
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                WorkoutSheetHeader(title: title)
                Text(description).font(.subheadline).foregroundStyle(WorkoutStyle.muted)
                actions()
                Button("Cancel") { dismiss() }.buttonStyle(WorkoutSecondaryButton())
            }.padding(24)
        }
    }
}

struct WorkoutResultCard: View {
    let exercise: WorkoutExercise
    @Binding var result: WorkoutResult
    let revisit: () -> Void
    @State private var details = false
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top) {
                Text(exercise.name).font(.headline)
                Spacer()
                Text(result.outcome.rawValue).font(.caption.weight(.semibold))
                    .foregroundStyle(result.outcome == .completed ? Color.ptSecondary : Color.secondary)
            }
            Text("\(result.completedSteps) of \(exercise.stepCount) \(exercise.isTimed ? "holds" : "sets") completed")
                .font(.subheadline).foregroundStyle(WorkoutStyle.muted)
            if result.hasWork {
                Text(exercise.isTimed ? "\(result.activeSeconds)s active" : "\(result.completedSteps * max(exercise.reps, 1)) reps completed")
                    .font(.caption).foregroundStyle(WorkoutStyle.muted)
            }
            if !result.reason.isEmpty {
                Label(result.reason, systemImage: "text.bubble").font(.caption).foregroundStyle(WorkoutStyle.muted)
            }
            DisclosureGroup("Notes, pain & history", isExpanded: $details) {
                VStack(alignment: .leading, spacing: 14) {
                    Toggle("Report pain rating", isOn: Binding(
                        get: { result.painWasReported == true },
                        set: { result.painWasReported = $0 }
                    ))
                    Stepper("Pain: \(result.painLevel)/10", value: $result.painLevel, in: 0...10)
                        .onChange(of: result.painLevel) { _, _ in result.painWasReported = true }
                    TextField("Notes (optional)", text: $result.notes, axis: .vertical).lineLimit(2...5)
                    ForEach(result.history) { event in
                        VStack(alignment: .leading, spacing: 4) {
                            Text(event.action).font(.subheadline.weight(.medium))
                            Text("\(event.completedSteps) \(exercise.isTimed ? "holds" : "sets") · \(event.activeSeconds)s active")
                                .font(.caption).foregroundStyle(WorkoutStyle.muted)
                            if !event.reason.isEmpty { Text(event.reason).font(.caption).foregroundStyle(WorkoutStyle.muted) }
                        }
                    }
                }.padding(.top, 12)
            }.font(.subheadline)
            if result.outcome != .completed {
                Button("Return to exercise", action: revisit).font(.subheadline.weight(.semibold)).frame(minHeight: 44)
            }
        }.padding(18).background(WorkoutStyle.card, in: RoundedRectangle(cornerRadius: 20))
            .overlay { RoundedRectangle(cornerRadius: 20).stroke(WorkoutStyle.line, lineWidth: 1) }
    }
}
