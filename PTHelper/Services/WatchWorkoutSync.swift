import Foundation
import SwiftData

@MainActor enum WatchWorkoutSync {
    static func exercises(_ routine: Routine) -> [WatchExercise] {
        routine.exercises.sorted { $0.order < $1.order }.enumerated().compactMap { index, item in
            guard let exercise = item.exercise else { return nil }
            return WatchExercise(sourceID: String(describing: exercise.persistentModelID),
                plan: WorkoutExercise(id: index, name: exercise.name, sets: item.sets, reps: item.reps,
                                      seconds: item.durationSeconds, perSide: item.perSide),
                instructions: [exercise.exerciseDescription, item.notes].filter { !$0.isEmpty }.joined(separator: "\n"),
                animationName: exercise.bundledAnimation == nil ? nil : exercise.name,
                imageKey: exercise.demonstration?.fileName,
                generatedAnimationKey: exercise.generatedAnimation?.fileName)
        }
    }

    /// Rejects late/offline work for a different account, changed prescription, or simultaneous phone run.
    static func apply(_ command: WatchWorkoutCommand, accountID: UUID?, epoch: UUID,
                      context: ModelContext, now: Date = Date()) throws {
        guard command.accountID == accountID, command.epoch == epoch,
              let session = try context.fetch(FetchDescriptor<ScheduledSession>()).first(where: { $0.reminderID == command.sessionID }),
              session.isAccessible(to: accountID), session.clinicalCancelled != true,
              let routine = session.routine, routine.clinicalAssignmentID == nil,
              session.scheduledDate == command.scheduledDate else { throw SyncError.unavailable }
        let items = exercises(routine)
        guard items.map(\.plan) == command.plans, items.map(\.sourceID) == command.exerciseIDs,
              !items.isEmpty, items.count == routine.exercises.count else { throw SyncError.changed }
        if session.isCompleted {
            // Finishing again after an acknowledgement was lost must never duplicate progress logs.
            guard command.action == .finish, session.watchWorkoutRunID == command.runID else { throw SyncError.unavailable }
            return
        }
        let oldRun = session.watchWorkoutRunID
        let oldSequence = session.watchWorkoutSequence
        let oldCheckpoint = session.workoutCheckpoint
        let oldDismissed = session.reminderDismissedForDate
        let oldSnooze = session.reminderSnoozedUntil
        let oldSnoozeDate = session.reminderSnoozedForDate
        do {
            switch command.action {
            case .snooze:
                guard session.reminderDismissedForDate != session.scheduledDate,
                      session.workoutCheckpoint == nil, command.date <= now.addingTimeInterval(60) else { throw SyncError.inProgress }
                session.reminderSnoozedUntil = command.date.addingTimeInterval(WatchWorkoutWire.snoozeSeconds)
                session.reminderSnoozedForDate = session.scheduledDate
            case .start, .progress, .finish:
                guard let runID = command.runID, let player = command.player,
                      player.exercises == command.plans, player.results.count == items.count else { throw SyncError.changed }
                if session.watchWorkoutRunID == nil {
                    let isHandoff = session.workoutCheckpoint != nil
                    guard command.action == .start,
                          isHandoff || session.workoutCheckpoint == nil,
                          session.reminderDismissedForDate != session.scheduledDate else { throw SyncError.inProgress }
                    session.watchWorkoutRunID = runID
                    if isHandoff { session.workoutCheckpoint = nil }
                } else if session.watchWorkoutRunID != runID {
                    // Different run ID: allow restart but only via a .start command.
                    guard command.action == .start else { throw SyncError.inProgress }
                    session.watchWorkoutRunID = runID
                    session.watchWorkoutSequence = nil
                    session.workoutCheckpoint = nil
                }
                guard session.watchWorkoutRunID == runID else { throw SyncError.inProgress }
                guard command.sequence > (session.watchWorkoutSequence ?? -1) else { return }
                session.watchWorkoutSequence = command.sequence
                session.reminderDismissedForDate = session.scheduledDate
                session.reminderSnoozedUntil = nil
                session.reminderSnoozedForDate = nil
                session.workoutCheckpoint = try JSONEncoder().encode(player.restored())
                if command.action == .finish {
                    try WorkoutRecorder.save(player, exercises: routine.exercises.sorted { $0.order < $1.order },
                                             session: session, context: context, now: min(command.date, now))
                }
            }
            try context.save()
        } catch {
            session.watchWorkoutRunID = oldRun
            session.watchWorkoutSequence = oldSequence
            session.workoutCheckpoint = oldCheckpoint
            session.reminderDismissedForDate = oldDismissed
            session.reminderSnoozedUntil = oldSnooze
            session.reminderSnoozedForDate = oldSnoozeDate
            throw error
        }
    }

    enum SyncError: LocalizedError {
        case unavailable, changed, inProgress
        var errorDescription: String? {
            switch self {
            case .unavailable: "This scheduled workout is no longer available. Check your iPhone schedule."
            case .changed: "The routine changed on your iPhone. Your watch results have been kept for review."
            case .inProgress: "This workout was already started on another device. Your watch results have been kept for review."
            }
        }
    }
}
