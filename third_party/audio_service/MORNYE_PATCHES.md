# Local audio_service 0.18.19 patch

Source: the published `audio_service` 0.18.19 package (MIT; see LICENSE).
Only runtime sources are vendored. This replaces the same dependency, without
adding another playback engine or native SDK.

The root `pubspec.yaml` uses this copy as a path dependency
(`audio_service: path: third_party/audio_service`), so the version is the one
in this folder's `pubspec.yaml` (0.18.19, unchanged from upstream).
`example/`, `test/`, `analysis_options.yaml` and `darwin/audio_service/.swiftpm`
from the upstream package are not vendored.

## Patches

- On Android 10 and later the playback service also declares an active
  connected device while Direct USB streams to a DAC. The native player
  updates the existing foreground notification on the main thread. Ordinary
  playback asks for the media playback service type alone.

- Android: accept renderer shell arguments via
  `AudioServicePlugin.setFlutterEngineArguments` before shared engine creation.
  The app supplies its device compatibility flags in `Application.onCreate`;
  fragment shell arguments arrive too late when attaching this cached engine.
  This also covers engine creation by a background media service.
- Android: register app channels on the shared engine through
  `AudioServicePlugin.setFlutterEngineConfigurator`, also set in
  `Application.onCreate`. `getFlutterEngine` calls it after creating the
  engine and before running Dart, whichever component creates it. Android
  Auto can start the service and engine without an Activity, so playback
  channels registered only by the Activity would be missing. Setting it
  after the engine exists throws.
- Android: include custom media actions in MediaStyle notifications on Android
  12 and older. Upstream exposes them only through PlaybackState, which hides
  them on those versions. Keep custom action order and compact indices aligned.
  AudioService.java adds each custom control as a notification action with
  its own PendingIntent. Without an activity class, the intent is a broadcast
  to `MediaButtonReceiver` with the new `ACTION_CUSTOM`
  (`com.ryanheise.audioservice.intent.action.CUSTOM`), which calls
  `AudioService.handleCustomNotificationAction` and so the session's
  `onCustomAction`.
- Android: allow a custom action to supply an explicit in-app activity class
  using the `mornye.activity` extra. Its notification PendingIntent opens the
  output picker directly. These activity controls are excluded from
  PlaybackState custom actions: background launches from media-session binder
  callbacks are blocked on newer Android. Use its native output switcher.
  This is only for app-owned controls, not extension input. No app code
  (Dart, Kotlin or Swift) currently sets `mornye.activity`.
- Android: bound retained browser metadata to 256 recent items with
  `PinnedMetadataCache`. The active queue and current item stay pinned so
  notification, Android Auto and browser lookups survive recent-item eviction.
  Replacing the queue and clearing the service release their pinned metadata.
  To support eviction, the `ServiceListener` queue and play-item callbacks
  take a `MediaDescriptionCompat` instead of `MediaMetadataCompat`.
  AudioServicePlugin.java resolves the metadata from the cache, then from
  the description extras (browsed items carry it under
  `com.ryanheise.audio_service.metadata`), then from Dart `getMediaItem`.
  After `onDestroy`, metadata writes throw instead of repopulating the cache.
  PinnedMetadataCacheTest.java (JUnit, under `android/src/test`) covers it.
- Android: the explicit and download extras of a media item go into its
  description as longs, the type cars read. A small Dart int would arrive as
  an `int`, which `Bundle.getLong` answers with 0.
- Android: `setMediaItem` and `setQueue` run on one serial `mediaWorker`
  executor per handler interface, instead of a new single-thread executor per
  call. Each call captures the current `AudioService` and fails with "Audio
  service is no longer attached" when the service changed or the interface
  was destroyed; `destroy()` also clears the method handler and shuts the
  executor down.
- Android: queue positions read a published, immutable queue snapshot without
  taking the service monitor. Artwork decoding and queue publication can hold
  that monitor on the media worker; an Android Auto insertion callback on the
  main thread must not wait for them. Clearing the service replaces the queue
  snapshot instead of mutating one a callback might still be reading.
- Android: reuse native notification actions and PlaybackState custom actions
  while the controls are equal. Position-only updates previously rebuilt all
  actions and PendingIntents on the main thread twice per second. A changed
  control or service configuration rebuilds them; compact layout changes keep
  the existing actions. The app's instrumented
  `AudioServiceResponsivenessTest` covers slow artwork, queue snapshots,
  action reuse, changed controls and configuration invalidation.
- Android: close the `ParcelFileDescriptor` used for content artwork after
  decoding, including failure paths. The service listener stays attached while
  an Activity retains its Flutter engine across service recreation; engine
  detachment clears the listener with its handler interface.
- Android: map queue item artwork through
  `AudioServicePlugin.setQueueArtResolver`, set in `Application.onCreate`.
  Android Auto's queue view loads each queue item's icon URI in its own
  process, so an app-private `file://` cover shows nothing there; the app
  maps covers in its cover folders to its read-only cover provider's
  `content://` URI (the same URI the item's browse entry has). `raw2queue`
  applies it to the `QueueItem` description only: the item's
  `MediaMetadataCompat`, the metadata cache, the playing item, the
  notification and the lock screen keep the original artwork. A null
  answer, a resolver that throws, or no resolver keeps the description as
  it was.
- Android: bound the decoded notification art. Upstream keeps every decoded
  cover in an `LruCache` of one eighth of the Java heap (16 to 64 MB) that
  only `onDestroy` empties. `AudioService` now keeps the current cover and
  the two before it in `RecentArtCache` (new, covered by
  `RecentArtCacheTest.java` under `android/src/test`), and `onTrimMemory` at
  `TRIM_MEMORY_RUNNING_LOW` or above (on Android 14 and later the only levels
  sent are `TRIM_MEMORY_UI_HIDDEN` and `TRIM_MEMORY_BACKGROUND`) drops all
  but the entry holding the current `artBitmap`. Eviction never recycles: the
  notification and session keep what they show, and a replay of an evicted
  cover decodes it again on the media worker. `loadArtBitmap` also scales each
  decoded cover down to `MediaArtwork.MAX_DIMENSION` (512 px) with
  `MediaArtwork.bound`, the same `createScaledBitmap` call `MediaArtwork.copy`
  makes, and recycles the decoded bitmap. The session's 512 px copies keep
  their pixels; the notification's 256 px large icon is now scaled from the
  512 px bitmap instead of from up to 1023 px (owner-approved). The app's
  instrumented `MediaControlMetadataTest` covers the 512 px bound.
- Android: reuse the session's and notification's copies of the current
  cover while it is the same bitmap. The app's lock screen lyrics send the
  playing item again with each lyric line as its title, and each send copied
  the cover twice at 512 px for the session (`ALBUM_ART`, `DISPLAY_ICON`)
  and once at 256 px for the notification's large icon, about 2.3 MB on the
  main thread per line. `ArtCopies` (new, covered by `ArtCopiesTest.java`
  under `android/src/test`) keeps one copy per key for the current
  `artBitmap`; `MediaArtwork.forSession(metadata, copies)` and
  `MediaArtwork.copy(source, size, copies, key)` use it, the one-argument
  `forSession` (used by `MediaControlMetadataTest`) still copies. Each key
  still gets its own copy, a recycled copy is made again, a recycled cover
  has none (as before), another cover drops the kept copies without
  recycling them, and `onDestroy` clears them. `publishMetadata` also skips
  its playback state refresh when the state already names the item's media
  ID, since the refresh only adds that ID. The notification is still
  rebuilt, as its title changes. The serial `mediaWorker` makes the copies
  of a new cover before it posts the metadata, in a place of their own
  (`ArtCopies.forSource`), so the main thread finds them ready.
- Darwin: `setMediaItem` reuses the last `MPMediaItemArtwork` while its
  `artCacheFile` has the same path, device, inode, size and modification time
  (`artworkForFile:`), instead of reading the file into a new image and
  artwork for each media item (two to four per song). `updateNowPlayingField`
  treats `NSNull` and a missing field as equal: upstream counted an item
  without an album or `isLive` (the app sends neither) as changed on every
  call, so each call reassigned `nowPlayingInfo`. A media item that changes
  nothing now leaves `MPNowPlayingInfoCenter` alone, and the system keeps
  advancing the elapsed time it last got. `stopService` empties the retained
  `nowPlayingInfo` fields together with the center's, so the next update
  sends every field again.
- The Android build (`android/build.gradle.kts`) uses the host app's AGP version,
  compileSdk 37, `androidx.media:media` 1.8.0, `androidx.core:core`
  1.20.0, and `junit:junit:4.13.2` for tests. The build drops
  `-Xlint:deprecation` because androidx.media 1.8 deprecates the whole compat
  media-session API this plugin uses. The Gradle wrapper uses 9.9.4 to
  match the app's Android toolchain.
- On iOS, `AudioService.refreshNowPlayingInfo()` restores Now Playing after
  the app recovers its audio session. The plugin also checks once when
  playback becomes ready or the route changes. It republishes for CarPlay
  or a missing system card only while playing, without activating audio.
  Updates preserve the cover and project elapsed time from the last state.
  The item identifier is a digest so private paths stay out of Now Playing.
  `setQueueCount` sends only changes in queue length. The plugin pairs the
  count with the playback state's absolute index when it is in range.
- iOS: `nameNowPlayingApp` names the app itself as the sender of its songs
  when the signature carries another app ID, as re-signing can leave it. iOS
  takes the sender from the `application-identifier` entitlement, and
  CarPlay's full Now Playing page drops songs whose sender is not the bundle
  ID it opened. The dashboard card has no such check. It runs once, before
  the first song, and calls the private `MRMediaRemoteSetParentApplication`,
  looked up by name. A copy whose IDs match never calls it.
- iOS 26: `AudioService.setMovingCover()` offers a local video as the moving
  cover of one item. AudioServicePlugin.m publishes it under
  `MPNowPlayingInfoProperty1x1AnimatedArtwork` or `3x4AnimatedArtwork` by the
  video's shape, only for keys in `supportedAnimatedArtworkKeys`, and leaves
  it out in Low Power Mode and with Reduce Motion. It is dropped when an item
  with another id and another `artUri` arrives. A video outside the app's
  container is copied to the temporary folder first, one at a time, since the
  system reads it itself. `lib/providers/moving_cover_wiring.dart` in the app
  calls it.
- Dart: `_observeQueue` in `lib/audio_service.dart` sends the queue to the
  platform only on Android, the only plugin that reads it. The darwin plugin
  answers `setQueue` with `@{}` and drops it, the web plugin's `setQueue` is
  a no-op, and the app's desktop sessions (SMTC, MPRIS) inherit the no-op of
  `NoOpAudioService`, yet each queue change mapped and encoded every item
  (about 10 MB for 20,000 songs). `preloadArtwork` still runs on every
  platform. On Android an idle change is sent at once; while a `setQueue` is
  in flight, later changes keep only the newest queue, which is sent as soon
  as the in-flight call completes or fails, so the native queue always ends
  on the latest change and keeps its place among `setMediaItem` and
  `setState` calls. The app's
  `test/audio_service_queue_platform_test.dart` covers it. On upgrade, check
  whether upstream now reads the queue on another platform (then widen the
  check) or coalesces queue sends itself.
- Android/Dart: bound the platform session queue to 500 entries before
  creating message objects. A window initially keeps 100 entries before the
  current one, with the remaining space after it; it shifts when playback
  gets within 50 entries of an edge that has more songs beyond it. Index-only
  playback updates also move the window. The handler retains its full queue
  and logical playback index. Nonzero windows stamp absolute indices under
  `com.ryanheise.audio_service.queueIndex` in message extras; caller-supplied
  values cannot override the stamp. `QueueItemIndex` gives native queue
  entries those IDs, so `setActiveQueueItemId` and `skipToQueueItem` use the
  full logical index even while a newer window is pending. Position-based
  native insert/remove requests map through the currently published window.
  Old payloads without the private extra retain their positional IDs. Media
  IDs, artwork, current-item metadata, browser results, preload behavior and
  other platforms are unchanged. Android Auto, watches and system queue
  views see the window (owner-approved). The app's queue-platform test covers
  mapping, mutations, pending sends, codec size and platform scope;
  `QueueItemIndexTest.java` covers native and legacy ID handling.
- Dart: on Android, `_observeQueue` holds back a queue whose window has the
  same start, length and entries as the last send except for the `artUri`
  or `extras` of some entries (same id and other fields; `rating` by
  identity) for `AudioService.androidQueueArtworkDelay` (3 s). The app swaps
  in a downloaded song's embedded cover just after the song starts, and
  re-sending up to 500 entries then landed in the song change. The playing
  item still goes out at once through `setMediaItem`, so the notification,
  lock screen and session show the new cover immediately; only the queue
  row (Android Auto, system queue views) keeps the old cover until the held
  send. Further artwork-only changes join it. Any other change, a window
  move, or a held send's timer sends the newest window; a failed send
  forgets the last window, so the next change goes out at once. In-app
  listeners and other platforms are unaffected. The queue-platform test
  covers it.
- Android uses unsigned 8-bit PCM for the short track that claims media
  buttons at play and resume. The neutral value is 128. Filling it with
  zeros caused a pulse before the song started. The 2,048 frames at
  44.1 kHz play once per run of playback. Pause, stop and service teardown
  release the track. Android can still report a static track as playing
  after the buffer ends and send another player's next Play here (#1231).
- Android: interpret rapid presses of a headset's single multifunction button
  (`HEADSETHOOK` or the Android-rerouted `MEDIA_PLAY_PAUSE`) as transport
  gestures. One press toggles play/pause after Android's 300 ms multi-click
  window, two presses skip forward and three or more skip back. Dedicated
  next/previous keys still dispatch immediately, and a pending gesture is
  discarded when the media session is released. `HeadsetClickTrackerTest.java`
  covers the gesture mapping.

Android 13+ still chooses the positions and built-in transport icons in System
UI. We preserve real play/pause/previous/next semantics for headsets, lock screen
and Android Auto instead of disguising them as unrelated custom actions.

## Changed Files

Compared against the pub.dev 0.18.19 package in the local pub cache:

- `android/build.gradle.kts`, `android/gradle/wrapper/gradle-wrapper.properties`
- `android/src/main/java/com/ryanheise/audioservice/ArtCopies.java` (new)
- `android/src/main/java/com/ryanheise/audioservice/AudioService.java`
- `android/src/main/java/com/ryanheise/audioservice/AudioServicePlugin.java`
- `android/src/main/java/com/ryanheise/audioservice/MediaArtwork.java` (new)
- `android/src/main/java/com/ryanheise/audioservice/MediaButtonReceiver.java`
- `android/src/main/java/com/ryanheise/audioservice/HeadsetClickTracker.java` (new)
- `android/src/main/java/com/ryanheise/audioservice/MediaButtonSilence.java` (new)
- `android/src/main/java/com/ryanheise/audioservice/PinnedMetadataCache.java` (new)
- `android/src/main/java/com/ryanheise/audioservice/RecentArtCache.java` (new)
- `android/src/main/java/com/ryanheise/audioservice/QueueItemIndex.java` (new)
- `android/src/test/java/com/ryanheise/audioservice/ArtCopiesTest.java` (new)
- `android/src/test/java/com/ryanheise/audioservice/PinnedMetadataCacheTest.java` (new)
- `android/src/test/java/com/ryanheise/audioservice/RecentArtCacheTest.java` (new)
- `android/src/test/java/com/ryanheise/audioservice/QueueItemIndexTest.java` (new)
- `android/src/test/java/com/ryanheise/audioservice/HeadsetClickTrackerTest.java`
- `android/src/test/java/com/ryanheise/audioservice/MediaButtonSilenceTest.java` (new)
- `darwin/audio_service/Sources/audio_service/AudioServicePlugin.m`
- `lib/audio_service.dart`
- `lib/src/android_queue_window.dart` (new)

## Upgrading

1. Fetch both versions: `dart pub cache add audio_service --version 0.18.19`
   and the same for the new version.
2. Record the local patch:
   `diff -ru ~/.pub-cache/hosted/pub.dev/audio_service-0.18.19 third_party/audio_service`.
3. Replace the runtime sources with the new upstream files, then re-apply
   each patch above by hand. Check first whether upstream now configures
   engines it creates, shows custom
   actions on Android 12 and older, bounds its metadata cache or art cache,
   reuses its media executor, or compares Now Playing fields with `NSNull`.
4. Keep the Gradle values in step with the app's `android/app/build.gradle.kts`.
5. Test notification controls on Android 12 or older and on Android 13+,
   Android Auto browsing, and iOS lock screen controls after a video plays.
6. Run `flutter pub get` so the root `pubspec.lock` records the new version,
   and update this file.
