Build a therapist website for PTHelper that supports multiple independent clinics. Therapists will create patient records, invite patients to activate accounts, build and assign routines, and review reported exercise progress. Each clinic's patient records, staff permissions, assignments, media, and reports must remain isolated from other clinics.

This is an implementation plan, not a HIPAA compliance attestation. Launch requires both verified technical safeguards and an operating compliance program covering the website, iOS app, backend, vendors, and clinic workflows. Do not put real protected health information (PHI) into development, previews, or an unapproved production environment.

Planning date: October 8, 2026. Multiple independent clinics are confirmed. The proposed first release uses the existing iOS app for patients; a patient website remains an open scope decision. Existing guest exercises and demonstrations must remain on the device and must never be uploaded to Supabase.

The repository establishes the starting point:

| Existing component | Implication for this project |
| --- | --- |
| SwiftUI app with SwiftData exercises, routines, scheduled sessions, and exercise logs | Add stable server identifiers, clinical data scopes, and a synchronization protocol. The website cannot currently retrieve the local workout history. |
| Supabase authentication and a simple user profile | Add clinic membership, patient enrollment, care-team authorization, invitations, and staff authentication controls. An authenticated user is not automatically authorized to access a patient. |
| `SupabaseExerciseSync` downloads the public exercise catalog | Build a separate clinical synchronization path. The existing catalog refresh does not upload routines or progress. |
| Local custom exercises and owner-specific image/video files | Keep local content separate from clinic-owned exercises and clinical media. Existing ownership checks in SwiftUI are not server authorization. |
| `WorkoutLauncher` and `WorkoutRecorder` track manually started routines and update results without duplicating a session | Preserve that behavior through server synchronization with idempotent writes and explicit scheduled/manual provenance. |
| `WorkoutResult` distinguishes completed, partial, skipped, and not-attempted work | Preserve those distinctions in clinical reporting. Existing repetition counts reflect confirmed sets and prescribed repetitions, not sensor-measured movements. |
| Pain currently defaults to zero; local recurrence and summaries use device calendars | Add explicit reported/unreported pain and assignment time zones. Do not interpret an untouched zero as a verified pain-free report. |
| No website, database migrations, or deployed RLS definitions found in the repository | Create a web application and version-controlled schema, policies, and deployment configuration. Existing hosted policies and contractual coverage are unverified. |

The first release should provide the following screens and workflows. Use the app's blue and sage colors, legible typography, accessible forms, and familiar exercise terminology. Make the website work well on desktops and tablets with keyboard navigation and WCAG 2.2 AA as the accessibility target. Preserve the existing stick-figure appearance and movement wherever built-in demonstrations are shown; a web renderer must reuse the existing movement data and be checked against the app.

| Screen | First-release behavior |
| --- | --- |
| Sign-in and clinic selection | Staff sign in with MFA, select one authorized clinic, and always see the active clinic. Changing clinics clears open patient state and cached responses. |
| Therapist dashboard | Show the therapist's authorized caseload, recent reports, pending invitations, overdue unreported sessions, and patient-reported concerns awaiting review. Explain the date range and data freshness. |
| Patients | Search only authorized patients; create a minimal clinic patient record; invite, resend, revoke, archive, and assign care-team members within permitted roles. Record invitation and enrollment status. |
| Patient workspace | Show clinic-specific identity, assigned care team, active/past routines, schedule, session history, reported pain, notes, and last synchronization time. Keep information from other clinics out of this workspace. |
| Exercise library | Browse public exercises and authorized clinic exercises. Create clinic-owned exercises with instructions and image/video demonstrations. Patient-specific media has patient-level access rather than clinic-wide library visibility. |
| Routine builder | Select and reorder exercises; set sets, repetitions, hold duration, sides, rest periods, and instructions; preview the patient experience; save a draft and publish an immutable version. |
| Routine assignment | Select patient and published routine version, customize a patient-specific prescription, set start/end dates, frequency and time zone, preview the schedule, then assign. Pause, replace, or end an assignment without rewriting history. |
| Progress | Review adherence, actual reported work, skips and reasons, reported pain, and trends with an accessible table alternative. Drill down to the underlying session and prescription version. |
| Clinic administration | Manage memberships and care-team access, MFA policy, invitation status, and authorized audit review. A clinic administrator receives clinical record access only through an additional appropriate role. |

Account creation should use a secure invitation flow. A therapist creates the clinic patient record and sends a single-use, expiring invitation; the patient verifies identity and creates their own credentials, or signs into an existing account to accept the clinic relationship. Therapists never choose, see, or email a patient's password. Bind acceptance to the intended verified recipient and clinic record, support revocation and resend, and prevent account enumeration. Do not attach an existing account or merge records based solely on an email match. Provide a documented correction process for mistyped recipients and duplicate records. Invitations should contain only the information needed for enrollment, with delivery metadata included in the vendor risk assessment.

Start with these roles. Enforce permissions in the API and database, including reads, writes, searches, report totals, background jobs, and media access.

| Role | Allowed scope |
| --- | --- |
| Platform operator | Onboard clinics and operate the service without routine access to clinical records. No broad patient browser or silent impersonation. Any exceptional support access must be justified, approved, time-limited, and audited. |
| Clinic administrator | Manage their clinic's workforce and authorized enrollment operations. Clinical access is separately granted; this role cannot grant platform privileges or access another clinic. |
| Therapist | Create and manage authorized clinic routines; enroll patients when permitted; access and prescribe for patients on their authorized care team. Coverage transfers must be explicit and audited. |
| Patient | Read their own assignments and submit their own results. Cannot change a clinician's prescription, clinic membership, care-team relationship, or audit record. |
| Guest | Use the existing local app features. No clinical enrollment, clinical API access, or upload queue entries for guest content. |

A clinician may belong to multiple clinics, and a patient may receive care at multiple clinics. Model each clinic relationship separately. A shared login must not share clinical records between those clinics. Do not grant access using an email domain, a user-editable profile field, or a clinic ID supplied by the browser. Validate active membership and the relevant care relationship on every request; validate object relationships in the database as well. Membership removal must stop subsequent requests even while an older authentication token has not expired.

Use a TypeScript/Next.js website with a server-side clinical API consumed by both the website and the iOS app. Use PostgreSQL for clinical records and private object storage for media. Prefer Supabase only after confirming an executed business associate agreement (BAA), the required HIPAA offering/configuration, and written coverage for every intended service. Hosting, authentication, database, storage, background jobs, logging, backups, and support access all require evaluation. Do not assume the app's existing project is eligible. Use a separately approved clinical production environment; reuse or migrate identity only after its coverage and enrollment mapping are reviewed.

Host the website and API on services approved for the deployment under applicable BAAs. A container-based deployment on an approved cloud is a practical default; select the specific services and region during the infrastructure review. Do not assume a default web hosting plan or a vendor's general security certification covers PHI. If Supabase's offering does not meet the contractual or technical requirements, retain the API contract and use an approved managed PostgreSQL, identity, and private-storage stack.

```mermaid
flowchart LR
    Web["Therapist website"] --> API["Authenticated clinical API"]
    App["Enrolled patient's iOS app"] --> API
    API --> Access["Clinic and care-team authorization"]
    Access --> DB["PostgreSQL with row-level security"]
    Access --> Media["Private clinical media"]
    Access --> Audit["Protected audit trail"]
    Jobs["Authorized background jobs"] --> Access
    Local["Guest and personal local storage"]
```

The clinical API should use user-scoped database access so row-level security (RLS) remains effective, not a general service key for every request. Reserve privileged credentials for narrowly scoped administrative and background operations; protect, rotate, and audit them. Never place a Supabase service-role key in the browser or iOS application. Database policies must use trusted membership and care-team records, deny access by default, and include write checks. Composite foreign keys or equivalent constraints must prevent an assignment in one clinic from referring to a patient or media asset in another clinic.

For the browser, keep authentication in secure, HttpOnly cookies with appropriate SameSite settings, CSRF protection, idle/absolute session expiration, and immediate revocation controls. Require MFA for staff, with phishing-resistant methods preferred, and a documented recovery process. Use an approved patient authentication and recovery policy that accounts for accessibility and risk. Disable shared caching and static generation of PHI responses, including framework caches, prefetching, CDN caching, and service workers. Do not persist PHI in browser local storage. Apply restrictive CSP, input validation, output encoding, rate limits, and dependency controls.

The data model needs explicit clinical records rather than extending the meaning of the existing optional `ownerID`:

| Entity | Essential fields and constraints |
| --- | --- |
| `clinics` | Stable ID, name, status, time zone, approved policy settings. |
| `clinic_memberships` | Clinic, authenticated staff identity, role, active/revoked status; unique membership; auditable grants and changes. |
| `clinic_patients` | Clinic-specific patient ID, minimal demographics/contact, optional verified account link, enrollment/archive status. No globally searchable patient directory. |
| `care_team_memberships` | Clinic patient, clinic staff membership, permissions, effective dates. Reject cross-clinic references. |
| `patient_invitations` | Intended recipient/record, hashed single-use token, expiration, consumed/revoked status, inviter; no raw tokens in application logs. |
| `exercise_definitions` and `exercise_versions` | Public or clinic scope, author, immutable published instructions and demonstration reference. Patient-specific variants retain patient-level permissions. |
| `media_assets` | Clinic/patient scope, opaque storage key, owner, validated content type, size, processing status, access policy, retention metadata. |
| `routine_templates`, `routine_versions`, `routine_version_items` | Draft/published/archived status; ordered immutable exercise references and prescription values, including sides and rest settings. |
| `patient_assignments` | Clinic patient, published prescription version, prescribing therapist, dates, time zone, recurrence, status, replacement/effective date. |
| `scheduled_occurrences` | Assignment, immutable intended prescription, due window, time zone, cancellation/excusal state; unique occurrence key. |
| `workout_sessions`, `exercise_results`, `result_revisions` | Client-generated stable session UUID, patient and clinic, assignment/version, optional occurrence, manual/scheduled source, outcome, per-set/side work, optional reported pain, notes, device/server timestamps, revision and idempotency keys. |
| `clinical_reviews` | Authorized reviewer, reviewed report, timestamp, review state; additions preserve the patient's original report. |
| `audit_events` | Actor, clinic, affected object, action, authorization outcome, timestamp, request correlation and reason when required. Protected from user edits/deletion. |
| `sync_changes` or equivalent change feed | Monotonic cursor, scoped record ID/version, deletion/revocation markers and delivery state; no cross-clinic feed. |

Publishing or prescribing must create a stable version. Editing a template must not alter an already assigned routine or completed workout. New prescriptions have an explicit effective date; past results continue to reference the version actually performed. Concurrent edits must report a conflict instead of silently discarding a therapist's change. Corrections to a patient report create an attributable revision; they must not erase the original values or impersonate patient activity.

The iOS work is part of the first release. Add an explicit local/clinical data scope and stable IDs to SwiftData with a tested migration. Clinical caches and upload queues must be separated by authenticated patient and clinic. Local guest UUIDs are not server identities. Existing unowned or personal records remain local unless a future, explicitly designed sharing workflow establishes their ownership and permission; signing into a clinic must never sweep the local store into an upload.

Download clinical assignments and immutable exercise/media versions into protected local storage. Save clinical workout results locally and atomically enqueue synchronization, retry with idempotency keys, and display pending/synced/failed status. Authenticate and recheck assignment/patient ownership on the server. A retry, review correction, or second device must not create a duplicate completion. Preserve progress during interruptions and use cursor-based updates, tombstones, and conflict handling for revoked or changed assignments. Keep device-recorded time and server receipt time distinct.

For an enrolled patient's manually started assigned routine, retain the current behavior: fulfill an eligible pending occurrence for that assignment on the assignment's local date, or record an additional manual session. Link at most one fulfilling session to an occurrence, enforce it on the server, and do not match by routine name. Extra manual sessions must not increase the prescribed schedule denominator. A session performed offline after a prescription is superseded must retain its old version and be identified for review rather than silently rewritten or discarded. The server owns clinical recurrence; the existing local recurrence generator continues only for local routines.

Protect the clinical cache and temporary media with iOS Data Protection, appropriate device-only Keychain storage, an app lock policy, and obscured app-switcher previews. Define a bounded offline access policy, for example an initial maximum of 24 hours subject to risk review; reauthenticate after expiry. Immediate remote revocation cannot remove data from a disconnected device, so document that limit. On logout or account/clinic change, block access to the previous clinical cache and isolate any unsent results until the same authorized patient returns or an approved retention process resolves them. Prevent clinical data from entering unapproved backups, logs, crash attachments, clipboard/export paths, or notification previews. A revoked membership must not fall back to a cached signed-in authorization, including the app's current session-expiration behavior.

Progress reporting must be clinically interpretable. Use the schedule that was in effect for the selected period, exclude future/cancelled/excused occurrences from due-session adherence, and retain historical schedule changes. Define and show full completion, partial completion, skipped, and no-report-received separately. An overdue occurrence with no upload is not proof that the patient did no exercise. Show last sync time and the report's source. Pain must distinguish an explicit zero from no response, with sample counts and dates in trends. Display self-reported or prescription-derived repetitions accurately; do not present them as measured performance. Keep consumer streak/grace-day calculations separate from clinical adherence.

Patient-reported pain or concerns may enter a therapist review queue with acknowledgment and clinic-defined review expectations. The first release is not an emergency-monitoring or diagnostic service: product copy, staffing, and notification behavior must reflect the actual review workflow. Do not add automated treatment changes, predictive diagnoses, or clinical risk scores to the MVP.

Demonstrations need a secure upload and delivery path. Permit an explicit set of image/video formats and sizes; inspect the actual file content, quarantine and scan uploads, generate random storage keys, and reject active content. Strip unnecessary metadata from clinical uploads and use an approved processing service if transcoding is needed; preserve the demonstrated movement. Keep original/processed assets and temporary files within approved storage and retention rules. Clinic library media is not public by default. Patient-identifiable content must never become a shared template demonstration. Apply authorization to playback and downloads, use short-lived URLs or an authenticated proxy, and audit access. URL paths and possession of a UUID are not access controls; define the maximum residual access window for already issued URLs and test revocation.

HIPAA readiness requires the following technical and organizational work. These are design commitments and launch gates; verify the currently effective legal requirements and any applicable transition dates during review.

| Area | Required work and release evidence |
| --- | --- |
| Responsibility and contracts | Establish whether each clinic is a covered entity and PTHelper is its business associate; execute applicable clinic BAAs and downstream BAAs. Maintain a vendor/data-flow inventory, including hosting, identity, media processing, email, observability, backups and support. A BAA alone does not establish compliance. |
| Risk analysis and management | Complete a documented risk analysis, threat model and mitigation plan covering cross-clinic access, account takeover, inappropriate staff access, mobile/offline data, uploads, exports, backup recovery and vendor access. Assign accountable privacy and security officials. |
| Workforce and administrative controls | Document staff authorization, onboarding/offboarding, training, sanctions, periodic access reviews, incident escalation and vendor review. Define clinic versus platform responsibilities in writing. |
| Access control and integrity | Verify MFA, least privilege, session termination, RLS, care-team enforcement, request validation, protected secrets, auditable record changes and authorization for background jobs. Test patient and staff revocation as well as exceptional access. |
| Encryption and key handling | Require encryption in transit and at rest for clinical databases, files, backups, and managed devices; approve configurations and key access/rotation. Include application caches and temporary files in the inventory. |
| Audit and monitoring | Record authorized and denied clinical access, patient-record views, exports/downloads, prescriptions, result corrections, role changes, authentication events and support access. Use tamper-resistant storage, restricted audit access, reliable time, alerts and documented review procedures. Access logs themselves may contain PHI. |
| Logging and external services | Keep PHI and tokens out of generic telemetry, URLs, error reports, request bodies logged by proxies, and developer tools. Disable advertising pixels and session replay on clinical surfaces. Assess every notification/email provider and metadata exposure; use minimal message content. |
| Availability and response | Approve recovery-time and recovery-point objectives; configure encrypted backups and recovery copies accordingly; perform restore drills. Document incident assessment, containment, breach notification responsibilities/deadlines, clinic contacts and downtime procedures. Exercise these procedures before launch. |
| Privacy and record lifecycle | Establish notice and patient-rights workflows appropriate to clinic/BA responsibilities, including access/export, amendments and applicable disclosure accounting. Define scope, identity verification and fulfillment procedures. Invitations or app consent do not replace a BAA or required privacy obligations. |
| Retention and deletion | Define retention by record type under applicable federal/state law and clinic contracts, including minors and legal holds. HIPAA's six-year requirement for required documentation is not a universal six-year medical-record or audit-log retention rule. Specify backup expiry and secure disposal; distinguish archived patients from deletion. |
| Assurance and change management | Use synthetic data outside approved production; maintain reviewed migrations, dependency/secret scanning, secure CI/CD, environment separation and rollback procedures. Complete an independent security assessment and document HIPAA readiness approval before PHI use. |

Build in the following order. Security and privacy controls belong in each phase. Use synthetic patients until the production launch gates are satisfied.

| Phase | Deliverables | Exit condition |
| --- | --- | --- |
| 1. Clinical workflow and HIPAA foundation | Confirm operating roles, patient platform, demographics, consent/notice responsibilities, caregiver scope, care-team rules, jurisdictions, vendors, data map, risk analysis and clickable workflow designs. | Clinic workflow owner and privacy/security reviewers approve scope and architecture; contractual/vendor prerequisites have owners and completion dates. |
| 2. Clinical backend and access controls | Approved environments, migrations, clinic/patient/care-team schema, invitations, staff MFA, RLS, scoped API, audit infrastructure, media foundation, CI/CD and backup configuration. | Automated negative tests prove clinic and patient isolation; invitation and revocation flows pass; no routine service-role bypass. |
| 3. Therapist website | Patient enrollment, care-team management, exercise library/media, versioned routine builder, assignment scheduling, clinic settings and audit views. | A therapist can invite a synthetic patient and assign an immutable prescription; another clinic cannot discover any related record or asset. |
| 4. Patient app integration | SwiftData migration, clinical enrollment, protected scoped cache, assignment downloads, version-aware playback, offline upload queue, manual workout synchronization and clinic/account switching. | Assigned and manually started clinical sessions survive restart/offline retry without duplicates; guest content generates no upload requests. |
| 5. Progress and clinical review | Adherence definitions, accessible charts/tables, pain reporting changes, reasons/notes, correction history, data freshness and review queue. | Website and app match shared clinical fixtures for partial, skipped, completed, unreported, manually started and revised sessions across time zones. |
| 6. Validation and controlled launch | Penetration test, policy review, vendor/BAA verification, restore test, incident exercise, retention/export procedures, training and a small authorized clinic pilot. | Launch checklist signed by the accountable product, clinical, privacy/security and operations owners; critical/high findings resolved or formally reviewed to an approved disposition. |

A planning estimate is roughly 16–24 weeks for a small experienced team with two web/backend engineers, one iOS engineer, shared design/QA, and active clinical and privacy/security support. This assumes a focused MVP and overlapping phases where dependencies permit. Vendor contracting, a patient website, caregiver/minor workflows, a substantial identity migration, or EHR integration can change the schedule materially. Re-estimate after phase 1; do not treat this as a fixed bid or committed delivery date. Budget separately for eligible hosting/service tiers, media bandwidth, backups, security review, legal/compliance work and ongoing operations.

The verification suite should prove these behaviors before a pilot:

| Scenario | Expected result |
| --- | --- |
| Staff from clinic A substitutes clinic B's patient, assignment, result or media ID | Reads, writes, searches, counts, exports, storage requests and background operations deny access without leaking clinical data. |
| A therapist tries another care team's patient or a user tries to self-assign a privileged role | Denied in both the API and database; denial is audited. |
| One person is a patient or staff member at two clinics | Each workspace and sync scope contains only that clinic's authorized data; no relationship is inferred from another clinic. |
| Invitation is expired, replayed, revoked, forwarded or accepted by the wrong identity | It cannot enroll or merge the wrong patient; support can correct the record through an audited process. |
| A published routine or schedule changes during an offline workout | The result references the performed version; later prescriptions and historical adherence remain accurate. |
| The same completion is sent repeatedly or reviewed on two devices | One session/occurrence is counted; conflicting corrections are explicit and attributable. |
| A manual run fulfills today's assignment, or an additional run has no pending occurrence | The first can fulfill one eligible occurrence; the extra run remains visible without inflating scheduled adherence. |
| A patient partially completes, snoozes, skips, restarts, or leaves pain unanswered | Actual work and history are preserved without false full completion, duplicated work or fabricated pain measurements. |
| Daylight saving, travel, offline activity, cancelled schedules and delayed uploads occur | Assignment time zones and due windows remain stable; no-report and overdue status are explained and can be updated by later reports. |
| A guest creates exercises/media, completes a routine, then signs in | Guest content remains local; network tests confirm no guest payloads or media upload. Account enrollment does not transfer it. |
| Membership is revoked, the app changes users, or a staff session expires | Online access ends promptly, previous-clinic views/cache are cleared or locked, and bounded offline rules are enforced. |
| Uploaded media is malformed, oversized, active content, or requested after access is removed | Unsafe uploads are rejected/quarantined; playback authorization and the documented URL expiry policy hold. |
| A backup is restored, an audit destination fails, or a security incident is simulated | Recovery meets approved objectives; audit events are durably captured before protected operations succeed or those operations fail safely; local workouts remain recoverable without being falsely marked synced. |

Defer billing, insurance claims, EHR/FHIR integration, unrestricted messaging, telehealth, AI treatment recommendations, public exercise sharing, and bulk self-service exports. Provide a controlled patient-record access/export fulfillment process at launch even if a self-service export UI comes later. Decide whether pediatric/guardian access is required before finalizing enrollment and consent; do not silently treat a guardian as the patient. A patient website can reuse the clinical API in a subsequent phase if it is excluded from the MVP.

Before implementation, resolve the patient website question, first-launch states/jurisdictions, caregiver/minor requirements, the clinic's authorized care-team/coverage model, who operates the service and signs BAAs, hosting/vendor eligibility, retention schedules, offline access limits, review expectations and recovery objectives. These are planning decisions, not a request to start deploying or moving patient data.

Official references for the compliance review are listed below. Live retrieval was blocked by network restrictions and an automatic approval service error (404) on the read-only documentation request. Their current contents, vendor terms, and regulatory updates were not verified in this session. Phase 1 must check the effective rules and published changes rather than treating a proposed change as a current requirement.

- [HHS: Summary of the HIPAA Security Rule](https://www.hhs.gov/hipaa/for-professionals/security/laws-regulations/index.html)
- [HHS: Summary of the HIPAA Privacy Rule](https://www.hhs.gov/hipaa/for-professionals/privacy/laws-regulations/index.html)
- [HHS: Business associate contract provisions](https://www.hhs.gov/hipaa/for-professionals/covered-entities/sample-business-associate-agreement-provisions/index.html)
- [HHS: Cloud computing guidance](https://www.hhs.gov/hipaa/for-professionals/special-topics/health-information-technology/cloud-computing/index.html)
- [HHS: Breach Notification Rule](https://www.hhs.gov/hipaa/for-professionals/breach-notification/index.html)
- [HHS: Security Rule proposed rulemaking information](https://www.hhs.gov/hipaa/for-professionals/security/hipaa-security-rule-nprm/index.html)
- [Supabase: HIPAA compliance documentation](https://supabase.com/docs/guides/security/hipaa-compliance)
