import Foundation
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers
import AVFoundation
import Testing
@testable import PTHelper

private final class ExerciseMediaFixtureBundle {}

struct ExerciseMediaStoreTests {
    private func temporaryDirectory() throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    private func makeImage(at url: URL) throws {
        let canvas = try #require(CGContext(data: nil, width: 32, height: 16, bitsPerComponent: 8,
            bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
        canvas.setFillColor(CGColor(red: 0.2, green: 0.5, blue: 0.8, alpha: 1))
        canvas.fill(CGRect(x: 0, y: 0, width: 32, height: 16))
        let image = try #require(canvas.makeImage())
        let output = try #require(CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil))
        CGImageDestinationAddImage(output, image, nil)
        #expect(CGImageDestinationFinalize(output))
    }

    @Test func imageIsCopiedPrivatelyAndRemainsAvailableWithoutTheSource() async throws {
        let folder = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: folder) }
        let source = folder.appendingPathComponent("original.png")
        try makeImage(at: source)
        let store = ExerciseMediaStore(directory: folder.appendingPathComponent("private"))
        let owner = UUID()
        let media = try await store.importFile(source, kind: .image, ownerID: owner)
        let saved = try store.url(for: media, viewerID: owner)
        #expect(saved.deletingLastPathComponent().lastPathComponent == owner.uuidString)
        #expect(media.kind == .image)
        try FileManager.default.removeItem(at: source)
        let decoded = try #require(CGImageSourceCreateWithURL(saved as CFURL, nil))
        let image = try #require(CGImageSourceCreateImageAtIndex(decoded, 0, nil))
        #expect(image.width == 32 && image.height == 16)
        do {
            _ = try store.url(for: media, viewerID: UUID())
            Issue.record("Another account must not resolve private media")
        } catch { #expect(error is ExerciseMediaStore.MediaError) }
        do {
            _ = try store.url(for: media, viewerID: nil)
            Issue.record("A viewer without an owner identity must not resolve private media")
        } catch { #expect(error is ExerciseMediaStore.MediaError) }
        await store.remove(media)
        #expect(!FileManager.default.fileExists(atPath: saved.path))
    }

    @Test func invalidImagesAndOversizedFilesAreRejected() async throws {
        let folder = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = ExerciseMediaStore(directory: folder.appendingPathComponent("private"))
        let source = folder.appendingPathComponent("invalid.jpg")
        try Data("Not an image".utf8).write(to: source)
        do {
            _ = try await store.importFile(source, kind: .image, ownerID: UUID())
            Issue.record("Invalid data must not be stored as a demonstration")
        } catch { #expect(error is ExerciseMediaStore.MediaError) }
        let handle = try FileHandle(forWritingTo: source)
        try handle.truncate(atOffset: UInt64(ExerciseMediaStore.maximumBytes + 1))
        try handle.close()
        do {
            _ = try await store.importFile(source, kind: .video, ownerID: UUID())
            Issue.record("Oversized files must be rejected before copying")
        } catch { #expect(error is ExerciseMediaStore.MediaError) }
    }

    @Test func playableVideoIsCopiedWithoutChangingItsContent() async throws {
        let folder = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: folder) }
        let fixture = try #require(Bundle(for: ExerciseMediaFixtureBundle.self)
            .url(forResource: "demonstration", withExtension: "mov"))
        let store = ExerciseMediaStore(directory: folder)
        let owner = UUID()
        let media = try await store.importFile(fixture, kind: .video, ownerID: owner)
        let saved = try store.url(for: media, viewerID: owner)
        #expect(media.kind == .video)
        #expect(try Data(contentsOf: saved) == Data(contentsOf: fixture))
        let asset = AVURLAsset(url: saved)
        #expect(try await asset.load(.isPlayable))
        #expect(try await asset.loadTracks(withMediaType: .video).count == 1)
    }

    @Test func mediaPathsCannotEscapeTheirAccountFolder() throws {
        let owner = UUID()
        let store = ExerciseMediaStore(directory: URL(fileURLWithPath: "/tmp/media-path-test"))
        for name in ["../other/photo.jpg", "/tmp/photo.jpg", "photo.jpg", "../\(UUID()).jpg"] {
            do {
                _ = try store.url(for: ExerciseMedia(ownerID: owner, fileName: name, kind: .image), viewerID: owner)
                Issue.record("Invalid filename was accepted")
            } catch { #expect(error is ExerciseMediaStore.MediaError) }
        }
    }

    @Test func guestDemonstrationSurvivesReopeningLocalStorage() async throws {
        let suite = "ExerciseMediaStoreTests.\(UUID())"
        let defaults = try #require(UserDefaults(suiteName: suite))
        let folder = try temporaryDirectory()
        defer {
            defaults.removePersistentDomain(forName: suite)
            try? FileManager.default.removeItem(at: folder)
        }
        let source = folder.appendingPathComponent("guest.png")
        try makeImage(at: source)
        let storage = folder.appendingPathComponent("media")
        let store = ExerciseMediaStore(directory: storage)
        let guest = GuestExerciseIdentity.ownerID(in: defaults)
        let media = try await store.importFile(source, kind: .image, ownerID: guest)
        let descriptor = try JSONEncoder().encode(media)
        try FileManager.default.removeItem(at: source)

        let reopened = ExerciseMediaStore(directory: storage)
        let returningGuest = GuestExerciseIdentity.ownerID(in: try #require(UserDefaults(suiteName: suite)))
        let restored = try JSONDecoder().decode(ExerciseMedia.self, from: descriptor)
        let url = try reopened.url(for: restored, viewerID: returningGuest)
        #expect(FileManager.default.fileExists(atPath: url.path))
        #expect(CGImageSourceCreateWithURL(url as CFURL, nil) != nil)
        do {
            _ = try reopened.url(for: restored, viewerID: UUID())
            Issue.record("Signing in must not take ownership of guest media")
        } catch { #expect(error is ExerciseMediaStore.MediaError) }
    }
}
