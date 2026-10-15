Open [index.html](index.html) in a current Safari, Chrome, Edge, or Firefox browser. The prototype runs directly from the folder with no installation, build step, internet connection, or account required.

From the repository root on macOS:

```sh
open docs/prototype/index.html
```

If you prefer a local web server:

```sh
python3 -m http.server 4173 --bind 127.0.0.1 --directory docs/prototype
```

Then open `http://127.0.0.1:4173`. Keep the `assets`, JavaScript, and CSS files alongside `index.html` when moving or sharing this folder.

The prototype provides a therapist dashboard, patient workspaces, routine creation and publication, assignment scheduling, an exercise library, progress reporting, and clinic settings. Evergreen Physical Therapy and Coastal Movement Clinic have separate fictional patient records, clinic exercises, prescriptions, and activity logs. Alex Morgan is the fictional demo clinician. The reporting date is fixed at October 8, 2026 so the demo remains repeatable.

Try this walkthrough:

1. In **Patients**, choose **Add patient** and enter a fictional name and an `example.com` email address. Create the demo invitation, then select **Simulate acceptance**.
2. Open **Routines → Create routine**. Add a name and exercises, change their order and targets, preview the prescription, then publish it. You can also save a draft.
3. Choose **Assign** on a published routine. Select the fictional patient, dates, and weekdays, then review the generated session count and assign the routine.
4. In the patient's **Assigned routines** tab, view the saved prescription and pause/resume its future schedule. Editing and republishing the template does not rewrite this saved prescription.
5. Open a patient’s **Overview** or **Session history**, or visit **Progress**, to use the routine activity calendar. Browse months and select a day to see its sessions. Green marks completed routines; blue marks partial work; mixed days show both. **M** identifies manual activity. The calendar follows the selected patient on Progress and otherwise shows the active clinic. It displays the full selected month independently of the report list’s date/status filters. Review a session report and mark it reviewed; the dashboard queue updates.
6. Open **Exercise library → Body areas & categories**. Choose either list, add an entry, and select **Private** (the creating therapist within this clinic) or **Public** (therapists across clinics). New entries default to private. Use **Change visibility** on your own entries to change that choice; built-in entries remain public.
7. In **Exercise library**, preview the original app demonstrations, then choose **Create exercise** to try local demonstration uploads. The body-area and category menus include your new entries. Expand **Add body area** or **Add category** to create and select another entry without losing the exercise instructions or attached image/video. After saving, filter the library by body area and category.
8. Switch clinics using the sidebar selector. Public body areas and categories are available in the other clinic; private entries stay with their creator in the original clinic. Sharing a label does not share exercises, demonstrations, routines, or patient records. Use **Clinic settings → Reset demo** to restore both clinics, or reload the page.

Body areas and categories use stable IDs, with normalized names and duplicate validation. Only the creator can change a custom entry's visibility, from its original clinic. If a public entry becomes private, existing exercises retain their references, but other viewers see “Private body area” or “Private category” instead of the hidden label. The UI uses the fictional Alex Morgan identity; model checks also exercise another therapist's view. This demonstrates the intended behavior in memory, not authenticated or server-enforced access. Public entries are not published to a real service, and all new entries reset on reload.

All mutations live only in JavaScript memory in the current tab. There is no browser local storage, indexed database, cookie persistence, Supabase connection, real account creation, email delivery, telemetry, or remote media upload. Attachment previews use temporary browser object URLs and disappear on reload. Content Security Policy blocks network connections and form navigation. Custom demonstration uploads are limited to supported image/video formats and 25 MB for this prototype; they do not implement production content scanning or protected storage.

Use fictional data only. This is a workflow and visual prototype, not a HIPAA-compliant clinical service. Clinic separation here is an in-memory UI behavior, not an authentication or security boundary. The activity log is a simulated, resettable log. Production authorization, secure invitations/MFA, audit retention, eligible infrastructure and BAAs, iOS clinical synchronization, and operational controls remain in the [implementation plan](../plans/therapist-admin-website.md). The existing iOS app's guest records and Supabase configuration are not connected to this prototype.

The prototype uses plain HTML, CSS, and JavaScript so it can be reviewed offline. `model.js` contains the fictional records and domain operations; `app.js` renders the UI and handles interactions. A production implementation should carry the reviewed workflows into the planned TypeScript/Next.js application and authenticated clinical API rather than extending this in-memory store into a clinical backend.

Run the workflow checks from the repository root:

```sh
node --test docs/prototype/tests/*.test.js
node --check docs/prototype/model.js
node --check docs/prototype/app.js
```

Thirty-one workflow tests pass, including body-area/category ownership, public and private visibility, cross-clinic reuse, visibility changes, hidden exercise labels, duplicate validation, and reset behavior. They also cover calendar activity aggregation, mixed outcomes, manual sessions, missing reports, future/cancelled schedules, month boundaries, leap years, patient/clinic scoping, defensive copies, invitation validation/revocation, draft/published routines, immutable assignment snapshots, explicit versus missing pain, and review updates. JavaScript syntax checks pass. A local WebKit visual/browser check was attempted but could not run: the sandbox blocked WebKit helper processes, and automatic approval review returned a 404 service error. A subsequent isolated headless Edge check exited before rendering. Browser layout, keyboard, and interaction validation remain to be completed in an unrestricted browser; no browser screenshots or end-to-end passes are claimed.

The nine built-in demonstration PNG/GIF pairs were exported directly from `ExerciseFigureRenderer.swift` and the app's original animation JSON files. The source artwork, proportions, paths, and total movement timing remain unchanged. GIFs sample the original poses at 10 frames per second, matching the repository's preview approach. Animations play only when requested and stop when the page is hidden; static previews are used by default. No generated human imagery or replacement movement data is used.

To regenerate those assets on a Mac with Xcode, run from the repository root:

```sh
xcrun --sdk macosx swiftc -O \
  -sdk "$(xcrun --sdk macosx --show-sdk-path)" \
  -o /tmp/pthelper-prototype-export \
  PTHelper/Models/ExerciseAnimation.swift \
  PTHelper/Features/Library/ExerciseFigureRenderer.swift \
  tools/stick-figure/preview/Shim.swift \
  docs/prototype/tools/export-assets.swift
/tmp/pthelper-prototype-export
```

The interface includes responsive navigation, labeled forms, native modal focus handling, keyboard search with Command/Ctrl+K, chart data tables, status text alongside colors, and reduced-motion styles. These are implemented affordances, not a completed accessibility audit.
