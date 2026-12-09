# Workout sessions and Apple Health

## User-visible behavior

- **Start Workout** starts an in-app session clock. Opening a single exercise is an untracked preview.
- The clock uses Swift's monotonic `ContinuousClock`, which advances during device sleep. Changing the device clock cannot add active time, and sleeping while paused does not shift later Health timestamps earlier. Pause, opening instructions, an inactive scene, and leaving the app stop active time. Returning requires **Resume**.
- **Finish** pauses the clock and freezes the proposed end. **Save Workout** asks the user to confirm the recorded activity. Video playback, page changes, and reaching the last exercise never imply exercise completion. Cancel leaves the session paused; discard does not create history.
- Confirmed sessions are written atomically to a protected local file before the UI dismisses. A failed write leaves the unsaved session available for retry. Unreadable existing history is retained, and mutations are blocked instead of replacing it.
- History records a stable session UUID, workout ID/name snapshot, chosen difficulty, start/end, and measured active seconds. No repetitions, exercise count completed, calories, heart rate, or distance are inferred. Unfinished sessions are not restored after process termination.

## Optional Apple Health export

Each history item has an explicit **Save to Apple Health** action. The person selects the activity that describes what they did: Other Workout, Functional Strength Training, or Flexibility. No activity type is inferred from a catalog title. The screen explains that exporting a session already recorded by a watch or another app could duplicate that activity.

The integration requests only permission to **write workouts**. The read set is empty, and no quantity samples are created. It checks HealthKit availability first and checks actual workout sharing authorization after the permission flow. A successfully completed authorization request is not treated as permission granted. Denial, unavailable devices, interrupted saves, and storage errors leave the local workout intact.

`HKWorkoutBuilder` builds a workout from the recorded start/end and actual active intervals. Pause/resume events exclude inactive gaps, including a trailing pause. Session dates are anchored to the wall-clock start plus monotonic elapsed time. Whole active seconds are displayed by rounding down; HealthKit retains the subsecond precision of the intervals. No sensor/live-workout capability, Apple Watch app, heart-rate collection, activity-ring guarantee, or background workout continuation is claimed.

The export choice is persisted before writing to HealthKit. Metadata includes the immutable session UUID in `HKMetadataKeySyncIdentifier` and a constant `HKMetadataKeySyncVersion` of 1. Retrying after an interrupted response uses the same identity and payload. The local success marker is only written after HealthKit returns successfully. A nil workout result without an error is treated as success, as Apple documents that this can occur while the device is locked. The app does not read Health to reconcile later deletions: history says when it exported, not that the record still exists in Health.

Deleting local history does not delete Health records. The confirmation explains that exported records can be removed in the Health app.

## Platform setup and validation

The app target enables `com.apple.developer.healthkit`, and Info.plist has both Health usage descriptions. No Health access entitlement for clinical records or background delivery is enabled. Release provisioning must include the HealthKit capability for the existing app identifier. `PrivacyInfo.xcprivacy` declares approved reason CA92.1 for the app's own UserDefaults preferences, favorites, playlists, and content-refresh metadata.

Unit coverage includes monotonic timing, repeated pause/resume, confirmation delay, zero-time rejection, persistent fractions, failed writes, corrupt history preservation, duplicate session IDs, denied/unavailable Health access, actual authorization checks, concurrent export, interrupted local confirmation, stable Health sync metadata, and pause events. Player regressions cover asynchronous loading, a stale download after navigation, and pausing detached/offscreen videos.

Before a public release, exercise real-device Health permission grant/denial/revocation, locked-device behavior, and the resulting Health workout duration using a development-signed build. Simulator tests and mocks do not prove physical-device authorization or production provisioning.

## Apple references

- [Authorizing access to health data](https://developer.apple.com/documentation/healthkit/authorizing-access-to-health-data)
- [requestAuthorization(toShare:read:completion:)](https://developer.apple.com/documentation/healthkit/hkhealthstore/requestauthorization(toshare:read:completion:))
- [authorizationStatus(for:)](https://developer.apple.com/documentation/healthkit/hkhealthstore/authorizationstatus(for:))
- [HKWorkoutBuilder](https://developer.apple.com/documentation/healthkit/hkworkoutbuilder)
- [HKWorkoutEvent](https://developer.apple.com/documentation/healthkit/hkworkoutevent)
- [finishWorkout(completion:)](https://developer.apple.com/documentation/healthkit/hkworkoutbuilder/finishworkout(completion:))
- [HKMetadataKeySyncIdentifier](https://developer.apple.com/documentation/healthkit/hkmetadatakeysyncidentifier)
- [Synchronize health data with HealthKit, WWDC20](https://developer.apple.com/videos/play/wwdc2020/10184/)
- [ContinuousClock](https://developer.apple.com/documentation/swift/continuousclock)
- [Required-reason API declarations](https://developer.apple.com/documentation/bundleresources/app-privacy-configuration/nsprivacyaccessedapitypes/nsprivacyaccessedapitypereasons)
