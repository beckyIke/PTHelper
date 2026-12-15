import Foundation

/// Keeps figure time independent of wall-clock time spent paused or in the background.
nonisolated struct ExerciseAnimationClock {
    private var elapsed: TimeInterval = 0
    private var startedAt: Date?

    func time(at date: Date) -> TimeInterval {
        elapsed + (startedAt.map { max(0, date.timeIntervalSince($0)) } ?? 0)
    }

    mutating func setPlaying(_ playing: Bool, now: Date = Date()) {
        if playing {
            if startedAt == nil { startedAt = now }
        } else if startedAt != nil {
            elapsed = time(at: now)
            startedAt = nil
        }
    }

    mutating func restart(playing: Bool, now: Date = Date()) {
        elapsed = 0
        startedAt = playing ? now : nil
    }
}
