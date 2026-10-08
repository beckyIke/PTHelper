# PTHelper routine player proposal

The exercise player becomes a focused session screen: movement first, one clear countdown, a large Pause button, and a persistent preview of what comes next. Keep PTHelper’s sky blue and sage palette; use sage for rest, with explicit phase labels so color is never the only indicator.

Open `routine-player.html` for the interactive concept. `routine-player-overview.png` shows movement, rest, and detailed instructions. The Settings and Skip / snooze tabs preview additional sheets. The first phone demonstrates the session flow; the other two are reference views. The illustration is a layout placeholder. The app would use its existing exercise-specific animations and descriptions. The design is now implemented in the SwiftUI app; native captures are in `native-routine-player/`. The existing stick figure appearance and movement are preserved, with display sizing as the only animation-related change.

## Main screen

- Top: routine name, exercise position, routine progress, exit, and settings.
- Main area: exercise name, current set and side, a generous animation area, and one short technique cue.
- “How to do this” opens detailed instructions from the bottom.
- Timer: large, stable numerals with “Hold,” “Get ready,” or “Paused” context. Avoid two competing countdowns.
- Bottom controls: Restart, a dominant Pause / Resume button, and a labeled Skip / snooze action.
- “Up next” names the next side, set, or exercise and the intervening break.

## Routine and break behavior

Run the full sequence: preparation → exercise set / side → break → next set / side → exercise break → next exercise → session review. Timed holds advance automatically; repetition-based exercises show the prescribed rep count and use an explicit “Set done” action instead of assuming repetitions were completed on a timer.

Default to automatic continuation. Break duration has separate settings for sets / sides and exercises. A rest screen shows its countdown, the next movement, equipment or position changes, “+15 sec,” “Start next now,” and Pause. Skipping a break does not require a reason and never counts an exercise as completed.

If automatic continuation is disabled, wait for “Start next” at each transition. Before returning from an interruption, preserve the exact set, side, and time. In the app, pause on backgrounding or an audio interruption and resume only on user action. Provide a short preparation countdown before the first exercise and after a full restart.

## Bottom sheets

| Sheet | Content and behavior |
| --- | --- |
| Settings | Independent toggles for countdown sounds, reading instructions aloud, and haptic cues; automatic continuation; both break durations. Persist preferences. Break changes apply to the next break. |
| Instructions | Exercise-specific setup, numbered movement steps, breathing and technique cues, equipment, easier variations, and “Read instructions aloud.” Medium and expanded sheet sizes; scroll for longer content. |
| Skip / snooze | Two explicit choices, an explanation of the result, and a required reason. Confirmation stays disabled until the reason is complete. |
| Restart | Explain that restarting returns this exercise to set 1 and preserves other exercises. Offer “Restart exercise,” “Just restart this hold,” and Cancel. |

Opening a sheet pauses both the timer and movement animation. Dismissal leaves the exercise paused. “Resume exercise” explicitly resumes. Reading instructions also pauses the timer; automatically read the next exercise’s instructions before its preparation countdown, then wait for readiness. Do not speak over countdown sounds. Native speech should support stopping playback and respect the selected audio preferences.

## Skip and snooze

**Recommended meaning of Snooze:** move the unfinished portion to the end of the current routine. It is visibly labeled “Snooze — do later in this routine,” rather than implying that a reminder has been scheduled. This is a proposed default pending the user’s preference.

Require a reason for both skip and snooze, using neutral language:

- Pain or discomfort
- Too difficult right now
- Feeling tired
- No equipment or space
- Short on time
- Something else — requires a short explanation

Skip leaves the remaining work out of this session. Snooze preserves completed sets and sides, adds only the unfinished work to the remaining queue, and introduces the usual transition break. On return, show “Saved for later” and resume at the unfinished hold. If no other exercise remains, make the consequence explicit: “Take a break, then return to this exercise,” with options to rest longer or skip today. Do not show a new-exercise preview when the same exercise is returning.

The session review distinguishes completed work, partial work, skipped exercises with reasons, and work not attempted. Snooze is a scheduling action in the session history, not a completed exercise or a permanent skipped result. If a snoozed exercise is completed later, its final row reflects the combined completed work without counting it twice. Restarted attempts remain available in history without inflating the prescribed completion total. Allow the user to review or correct an accidental skip before saving.

Fully completed routines are recorded automatically when the last set finishes, including workouts started manually without a schedule. The review confirms “Saved to Progress”; adding notes or pain ratings updates the existing results. A manual run fulfills a pending session for that routine today, or creates a new completed session when none is pending. Partially completed or skipped routines still use “Save & finish” after review.

## Accessibility and implementation notes

Use native bottom sheets, Dynamic Type, VoiceOver labels, and at least 44-point touch targets for the app. Preserve controls at larger text sizes by allowing the content area to scroll. Announce phase changes and the final countdown, rather than announcing every second. Offer Reduce Motion behavior and a static demonstration frame. The main interaction must work with all sound disabled.

The current `TimedSequence` handles timed sets, sides, and their breaks. A routine-level coordinator would connect exercises, preparation, narration, deferred work, and exercise transitions. Explicit attempt and outcome records are needed: the current session setup initializes logs with target quantities, and Skip uses the same navigation callback as Next. The redesign must record actual completed work before enabling automatic session saving.

The browser concept demonstrates navigation, countdowns, breaks, required reasons, reordering, and restart. Browser speech and chimes depend on browser support. It uses sample timed exercises and a shared static illustration; exercise-specific animation, native haptics, repetition entry, persistent session results, and full interruption recovery belong to implementation.
