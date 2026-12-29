import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/services/library_database.dart';

import 'support/library_native_fixture.dart';
import 'support/sqlite_process_database.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late SqliteProcessDatabase db;
  late LibraryDatabase library;

  setUp(() async {
    db = await SqliteProcessDatabase.open();
    await createNativeLibraryFixture(db);
    library = LibraryDatabase.withDatabase(db, historyAttached: true);
  });
  tearDown(() => db.close());

  test(
    'saving tags keeps the indexed file and refreshes its lookups',
    () async {
      await addNativeLibraryTrack(db, {
        ...nativeLibraryTrack('song'),
        'addedAt': 1200,
        'coverPath': '/music/cover.jpg',
        'isrc': 'OLD',
        'composer': 'Old composer',
      });
      // A stale list item lacks the current folder and technical metadata.
      final edited = LocalLibraryItem(
        id: 'song',
        trackName: 'Revised',
        artistName: 'Band',
        albumName: 'Record',
        filePath: '/music/song.flac',
        scannedAt: DateTime.utc(2026, 12),
        genre: 'Folk',
        releaseDate: '2003',
        isrc: 'NEW',
      );
      Future<List<Map<String, Object?>>> file() => db.rawQuery('''
      SELECT rowid, source_id, file_path, scanned_at, file_mod_time, sort_added,
        cover_path, explicit, has_lyrics, has_replaygain, bit_depth, sample_rate,
        audio_metadata_scan_version FROM library
    ''');
      final before = await file();
      final keys = await db.query('library_path_keys');
      final old = await library.getLookupIndex();
      expect(old.isrcs, {'OLD'});
      expect(await library.updateFileTags(edited), isTrue);
      expect(await file(), before);
      expect(await db.query('library_path_keys'), keys);
      final index = await library.getLookupIndex();
      expect(index.isrcs, {'NEW'});
      expect(index.matchKeys, {'revised|band'});
      final row = (await db.query('library')).single;
      expect(row['composer'], isNull);
      expect(row['album_key'], edited.albumKey);
      expect(row['search_text'], contains('revised'));
      expect(row['sort_genre'], 'folk');
      expect(row['sort_release'], '2003');
    },
  );

  test('a late save cannot replace a moved or removed file', () async {
    final original = LocalLibraryItem.fromJson(nativeLibraryTrack('song'));
    await addNativeLibraryTrack(
      db,
      nativeLibraryTrack('song', path: '/new.flac'),
    );
    await addNativeLibraryTrack(
      db,
      nativeLibraryTrack('replacement', path: original.filePath),
    );
    final before = await nativeLibraryDigest(db);
    expect(await library.updateFileTags(original), isFalse);
    expect(await nativeLibraryDigest(db), before);
    await db.delete('library');
    expect(await library.updateFileTags(original), isFalse);
    expect(await db.query('library'), isEmpty);
  });

  test('scanning the original folder restores a misplaced song once', () async {
    final song = nativeLibraryTrack('song');
    await addNativeLibraryTrack(db, {
      ...song,
      'addedAt': 1200,
    }, source: LibraryDatabase.legacySourceId);
    await db.update(
      'library_sources',
      {'available': 0},
      where: 'id = ?',
      whereArgs: [LibraryDatabase.legacySourceId],
    );
    expect(await library.getCount(), 0);

    await library.upsertBatchExcludingHistory([
      {...song, 'trackName': 'Restored', 'fileModTime': 1790000000000},
    ], sourceId: 'source');
    final row = (await library.getPage(limit: 2)).single;
    expect(row['trackName'], 'Restored');
    expect(row['sourceId'], 'source');
    expect(row['addedAt'], 1200);
    expect(await db.query('library'), hasLength(1));
  });

  test('a network edit keeps its folder and requests a file recheck', () async {
    final song = {
      ...nativeLibraryTrack('remote', path: 'network://store/song.flac'),
      'networkFileVersion': 'before',
      'addedAt': 1200,
    };
    await addNativeLibraryTrack(db, song, source: 'other');
    await library.updateFileTags(
      LocalLibraryItem.fromJson(song),
      explicit: false,
      hasLyrics: false,
      coverPath: '/cache/new.jpg',
    );
    final row = (await db.query('library')).single;
    expect(row['source_id'], 'other');
    expect(row['network_file_version'], isNull);
    expect(row['sort_added'], 1200);
    expect(row['cover_path'], '/cache/new.jpg');
    expect(row['explicit'], 0);
    expect(row['has_lyrics'], 0);
  });
}
