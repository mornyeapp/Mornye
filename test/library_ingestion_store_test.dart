import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/services/library_database.dart';
import 'package:mornye/services/library_ingestion_store.dart';
import 'package:mornye/services/library_schema.dart';
import 'package:mornye/services/sqlite_helpers.dart' as sqlite;

import 'support/library_native_fixture.dart';
import 'support/sqlite_process_database.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late SqliteProcessDatabase database;
  late LibraryIngestionStore store;

  setUp(() async {
    database = await SqliteProcessDatabase.open();
    await createNativeLibraryFixture(database);
    store = LibraryIngestionStore(
      openDatabase: () async => database,
      ensureHistoryAttached: (_) async {},
    );
    await addNativeLibraryTrack(database, nativeLibraryTrack('kept'));
    await addNativeLibraryTrack(database, nativeLibraryTrack('gone'));
    await addNativeLibraryTrack(
      database,
      nativeLibraryTrack('elsewhere'),
      source: 'other',
    );
    await addNativeLibraryDownload(database, '/music/downloaded.flac');
  });
  tearDown(() => database.close());

  Future<List<String>> ids() async => [
    for (final row in await database.rawQuery(
      'SELECT id, source_id, track_name FROM library ORDER BY id',
    ))
      '${row['id']}@${row['source_id']}:${row['track_name']}',
  ];

  Future<List<String>> keyOwners() async => [
    for (final row in await database.rawQuery(
      'SELECT DISTINCT item_id FROM library_path_keys ORDER BY item_id',
    ))
      row['item_id'] as String,
  ];

  Future<List<Object?>> tempTables() async => [
    for (final row in await database.rawQuery(
      "SELECT name FROM sqlite_temp_master WHERE type = 'table'",
    ))
      row['name'],
  ];

  test('incremental upserts skip History files and keep the rest', () async {
    final result = await store.upsertBatchExcludingHistory([
      {...nativeLibraryTrack('kept'), 'trackName': 'Renamed'},
      nativeLibraryTrack('new'),
      nativeLibraryTrack('download', path: '/music/downloaded.flac'),
      {...nativeLibraryTrack('new'), 'trackName': 'Latest'},
    ], sourceId: 'source');

    expect(result, (upserted: 2, skipped: 1));
    expect(await ids(), [
      'elsewhere@other:Track elsewhere',
      'gone@source:Track gone',
      'kept@source:Renamed',
      'new@source:Latest',
    ]);
    expect(await keyOwners(), ['elsewhere', 'gone', 'kept', 'new']);
    expect(await tempTables(), isEmpty);
    await expectLater(
      store.upsertBatchExcludingHistory([
        {...nativeLibraryTrack('blank'), 'id': ' '},
      ], sourceId: 'source'),
      throwsFormatException,
    );
    expect(await tempTables(), isEmpty);
  });

  test('two paths with the same short id both stay', () async {
    Map<String, dynamic> song(String name) =>
        nativeLibraryTrack('lib_1a2b', path: '/music/$name.flac');
    Future<Map<String, String>> stored() async => {
      for (final row in await database.rawQuery(
        "SELECT id, file_path FROM library WHERE id LIKE 'lib%'",
      ))
        row['file_path'] as String: row['id'] as String,
    };
    await store.upsertBatchExcludingHistory([song('a')], sourceId: 'source');
    await store.upsertBatchExcludingHistory([song('b')], sourceId: 'source');
    final ids = await stored();
    expect(ids.keys, {'/music/a.flac', '/music/b.flac'});
    expect(ids['/music/a.flac'], 'lib_1a2b');
    expect(ids.values.toSet(), hasLength(2));

    await store.upsertBatchExcludingHistory([song('b')], sourceId: 'source');
    expect(await stored(), ids);
    await store.replaceSourceStream(
      'source',
      Stream.fromIterable([song('a'), song('b')]),
      batchSize: 1,
    );
    expect(await stored(), ids);
  });

  test('a scan dates new files and keeps the date of known ones', () async {
    Future<Map<String, int>> added() async => {
      for (final row in await database.rawQuery(
        'SELECT id, sort_added FROM library',
      ))
        row['id'] as String: row['sort_added'] as int,
    };
    final before = await added();
    final start = DateTime.now().millisecondsSinceEpoch;
    // Files copied with their old dates, and one whose tags were edited.
    final rows = [
      nativeLibraryTrack('older', timestamp: 1000),
      nativeLibraryTrack('newer', timestamp: 2000),
      {...nativeLibraryTrack('kept'), 'fileModTime': start},
    ];
    await store.replaceSourceStream('source', Stream.fromIterable(rows));
    var now = await added();
    expect(now['kept'], before['kept']);
    expect(now['older'], greaterThan(start - 1000));
    expect(now['newer'], now['older']! + 1);
    expect(
      (await database.query(
        'library',
        where: 'id = ?',
        whereArgs: ['kept'],
      )).single['file_mod_time'],
      start,
    );

    await store.upsertBatchExcludingHistory([
      {...nativeLibraryTrack('older'), 'fileModTime': start + 5},
      nativeLibraryTrack('last', timestamp: 0),
    ], sourceId: 'source');
    final then = await added();
    expect(then['older'], now['older']);
    expect(then['last'], greaterThanOrEqualTo(start - 1));
    now = await added();
    expect(now.keys, unorderedEquals([...then.keys]));
    expect(await tempTables(), isEmpty);
  });

  test(
    'a first scan stored in steps still puts the newest file first',
    () async {
      final rows = [
        nativeLibraryTrack('newest', timestamp: 3000),
        nativeLibraryTrack('oldest', timestamp: 1000),
        nativeLibraryTrack('middle', timestamp: 2000),
      ];
      for (final row in rows) {
        await store.upsertBatchExcludingHistory([row], sourceId: 'source');
        await Future<void>.delayed(const Duration(milliseconds: 5));
      }
      await store.replaceSourceStream(
        'source',
        Stream.fromIterable(rows),
        firstScan: true,
      );
      expect(
        [
          for (final row in await database.query(
            'library',
            where: 'source_id = ?',
            whereArgs: ['source'],
            orderBy: 'sort_added DESC',
          ))
            row['id'],
        ],
        ['newest', 'middle', 'oldest'],
      );
    },
  );

  test('source replacement swaps one source and excludes History', () async {
    final result = await store.replaceSourceStream(
      'source',
      Stream.fromIterable([
        {...nativeLibraryTrack('kept'), 'trackName': 'Renamed'},
        nativeLibraryTrack('new'),
        nativeLibraryTrack('download', path: '/music/downloaded.flac'),
      ]),
      batchSize: 2,
    );

    expect(result, (inserted: 2, skipped: 1));
    expect(await ids(), [
      'elsewhere@other:Track elsewhere',
      'kept@source:Renamed',
      'new@source:Track new',
    ]);
    expect(await keyOwners(), ['elsewhere', 'kept', 'new']);
    expect(await tempTables(), isEmpty);
  });

  test('a NAS scan excludes only the format saved in Downloads', () async {
    const album = 'network://nas/Album';
    await addNativeLibraryDownload(database, '$album/Song.flac');
    final result = await store.replaceSourceStream(
      'source',
      Stream.fromIterable([
        nativeLibraryTrack('flac', path: '$album/Song.flac'),
        nativeLibraryTrack('m4a', path: '$album/Song.m4a'),
        nativeLibraryTrack('other-m4a', path: '$album/Other.M4A'),
      ]),
    );
    expect(result, (inserted: 2, skipped: 1));
    expect(await ids(), [
      'elsewhere@other:Track elsewhere',
      'm4a@source:Track m4a',
      'other-m4a@source:Track other-m4a',
    ]);
  });

  test('Windows scan aliases appear once and match downloaded files', () async {
    await addNativeLibraryDownload(database, r'C:\Music\downloaded.flac');
    final result = await store.upsertBatchExcludingHistory([
      nativeLibraryTrack('win-a', path: r'\\?\C:\Music\song.flac'),
      nativeLibraryTrack('win-b', path: r'C:\Music\song.flac'),
      nativeLibraryTrack('win-download', path: r'\\?\C:\Music\downloaded.flac'),
    ], sourceId: 'source');
    expect(result, (upserted: 2, skipped: 1));
    final visible = await database.rawQuery(
      "SELECT id FROM library_visible WHERE id LIKE 'win-%' ORDER BY id",
    );
    expect(visible.map((row) => row['id']), ['win-a']);
    expect(
      await database.query('library', where: 'id = ?', whereArgs: ['win-b']),
      hasLength(1),
    );
  });

  const documents = 'content://com.android.externalstorage.documents';
  const song = 'primary%3AMusic%2FAlbum%2F777.mp3';
  const aliases = [
    '$documents/tree/primary%3AMusic/document/$song',
    '$documents/tree/primary%3AMusic%2FAlbum/document/$song',
    '$documents/document/$song',
    '/storage/emulated/0/Music/Album/777.mp3',
  ];

  Future<void> addAliases() async {
    for (final (i, path) in aliases.indexed) {
      await addNativeLibraryTrack(database, {
        ...nativeLibraryTrack('alias-$i', path: path),
        'trackName': '777',
      }, source: i.isEven ? 'source' : 'other');
    }
  }

  Future<List<String>> visible() async => [
    for (final row in await database.rawQuery(
      "SELECT id FROM library_visible WHERE id LIKE 'alias-%' ORDER BY id",
    ))
      row['id'] as String,
  ];

  test(
    'Songs shows one file across four paths and keeps playlist IDs',
    () async {
      await addAliases();
      final library = LibraryDatabase.withDatabase(
        database,
        historyAttached: true,
      );
      expect(await visible(), ['alias-0']);
      final ids = [for (var i = 0; i < aliases.length; i++) 'alias-$i'];
      expect((await library.getByIds(ids)).map((row) => row['id']), ids);
      expect((await library.getById('alias-3'))?['filePath'], aliases.last);
      await database.execute(
        "UPDATE library_sources SET enabled = 0 WHERE id = 'source'",
      );
      expect(await visible(), ['alias-1']);
      expect(await library.getById('alias-0'), isNull);
      expect(await library.getPhysicalFileIdsByPath(aliases), {
        for (final path in aliases) path: 'alias-1',
      });
      await database.execute(
        "UPDATE library_sources SET available = 0 WHERE id = 'other'",
      );
      expect(await visible(), isEmpty);
      expect(await library.getByIds(ids), isEmpty);
      expect(
        (await library.getPhysicalFileIdsByPath(aliases)).keys,
        unorderedEquals(aliases),
      );
      await database.execute(
        "UPDATE library_sources SET enabled = 1 WHERE id = 'source'",
      );
      expect(await visible(), ['alias-0']);
    },
  );

  test('opening an existing Library repairs visibility without a scan', () async {
    await addAliases();
    await database.execute('DROP VIEW library_visible');
    await database.execute('DROP VIEW library_active');
    await database.execute('DROP INDEX idx_library_physical_file');
    await database.execute('''
      CREATE VIEW library_visible AS SELECT l.* FROM library l
      WHERE NOT EXISTS (
        SELECT 1 FROM library_path_keys own
        CROSS JOIN library_path_keys other ON other.path_key = own.path_key
        WHERE own.item_id = l.id AND own.path_key GLOB 'windows-file:*'
          AND other.item_id < own.item_id
      )
    ''');
    await database.execute(
      "DELETE FROM library_path_keys WHERE path_key GLOB 'android-file:*'",
    );
    await database.execute('''
      WITH RECURSIVE files(n) AS (
        SELECT 1 UNION ALL SELECT n + 1 FROM files WHERE n < 260
      )
      INSERT INTO library (id, source_id, file_path, track_name, artist_name,
                           album_name, scanned_at)
      SELECT printf('old-%03d', n), 'source', '/sdcard/Music/' || n || '.flac',
        'Track', 'Artist', 'Album', '2026-01-01' FROM files
    ''');
    await database.execute('''
      CREATE TRIGGER fail_second_page BEFORE INSERT ON library_path_keys
      WHEN NEW.item_id = 'old-259'
      BEGIN SELECT RAISE(ABORT, 'interrupted repair'); END
    ''');
    await expectLater(LibrarySchema.onOpen(database), throwsStateError);
    expect(
      await database.rawQuery(
        "SELECT 1 FROM library_path_keys WHERE path_key GLOB 'android-file:*'",
      ),
      isEmpty,
    );
    expect(await visible(), hasLength(4));
    await database.execute('DROP TRIGGER fail_second_page');
    await LibrarySchema.onOpen(database);
    expect(await visible(), ['alias-0']);
    expect(
      await database.rawQuery(
        "SELECT 1 FROM library_path_keys WHERE path_key GLOB 'android-file:*'",
      ),
      hasLength(264),
    );
    await LibrarySchema.onOpen(database);
    expect(await visible(), ['alias-0']);
  });

  test(
    'separate copies, formats and virtual tracks remain independent',
    () async {
      await addAliases();
      final paths = [
        '/storage/emulated/0/Music/Other/777.mp3',
        '/storage/emulated/0/Music/Album/777.flac',
        '/storage/ABCD-1234/Music/Album/777.mp3',
        'content://other.documents/document/$song',
        'content://other.documents/document/$song#track1',
        'content://other.documents/document/$song#track2',
        'content://other.documents/document/primary%3AMusic%2Falbum%2F777.mp3',
        '/storage/emulated/0/Music/Album/777.MP3',
        '/storage/emulated/0/Music/Album/%3777.mp3',
      ];
      await store.upsertBatchExcludingHistory([
        for (final (i, path) in paths.indexed)
          {...nativeLibraryTrack('alias-b$i', path: path), 'trackName': '777'},
      ], sourceId: 'source');
      expect(await visible(), [
        'alias-0',
        for (var i = 0; i < paths.length; i++) 'alias-b$i',
      ]);
      expect(
        await sqlite.findPhysicalFileRowIds(database, 'library', [
          aliases.first,
        ]),
        unorderedEquals(['alias-0', 'alias-1', 'alias-2', 'alias-3']),
      );
      expect(
        await sqlite.findPhysicalFileRowIds(database, 'library', [paths[3]]),
        ['alias-b3'],
      );
    },
  );
}
