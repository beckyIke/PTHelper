import Foundation

/// Value-only session state. The animation remains an independent, unchanged exercise demonstration.
nonisolated struct WorkoutExercise: Codable, Equatable, Identifiable {
    let id: Int
    let name: String
    let sets: Int
    let reps: Int
    let seconds: Int
    let perSide: Bool

    var isTimed: Bool { seconds > 0 && reps == 0 }
    var sides: Int { perSide ? 2 : 1 }
    var stepCount: Int { max(sets, 1) * sides }
    func stepTitle(_ step: Int) -> String {
        let set = "Set \(min(step / sides + 1, max(sets, 1))) of \(max(sets, 1))"
        return perSide ? "\(set) · \(step % 2 == 0 ? "Left" : "Right") side" : set
    }
}

nonisolated struct WorkoutSettings: Equatable {
    var countdownSound = true
    var spokenInstructions = false
    var haptics = true
    var automatic = true
    var setBreak = 10
    var exerciseBreak = 20
}

nonisolated enum WorkoutReason: String, CaseIterable, Identifiable {
    case pain = "Pain or discomfort"
    case difficulty = "Too difficult right now"
    case tired = "Feeling tired"
    case equipment = "No equipment or space"
    case time = "Short on time"
    case other = "Something else"
    var id: String { rawValue }

    func explanation(_ detail: String) -> String? {
        guard self == .other else { return rawValue }
        let trimmed = detail.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }
}

nonisolated struct WorkoutResult: Codable, Equatable {
    enum Outcome: String, Codable {
        case pending = "Not attempted", active = "In progress", completed = "Completed"
        case partial = "Partial", skipped = "Skipped"
    }
    struct Event: Codable, Equatable, Identifiable {
        var id = UUID()
        var date = Date()
        let action: String
        let reason: String
        let completedSteps: Int
        let activeSeconds: Int
    }
    var outcome: Outcome = .pending
    var completedSteps = 0
    /// Actual seconds in the current attempt, excluding preparation, pauses, speech and breaks.
    var activeSeconds = 0
    var history: [Event] = []
    var reason = ""
    var painLevel = 0
    /// Missing in older checkpoints. Clinical reporting never assumes an untouched zero was reported.
    var painWasReported: Bool? = nil
    var notes = ""
    var hasWork: Bool { completedSteps > 0 || activeSeconds > 0 }

    mutating func record(_ action: String, reason: String = "") {
        history.append(Event(action: action, reason: reason, completedSteps: completedSteps,
                             activeSeconds: activeSeconds))
    }
}

nonisolated struct RoutinePlayer: Codable, Equatable {
    enum Phase: String, Codable { case preparing, exercise, rest, finished }
    let exercises: [WorkoutExercise]
    private(set) var queue: [Int]
    var results: [WorkoutResult]
    private(set) var phase: Phase
    private(set) var remaining = 3
    private(set) var phaseLength = 3
    private(set) var isRunning = false
    private(set) var hasStarted = false
    /// Changes when a new exercise is ready for its spoken introduction.
    private(set) var introduction = 0
    private(set) var needsIntroduction = true
    private var restBeforeNewExercise = false
    private var resumeRemaining: [Int: Int] = [:]

    init(exercises: [WorkoutExercise]) {
        self.exercises = exercises
        queue = Array(exercises.indices)
        results = exercises.map { _ in WorkoutResult() }
        phase = exercises.isEmpty ? .finished : .preparing
    }

    var currentIndex: Int? { queue.first }
    var current: WorkoutExercise? { currentIndex.map { exercises[$0] } }
    var currentResult: WorkoutResult? { currentIndex.map { results[$0] } }
    var finished: Bool { phase == .finished }
    var resolvedCount: Int { exercises.count - queue.count }
    var progress: Double { exercises.isEmpty ? 0 : Double(resolvedCount) / Double(exercises.count) }
    var allCompleted: Bool { !results.isEmpty && results.allSatisfy { $0.outcome == .completed } }
    var canFinishSet: Bool { phase == .exercise && current?.isTimed == false && isRunning }

    /// Remaining scheduled time. Rep sets have no assumed pace, so they have no time estimate.
    func remainingTimedSeconds(settings: WorkoutSettings) -> Int? {
        guard !finished else { return 0 }
        guard queue.allSatisfy({ exercises[$0].isTimed }) else { return nil }
        var total = phase == .rest ? remaining : 0
        for (position, index) in queue.enumerated() {
            let exercise = exercises[index]
            let steps = max(0, exercise.stepCount - results[index].completedSteps)
            guard steps > 0 else { continue }
            let firstHold = position == 0 && phase == .exercise
                ? remaining : resumeRemaining[index] ?? exercise.seconds
            total += firstHold + (steps - 1) * (exercise.seconds + max(0, settings.setBreak))
            if position > 0 {
                total += max(0, settings.exerciseBreak) + 3
            } else if phase == .preparing {
                total += remaining
            } else if phase == .rest && restBeforeNewExercise {
                total += 3
            }
        }
        return total
    }

    mutating func pause() { isRunning = false }
    mutating func resume() {
        guard !finished else { return }
        hasStarted = true
        isRunning = true
        if phase == .rest && remaining == 0 { startNext() }
    }
    mutating func acknowledgeIntroduction() { needsIntroduction = false }

    mutating func tick(settings: WorkoutSettings) {
        guard isRunning, !finished, let index = currentIndex else { return }
        if phase == .exercise {
            results[index].outcome = .active
            results[index].activeSeconds += 1
            guard current?.isTimed == true else { return }
        }
        remaining = max(0, remaining - 1)
        guard remaining == 0 else { return }
        switch phase {
        case .preparing: beginExercise()
        case .exercise: finishStep(settings: settings)
        case .rest:
            if settings.automatic { startNext() } else { pause() }
        case .finished: break
        }
    }

    /// Reps are credited only after an explicit user action; timed holds use the countdown.
    mutating func finishRepSet(settings: WorkoutSettings) {
        guard canFinishSet else { return }
        finishStep(settings: settings)
    }

    private mutating func finishStep(settings: WorkoutSettings) {
        guard let index = currentIndex, let exercise = current else { return }
        results[index].completedSteps += 1
        results[index].outcome = .active
        if results[index].completedSteps >= exercise.stepCount {
            results[index].outcome = .completed
            results[index].reason = ""
            queue.removeFirst()
            transition(seconds: settings.exerciseBreak, newExercise: true, automatic: settings.automatic)
        } else {
            transition(seconds: settings.setBreak, newExercise: false, automatic: settings.automatic)
        }
    }

    private mutating func transition(seconds: Int, newExercise: Bool, automatic: Bool) {
        guard !queue.isEmpty else {
            phase = .finished
            remaining = 0
            isRunning = false
            return
        }
        phase = .rest
        remaining = max(0, seconds)
        phaseLength = max(1, seconds)
        restBeforeNewExercise = newExercise
        isRunning = true // The break counts down even when the next movement requires a tap.
        if remaining == 0 {
            if automatic { startNext() } else { pause() }
        }
    }

    mutating func startNext() {
        guard phase == .rest else { return }
        isRunning = true
        hasStarted = true
        if restBeforeNewExercise {
            prepare()
        } else {
            beginExercise()
        }
    }

    private mutating func prepare() {
        phase = .preparing
        remaining = 3
        phaseLength = 3
        introduction += 1
        needsIntroduction = true
    }

    private mutating func beginExercise() {
        guard let index = currentIndex, let exercise = current else { return }
        phase = .exercise
        phaseLength = max(1, exercise.seconds)
        remaining = resumeRemaining.removeValue(forKey: index) ?? (exercise.isTimed ? phaseLength : 0)
        results[index].outcome = .active
    }

    mutating func addRest() {
        guard phase == .rest else { return }
        remaining += 15
        phaseLength = max(phaseLength, remaining)
    }

    @discardableResult
    mutating func deferExercise(snooze: Bool, reason: String, settings: WorkoutSettings) -> Bool {
        let reason = reason.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !reason.isEmpty, phase == .exercise || phase == .preparing,
              let index = currentIndex else { return false }
        results[index].record(snooze ? "Snoozed" : "Skipped", reason: reason)
        results[index].reason = reason
        if phase == .exercise, current?.isTimed == true { resumeRemaining[index] = remaining }
        if snooze {
            queue.removeFirst()
            queue.append(index)
        } else {
            results[index].outcome = results[index].hasWork ? .partial : .skipped
            queue.removeFirst()
        }
        transition(seconds: settings.exerciseBreak, newExercise: true, automatic: settings.automatic)
        return true
    }

    mutating func restartExercise() {
        guard let index = currentIndex, phase != .rest else { return }
        results[index].record("Restarted")
        results[index].completedSteps = 0
        results[index].activeSeconds = 0
        results[index].outcome = .active
        results[index].reason = ""
        resumeRemaining[index] = nil
        prepare()
        hasStarted = true
        isRunning = true
    }

    mutating func restartHold() {
        guard phase == .exercise, let index = currentIndex else { return }
        results[index].record("Restarted hold")
        remaining = current?.isTimed == true ? phaseLength : 0
        pause()
    }

    mutating func end() {
        for index in queue {
            results[index].outcome = results[index].hasWork ? .partial : .pending
        }
        queue.removeAll()
        phase = .finished
        pause()
    }

    /// Correct an accidental skip from the review screen without losing earlier completed work.
    mutating func revisit(_ index: Int) {
        guard finished, exercises.indices.contains(index), results[index].outcome != .completed else { return }
        queue = [index]
        results[index].record("Returned to exercise")
        results[index].outcome = .active
        results[index].reason = ""
        prepare()
        pause()
    }

    func restored() -> RoutinePlayer {
        var copy = self
        copy.pause()
        return copy
    }
}
