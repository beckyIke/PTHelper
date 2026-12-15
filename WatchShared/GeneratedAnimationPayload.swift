import Foundation

/// The only generated content sent to the watch: bounded joint coordinates, never the source video.
nonisolated struct GeneratedAnimationPayload: Codable, Equatable, Sendable {
    static let maximumBytes = 1_024_000
    static let joints = ["root", "neck", "head", "lShoulder", "rShoulder", "lElbow", "rElbow", "lHand", "rHand",
                         "lHip", "rHip", "lKnee", "rKnee", "lAnkle", "rAnkle"]
    var version = 1
    var name: String
    var fps: Double
    var frames: [[String: [Double]]]
    var figureStyle = "fitness"
    var loops: Bool

    enum ValidationError: LocalizedError {
        case invalid
        var errorDescription: String? { "This animation is unavailable or damaged. Generate it again from your video." }
    }

    func validate() throws {
        guard version == 1, !name.isEmpty, name.count <= 200, figureStyle == "fitness",
              fps.isFinite, (5...30).contains(fps), (5...450).contains(frames.count),
              Double(frames.count) / fps <= 30 else { throw ValidationError.invalid }
        for frame in frames {
            guard Set(frame.keys) == Set(Self.joints), frame.values.allSatisfy({
                $0.count == 2 && $0.allSatisfy { $0.isFinite && abs($0) <= 5 }
            }) else { throw ValidationError.invalid }
        }
        let all = frames.flatMap { $0.values }
        let xs = all.map { $0[0] }, ys = all.map { $0[1] }
        guard let minX = xs.min(), let maxX = xs.max(), let minY = ys.min(), let maxY = ys.max(),
              max(maxX - minX, maxY - minY) >= 0.1 else { throw ValidationError.invalid }
    }

    func encoded() throws -> Data {
        try validate()
        let data = try JSONEncoder().encode(self)
        guard data.count <= Self.maximumBytes else { throw ValidationError.invalid }
        return data
    }

    static func decode(_ data: Data) throws -> Self {
        guard data.count <= maximumBytes else { throw ValidationError.invalid }
        let value = try JSONDecoder().decode(Self.self, from: data)
        try value.validate()
        return value
    }

    static func isValidKey(_ key: String) -> Bool {
        let name = key as NSString
        return name.lastPathComponent == key && name.pathExtension == "json"
            && UUID(uuidString: name.deletingPathExtension) != nil
    }

    /// Reject files from an old account/epoch, or files no longer referenced by the current schedule.
    static func acceptsTransfer(key: String, account: String?, epoch: String?, schedule: WatchSchedule?) -> Bool {
        guard isValidKey(key), let schedule, let accountID = schedule.accountID,
              account == accountID.uuidString, epoch == schedule.epoch.uuidString else { return false }
        return schedule.sessions.flatMap(\.exercises).contains { $0.generatedAnimationKey == key }
    }
}
