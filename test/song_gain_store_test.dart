import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/models/settings.dart';
import 'package:mornye/services/media_kind.dart';
import 'package:mornye/services/playable_media.dart';
import 'package:mornye/services/song_gain_store.dart';
import 'package:mornye/services/song_tempo_store.dart';

const _song = PlayableMedia(
  id: 'song',
  source: '/music/song.flac',
  title: 'Song',
  artist: 'Artist',
);

PlayableMedia _spoken(MediaKind kind, int part, {String? collection}) =>
    PlayableMedia(
      id: '${kind.name}:$part',
      kind: kind,
      collectionId: collection,
      source: '/spoken/$part.mp3',
      title: 'Part $part',
      artist: 'Someone',
    );

void main() {
  test('a song has its own key, a show and a book one for all parts', () {
    expect(SongGainStore.keyFor(_song), SongTempoStore.keyFor(_song));
    for (final kind in [MediaKind.episode, MediaKind.book]) {
      final first = SongGainStore.keyFor(_spoken(kind, 1, collection: 'c'));
      expect(first, isNotNull);
      expect(SongGainStore.keyFor(_spoken(kind, 2, collection: 'c')), first);
      expect(
        SongGainStore.keyFor(_spoken(kind, 1, collection: 'other')),
        isNot(first),
      );
      expect(SongGainStore.keyFor(_spoken(kind, 1)), isNull);
    }
    expect(
      SongGainStore.keyFor(_spoken(MediaKind.radio, 1, collection: 'c')),
      isNull,
    );
  });

  test('stored gains stay within what the slider offers', () async {
    final store = SongGainStore(
      read: () async =>
          jsonEncode({'loud': 40, 'soft': -40.0, 'kept': 6, 'bad': 'six'}),
      write: (_) async {},
    );
    await store.load();
    expect(store.valueFor('loud'), maxPlaybackGain);
    expect(store.valueFor('soft'), -maxPlaybackGain);
    expect(store.valueFor('kept'), 6);
    expect(store.valueFor('bad'), isNull);
  });

  test('a backup returns the gains songs keep', () async {
    final from = SongGainStore(read: () async => null, write: (_) async {});
    await from.save('a', -3);
    await from.save('b', 0);
    final saved = await from.exportJson();
    final to = SongGainStore(read: () async => null, write: (_) async {});
    await to.restoreFromBackup(saved!);
    expect(to.valueFor('a'), -3);
    expect(to.valueFor('b'), 0);
    await to.restoreFromBackup('no json');
    expect(to.length, 2);
  });

  test('the setting is read in whole decibels and within range', () {
    expect(const AppSettings().playbackGain, 0);
    expect(playbackGainFromJson(4.4), 4);
    expect(playbackGainFromJson(99), maxPlaybackGain);
    expect(playbackGainFromJson('loud'), 0);
    expect(playbackGainFromJson(null), 0);
    final settings = AppSettings.fromJson(
      const AppSettings(playbackGain: -7).toJson(),
    );
    expect(settings.playbackGain, -7);
  });
}
