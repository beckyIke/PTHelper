import Foundation
import SwiftData

enum ClinicalQueue {
    struct Change {
        let upload: ClinicalUpload
        let inserted: Bool
        let previousPayload: Data
        let previousRevision: Int
        let session: ScheduledSession
        let sessionRevision: Int?
        let sessionSubmission: Data?
        func undo(context: ModelContext) {
            if inserted { context.delete(upload) }
            else { upload.payload = previousPayload; upload.revision = previousRevision }
            session.clinicalRevision = sessionRevision; session.clinicalLastSubmission = sessionSubmission
        }
    }
    /// Called inside the workout's save transaction. Local/guest workouts never enter this queue.
    static func prepare(_ player: RoutinePlayer, session: ScheduledSession, context: ModelContext, performedAt: Date) throws -> Change? {
        guard let routine = session.routine, let assignmentID = routine.clinicalAssignmentID else { return nil }
        guard let patientID = routine.clinicalPatientID, let versionID = routine.clinicalVersionID,
              routine.clinicalClinicID != nil, let sessionID = session.clinicalSessionID else {
            throw WorkoutRecorder.RecordingError.changedRoutine
        }
        let result = ClinicalSubmission.Results(items: player.results.map(ClinicalSubmission.Item.init))
        if let data = session.clinicalLastSubmission,
           let previous = try? ClinicalJSON.decoder().decode(ClinicalSubmission.self, from: data), previous.result == result { return nil }
        let pending = try context.fetch(FetchDescriptor<ClinicalUpload>()).filter { $0.sessionID == sessionID }
            .max { $0.revision < $1.revision }
        // A revision already sent (including a lost response) stays immutable. Unsent edits can replace it.
        let canReplace = pending?.state == "pending"
        let revision = canReplace ? pending!.revision : (session.clinicalRevision ?? 0) + 1
        let submission = ClinicalSubmission(id: sessionID, patientId: patientID, assignmentId: assignmentID,
            versionId: versionID, occurrenceId: session.clinicalOccurrenceID, source: session.clinicalSource ?? "manual",
            performedAt: performedAt, revision: revision, result: result)
        let data = try ClinicalJSON.encoder().encode(submission)
        let upload: ClinicalUpload
        if canReplace, let pending { upload = pending }
        else { upload = ClinicalUpload(sessionID: sessionID, payload: data, revision: revision); context.insert(upload) }
        let change = Change(upload: upload, inserted: !canReplace, previousPayload: upload.payload,
            previousRevision: upload.revision, session: session, sessionRevision: session.clinicalRevision, sessionSubmission: session.clinicalLastSubmission)
        upload.payload = data; upload.revision = revision
        session.clinicalRevision = revision; session.clinicalLastSubmission = data
        return change
    }
}
