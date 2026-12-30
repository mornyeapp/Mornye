# Local Android audio patch

Based on audioplayers_android 5.3.0 (license retained in LICENSE).

The root `pubspec.yaml` overrides the federated package with this copy
(`dependency_overrides: audioplayers_android: path:
third_party/audioplayers_android`), next to `audioplayers: ^6.8.1`. The
version is the one in this folder's `pubspec.yaml` (5.3.0, unchanged).

## Patches

### Playback thread

`AudioplayersPlugin` serializes method calls on an owned `HandlerThread` with a
Looper. MediaPlayer construction, source changes, reset, release and transport
commands stay on that thread. A slow media-service reset therefore does not
hold Android's input/UI thread. Audio focus and SoundPool load callbacks return
to the same owner; Flutter event-channel registration and delivery stay on the
main thread. `create` replies only after that registration: Dart listens as
soon as the reply lands, and a stream with no handler then loses every event,
which left playback loading forever. Method errors carry serializable details.

Detaching removes channel handlers immediately and queues cleanup without
waiting on the UI thread. The retired worker exits after cleanup, and its
captured callbacks cannot enter a replacement engine. Instrumentation tests
hold a real wrapper's reset, verify the main Looper still runs and later player
commands wait, and exercise native prepare, seek and transport callbacks.

### Proc descriptor sources

`UrlSource` duplicates app-owned `/proc/self/fd/<fd>` sources and passes the
descriptor directly to MediaPlayer. Android AppFuse proxies, including remote
SAF providers, permit only the original open; reopening the proc path fails.
The caller must hold the original lease until source preparation completes.
Other URLs and file paths retain upstream behavior.

Only local sources (`isLocal`) with a non-negative descriptor number take
this path. The app opens these leases with `safOpenPlaybackLease` (see
`android/README.md` in the app).

### Per-player equalizer

A `setEqualizer` method (argument `configuration`) on the per-player method
channel, handled in AudioplayersPlugin.kt, WrappedPlayer.kt and
MediaPlayerWrapper.kt, with the new player/PlaybackEqualizer.kt. On
Android 9 (API 28) and later it waits for the playing MediaPlayer to have
an audio route before attaching `DynamicsProcessing` to its nonzero session.
This keeps a restored preset from configuring a stereo effect before Android
sets up a multichannel mixer. Pause and stop retire the effect, and reset
and release also discard the preset. A deferred rejection uses the existing
log event with the configuration revision so it cannot fail a later song.

The Media3 deck shares the validated `EqualizerSettings` and session effect.
Both accept 5, 10, 15 or 31 bands with gains from -24 to 24 dB. Flat at unity
without balance or compression leaves the mixer alone. With the limiter on,
MediaPlayer caps the louder channel at -0.5 dB and keeps the stereo balance.
Media3 has access to decoded samples and limits peaks directly. Below API 28,
enabling the MediaPlayer effect fails and disabling it is a no-op. The Dart
caller is `lib/services/music_playback_deck.dart` in the app.

### Rate and start

- `setRate(1.0)` no longer calls `setPlaybackParams` until a different rate
  was applied, so normal playback avoids the time-stretch path. After a
  change, 1.0 is applied again to restore the original speed.
- `start()` always calls `MediaPlayer.start()` after `setRate`, instead of
  relying on `setPlaybackParams` (or, before API 23, `setRate(1.0)`) to start
  output.

### Mixed output

On Nothing phones running Android 9 (API 28) and later, `MediaPlayerWrapper`
enables a `DynamicsProcessing` effect with no stage in use on the player's own
session (player/MixedOutput.kt) before each `start()`, and disables it on `pause()`,
`stop()` and `reset()`; `release()` frees it. Without it, MediaPlayer may
send long local tracks to a compressed offload output, where the audio DSP
decodes them outside the platform mixer. Features that read the mixed output
then get silence, for example the music-synced lights on Nothing phones
(Mornye issue 802). An enabled effect without offload support makes the
platform choose PCM through the mixer, which ExoPlayer-based players use by
default. Other manufacturers keep the platform's normal output path: even
without processing stages, `DynamicsProcessing` participates in native volume
handling. The forced effect is a suspect in reports of speaker volume behaving
as mute or full volume on Realme GT6, so it is no longer attached there.
Validation on the reported device is still needed. While a USB audio output
is attached the effect is not created either (and an existing one is
released at the next `start()`): with a USB DAC on a Nothing Phone (3a) every
track change left the song at full volume until a pause and resume (Mornye
issue 864), which fits the effect owning the volume of a track it was
attached to before the track existed. Not yet confirmed on that phone. If a
Nothing device refuses
the effect, playback continues and the plugin logs the reason.

### Next player

A `setNextPlayer` method with an optional `nextPlayerId` links two players
for gapless playback. `WrappedPlayer.setNext` requires both to hold a
prepared source and calls `MediaPlayer.setNextMediaPlayer`, so the platform
starts the next player as the current one completes. `onCompletion` then
marks the next player as playing before reporting completion, so a later
`resume` from Dart confirms its state without restarting it. A new source
or a release drops the link; no `nextPlayerId` unlinks it.

### Spatial audio

A `setSpatialAudio` method (argument `enabled`) on the per-player method
channel stores `WrappedPlayer.spatialAudio` (true by default). On Android
12L (API 32) and later, `AudioContextAndroid.buildAttributes` then sets the
spatialization behavior to auto (true) or never (false). MediaPlayer reads
its attributes as a source loads, so `MediaPlayerWrapper.setSource` sets
them again after its reset and a change applies from the next source. The
pub-hosted platform interface is unchanged; the app calls the method on the
channel directly, like `setEqualizer`.

### Pitch

A `setPitch` method (arguments `semitones` and `followsRate`) on the
per-player method channel stores the values on `WrappedPlayer` (0 and false
by default), so they apply to the current source and every later one.
`MediaPlayerWrapper.setRate` sets the playback parameters' pitch with the
speed: `2^(semitones/12)`, times the rate when `followsRate` is true, within
the platform's 0.25 to 4. Like the rate, a change applies at once only while
playing, since setting playback parameters starts a paused MediaPlayer;
`start()` applies it otherwise. The 1.0 shortcut under "Rate and start"
skips `setPlaybackParams` only while the pitch is 1.0 as well. Below Android
6 (API 23), any shift or following pitch fails. The Dart caller is
`lib/services/music_playback_deck.dart` in the app, which sends only changes
from the defaults, like `setSpatialAudio`.

### Error state

`WrappedPlayer.onError` now marks the player as not prepared and not playing,
releases audio focus, reports "Android could not open this audio source." or
"Android could not play this audio." (depending on whether the source was
prepared) with the `what` and `extra` codes as details, and returns `true`.
Upstream returns `false`, which makes MediaPlayer also call the completion
listener, so the app's queue advanced after a playback failure.

`MediaPlayerWrapper` retires its callbacks before resetting and releasing the
native player. A late error, prepared, seek or completion callback from a
cancelled network source cannot change the replacement source's shared
`WrappedPlayer` state or report its error as a failure of the new song.

### Rewriting the file of a playing song

Saving tags empties a SAF document and fills it again, and the media service
reads it through its own descriptor, so a playing song jumped or stopped. The
app names the file behind each `/proc/self/fd/<n>` source (`OpenSongs.keyOf`)
and calls `OpenSongs.continueWith` with a read-only copy before it writes.
`WrappedPlayer.continueWith` then moves to a second `MediaPlayerWrapper`
(`Handover`) and links gapless neighbours again. Normal playback is unchanged.

### Build

`android/build.gradle`: Kotlin 1.7.10 to 2.5.0, coroutines 1.6.4 to 1.11.0,
AGP 7.3.1 to 9.5.3, android-junit5 1.7.1.1 to 2.0.2, compileSdk 36 to 37,
`androidx.core:core-ktx` 1.9.0 to 1.20.0, `kotlin-stdlib-jdk7` replaced by
`kotlin-stdlib`, and newer JUnit Jupiter and AssertJ test dependencies.
`CHANGELOG.md` differs only by removed trailing whitespace.

## Changed Files

Compared against the pub.dev 5.3.0 package in the local pub cache:

- `android/build.gradle`
- `android/src/main/kotlin/xyz/luan/audioplayers/AudioContextAndroid.kt`
- `android/src/main/kotlin/xyz/luan/audioplayers/AudioplayersPlugin.kt`
- `android/src/main/kotlin/xyz/luan/audioplayers/OpenSongs.kt` (new)
- `android/src/main/kotlin/xyz/luan/audioplayers/player/Handover.kt` (new)
- `android/src/main/kotlin/xyz/luan/audioplayers/player/MediaPlayerWrapper.kt`
- `android/src/main/kotlin/xyz/luan/audioplayers/player/MixedOutput.kt` (new)
- `android/src/main/kotlin/xyz/luan/audioplayers/player/PlaybackEqualizer.kt` (new)
- `android/src/main/kotlin/xyz/luan/audioplayers/player/WrappedPlayer.kt`
- `android/src/main/kotlin/xyz/luan/audioplayers/source/UrlSource.kt`
- `README.md` (the "Mornye local changes" section), `CHANGELOG.md`

## Upgrading

1. Fetch both versions: `dart pub cache add audioplayers_android --version 5.3.0`
   and the same for the new version.
2. Record the local patch:
   `diff -ru ~/.pub-cache/hosted/pub.dev/audioplayers_android-5.3.0 third_party/audioplayers_android`.
3. Replace the sources with the new upstream files and re-apply each patch
   above. Check whether upstream now handles proc descriptors, the error
   return value, or starting after `setPlaybackParams`.
4. Keep the Gradle values in step with the app's `android/app/build.gradle.kts`.
5. Test playback from a remote SAF provider, the equalizer, a playback error
   in the middle of a queue, rate changes back to 1.0, a pitch shift applied
   while paused and while playing, and saving tags of the playing song.
6. Run `flutter pub get` and update this file.
