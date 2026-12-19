import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite/sqflite.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart'
    show databaseFactoryFfi, sqfliteFfiInit;
import 'package:mornye/models/download_history.dart';
import 'package:mornye/models/library_source.dart';
import 'package:mornye/models/unified_library_item.dart';
import 'package:mornye/providers/library_search_provider.dart';
import 'package:mornye/services/history_database.dart';
import 'package:mornye/services/library_database.dart';
import 'package:mornye/services/library_row_mapper.dart';
import 'package:mornye/services/playable_media.dart';
import 'package:mornye/services/sqlite_helpers.dart' as sqlite;

const _formats = ['flac', 'mp3', 'm4a'];

/// [count] scanned songs, scanned out of id order so the date sorts differ
/// from the insertion order.
Future<void> _seed(int count) async {
  final db = await LibraryDatabase.instance.database;
  final batch = db.batch();
  for (var index = 0; index < count; index++) {
    final id = 'song-${index.toString().padLeft(5, '0')}';
    final format = _formats[index % _formats.length];
    final path = '/music/$id.$format';
    final json = LocalLibraryItem(
      id: id,
      trackName: 'Song $index',
      artistName: 'Artist ${index % 7}',
      albumName: 'Album ${index % 11}',
      filePath: path,
      scannedAt: DateTime.utc(2026).add(Duration(minutes: (index * 37) % 997)),
      format: format,
    ).toJson();
    batch.insert('library', LibraryRowMapper.encode(json));
    sqlite.putPathKeysInBatch(batch, 'library_path_keys', id, path);
  }
  await batch.commit(noResult: true);
}

/// The Songs page reads 300 rows at a time and counts albums across sources.
Future<List<String>> _pagedIds(LibrarySongListRequest list) async {
  final ids = <String>[];
  QueueLibraryDbCursor? cursor;
  for (var offset = 0; ; offset += 300) {
    final page = await LibraryDatabase.instance.getQueueTrackPageResult(
      QueueLibraryDbQuery(
        limit: 300,
        offset: offset,
        combineAlbumSources: true,
        filterMode: list.filterMode,
        sortMode: list.sortMode,
        source: LibrarySource.kind(list.source),
        sourceId: LibrarySource.folderId(list.source),
        format: list.format,
        includeLocal: list.includeLocal,
        cursor: cursor,
      ),
    );
    for (final row in page.rows) {
      ids.add(UnifiedLibraryItem.fromQueueRow(row)!.id);
    }
    if (page.rows.length < 300) return ids;
    cursor = page.nextCursor;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const paths = MethodChannel('plugins.flutter.io/path_provider');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  late Directory root;

  setUp(() async {
    root = await Directory.systemTemp.createTemp('library-song-list-');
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
    'playback pages keep both sources, playback tags and sort cursors',
    () async {
      final local = LocalLibraryItem(
        id: 'shared',
        trackName: 'Cafe\u0301',
        artistName: 'Artist',
        albumName: 'Album',
        albumArtist: 'Band',
        filePath: 'network://nas/album/local.m4a',
        coverPath: 'network://nas/album/art.jpg',
        scannedAt: DateTime.utc(2025),
        trackNumber: 7,
        discNumber: 2,
        duration: 274,
        genre: 'Jazz',
        bitDepth: 24,
        sampleRate: 96000,
        bitrate: 1200,
        format: 'alac',
        explicit: true,
      );
      final download = DownloadHistoryItem(
        id: 'shared',
        trackName: 'Download',
        artistName: 'Artist',
        albumName: 'Cafe\u0301',
        albumArtist: '  Band  ',
        service: 'example',
        filePath: '/music/download.flac',
        originFilePath: 'network://nas/album/download.flac',
        coverUrl: '//example.com/cover.jpg',
        downloadedAt: DateTime.utc(2026),
        trackNumber: 4,
        discNumber: 1,
        duration: 128,
        genre: 'Folk',
        bitDepth: 16,
        sampleRate: 44100,
        bitrate: 821,
        format: 'flac',
        explicit: true,
      );
      final db = await LibraryDatabase.instance.database;
      await db.insert('library', LibraryRowMapper.encode(local.toJson()));
      await HistoryDatabase.instance.upsert(download.toJson());
      final container = ProviderContainer();
      addTearDown(container.dispose);
      for (final sort in [
        'latest',
        'artist-asc',
        'release-newest',
        'genre-desc',
        'size-asc',
      ]) {
        final songs = (await readLibrarySongList(container, (
          filterMode: 'all',
          sortMode: sort,
          source: null,
          quality: null,
          format: null,
          metadata: null,
          includeLocal: true,
        )))!;
        expect(
          songs.map((song) => song.media.toJson()),
          unorderedEquals([
            playableFromLocal(
              LocalLibraryItem.fromJson(local.toJson()),
            ).toJson(),
            playableFromHistory(
              DownloadHistoryItem.fromJson(download.toJson()),
            ).toJson(),
          ]),
          reason: sort,
        );
        final page = await LibraryDatabase.instance.getQueueTrackPageResult(
          QueueLibraryDbQuery(sortMode: sort, limit: 1, playbackOnly: true),
        );
        expect(page.nextCursor, isNotNull, reason: sort);
        final next = await LibraryDatabase.instance.getQueueTrackPageResult(
          QueueLibraryDbQuery(
            sortMode: sort,
            limit: 1,
            playbackOnly: true,
            cursor: page.nextCursor,
          ),
        );
        expect(
          next.rows.single['source'],
          isNot(page.rows.single['source']),
          reason: sort,
        );
        expect(songs.map((entry) => entry.id), [
          for (final row in [page.rows.single, next.rows.single])
            row['source'] == 'local' ? 'local_shared' : 'dl_shared',
        ], reason: sort);
      }
    },
  );

  test(
    'a read-only database returns the same ordered playback metadata',
    () async {
      await _seed(520);
      final library = LibraryDatabase.instance;
      final db = await library.database;
      Future<List<PlayableMedia>> read() => library.readPlaybackTracks(
        const QueueLibraryDbQuery(sortMode: 'release-newest'),
        playableFromQueueRow,
      );
      final songs = await read();
      expect(songs, hasLength(520));
      await db.execute('PRAGMA query_only = ON');
      try {
        final fallback = await read();
        expect(
          fallback.map((song) => song.toJson()),
          songs.map((song) => song.toJson()),
        );
      } finally {
        await db.execute('PRAGMA query_only = OFF');
      }
    },
  );

  test('concurrent reads own their order and leave no temporary rows', () async {
    await _seed(1025);
    final library = LibraryDatabase.instance;
    await library.getQueueCounts(const QueueLibraryDbQuery());
    final db = await library.database;
    Future<String?> stamp() =>
        sqlite.readWriteStamp(db, ['main', 'history_db']);
    final before = await stamp();
    expect(before, isNotNull);
    Future<List<String>> read(String sort) => library.readPlaybackTracks(
      QueueLibraryDbQuery(sortMode: sort),
      (row) => row['id'] as String,
    );
    final results = await Future.wait([read('a-z'), read('z-a')]);
    expect(results.first, hasLength(1025));
    expect(results.last, results.first.reversed);
    expect(await stamp(), before);
    expect(
      await db.rawQuery(
        "SELECT name FROM sqlite_temp_master WHERE name LIKE 'playback_order_%'",
      ),
      isEmpty,
    );
  });

  test(
    'cancelled and failed queue reads discard partial data and release keys',
    () async {
      await _seed(1025);
      final library = LibraryDatabase.instance;
      var decoded = 0;
      final songs = await library.readPlaybackTracks(
        const QueueLibraryDbQuery(),
        (row) => ++decoded,
        isCancelled: () => decoded == 520,
      );
      expect(songs, isEmpty);
      expect(decoded, 520);
      await expectLater(
        library.readPlaybackTracks<int>(
          const QueueLibraryDbQuery(),
          (_) => throw StateError('bad row'),
        ),
        throwsStateError,
      );
      final db = await library.database;
      expect(
        await db.rawQuery(
          "SELECT name FROM sqlite_temp_master WHERE name LIKE 'playback_order_%'",
        ),
        isEmpty,
      );
    },
  );

  test(
    'the full queue respects download shadows, folders and disabled sources',
    () async {
      await _seed(1025);
      final download = DownloadHistoryItem(
        id: 'song-00002',
        trackName: 'Song 2',
        artistName: 'Artist 2',
        albumName: 'Album 2',
        service: 'example',
        filePath: '/music/song-00000.flac',
        downloadedAt: DateTime.utc(2026),
      );
      await HistoryDatabase.instance.upsert(download.toJson());

      final container = ProviderContainer();
      addTearDown(container.dispose);
      for (final (source, includeLocal, count) in [
        (null, true, 1025),
        ('downloaded', true, 1),
        (null, false, 1),
        ('local', false, 0),
        (LibrarySource.folder(LocalLibraryItem.legacySourceId), true, 1024),
      ]) {
        final LibrarySongListRequest list = (
          filterMode: 'all',
          sortMode: 'artist-desc',
          source: source,
          quality: null,
          format: null,
          metadata: null,
          includeLocal: includeLocal,
        );
        final songs = (await readLibrarySongList(container, list))!;
        final paged = await _pagedIds(list);
        expect(
          songs.length,
          count,
          reason: '$source, includeLocal: $includeLocal',
        );
        expect(songs.map((entry) => entry.id), paged);
        expect(paged, isNot(contains('local_song-00000')));
      }
    },
  );

  test(
    'Singles excludes an album split between a download and a scan',
    () async {
      await _seed(2);
      final download = DownloadHistoryItem(
        id: 'second',
        trackName: 'Other track',
        artistName: 'Artist 0',
        albumName: 'Album 0',
        service: 'example',
        filePath: '/music/other.flac',
        downloadedAt: DateTime.utc(2026),
      );
      await HistoryDatabase.instance.upsert(download.toJson());
      final container = ProviderContainer();
      addTearDown(container.dispose);
      const LibrarySongListRequest list = (
        filterMode: 'singles',
        sortMode: 'latest',
        source: null,
        quality: null,
        format: null,
        metadata: null,
        includeLocal: true,
      );
      final songs = (await readLibrarySongList(container, list))!;
      expect(await _pagedIds(list), ['local_song-00001']);
      expect(songs.map((entry) => entry.id), ['local_song-00001']);
    },
  );

  for (final (sort, format) in [
    ('oldest', null),
    ('a-z', null),
    ('latest', 'flac'),
  ]) {
    test('the song list is every page of the Library list, in its order '
        '($sort, format: $format)', () async {
      await _seed(3100);
      final container = ProviderContainer();
      addTearDown(container.dispose);
      final LibrarySongListRequest list = (
        filterMode: 'all',
        sortMode: sort,
        source: null,
        quality: null,
        format: format,
        metadata: null,
        includeLocal: true,
      );
      final paged = await _pagedIds(list);
      final songs = (await readLibrarySongList(container, list))!;

      expect(songs.length, format == null ? 3100 : 1034);
      expect(songs.map((song) => song.id).toList(), paged);
      if (format != null) {
        expect(
          songs.every((song) => song.media.source.endsWith('.flac')),
          isTrue,
        );
      }
    });
  }
}
