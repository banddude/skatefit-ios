# SkateFit for iOS

SkateFit is a native SwiftUI workout app. It shares its exercise catalog and
demonstration videos with
[SkateFit for Android](https://github.com/banddude/skatefit-android-prototype)
through [skate-fit-files](https://github.com/banddude/skate-fit-files).

## App behavior

- Browse, search, and filter the workout catalog; save favorites and editable
  playlists locally.
- Read the selected difficulty's instructions, equipment, target muscles,
  training purpose, and form/safety guidance. Cards show exercise counts rather
  than estimated workout durations.
- Preview individual exercises without creating workout history, or use
  **Start Workout** to track actual active time. Instructions and backgrounding
  pause a tracked session; resuming and saving require explicit actions.
- Download videos on demand or queue a complete workout. The Downloads screen
  shows progress and unique completed-file storage, supports stopping after the
  current video, and confirms video cleanup.
- Keep confirmed sessions in local history. Optionally export a saved session to
  Apple Health with workout write permission. No Health data is read and no
  calories, heart rate, distance, or completed repetitions are inferred.

See [session and HealthKit behavior](docs/healthkit-and-sessions.md) and the
[cross-platform behavior contract](https://github.com/banddude/skatefit-android-prototype/blob/main/docs/parity.md).
Favorites, playlists, downloads, and history remain local to each installation;
there is no cross-device or cross-platform account sync.

## Content and offline use

The app includes a reviewed `skatefit/workouts.json` catalog, so first launch can
show instructions without a network connection. Startup selects the newest valid
content revision from the bundle and cache, preferring the cache when revisions
match. A network refresh cannot downgrade that revision. Failed refreshes keep
usable content, downloaded videos, and the user's library intact.

The current bundle contains 7 workouts, 63 exercise entries, and references 54
distinct videos. Video downloads are validated before replacing completed files.
Shared clips count once in storage totals. Downloads may continue while browsing
within the app; they are not guaranteed to continue if iOS stops its process.

Catalog changes belong in the shared repository. Review the
[content audit](https://github.com/banddude/skate-fit-files/blob/main/docs/content-audit.md)
and update the catalog-wide `content_revision` for future corrections. Refresh
both app bundles from the same reviewed file. Preserve established workout names
and filenames unless an explicit identity and media migration is supplied.

## Build and test

Open `skatefit.xcodeproj` in Xcode and use the shared **skatefit** scheme. The app
deployment target is iOS 16.6; the checked-in test targets require an iOS 18.2 or
newer simulator. Git LFS must resolve the small playback fixtures before running
the playback tests.

From a checkout on a Mac with Xcode and Git LFS installed:

```sh
git lfs pull
xcrun simctl list devices available
xcodebuild -project skatefit.xcodeproj -scheme skatefit \
  -configuration Debug \
  -destination 'platform=iOS Simulator,id=SIMULATOR_UDID' \
  test CODE_SIGNING_ALLOWED=NO
```

Replace `SIMULATOR_UDID` with an available compatible simulator's identifier.
The test suites cover discovery/library behavior, reviewed offline content,
cache and download validation, playback lifecycle, session timing and local
history, HealthKit authorization/export failures, and native user flows.

The [iOS GitHub workflow](.github/workflows/ios.yml) resolves the playback fixtures,
boots an available iPhone simulator on a hosted Mac, and runs the shared scheme's
unit and interface tests without production signing. It preserves the test log
and Xcode result bundle as a downloadable artifact for 14 days. The simulator
bootstrap and test action have explicit time limits, and test diagnostics are
disabled to avoid prolonged collection after a failed assertion.

## Release validation

Use the existing app identifier and a provisioning profile with HealthKit enabled
for a signed device build. Simulator builds do not validate App Store signing or
real-device Health permissions. Before public release, verify Health grant,
denial and revocation, exported duration after pauses, locked-device behavior,
offline playback, storage pressure, VoiceOver, and large text on physical devices.

The shared [privacy policy](https://banddude.github.io/skate-fit-files/privacy.html)
describes local data, optional Apple Health writes, and requests to GitHub for
content. The exercise audit documents the basis for the guidance; it does not
establish that every routine is suitable for every individual or that every
written modification is demonstrated in its video.
