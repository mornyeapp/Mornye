import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/services/playable_media.dart';
import 'package:mornye/services/song_tempo_store.dart';

const _song = PlayableMedia(
  id: 'song',
  source: '/music/song.flac',
  title: 'Song',
  artist: 'Artist',
);

void main() {
  test('saves, updates and forgets a song, and stores the change', () async {
    final writes = <String>[];
    final store = SongTempoStore(
      read: () async => null,
      write: (value) async => writes.add(value),
    );
    var changes = 0;
    store.addListener(() => changes++);
    final key = SongTempoStore.keyFor(_song);
    expect(store.tempoFor(key), isNull);

    const tempo = SongTempo(speed: 1.25, keepPitch: false, pitch: 2);
    await store.save(key, tempo);
    expect(store.tempoFor(key), tempo);
    expect(jsonDecode(writes.last), {
      key: {'s': 1.25, 'k': false, 'p': 2.0},
    });

    await store.save(key, tempo.copyWith(speed: 0.75));
    expect(store.tempoFor(key)?.speed, 0.75);
    expect(store.length, 1);

    await store.remove(key);
    expect(store.tempoFor(key), isNull);
    expect(jsonDecode(writes.last), isEmpty);
    // Load, save, update, remove.
    expect(changes, 4);
  });

  test('keys follow the source, and an offline copy keeps its origin', () {
    const copy = PlayableMedia(
      id: 'song',
      source: '/cache/song.flac',
      originSource: 'network://host/song.flac',
      title: 'Song',
      artist: 'Artist',
    );
    const network = PlayableMedia(
      id: 'other id',
      source: 'network://host/song.flac',
      title: 'Renamed',
      artist: 'Artist',
    );
    expect(SongTempoStore.keyFor(copy), SongTempoStore.keyFor(network));
    expect(SongTempoStore.keyFor(copy), isNot(SongTempoStore.keyFor(_song)));
    // A fingerprint, never the path itself.
    expect(SongTempoStore.keyFor(_song), matches(RegExp(r'^[0-9a-f]{64}$')));
  });

  test('keeps the newest entries up to the limit', () async {
    final store = SongTempoStore(read: () async => null, write: (_) async {});
    for (var i = 0; i <= SongTempoStore.limit; i++) {
      await store.save('song-$i', const SongTempo(speed: 1.5));
    }
    expect(store.length, SongTempoStore.limit);
    expect(store.tempoFor('song-0'), isNull);
    expect(store.tempoFor('song-1'), isNotNull);

    // Saving again makes an entry the newest.
    await store.save('song-1', const SongTempo(speed: 0.5));
    await store.save('song-new', const SongTempo());
    expect(store.tempoFor('song-1')?.speed, 0.5);
    expect(store.tempoFor('song-2'), isNull);
  });

  test('restores stored entries, skipping malformed ones', () async {
    final store = SongTempoStore(
      read: () async => jsonEncode({
        'a': {'s': 1.5, 'k': true, 'p': -3},
        'b': {'s': 'fast'},
        'c': {'s': 9, 'k': false, 'p': 40},
      }),
      write: (_) async {},
    );
    await store.load();
    expect(store.loaded, isTrue);
    expect(store.tempoFor('a'), const SongTempo(speed: 1.5, pitch: -3));
    expect(store.tempoFor('b'), isNull);
    // Values out of range are clamped to what the player can do.
    expect(
      store.tempoFor('c'),
      const SongTempo(speed: 2, keepPitch: false, pitch: 12),
    );
  });

  test('changes made while loading win over the stored entries', () async {
    final stored = Completer<String?>();
    final store = SongTempoStore(
      read: () => stored.future,
      write: (_) async {},
    );
    final loading = store.load();
    unawaited(store.save('a', const SongTempo(speed: 0.75)));
    unawaited(store.remove('b'));
    stored.complete(
      jsonEncode({
        'a': {'s': 1.5, 'k': true, 'p': 0},
        'b': {'s': 1.25, 'k': true, 'p': 0},
        'c': {'s': 1.75, 'k': true, 'p': 0},
      }),
    );
    await loading;
    expect(store.tempoFor('a')?.speed, 0.75);
    expect(store.tempoFor('b'), isNull);
    expect(store.tempoFor('c')?.speed, 1.75);
  });

  test('a failed read leaves an empty, working store', () async {
    final store = SongTempoStore(
      read: () async => throw StateError('unreadable'),
      write: (_) async {},
    );
    await store.load();
    expect(store.loaded, isTrue);
    await store.save('a', const SongTempo(speed: 1.5));
    expect(store.tempoFor('a')?.speed, 1.5);
  });
}
