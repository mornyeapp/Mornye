import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite/sqflite.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart'
    show databaseFactoryFfi, sqfliteFfiInit;
import 'package:mornye/services/history_database.dart';
import 'package:mornye/services/library_database.dart';
import 'package:mornye/services/library_queue_store.dart';
import 'package:mornye/models/settings.dart';
import 'package:mornye/providers/library_browse_provider.dart';
import 'package:mornye/providers/library_song_reads.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/services/library_schema.dart';
import 'package:mornye/services/library_row_mapper.dart';
import 'package:mornye/services/sqlite_helpers.dart' as sqlite;

import 'support/fixed_settings.dart';

const _artists = ['Aurora Lane', 'Night Shift', 'Paper Moons'];
const _formats = ['flac', 'm4a', 'mp3'];

Future<void> _addScanned(
  Database db,
  String id,
  String path, {
  required String album,
  required String artist,
  required int number,
  required String source,
  required int day,
}) async {
  final json = LocalLibraryItem(
    id: id,
    sourceId: source,
    trackName: number.isEven ? 'Night Song $number' : 'Day Song $number',
    artistName: artist,
    albumName: album,
    albumArtist: artist,
    filePath: path,
    coverPath: number == 2 ? '/Users/me/Covers/$day.jpg' : null,
    scannedAt: DateTime.utc(2026, 9, day, number),
    fileModTime: day * 100 + number,
    isrc: number == 3 ? 'BAD' : 'USAAA26${'$day$number'.padLeft(5, '0')}',
    trackNumber: number,
    totalTracks: day % 3 == 0 ? null : 4,
    discNumber: 1,
    totalDiscs: 1,
    bitDepth: switch ((day + number) % 3) {
      0 => 24,
      1 => 16,
      _ => null,
    },
    genre: day.isEven || number == 1 ? 'Pop' : null,
    label: day % 3 == 1 ? null : 'Label',
    releaseDate: '${2000 + day}',
    format: _formats[(day + number) % 3],
  ).toJson();
  await db.insert('library', LibraryRowMapper.encode(json));
  final batch = db.batch();
  sqlite.putPathKeysInBatch(batch, 'library_path_keys', id, path);
  await batch.commit(noResult: true);
}

Map<String, dynamic> _download(
  String id,
  String path, {
  required String album,
  required String artist,
  required int number,
  required int day,
}) => {
  'id': id,
  'trackName': number.isEven ? 'Night Track $number' : 'Track $number',
  'artistName': artist,
  'albumName': album,
  'albumArtist': day % 4 == 0 ? null : artist,
  'coverUrl': 'https://covers.example/$day.jpg',
  'filePath': path,
  'service': 'example-provider',
  'downloadedAt': DateTime.utc(2026, 8, day, number).toIso8601String(),
  'isrc': number == 2 ? 'DL$day' : 'USBBB26${'$day$number'.padLeft(5, '0')}',
  'trackNumber': number,
  'totalTracks': 3,
  'discNumber': 1,
  'totalDiscs': 1,
  'quality': switch (number) {
    1 => '24-bit/96kHz',
    2 => '16-bit/44.1kHz',
    _ => '320 kbps',
  },
  'bitDepth': switch (number) {
    1 => 24,
    2 => 16,
    _ => null,
  },
  'genre': day.isOdd || number == 1 ? 'Rock' : null,
  'label': day.isEven ? 'Label' : null,
  'releaseDate': '${2010 + day}',
  'format': _formats[(day + number + 1) % 3],
};

/// Albums of one to four songs by three album artists in every source
/// state; some scanned songs are also downloads, which hides them.
Future<void> _seed() async {
  final library = await LibraryDatabase.instance.database;
  for (final (id, available, enabled) in [
    ('music', 1, 1),
    ('offline', 0, 1),
    ('disabled', 1, 0),
  ]) {
    await library.insert('library_sources', {
      'id': id,
      'path': '/Volumes/$id',
      'display_name': id,
      'available': available,
      'enabled': enabled,
    });
  }
  const sources = ['legacy', 'music', 'music', 'offline', 'disabled'];
  final downloads = <Map<String, dynamic>>[];
  for (var day = 1; day <= 18; day++) {
    final artist = _artists[day % 3];
    final album = 'Album $day';
    for (var number = 1; number <= day % 4 + 1; number++) {
      final path =
          '/Users/me/Music/A$day/$number.${_formats[(day + number) % 3]}';
      await _addScanned(
        library,
        'l-$day-$number',
        path,
        album: album,
        artist: artist,
        number: number,
        source: sources[(day + number) % sources.length],
        day: day,
      );
      if (day % 5 == 0 && number == 1) {
        downloads.add(
          _download(
            'h-shadow-$day',
            path,
            album: album,
            artist: artist,
            number: number,
            day: day,
          ),
        );
      }
    }
  }
  for (var day = 1; day <= 12; day++) {
    for (var number = 1; number <= day % 3 + 1; number++) {
      downloads.add(
        _download(
          'h-$day-$number',
          '/Users/me/Downloads/D$day/$number.${_formats[(day + number + 1) % 3]}',
          album: 'Download $day',
          artist: _artists[(day + 1) % 3],
          number: number,
          day: day,
        ),
      );
    }
  }
  await HistoryDatabase.instance.upsertBatch(downloads);
}

final _filters = <String, QueueLibraryDbQuery Function(String, bool)>{
  'unfiltered': (sort, singles) =>
      QueueLibraryDbQuery(sortMode: sort, includeSingleTrackAlbums: singles),
  for (final artist in [..._artists, ' NIGHT Shift '])
    'artist $artist': (sort, singles) => QueueLibraryDbQuery(
      sortMode: sort,
      includeSingleTrackAlbums: singles,
      albumArtist: artist,
    ),
  'search night': (sort, singles) => QueueLibraryDbQuery(
    sortMode: sort,
    includeSingleTrackAlbums: singles,
    searchQuery: 'night',
  ),
  'search moons': (sort, singles) => QueueLibraryDbQuery(
    sortMode: sort,
    includeSingleTrackAlbums: singles,
    searchQuery: 'paper moons',
  ),
  for (final quality in ['hires', 'cd', 'lossy'])
    'quality $quality': (sort, singles) => QueueLibraryDbQuery(
      sortMode: sort,
      includeSingleTrackAlbums: singles,
      quality: quality,
    ),
  for (final format in ['flac', 'm4a'])
    'format $format': (sort, singles) => QueueLibraryDbQuery(
      sortMode: sort,
      includeSingleTrackAlbums: singles,
      format: format,
    ),
  for (final metadata in [
    'missing-genre',
    'complete',
    'incorrect-isrc-format',
    'incomplete-album',
    'unknown-album-completeness',
  ])
    'metadata $metadata': (sort, singles) => QueueLibraryDbQuery(
      sortMode: sort,
      includeSingleTrackAlbums: singles,
      metadata: metadata,
    ),
  'artist and search': (sort, singles) => QueueLibraryDbQuery(
    sortMode: sort,
    includeSingleTrackAlbums: singles,
    albumArtist: 'Night Shift',
    searchQuery: 'song',
  ),
  'artist and completeness': (sort, singles) => QueueLibraryDbQuery(
    sortMode: sort,
    includeSingleTrackAlbums: singles,
    albumArtist: 'Aurora Lane',
    metadata: 'incomplete-album',
  ),
};

QueueLibraryDbQuery _scoped(
  QueueLibraryDbQuery request, {
  String? source,
  bool includeLocal = true,
  int limit = 4,
  int offset = 0,
  QueueLibraryDbCursor? cursor,
}) => QueueLibraryDbQuery(
  includeSingleTrackAlbums: request.includeSingleTrackAlbums,
  albumArtist: request.albumArtist,
  searchQuery: request.searchQuery,
  quality: request.quality,
  format: request.format,
  metadata: request.metadata,
  sortMode: request.sortMode,
  source: source,
  includeLocal: includeLocal,
  limit: limit,
  offset: offset,
  cursor: cursor,
);

/// Every album page of [request]: cursor pages of four, then one offset
/// page.
Future<List<Object?>> _pages(
  LibraryQueueStore store,
  QueueLibraryDbQuery request,
) async {
  final pages = <Object?>[];
  QueueLibraryDbCursor? cursor;
  for (var page = 0; page < 20; page++) {
    final result = await store.albumPage(
      _scoped(
        request,
        source: request.source,
        includeLocal: request.includeLocal,
        cursor: cursor,
      ),
    );
    pages.add(result.rows);
    cursor = result.nextCursor;
    if (result.rows.length < 4 || cursor == null) break;
  }
  pages.add(
    (await store.albumPage(
      _scoped(
        request,
        source: request.source,
        includeLocal: request.includeLocal,
        offset: 4,
      ),
    )).rows,
  );
  return pages;
}

/// SHA-256 of every album page per filter, captured from the album page SQL
/// of 0331d5ec, which aggregated every album for a filtered page.
const _expectedDigests = <String, String>{
  'unfiltered':
      'd8d9f3ee4f8890c820d99c92943c1f91d39e7cd7f9157ec5651c734e9a4c48c6',
  'artist Aurora Lane':
      '58d70f259da53d7590535187e28520a98d28e5273078625f4251b63c7f83cb44',
  'artist Night Shift':
      '8e6b924208a3f56ff212ec2cc7a3a80c50a8a5b76fbe73e46a7b155c23f0b4e6',
  'artist Paper Moons':
      '5709b4eac99d678c8a85cc7f25398327d11a7aca0d8eaa554a871e8da5a5e93a',
  'artist  NIGHT Shift ':
      '8e6b924208a3f56ff212ec2cc7a3a80c50a8a5b76fbe73e46a7b155c23f0b4e6',
  'search night':
      'cbb56ca2c31eec029f21fd269340e8f13d45f10f080459122a5be80de5065902',
  'search moons':
      '5709b4eac99d678c8a85cc7f25398327d11a7aca0d8eaa554a871e8da5a5e93a',
  'quality hires':
      '775b6f7f3fa283575b8d2bd8225472405407a2f2663eadd47a7a0c4bec76a182',
  'quality cd':
      '6c44744b479281823fac8f5164fc73e9a193d534bd24644417d4aed25b7846e4',
  'quality lossy':
      '54c08326bed7e7723cba620e0ff1b7bf7f28cbbcb794276bd32232c71a624810',
  'format flac':
      'a56477b312eb00aa1d99f13bd475e288c1bd2ab406802243f3ce29d0b9f8ccd0',
  'format m4a':
      'f4ba3170db84bf05112c41aff8318d603a6910d35a37a892f5a771467ea84b63',
  'metadata missing-genre':
      '7c7ced22f1efe5a083da09289c80817564f206322ea6f3e47ebe509dd9294702',
  'metadata complete':
      '1376ca7f6d4e4cf950634feadf805b56c872848e9206153806bfb2618bb0eb25',
  'metadata incorrect-isrc-format':
      '524280fb4038eb0505bbeabad97d3db39c2f6575aa86fd9a219a665a5a6b7826',
  'metadata incomplete-album':
      '0ba8b4e3ed16fc5c88d6cb13b8f53e22bb00efdc84c47bf273f3d01d4040712e',
  'metadata unknown-album-completeness':
      'b2065ca9d3d727e9aca8fd1348db214bc115a5a9c1141cea79f70a8fa15b9b7e',
  'artist and search':
      '6dddb60797543b4d5b79f0a39dcbb49bcf95c1eb152c9e5f0ff80de776fefded',
  'artist and completeness':
      'fdb1eddecb5b55aaedaa735be82fa617b33ec36bc2d8c879739a73b4bf278de6',
};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const paths = MethodChannel('plugins.flutter.io/path_provider');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  late Directory root;

  setUp(() async {
    root = await Directory.systemTemp.createTemp('library-album-filter-');
    sqfliteFfiInit();
    final previousFactory = databaseFactoryOrNull;
    databaseFactory = databaseFactoryFfi;
    messenger.setMockMethodCallHandler(paths, (_) async => root.path);
    addTearDown(() async {
      await LibraryDatabase.instance.close();
      await HistoryDatabase.instance.close();
      messenger.setMockMethodCallHandler(paths, null);
      databaseFactory = previousFactory;
      await root.delete(recursive: true);
    });
  });

  test(
    'album split across history and a scan opens all ten tracks in order',
    () async {
      const album = '22, A Million';
      const artist = 'Bon Iver';
      final db = await LibraryDatabase.instance.database;
      for (final number in [3, 9]) {
        await _addScanned(
          db,
          's$number',
          '/music/$number.flac',
          album: album,
          artist: artist,
          number: number,
          source: 'legacy',
          day: 2,
        );
        await db.update(
          'library',
          {
            'track_name': number == 3 ? '33 "GOD"' : '____45_____',
            'album_artist': ' ',
            'album_key': '22, a million|',
          },
          where: 'id = ?',
          whereArgs: ['s$number'],
        );
      }
      await LibrarySchema.upgrade(db, 25, LibrarySchema.version);
      await HistoryDatabase.instance.upsertBatch([
        for (final number in [1, 2, 4, 5, 6, 7, 8, 10])
          _download(
            'd$number',
            '/music/$number.flac',
            album: album,
            artist: artist,
            number: number,
            day: 2,
          ),
        _download(
          'deluxe',
          '/music/deluxe.flac',
          album: '$album (Deluxe)',
          artist: artist,
          number: 1,
          day: 2,
        ),
        _download(
          'other',
          '/music/other.flac',
          album: album,
          artist: 'Another artist',
          number: 1,
          day: 2,
        ),
      ]);
      const query = QueueLibraryDbQuery(
        combineAlbumSources: true,
        sortMode: 'a-z',
      );
      final library = LibraryDatabase.instance;
      final counts = await library.getQueueCounts(query);
      expect(
        [counts.albumCount, counts.singleTrackCount, counts.allTrackCount],
        [1, 2, 12],
      );
      final albumRow = (await library.getQueueAlbumPage(query)).single;
      expect(albumRow['queue_source'], 'mixed');
      expect(albumRow['track_count'], 10);
      final key = albumRow['album_key'] as String;
      for (final local in [true, false]) {
        final container = ProviderContainer.test(
          overrides: [
            settingsProvider.overrideWith(
              () => FixedSettingsNotifier(
                AppSettings(localLibraryEnabled: local),
              ),
            ),
          ],
        );
        final lookup = container.read(libraryAlbumLookupProvider);
        final match = await lookup(
          sqlite.libraryAlbumKey(album, artist, 'Guest'),
        );
        expect(match?.source, local ? 'mixed' : 'downloaded');
        expect(match?.trackCount, local ? 10 : 8);
        expect(match?.key, key);
        final other = await lookup(
          sqlite.libraryAlbumKey(album, 'Another artist', null),
        );
        expect(other?.trackCount, 1);
        expect(
          await lookup(sqlite.libraryAlbumKey(album, 'Missing', null)),
          isNull,
        );
      }
      final songs = await readLibrarySongs(includeLocal: true, albumKey: key);
      expect(songs.map((song) => song.filePath), [
        for (var n = 1; n <= 10; n++) '/music/$n.flac',
      ]);
      final search = (await library.getQueueAlbumPage(
        const QueueLibraryDbQuery(
          combineAlbumSources: true,
          searchQuery: 'Night Track',
        ),
      )).single;
      expect(search['queue_source'], 'mixed');
      final singles = await library.getQueueTrackPage(
        const QueueLibraryDbQuery(
          combineAlbumSources: true,
          filterMode: 'singles',
        ),
      );
      expect(singles.length, 2);
      final onlyDownloads = await library.getQueueAlbumPage(
        const QueueLibraryDbQuery(
          combineAlbumSources: true,
          source: 'downloaded',
        ),
      );
      expect(onlyDownloads.single['track_count'], 8);
      final keys = <String>[];
      QueueLibraryDbCursor? cursor;
      do {
        final page = await library.getQueueAlbumPageResult(
          QueueLibraryDbQuery(
            combineAlbumSources: true,
            includeSingleTrackAlbums: true,
            sortMode: 'a-z',
            limit: 1,
            cursor: cursor,
          ),
        );
        keys.addAll(page.rows.map((row) => row['album_key'] as String));
        cursor = page.rows.isEmpty ? null : page.nextCursor;
      } while (cursor != null && keys.length <= 3);
      expect(keys.toSet().length, 3);
      expect(keys.length, 3);
    },
  );

  test(
    'filtered album pages keep their rows, counts, sort keys and order',
    () async {
      await _seed();
      final db = await LibraryDatabase.instance.database;
      // Creates the size tables the size sort joins and attaches History.
      await LibraryDatabase.instance.getQueueAlbumPageResult(
        const QueueLibraryDbQuery(sortMode: 'size-desc'),
      );
      final snapshot = sqlite.LibraryShadowSnapshot();
      final actual = <String, String>{};
      for (final MapEntry(key: name, value: build) in _filters.entries) {
        final results = <Object?>[];
        for (final fts in [false, true]) {
          LibraryQueueStore store({bool shadow = false}) => LibraryQueueStore(
            db,
            historyFts: fts && HistoryDatabase.instance.searchFtsAvailable,
            localFts: fts && LibraryDatabase.instance.searchFtsAvailable,
            shadowSnapshot: shadow,
          );
          for (final sort in [
            'latest',
            'album-asc',
            'artist-desc',
            'release-newest',
            'size-desc',
          ]) {
            for (final singles in [false, true]) {
              for (final (source, includeLocal) in [
                (null, true),
                ('downloaded', true),
                ('local', true),
                (null, false),
              ]) {
                final request = _scoped(
                  build(sort, singles),
                  source: source,
                  includeLocal: includeLocal,
                );
                final rowCheck = await _pages(store(), request);
                final viaSnapshot = await snapshot.read(
                  db,
                  (shadow) => _pages(store(shadow: shadow), request),
                );
                expect(
                  viaSnapshot,
                  rowCheck,
                  reason: '$name $sort $singles $source $includeLocal',
                );
                results.add(rowCheck);
              }
            }
          }
        }
        actual[name] = sha256
            .convert(utf8.encode(jsonEncode(results)))
            .toString();
      }
      final mismatches = [
        for (final MapEntry(:key, :value) in actual.entries)
          if (_expectedDigests[key] != value) "  '$key': '$value',",
      ];
      expect(
        mismatches,
        isEmpty,
        reason: 'Changed album pages:\n${mismatches.join('\n')}',
      );
      expect(_expectedDigests.keys, unorderedEquals(actual.keys));
    },
  );
}
