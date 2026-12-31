import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/models/track.dart';
import 'package:mornye/services/album_gap_fill.dart';

Track _song(int number, {int? disc, String? name}) => Track(
  id: 'song-${disc ?? 1}-$number',
  name: name ?? 'Song $number',
  artistName: 'Artist',
  albumName: 'Album',
  duration: 180,
  trackNumber: number,
  discNumber: disc,
);

AlbumGap _album({
  String name = 'Album',
  String artist = 'Artist',
  int? expected = 4,
  Set<(int, int)> slots = const {(1, 1), (1, 3)},
}) => AlbumGap(name: name, artist: artist, expected: expected, slots: slots);

void main() {
  group('missingAlbumSongs', () {
    test('answers the songs of the places the Library does not hold', () {
      final missing = missingAlbumSongs(_album(), [
        for (var n = 1; n <= 4; n++) _song(n),
      ]);
      expect(missing!.map((track) => track.trackNumber), [2, 4]);
    });

    test('turns down an edition with another number of songs', () {
      expect(
        missingAlbumSongs(_album(), [for (var n = 1; n <= 6; n++) _song(n)]),
        isNull,
      );
    });

    test('turns down an album without a place the Library holds', () {
      final album = _album(expected: 3, slots: {(1, 1), (2, 1)});
      expect(
        missingAlbumSongs(album, [for (var n = 1; n <= 3; n++) _song(n)]),
        isNull,
      );
    });

    test('tells discs apart', () {
      final album = _album(expected: 4, slots: {(1, 1), (1, 2), (2, 1)});
      final missing = missingAlbumSongs(album, [
        _song(1, disc: 1),
        _song(2, disc: 1),
        _song(1, disc: 2),
        _song(2, disc: 2),
      ]);
      expect(missing!.single.id, 'song-2-2');
    });

    test('counts songs in order when the catalog numbers none', () {
      final missing = missingAlbumSongs(_album(), [
        for (var n = 1; n <= 4; n++)
          Track(
            id: 'plain-$n',
            name: 'Song $n',
            artistName: 'Artist',
            albumName: 'Album',
            duration: 180,
          ),
      ]);
      expect(missing!.map((track) => track.id), ['plain-2', 'plain-4']);
    });

    test('turns down two songs in one place', () {
      expect(
        missingAlbumSongs(_album(), [_song(1), _song(1), _song(2), _song(3)]),
        isNull,
      );
    });

    test('fills a missing disc when each disc has the songs its tags '
        'give it', () {
      final album = AlbumGap.fromRows(
        name: 'Album',
        artist: 'Artist',
        rows: [
          for (var n = 1; n <= 2; n++)
            {'disc': 1, 'track_number': n, 'total_tracks': 2, 'total_discs': 2},
        ],
      );
      expect(album.slots, {(1, 1), (1, 2)});
      List<Track> catalog(int second) => [
        _song(1, disc: 1),
        _song(2, disc: 1),
        for (var n = 1; n <= second; n++) _song(n, disc: 2),
      ];
      expect(missingAlbumSongs(album, catalog(3))!.map((track) => track.id), [
        'song-2-1',
        'song-2-2',
        'song-2-3',
      ]);
      // Three discs, or a first disc of another length, is another edition.
      expect(
        missingAlbumSongs(album, [...catalog(3), _song(1, disc: 3)]),
        isNull,
      );
      expect(
        missingAlbumSongs(album, [...catalog(3), _song(3, disc: 1)]),
        isNull,
      );
    });

    test('takes disc totals that count the whole album', () {
      final album = AlbumGap.fromRows(
        name: 'Album',
        artist: 'Artist',
        rows: [
          {'disc': 1, 'track_number': 1, 'total_tracks': 4, 'total_discs': 2},
          {'disc': 1, 'track_number': 2, 'total_tracks': 4, 'total_discs': 2},
        ],
      );
      final missing = missingAlbumSongs(album, [
        _song(1, disc: 1),
        _song(2, disc: 1),
        _song(1, disc: 2),
        _song(2, disc: 2),
      ]);
      expect(missing, hasLength(2));
    });

    test('leaves an album alone when its tags give no count at all', () {
      final album = _album(expected: null);
      expect(
        missingAlbumSongs(album, [for (var n = 1; n <= 3; n++) _song(n)]),
        isNull,
      );
    });
  });

  group('catalogAlbumCandidates', () {
    test('keeps albums of the same name and artist, the sure one first', () {
      final found = catalogAlbumCandidates([
        {'id': 'other', 'name': 'Another Album', 'artists': 'Artist'},
        {'id': 'unknown-count', 'name': 'ALBUM!', 'artists': 'Artist'},
        {
          'id': 'deluxe',
          'name': 'Album',
          'artists': 'Artist',
          'total_tracks': 9,
        },
        {'id': 'same', 'name': 'Album', 'artists': 'Artist', 'total_tracks': 4},
        {'id': 'stranger', 'name': 'Album', 'artists': 'Someone Else'},
        {'id': 'title-song', 'name': 'Album', 'item_type': 'track'},
      ], _album());
      expect(found.map((album) => album['id']), ['same', 'unknown-count']);
    });

    test('takes one of several credited artists', () {
      final found = catalogAlbumCandidates([
        {'id': 'a', 'name': 'Album', 'artists': 'Artist, Guest'},
      ], _album());
      expect(found, hasLength(1));
    });

    test('a song without an item type still points to its album', () {
      final found = catalogAlbumCandidates([
        {
          'item_type': '',
          'id': 'song',
          'name': 'Album',
          'album_id': 'edition',
          'album_name': 'Album',
          'album_artist': '',
          'artists': 'Artist',
        },
      ], _album());
      expect(found.single['id'], 'edition');
    });

    test(
      'distinct album references from songs use the album credit and ID',
      () {
        final found = catalogAlbumCandidates([
          {'id': 'wrong', 'name': 'Album', 'artists': 'Artistina'},
          for (final number in [1, 2, 3])
            {
              'item_type': 'track',
              'name': 'Song $number',
              'artists': 'Guest',
              'id': 'song-$number',
              'album_id': 'release',
              'album_name': 'Album',
              'album_artist': 'Artist',
              'provider_id': 'catalog',
            },
          {'id': 'another', 'name': 'Album', 'artists': 'Artist'},
        ], _album());
        expect(found.map((album) => album['id']), ['release', 'another']);
        expect(found.first['provider_id'], 'catalog');
      },
    );
  });

  group('lookUpAlbumGap', () {
    test('a title-only search still checks artist and edition', () async {
      final queries = <String>[];
      final opened = <Object?>[];
      final missing = await lookUpAlbumGap(
        _album(),
        providers: ['catalog'],
        search: (_, query) async {
          queries.add(query);
          if (query != 'Album') return const [];
          return [
            {'name': 'Album', 'id': 'anonymous'},
            {'name': 'Album', 'artists': 'Someone else', 'id': 'other'},
            {
              'name': 'Album',
              'artists': 'Artist',
              'total_tracks': 7,
              'id': 'deluxe',
            },
            {
              'name': 'Album',
              'artists': 'Artist',
              'total_tracks': 4,
              'id': 'match',
            },
          ];
        },
        songs: (_, result) async {
          opened.add(result['id']);
          return [for (var i = 1; i <= 4; i++) _song(i)];
        },
      );
      expect(queries, ['Album Artist', 'Album']);
      expect(opened, ['match']);
      expect(missing?.map((song) => song.trackNumber), [2, 4]);
    });

    test('a partial track list still gets a title-only search', () async {
      final opened = <String>[];
      final missing = await lookUpAlbumGap(
        _album(),
        providers: ['catalog'],
        search: (provider, query) async => [
          for (final id in ['partial', 'broken', if (query == 'Album') 'full'])
            {
              'name': 'Album',
              'artists': 'Artist',
              'id': id,
              if (query == 'Album') 'provider_id': provider,
            },
        ],
        songs: (provider, result) async {
          opened.add('$provider:${result['id']}');
          return switch (result['id']) {
            'partial' => [_song(1)],
            'broken' => throw StateError('missing metadata'),
            _ => [for (var i = 1; i <= 4; i++) _song(i)],
          };
        },
      );
      expect(opened, ['catalog:partial', 'catalog:broken', 'catalog:full']);
      expect(missing?.map((track) => track.trackNumber), [2, 4]);
    });

    test('cancelling while loading tracks drops the result', () async {
      var cancelled = false;
      final queries = <String>[];
      final missing = await lookUpAlbumGap(
        _album(),
        providers: ['first', 'second'],
        cancelled: () => cancelled,
        search: (_, query) async {
          queries.add(query);
          return [
            {'id': 'release', 'name': 'Album', 'artists': 'Artist'},
          ];
        },
        songs: (_, _) async {
          cancelled = true;
          return [for (var i = 1; i <= 4; i++) _song(i)];
        },
      );
      expect(missing, isNull);
      expect(queries, ['Album Artist']);
    });

    test('cancelling a search skips both retry and later catalogs', () async {
      var cancelled = false;
      final queries = <String>[];
      await lookUpAlbumGap(
        _album(),
        providers: ['first', 'second'],
        cancelled: () => cancelled,
        search: (_, query) async {
          queries.add(query);
          cancelled = true;
          return const [];
        },
        songs: (_, _) async => const [],
      );
      expect(queries, ['Album Artist']);
    });

    test('asks the next catalog when the first has another edition', () async {
      final asked = <String>[];
      final missing = await lookUpAlbumGap(
        _album(),
        providers: ['first', 'second'],
        search: (provider, query) async {
          asked.add('$provider: $query');
          return [
            {'id': '$provider-album', 'name': 'Album', 'artists': 'Artist'},
          ];
        },
        songs: (provider, album) async => [
          for (var n = 1; n <= (provider == 'first' ? 7 : 4); n++) _song(n),
        ],
      );
      expect(asked, [
        'first: Album Artist',
        'first: Album',
        'second: Album Artist',
      ]);
      expect(missing!.map((track) => track.trackNumber), [2, 4]);
    });

    test('a failing catalog counts as no answer', () async {
      final missing = await lookUpAlbumGap(
        _album(),
        providers: ['broken', 'empty'],
        search: (provider, query) async =>
            provider == 'broken' ? throw StateError('offline') : const [],
        songs: (provider, album) async => const [],
      );
      expect(missing, isNull);
    });

    test('reads the songs from the catalog a result names', () async {
      String? owner;
      await lookUpAlbumGap(
        _album(),
        providers: ['searcher'],
        search: (provider, query) async => [
          {'id': 'x', 'name': 'Album', 'provider_id': 'owner'},
        ],
        songs: (provider, album) async {
          owner = provider;
          return [for (var n = 1; n <= 4; n++) _song(n)];
        },
      );
      expect(owner, 'owner');
    });
  });

  group('findMissingAlbumSongs', () {
    test('counts found and unmatched albums and reports progress', () async {
      final albums = [
        _album(name: 'Found'),
        _album(name: 'Unknown'),
        _album(name: 'Broken'),
      ];
      final progress = <int>[];
      final fill = await findMissingAlbumSongs(
        albums,
        lookUp: (album) async => switch (album.name) {
          'Found' => [_song(2), _song(4)],
          'Unknown' => null,
          _ => throw StateError('offline'),
        },
        onProgress: progress.add,
      );
      expect(fill.tracks, hasLength(2));
      expect(fill.albums, 1);
      expect(fill.unmatched, 2);
      expect(progress, [1, 2, 3]);
    });

    test('keeps the albums in order and stops when cancelled', () async {
      final gates = [for (var i = 0; i < 4; i++) Completer<void>()];
      var cancelled = false;
      final started = <String>[];
      final search = findMissingAlbumSongs(
        [for (var i = 0; i < 4; i++) _album(name: 'Album $i')],
        parallel: 2,
        cancelled: () => cancelled,
        lookUp: (album) async {
          started.add(album.name);
          final index = int.parse(album.name.split(' ').last);
          await gates[index].future;
          return [_song(index + 1, name: album.name)];
        },
      );
      await Future<void>.delayed(Duration.zero);
      expect(started, ['Album 0', 'Album 1']);
      cancelled = true;
      gates[1].complete();
      gates[0].complete();
      final fill = await search;
      expect(started, hasLength(2));
      expect(fill.tracks.map((track) => track.name), ['Album 0', 'Album 1']);
      expect(fill.unmatched, 0);
    });
  });
}
