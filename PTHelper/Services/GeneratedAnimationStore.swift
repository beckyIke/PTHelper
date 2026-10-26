import Foundation

nonisolated struct GeneratedExerciseAnimation: Codable, Equatable, Sendable {
    let ownerID: UUID
    let fileName: String
}

actor GeneratedAnimationStore {
    static let shared = GeneratedAnimationStore()
    nonisolated let directory: URL

    init(directory: URL = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("GeneratedExerciseAnimations", isDirectory: true)) {
        self.directory = directory
    }

    nonisolated func url(for animation: GeneratedExerciseAnimation, viewerID: UUID?) throws -> URL {
        guard viewerID == animation.ownerID else { throw ExerciseMediaStore.MediaError.wrongOwner }
        guard GeneratedAnimationPayload.isValidKey(animation.fileName) else { throw GeneratedAnimationPayload.ValidationError.invalid }
        return directory.appendingPathComponent(animation.ownerID.uuidString, isDirectory: true)
            .appendingPathComponent(animation.fileName)
    }

    func save(_ payload: GeneratedAnimationPayload, ownerID: UUID) throws -> GeneratedExerciseAnimation {
        try Task.checkCancellation()
        let data = try payload.encoded()
        let reference = GeneratedExerciseAnimation(ownerID: ownerID, fileName: "\(UUID().uuidString).json")
        let destination = try url(for: reference, viewerID: ownerID)
        try FileManager.default.createDirectory(at: destination.deletingLastPathComponent(), withIntermediateDirectories: true)
        do {
            try Task.checkCancellation()
            try data.write(to: destination, options: [.atomic, .completeFileProtection])
            try Task.checkCancellation()
            return reference
        } catch {
            try? FileManager.default.removeItem(at: destination)
            throw error
        }
    }

    func load(_ reference: GeneratedExerciseAnimation, viewerID: UUID?) throws -> GeneratedAnimationPayload {
        let source = try url(for: reference, viewerID: viewerID)
        let info = try FileManager.default.attributesOfItem(atPath: source.path)
        guard info[.type] as? FileAttributeType == .typeRegular,
              let size = info[.size] as? NSNumber, size.intValue <= GeneratedAnimationPayload.maximumBytes else {
            throw GeneratedAnimationPayload.ValidationError.invalid
        }
        return try GeneratedAnimationPayload.decode(Data(contentsOf: source))
    }

    /// WCSession owns a temporary copy until transfer completes. Never hand it the durable private file.
    func export(_ reference: GeneratedExerciseAnimation, viewerID: UUID?) throws -> URL {
        try Task.checkCancellation()
        let data = try load(reference, viewerID: viewerID).encoded()
        let temporary = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID()).json")
        do {
            try data.write(to: temporary, options: [.atomic, .completeFileProtection])
            try Task.checkCancellation()
            return temporary
        } catch {
            try? FileManager.default.removeItem(at: temporary)
            throw error
        }
    }

    func remove(_ reference: GeneratedExerciseAnimation) {
        guard let source = try? url(for: reference, viewerID: reference.ownerID) else { return }
        try? FileManager.default.removeItem(at: source)
    }
}
