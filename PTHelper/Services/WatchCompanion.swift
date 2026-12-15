import Foundation
import Observation
import SwiftData
import WatchConnectivity

@Observable @MainActor final class WatchCompanion: NSObject, WCSessionDelegate {
    static let shared = WatchCompanion()
    private(set) var isInstalled = false
    private(set) var handlesReminders = false
    private(set) var errorMessage: String?
    private var context: ModelContext?
    private var accountID: UUID?
    private(set) var epoch: UUID
    private var lastSchedule: WatchSchedule?
    private var confirmedReminderDates: [UUID: Date] = [:]
    private var sentImages = Set<String>()
    private var sentAnimations = Set<String>()
    private var imageTask: Task<Void, Never>?
    private let defaults = UserDefaults.standard
    private var connection: WCSession? { WCSession.isSupported() ? .default : nil }

    private override init() {
        epoch = UUID(uuidString: UserDefaults.standard.string(forKey: "watch.epoch") ?? "") ?? UUID()
        accountID = UUID(uuidString: UserDefaults.standard.string(forKey: "watch.account") ?? "")
        handlesReminders = UserDefaults.standard.bool(forKey: "watch.handlesReminders")
        super.init()
    }

    func configure(context: ModelContext) {
        self.context = context
        connection?.delegate = self
        connection?.activate()
    }

    func activate(accountID: UUID?) {
        guard self.accountID != accountID else { return }
        self.accountID = accountID
        epoch = UUID()
        defaults.set(epoch.uuidString, forKey: "watch.epoch")
        defaults.set(accountID?.uuidString, forKey: "watch.account")
        setReminderOwnership(false)
        sentImages.removeAll()
        sentAnimations.removeAll()
        imageTask?.cancel()
    }

    func publish(sessions: [ScheduledSession], remindersEnabled: Bool, now: Date) {
        guard let connection, connection.activationState == .activated else { return }
        isInstalled = connection.isPaired && connection.isWatchAppInstalled
        guard isInstalled else { setReminderOwnership(false); return }
        let inProgress = sessions.filter { $0.watchWorkoutRunID != nil }
        let future = sessions.filter { $0.watchWorkoutRunID == nil && $0.scheduledDate >= now }
            .sorted { $0.scheduledDate < $1.scheduledDate }
        let overdue = sessions.filter { $0.watchWorkoutRunID == nil && $0.scheduledDate < now
            && $0.scheduledDate >= now.addingTimeInterval(-7 * 86400) }.sorted { $0.scheduledDate > $1.scheduledDate }
        let workouts = (inProgress + future + overdue)
            .prefix(60).compactMap { session -> WatchScheduledWorkout? in
                guard let id = session.reminderID, let routine = session.routine else { return nil }
                let exercises = WatchWorkoutSync.exercises(routine)
                guard !exercises.isEmpty, exercises.count == routine.exercises.count else { return nil }
                let isPhoneInProgress = session.workoutCheckpoint != nil && session.watchWorkoutRunID == nil
                let phoneCheckpoint: RoutinePlayer? = isPhoneInProgress
                    ? session.workoutCheckpoint.flatMap { data -> RoutinePlayer? in
                        guard let cp = try? JSONDecoder().decode(RoutinePlayer.self, from: data),
                              cp.exercises == exercises.map(\.plan), !cp.finished else { return nil }
                        return cp
                    }
                    : nil
                return WatchScheduledWorkout(id: id, scheduledDate: session.scheduledDate, name: routine.name,
                    exercises: exercises, snoozedUntil: session.reminderSnoozedUntil,
                    dismissed: session.reminderDismissedForDate == session.scheduledDate,
                    phoneInProgress: isPhoneInProgress,
                    watchRunID: session.watchWorkoutRunID,
                    phoneCheckpoint: phoneCheckpoint)
            }
        var schedule = WatchSchedule(generatedAt: now, accountID: accountID, epoch: epoch,
                                     remindersEnabled: remindersEnabled, sessions: workouts)
        // Context payloads are bounded. Custom media uses file transfers, never inline image bytes.
        do {
            var data = try JSONEncoder().encode(schedule)
            while data.count > 60_000, !schedule.sessions.isEmpty {
                schedule.sessions.removeLast()
                data = try JSONEncoder().encode(schedule)
            }
            if var previous = lastSchedule {
                previous.generatedAt = schedule.generatedAt
                previous.deliveryID = schedule.deliveryID
                if previous == schedule { return }
            }
            try connection.updateApplicationContext([WatchWorkoutWire.schedule: data])
            lastSchedule = schedule
            errorMessage = nil
        } catch { errorMessage = "Couldn’t sync your Apple Watch. Open both apps and try again." }
    }

    private func transferImages(for schedule: WatchSchedule, sessions: [ScheduledSession]) {
        let keys = Set(schedule.sessions.flatMap(\.exercises).compactMap(\.imageKey))
        let media = sessions.flatMap { $0.routine?.exercises ?? [] }.compactMap { $0.exercise?.demonstration }
            .filter { keys.contains($0.fileName) && !sentImages.contains($0.fileName) }
        let animationKeys = Set(schedule.sessions.flatMap(\.exercises).compactMap(\.generatedAnimationKey))
        let animations = sessions.flatMap { $0.routine?.exercises ?? [] }.compactMap { $0.exercise?.generatedAnimation }
            .filter { animationKeys.contains($0.fileName) && !sentAnimations.contains($0.fileName) }
        let account = accountID
        let currentEpoch = epoch
        imageTask?.cancel()
        imageTask = Task { [weak self] in
            for item in animations {
                guard let self, !Task.isCancelled, account == accountID, currentEpoch == epoch else { return }
                guard !sentAnimations.contains(item.fileName) else { continue }
                do {
                    let url = try await GeneratedAnimationStore.shared.export(item, viewerID: account)
                    guard !Task.isCancelled, account == accountID, currentEpoch == epoch,
                          let connection, connection.activationState == .activated else {
                        try? FileManager.default.removeItem(at: url)
                        return
                    }
                    connection.transferFile(url, metadata: ["animationKey": item.fileName,
                        "accountID": account?.uuidString ?? "", "epoch": currentEpoch.uuidString])
                    sentAnimations.insert(item.fileName)
                } catch {
                    if !Task.isCancelled { errorMessage = "An exercise animation couldn’t sync. Try syncing again from your watch." }
                }
            }
            for item in media {
                guard let self, !Task.isCancelled, account == accountID, currentEpoch == epoch else { return }
                guard !sentImages.contains(item.fileName) else { continue }
                if let url = try? await WatchImageExporter.shared.export(item, viewerID: account) {
                    guard !Task.isCancelled, account == accountID, currentEpoch == epoch,
                          let connection, connection.activationState == .activated else {
                        try? FileManager.default.removeItem(at: url)
                        return
                    }
                    connection.transferFile(url, metadata: ["imageKey": item.fileName,
                        "accountID": account?.uuidString ?? "", "epoch": currentEpoch.uuidString])
                    sentImages.insert(item.fileName)
                }
            }
        }
    }

    private func receive(_ info: [String: Any]) async {
        if let owner = info["reminderOwner"] as? String, owner == epoch.uuidString,
           let scheduleID = info["scheduleID"] as? String, scheduleID == lastSchedule?.deliveryID.uuidString,
           let ready = info["ready"] as? Bool, let schedule = lastSchedule {
            let dates = ready ? Dictionary(uniqueKeysWithValues: schedule.sessions.map { ($0.id, $0.scheduledDate) }) : [:]
            if ready != handlesReminders || dates != confirmedReminderDates {
                setReminderOwnership(ready)
                confirmedReminderDates = dates
                await WorkoutReminders.shared.refresh()
            }
        }
        if info["sync"] as? Bool == true {
            lastSchedule = nil
            sentImages.removeAll()
            sentAnimations.removeAll()
            await WorkoutReminders.shared.refresh()
        }
        // Send images only after the watch applies the matching context. File transfers and context
        // delivery otherwise have no cross-channel ordering guarantee.
        if info["syncImages"] as? String == epoch.uuidString, let schedule = lastSchedule, let context,
           let sessions = try? context.fetch(FetchDescriptor<ScheduledSession>()) {
            transferImages(for: schedule, sessions: sessions.filter { $0.isAccessible(to: accountID) })
        }
        guard let data = info[WatchWorkoutWire.command] as? Data,
              let command = try? JSONDecoder().decode(WatchWorkoutCommand.self, from: data), let context else { return }
        // Keep a bounded acknowledgement journal; command sequences also protect older retries.
        var receipts = (defaults.data(forKey: "watch.receipts").flatMap {
            try? JSONDecoder().decode([WatchCommandReceipt].self, from: $0)
        }) ?? []
        let receipt: WatchCommandReceipt
        if let previous = receipts.first(where: { $0.id == command.id }) {
            receipt = previous
        } else {
            do {
                try WatchWorkoutSync.apply(command, accountID: accountID, epoch: epoch, context: context)
                receipt = WatchCommandReceipt(id: command.id, accepted: true, message: nil)
            } catch {
                receipt = WatchCommandReceipt(id: command.id, accepted: false, message: error.localizedDescription)
            }
            receipts.append(receipt)
            defaults.set(try? JSONEncoder().encode(Array(receipts.suffix(256))), forKey: "watch.receipts")
        }
        if let receiptData = try? JSONEncoder().encode(receipt) {
            connection?.transferUserInfo([WatchWorkoutWire.receipt: receiptData])
        }
        await WorkoutReminders.shared.refresh()
    }

    private func setReminderOwnership(_ value: Bool) {
        handlesReminders = value
        if !value { confirmedReminderDates.removeAll() }
        defaults.set(value, forKey: "watch.handlesReminders")
    }

    func ownsReminder(for session: ScheduledSession) -> Bool {
        guard handlesReminders, let id = session.reminderID else { return false }
        return confirmedReminderDates[id] == session.scheduledDate
    }

    nonisolated func session(_ session: WCSession, activationDidCompleteWith activationState: WCSessionActivationState, error: Error?) {
        Task { @MainActor in
            self.isInstalled = session.isPaired && session.isWatchAppInstalled
            self.setReminderOwnership(false)
            self.lastSchedule = nil
            await WorkoutReminders.shared.refresh()
        }
    }
    nonisolated func sessionDidBecomeInactive(_ session: WCSession) {}
    nonisolated func sessionDidDeactivate(_ session: WCSession) {
        Task { @MainActor in
            self.setReminderOwnership(false)
            self.lastSchedule = nil
            self.sentImages.removeAll()
            self.sentAnimations.removeAll()
            session.activate()
        }
    }
    nonisolated func sessionWatchStateDidChange(_ session: WCSession) {
        Task { @MainActor in
            self.isInstalled = session.isPaired && session.isWatchAppInstalled
            if !self.isInstalled { self.setReminderOwnership(false) }
            await WorkoutReminders.shared.refresh()
        }
    }
    nonisolated func session(_ session: WCSession, didReceiveUserInfo userInfo: [String: Any]) {
        Task { @MainActor in await self.receive(userInfo) }
    }
    nonisolated func session(_ session: WCSession, didReceiveMessage message: [String: Any]) {
        Task { @MainActor in await self.receive(message) }
    }
    nonisolated func session(_ session: WCSession, didFinish fileTransfer: WCSessionFileTransfer, error: Error?) {
        Task { @MainActor in
            if error != nil, let key = fileTransfer.file.metadata?["imageKey"] as? String {
                self.sentImages.remove(key)
            }
            if error != nil, let key = fileTransfer.file.metadata?["animationKey"] as? String {
                self.sentAnimations.remove(key)
            }
            try? FileManager.default.removeItem(at: fileTransfer.file.fileURL)
        }
    }
}
