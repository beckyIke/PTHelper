import Foundation
import SwiftData

/// These models are registered only in the separate protected clinical container.
@Model final class ClinicalUpload {
    var sessionID: UUID
    var payload: Data
    var revision: Int
    var state: String = "pending"
    var lastError: String? = nil
    init(sessionID: UUID, payload: Data, revision: Int) {
        self.sessionID = sessionID; self.payload = payload; self.revision = revision
    }
}
@Model final class ClinicalSyncState {
    var patientID: UUID
    var clinicID: UUID
    var cursor: String
    var synchronizedAt: Date
    init(patientID: UUID, clinicID: UUID, cursor: String, synchronizedAt: Date) {
        self.patientID = patientID; self.clinicID = clinicID; self.cursor = cursor; self.synchronizedAt = synchronizedAt
    }
}
