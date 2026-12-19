import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/services/music_player_service.dart';
import 'package:mornye/services/playback_deck.dart';
import 'package:mornye/services/song_tempo_store.dart';

import 'support/music_player_automix_harness.dart';

const _tracks = testTracks;
const _until = waitUntil;

Iterable<String> get _gaplessDecks =>
    native.live.where((id) => id.startsWith('music-gapless-'));

/// Keeps [tempo] for [media] in the app's store until the test ends.
Future<void> _remember(PlayableMedia media, SongTempo tempo) async {
  final store = SongTempoStore.instance;
  final key = SongTempoStore.keyFor(media);
  addTearDown(() => store.remove(key));
  await store.save(key, tempo);
}

/// Plays [_tracks] from 45 of 60 seconds, inside the gapless lead.
Future<void> _playNearTheEnd() async {
  await handler.setQueueAndPlay(_tracks);
  await _until(() => handler.mediaItem.value?.duration != null);
  await handler.seek(const Duration(seconds: 45));
}

void main() {
  setUpMusicPlayerHarness();
  tearDown(() {
    playbackSpeed.value = 1;
    playbackPitch.value = PlaybackPitch.none;
  });

  group('gapless', () {
    fakeTimeTest('a next song at another speed starts at its own', () async {
      await _remember(_tracks[1], const SongTempo(speed: 1.5));
      setGaplessEnabled(true);
      await _playNearTheEnd();
      await Future<void>.delayed(const Duration(seconds: 2));
      expect(_gaplessDecks, isEmpty);
      expect(native.rates['music-player'] ?? 1, 1);

      await native.complete('music-player');
      await _until(() => handler.mediaItem.value?.id == 'two');
      await _until(() => native.sources['music-player'] == '/two.flac');
      expect(playbackSpeed.value, 1.5);
      expect(native.rates['music-player'], 1.5);

      // The song after it has no values of its own: the settings again.
      await native.complete('music-player');
      await _until(() => handler.mediaItem.value?.id == 'three');
      expect(playbackSpeed.value, 1);
      expect(native.rates['music-player'], 1);
    });

    test('songs kept at the same values still join without a gap', () async {
      const tempo = SongTempo(speed: 1.25, pitch: 1);
      await _remember(_tracks[0], tempo);
      await _remember(_tracks[1], tempo);
      setGaplessEnabled(true);
      await _playNearTheEnd();
      await _until(() => _gaplessDecks.length == 1);
      final next = _gaplessDecks.single;

      await native.complete('music-player');
      await _until(() => handler.mediaItem.value?.id == 'two');
      expect(native.playing, {next});
      expect(playbackSpeed.value, 1.25);
    });

    test('remembering another speed drops the prepared song', () async {
      setGaplessEnabled(true);
      await _playNearTheEnd();
      await _until(() => _gaplessDecks.length == 1);
      final next = _gaplessDecks.single;

      await _remember(_tracks[1], const SongTempo(speed: 0.75));
      await _until(() => !native.live.contains(next));
      await native.complete('music-player');
      await _until(() => handler.mediaItem.value?.id == 'two');
      await _until(() => native.sources['music-player'] == '/two.flac');
      expect(native.rates['music-player'], 0.75);
    });
  });

  group('AutoMix', () {
    fakeTimeTest(
      'leaves a song at another pitch to the ordinary transition',
      () async {
        await _remember(_tracks[1], const SongTempo(pitch: -2));
        setAutoMixEnabled(true);
        await handler.setQueueAndPlay(_tracks);
        await Future<void>.delayed(const Duration(seconds: 1));
        expect(analyzer.calls, isEmpty);
        expect(native.live, {'music-player'});

        await native.complete('music-player');
        await _until(() => handler.mediaItem.value?.id == 'two');
        expect(playbackPitch.value, const PlaybackPitch(semitones: -2));
      },
    );

    test('a speed kept for the next song drops its prepared mix', () async {
      setAutoMixEnabled(true);
      await handler.setQueueAndPlay(_tracks);
      await _until(() => analyzer.calls.length >= 2);
      await _until(() => native.live.length == 2);

      await _remember(_tracks[1], const SongTempo(speed: 1.5));
      await _until(() => native.live.length == 1);
      expect(native.live, {'music-player'});
    });
  });
}
