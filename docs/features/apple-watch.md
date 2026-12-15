# Apple Watch

PTHelper includes a companion watchOS app (watchOS 11 or later) embedded in the iPhone app. It uses the personal/guest Schedule, including recurring sessions generated on the iPhone. Clinic Care remains in its separate authenticated store.

## Setup and use

1. Install PTHelper on the paired iPhone and Apple Watch. Sign in or continue as a guest on the iPhone, and schedule a routine.
2. Enable **Workout reminders** in the iPhone Schedule settings.
3. Open PTHelper on the watch, tap **Sync with iPhone**, and enable **Watch reminders**. Allow notifications when prompted.
4. A watch reminder offers **Start Workout** and **Snooze 9 Minutes**. Starting opens the watch player directly. Snoozing schedules a replacement on the watch and updates the phone when connected.
5. The player shows the exercise name, set and side, demonstration, and timer. Timed holds advance through sets, sides, rests, and exercises. Repetition exercises show elapsed time and require **Set done**; no repetitions are assumed from elapsed time. Swipe up for instructions, extra rest, skipping with a reason, or ending early.
6. Review and tap **Save workout**. Completed, partial, and skipped work syncs into the iPhone's existing progress logs. Offline results remain on the watch until the phone acknowledges them.

Bundled exercises use the same animation data and renderer as the iPhone. Reduce Motion shows a still pose. Custom photos transfer as small JPEGs; custom videos transfer a still frame. Instructions remain available if an exercise has no demonstration or an image is still syncing.

## Sync and reminders

- WatchConnectivity transfers a bounded schedule snapshot (up to 60 sessions, excluding sessions more than seven days overdue, with a 60 KB payload limit) and sends custom images separately. Open the iPhone periodically to generate additional recurring sessions and refresh the watch cache.
- Once the watch has notification permission and confirms a schedule snapshot, it owns reminder delivery for those session IDs and dates; corresponding pending iPhone alerts are removed. Added/edited sessions and sessions outside the watch cache keep phone reminders until the watch confirms them. Turning off Watch reminders or uninstalling/unpairing the watch restores phone delivery when the devices reconcile. With Watch reminders off, iPhone notifications can still mirror to the watch under Apple's notification settings.
- The watch can play cached routines, snooze, and save results offline. Commands are journaled before transfer. Acknowledgements and per-run sequence numbers make retries safe and prevent older messages from rewinding progress or duplicating logs.
- Account changes clear watch schedule, active work, pending commands, and cached custom images when the new context arrives. Commands also carry an account and sync epoch, so work queued before an account change cannot write to the new account. An offline watch learns about sign-out on its next connection.
- Deleted/rescheduled sessions, changed exercises or targets, and simultaneous phone workouts reject late watch results and keep the watch results visible for review. Opening an active session on the iPhone takes control using its latest received checkpoint; the watch pauses when that update arrives.
- Workout state is saved locally every active second and restored paused after termination. A physical therapy extended runtime supports a lowered wrist. Runtime expiration pauses the workout; large timer gaps never credit unattended work.

## Development and validation

The shared `PTHelper` scheme builds and embeds the watch app and runs `PTHelperTests`. The `PTHelperWatch` scheme builds/runs the watch app directly. The watch has no Supabase dependency and transfers neither credentials nor the database. Notification text contains no routine names or medical details.

Automated coverage in `WatchWorkoutTests` checks timed side completion, partial results, duplicate finish delivery, delayed snoozes, account/epoch isolation, deleted/rescheduled/clinical sessions, changed prescriptions, concurrent phone runs, out-of-order progress, and elapsed timer behavior. Existing reminder and workout tests remain applicable because the watch reuses `RoutinePlayer` and `WorkoutRecorder`.

Before distribution, validate on a physical paired watch: first-install permission flow, native reminder delivery with the phone locked, Start and Snooze from the notification, a lowered wrist during a timed hold, disconnect/reconnect with saved results, custom photo/video still transfer, denied permissions, and account switching. Simulator behavior does not establish physical-device notification routing or extended runtime guarantees.
