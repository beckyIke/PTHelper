import Foundation
import SwiftData
import AVFoundation
import Supabase
internal import Auth
internal import Storage
internal import PostgREST

/// Keeps public exercises in step with Supabase.
///
/// - Private exercises and guest data never leave the device.
/// - A creator's public exercises upload through a queue that survives being offline.
/// - Other people's public exercises arrive as read-only copies owned by the viewing account.
///   If the creator stops sharing one that is already in a routine, the copy is kept (retired)
///   so the routine keeps working; otherwise it's removed.
@MainActor
enum PublicExerciseSync {
    static let bucket = "exercise-media"
    // Read by the nonisolated PublicMediaPreparer, so they must not be main-actor isolated.
    nonisolated static let maxVideoSeconds: Double = 30
    nonisolated static let maxUploadBytes = 15 * 1_024 * 1_024
    static let publishPending = "publish"
    private static let pageSize = 200

    nonisolated enum SyncError: LocalizedError {
        case videoTooLong, mediaTooLarge, mediaUnavailable
        var errorDescription: String? {
            switch self {
            case .videoTooLong: return "Shared videos can be up to 30 seconds long. Choose a shorter video, or keep this exercise private."
            case .mediaTooLarge: return "This demonstration is too large to share. Choose a shorter video or a smaller photo."
            case .mediaUnavailable: return "The demonstration couldn't be prepared for sharing. Choose it again and retry."
            }
        }
    }

    // MARK: - Per-account bookkeeping

    nonisolated struct PendingUnpublish: Codable, Equatable, Sendable {
        let id: UUID
        let mediaPath: String?
        var thumbnailPath: String? = nil
    }

    private static func key(_ name: String, _ owner: UUID) -> String { "pthelper.public.\(name).\(owner.uuidString)" }

    static func pendingUnpublishes(ownerID: UUID, defaults: UserDefaults = .standard) -> [PendingUnpublish] {
        guard let data = defaults.data(forKey: key("unpublish", ownerID)) else { return [] }
        return (try? JSONDecoder().decode([PendingUnpublish].self, from: data)) ?? []
    }

    private static func setPendingUnpublishes(_ items: [PendingUnpublish], ownerID: UUID, defaults: UserDefaults = .standard) {
        if items.isEmpty { defaults.removeObject(forKey: key("unpublish", ownerID)) }
        else { defaults.set(try? JSONEncoder().encode(items), forKey: key("unpublish", ownerID)) }
    }

    static func queueUnpublish(id: UUID, mediaPath: String?, thumbnailPath: String? = nil,
                               ownerID: UUID, defaults: UserDefaults = .standard) {
        var items = pendingUnpublishes(ownerID: ownerID, defaults: defaults).filter { $0.id != id }
        items.append(PendingUnpublish(id: id, mediaPath: mediaPath, thumbnailPath: thumbnailPath))
        setPendingUnpublishes(items, ownerID: ownerID, defaults: defaults)
    }

    private static func dequeueUnpublish(id: UUID, ownerID: UUID) {
        setPendingUnpublishes(pendingUnpublishes(ownerID: ownerID).filter { $0.id != id }, ownerID: ownerID)
    }

    static func hiddenCreators(ownerID: UUID, defaults: UserDefaults = .standard) -> Set<UUID> {
        Set((defaults.stringArray(forKey: key("hiddenCreators", ownerID)) ?? []).compactMap(UUID.init))
    }

    /// Hides everything a person shares from this account. Copies already in routines are kept but unlisted.
    static func hideCreator(_ creatorID: UUID, ownerID: UUID, context: ModelContext, defaults: UserDefaults = .standard) throws {
        var hidden = hiddenCreators(ownerID: ownerID, defaults: defaults)
        hidden.insert(creatorID)
        defaults.set(hidden.map(\.uuidString), forKey: key("hiddenCreators", ownerID))
        for copy in try context.fetch(FetchDescriptor<Exercise>())
        where copy.ownerID == ownerID && copy.sharedCreatorID == creatorID {
            retireOrDelete(copy, context: context)
        }
        try context.save()
    }

    /// Called when an account is deleted.
    static func clearLocalState(ownerID: UUID, defaults: UserDefaults = .standard) {
        for name in ["unpublish", "hiddenCreators", "cursor"] { defaults.removeObject(forKey: key(name, ownerID)) }
    }

    // MARK: - Marking local changes

    /// Records what needs to happen on the server after the creator saves an exercise.
    static func recordSave(_ exercise: Exercise, wasPublic: Bool, ownerID: UUID) {
        guard !exercise.isSharedCopy else { return }
        if exercise.isPublic {
            if exercise.remoteID == nil { exercise.remoteID = UUID() }
            exercise.pendingSync = publishPending
            exercise.syncError = nil
        } else if wasPublic, let remoteID = exercise.remoteID {
            queueUnpublish(id: remoteID, mediaPath: exercise.publishedMediaPath,
                           thumbnailPath: exercise.publishedThumbnailPath, ownerID: ownerID)
            exercise.pendingSync = nil
            exercise.publishedMediaPath = nil
            exercise.publishedThumbnailPath = nil
            exercise.syncError = nil
        } else {
            exercise.pendingSync = nil
        }
    }

    // MARK: - Running a sync

    private static var isRunning = false

    /// Uploads this account's queued changes, then downloads other people's changes.
    /// Does nothing in guest mode or when the account isn't signed in.
    static func run(ownerID: UUID?, context: ModelContext) async {
        guard !isRunning, let ownerID,
              let session = try? await supabase.auth.session, session.user.id == ownerID else { return }
        isRunning = true
        defer { isRunning = false }
        await pushUnpublishes(ownerID: ownerID)
        await pushPublishes(ownerID: ownerID, context: context)
        try? await pull(ownerID: ownerID, context: context)
    }

    private nonisolated struct IDParam: Encodable, Sendable { let p_id: UUID }

    private static func pushUnpublishes(ownerID: UUID) async {
        for item in pendingUnpublishes(ownerID: ownerID) {
            do {
                try await supabase.rpc("unpublish_exercise", params: IDParam(p_id: item.id)).execute()
                let paths = [item.mediaPath, item.thumbnailPath].compactMap { $0 }
                if !paths.isEmpty { _ = try? await supabase.storage.from(bucket).remove(paths: paths) }
                dequeueUnpublish(id: item.id, ownerID: ownerID)
            } catch {
                return // Offline or signed out; retry next time.
            }
        }
    }

    private static func pushPublishes(ownerID: UUID, context: ModelContext) async {
        guard let pending = try? context.fetch(FetchDescriptor<Exercise>()).filter({
            $0.ownerID == ownerID && !$0.isSharedCopy && $0.isPublic && $0.pendingSync == publishPending
        }) else { return }
        for exercise in pending {
            do {
                try await publish(exercise, ownerID: ownerID)
                exercise.syncError = nil
            } catch let error as SyncError {
                exercise.syncError = error.localizedDescription
            } catch let error as ExerciseMediaStore.MediaError {
                exercise.syncError = error.localizedDescription
            } catch {
                // Network or server problem: leave it queued without bothering the creator.
            }
        }
        try? context.save()
    }

    private nonisolated struct PublishParams: Encodable, Sendable {
        let p_id: UUID
        let p_name: String
        let p_description: String
        let p_category: String
        let p_body_part: String
        let p_default_sets: Int
        let p_default_reps: Int
        let p_default_duration_seconds: Int
        let p_notes: String
        let p_media_path: String?
        let p_media_kind: String?
        let p_expected_version: Int?
        let p_thumbnail_path: String?
    }

    private nonisolated struct PublishResult: Decodable, Sendable {
        let version: Int
        let overwrote_newer: Bool
    }

    /// Server paths are "<exercise id>/<file>", lower-case to match the database.
    static func mediaPath(remoteID: UUID, media: ExerciseMedia) -> String {
        let stem = (media.fileName as NSString).deletingPathExtension
        return "\(remoteID.uuidString.lowercased())/\(stem.lowercased()).\(media.kind == .video ? "mp4" : "jpg")"
    }

    static func thumbnailPath(forMediaPath path: String) -> String {
        ((path as NSString).deletingPathExtension) + "-thumb.jpg"
    }

    private static func publish(_ exercise: Exercise, ownerID: UUID) async throws {
        let remoteID = exercise.remoteID ?? UUID()
        exercise.remoteID = remoteID
        let previousPath = exercise.publishedMediaPath
        let previousThumbnail = exercise.publishedThumbnailPath

        var path: String?
        var kind: String?
        var thumbnail: String? = previousThumbnail
        if let media = exercise.demonstration {
            let target = mediaPath(remoteID: remoteID, media: media)
            if target != previousPath {
                let source = try ExerciseMediaStore.shared.url(for: media, viewerID: ownerID)
                guard FileManager.default.fileExists(atPath: source.path) else { throw SyncError.mediaUnavailable }
                let data = media.kind == .video
                    ? try await PublicMediaPreparer.shareableVideo(from: source)
                    : try Data(contentsOf: source)
                guard data.count <= maxUploadBytes else { throw SyncError.mediaTooLarge }
                try await supabase.storage.from(bucket).upload(target, data: data, options: FileOptions(
                    contentType: media.kind == .video ? "video/mp4" : "image/jpeg", upsert: true))
                // The thumbnail is a nice-to-have: share without it if it can't be made.
                thumbnail = nil
                await ExerciseThumbnails.ensure(exercise, ownerID: ownerID)
                if let local = exercise.thumbnail,
                   let thumbURL = try? ExerciseMediaStore.shared.url(for: local, viewerID: ownerID),
                   let thumbData = try? Data(contentsOf: thumbURL) {
                    let thumbTarget = thumbnailPath(forMediaPath: target)
                    if (try? await supabase.storage.from(bucket).upload(thumbTarget, data: thumbData,
                        options: FileOptions(contentType: "image/jpeg", upsert: true))) != nil {
                        thumbnail = thumbTarget
                    }
                }
            }
            path = target
            kind = media.kind.rawValue
        } else {
            thumbnail = nil
        }

        let params = PublishParams(
            p_id: remoteID, p_name: exercise.name, p_description: exercise.exerciseDescription,
            p_category: exercise.category, p_body_part: exercise.bodyPart,
            p_default_sets: exercise.defaultSets, p_default_reps: exercise.defaultReps,
            p_default_duration_seconds: exercise.defaultDurationSeconds, p_notes: exercise.notes,
            p_media_path: path, p_media_kind: kind,
            p_expected_version: exercise.remoteVersion > 0 ? exercise.remoteVersion : nil,
            p_thumbnail_path: thumbnail)
        let result: [PublishResult] = try await supabase.rpc("publish_exercise", params: params).execute().value

        // The exercise may have been edited or made private while uploading; only clear what we sent.
        if let version = result.first?.version { exercise.remoteVersion = version }
        exercise.publishedMediaPath = path
        exercise.publishedThumbnailPath = thumbnail
        if exercise.isPublic, exercise.demonstration.map({ mediaPath(remoteID: remoteID, media: $0) }) == path {
            exercise.pendingSync = nil
        }
        let stale = [previousPath, previousThumbnail].compactMap { $0 }.filter { $0 != path && $0 != thumbnail }
        if !stale.isEmpty { _ = try? await supabase.storage.from(bucket).remove(paths: stale) }
    }

    // MARK: - Downloading other people's changes

    nonisolated struct ChangeRow: Decodable, Sendable {
        let id: UUID
        let removed: Bool
        let updatedAt: String
        let version: Int
        let name: String?
        let description: String?
        let category: String?
        let bodyPart: String?
        let defaultSets: Int?
        let defaultReps: Int?
        let defaultDurationSeconds: Int?
        let notes: String?
        let mediaPath: String?
        let mediaKind: String?
        var thumbnailPath: String? = nil
        let creatorId: UUID?
        let creatorName: String?

        enum CodingKeys: String, CodingKey {
            case id, removed, version, name, description, category, notes
            case updatedAt = "updated_at"
            case bodyPart = "body_part"
            case defaultSets = "default_sets"
            case defaultReps = "default_reps"
            case defaultDurationSeconds = "default_duration_seconds"
            case mediaPath = "media_path"
            case mediaKind = "media_kind"
            case thumbnailPath = "thumbnail_path"
            case creatorId = "creator_id"
            case creatorName = "creator_name"
        }
    }

    private nonisolated struct ChangesParams: Encodable, Sendable {
        let p_since: String?
        let p_limit: Int
    }

    private static func pull(ownerID: UUID, context: ModelContext) async throws {
        let defaults = UserDefaults.standard
        var cursor = defaults.string(forKey: key("cursor", ownerID))
        while true {
            let rows: [ChangeRow] = try await supabase
                .rpc("public_exercise_changes", params: ChangesParams(p_since: cursor, p_limit: pageSize))
                .execute().value
            try apply(rows, ownerID: ownerID, hiddenCreators: hiddenCreators(ownerID: ownerID), context: context)
            guard let last = rows.last else { break }
            // Server timestamps are passed back exactly as received to avoid losing precision.
            cursor = last.updatedAt
            defaults.set(cursor, forKey: key("cursor", ownerID))
            if rows.count < pageSize { break }
        }
    }

    /// Applies a page of server changes to this account's local copies.
    static func apply(_ rows: [ChangeRow], ownerID: UUID, hiddenCreators: Set<UUID>, context: ModelContext) throws {
        let mine = try context.fetch(FetchDescriptor<Exercise>()).filter { $0.ownerID == ownerID }
        let originals = Set(mine.filter { !$0.isSharedCopy }.compactMap(\.remoteID))
        var copies: [UUID: Exercise] = [:]
        for copy in mine where copy.isSharedCopy {
            if let id = copy.remoteID { copies[id] = copy }
        }

        for row in rows {
            if originals.contains(row.id) { continue } // This device created it.
            let copy = copies[row.id]
            let isHidden = row.creatorId.map { hiddenCreators.contains($0) } ?? false
            guard !row.removed, !isHidden, let name = row.name, let creatorID = row.creatorId else {
                if let copy { retireOrDelete(copy, context: context) }
                continue
            }
            let target: Exercise
            if let copy { target = copy } else {
                target = Exercise(name: name, category: row.category ?? "", bodyPart: row.bodyPart ?? "", isCustom: true)
                target.ownerID = ownerID
                target.remoteID = row.id
                context.insert(target)
                copies[row.id] = target
            }
            target.name = name
            target.exerciseDescription = row.description ?? ""
            target.category = row.category ?? ""
            target.bodyPart = row.bodyPart ?? ""
            target.defaultSets = row.defaultSets ?? 3
            target.defaultReps = row.defaultReps ?? 0
            target.defaultDurationSeconds = row.defaultDurationSeconds ?? 0
            target.notes = row.notes ?? ""
            target.sharedCreatorID = creatorID
            target.sharedCreatorName = creatorID == ownerID ? "you" : row.creatorName
            target.sharedRetired = false
            target.remoteVersion = row.version
            if target.sharedMediaPath != row.mediaPath {
                removeDownloadedMedia(target)
                target.sharedMediaPath = row.mediaPath
                target.sharedMediaKind = row.mediaKind
            }
            if target.sharedThumbnailPath != row.thumbnailPath {
                removeThumbnail(target)
                target.sharedThumbnailPath = row.thumbnailPath
            }
        }
        try context.save()
    }

    private static func retireOrDelete(_ copy: Exercise, context: ModelContext) {
        // Keep copies that routines or workout history still point to (they're unlisted from the library).
        if copy.routineExercises.isEmpty && copy.logs.isEmpty {
            removeDownloadedMedia(copy)
            removeThumbnail(copy)
            context.delete(copy)
        } else {
            copy.sharedRetired = true
        }
    }

    private static func removeDownloadedMedia(_ copy: Exercise) {
        if let media = copy.demonstration { Task { await ExerciseMediaStore.shared.remove(media) } }
        copy.demonstrationFileName = nil
        copy.demonstrationKind = nil
    }

    static func removeThumbnail(_ exercise: Exercise) {
        if let thumbnail = exercise.thumbnail { Task { await ExerciseMediaStore.shared.remove(thumbnail) } }
        exercise.thumbnailFileName = nil
        exercise.thumbnailSourceFileName = nil
    }

    // MARK: - Media for shared copies

    /// Thumbnails are small, so they're fetched as soon as a shared exercise is shown in a list.
    static func downloadThumbnailIfNeeded(_ exercise: Exercise, ownerID: UUID?) async {
        guard let ownerID, exercise.ownerID == ownerID, exercise.isSharedCopy, exercise.thumbnailFileName == nil,
              let path = exercise.sharedThumbnailPath, !downloading.contains(path) else { return }
        downloading.insert(path)
        defer { downloading.remove(path) }
        guard let data = try? await supabase.storage.from(bucket).download(path: path),
              let media = try? await ExerciseMediaStore.shared.storeDownloaded(data, kind: .image, ownerID: ownerID)
        else { return }
        guard exercise.sharedThumbnailPath == path, exercise.thumbnailFileName == nil else {
            await ExerciseMediaStore.shared.remove(media)
            return
        }
        exercise.thumbnailFileName = media.fileName
        try? exercise.modelContext?.save()
    }

    private static var downloading: Set<String> = []

    /// Downloads a shared exercise's photo or video the first time it's needed, then keeps it on the device.
    static func downloadMediaIfNeeded(_ exercise: Exercise, ownerID: UUID?, context: ModelContext) async {
        guard let ownerID, exercise.ownerID == ownerID, exercise.isSharedCopy, !exercise.sharedRetired,
              exercise.demonstrationFileName == nil, let path = exercise.sharedMediaPath,
              let kind = ExerciseMedia.Kind(rawValue: exercise.sharedMediaKind ?? ""),
              !downloading.contains(path) else { return }
        downloading.insert(path)
        defer { downloading.remove(path) }
        do {
            let data = try await supabase.storage.from(bucket).download(path: path)
            let media = try await ExerciseMediaStore.shared.storeDownloaded(data, kind: kind, ownerID: ownerID)
            guard exercise.sharedMediaPath == path, exercise.demonstrationFileName == nil else {
                await ExerciseMediaStore.shared.remove(media)
                return
            }
            exercise.demonstrationFileName = media.fileName
            exercise.demonstrationKind = kind.rawValue
            try? context.save()
        } catch {
            // Offline: the exercise still shows its instructions; we'll try again next time.
        }
    }

    // MARK: - Reporting

    private nonisolated struct ReportRow: Encodable, Sendable {
        let exercise_id: UUID
        let reason: String
    }

    static func report(_ exercise: Exercise, reason: String) async throws {
        guard exercise.isSharedCopy, let id = exercise.remoteID else { return }
        do {
            try await supabase.from("exercise_reports")
                .insert(ReportRow(exercise_id: id, reason: String(reason.prefix(500))))
                .execute()
        } catch let error as PostgrestError where error.code == "23505" {
            // Already reported by this person.
        }
    }
}

/// Prepares a creator's video for sharing: at most 30 seconds, 720p, no sound.
nonisolated enum PublicMediaPreparer {
    static func shareableVideo(from source: URL) async throws -> Data {
        let asset = AVURLAsset(url: source)
        let duration = try await asset.load(.duration).seconds
        guard duration.isFinite, duration <= PublicExerciseSync.maxVideoSeconds + 0.5 else {
            throw PublicExerciseSync.SyncError.videoTooLong
        }
        guard let track = try await asset.loadTracks(withMediaType: .video).first else {
            throw PublicExerciseSync.SyncError.mediaUnavailable
        }
        let composition = AVMutableComposition()
        guard let videoTrack = composition.addMutableTrack(withMediaType: .video,
                                                           preferredTrackID: kCMPersistentTrackID_Invalid) else {
            throw PublicExerciseSync.SyncError.mediaUnavailable
        }
        try videoTrack.insertTimeRange(try await track.load(.timeRange), of: track, at: .zero)
        videoTrack.preferredTransform = try await track.load(.preferredTransform)

        guard let export = AVAssetExportSession(asset: composition, presetName: AVAssetExportPreset1280x720) else {
            throw PublicExerciseSync.SyncError.mediaUnavailable
        }
        export.shouldOptimizeForNetworkUse = true
        let output = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString).appendingPathExtension("mp4")
        defer { try? FileManager.default.removeItem(at: output) }
        try await export.export(to: output, as: .mp4)
        return try Data(contentsOf: output)
    }

    static func videoDuration(_ source: URL) async -> Double? {
        try? await AVURLAsset(url: source).load(.duration).seconds
    }
}
