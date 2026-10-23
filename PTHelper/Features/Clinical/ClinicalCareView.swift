import SwiftUI
import SwiftData
import LocalAuthentication
internal import Combine

@Observable @MainActor final class ClinicalCareModel {
    private(set) var client: ClinicalAPIClient?
    private(set) var userID: UUID?
    private(set) var patientID: UUID?
    private(set) var clinics: [ClinicalClinic] = []
    private(set) var container: ModelContainer?
    private(set) var unlocked = false
    var clinicID: UUID?
    var isBusy = false
    var error: String?
    var status = ""
    private var generation = 0
    private var lastAuthorization: Date?

    init(configuration: ClinicalConfiguration? = ClinicalConfiguration.current()) {
        if let configuration { client = ClinicalAPIClient(configuration: configuration) }
    }
    func signIn(email: String, password: String) async {
        await perform {
            guard let client = self.client else { throw ClinicalError.unconfigured }
            try await client.signIn(email: email, password: password)
            let me: ClinicalIdentityResponse = try await client.request("me")
            self.userID = me.user.id; self.clinics = me.clinics; self.clinicID = me.clinics.first?.id
            if let id = self.clinicID { try await self.selectClinic(id) }
        }
    }
    func accept(token: String) async {
        await perform {
            guard let client = self.client else { throw ClinicalError.unauthorized }
            let _: Accepted = try await client.request("invitations/accept", method: "POST", body: JSONEncoder().encode(["token":token]))
            let me: ClinicalIdentityResponse = try await client.request("me")
            self.userID = me.user.id; self.clinics = me.clinics
            if let clinic = me.clinics.first { try await self.selectClinic(clinic.id) }
        }
    }
    private struct Accepted: Decodable { let clinicId: UUID; let patientId: UUID }
    func selectClinic(_ id: UUID) async throws {
        lock(); clinicID = id
        guard let client, let userID, clinics.contains(where: { $0.id == id }) else { throw ClinicalError.unauthorized }
        let g = generation
        let patients: ClinicalPatientResponse = try await client.request("clinics/\(id)/patients")
        // Patient API identities must resolve to one own clinic record, never a clinician's caseload.
        guard patients.patients.count == 1, let patient = patients.patients.first, patient.status == "active" else {
            throw ClinicalError.unauthorized
        }
        let snapshot: ClinicalSnapshot = try await client.request("clinics/\(id)/sync?patientId=\(patient.id)")
        guard g == generation else { return }
        let store = try ClinicalStore.open(userID: userID, clinicID: id)
        try ClinicalStore.merge(snapshot, userID: userID, clinicID: id, patientID: patient.id, context: store.mainContext)
        patientID = patient.id; container = store; unlocked = true; lastAuthorization = Date()
        await synchronize()
    }
    func synchronize() async {
        await perform {
            guard self.unlocked, let client = self.client, let store = self.container,
                  let c = self.clinicID, let p = self.patientID, let user = self.userID else { throw ClinicalError.unauthorized }
            let g = self.generation
            // Recheck authorization before reading or uploading persisted clinical data.
            let snapshot: ClinicalSnapshot = try await client.request("clinics/\(c)/sync?patientId=\(p)")
            guard g == self.generation else { return }
            try ClinicalStore.merge(snapshot, userID: user, clinicID: c, patientID: p, context: store.mainContext)
            self.lastAuthorization = Date()
            let context = store.mainContext
            let uploads = try context.fetch(FetchDescriptor<ClinicalUpload>()).sorted { $0.revision < $1.revision }
            for upload in uploads {
                guard g == self.generation, self.unlocked else { return }
                let payload = try ClinicalJSON.decoder().decode(ClinicalSubmission.self, from: upload.payload)
                guard payload.patientId == p else { throw ClinicalError.unauthorized }
                // Save before the request, preserving exactly this revision if the response is lost.
                upload.state = "sending"; try context.save()
                do {
                    let _: Receipt = try await client.request("clinics/\(c)/results", method: "POST", body: upload.payload)
                    guard g == self.generation else { return }
                    let sessions = try context.fetch(FetchDescriptor<ScheduledSession>())
                    if let session = sessions.first(where: { $0.clinicalSessionID == upload.sessionID }) {
                        session.clinicalSyncedRevision = upload.revision
                    }
                    context.delete(upload); try context.save()
                } catch {
                    upload.state = "failed"; upload.lastError = "Synchronization needs another attempt."; try context.save()
                    throw error
                }
            }
            self.status = "Synchronized with your clinic."
        }
    }
    private struct Receipt: Decodable { let id: UUID; let revision: Int }
    func resume() async {
        await perform {
            guard let clinicID = self.clinicID else { throw ClinicalError.unauthorized }
            if self.client?.configuration.isDemo != true {
                let context = LAContext()
                guard try await context.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: "Open your clinic care plan") else { throw ClinicalError.unauthorized }
            }
            try await self.selectClinic(clinicID)
        }
    }
    func lock() {
        generation += 1; unlocked = false; lastAuthorization = nil; container = nil; patientID = nil
    }
    func validateAccess() {
        if let lastAuthorization, Date().timeIntervalSince(lastAuthorization) >= 30 * 60 { lock() }
    }
    func signOut() async {
        lock(); userID = nil; clinicID = nil; clinics = []; status = ""
        await client?.signOut()
    }
    private func perform(_ work: () async throws -> Void) async {
        isBusy = true; error = nil
        defer { isBusy = false }
        do { try await work() }
        catch {
            self.error = (error as? ClinicalError)?.errorDescription ?? "Clinic access or synchronization failed. Your saved work is retained."
            if case ClinicalError.unauthorized = error { lock() }
        }
    }
}

struct ClinicalCareView: View {
    @Environment(\.scenePhase) private var scenePhase
    @State private var model = ClinicalCareModel()
    @State private var email = ""
    @State private var password = ""
    @State private var token = ""
    var body: some View {
        Group {
            if model.unlocked, let container = model.container, let user = model.userID {
                ClinicalPlansView(model: model)
                    .modelContainer(container).environment(\.exerciseOwnerID, user)
                    .id(model.clinicID)
            } else {
                Form {
                    if model.userID == nil {
                        Section("Clinic account") {
                            Text("Sign in with the account invited by your clinic. Personal and guest workouts stay separate.")
                            if model.client?.configuration.isDemo == true {
                                Button("Open synthetic patient demo") { Task { await model.signIn(email: "", password: "") } }
                            } else {
                                TextField("Email", text: $email).textContentType(.username).textInputAutocapitalization(.never).autocorrectionDisabled()
                                SecureField("Password", text: $password).textContentType(.password)
                                Button("Sign in to clinic care") { Task { await model.signIn(email: email, password: password); password = "" } }
                                    .disabled(model.isBusy)
                            }
                        }
                    } else if model.clinicID != nil {
                        Section("Clinic care is locked") {
                            Text("Unlock and reconnect to verify your current clinic access. Interrupted workouts remain saved.")
                            Button("Unlock clinic care") { Task { await model.resume() } }.disabled(model.isBusy)
                        }
                    }
                    if model.userID != nil && model.clinics.isEmpty {
                        Section("Activate an invitation") {
                            TextField("Invitation token", text: $token).textInputAutocapitalization(.never).autocorrectionDisabled()
                            Button("Accept clinic invitation") { Task { await model.accept(token: token); token = "" } }.disabled(model.isBusy || token.isEmpty)
                        }
                    }
                    if let error = model.error { Section { Text(error).foregroundStyle(.red) } }
                    if model.userID != nil { Button("Sign out of clinic care") { Task { await model.signOut() } } }
                }
            }
        }
        .navigationTitle("Clinic care")
        .onChange(of: scenePhase) { _, phase in if phase != .active { model.lock() } }
        .onDisappear { model.lock() }
        .onReceive(Timer.publish(every: 30, on: .main, in: .common).autoconnect()) { _ in model.validateAccess() }
    }
}

private struct ClinicalPlansView: View {
    @Bindable var model: ClinicalCareModel
    @Environment(\.modelContext) private var context
    @Query(sort: \Routine.createdAt) private var routines: [Routine]
    @Query(sort: \ScheduledSession.scheduledDate) private var sessions: [ScheduledSession]
    @Query private var uploads: [ClinicalUpload]
    @State private var workout: ScheduledSession?
    var body: some View {
        List {
            Section {
                Picker("Clinic", selection: Binding(get: { model.clinicID }, set: { id in
                    workout = nil
                    if let id { Task { try? await model.selectClinic(id) } }
                })) {
                    ForEach(model.clinics) { clinic in Text(clinic.name).tag(Optional(clinic.id)) }
                }.disabled(model.isBusy)
                Button("Synchronize now") { Task { await model.synchronize() } }.disabled(model.isBusy)
                Text(uploads.isEmpty ? model.status : "\(uploads.count) report revisions waiting to synchronize.")
                    .font(.caption).foregroundStyle(.secondary)
                if let error = model.error { Text(error).foregroundStyle(.red) }
            }
            Section("Your prescribed plans") {
                ForEach(routines.filter { $0.clinicalStatus == "active" }) { routine in
                    VStack(alignment: .leading, spacing: 8) {
                        Text(routine.name).font(.headline)
                        Text("\(routine.exercises.count) exercises · \(routine.clinicalTimeZone ?? "")")
                            .font(.caption).foregroundStyle(.secondary)
                        Button("Start \(routine.name)") {
                            workout = WorkoutLauncher.start(routine, context: context).session
                        }
                    }
                }
            }
            Section("Scheduled sessions") {
                ForEach(sessions.filter { !$0.isCompleted && $0.clinicalCancelled != true && $0.routine?.clinicalStatus == "active" }) { session in
                    Button {
                        workout = session
                    } label: {
                        VStack(alignment: .leading) {
                            Text(session.routine?.name ?? "Clinic workout")
                            Text(session.scheduledDate.formatted(date: .abbreviated, time: .shortened)).font(.caption)
                            if session.workoutCheckpoint != nil { Text("Interrupted workout · progress saved").font(.caption) }
                        }
                    }
                }
            }
            Section("Saved reports") {
                ForEach(sessions.filter(\.isCompleted)) { session in
                    VStack(alignment: .leading) {
                        Text(session.routine?.name ?? "Workout")
                        Text((session.completedAt ?? session.scheduledDate).formatted()).font(.caption)
                        Text((session.clinicalSyncedRevision ?? 0) >= (session.clinicalRevision ?? 1) ? "Synced" : "Saved on device · sync pending").font(.caption)
                    }
                }
            }
            Button("Sign out of clinic care") { workout = nil; Task { await model.signOut() } }
        }
        .fullScreenCover(item: $workout, onDismiss: { Task { await model.synchronize() } }) { session in
            if let container = model.container {
                SessionWorkoutView(session: session)
                    .modelContainer(container).environment(\.exerciseOwnerID, model.userID)
            }
        }
        .onChange(of: model.unlocked) { _, unlocked in if !unlocked { workout = nil } }
    }
}
