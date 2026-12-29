import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart'
    show databaseFactoryFfi, sqfliteFfiInit;
import 'package:mornye/models/unified_library_item.dart';
import 'package:mornye/services/album_completeness.dart';
import 'package:mornye/services/history_database.dart';
import 'package:mornye/services/library_database.dart';
import 'package:mornye/services/library_queue_store.dart';
import 'package:mornye/services/library_row_mapper.dart';
import 'package:mornye/services/library_search.dart';
import 'package:mornye/services/sqlite_helpers.dart' as sqlite;
import 'package:mornye/utils/logger.dart';

import 'support/recording_database.dart';

const _sources = ['legacy', 'music', 'offline', 'disabled'];

Map<String, dynamic> _scanned(
  String id,
  String path, {
  required int album,
  required int number,
  String source = 'legacy',
}) => LocalLibraryItem(
  id: id,
  sourceId: source,
  trackName: 'Song $number',
  artistName: 'Artist ${album % 4}',
  albumName: 'Album $album',
  albumArtist: 'Artist ${album % 4}',
  filePath: path,
  scannedAt: DateTime.utc(2026, 10, album + 1, number),
  fileModTime: album * 100 + number,
  isrc: number == 2 ? '' : 'ISRC$album$number',
  trackNumber: number,
  totalTracks: album % 3 == 0 ? null : album % 4 + 2,
  discNumber: 1,
  totalDiscs: 1,
  bitDepth: number.isEven ? 24 : 16,
  genre: album.isEven ? 'Pop' : null,
  releaseDate: '${2010 + album}',
).toJson();

Map<String, dynamic> _download(
  String id,
  String path, {
  required int album,
  required int number,
}) => {
  'id': id,
  'trackName': 'Song $number',
  'artistName': 'Artist ${album % 4}',
  'albumName': 'Album $album',
  'albumArtist': 'Artist ${album % 4}',
  'filePath': path,
  'service': 'example-provider',
  'downloadedAt': DateTime.utc(
    2026,
    9,
    album % 28 + 1,
    number,
  ).toIso8601String(),
  'isrc': 'DL$album$number',
  'trackNumber': number,
  'totalTracks': album % 4 + 2,
  'discNumber': 1,
  'totalDiscs': 1,
  'quality': number.isEven ? '24-bit' : '16-bit',
  'bitDepth': number.isEven ? 24 : 16,
  'genre': 'Pop',
  'releaseDate': '2020',
};

/// The SAF document of `/storage/emulated/0/Music/A[album]/[number].flac`.
String _saf(int album, int number) =>
    'content://com.android.externalstorage.documents/tree/primary%3AMusic/'
    'document/primary%3AMusic%2FA$album%2F$number.flac';

/// A connection of its own: by default sqflite reuses the open one.
Future<Database> _connection(String path) => databaseFactoryFfi.openDatabase(
  path,
  options: OpenDatabaseOptions(singleInstance: false),
);

Future<void> _addScanned(Database db, Map<String, dynamic> json) async {
  await db.insert('library', LibraryRowMapper.encode(json));
  final batch = db.batch();
  sqlite.putPathKeysInBatch(
    batch,
    'library_path_keys',
    json['id'] as String,
    json['filePath'] as String,
  );
  await batch.commit(noResult: true);
}

/// Scanned rows in every source state; downloads of some of the same files
/// as SAF documents or with another extension; one download matching two
/// scanned copies; a History path key without its row; [extraDownloads]
/// others.
Future<void> _seed({int extraDownloads = 0}) async {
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
  final downloads = <Map<String, dynamic>>[];
  for (var album = 0; album < 10; album++) {
    for (var number = 1; number <= album % 4 + 2; number++) {
      final android = album.isEven;
      await _addScanned(
        library,
        _scanned(
          'l-$album-$number',
          android
              ? '/storage/emulated/0/Music/A$album/$number.flac'
              : '/Users/me/Music/A$album/$number.m4a',
          album: album,
          number: number,
          source: _sources[(album + number) % 4],
        ),
      );
      if (album % 3 != 1 && number <= 2) {
        downloads.add(
          _download(
            'h-$album-$number',
            android
                ? _saf(album, number)
                : '/Users/me/Music/A$album/$number.opus',
            album: album,
            number: number,
          ),
        );
      }
    }
  }
  for (final (id, extension) in [('l-dup-1', 'flac'), ('l-dup-2', 'm4a')]) {
    await _addScanned(
      library,
      _scanned(id, '/Users/me/Music/Dup/1.$extension', album: 10, number: 1),
    );
  }
  downloads.add(
    _download('h-dup', '/Users/me/Music/Dup/1.opus', album: 10, number: 1),
  );
  for (var index = 0; index < extraDownloads; index++) {
    downloads.add(
      _download(
        'h-only-$index',
        '/Users/me/Downloads/$index.flac',
        album: 20 + index % 5,
        number: index % 3 + 1,
      ),
    );
  }
  await HistoryDatabase.instance.upsertBatch(downloads);
  await (await HistoryDatabase.instance.database).insert('history_path_keys', {
    'item_id': 'ghost',
    'path_key': '/Users/me/Music/A3/3.m4a',
  });
}

LibraryQueueStore _store(Database db, {bool snapshot = false}) =>
    LibraryQueueStore(
      db,
      historyFts: HistoryDatabase.instance.searchFtsAvailable,
      localFts: LibraryDatabase.instance.searchFtsAvailable,
      shadowSnapshot: snapshot,
    );

List<Object?> _counts(QueueLibraryCounts counts) => [
  counts.allTrackCount,
  counts.albumCount,
  counts.singleTrackCount,
];

List<Object?> _hits(List<LibrarySearchHit> hits) => [
  for (final hit in hits)
    [
      hit.source,
      hit.id,
      hit.title,
      hit.artist,
      hit.cover,
      hit.samplePath,
      hit.trackCount,
    ],
];

final _requests = <String, QueueLibraryDbQuery>{
  for (final source in [null, 'local', 'downloaded'])
    for (final sort in ['latest', 'a-z', 'album-asc', 'size-desc'])
      for (final MapEntry(key: name, value: build)
          in <String, QueueLibraryDbQuery Function(String?, String)>{
            'all': (source, sort) =>
                QueueLibraryDbQuery(source: source, sortMode: sort),
            'singles': (source, sort) => QueueLibraryDbQuery(
              source: source,
              sortMode: sort,
              filterMode: 'singles',
            ),
            'search': (source, sort) => QueueLibraryDbQuery(
              source: source,
              sortMode: sort,
              searchQuery: 'song 2',
            ),
            'album-artist': (source, sort) => QueueLibraryDbQuery(
              source: source,
              sortMode: sort,
              albumArtist: 'Artist 1',
            ),
            'genre': (source, sort) => QueueLibraryDbQuery(
              source: source,
              sortMode: sort,
              genreTags: const ['pop'],
            ),
            'hires': (source, sort) => QueueLibraryDbQuery(
              source: source,
              sortMode: sort,
              quality: 'hires',
            ),
            'flac': (source, sort) => QueueLibraryDbQuery(
              source: source,
              sortMode: sort,
              format: 'flac',
            ),
            'missing-genre': (source, sort) => QueueLibraryDbQuery(
              source: source,
              sortMode: sort,
              metadata: 'missing-genre',
            ),
            'incomplete': (source, sort) => QueueLibraryDbQuery(
              source: source,
              sortMode: sort,
              metadata: incompleteAlbumFilter,
            ),
            'unknown': (source, sort) => QueueLibraryDbQuery(
              source: source,
              sortMode: sort,
              metadata: unknownAlbumCompletenessFilter,
            ),
            'single-albums': (source, sort) => QueueLibraryDbQuery(
              source: source,
              sortMode: sort,
              includeSingleTrackAlbums: true,
            ),
          }.entries)
        '$name ${source ?? 'all'} $sort': build(source, sort),
};

/// Every family of reads that leaves out shadowed rows.
Future<Map<String, Object?>> _reads(
  Database db, {
  required bool snapshot,
}) async {
  final store = _store(db, snapshot: snapshot);
  final search = LibrarySearchStore(
    db,
    historyFts: HistoryDatabase.instance.searchFtsAvailable,
    localFts: LibraryDatabase.instance.searchFtsAvailable,
    shadowSnapshot: snapshot,
  );
  final reads = <String, Object?>{};
  for (final MapEntry(key: name, value: query) in _requests.entries) {
    final request = QueueLibraryDbQuery(
      source: query.source,
      sortMode: query.sortMode,
      filterMode: query.filterMode,
      searchQuery: query.searchQuery,
      albumArtist: query.albumArtist,
      genreTags: query.genreTags,
      quality: query.quality,
      format: query.format,
      metadata: query.metadata,
      includeSingleTrackAlbums: query.includeSingleTrackAlbums,
      limit: 1000,
    );
    reads['tracks $name'] = (await store.trackPage(request)).rows;
    reads['albums $name'] = (await store.albumPage(request)).rows;
    reads['counts $name'] = _counts(await store.counts(request));
    reads['artists $name'] = await store.artistPage(request);
  }
  reads['folders'] = await store.directoryEntries(includeLocal: true);
  reads['files'] = await store.songFiles();
  reads['genres'] = await store.genreSpellings(includeLocal: true);
  reads['mixes'] = [
    for (final source in ['downloaded', 'local'])
      ...await store.mixSongs(source: source, limit: 1000),
  ];
  for (final kind in [
    LibrarySearchKind.songs,
    LibrarySearchKind.albums,
    LibrarySearchKind.artists,
  ]) {
    for (final text in ['song', 'album 1', 'artist 2', 'so']) {
      reads['search ${kind.name} $text'] = _hits(
        await search.search(
          query: text,
          kind: kind,
          includeLocal: true,
          limit: 1000,
        ),
      );
    }
  }
  return reads;
}

Future<List<Map<String, Object?>>> _shadowPairs(Database db) => db.rawQuery(
  'SELECT item_id, history_id FROM ${sqlite.libraryShadowTable} '
  'ORDER BY item_id, history_id',
);

Future<List<Map<String, Object?>>> _currentPairs(Database db) => db.rawQuery('''
  SELECT DISTINCT lpk.item_id, hpk.item_id AS history_id
  FROM library_path_keys lpk
  JOIN history_db.history_path_keys hpk ON hpk.path_key = lpk.path_key
  WHERE hpk.item_id IN (SELECT id FROM history_db.history)
  ORDER BY 1, 2
''');

/// Reads through [LibraryDatabase], which uses its snapshot, against the
/// same reads through the row check on the same connection.
Future<void> _expectCurrent(String step) async {
  final library = LibraryDatabase.instance;
  final rowCheck = _store(await library.database);
  for (final request in const [
    QueueLibraryDbQuery(limit: 1000),
    QueueLibraryDbQuery(source: 'local', limit: 1000),
    QueueLibraryDbQuery(metadata: incompleteAlbumFilter, limit: 1000),
    QueueLibraryDbQuery(metadata: unknownAlbumCompletenessFilter, limit: 1000),
  ]) {
    expect(
      _counts(await library.getQueueCounts(request)),
      _counts(await rowCheck.counts(request)),
      reason: '$step counts',
    );
    expect(
      (await library.getQueueTrackPageResult(request)).rows,
      (await rowCheck.trackPage(request)).rows,
      reason: '$step tracks',
    );
    expect(
      (await library.getQueueAlbumPageResult(request)).rows,
      (await rowCheck.albumPage(request)).rows,
      reason: '$step albums',
    );
    expect(
      await library.getQueueArtistPage(request),
      await rowCheck.artistPage(request),
      reason: '$step artists',
    );
  }
  expect(
    await library.getDirectoryEntries(includeLocal: true),
    await rowCheck.directoryEntries(includeLocal: true),
    reason: '$step folders',
  );
  expect(
    await library.getGenreSpellings(includeLocal: true),
    await rowCheck.genreSpellings(includeLocal: true),
    reason: '$step genres',
  );
  expect(
    await library.getSongFiles(),
    await rowCheck.songFiles(),
    reason: '$step files',
  );
  for (final source in ['downloaded', 'local']) {
    expect(
      await library.getMixSongPage(source: source, limit: 1000),
      await rowCheck.mixSongs(source: source, limit: 1000),
      reason: '$step $source mixes',
    );
  }
  expect(
    _hits(
      await library.searchLibrary(
        query: 'song',
        kind: LibrarySearchKind.songs,
        includeLocal: true,
        limit: 1000,
      ),
    ),
    _hits(
      await LibrarySearchStore(
        await library.database,
        historyFts: HistoryDatabase.instance.searchFtsAvailable,
        localFts: library.searchFtsAvailable,
      ).search(
        query: 'song',
        kind: LibrarySearchKind.songs,
        includeLocal: true,
        limit: 1000,
      ),
    ),
    reason: '$step search',
  );
  // The reads above used a snapshot, not the row-check fallback.
  final db = await library.database;
  expect(await _shadowPairs(db), await _currentPairs(db), reason: step);
}

/// Keeps warnings in [LogBuffer] for the rest of the test, from an empty one.
void _captureWarnings() {
  final enabled = LogBuffer.loggingEnabled;
  LogBuffer.loggingEnabled = true;
  LogBuffer().clear();
  addTearDown(() => LogBuffer.loggingEnabled = enabled);
}

int _warnings(String text) => LogBuffer().entries
    .where((entry) => entry.level == 'WARN' && entry.message.contains(text))
    .length;

Future<int> _scannedSongs() async =>
    (await LibraryDatabase.instance.getQueueCounts(
      const QueueLibraryDbQuery(source: 'local'),
    )).allTrackCount;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const paths = MethodChannel('plugins.flutter.io/path_provider');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  late Directory root;

  setUp(() async {
    root = await Directory.systemTemp.createTemp('library-shadow-');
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
    'a Music scan and Songs agree across 2413 files with SAF downloads',
    () async {
      const path = '/storage/emulated/0/Music';
      const total = 2413;
      const downloaded = 1315;
      final library = LibraryDatabase.instance;
      await library.upsertSource(
        const LocalLibrarySource(id: 'music', path: path, displayName: 'Music'),
      );
      await HistoryDatabase.instance.upsertBatch([
        for (var i = 0; i < downloaded; i++)
          _download(
            'h-$i',
            _saf(i ~/ 12, i % 12 + 1),
            album: i ~/ 12,
            number: i % 12 + 1,
          ),
      ]);
      final scan = await library.upsertBatchExcludingHistory([
        for (var i = 0; i < total; i++)
          _scanned(
            'l-$i',
            '$path/A${i ~/ 12}/${i % 12 + 1}.flac',
            album: i ~/ 12,
            number: i % 12 + 1,
          ),
      ], sourceId: 'music');
      expect(scan, (upserted: 1098, skipped: downloaded));
      expect((await library.getSources()).single.trackCount, 1098);
      final counts = await library.getQueueCounts(const QueueLibraryDbQuery());
      expect(counts.allTrackCount, total);
      final folder = await library.getFolderCounts('music', path);
      expect(folder, (scanned: 1098, downloaded: downloaded));
      expect(folder.scanned + folder.downloaded, counts.allTrackCount);

      final songs = <String>{};
      QueueLibraryDbCursor? cursor;
      const size = 300;
      for (var offset = 0; offset < total; offset += size) {
        final page = await library.getQueueTrackPageResult(
          QueueLibraryDbQuery(
            combineAlbumSources: true,
            limit: size,
            offset: offset,
            cursor: cursor,
          ),
        );
        for (final row in page.rows) {
          final item = UnifiedLibraryItem.fromQueueRow(row)!;
          expect(songs.add(item.id), isTrue, reason: item.id);
        }
        cursor = page.nextCursor;
      }
      expect(songs, hasLength(total));
      expect(songs.where((id) => id.startsWith('dl_')), hasLength(downloaded));
      final entries = await library.getDirectoryEntries(includeLocal: true);
      expect(entries, hasLength(total));
    },
  );

  test(
    'folder counts follow downloads that move, hide a scan or disappear',
    () async {
      const path = '/storage/emulated/0/Music';
      const tree =
          'content://com.android.externalstorage.documents/tree/primary%3AMusic';
      final library = LibraryDatabase.instance;
      final history = HistoryDatabase.instance;
      await library.upsertSource(
        const LocalLibrarySource(id: 'music', path: path, displayName: 'Music'),
      );
      await library.upsertBatchExcludingHistory([
        _scanned('local', '$path/A1/2.flac', album: 1, number: 2),
      ], sourceId: 'music');
      await history.upsertBatch([
        _download('copy', _saf(1, 2), album: 1, number: 2),
        _download('other', '${path}2/A2/1.flac', album: 2, number: 1),
        _download('new', '$path/A1/3.opus', album: 1, number: 3),
      ]);
      for (final folder in [path, '$path/', tree]) {
        expect(await library.getFolderCounts('music', folder), (
          scanned: 0,
          downloaded: 2,
        ));
      }
      expect((await library.getSources()).single.trackCount, 1);
      expect(await history.updateFilePath('copy', '/elsewhere/2.flac'), isTrue);
      expect(await library.getFolderCounts('music', path), (
        scanned: 1,
        downloaded: 1,
      ));
      expect(await history.deleteByIds(['new']), 1);
      expect(await library.getFolderCounts('music', path), (
        scanned: 1,
        downloaded: 0,
      ));
    },
  );

  test(
    'folder counts keep a remote song once while it is saved offline',
    () async {
      const path = 'network://server/Album';
      const origin = '$path/song.flac';
      final library = LibraryDatabase.instance;
      await library.upsertSource(
        const LocalLibrarySource(id: 'music', path: path, displayName: 'Album'),
      );
      await library.upsertBatchExcludingHistory([
        _scanned('remote', origin, album: 1, number: 1),
      ], sourceId: 'music');
      await HistoryDatabase.instance.upsert({
        ..._download('offline', '/phone/song.flac', album: 1, number: 1),
        'originFilePath': origin,
      });
      expect(await library.getFolderCounts('music', path), (
        scanned: 0,
        downloaded: 1,
      ));
      await HistoryDatabase.instance.deleteByIds(['offline']);
      expect(await library.getFolderCounts('music', path), (
        scanned: 1,
        downloaded: 0,
      ));
    },
  );

  test(
    'folder counts treat each path literally and keep grants separate',
    () async {
      const sdTree = 'content://docs/tree/ABCD-0123%3AMusic';
      final library = LibraryDatabase.instance;
      final files = [
        '/Audio/Music%_[]/Artist/track.flac',
        '/Audio/MusicXX/Artist/track.flac',
        'network://server/Music/A/track.flac',
        'network://server/MusicLive/other.flac',
        r'C:\Music\album\file.flac',
        r'C:\Music2\album\file.flac',
        '$sdTree/document/ABCD-0123%3AMusic%2FA%2F1.flac',
        'content://docs/document/ABCD-0123%3AMusic%2FA%2F2.flac',
        'content://other/document/ABCD-0123%3AMusic%2FA%2F3.flac',
        'content://opaque/tree/123/document/674',
        'content://opaque/tree/1234/document/675',
      ];
      await HistoryDatabase.instance.upsertBatch([
        for (final (i, file) in files.indexed)
          _download('h-$i', file, album: 1, number: i + 1),
      ]);
      for (final (folder, count) in [
        ('/Audio/Music%_[]', 1),
        ('network://server/Music', 1),
        (r'\\?\C:\music', 1),
        (sdTree, 2),
        ('content://opaque/tree/123', 1),
      ]) {
        expect(await library.getFolderCounts('music', folder), (
          scanned: 0,
          downloaded: count,
        ), reason: folder);
      }
    },
  );

  test(
    'a history key without a download cannot hide or discard a file',
    () async {
      const folder = '/music';
      const path = '$folder/Artist/Song.flac';
      final library = LibraryDatabase.instance;
      await library.upsertSource(
        const LocalLibrarySource(
          id: 'music',
          path: folder,
          displayName: 'Music',
        ),
      );
      final history = await HistoryDatabase.instance.database;
      await history.insert('history_path_keys', {
        'item_id': 'gone',
        'path_key': path,
      });
      final scan = await library.upsertBatchExcludingHistory([
        _scanned('kept', path, album: 1, number: 1),
      ], sourceId: 'music');
      expect(scan, (upserted: 1, skipped: 0));
      expect(await library.deleteDownloadedRowsForSource('music'), 0);
      expect(await library.getFolderCounts('music', folder), (
        scanned: 1,
        downloaded: 0,
      ));
      final db = await library.database;
      for (final snapshot in [false, true]) {
        final store = _store(db, snapshot: snapshot);
        final page = await store.trackPage(const QueueLibraryDbQuery());
        expect(page.rows, hasLength(1));
        expect((page.rows.single['item'] as Map)['id'], 'kept');
      }
    },
  );

  for (final extraDownloads in [0, 60]) {
    test(
      'the snapshot selects the rows the row check selects '
      '(${extraDownloads == 0 ? 'fewer' : 'more'} downloads than songs)',
      () async {
        await _seed(extraDownloads: extraDownloads);
        final db = await LibraryDatabase.instance.database;
        // Size sorts read the size index this page creates; the counts
        // build the snapshot.
        await LibraryDatabase.instance.getQueueTrackPageResult(
          const QueueLibraryDbQuery(sortMode: 'size-desc'),
        );
        await LibraryDatabase.instance.getQueueCounts(
          const QueueLibraryDbQuery(),
        );
        final sizes = (await db.rawQuery(
          'SELECT (SELECT COUNT(*) FROM library) AS library, '
          '(SELECT COUNT(*) FROM history_db.history) AS history',
        )).single;
        // Each case builds the pairs from a different side.
        expect(
          (sizes['history'] as int) * 2 < (sizes['library'] as int),
          extraDownloads == 0,
        );
        final pairs = await _shadowPairs(db);
        expect(pairs, await _currentPairs(db));
        expect(
          pairs.map((pair) => pair['item_id']).toSet(),
          containsAll(['l-0-1', 'l-5-2', 'l-dup-1', 'l-dup-2']),
        );
        expect(
          pairs.map((pair) => pair['history_id']),
          isNot(contains('ghost')),
        );

        final rowCheck = await _reads(db, snapshot: false);
        final snapshot = await _reads(db, snapshot: true);
        expect(snapshot.keys, rowCheck.keys);
        for (final name in rowCheck.keys) {
          expect(snapshot[name], rowCheck[name], reason: name);
        }
        // The fixture exercises each completeness verdict.
        final albums = (rowCheck['albums all all latest'] as List)
            .cast<Map<String, Object?>>();
        expect(rowCheck['albums incomplete all latest'], isNotEmpty);
        expect(rowCheck['albums unknown all latest'], isNotEmpty);
        expect(albums, isNotEmpty);
      },
    );
  }

  test(
    'offline origins are shadowed in both query paths without physical aliases',
    () async {
      await _seed();
      final db = await LibraryDatabase.instance.database;
      const origin = 'network://nas/Artist/Album/original.flac';
      await _addScanned(
        db,
        _scanned('server-original', origin, album: 40, number: 1),
      );
      final offline = {
        ..._download(
          'offline-copy',
          '/phone/original.flac',
          album: 40,
          number: 1,
        ),
        'originFilePath': origin,
      };
      await HistoryDatabase.instance.upsert(offline);
      await LibraryDatabase.instance.getQueueTrackPage(
        const QueueLibraryDbQuery(),
      );
      final snapshot = sqlite.LibraryShadowSnapshot();
      expect(await snapshot.read(db, (ready) async => ready), isTrue);
      for (final useSnapshot in [false, true]) {
        final store = LibraryQueueStore(
          db,
          historyFts: false,
          localFts: false,
          shadowSnapshot: useSnapshot,
        );
        final page = await store.trackPage(
          const QueueLibraryDbQuery(searchQuery: 'album 40'),
        );
        expect(page.rows, hasLength(1));
        expect((page.rows.single['item'] as Map)['id'], 'offline-copy');
      }
      expect(
        await db.rawQuery(
          'SELECT item_id FROM library_path_keys WHERE path_key = ?',
          [origin],
        ),
        isNotEmpty,
      );
      expect(
        await HistoryDatabase.instance.getPhysicalFileIds([origin]),
        isEmpty,
      );
      await HistoryDatabase.instance.deleteByIds(['offline-copy']);
      await snapshot.refresh(db);
      final after = await LibraryQueueStore(
        db,
        historyFts: false,
        localFts: false,
        shadowSnapshot: true,
      ).trackPage(const QueueLibraryDbQuery(searchQuery: 'album 40'));
      expect((after.rows.single['item'] as Map)['id'], 'server-original');
    },
  );

  test('every writer refreshes the snapshot before the next read', () async {
    await _seed();
    final library = LibraryDatabase.instance;
    await _expectCurrent('seed');
    final base = await _scannedSongs();

    // A download of a scanned file, through the History connection.
    await HistoryDatabase.instance.upsert(
      _download('h-new', _saf(4, 1), album: 4, number: 1),
    );
    expect(await _scannedSongs(), base - 1);
    await _expectCurrent('history download');
    await HistoryDatabase.instance.deleteByIds(['h-new']);
    expect(await _scannedSongs(), base);
    await _expectCurrent('history delete');

    // Another connection, as Android's native store or a Rust restore.
    final native = await _connection(p.join(root.path, 'history.db'));
    addTearDown(native.close);
    await native.insert('history', {
      'id': 'native',
      'track_name': 'Song 1',
      'artist_name': 'Artist 0',
      'album_name': 'Album 4',
      'file_path': 'file:///storage/emulated/0/Music/A4/1.flac',
      'service': 'example-provider',
      'downloaded_at': '2026-10-30T00:00:00Z',
    });
    final batch = native.batch();
    sqlite.putPathKeysInBatch(
      batch,
      'history_path_keys',
      'native',
      'file:///storage/emulated/0/Music/A4/1.flac',
    );
    await batch.commit(noResult: true);
    expect(await _scannedSongs(), base - 1);
    await _expectCurrent('native history write');
    await native.delete('history_path_keys', where: "item_id = 'native'");
    expect(await _scannedSongs(), base);
    await _expectCurrent('native history delete');

    // Raw writes on the Library connection itself, to either schema.
    final db = await library.database;
    await db.delete(
      'history_db.history_path_keys',
      where: 'item_id = ?',
      whereArgs: ['h-0-1'],
    );
    expect(await _scannedSongs(), base + 1);
    await _expectCurrent('raw history key delete');
    await _addScanned(
      db,
      _scanned(
        'l-copy',
        '/storage/emulated/legacy/Music/A2/1.m4a',
        album: 2,
        number: 1,
      ),
    );
    await _addScanned(
      db,
      _scanned('l-fresh', '/Users/me/Music/Fresh/1.flac', album: 11, number: 1),
    );
    expect(await _scannedSongs(), base + 2);
    await _expectCurrent('raw library insert');
    await db.update(
      'library',
      {'album_name': 'Renamed'},
      where: 'id = ?',
      whereArgs: ['l-0-1'],
    );
    await _expectCurrent('raw library update');

    // Library repository writes: deletes, sources and scans.
    await library.deleteByIds(['l-fresh']);
    expect(await _scannedSongs(), base + 1);
    await _expectCurrent('delete');
    await library.updateSourceState('music', enabled: false);
    await _expectCurrent('source disabled');
    await library.updateSourceState('music', enabled: true);
    await _expectCurrent('source enabled');
    await library.removeSource('offline');
    await _expectCurrent('source removed');
    await library.upsertBatchExcludingHistory([
      _scanned(
        'l-scan',
        '/Users/me/Music/Scan/1.flac',
        album: 12,
        number: 1,
        source: 'music',
      ),
    ], sourceId: 'music');
    await _expectCurrent('incremental scan');
    await library.deleteByPaths(['/Users/me/Music/Scan/1.flac']);
    await _expectCurrent('scan removal');

    // A writer on another Library connection.
    final other = await _connection(p.join(root.path, 'local_library.db'));
    addTearDown(other.close);
    await _addScanned(
      other,
      _scanned('l-other', '/sdcard/Music/A6/1.opus', album: 6, number: 1),
    );
    await _expectCurrent('other library connection');

    // A new connection starts without the TEMP table.
    await library.close();
    await _expectCurrent('reopened');
    await HistoryDatabase.instance.clearAll();
    await _expectCurrent('history cleared');
    await library.clearAll();
    expect(await _scannedSongs(), 0);
    await _expectCurrent('library cleared');
  });

  test('reads and other snapshots leave the snapshot current', () async {
    await _seed();
    final library = LibraryDatabase.instance;
    await library.getQueueCounts(const QueueLibraryDbQuery());
    final db = await library.database;
    final snapshot = sqlite.LibraryShadowSnapshot();
    expect(await snapshot.refresh(db), isNotNull);
    expect(snapshot.rebuilds, 1);
    expect(
      await Future.wait([for (var i = 0; i < 6; i++) snapshot.refresh(db)]),
      everyElement(isNotNull),
    );
    expect(snapshot.rebuilds, 1);

    // Reads, and the Library's own rebuild of the same TEMP table, write no
    // rows in either database.
    await HistoryDatabase.instance.upsert(
      _download('h-new', _saf(4, 1), album: 4, number: 1),
    );
    await library.getQueueCounts(const QueueLibraryDbQuery());
    await library.searchLibrary(
      query: 'song',
      kind: LibrarySearchKind.albums,
      includeLocal: true,
    );
    await library.getLookupIndex();
    expect(await snapshot.refresh(db), isNotNull);
    expect(snapshot.rebuilds, 2);
    expect(await snapshot.refresh(db), isNotNull);
    expect(snapshot.rebuilds, 2);

    await db.update(
      'library',
      {'genre': 'Jazz'},
      where: 'id = ?',
      whereArgs: ['l-0-1'],
    );
    expect(
      await Future.wait([for (var i = 0; i < 6; i++) snapshot.refresh(db)]),
      everyElement(isNotNull),
    );
    expect(snapshot.rebuilds, 3);
  });

  test('a write during a rebuild reaches the next refresh', () async {
    await _seed();
    final library = LibraryDatabase.instance;
    await library.getQueueCounts(const QueueLibraryDbQuery());
    final db = await library.database;
    final snapshot = sqlite.LibraryShadowSnapshot();
    final building = snapshot.refresh(db);
    await HistoryDatabase.instance.upsert(
      _download('h-new', _saf(4, 1), album: 4, number: 1),
    );
    expect(await building, isNotNull);
    expect(await snapshot.refresh(db), isNotNull);
    expect(
      (await _shadowPairs(db)).map((pair) => pair['item_id']),
      contains('l-4-1'),
    );
  });

  test('a write before the query finishes reads the row check', () async {
    await _seed();
    final library = LibraryDatabase.instance;
    await library.getQueueCounts(const QueueLibraryDbQuery());
    final db = await library.database;
    const scanned = QueueLibraryDbQuery(source: 'local');
    final writers = <String, Future<void> Function()>{
      'none': () async {},
      'History connection': () => HistoryDatabase.instance.upsert(
        _download('h-new', _saf(4, 1), album: 4, number: 1),
      ),
      'Library connection': () => db.delete(
        'history_db.history_path_keys',
        where: 'item_id = ?',
        whereArgs: ['h-0-1'],
      ),
    };
    for (final MapEntry(key: writer, value: write) in writers.entries) {
      final snapshot = sqlite.LibraryShadowSnapshot();
      final modes = <bool>[];
      final counts = await snapshot.read(db, (snap) async {
        modes.add(snap);
        // The write lands after the snapshot and before the query.
        if (modes.length == 1) await write();
        return _counts(await _store(db, snapshot: snap).counts(scanned));
      });
      expect(modes, writer == 'none' ? [true] : [true, false], reason: writer);
      expect(counts, _counts(await _store(db).counts(scanned)), reason: writer);
    }
  });

  test(
    'a page or a search after a write does not build the snapshot',
    () async {
      await _seed();
      final library = LibraryDatabase.instance;
      await library.getQueueCounts(const QueueLibraryDbQuery());
      final db = await library.database;
      final built = await _shadowPairs(db);
      // The download shadows l-4-1, which the built snapshot does not hold.
      await HistoryDatabase.instance.upsert(
        _download('h-new', _saf(4, 1), album: 4, number: 1),
      );
      const page = QueueLibraryDbQuery(source: 'local', limit: 1000);
      expect(
        (await library.getQueueTrackPageResult(page)).rows,
        (await _store(db).trackPage(page)).rows,
      );
      expect(
        _hits(
          await library.searchLibrary(
            query: 'song',
            kind: LibrarySearchKind.songs,
            includeLocal: true,
            limit: 1000,
          ),
        ),
        _hits(
          await LibrarySearchStore(
            db,
            historyFts: HistoryDatabase.instance.searchFtsAvailable,
            localFts: library.searchFtsAvailable,
          ).search(
            query: 'song',
            kind: LibrarySearchKind.songs,
            includeLocal: true,
            limit: 1000,
          ),
        ),
      );
      expect(await _shadowPairs(db), built);
      expect(await _currentPairs(db), isNot(built));

      // A completeness filter assesses every album, so it builds one.
      const incomplete = QueueLibraryDbQuery(
        metadata: incompleteAlbumFilter,
        limit: 1000,
      );
      expect(
        (await library.getQueueTrackPageResult(incomplete)).rows,
        (await _store(db).trackPage(incomplete)).rows,
      );
      expect(await _shadowPairs(db), await _currentPairs(db));
    },
  );

  test('a read that does not build uses only a current snapshot', () async {
    await _seed();
    final library = LibraryDatabase.instance;
    await library.getQueueCounts(const QueueLibraryDbQuery());
    final db = await library.database;
    final snapshot = sqlite.LibraryShadowSnapshot();
    Future<bool> pageRead() =>
        snapshot.read(db, (snap) async => snap, rebuild: false);
    expect(await pageRead(), isFalse);
    expect(snapshot.rebuilds, 0);
    expect(await snapshot.refresh(db), isNotNull);
    expect(await pageRead(), isTrue);
    await HistoryDatabase.instance.upsert(
      _download('h-new', _saf(4, 1), album: 4, number: 1),
    );
    expect(await pageRead(), isFalse);
    expect(snapshot.rebuilds, 1);
  });

  test('a failed build waits for the next write and warns once', () async {
    _captureWarnings();
    final db = await _connection(inMemoryDatabasePath);
    addTearDown(db.close);
    await db.execute('ATTACH DATABASE ? AS history_db', [':memory:']);
    // Without History tables every build fails.
    await db.execute(
      'CREATE TABLE library(id TEXT PRIMARY KEY, file_path TEXT)',
    );
    await db.execute(
      'CREATE TABLE library_path_keys(item_id TEXT NOT NULL, '
      'path_key TEXT NOT NULL)',
    );
    final snapshot = sqlite.LibraryShadowSnapshot();
    for (var i = 0; i < 3; i++) {
      expect(await snapshot.read(db, (snap) async => snap), isFalse);
    }
    expect(snapshot.rebuilds, 1);
    await db.insert('library', {'id': 'a'});
    expect(await snapshot.refresh(db), isNull);
    expect(await snapshot.refresh(db), isNull);
    expect(snapshot.rebuilds, 2);
    expect(_warnings('Download shadow snapshot unavailable'), 1);

    await db.execute(
      'CREATE TABLE history_db.history(id TEXT, origin_file_path TEXT)',
    );
    await db.execute(
      'CREATE TABLE history_db.history_path_keys(item_id TEXT NOT NULL, '
      'path_key TEXT NOT NULL)',
    );
    // DDL is no data change; the next write is.
    expect(await snapshot.refresh(db), isNull);
    await db.insert('library', {'id': 'b'});
    expect(await snapshot.read(db, (snap) async => snap), isTrue);
    expect(snapshot.rebuilds, 3);
  });

  test('a failing snapshot query keeps the row check and warns once', () async {
    await _seed();
    final library = LibraryDatabase.instance;
    await library.getQueueCounts(const QueueLibraryDbQuery());
    final db = await library.database;
    final snapshot = sqlite.LibraryShadowSnapshot();
    expect(await snapshot.refresh(db), isNotNull);
    _captureWarnings();
    for (var i = 0; i < 2; i++) {
      final modes = <bool>[];
      await snapshot.read(db, (snap) async {
        modes.add(snap);
        if (snap) await db.rawQuery('SELECT * FROM temp.no_such_snapshot');
        return snap;
      });
      expect(modes, [true, false]);
    }
    expect(_warnings('Download shadow snapshot query failed'), 1);
  });

  test('without a stamp the reads keep the row check', () async {
    final memory = await databaseFactoryFfi.openDatabase(inMemoryDatabasePath);
    addTearDown(memory.close);
    final snapshot = sqlite.LibraryShadowSnapshot();
    // history_db is not attached, so its data_version cannot be read.
    expect(await snapshot.refresh(memory), isNull);
    expect(await snapshot.refresh(_NoBatchResults()), isNull);
    expect(await snapshot.read(memory, (snap) async => snap), isFalse);
    expect(snapshot.rebuilds, 0);
  });

  test('the lookup index is reused until the Library changes', () async {
    await _seed();
    final library = LibraryDatabase.instance;
    final first = await library.getLookupIndex();
    expect(first.isrcs, containsAll(['ISRC01', 'ISRC31']));
    expect(identical(await library.getLookupIndex(), first), isTrue);

    // Downloads, reads and snapshot rebuilds leave the Library unchanged.
    await HistoryDatabase.instance.upsert(
      _download('h-new', _saf(4, 1), album: 4, number: 1),
    );
    await library.getQueueCounts(const QueueLibraryDbQuery());
    expect(identical(await library.getLookupIndex(), first), isTrue);

    // 'ISRC01' is scanned in the music source, 'ISRC31' in the legacy one.
    await library.updateSourceState('music', enabled: false);
    final disabled = await library.getLookupIndex();
    expect(disabled.isrcs, isNot(contains('ISRC01')));
    expect(disabled.isrcs, contains('ISRC31'));
    await library.updateSourceState('music', enabled: true);
    expect((await library.getLookupIndex()).isrcs, contains('ISRC01'));

    final other = await _connection(p.join(root.path, 'local_library.db'));
    addTearDown(other.close);
    await _addScanned(
      other,
      _scanned('l-other', '/Users/me/Music/Other/1.flac', album: 30, number: 1),
    );
    expect((await library.getLookupIndex()).isrcs, contains('ISRC301'));

    await _addScanned(
      await library.database,
      _scanned('l-raw', '/Users/me/Music/Raw/1.flac', album: 31, number: 1),
    );
    final raw = await library.getLookupIndex();
    expect(raw.isrcs, contains('ISRC311'));
    expect(identical(await library.getLookupIndex(), raw), isTrue);

    await library.close();
    expect(identical(await library.getLookupIndex(), raw), isFalse);
  });

  test('a lookup index of several pages is complete', () async {
    await _seed();
    final db = await LibraryDatabase.instance.database;
    // Both sources hold the first 200 values.
    for (final (source, from) in const [('legacy', 0), ('music', 24800)]) {
      await db.execute(
        'WITH RECURSIVE n(i) AS (SELECT ? UNION ALL SELECT i + 1 FROM n '
        'WHERE i < ?) INSERT INTO ${LibraryDatabase.lookupSummaryTable} '
        "SELECT ?, 'isrc', printf('PAGE%06d', i % 25000), 1 FROM n",
        [from, from + 24999, source],
      );
    }
    final queries = _Queries(db);
    final index = await LibraryDatabase.withDatabase(queries).getLookupIndex();
    expect(index.isrcs.where((isrc) => isrc.startsWith('PAGE')), {
      for (var i = 0; i < 25000; i++) 'PAGE${'$i'.padLeft(6, '0')}',
    });
    expect(index.isrcs, containsAll(['ISRC01', 'ISRC31']));
    expect(index.matchKeys, contains('song 1|artist 0'));
    expect(() => index.isrcs.add('X'), throwsUnsupportedError);
    expect(() => index.matchKeys.clear(), throwsUnsupportedError);
    expect(queries.asked.where((sql) => sql.contains('GROUP BY')), isEmpty);
  });

  test('a write between two pages of the lookup index hides nothing', () async {
    await _seed();
    final db = await LibraryDatabase.instance.database;
    const table = LibraryDatabase.lookupSummaryTable;
    final sources = await db.rawQuery(
      'SELECT id FROM library_sources WHERE enabled = 1 AND available = 1',
    );
    final (first, last) = (sources.first['id'], sources.last['id']);
    expect(first, isNot(last));
    await db.insert(table, {
      'source_id': last,
      'kind': 'isrc',
      'value': 'MOVED',
      'ref_count': 1,
    });
    final queries = _Queries(db);
    // The song moves to the source whose page was just read.
    queries.after = (sql) async {
      if (!sql.contains('value > ?')) return;
      queries.after = null;
      await db.update(
        table,
        {'source_id': first},
        where: 'value = ?',
        whereArgs: ['MOVED'],
      );
    };
    final index = await LibraryDatabase.withDatabase(queries).getLookupIndex();
    expect(queries.after, isNull);
    expect(index.isrcs, contains('MOVED'));
  });

  test('reads that start together attach the history once', () async {
    await _seed();
    final db = await _connection(p.join(root.path, 'local_library.db'));
    addTearDown(db.close);
    final queries = _Queries(db);
    final library = LibraryDatabase.withDatabase(queries);
    await Future.wait([
      for (var read = 0; read < 7; read++) library.openWithHistory(),
    ]);
    expect(
      queries.asked.where((sql) => sql.startsWith('ATTACH')),
      hasLength(1),
    );
    expect(await db.rawQuery('SELECT id FROM history_db.history'), isNotEmpty);
  });

  group('saved page order', () {
    Future<List<Object?>> tables(Database db) async => [
      for (final row in await db.rawQuery(
        'SELECT name FROM sqlite_temp_master '
        "WHERE name LIKE 'library_order_%' ORDER BY name",
      ))
        row['name'],
    ];

    Future<QueueLibraryDbPage> page(
      LibraryQueueStore store,
      QueueLibraryDbQuery request,
    ) => request.filterMode == 'albums'
        ? store.albumPage(request)
        : store.trackPage(request);

    test('every page has the rows a full sort gives', () async {
      await _seed(extraDownloads: 40);
      final library = LibraryDatabase.instance;
      await library.getQueueTrackPage(
        const QueueLibraryDbQuery(sortMode: 'size-asc'),
      );
      await library.getQueueCounts(const QueueLibraryDbQuery());
      final db = await library.database;
      for (final sort in [
        'latest', 'oldest', 'artist-asc', 'album-desc', 'release-oldest', //
        'year-desc', 'genre-desc', 'size-desc', 'quality-asc', 'favorite-asc',
      ]) {
        for (final (mode, source, quality, combine) in [
          ('all', null, null, true),
          ('all', 'on-device', 'hires', true),
          ('singles', null, null, true),
          ('albums', null, null, true),
          ('albums', null, 'hires', true),
          ('albums', null, null, false),
          ('albums', 'local', null, true),
          ('albums', 'downloaded', null, true),
        ]) {
          QueueLibraryDbCursor? cursor;
          for (final offset in [0, 4, 8, 13]) {
            final request = QueueLibraryDbQuery(
              sortMode: sort,
              filterMode: mode,
              source: source,
              quality: quality,
              combineAlbumSources: combine,
              favoriteKeysJson: '["isrc:DL01","local:l-1-2"]',
              limit: 4,
              offset: offset,
              // The last page jumps, as a dragged scrollbar does.
              cursor: offset == 13 ? null : cursor,
            );
            final expected = await page(_store(db), request);
            final actual = await page(_store(db, snapshot: true), request);
            final reason = '$mode $sort $source $quality $combine $offset';
            expect(actual.rows, expected.rows, reason: reason);
            expect(
              actual.nextCursor?.values,
              expected.nextCursor?.values,
              reason: reason,
            );
            cursor = expected.nextCursor;
            if (cursor == null) break;
          }
        }
      }
      expect(await tables(db), hasLength(4));
    });

    test('the Library is sorted once until something is written', () async {
      await _seed(extraDownloads: 40);
      final library = LibraryDatabase.instance;
      const counts = QueueLibraryDbQuery();
      await library.getQueueCounts(counts);
      final db = await library.database;
      QueueLibraryDbQuery albums(int offset, [QueueLibraryDbCursor? cursor]) =>
          QueueLibraryDbQuery(
            sortMode: 'a-z',
            filterMode: 'albums',
            combineAlbumSources: true,
            limit: 3,
            offset: offset,
            cursor: cursor,
          );
      final first = await library.getQueueAlbumPageResult(albums(0));
      final saved = await tables(db);
      expect(saved, hasLength(1));
      await library.getQueueAlbumPageResult(albums(3, first.nextCursor));
      expect(await tables(db), saved);

      // The first album goes, so the old cursor no longer sits at offset 3.
      final gone = first.rows.first['album_key'] as String;
      await db.delete('library', where: 'album_key = ?', whereArgs: [gone]);
      await db.delete(
        'history_db.history',
        where: 'album_key = ?',
        whereArgs: [gone],
      );
      final request = albums(3, first.nextCursor);
      final next = await library.getQueueAlbumPageResult(request);
      expect(next.rows, (await _store(db).albumPage(request)).rows);
      final renewed = await tables(db);
      expect(renewed, hasLength(1));
      expect(renewed, isNot(saved));
    });

    test('downloads alone page the same way', () async {
      await _seed(extraDownloads: 40);
      final library = LibraryDatabase.instance;
      await library.getQueueCounts(const QueueLibraryDbQuery());
      final db = await library.database;
      const request = QueueLibraryDbQuery(
        sortMode: 'artist-desc',
        includeLocal: false,
        limit: 10,
      );
      final page = await _store(db).trackPage(request);
      expect(await tables(db), hasLength(1));
      final all = await _store(db).trackPage(
        const QueueLibraryDbQuery(
          sortMode: 'artist-desc',
          includeLocal: false,
          searchQuery: 'song',
          limit: 10,
        ),
      );
      expect(page.rows, all.rows);
    });
  });
}

/// A platform whose batch calls return no results, as a mocked channel does.
/// Notes the statements sent to [_db] and can write after one of them.
class _Queries implements Database {
  _Queries(this._db);
  final Database _db;
  final asked = <String>[];
  Future<void> Function(String sql)? after;

  @override
  Batch batch() => _db.batch();

  @override
  Future<void> execute(String sql, [List<Object?>? arguments]) {
    asked.add(sql);
    return _db.execute(sql, arguments);
  }

  @override
  Future<List<Map<String, Object?>>> rawQuery(
    String sql, [
    List<Object?>? arguments,
  ]) async {
    asked.add(sql);
    final rows = await _db.rawQuery(sql, arguments);
    await after?.call(sql);
    return rows;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _NoBatchResults implements Database {
  @override
  Batch batch() => EmptyQueryBatch();

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
