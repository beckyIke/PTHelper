import CoreTransferable
import Foundation
import UniformTypeIdentifiers

/// File transfer avoids loading an entire video into memory. Photos owns its source URL only briefly.
nonisolated struct ImportedExerciseFile: Transferable, Sendable {
    let url: URL
    let kind: ExerciseMedia.Kind

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(importedContentType: .image) { received in
            try stage(received.file, kind: .image)
        }
        FileRepresentation(importedContentType: .movie) { received in
            try stage(received.file, kind: .video)
        }
    }

    private static func stage(_ source: URL, kind: ExerciseMedia.Kind) throws -> Self {
        let attributes = try FileManager.default.attributesOfItem(atPath: source.path)
        let size = (attributes[.size] as? NSNumber)?.int64Value ?? Int64.max
        guard size <= Int64(ExerciseMediaStore.maximumBytes) else { throw ExerciseMediaStore.MediaError.tooLarge }
        let suffix = source.pathExtension.isEmpty ? "data" : source.pathExtension
        let destination = FileManager.default.temporaryDirectory
            .appendingPathComponent("\(UUID().uuidString).\(suffix)")
        do {
            try Task.checkCancellation()
            try FileManager.default.copyItem(at: source, to: destination)
            try Task.checkCancellation()
            return Self(url: destination, kind: kind)
        } catch {
            try? FileManager.default.removeItem(at: destination)
            throw error
        }
    }
}
