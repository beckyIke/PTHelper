import Foundation

nonisolated struct DetectedExercisePose: Sendable {
    struct Point: Sendable { var x: Double; var y: Double; var confidence: Double }
    var time: Double
    var personCount: Int
    var joints: [String: Point]
}

/// Pure cleanup of observed 2D motion. Does not invent the hidden side of the body or a return movement.
nonisolated enum PoseAnimationBuilder {
    enum GenerationError: LocalizedError, Equatable {
        case invalidRange, multiplePeople, obscuredBody, unstableTracking, processingUnavailable
        var errorDescription: String? {
            switch self {
            case .invalidRange: "Choose a segment between 1 and 20 seconds long."
            case .multiplePeople: "Use a video with just one person visible throughout the selected segment."
            case .obscuredBody: "We couldn’t track the whole body reliably. Choose a well-lit video with the head, hands and feet visible, without obstructions."
            case .processingUnavailable: "On-device tracking is unavailable right now. Try again on your iPhone, or keep the original video as your demonstration."
            case .unstableTracking: "Tracking was too inconsistent. Try a shorter segment with a steady camera and a clear view of the movement."
            }
        }
    }

    static func build(samples: [DetectedExercisePose], aspectRatio: Double, name: String, fps: Double = 15) throws -> GeneratedAnimationPayload {
        guard samples.count >= 15, samples.count <= 300, aspectRatio.isFinite, aspectRatio > 0,
              fps == 15, samples.last!.time - samples.first!.time >= 0.9,
              samples.last!.time - samples.first!.time <= 20 else { throw GenerationError.invalidRange }
        guard !samples.contains(where: { $0.personCount > 1 }) else { throw GenerationError.multiplePeople }
        for index in samples.indices.dropFirst() {
            guard abs(samples[index].time - samples[index - 1].time - 1 / fps) < 0.005 else { throw GenerationError.unstableTracking }
        }
        var frames = Array(repeating: [String: [Double]](), count: samples.count)
        for joint in GeneratedAnimationPayload.joints {
            var values: [[Double]?] = samples.map { sample in
                guard sample.personCount == 1, let p = sample.joints[joint], p.confidence >= 0.3,
                      p.x.isFinite, p.y.isFinite, (0...1).contains(p.x), (0...1).contains(p.y) else { return nil }
                return [p.x * aspectRatio, p.y]
            }
            let valid = values.indices.filter { values[$0] != nil }
            guard valid.first == 0, valid.last == values.count - 1,
                  valid.count >= Int(Double(values.count) * 0.85) else { throw GenerationError.obscuredBody }
            for (left, right) in zip(valid, valid.dropFirst()) where right > left + 1 {
                // At most two missing samples (~0.13 seconds); larger gaps need a better recording.
                guard right - left <= 3 else { throw GenerationError.obscuredBody }
                let a = values[left]!, b = values[right]!
                for i in (left + 1)..<right {
                    let t = Double(i - left) / Double(right - left)
                    values[i] = zip(a, b).map { $0 + ($1 - $0) * t }
                }
            }
            for i in values.indices {
                let current = values[i]!
                // Centered smoothing reduces jitter without changing the clip's timing or endpoints.
                let smooth: [Double]
                if i > 0 && i < values.count - 1 {
                    let prev = values[i - 1]!
                    let next = values[i + 1]!
                    smooth = [
                        (prev[0] + 2.0 * current[0] + next[0]) / 4.0,
                        (prev[1] + 2.0 * current[1] + next[1]) / 4.0
                    ]
                } else { smooth = current }
                frames[i][joint] = smooth
            }
        }
        let points = frames.flatMap { $0.values }
        let xs = points.map { $0[0] }, ys = points.map { $0[1] }
        let minX = xs.min()!, maxX = xs.max()!, minY = ys.min()!, maxY = ys.max()!
        let span = max(maxX - minX, maxY - minY)
        guard span > 0.1 else { throw GenerationError.obscuredBody }
        // One transform for the entire clip preserves translation, limb motion and foreshortening.
        let scale = 0.9 / span, centerX = (maxX + minX) / 2
        frames = frames.map { frame in frame.mapValues { [($0[0] - centerX) * scale, ($0[1] - minY) * scale] } }
        for (a, b) in zip(frames, frames.dropFirst()) {
            guard GeneratedAnimationPayload.joints.allSatisfy({ joint in
                hypot(a[joint]![0] - b[joint]![0], a[joint]![1] - b[joint]![1]) < 0.18
            }) else { throw GenerationError.unstableTracking }
        }
        let first = frames.first!, last = frames.last!
        let canLoop = GeneratedAnimationPayload.joints.allSatisfy { joint in
            hypot(first[joint]![0] - last[joint]![0], first[joint]![1] - last[joint]![1]) < 0.055
        }
        let trimmedName = String(name.trimmingCharacters(in: .whitespacesAndNewlines).prefix(200))
        let payload = GeneratedAnimationPayload(name: trimmedName.isEmpty ? "Custom exercise" : trimmedName,
            fps: fps, frames: frames, loops: canLoop)
        try payload.validate()
        return payload
    }
}
