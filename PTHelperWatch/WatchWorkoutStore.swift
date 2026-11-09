import Foundation
import Observation
import WatchConnectivity
import WatchKit
import UserNotifications
internal import Combine

nonisolated struct WatchActiveWorkout: Codable {
    let workout: WatchScheduledWorkout
    let accountID: UUID
    let epoch: UUID
    let runID: UUID
    var sequence = 0
    var player: RoutinePlayer
    var saved = false
    var invalidated = false
}

@Observable @MainActor final class WatchWorkoutStore: NSObject, WCSessionDelegate, UNUserNotificationCenterDelegate, WKExtendedRuntimeSessionDelegate {
    static let shared = WatchWorkoutStore()
    private(set) var schedule: WatchSchedule?
    private(set) var active: WatchActiveWorkout?
    private(set) var pending: [WatchWorkoutCommand] = []
    private(set) var remindersOn = UserDefaults.standard.bool(forKey: "watch.remindersOn")
    private(set) var notificationDenied = false
    private(set) var errorMessage: String?
    private(set) var imageRevision = 0
    @ObservationIgnored private var generatedCache: [String: ExerciseAnimation] = [:]
    private var snoozes: [UUID: Date] = [:]
    private var timer: AnyCancellable?
    private var clock = WatchWorkoutClock()
    private var runtime: WKExtendedRuntimeSession?
    private var notificationTask: Task<Void, Never>?
    private var notificationRevision = 0
    private let defaults = UserDefaults.standard
    private let center = UNUserNotificationCenter.current()
    private var connection: WCSession? { WCSession.isSupported() ? .default : nil }
    private var settings = WorkoutSettings()

    private override init() {
        schedule = Self.read(WatchSchedule.self, key: "watch.schedule")
        active = Self.read(WatchActiveWorkout.self, key: "watch.active")
        pending = Self.read([WatchWorkoutCommand].self, key: "watch.pending") ?? []
        snoozes = Self.read([UUID: Date].self, key: "watch.snoozes") ?? [:]
        super.init()
        active?.player.pause()
        center.delegate = self
        center.setNotificationCategories([UNNotificationCategory(identifier: WatchWorkoutWire.category,
            actions: [UNNotificationAction(identifier: WatchWorkoutWire.start, title: "Start Workout", options: [.foreground]),
                      UNNotificationAction(identifier: WatchWorkoutWire.snooze, title: "Snooze 9 Minutes")],
            intentIdentifiers: [], options: [])])
        connection?.delegate = self
        connection?.activate()
        timer = Timer.publish(every: 0.25, on: .main, in: .common).autoconnect().sink { [weak self] date in
            self?.tick(now: date)
        }
        refreshNotifications()
    }

    private static func read<T: Decodable>(_ type: T.Type, key: String) -> T? {
        UserDefaults.standard.data(forKey: key).flatMap { try? JSONDecoder().decode(type, from: $0) }
    }
    private func persist() {
        defaults.set(try? JSONEncoder().encode(schedule), forKey: "watch.schedule")
        defaults.set(try? JSONEncoder().encode(active), forKey: "watch.active")
        defaults.set(try? JSONEncoder().encode(pending), forKey: "watch.pending")
        defaults.set(try? JSONEncoder().encode(snoozes), forKey: "watch.snoozes")
    }

    func refresh() {
        guard connection?.activationState == .activated else { return }
        if connection?.isReachable == true { connection?.sendMessage(["sync": true], replyHandler: nil) }
        else { connection?.transferUserInfo(["sync": true]) }
        flushPending()
        refreshNotifications()
    }

    func setReminders(_ enabled: Bool) async {
        do {
            if enabled {
                let allowed = try await center.requestAuthorization(options: [.alert, .sound])
                notificationDenied = !allowed
                guard allowed else { return }
            }
            remindersOn = enabled
            defaults.set(enabled, forKey: "watch.remindersOn")
            refreshNotifications()
        } catch { errorMessage = "Couldn’t enable reminders. Please try again." }
    }

    func start(_ workout: WatchScheduledWorkout) {
        if active != nil { errorMessage = "Finish or save your current workout first."; return }
        let isHandoff = workout.phoneInProgress && workout.phoneCheckpoint != nil
        guard let schedule, let accountID = schedule.accountID,
              schedule.sessions.contains(where: { $0.id == workout.id && $0 == workout }),
              !workout.dismissed,
              !workout.phoneInProgress || isHandoff else {
            errorMessage = "This workout is already in progress or has changed. Check your iPhone."; return
        }
        var player: RoutinePlayer
        if let checkpoint = workout.phoneCheckpoint, checkpoint.exercises == workout.plans, !checkpoint.finished {
            player = checkpoint.restored()
        } else {
            player = RoutinePlayer(exercises: workout.plans)
            player.resume()
        }
        active = WatchActiveWorkout(workout: workout, accountID: accountID, epoch: schedule.epoch,
                                    runID: UUID(), player: player)
        errorMessage = nil
        enqueue(.start)
        clock.reset()
        startRuntime()
        removeReminder(workout.id)
        refreshNotifications()
    }

    func pause() {
        tick(now: Date())
        active?.player.pause()
        clock.reset()
        if active?.player.finished == false { enqueue(.progress) }
        persist()
    }
    func resume() {
        guard active?.invalidated == false else { return }
        active?.player.resume()
        clock.reset()
        startRuntime()
        persist()
    }
    func finishSet() {
        tick(now: Date())
        active?.player.finishRepSet(settings: settings)
        phaseChanged()
    }
    func next() {
        active?.player.startNext()
        clock.reset()
        phaseChanged()
    }
    func addRest() { active?.player.addRest(); persist() }
    func skip(reason: String) {
        tick(now: Date())
        active?.player.deferExercise(snooze: false, reason: reason, settings: settings)
        phaseChanged()
    }
    func end() { active?.player.end(); runtime?.invalidate(); runtime = nil; persist() }
    func save() {
        guard active?.player.finished == true, active?.invalidated == false else { return }
        active?.saved = true
        enqueue(.finish)
        runtime?.invalidate()
        runtime = nil
    }
    func closeReview() {
        guard active?.saved == true, !pending.contains(where: { $0.action == .finish && $0.runID == active?.runID }) else { return }
        active = nil
        persist()
    }
    func discard() {
        // Explicit discard is offered only after rejected synchronization; never silently loses work.
        guard active?.invalidated == true else { return }
        active = nil
        errorMessage = nil
        persist()
    }

    private func tick(now: Date) {
        guard var run = active, run.player.isRunning else { return }
        let before = run.player
        clock.advance(&run.player, now: now, settings: settings)
        guard before != run.player else { return }
        active = run
        persist()
        if before.phase != run.player.phase || before.currentIndex != run.player.currentIndex
            || before.currentResult?.completedSteps != run.player.currentResult?.completedSteps { phaseChanged() }
    }
    private func phaseChanged() {
        WKInterfaceDevice.current().play(active?.player.finished == true ? .success : .click)
        if active?.player.finished == true { runtime?.invalidate(); runtime = nil }
        enqueue(.progress)
    }

    func snooze(_ workout: WatchScheduledWorkout, now: Date = Date()) {
        guard let schedule, let accountID = schedule.accountID, schedule.remindersEnabled,
              !workout.dismissed, !workout.phoneInProgress, active?.workout.id != workout.id else { return }
        snoozes[workout.id] = now.addingTimeInterval(WatchWorkoutWire.snoozeSeconds)
        let command = WatchWorkoutCommand(accountID: accountID, epoch: schedule.epoch, sessionID: workout.id,
            scheduledDate: workout.scheduledDate, plans: workout.plans, exerciseIDs: workout.exercises.map(\.sourceID),
            action: .snooze, date: now, runID: nil, sequence: 0, player: nil)
        pending.append(command)
        persist()
        send(command)
        removeReminder(workout.id)
        refreshNotifications()
    }

    private func enqueue(_ action: WatchWorkoutCommand.Action) {
        guard var run = active else { return }
        run.sequence += 1
        active = run
        let command = WatchWorkoutCommand(accountID: run.accountID, epoch: run.epoch, sessionID: run.workout.id,
            scheduledDate: run.workout.scheduledDate, plans: run.workout.plans,
            exerciseIDs: run.workout.exercises.map(\.sourceID), action: action, date: Date(), runID: run.runID,
            sequence: run.sequence, player: run.player.restored())
        pending.append(command)
        persist() // Journal before submitting to WatchConnectivity; survives offline use and termination.
        send(command)
    }
    private func send(_ command: WatchWorkoutCommand) {
        guard connection?.activationState == .activated,
              let data = try? JSONEncoder().encode(command) else { return }
        let queued = connection?.outstandingUserInfoTransfers.contains { ($0.userInfo[WatchWorkoutWire.command] as? Data) == data } ?? false
        if !queued { connection?.transferUserInfo([WatchWorkoutWire.command: data]) }
    }
    private func flushPending() { for command in pending { send(command) } }

    private func apply(_ updated: WatchSchedule) {
        guard updated.version == 1 else { return }
        if let schedule, updated.generatedAt < schedule.generatedAt { return }
        if schedule?.epoch != updated.epoch || schedule?.accountID != updated.accountID {
            active = nil
            pending.removeAll()
            snoozes.removeAll()
            runtime?.invalidate()
            runtime = nil
            connection?.outstandingUserInfoTransfers.forEach { $0.cancel() }
            generatedCache.removeAll()
            imageRevision += 1
            if let urls = try? FileManager.default.contentsOfDirectory(at: imageDirectory, includingPropertiesForKeys: nil) {
                urls.forEach { try? FileManager.default.removeItem(at: $0) }
            }
            errorMessage = nil
        }
        schedule = updated
        if var run = active, !run.player.finished {
            let current = updated.sessions.first { $0.id == run.workout.id }
            if current == nil || current?.plans != run.workout.plans
                || current?.exercises.map(\.sourceID) != run.workout.exercises.map(\.sourceID)
                || current?.scheduledDate != run.workout.scheduledDate || current?.phoneInProgress == true {
                run.player.pause()
                run.invalidated = true
                active = run
                errorMessage = "This workout changed on your iPhone. Your watch progress has been kept for review."
            }
        }
        for workout in updated.sessions {
            if workout.snoozedUntil == snoozes[workout.id] { snoozes.removeValue(forKey: workout.id) }
        }
        snoozes = snoozes.filter { id, _ in updated.sessions.contains { $0.id == id && !$0.dismissed } }
        persist()
        refreshNotifications()
        if updated.sessions.flatMap(\.exercises).contains(where: { $0.imageKey != nil || $0.generatedAnimationKey != nil }) {
            connection?.transferUserInfo(["syncImages": updated.epoch.uuidString])
        }
    }

    private func receive(_ info: [String: Any]) {
        if let data = info[WatchWorkoutWire.schedule] as? Data,
           let schedule = try? JSONDecoder().decode(WatchSchedule.self, from: data) { apply(schedule) }
        if let data = info[WatchWorkoutWire.receipt] as? Data,
           let receipt = try? JSONDecoder().decode(WatchCommandReceipt.self, from: data),
           let command = pending.first(where: { $0.id == receipt.id }) {
            pending.removeAll { $0.id == receipt.id }
            if !receipt.accepted {
                errorMessage = receipt.message
                if command.runID == active?.runID { active?.player.pause(); active?.invalidated = true; active?.saved = false }
                if command.action == .snooze { snoozes.removeValue(forKey: command.sessionID) }
            }
            persist()
            refreshNotifications()
        }
    }

    private func removeReminder(_ id: UUID) {
        center.removePendingNotificationRequests(withIdentifiers: [WatchWorkoutWire.identifier(id)])
        center.removeDeliveredNotifications(withIdentifiers: [WatchWorkoutWire.identifier(id)])
    }
    private func refreshNotifications() {
        notificationRevision += 1
        guard notificationTask == nil else { return }
        notificationTask = Task { [weak self] in
            guard let self else { return }
            repeat {
                let revision = notificationRevision
                await reconcileNotifications()
                if revision == notificationRevision { break }
            } while true
            notificationTask = nil
        }
    }
    private func reconcileNotifications() async {
        let revision = notificationRevision
        let snapshot = schedule
        let authorization = await center.notificationSettings().authorizationStatus
        notificationDenied = authorization == .denied
        let allowed = authorization == .authorized || authorization == .provisional
        let ownsReminders = remindersOn && allowed && snapshot?.accountID != nil
        let enabled = ownsReminders && snapshot?.remindersEnabled == true
        let pendingRequests = await center.pendingNotificationRequests()
        let delivered = await center.deliveredNotifications()
        guard revision == notificationRevision else { return }
        let available = enabled ? (snapshot?.sessions ?? []).filter {
            !$0.dismissed && !$0.phoneInProgress && $0.id != active?.workout.id
        } : []
        let valid = Set(available.map { WatchWorkoutWire.identifier($0.id) })
        let upcoming = available.map { ($0, snoozes[$0.id] ?? $0.reminderDate) }.filter { $0.1 > Date() }.sorted { $0.1 < $1.1 }
        let others = pendingRequests.filter { !$0.identifier.hasPrefix(WatchWorkoutWire.prefix) }.count
        let selected = Array(upcoming.prefix(max(0, 64 - others)))
        let planned = Set(selected.map { WatchWorkoutWire.identifier($0.0.id) })
        center.removePendingNotificationRequests(withIdentifiers: pendingRequests.filter {
            $0.identifier.hasPrefix(WatchWorkoutWire.prefix) && !planned.contains($0.identifier)
        }.map(\.identifier))
        center.removeDeliveredNotifications(withIdentifiers: delivered.filter {
            let request = $0.request
            guard request.identifier.hasPrefix(WatchWorkoutWire.prefix) else { return false }
            return !valid.contains(request.identifier) || !available.contains {
                WatchWorkoutWire.identifier($0.id) == request.identifier
                    && $0.scheduledDate.timeIntervalSince1970 == request.content.userInfo["scheduled_at"] as? Double
            }
        }.map { $0.request.identifier })
        var succeeded = true
        for (workout, date) in selected {
            guard revision == notificationRevision else { return }
            let id = WatchWorkoutWire.identifier(workout.id)
            if pendingRequests.contains(where: { $0.identifier == id
                && $0.content.userInfo["fire_at"] as? Double == date.timeIntervalSince1970
                && $0.content.userInfo["scheduled_at"] as? Double == workout.scheduledDate.timeIntervalSince1970 }) { continue }
            let content = UNMutableNotificationContent()
            content.title = "Time for your workout"
            content.body = "Start your scheduled exercises or snooze for 9 minutes."
            content.sound = .default
            content.categoryIdentifier = WatchWorkoutWire.category
            content.userInfo = ["session_id": workout.id.uuidString,
                "scheduled_at": workout.scheduledDate.timeIntervalSince1970, "fire_at": date.timeIntervalSince1970]
            let trigger = UNCalendarNotificationTrigger(dateMatching: Calendar.current.dateComponents(
                [.year, .month, .day, .hour, .minute, .second, .timeZone], from: date), repeats: false)
            do { try await center.add(UNNotificationRequest(identifier: id, content: content, trigger: trigger)) }
            catch { succeeded = false; errorMessage = "Some watch reminders couldn’t be scheduled. Try syncing again." }
        }
        if revision == notificationRevision, let snapshot, connection?.activationState == .activated {
            connection?.transferUserInfo(["reminderOwner": snapshot.epoch.uuidString,
                "scheduleID": snapshot.deliveryID.uuidString, "ready": ownsReminders && succeeded])
        }
    }

    func workout(for request: UNNotificationRequest) -> WatchScheduledWorkout? {
        guard schedule?.remindersEnabled == true,
              let id = request.content.userInfo["session_id"] as? String else { return nil }
        return schedule?.sessions.first { $0.id.uuidString == id && !$0.dismissed && !$0.phoneInProgress
            && request.identifier == WatchWorkoutWire.identifier($0.id)
            && request.content.userInfo["scheduled_at"] as? Double == $0.scheduledDate.timeIntervalSince1970 }
    }

    private var imageDirectory: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("WatchDemonstrations", isDirectory: true)
    }
    func imageURL(key: String) -> URL? {
        guard (key as NSString).lastPathComponent == key,
              UUID(uuidString: (key as NSString).deletingPathExtension) != nil else { return nil }
        return imageDirectory.appendingPathComponent(key)
    }
    func generatedAnimation(key: String) -> ExerciseAnimation? {
        guard GeneratedAnimationPayload.isValidKey(key),
              schedule?.sessions.flatMap(\.exercises).contains(where: { $0.generatedAnimationKey == key }) == true,
              let url = imageURL(key: key) else { return nil }
        if let cached = generatedCache[key] { return cached }
        guard let info = try? FileManager.default.attributesOfItem(atPath: url.path),
              let size = info[.size] as? NSNumber, size.intValue <= GeneratedAnimationPayload.maximumBytes,
              let data = try? Data(contentsOf: url), let payload = try? GeneratedAnimationPayload.decode(data),
              let safeData = try? payload.encoded(),
              let animation = try? JSONDecoder().decode(ExerciseAnimation.self, from: safeData) else { return nil }
        if generatedCache.count >= 3, let oldest = generatedCache.keys.first {
            generatedCache.removeValue(forKey: oldest)
        }
        generatedCache[key] = animation
        return animation
    }

    private func receiveFile(url: URL, metadata: [String: Any]) {
        if let key = metadata["animationKey"] as? String {
            guard GeneratedAnimationPayload.acceptsTransfer(key: key,
                account: metadata["accountID"] as? String, epoch: metadata["epoch"] as? String, schedule: schedule),
                  let destination = imageURL(key: key) else { return }
            do {
                let info = try FileManager.default.attributesOfItem(atPath: url.path)
                guard let size = info[.size] as? NSNumber, size.intValue <= GeneratedAnimationPayload.maximumBytes else { return }
                let data = try Data(contentsOf: url)
                _ = try GeneratedAnimationPayload.decode(data)
                try FileManager.default.createDirectory(at: imageDirectory, withIntermediateDirectories: true)
                try data.write(to: destination, options: [.atomic, .completeFileProtection])
                generatedCache[key] = nil
                imageRevision += 1
            } catch { errorMessage = "An exercise animation couldn’t sync. Try syncing again." }
            return
        }
        guard metadata["accountID"] as? String == schedule?.accountID?.uuidString,
              metadata["epoch"] as? String == schedule?.epoch.uuidString,
              let key = metadata["imageKey"] as? String,
              schedule?.sessions.flatMap(\.exercises).contains(where: { $0.imageKey == key }) == true,
              let destination = imageURL(key: key) else { return }
        do {
            try FileManager.default.createDirectory(at: imageDirectory, withIntermediateDirectories: true)
            let data = try Data(contentsOf: url)
            guard data.count <= 1_024_000 else { return }
            try data.write(to: destination, options: [.atomic, .completeFileProtection])
            imageRevision += 1
        } catch { errorMessage = "An exercise image couldn’t sync. Try syncing again." }
    }

    private func startRuntime() {
        guard runtime == nil || runtime?.state == .invalid else { return }
        let session = WKExtendedRuntimeSession()
        session.delegate = self
        runtime = session
        session.start()
    }
    nonisolated func extendedRuntimeSessionDidStart(_ extendedRuntimeSession: WKExtendedRuntimeSession) {}
    nonisolated func extendedRuntimeSessionWillExpire(_ extendedRuntimeSession: WKExtendedRuntimeSession) {
        Task { @MainActor in self.pause(); self.errorMessage = "Workout paused. Open PTHelper to continue." }
    }
    nonisolated func extendedRuntimeSession(_ extendedRuntimeSession: WKExtendedRuntimeSession,
        didInvalidateWith reason: WKExtendedRuntimeSessionInvalidationReason, error: Error?) {
        Task { @MainActor in
            guard self.runtime === extendedRuntimeSession else { return }
            self.runtime = nil
            if self.active?.player.isRunning == true { self.pause() }
        }
    }
    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        Task { @MainActor in completionHandler(self.workout(for: notification.request) == nil ? [] : [.banner, .sound]) }
    }
    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
        withCompletionHandler completionHandler: @escaping () -> Void) {
        Task { @MainActor in
            if let workout = self.workout(for: response.notification.request) {
                if response.actionIdentifier == WatchWorkoutWire.snooze { self.snooze(workout) }
                else if response.actionIdentifier == WatchWorkoutWire.start || response.actionIdentifier == UNNotificationDefaultActionIdentifier { self.start(workout) }
            } else { self.errorMessage = "This reminder is out of date. Sync your watch with your iPhone." }
            await self.notificationTask?.value
            completionHandler()
        }
    }
    nonisolated func session(_ session: WCSession, activationDidCompleteWith activationState: WCSessionActivationState, error: Error?) {
        Task { @MainActor in
            self.receive(session.receivedApplicationContext)
            self.refresh()
        }
    }
    nonisolated func session(_ session: WCSession, didReceiveApplicationContext applicationContext: [String: Any]) {
        Task { @MainActor in self.receive(applicationContext) }
    }
    nonisolated func session(_ session: WCSession, didReceiveUserInfo userInfo: [String: Any]) {
        Task { @MainActor in self.receive(userInfo) }
    }
    nonisolated func session(_ session: WCSession, didReceive file: WCSessionFile) {
        // WC deletes its temporary file as soon as this callback returns. Copy before hopping actors.
        let temporary = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        do { try FileManager.default.copyItem(at: file.fileURL, to: temporary) } catch { return }
        let metadata = file.metadata ?? [:]
        Task { @MainActor in
            self.receiveFile(url: temporary, metadata: metadata)
            try? FileManager.default.removeItem(at: temporary)
        }
    }
}
