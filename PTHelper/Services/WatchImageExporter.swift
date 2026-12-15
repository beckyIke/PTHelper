import Foundation
import AVFoundation
import ImageIO
import UniformTypeIdentifiers

actor WatchImageExporter {
    static let shared = WatchImageExporter()
    func export(_ media: ExerciseMedia, viewerID: UUID?) async throws -> URL {
        let source = try ExerciseMediaStore.shared.url(for: media, viewerID: viewerID)
        let image: CGImage
        if media.kind == .image {
            guard let input = CGImageSourceCreateWithURL(source as CFURL, nil),
                  let thumbnail = CGImageSourceCreateThumbnailAtIndex(input, 0, [
                    kCGImageSourceCreateThumbnailFromImageAlways: true,
                    kCGImageSourceCreateThumbnailWithTransform: true,
                    kCGImageSourceThumbnailMaxPixelSize: 512
                  ] as CFDictionary) else { throw ExerciseMediaStore.MediaError.unavailable }
            image = thumbnail
        } else {
            let generator = AVAssetImageGenerator(asset: AVURLAsset(url: source))
            generator.appliesPreferredTrackTransform = true
            generator.maximumSize = CGSize(width: 512, height: 512)
            image = try await generator.image(at: .zero).image
        }
        let outputURL = FileManager.default.temporaryDirectory.appendingPathComponent("watch-\(UUID()).jpg")
        guard let output = CGImageDestinationCreateWithURL(outputURL as CFURL, UTType.jpeg.identifier as CFString, 1, nil)
        else { throw ExerciseMediaStore.MediaError.unavailable }
        CGImageDestinationAddImage(output, image, [kCGImageDestinationLossyCompressionQuality: 0.8] as CFDictionary)
        guard CGImageDestinationFinalize(output) else { throw ExerciseMediaStore.MediaError.unavailable }
        return outputURL
    }
}
