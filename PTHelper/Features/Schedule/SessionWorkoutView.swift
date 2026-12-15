import SwiftUI
import SwiftData
import AVFoundation
internal import Combine

struct SessionWorkoutView: View {
    @Environment(\.exerciseOwnerID) private var ownerID
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    let session: ScheduledSession

    @AppStorage("workoutCountdownSound") private var countdownSound = true
    @AppStorage("workoutSpokenInstructions") private var spokenInstructions = false
    @AppStorage("workoutHaptics") private var haptics = true
    @AppStorage("workoutAutomatic") private var automatic = true
    @AppStorage("timedBreakSeconds") private var setBreak = 10
    @AppStorage("workoutExerciseBreakSeconds") private var exerciseBreak = 20
    @State private var player = RoutinePlayer(exercises: [])
    @State private var audio = WorkoutAudio()
    @State private var loaded = false
    @State private var sheet: PlayerSheet?
    @State private var resumeOnDismiss = false
    @State private var saveError: String?
    @State private var saved = false
    @State private var lastTick = Date()
    @State private var hapticTrigger = 0
    @State private var confettiTrigger = 0
    private let clock = Timer.publish(every: 1, on: .main, in: .common).autoconnect()

    private enum PlayerSheet: String, Identifiable {
        case settings, instructions, skip, restart, exit
        var id: String { rawValue }
    }
    private var settings: WorkoutSettings {
        WorkoutSettings(countdownSound: countdownSound, spokenInstructions: spokenInstructions,
                        haptics: haptics, automatic: automatic,
                        setBreak: setBreak, exerciseBreak: exerciseBreak)
    }
    private var exercises: [RoutineExercise] {
        (session.routine?.exercises ?? []).sorted { $0.order < $1.order }.filter { $0.exercise != nil }
    }
    private var routineExercise: RoutineExercise? {
        guard let index = player.currentIndex, exercises.indices.contains(index) else { return nil }
        return exercises[index]
    }
    private var exercise: Exercise? { routineExercise?.exercise }
    private var animation: ExerciseAnimation? { exercise?.bundledAnimation }
    private var scrollControls: Bool { dynamicTypeSize.isAccessibilitySize || verticalSizeClass == .compact }
    private var accent: Color { player.phase == .rest ? .ptSecondary : .ptAccent }
    private var phaseLabel: String {
        if audio.isSpeaking { return "Listening to instructions" }
        if !player.isRunning { return player.hasStarted ? "Paused" : "Ready when you are" }
        switch player.phase {
        case .preparing: return "Get ready"
        case .exercise: return player.current?.isTimed == true ? "Keep holding" : "At your own pace"
        case .rest: return "Rest remaining"
        case .finished: return "Session finished"
        }
    }
    private var instructionText: String {
        guard let exercise else { return "" }
        return ([exercise.name, exercise.exerciseDescription, routineExercise?.notes ?? "", exercise.notes])
            .filter { !$0.isEmpty }.joined(separator: ". ")
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                header
                if loaded {
                    GeometryReader { geometry in
                        ScrollView {
                            VStack(spacing: 16) {
                                if player.finished { summary }
                                else if player.phase == .rest { restContent(height: geometry.size.height) }
                                else { exerciseContent(height: geometry.size.height) }
                                if scrollControls && !player.finished { controls }
                            }
                            .padding(.horizontal, 24)
                            .padding(.top, 12)
                            .padding(.bottom, 16)
                            .frame(maxWidth: 650)
                            .frame(maxWidth: .infinity)
                            .frame(minHeight: geometry.size.height, alignment: .top)
                        }
                        .scrollIndicators(.hidden)
                    }
                    if !scrollControls && !player.finished {
                        controls.padding(.horizontal, 24).padding(.bottom, 12)
                            .frame(maxWidth: 650).frame(maxWidth: .infinity)
                    }
                } else {
                    ProgressView().frame(maxHeight: .infinity)
                }
            }
            .foregroundStyle(WorkoutStyle.ink)
            .background {
                if player.phase == .rest {
                    LinearGradient(colors: [WorkoutStyle.restTop, WorkoutStyle.restBottom],
                                   startPoint: .top, endPoint: .bottom).ignoresSafeArea()
                } else {
                    WorkoutStyle.background.ignoresSafeArea()
                }
            }
            .tint(.ptAccent)
            .toolbar(.hidden, for: .navigationBar)
            .overlay { PTConfetti(trigger: confettiTrigger).allowsHitTesting(false) }
            .sheet(item: $sheet, onDismiss: sheetDismissed) { item in
                sheetContent(item)
                    .tint(.ptAccent)
                    .foregroundStyle(WorkoutStyle.ink)
                    .presentationDetents(item == .instructions ? [.fraction(0.75), .large]
                                         : item == .restart || item == .exit ? [.medium, .large] : [.large])
                    .presentationDragIndicator(.visible)
                    .presentationCornerRadius(30)
                    .presentationBackground(WorkoutStyle.card)
            }
            .alert("Couldn’t save your session", isPresented: Binding(
                get: { saveError != nil }, set: { if !$0 { saveError = nil } }
            )) {
                Button("OK") { saveError = nil }
            } message: { Text(saveError ?? "Please try again.") }
        }
        .interactiveDismissDisabled()
        .onAppear(perform: load)
        .onReceive(clock) { _ in tick() }
        .onChange(of: player.isRunning) { _, running in
            UIApplication.shared.isIdleTimerDisabled = running
            lastTick = Date()
        }
        .onChange(of: player.results) { _, _ in
            if saved && player.finished { save(closeAfterSaving: false) }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase != .active { pause(); checkpoint() }
        }
        .onReceive(NotificationCenter.default.publisher(for: AVAudioSession.interruptionNotification)) { _ in
            pause(); checkpoint()
        }
        .onReceive(NotificationCenter.default.publisher(for: AVAudioSession.routeChangeNotification)) { notification in
            if let reason = notification.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt,
               reason == AVAudioSession.RouteChangeReason.oldDeviceUnavailable.rawValue {
                pause(); checkpoint()
            }
        }
        .onDisappear { pause(); if !saved { checkpoint() } }
        .sensoryFeedback(.impact(weight: .medium), trigger: hapticTrigger)
        .privateExerciseContent(allowed: session.isAccessible(to: ownerID))
    }

    private var header: some View {
        VStack(spacing: 12) {
            HStack(spacing: 8) {
                Button {
                    if player.exercises.isEmpty { dismiss() }
                    else if player.finished { save() }
                    else { open(.exit) }
                } label: {
                    Image(systemName: "xmark").font(.title3).frame(width: 44, height: 44)
                }.accessibilityLabel(player.finished ? "Save and close session" : "End session")
                Spacer(minLength: 0)
                VStack(spacing: 4) {
                    Text(session.routine?.name ?? "Your routine").font(.subheadline.weight(.semibold))
                        .multilineTextAlignment(.center)
                    Text(headerDetail).font(.caption).foregroundStyle(WorkoutStyle.muted)
                        .multilineTextAlignment(.center)
                }
                Spacer(minLength: 0)
                Button { open(.settings) } label: {
                    Image(systemName: "gearshape").font(.title3).frame(width: 44, height: 44)
                }.accessibilityLabel("Session settings")
            }
            HStack(spacing: 5) {
                ForEach(player.exercises.indices, id: \.self) { index in
                    Capsule().fill(segmentColor(index)).frame(height: 4)
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Routine progress")
            .accessibilityValue("\(player.results.filter { $0.outcome == .completed }.count) of \(player.exercises.count) exercises completed")
        }
        .padding(.horizontal, 24).padding(.top, 4).padding(.bottom, 4)
        .frame(maxWidth: 650).frame(maxWidth: .infinity)
        .foregroundStyle(WorkoutStyle.ink)
    }

    private var headerDetail: String {
        guard !player.finished, let index = player.currentIndex else { return "Session review" }
        let position = "Exercise \(index + 1) of \(player.exercises.count)"
        guard let seconds = player.remainingTimedSeconds(settings: settings) else { return position }
        return "\(position) · ~\(max(1, Int(ceil(Double(seconds) / 60)))) min left"
    }

    private func segmentColor(_ index: Int) -> Color {
        if player.currentIndex == index && !player.finished { return accent }
        switch player.results[index].outcome {
        case .completed: return .ptSecondary
        case .partial, .skipped: return WorkoutStyle.muted
        default: return WorkoutStyle.line
        }
    }

    private func exerciseContent(height: CGFloat) -> some View {
        VStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 6) {
                Text("\(exercise?.category ?? "Exercise") · \(player.current?.isTimed == true ? "Hold" : "Repetitions")".uppercased())
                    .font(.caption2.weight(.bold)).tracking(1.5).foregroundStyle(Color.ptAccent)
                Text(player.current?.name ?? "Exercise").font(.title.weight(.bold)).tracking(-0.7)
                    .fixedSize(horizontal: false, vertical: true)
                if let current = player.current, let result = player.currentResult {
                    Text(current.stepTitle(result.completedSteps)).font(.subheadline).foregroundStyle(WorkoutStyle.muted)
                    if result.history.contains(where: { $0.action == "Snoozed" }) {
                        Label("Saved for later · back in your routine", systemImage: "clock.arrow.circlepath")
                            .font(.caption).foregroundStyle(Color.ptAccent)
                    }
                }
            }.frame(maxWidth: .infinity, alignment: .leading)

            movementStage(height: scrollControls ? 250 : max(200, min(360, height - 185)))

            if let description = exercise?.exerciseDescription, !description.isEmpty {
                HStack(alignment: .firstTextBaseline, spacing: 7) {
                    Image(systemName: "checkmark").foregroundStyle(Color.ptAccent)
                    Text(description.components(separatedBy: ". ").first ?? description)
                        .fixedSize(horizontal: false, vertical: true)
                }.font(.caption).foregroundStyle(WorkoutStyle.muted).multilineTextAlignment(.center)
            }
            Button { open(.instructions) } label: {
                HStack(spacing: 7) {
                    Image(systemName: "info.circle")
                    Text("How to do this")
                    Image(systemName: "chevron.right").font(.caption2.weight(.semibold))
                }.font(.subheadline.weight(.semibold)).frame(minHeight: 44)
            }.accessibilityIdentifier("workout.instructions")
            if let message = audio.message { Text(message).font(.caption).foregroundStyle(WorkoutStyle.muted) }
        }
    }

    private func movementStage(height: CGFloat) -> some View {
        ZStack {
            Color.ptBackground
            if let exercise {
                // Built-in stick figures retain their original renderer, timing and movement data.
                ExerciseDemonstrationView(exercise: exercise, isPlaying: player.isRunning && sheet == nil && !audio.isSpeaking)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .accessibilityIdentifier("workout.animation")
            }

        }
        .frame(height: height)
        .overlay(alignment: .topLeading) {
            Text("Movement demo").font(.caption2).foregroundStyle(WorkoutStyle.muted)
                .padding(.horizontal, 10).padding(.vertical, 7)
                .background(WorkoutStyle.card.opacity(0.85), in: Capsule()).padding(12)
                .allowsHitTesting(false)
        }
        .overlay(alignment: .bottomTrailing) {
            if exercise?.demonstration == nil {
                Button { open(.instructions) } label: {
                    Image(systemName: "arrow.up.left.and.arrow.down.right")
                        .font(.subheadline).frame(width: 44, height: 44)
                }.foregroundStyle(WorkoutStyle.muted).padding(4)
                    .accessibilityLabel("Open movement guidance")
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 24))
    }

    private var timer: some View {
        HStack(spacing: 16) {
            if player.phase == .exercise, let current = player.current, !current.isTimed {
                VStack(spacing: 0) {
                    Text("\(max(current.reps, 1))").font(.ptNumber(48))
                    Text("reps").font(.caption).foregroundStyle(WorkoutStyle.muted)
                }.frame(minWidth: 100)
            } else {
                WorkoutDial(seconds: player.remaining, length: player.phaseLength, tint: accent, size: 100)
            }
            VStack(alignment: .leading, spacing: 6) {
                Text(phaseLabel).font(.subheadline.weight(.semibold))
                if player.phase == .preparing {
                    Text("Starting with a 3-second countdown").font(.caption).foregroundStyle(WorkoutStyle.muted)
                } else if let current = player.current {
                    Text(current.isTimed ? "\(current.seconds)-second hold" : "Tap Set done after your repetitions")
                        .font(.caption).foregroundStyle(WorkoutStyle.muted)
                }
                Text(spokenInstructions ? "Voice guidance on" : "Voice guidance off")
                    .font(.caption).foregroundStyle(WorkoutStyle.muted)
            }
        }.frame(maxWidth: .infinity)
    }

    private func restContent(height: CGFloat) -> some View {
        VStack(spacing: 20) {
            VStack(spacing: 18) {
                Label("Time to recover", systemImage: "leaf")
                    .font(.caption.weight(.semibold)).foregroundStyle(Color.ptSecondary)
                    .padding(.horizontal, 14).padding(.vertical, 9)
                    .background(Color.ptSecondary.opacity(0.08), in: Capsule())
                Text("Take a breath.").font(.ptSerif(.largeTitle)).tracking(-1)
                    .multilineTextAlignment(.center)
                Text("Relax your shoulders.\nYou’re making time for yourself.")
                    .font(.subheadline).foregroundStyle(WorkoutStyle.muted).multilineTextAlignment(.center)
                WorkoutDial(seconds: player.remaining, length: player.phaseLength, tint: .ptSecondary,
                            size: scrollControls ? 190 : max(160, min(220, height * 0.38)),
                            caption: player.isRunning ? "Rest remaining" : "Paused", isRest: true)
                    .padding(.vertical, 12)
            }
            .frame(maxWidth: .infinity)
            .frame(minHeight: scrollControls ? 0 : max(0, height - 205))
            VStack(alignment: .leading, spacing: 8) {
                Text("COMING UP NEXT").font(.caption2.weight(.bold)).tracking(1.5).foregroundStyle(Color.ptSecondary)
                Text(player.current?.name ?? "Session review").font(.title3.weight(.semibold))
                if let current = player.current, let result = player.currentResult {
                    Text("\(current.stepTitle(result.completedSteps)) · \(current.isTimed ? "\(current.seconds)-second hold" : "\(current.reps) repetitions")")
                        .font(.caption).foregroundStyle(WorkoutStyle.muted)
                    if let description = exercise?.exerciseDescription, !description.isEmpty {
                        Text(description.components(separatedBy: ". ").first ?? description)
                            .font(.caption).foregroundStyle(WorkoutStyle.muted).padding(.top, 2)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading).padding(18)
            .background(WorkoutStyle.card.opacity(0.72), in: RoundedRectangle(cornerRadius: 20))
            .overlay { RoundedRectangle(cornerRadius: 20).stroke(WorkoutStyle.restLine.opacity(0.55), lineWidth: 1) }
        }
    }

    private var controls: some View {
        VStack(spacing: 12) {
            if player.phase != .rest { timer.padding(.vertical, 8) }
            if player.phase == .rest {
                HStack {
                    Button("+15 sec") { player.addRest(); checkpoint() }
                        .accessibilityIdentifier("workout.addRest")
                    Button("Start next now") { player.startNext(); guideIfNeeded(); checkpoint() }
                        .accessibilityIdentifier("workout.startNext")
                }.buttonStyle(WorkoutSecondaryButton(tint: WorkoutStyle.ink, fill: WorkoutStyle.card.opacity(0.65)))
            }
            if player.phase == .exercise, player.current?.isTimed == false {
                Button {
                    player.finishRepSet(settings: settings)
                    phaseChanged()
                } label: { Label("Set done", systemImage: "checkmark").frame(maxWidth: .infinity) }
                    .buttonStyle(WorkoutPrimaryButton(tint: .ptSecondary))
                    .disabled(!player.canFinishSet)
                    .accessibilityIdentifier("workout.setDone")
            }
            if dynamicTypeSize.isAccessibilitySize {
                playButton
                if player.phase != .rest {
                    VStack(spacing: 10) {
                        Button("Restart") { open(.restart) }
                        Button("Skip / snooze") { open(.skip) }
                    }.buttonStyle(WorkoutSecondaryButton())
                }
            } else {
                HStack(spacing: 12) {
                    if player.phase != .rest {
                        smallAction("Restart", icon: "arrow.counterclockwise") { open(.restart) }
                    }
                    playButton
                    if player.phase != .rest {
                        smallAction("Skip / snooze", icon: "forward.end") { open(.skip) }
                    }
                }
            }
            if player.phase == .rest {
                Text(automatic ? "Continues automatically after the break." : "Tap Start next now when you’re ready.")
                    .font(.caption).foregroundStyle(WorkoutStyle.muted).multilineTextAlignment(.center)
            }
            if player.phase != .rest, let current = player.current, let result = player.currentResult {
                let nextStep = result.completedSteps + 1
                let nextName = nextStep < current.stepCount
                    ? "\(current.name) · \(current.stepTitle(nextStep))"
                    : player.queue.dropFirst().first.map { player.exercises[$0].name } ?? "Session review"
                let seconds = nextStep < current.stepCount ? setBreak : exerciseBreak
                HStack(spacing: 12) {
                    Image(systemName: "clock").foregroundStyle(WorkoutStyle.ink)
                        .frame(width: 36, height: 36).background(WorkoutStyle.soft, in: RoundedRectangle(cornerRadius: 11))
                    VStack(alignment: .leading, spacing: 4) {
                        Text(nextName == "Session review" ? "UP NEXT" : "UP NEXT · \(seconds)S BREAK")
                            .font(.caption2).tracking(1).foregroundStyle(WorkoutStyle.muted)
                        Text(nextName).font(.caption.weight(.medium)).fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 0)
                }.padding(.top, 12).overlay(alignment: .top) { WorkoutStyle.line.frame(height: 1) }
            }
        }
    }

    private var playButton: some View {
        Button {
            if player.isRunning { pause() } else { resume() }
            checkpoint()
        } label: {
            Label(player.phase == .rest ? (player.isRunning ? "Pause routine" : "Resume routine")
                  : player.isRunning ? "Pause" : player.hasStarted ? "Resume" : "Start",
                  systemImage: player.isRunning ? "pause.fill" : "play.fill")
                .frame(maxWidth: .infinity)
        }
        .buttonStyle(WorkoutPrimaryButton(tint: accent))
        .accessibilityIdentifier("workout.playPause")
    }

    private func smallAction(_ title: String, icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 6) {
                Image(systemName: icon).font(.title3)
                Text(title).font(.caption2).multilineTextAlignment(.center)
            }.frame(width: 58).frame(minHeight: 52)
        }.foregroundStyle(WorkoutStyle.muted).accessibilityLabel(title)
    }

    private var summary: some View {
        VStack(spacing: 24) {
            Image(systemName: player.allCompleted ? "checkmark.circle" : "leaf.circle")
                .font(.system(size: 48)).foregroundStyle(Color.ptSecondary).padding(.top, 12)
            Text("You made time\nfor yourself.").font(.ptSerif(.largeTitle))
                .multilineTextAlignment(.center)
            Text(saved ? "Saved to Progress. You can still add notes and pain ratings."
                 : "Review your progress, add notes, or return to an exercise before saving.")
                .font(.callout).foregroundStyle(WorkoutStyle.muted).multilineTextAlignment(.center)
            if player.exercises.isEmpty {
                Text("This routine has no exercises yet.").foregroundStyle(WorkoutStyle.muted)
            }
            ForEach(player.exercises.indices, id: \.self) { index in
                WorkoutResultCard(exercise: player.exercises[index], result: $player.results[index]) {
                    player.revisit(index); checkpoint()
                }
            }
            Button { save() } label: {
                Label(saved ? "Done" : "Save & finish", systemImage: "checkmark").frame(maxWidth: .infinity)
            }.buttonStyle(WorkoutPrimaryButton(tint: .ptAccent))
                .disabled(player.exercises.isEmpty)
                .accessibilityIdentifier("workout.save")
            if player.exercises.isEmpty { Button("Close") { dismiss() }.frame(minHeight: 44) }
        }.padding(.bottom, 16)
    }

    @ViewBuilder private func sheetContent(_ item: PlayerSheet) -> some View {
        switch item {
        case .settings:
            WorkoutSettingsSheet(countdownSound: $countdownSound, spokenInstructions: $spokenInstructions,
                                 haptics: $haptics, automatic: $automatic,
                                 setBreak: $setBreak, exerciseBreak: $exerciseBreak)
        case .instructions:
            WorkoutInstructionsSheet(name: exercise?.name ?? "Exercise",
                                     target: player.current.map { $0.isTimed ? "\($0.seconds)-second hold" : "\($0.reps) repetitions" } ?? "",
                                     description: exercise?.exerciseDescription ?? "",
                                     notes: [routineExercise?.notes ?? "", exercise?.notes ?? ""].filter { !$0.isEmpty },
                                     cues: animation?.cues.map(\.label) ?? [],
                                     audio: audio, read: { readInstructions() }, resume: {
                resumeOnDismiss = true; sheet = nil
            })
        case .skip:
            WorkoutSkipSheet(isLast: player.queue.count == 1) { snooze, reason in
                guard player.deferExercise(snooze: snooze, reason: reason, settings: settings) else { return }
                resumeOnDismiss = player.isRunning
                player.pause()
                sheet = nil
            }
        case .restart:
            WorkoutActionSheet(title: "Restart this exercise?", description:
                "Start \(player.current?.name ?? "this exercise") again from set 1. Your other exercises keep their progress. Earlier attempts remain in your session history.") {
                Button("Restart exercise") {
                    player.restartExercise(); player.pause(); resumeOnDismiss = true; sheet = nil
                }.buttonStyle(WorkoutPrimaryButton(tint: .ptAccent))
                if player.phase == .exercise {
                    Button(player.current?.isTimed == true ? "Just restart this hold" : "Just restart this set") {
                        player.restartHold(); sheet = nil
                    }.buttonStyle(WorkoutSecondaryButton())
                }
            }
        case .exit:
            WorkoutActionSheet(title: "End this session?", description:
                "Review and save the work you’ve completed. Remaining exercises will be marked not attempted.") {
                Button("End & review session") { player.end(); sheet = nil }
                    .buttonStyle(WorkoutPrimaryButton(tint: .ptAccent))
                Button("Save progress & leave") {
                    pause()
                    if checkpoint() { saved = true; dismiss() }
                }.buttonStyle(WorkoutSecondaryButton())
            }
        }
    }

    private func load() {
        guard !loaded else { return }
        guard session.isAccessible(to: ownerID), !session.isCompleted, session.clinicalCancelled != true else { return }
        WorkoutReminders.shared.workoutStarted(session)
        let plans = exercises.enumerated().map { index, re in
            WorkoutExercise(id: index, name: re.exercise?.name ?? "Exercise", sets: re.sets,
                            reps: re.reps, seconds: re.durationSeconds, perSide: re.perSide)
        }
        if let data = session.workoutCheckpoint,
           let restored = try? JSONDecoder().decode(RoutinePlayer.self, from: data), restored.exercises == plans {
            player = restored.restored()
        } else {
            player = RoutinePlayer(exercises: plans)
        }
        loaded = true
        checkpoint()
        // Recover a completed run that was checkpointed before results were recorded.
        if player.finished && player.allCompleted { save(closeAfterSaving: false) }
    }

    private func tick() {
        guard scenePhase == .active, sheet == nil, !audio.isSpeaking, player.isRunning else { return }
        let now = Date()
        guard now.timeIntervalSince(lastTick) >= 0.95 else { return }
        lastTick = now
        let phase = player.phase
        let index = player.currentIndex
        let step = player.currentResult?.completedSteps
        player.tick(settings: settings)
        if phase != player.phase || index != player.currentIndex || step != player.currentResult?.completedSteps {
            phaseChanged()
        } else if player.isRunning && player.remaining > 0 && player.remaining <= 3 &&
                    (player.phase != .exercise || player.current?.isTimed == true) {
            if countdownSound { audio.chime() }
            if UIAccessibility.isVoiceOverRunning {
                UIAccessibility.post(notification: .announcement, argument: "\(player.remaining)")
            }
        }
    }

    private func phaseChanged() {
        if haptics { hapticTrigger += 1 }
        if player.finished && player.allCompleted {
            confettiTrigger += 1
            save(closeAfterSaving: false)
        }
        guideIfNeeded()
        let announcement = player.phase == .rest ? "Break. Next: \(player.current?.name ?? "session review")"
            : player.finished ? "Session finished. Review your results." : phaseLabel
        UIAccessibility.post(notification: .announcement, argument: announcement)
        checkpoint()
    }

    private func guideIfNeeded() {
        guard player.phase == .preparing, player.needsIntroduction, player.isRunning else { return }
        player.acknowledgeIntroduction()
        if spokenInstructions { readInstructions() }
    }
    private func resume() {
        audio.stop()
        player.resume()
        guideIfNeeded()
    }
    private func pause() {
        player.pause()
        audio.stop()
        UIApplication.shared.isIdleTimerDisabled = false
    }
    private func readInstructions() {
        if audio.isSpeaking { audio.stop(); return }
        player.pause()
        player.acknowledgeIntroduction()
        audio.read(instructionText)
    }
    private func open(_ item: PlayerSheet) {
        pause(); checkpoint(); resumeOnDismiss = false; sheet = item
    }
    private func sheetDismissed() {
        audio.stop()
        if resumeOnDismiss { resumeOnDismiss = false; resume() }
        checkpoint()
    }

    @discardableResult private func checkpoint() -> Bool {
        guard loaded, !saved else { return true }
        do {
            session.workoutCheckpoint = try JSONEncoder().encode(player.restored())
            try modelContext.save()
            return true
        } catch {
            saveError = error.localizedDescription
            return false
        }
    }

    private func save(closeAfterSaving: Bool = true) {
        guard player.finished else { return }
        do {
            try WorkoutRecorder.save(player, exercises: exercises, session: session, context: modelContext)
            saved = true
            saveError = nil
            if closeAfterSaving { dismiss() }
        } catch {
            saveError = error.localizedDescription
        }
    }

}

struct WorkoutDial: View {
    let seconds: Int
    let length: Int
    let tint: Color
    let size: CGFloat
    var caption: String? = nil
    var isRest = false

    var body: some View {
        ZStack {
            if isRest {
                Circle().fill(WorkoutStyle.card.opacity(0.25)).padding(-15)
                Circle().stroke(WorkoutStyle.restLine, lineWidth: 1).padding(-15)
            }
            Circle().stroke(isRest ? tint.opacity(0.14) : WorkoutStyle.line, lineWidth: 5)
            Circle().trim(from: 0, to: min(1, CGFloat(seconds) / CGFloat(max(1, length))))
                .stroke(tint, style: StrokeStyle(lineWidth: 5, lineCap: .round)).rotationEffect(.degrees(-90))
            VStack(spacing: 5) {
                Text(String(format: "%d:%02d", seconds / 60, seconds % 60))
                    .font(.system(size: size > 150 ? 50 : 34, weight: .bold)).tracking(-1.5).monospacedDigit()
                    .minimumScaleFactor(0.65).lineLimit(1)
                if let caption { Text(caption).font(.caption).foregroundStyle(tint) }
            }.padding(8)
        }.frame(width: size, height: size).padding(isRest ? 16 : 4)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(seconds) seconds remaining\(caption.map { ", \($0)" } ?? "")")
    }
}

struct WorkoutPrimaryButton: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled
    var tint: Color
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.font(.subheadline.weight(.semibold)).multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity).frame(minHeight: 52)
            .padding(.horizontal, 12).foregroundStyle(.white)
            .background(tint.opacity(configuration.isPressed ? 0.75 : 1), in: RoundedRectangle(cornerRadius: 18))
            .opacity(isEnabled ? 1 : 0.45)
    }
}

struct WorkoutSecondaryButton: ButtonStyle {
    var tint: Color = WorkoutStyle.ink
    var fill: Color = WorkoutStyle.soft
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.font(.subheadline.weight(.semibold)).multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity).frame(minHeight: 48)
            .padding(.horizontal, 12).foregroundStyle(tint)
            .background(fill.opacity(configuration.isPressed ? 0.65 : 1), in: RoundedRectangle(cornerRadius: 15))
    }
}

#if DEBUG
extension SessionWorkoutView {
    /// Uses only the supplied in-memory fixture; also supports visual regression captures in tests.
    static func preview(session: ScheduledSession, screen: String = "exercise") -> SessionWorkoutView {
        var view = SessionWorkoutView(session: session)
        let exercises = (session.routine?.exercises ?? []).sorted { $0.order < $1.order }
        var state = RoutinePlayer(exercises: exercises.enumerated().map { index, re in
            WorkoutExercise(id: index, name: re.exercise?.name ?? "Exercise", sets: re.sets,
                            reps: re.reps, seconds: re.durationSeconds, perSide: re.perSide)
        })
        state.resume()
        for _ in 0..<9 { state.tick(settings: WorkoutSettings()) }
        if screen == "rest" {
            for _ in 0..<600 where state.phase != .rest && !state.finished {
                if state.canFinishSet { state.finishRepSet(settings: WorkoutSettings()) }
                else { state.tick(settings: WorkoutSettings()) }
            }
        }
        if screen == "summary" { state.end() }
        state.pause()
        view._player = State(initialValue: state)
        view._loaded = State(initialValue: true)
        if let sheet = PlayerSheet(rawValue: screen) { view._sheet = State(initialValue: sheet) }
        return view
    }
}
#endif
