import Foundation
import AVFoundation
import ImageIO
import UniformTypeIdentifiers

nonisolated struct ExerciseMedia: Codable, Equatable, Sendable {
    enum Kind: String, Codable, Sendable { case image, video }
    let ownerID: UUID
    let fileName: String
    let kind: Kind
}

/// Media stays in the app's private directory, separated by account. No public URLs or uploads.
actor ExerciseMediaStore {
    static let shared = ExerciseMediaStore()
    static let maximumBytes = 200 * 1_024 * 1_024
    nonisolated let directory: URL

    init(directory: URL = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("ExerciseMedia", isDirectory: true)) {
        self.directory = directory
    }

    enum MediaError: LocalizedError {
        case tooLarge, unsupported, unavailable, wrongOwner
        var errorDescription: String? {
            switch self {
            case .tooLarge: return "Choose an image or video smaller than 200 MB."
            case .unsupported: return "This file can’t be used as a demonstration. Choose a photo or a playable video."
            case .unavailable: return "The demonstration file is unavailable. Please choose it again."
            case .wrongOwner: return "This demonstration belongs to another account."
            }
        }
    }

    nonisolated func url(for media: ExerciseMedia, viewerID: UUID?) throws -> URL {
        guard viewerID == media.ownerID else { throw MediaError.wrongOwner }
        // Stored values are filenames, never caller-controlled directory paths.
        let name = media.fileName as NSString
        guard name.lastPathComponent == media.fileName,
              UUID(uuidString: name.deletingPathExtension) != nil,
              !name.pathExtension.isEmpty else { throw MediaError.unavailable }
        return directory.appendingPathComponent(media.ownerID.uuidString, isDirectory: true)
            .appendingPathComponent(media.fileName)
    }

    func importFile(_ source: URL, kind: ExerciseMedia.Kind, ownerID: UUID) async throws -> ExerciseMedia {
        let scoped = source.startAccessingSecurityScopedResource()
        defer { if scoped { source.stopAccessingSecurityScopedResource() } }
        try Task.checkCancellation()
        // URL resource values can be cached across retries; ask the filesystem for the current size.
        let info = try FileManager.default.attributesOfItem(atPath: source.path)
        guard info[.type] as? FileAttributeType == .typeRegular else { throw MediaError.unsupported }
        guard let size = info[.size] as? NSNumber, size.int64Value <= Int64(Self.maximumBytes) else { throw MediaError.tooLarge }

        let suffix: String
        if kind == .video {
            let asset = AVURLAsset(url: source)
            let playable = try await asset.load(.isPlayable)
            let tracks = try await asset.loadTracks(withMediaType: .video)
            guard playable, !tracks.isEmpty else { throw MediaError.unsupported }
            let ext = source.pathExtension.lowercased()
            suffix = UTType(filenameExtension: ext)?.conforms(to: .movie) == true ? ext : "mov"
        } else {
            suffix = "jpg"
        }
        let media = ExerciseMedia(ownerID: ownerID, fileName: "\(UUID().uuidString).\(suffix)", kind: kind)
        let destination = try url(for: media, viewerID: ownerID)
        try FileManager.default.createDirectory(at: destination.deletingLastPathComponent(), withIntermediateDirectories: true)
        do {
            try Task.checkCancellation()
            if kind == .image {
                // Downsample before decoding, apply orientation, and omit the source photo's metadata.
                guard let imageSource = CGImageSourceCreateWithURL(source as CFURL,
                    [kCGImageSourceShouldCache: false] as CFDictionary),
                      let image = CGImageSourceCreateThumbnailAtIndex(imageSource, 0, [
                        kCGImageSourceCreateThumbnailFromImageAlways: true,
                        kCGImageSourceCreateThumbnailWithTransform: true,
                        kCGImageSourceThumbnailMaxPixelSize: 2048
                      ] as CFDictionary),
                      let output = CGImageDestinationCreateWithURL(destination as CFURL, UTType.jpeg.identifier as CFString, 1, nil)
                else { throw MediaError.unsupported }
                CGImageDestinationAddImage(output, image, [kCGImageDestinationLossyCompressionQuality: 0.88] as CFDictionary)
                guard CGImageDestinationFinalize(output) else { throw MediaError.unavailable }
            } else {
                try FileManager.default.copyItem(at: source, to: destination)
            }
            #if os(iOS)
            try FileManager.default.setAttributes([.protectionKey: FileProtectionType.complete], ofItemAtPath: destination.path)
            #endif
            try Task.checkCancellation()
            return media
        } catch {
            try? FileManager.default.removeItem(at: destination)
            throw error
        }
    }

    static let thumbnailPixels = 400

    /// Makes a small JPEG from a photo or the first moment of a video, saved alongside the original.
    func makeThumbnail(from media: ExerciseMedia) async throws -> ExerciseMedia {
        let source = try url(for: media, viewerID: media.ownerID)
        guard FileManager.default.fileExists(atPath: source.path) else { throw MediaError.unavailable }
        let image: CGImage
        if media.kind == .video {
            let generator = AVAssetImageGenerator(asset: AVURLAsset(url: source))
            generator.appliesPreferredTrackTransform = true
            generator.maximumSize = CGSize(width: Self.thumbnailPixels, height: Self.thumbnailPixels)
            image = try await generator.image(at: CMTime(seconds: 0.5, preferredTimescale: 600)).image
        } else {
            guard let imageSource = CGImageSourceCreateWithURL(source as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary),
                  let thumb = CGImageSourceCreateThumbnailAtIndex(imageSource, 0, [
                      kCGImageSourceCreateThumbnailFromImageAlways: true,
                      kCGImageSourceCreateThumbnailWithTransform: true,
                      kCGImageSourceThumbnailMaxPixelSize: Self.thumbnailPixels
                  ] as CFDictionary) else { throw MediaError.unsupported }
            image = thumb
        }
        let thumbnail = ExerciseMedia(ownerID: media.ownerID, fileName: "\(UUID().uuidString).jpg", kind: .image)
        let destination = try url(for: thumbnail, viewerID: media.ownerID)
        guard let output = CGImageDestinationCreateWithURL(destination as CFURL, UTType.jpeg.identifier as CFString, 1, nil)
        else { throw MediaError.unavailable }
        CGImageDestinationAddImage(output, image, [kCGImageDestinationLossyCompressionQuality: 0.8] as CFDictionary)
        guard CGImageDestinationFinalize(output) else { throw MediaError.unavailable }
        #if os(iOS)
        try FileManager.default.setAttributes([.protectionKey: FileProtectionType.complete], ofItemAtPath: destination.path)
        #endif
        return thumbnail
    }

    /// Saves a demonstration downloaded for a shared exercise into this account's media folder.
    func storeDownloaded(_ data: Data, kind: ExerciseMedia.Kind, ownerID: UUID) throws -> ExerciseMedia {
        guard data.count <= Self.maximumBytes else { throw MediaError.tooLarge }
        let media = ExerciseMedia(ownerID: ownerID, fileName: "\(UUID().uuidString).\(kind == .video ? "mp4" : "jpg")", kind: kind)
        let destination = try url(for: media, viewerID: ownerID)
        try FileManager.default.createDirectory(at: destination.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: destination, options: .atomic)
        #if os(iOS)
        try FileManager.default.setAttributes([.protectionKey: FileProtectionType.complete], ofItemAtPath: destination.path)
        #endif
        return media
    }

    func remove(_ media: ExerciseMedia) {
        guard let url = try? url(for: media, viewerID: media.ownerID) else { return }
        try? FileManager.default.removeItem(at: url)
    }
}
