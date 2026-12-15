import XCTest
import SwiftData
@testable import PTHelper

@MainActor final class ClinicalIntegrationTests: XCTestCase {
    private let user = UUID(uuidString: "20000000-0000-4000-8000-000000000004")!
    private let clinic = UUID(uuidString: "10000000-0000-4000-8000-000000000001")!
    private let patient = UUID(uuidString: "30000000-0000-4000-8000-000000000001")!
    private func container() throws -> ModelContainer {
        try ModelContainer(for: ClinicalStore.schema, configurations: ModelConfiguration(schema: ClinicalStore.schema, isStoredInMemoryOnly: true))
    }
    private func makeRoutine(_ context: ModelContext, clinical: Bool = true) -> (Routine,[RoutineExercise],ScheduledSession) {
        let routine = Routine(name: "Clinical fixture")
        if clinical {
            routine.ownerID = user; routine.clinicalClinicID = clinic; routine.clinicalPatientID = patient
            routine.clinicalAssignmentID = UUID(); routine.clinicalVersionID = UUID()
            routine.clinicalStatus = "active"; routine.clinicalTimeZone = "America/Los_Angeles"
        }
        context.insert(routine)
        let exercise = Exercise(name: "Quad Sets", category: "Strength", bodyPart: "Knee")
        context.insert(exercise)
        let re = RoutineExercise(exercise: exercise, sets: 1, reps: 1)
        re.routine = routine; context.insert(re)
        let session = ScheduledSession(routine: routine, scheduledDate: Date()); context.insert(session)
        return (routine,[re],session)
    }
    private func finishedPlayer() -> RoutinePlayer {
        var player = RoutinePlayer(exercises: [WorkoutExercise(id: 0,name: "Quad Sets",sets: 1,reps: 1,seconds: 0,perSide: false)])
        player.resume()
        for _ in 0..<3 { player.tick(settings: WorkoutSettings()) }
        player.finishRepSet(settings: WorkoutSettings())
        return player
    }
    func testLocalAndGuestWorkoutsNeverEnqueueClinicalUploads() throws {
        let store = try container(); let (_,exercises,session) = makeRoutine(store.mainContext,clinical: false)
        try WorkoutRecorder.save(finishedPlayer(),exercises: exercises,session: session,context: store.mainContext)
        XCTAssertEqual(try store.mainContext.fetchCount(FetchDescriptor<ClinicalUpload>()),0)
        XCTAssertNil(session.clinicalSessionID)
    }
    func testSavingWorkAndQueueIsAtomicAndRepeatedSavesKeepOneRevision() throws {
        let store = try container();let (_,exercises,session) = makeRoutine(store.mainContext)
        let player = finishedPlayer()
        try WorkoutRecorder.save(player,exercises: exercises,session: session,context: store.mainContext)
        try WorkoutRecorder.save(player,exercises: exercises,session: session,context: store.mainContext)
        let uploads = try store.mainContext.fetch(FetchDescriptor<ClinicalUpload>())
        XCTAssertEqual(uploads.count,1);XCTAssertEqual(uploads[0].revision,1)
        let value = try ClinicalJSON.decoder().decode(ClinicalSubmission.self,from: uploads[0].payload)
        XCTAssertEqual(value.id,session.clinicalSessionID);XCTAssertEqual(value.patientId,patient)
        XCTAssertEqual(value.result.items[0].completedSteps,1);XCTAssertNil(value.result.items[0].pain)
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: uploads[0].payload) as? [String:Any])
        XCTAssertTrue(json["occurrenceId"] is NSNull)
        let rows = try XCTUnwrap((json["result"] as? [String:Any])?["items"] as? [[String:Any]])
        XCTAssertTrue(rows[0]["pain"] is NSNull)
    }
    func testUnsentEditsReplacePayloadButAttemptedRevisionsStayImmutable() throws {
        let store = try container();let (_,exercises,session) = makeRoutine(store.mainContext)
        var player = finishedPlayer()
        try WorkoutRecorder.save(player,exercises: exercises,session: session,context: store.mainContext)
        player.results[0].notes = "Unsent correction"
        try WorkoutRecorder.save(player,exercises: exercises,session: session,context: store.mainContext)
        var uploads = try store.mainContext.fetch(FetchDescriptor<ClinicalUpload>())
        XCTAssertEqual(uploads.count,1);XCTAssertEqual(uploads[0].revision,1)
        uploads[0].state = "failed";let original = uploads[0].payload
        player.results[0].painWasReported = true;player.results[0].painLevel = 0
        try WorkoutRecorder.save(player,exercises: exercises,session: session,context: store.mainContext)
        uploads = try store.mainContext.fetch(FetchDescriptor<ClinicalUpload>()).sorted { $0.revision < $1.revision }
        XCTAssertEqual(uploads.count,2);XCTAssertEqual(uploads[0].payload,original);XCTAssertEqual(uploads[1].revision,2)
        let result = try ClinicalJSON.decoder().decode(ClinicalSubmission.self,from: uploads[1].payload)
        XCTAssertEqual(result.result.items[0].pain,0)
    }
    func testProtectedStoresPersistQueueAndRemainSeparateAcrossPatientsAndClinics() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        var store: ModelContainer? = try ClinicalStore.open(userID: user,clinicID: clinic,root: root)
        let (_,exercises,session) = makeRoutine(store!.mainContext)
        try WorkoutRecorder.save(finishedPlayer(),exercises: exercises,session: session,context: store!.mainContext)
        store = nil
        let reopened = try ClinicalStore.open(userID: user,clinicID: clinic,root: root)
        XCTAssertEqual(try reopened.mainContext.fetchCount(FetchDescriptor<ClinicalUpload>()),1)
        let otherUser = try ClinicalStore.open(userID: UUID(),clinicID: clinic,root: root)
        XCTAssertEqual(try otherUser.mainContext.fetchCount(FetchDescriptor<ClinicalUpload>()),0)
        let otherClinic = try ClinicalStore.open(userID: user,clinicID: UUID(),root: root)
        XCTAssertEqual(try otherClinic.mainContext.fetchCount(FetchDescriptor<Routine>()),0)
        let directory = root.appendingPathComponent("Clinical/\(user)/\(clinic)")
        XCTAssertEqual(try directory.resourceValues(forKeys: [.isExcludedFromBackupKey]).isExcludedFromBackup,true)
    }
    func testScopeMismatchIsRejectedBeforeMergingData() throws {
        let store = try container()
        let snapshot = ClinicalSnapshot(clinicId: UUID(),patientId: patient,cursor: "1",assignments: [],occurrences: [],results: [],serverTime: Date())
        XCTAssertThrowsError(try ClinicalStore.merge(snapshot,userID: user,clinicID: clinic,patientID: patient,context: store.mainContext))
        XCTAssertEqual(try store.mainContext.fetchCount(FetchDescriptor<ClinicalSyncState>()),0)
    }
    func testClinicalRecurrenceIsNeverGeneratedLocally() throws {
        let store = try container();let (routine,_,_) = makeRoutine(store.mainContext)
        routine.recurrence = .daily
        RecurrenceManager.generateUpcomingSessions(context: store.mainContext)
        XCTAssertEqual(try store.mainContext.fetchCount(FetchDescriptor<ScheduledSession>()),1)
    }
    func testClinicalDatesDecodePostgresAndAPITimestamps() throws {
        let input = Data("{\"id\":\"\(UUID())\",\"assignment_id\":\"\(UUID())\",\"patient_id\":\"\(patient)\",\"due_at\":\"2026-11-01T17:00:00.000+00:00\",\"cancelled\":false}".utf8)
        let occurrence = try ClinicalJSON.decoder().decode(ClinicalOccurrence.self,from: input)
        XCTAssertEqual(occurrence.due_at.timeIntervalSince1970,1793552400,accuracy:1)
    }
}
