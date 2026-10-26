# Private custom exercises

Open **Library → +** as a guest or signed-in user, and enter the exercise instructions and targets. The Demonstration section accepts one image or video from Photos or Files. Open your custom exercise and choose **Edit** to replace or remove its demonstration. You can also create an exercise from the routine's exercise picker.

Guest exercises and demonstrations stay on the local device and are available to anyone using that device's guest mode. A persistent guest identity retains them across app restarts and leaving and returning to guest mode. Signing in does not transfer guest content to the account or upload it to Supabase; return to guest mode to access it. The editor and exercise details label guest content **On this device**.

Signed-in users' custom exercises belong to their account and are also stored locally. Guest content and each account's content remain separate. Demonstrations are copied into owner-specific app storage; they are not uploaded to the shared exercise catalog. The paired Apple Watch receives compact approved animations and demonstration stills for scheduled workouts; raw videos remain on the iPhone. Photos are resized to at most 2048 pixels and saved without their original metadata. Videos retain their original content. Imports are limited to 200 MB.

Ownership checks cover library search, exercise selection, related routines, scheduled sessions, history, progress totals, and demonstration playback. Adding a private exercise makes its containing routine and sessions private, including existing result records. Ownership remains on records if their exercise or routine relationship is removed. Switching accounts rebuilds the navigation state and stops the previous demonstration. Existing unowned library records retain their previous device-local behavior; ownership is not guessed for legacy custom exercises.

Built-in exercise animations retain their existing artwork and movement data. A custom exercise never inherits an unrelated animation merely because its name matches a built-in exercise. Shared-library refreshes only update public, non-custom records.

Tests cover persistent guest identities, guest/account separation, demonstration persistence, photo decoding, unchanged video copying, oversized/invalid file rejection, owner checks, and path validation. SwiftData integration tests cover guest creation/editing after reopening a local store, account ownership, unauthorized editing, relationship privacy, and protection of both guest and account exercises during public-library refreshes.

Custom videos can also produce private [stick-figure animations](video-generated-animations.md). The creator trims a segment, reviews tracking, and approves the figure before it becomes the preferred workout demonstration.
