import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/services/media_kind.dart';
import 'package:mornye/services/music_player_service.dart';
import 'package:mornye/services/playback_deck.dart';
import 'package:mornye/services/playback_normalization.dart';
import 'package:mornye/services/song_gain_store.dart';

import 'support/music_player_automix_harness.dart';

const _tracks = testTracks;
const _until = waitUntil;

const _player = 'music-player';

const _show = [
  PlayableMedia(
    id: 'episode:one',
    kind: MediaKind.episode,
    collectionId: 'podcast:show',
    source: '/episode-one.mp3',
    title: 'Episode One',
    artist: 'Example Show',
  ),
  PlayableMedia(
    id: 'episode:two',
    kind: MediaKind.episode,
    collectionId: 'podcast:show',
    source: '/episode-two.mp3',
    title: 'Episode Two',
    artist: 'Example Show',
  ),
];

Iterable<String> get _gaplessDecks =>
    native.live.where((id) => id.startsWith('music-gapless-'));

void _setGain(double db) => musicPlayerRuntime.configure(
  musicPlayerRuntime.settings.copyWith(playbackGain: db),
);

/// Keeps [db] for [media] in the app's store until the test ends.
Future<void> _remember(PlayableMedia media, double db) async {
  final store = SongGainStore.instance;
  final key = SongGainStore.keyFor(media)!;
  addTearDown(() => store.remove(key));
  await store.save(key, db);
}

/// Waits until [deck] plays at a gain of [db].
Future<void> _untilAt(String deck, double db) => _until(
  () => ((native.lastVolume(deck) ?? -1) - volumeOfGain(db)).abs() < 1e-6,
);

void main() {
  setUpMusicPlayerHarness();
  tearDown(() => _setGain(0));

  test('the setting is heard at once and by every song', () async {
    _setGain(-6);
    await handler.setQueueAndPlay(_tracks);
    await _untilAt(_player, -6);
    expect(handler.ownGain.value, isNull);
    expect(handler.processing.gain, closeTo(volumeOfGain(-6), 1e-6));
    expect(handler.processing.normalizationGain, closeTo(1, 1e-6));

    _setGain(-12);
    await _untilAt(_player, -12);

    await handler.skipToNext();
    await _until(() => native.sources[_player] == '/two.flac');
    await _untilAt(_player, -12);

    _setGain(0);
    await _untilAt(_player, 0);
    expect(handler.processing.gain, 1);
  });

  test('a song keeps its own gain and the next one does not', () async {
    addTearDown(
      () => SongGainStore.instance.remove(SongGainStore.keyFor(_tracks.first)!),
    );
    _setGain(-3);
    await handler.setQueueAndPlay(_tracks);
    await _untilAt(_player, -3);

    await handler.setOwnGain(-9);
    expect(handler.ownGain.value, -9);
    await _untilAt(_player, -9);

    await handler.skipToNext();
    await _until(() => native.sources[_player] == '/two.flac');
    await _untilAt(_player, -3);
    expect(handler.ownGain.value, isNull);

    await handler.skipToQueueItem(0);
    await _until(() => native.sources[_player] == '/one.flac');
    await _untilAt(_player, -9);

    // Zero is a value of its own; only forgetting follows the setting again.
    await handler.setOwnGain(0);
    await _untilAt(_player, 0);
    await handler.setOwnGain(null);
    expect(handler.ownGain.value, isNull);
    await _untilAt(_player, -3);
  });

  test('every episode of a show plays at the gain kept for it', () async {
    await _remember(_show.first, -4);
    await handler.setQueueAndPlay(_show);
    await _until(() => native.sources[_player] == '/episode-one.mp3');
    await _untilAt(_player, -4);
    await handler.skipToNext();
    await _until(() => native.sources[_player] == '/episode-two.mp3');
    await _untilAt(_player, -4);
    expect(handler.ownGain.value, -4);
  });

  test('a held slider is heard and keeps nothing', () async {
    await handler.setQueueAndPlay(_tracks);
    await _untilAt(_player, 0);
    handler.previewGain(-8);
    await _untilAt(_player, -8);
    expect(handler.ownGain.value, isNull);
    expect(
      SongGainStore.instance.valueFor(SongGainStore.keyFor(_tracks.first)!),
      isNull,
    );
    handler.previewGain(null);
    await _untilAt(_player, 0);

    // The next song does not take what was tried on this one.
    handler.previewGain(-8);
    await _untilAt(_player, -8);
    await handler.skipToNext();
    await _until(() => native.sources[_player] == '/two.flac');
    await _untilAt(_player, 0);
  });

  test('a deck that cannot raise a song says so', () async {
    _setGain(6);
    await handler.setQueueAndPlay(_tracks);
    await _untilAt(_player, 0);
    expect(playbackGainSupport.value, PlaybackGainSupport.lowerOnly);
    expect(handler.processing.gain, closeTo(1, 1e-6));
    expect(handler.processing.normalizationGain, closeTo(1, 1e-6));
  });

  test('a prepared song starts at its own gain', () async {
    await _remember(_tracks[1], -5);
    setGaplessEnabled(true);
    await handler.setQueueAndPlay(_tracks);
    await _until(() => handler.mediaItem.value?.duration != null);
    await handler.seek(const Duration(seconds: 45));
    await _until(() => _gaplessDecks.length == 1);
    final next = _gaplessDecks.single;
    await _untilAt(next, -5);

    // A changed setting prepares it again, still at its own gain.
    _setGain(-2);
    await _untilAt(_player, -2);
    await _until(() => _gaplessDecks.length == 1);
    await _untilAt(_gaplessDecks.single, -5);
  });
}
