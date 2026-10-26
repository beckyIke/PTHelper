# Workout reminders

In **Schedule → Workout reminders**, enable reminders and allow iOS notifications. This setting is
saved separately for each account or guest identity. If permission was declined, use **Enable
Notifications in Settings**. Returning to the app refreshes permission and pending alerts.

A device-local alert appears at each scheduled workout's start time. Its text is generic; routine
names, exercise names and clinical details do not appear on the lock screen. Press and hold or expand
the notification to see **Start Workout** and **Snooze 9 Minutes**. Tapping the notification itself
also opens the workout. Start waits for the local schedule to load and does not interrupt another
workout already open in the main tab view.

Snooze schedules one replacement alert 540 seconds after the button press. It works without opening
the app, persists across relaunches, and leaves the intended workout time unchanged. Repeated snoozes
replace the same alert. Starting the workout from either the alert or inside the app cancels its
reminder. Completion, deletion, cancellation, changes to access and removal of the routine also
cancel stale alerts. A rescheduled session gets a reminder for its new time and discards the old
snooze. Turning reminders off or explicitly signing out removes this feature's alerts.

These reminders cover personal and guest sessions in **Schedule**. The separately authenticated
**Clinic care** store is excluded; background notification actions do not unlock or read it.
Recurring routines use their existing generated sessions. iOS limits pending local notifications
to 64; PTHelper queues the nearest eligible sessions within the space available and refills the
queue when the app opens or the schedule changes. Open the app periodically to extend reminders
for recurring schedules. Notifications do not require a push server or internet connection. Focus,
Scheduled Summary, notification settings and device state can delay or silence alerts.

Automated tests use an isolated SwiftData store and notification client to verify schedule identity,
9-minute snoozing, relaunch behavior, repeated snoozes, routing, cancellation, rescheduling,
permissions, account isolation, queue limits and retrying delivery errors. Physical-device validation:

1. Enable reminders and schedule a workout a few minutes ahead; background or close the app.
2. Expand the alert and tap Snooze; confirm one replacement arrives 9 minutes after the tap.
3. Tap Start Workout with the app closed and confirm the correct session opens.
4. Snooze another alert, then start or delete its workout inside the app; confirm no stale alert arrives.
5. Decline permission, enable it in Settings, then return to the app and verify reminders recover.
