import Foundation

nonisolated struct ClinicalClinic: Codable, Identifiable {
    let id: UUID
    let name: String
    let time_zone: String
}
nonisolated struct ClinicalIdentityResponse: Decodable {
    struct Identity: Decodable { let id: UUID; let email: String; let aal: String }
    let user: Identity
    let clinics: [ClinicalClinic]
}
nonisolated struct ClinicalPatientResponse: Decodable {
    struct Patient: Decodable { let id: UUID; let name: String; let status: String }
    let patients: [Patient]
}
nonisolated struct ClinicalPrescription: Codable {
    struct Item: Codable {
        let exerciseId: String
        let name: String
        let instructions: String
        let animationKey: String?
        let sets: Int
        let reps: Int
        let seconds: Int
        let perSide: Bool
        let rest: Int
        let notes: String
    }
    let name: String
    let items: [Item]
}
nonisolated struct ClinicalAssignment: Codable, Identifiable {
    let id: UUID
    let patient_id: UUID
    let version_id: UUID
    let status: String
    let time_zone: String
    let notes: String
    let snapshot: ClinicalPrescription
}
nonisolated struct ClinicalOccurrence: Codable, Identifiable {
    let id: UUID
    let assignment_id: UUID
    let patient_id: UUID
    let due_at: Date
    let cancelled: Bool
}
nonisolated struct ClinicalRemoteResult: Codable {
    let id: UUID
    let assignment_id: UUID
    let occurrence_id: UUID?
    let performed_at: Date
    let revision: Int
    let result: ClinicalSubmission.Results
}
nonisolated struct ClinicalSnapshot: Codable {
    let clinicId: UUID
    let patientId: UUID
    let cursor: String
    let assignments: [ClinicalAssignment]
    let occurrences: [ClinicalOccurrence]
    let results: [ClinicalRemoteResult]
    let serverTime: Date
}
nonisolated struct ClinicalSubmission: Codable, Equatable {
    struct Results: Codable, Equatable { let items: [Item] }
    struct Item: Codable, Equatable {
        struct Event: Codable, Equatable {
            let action: String; let reason: String; let completedSteps: Int; let activeSeconds: Int
        }
        let outcome: String
        let completedSteps: Int
        let activeSeconds: Int
        let pain: Int?
        let notes: String
        let reason: String
        let history: [Event]
        init(_ value: WorkoutResult) {
            outcome = value.outcome == .active ? "Partial" : value.outcome.rawValue
            completedSteps = value.completedSteps; activeSeconds = value.activeSeconds
            pain = value.painWasReported == true ? value.painLevel : nil
            notes = value.notes; reason = value.reason
            history = value.history.map { Event(action: $0.action, reason: $0.reason, completedSteps: $0.completedSteps, activeSeconds: $0.activeSeconds) }
        }
    }
    let id: UUID
    let patientId: UUID
    let assignmentId: UUID
    let versionId: UUID
    let occurrenceId: UUID?
    let source: String
    let performedAt: Date
    let revision: Int
    let result: Results
}
nonisolated enum ClinicalJSON {
    static func encoder() -> JSONEncoder {
        let encoder = JSONEncoder(); encoder.dateEncodingStrategy = .iso8601
        // The API requires explicit nulls for missing pain and occurrence; custom encoding below handles them.
        return encoder
    }
    static func decoder() -> JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .custom { value in
            let text = try value.singleValueContainer().decode(String.self)
            let formatter = ISO8601DateFormatter()
            formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
            if let date = formatter.date(from: text) { return date }
            formatter.formatOptions = [.withInternetDateTime]
            if let date = formatter.date(from: text) { return date }
            throw DecodingError.dataCorruptedError(in: try value.singleValueContainer(), debugDescription: "Invalid clinical date")
        }
        return decoder
    }
}
extension ClinicalSubmission {
    nonisolated func encode(to encoder: Encoder) throws {
        enum Keys: String, CodingKey { case id, patientId, assignmentId, versionId, occurrenceId, source, performedAt, revision, result }
        var c = encoder.container(keyedBy: Keys.self)
        try c.encode(id, forKey: .id); try c.encode(patientId, forKey: .patientId)
        try c.encode(assignmentId, forKey: .assignmentId); try c.encode(versionId, forKey: .versionId)
        try c.encode(occurrenceId, forKey: .occurrenceId); try c.encode(source, forKey: .source)
        try c.encode(performedAt, forKey: .performedAt); try c.encode(revision, forKey: .revision); try c.encode(result, forKey: .result)
    }
}
extension ClinicalSubmission.Item {
    nonisolated func encode(to encoder: Encoder) throws {
        enum Keys: String, CodingKey { case outcome, completedSteps, activeSeconds, pain, notes, reason, history }
        var c = encoder.container(keyedBy: Keys.self)
        try c.encode(outcome, forKey: .outcome); try c.encode(completedSteps, forKey: .completedSteps)
        try c.encode(activeSeconds, forKey: .activeSeconds); try c.encode(pain, forKey: .pain)
        try c.encode(notes, forKey: .notes); try c.encode(reason, forKey: .reason); try c.encode(history, forKey: .history)
    }
}
