import Foundation
import SwiftData

enum ClinicalStore {
    static let schema = Schema([Exercise.self, Routine.self, RoutineExercise.self, ScheduledSession.self,
                                ExerciseLog.self, ClinicalUpload.self, ClinicalSyncState.self])
    static func open(userID: UUID, clinicID: UUID, root: URL? = nil) throws -> ModelContainer {
        let base = try root ?? FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
        var directory = base.appendingPathComponent("Clinical", isDirectory: true)
            .appendingPathComponent(userID.uuidString, isDirectory: true).appendingPathComponent(clinicID.uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true,
            attributes: [.protectionKey: FileProtectionType.complete])
        var values = URLResourceValues(); values.isExcludedFromBackup = true
        try directory.setResourceValues(values)
        let config = ModelConfiguration("Clinical", schema: schema, url: directory.appendingPathComponent("care.store"), cloudKitDatabase: .none)
        return try ModelContainer(for: schema, configurations: config)
    }
    static func merge(_ snapshot: ClinicalSnapshot, userID: UUID, clinicID: UUID, patientID: UUID, context: ModelContext) throws {
        guard snapshot.clinicId == clinicID, snapshot.patientId == patientID,
              snapshot.assignments.allSatisfy({ $0.patient_id == patientID }),
              snapshot.occurrences.allSatisfy({ $0.patient_id == patientID }) else { throw ClinicalError.unauthorized }
        let routines = try context.fetch(FetchDescriptor<Routine>())
        var byAssignment = Dictionary(uniqueKeysWithValues: routines.compactMap { r in r.clinicalAssignmentID.map { ($0,r) } })
        for assignment in snapshot.assignments {
            let routine: Routine
            if let existing = byAssignment[assignment.id] {
                guard existing.clinicalVersionID == assignment.version_id else { throw ClinicalError.changedPrescription }
                routine = existing
            } else {
                routine = Routine(name: assignment.snapshot.name); routine.ownerID = userID
                routine.clinicalClinicID = clinicID; routine.clinicalPatientID = patientID
                routine.clinicalAssignmentID = assignment.id; routine.clinicalVersionID = assignment.version_id
                routine.clinicalTimeZone = assignment.time_zone; context.insert(routine)
                for (index,item) in assignment.snapshot.items.enumerated() {
                    let exercise = Exercise(name: item.name, description: item.instructions,
                        category: "Clinic exercise", bodyPart: "", defaultSets: item.sets, defaultReps: item.reps,
                        defaultDurationSeconds: item.seconds, notes: item.notes, isCustom: item.animationKey == nil)
                    exercise.ownerID = userID; context.insert(exercise)
                    let re = RoutineExercise(exercise: exercise, sets: item.sets, reps: item.reps,
                        durationSeconds: item.seconds, order: index, notes: item.notes, perSide: item.perSide)
                    re.prescribedRestSeconds = item.rest; re.routine = routine; context.insert(re)
                }
                byAssignment[assignment.id] = routine
            }
            routine.clinicalStatus = assignment.status
        }
        // Missing records are locked rather than silently moved into local ownership or deleted with unsent work.
        let present = Set(snapshot.assignments.map(\.id))
        for routine in routines where !present.contains(routine.clinicalAssignmentID ?? UUID()) { routine.clinicalStatus = "revoked" }
        let sessions = try context.fetch(FetchDescriptor<ScheduledSession>())
        var byOccurrence = Dictionary(uniqueKeysWithValues: sessions.compactMap { s in s.clinicalOccurrenceID.map { ($0,s) } })
        for occurrence in snapshot.occurrences {
            guard let routine = byAssignment[occurrence.assignment_id] else { throw ClinicalError.changedPrescription }
            let session: ScheduledSession
            if let existing = byOccurrence[occurrence.id] { session = existing }
            else { session = ScheduledSession(routine: routine, scheduledDate: occurrence.due_at)
                session.clinicalOccurrenceID = occurrence.id; context.insert(session); byOccurrence[occurrence.id] = session }
            session.clinicalCancelled = occurrence.cancelled
        }
        for remote in snapshot.results {
            guard let routine = byAssignment[remote.assignment_id] else { throw ClinicalError.changedPrescription }
            let session = sessions.first(where: { $0.clinicalSessionID == remote.id })
                ?? remote.occurrence_id.flatMap { byOccurrence[$0] }
                ?? ScheduledSession(routine: routine, scheduledDate: remote.performed_at)
            if session.modelContext == nil { context.insert(session) }
            // Preserve in-progress attempts from this device when another device already fulfilled the occurrence.
            if session.workoutCheckpoint != nil, session.clinicalSessionID != remote.id { continue }
            session.clinicalSessionID = remote.id; session.isCompleted = true; session.completedAt = remote.performed_at
            session.clinicalSyncedRevision = max(session.clinicalSyncedRevision ?? 0, remote.revision)
        }
        let states = try context.fetch(FetchDescriptor<ClinicalSyncState>())
        if let state = states.first { state.cursor = snapshot.cursor; state.synchronizedAt = Date() }
        else { context.insert(ClinicalSyncState(patientID: patientID, clinicID: clinicID, cursor: snapshot.cursor, synchronizedAt: Date())) }
        try context.save()
    }
}
enum ClinicalError: LocalizedError {
    case unconfigured, unauthorized, changedPrescription, server(Int), invalidResponse
    var errorDescription: String? {
        switch self {
        case .unconfigured: return "Clinic care is not configured for this build."
        case .unauthorized: return "Clinic access ended. Sign in again to continue."
        case .changedPrescription: return "The prescription changed. Your saved workout is retained for review."
        case .server(let code): return code == 409 ? "This report conflicts with another saved report. Your work is retained for review." : "Could not synchronize. Your work is saved on this device."
        case .invalidResponse: return "The clinical service returned an invalid response."
        }
    }
}
