import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/models/library_artist_grouping.dart';
import 'package:mornye/models/library_database_models.dart';
import 'package:mornye/models/library_source.dart';
import 'package:mornye/providers/library_counts_provider.dart';
import 'package:mornye/services/library_queue_store.dart';
import 'package:mornye/services/library_row_mapper.dart';
import 'package:mornye/services/library_schema.dart';
import 'package:mornye/services/library_search.dart';

import 'support/library_paging_fixture.dart';
import 'support/sqlite_process_database.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late SqliteProcessDatabase db;
  late LibraryQueueStore store;

  Future<void> addDownload(
    String id,
    String name,
    int number,
    String path, {
    String? albumArtist,
  }) => db.insert('history_db.history', {
    'id': id,
    'track_name': '$name Song $number',
    'artist_name': '$name Artist',
    'album_name': '$name Album',
    'album_artist': albumArtist ?? '$name Artist',
    'file_path': path,
    'downloaded_at': '2026-01-01',
    'service': 'example-provider',
    'album_key': '${name.toLowerCase()} album|${name.toLowerCase()} artist',
    'track_number': number,
    'total_tracks': 2,
    'disc_number': 1,
    'total_discs': 1,
    'release_date': '2026',
    'sort_track': '${name.toLowerCase()} song $number',
    'sort_artist': '${name.toLowerCase()} artist',
    'sort_album': '${name.toLowerCase()} album',
    'sort_album_artist': (albumArtist ?? '$name Artist').toLowerCase(),
    'sort_genre': '',
    'sort_release': '2026',
    'sort_added': 1,
    'search_text': '$name song $number $name artist $name album'.toLowerCase(),
  });

  Future<void> addScanned(
    String id,
    String name,
    int number, {
    required String folder,
    required String path,
    String? albumArtist,
  }) => db.insert(
    'library',
    LibraryRowMapper.encode(
      LocalLibraryItem(
        id: id,
        sourceId: folder,
        trackName: '$name Song $number',
        artistName: '$name Artist',
        albumName: '$name Album',
        albumArtist: albumArtist,
        filePath: path,
        scannedAt: DateTime.utc(2026),
        fileModTime: 1,
        trackNumber: number,
        totalTracks: 2,
        discNumber: 1,
        totalDiscs: 1,
        releaseDate: '2026',
      ).toJson(),
    ),
  );

  setUp(() async {
    db = await SqliteProcessDatabase.open();
    await LibrarySchema.create(db, LibrarySchema.version);
    await db.execute("ATTACH DATABASE ':memory:' AS history_db");
    final definition = RegExp(r'CREATE TABLE history\s*\([\s\S]*?\n\s*\)')
        .firstMatch(
          File('lib/services/history_schema.dart').readAsStringSync(),
        )!
        .group(0)!;
    await db.execute(
      definition.replaceFirst(
        'CREATE TABLE history',
        'CREATE TABLE history_db.history',
      ),
    );
    await db.execute(
      'CREATE TABLE history_db.history_path_keys (item_id TEXT, path_key TEXT)',
    );
    for (final (id, path, available) in [
      ('studio', '/music/studio', 1),
      ('shelf', 'network://shelf/music', 1),
      ('away', 'network://away/music', 0),
    ]) {
      await db.insert('library_sources', {
        'id': id,
        'path': path,
        'display_name': id,
        'available': available,
      });
    }
    for (final number in [1, 2]) {
      await addDownload('d$number', 'Down', number, '/downloads/d$number.flac');
      await addScanned(
        'h$number',
        'Home',
        number,
        folder: 'legacy',
        path: '/music/home/h$number.flac',
      );
      await addScanned(
        's$number',
        'Studio',
        number,
        folder: 'studio',
        path: '/music/studio/s$number.flac',
      );
      await addScanned(
        'n$number',
        'Shelf',
        number,
        folder: 'shelf',
        path: 'network://shelf/music/n$number.flac',
      );
    }
    // A download kept on a network folder, and a song of a folder that
    // cannot be reached, which the Library hides everywhere.
    await addDownload('d3', 'Far', 1, 'network://shelf/downloads/d3.flac');
    await addScanned(
      'a1',
      'Away',
      1,
      folder: 'away',
      path: 'network://away/music/a1.flac',
    );
    store = LibraryQueueStore(db, historyFts: false, localFts: false);
  });
  tearDown(() => db.close());

  QueueLibraryDbQuery query(
    String? source, {
    LibraryArtistGrouping? grouping,
  }) => QueueLibraryDbQuery(
    limit: 100,
    sortMode: 'a-z',
    artistGrouping: grouping,
    source: LibrarySource.kind(source),
    sourceId: LibrarySource.folderId(source),
  );

  Future<List<String>> songs(String? source) async => [
    for (final row in (await store.trackPage(query(source))).rows)
      '${(row['item'] as Map)['id']}',
  ]..sort();

  Future<List<String>> browse(String? source, {required bool artists}) async {
    final page = await readLibraryPagingFixture(store, (
      browse: (
        artists: artists,
        artist: null,
        search: '',
        sort: 'a-z',
        limit: 100,
        completeness: null,
        source: source,
      ),
      offset: 0,
      cursor: null,
      includeLocal: true,
    ));
    return [for (final entry in page.entries) entry.name]..sort();
  }

  Future<List<String>> search(
    String? source,
    LibrarySearchKind kind,
    String text, {
    bool includeLocal = true,
  }) async {
    final hits =
        await LibrarySearchStore(db, historyFts: false, localFts: false).search(
          query: text,
          kind: kind,
          includeLocal: includeLocal,
          source: LibrarySource.kind(source),
          sourceId: LibrarySource.folderId(source),
          limit: 100,
        );
    return [for (final hit in hits) hit.title]..sort();
  }

  final studio = LibrarySource.folder('studio');
  final shelf = LibrarySource.folder('shelf');

  test('a folder value names its folder and reads as scanned songs', () {
    expect(LibrarySource.folderId(studio), 'studio');
    expect(LibrarySource.kind(studio), LibrarySource.local);
    for (final source in [
      null,
      LibrarySource.onDevice,
      LibrarySource.downloaded,
      LibrarySource.local,
    ]) {
      expect(LibrarySource.folderId(source), isNull);
      expect(LibrarySource.kind(source), source);
    }
  });

  test('Songs follow the source', () async {
    expect(await songs(null), [
      'd1', 'd2', 'd3', 'h1', 'h2', 'n1', 'n2', 's1', 's2', //
    ]);
    expect(await songs(LibrarySource.onDevice), [
      'd1', 'd2', 'h1', 'h2', 's1', 's2', //
    ]);
    expect(await songs(LibrarySource.downloaded), ['d1', 'd2', 'd3']);
    expect(await songs(LibrarySource.local), [
      'h1', 'h2', 'n1', 'n2', 's1', 's2', //
    ]);
    expect(await songs(studio), ['s1', 's2']);
    expect(await songs(shelf), ['n1', 'n2']);
    expect(await songs(LibrarySource.folder('away')), isEmpty);
    expect(await songs(LibrarySource.folder('gone')), isEmpty);
  });

  test('the counts agree with the songs listed', () async {
    for (final source in [
      null,
      LibrarySource.onDevice,
      LibrarySource.downloaded,
      LibrarySource.local,
      studio,
      shelf,
    ]) {
      final counts = await store.counts(
        LibraryCountsRequest(
          searchQuery: '',
          filterSource: source,
          filterQuality: null,
          filterFormat: null,
          filterMetadata: null,
          localLibraryEnabled: true,
        ).toDbQuery(),
      );
      expect(
        counts.allTrackCount,
        (await songs(source)).length,
        reason: '$source',
      );
    }
    final folder = await store.counts(query(studio));
    expect(folder.albumCount, 1);
    expect(folder.singleTrackCount, 0);
  });

  test('Albums follow the source', () async {
    expect(await browse(null, artists: false), [
      'Down Album', 'Far Album', 'Home Album', 'Shelf Album', 'Studio Album', //
    ]);
    expect(await browse(LibrarySource.onDevice, artists: false), [
      'Down Album', 'Home Album', 'Studio Album', //
    ]);
    expect(await browse(LibrarySource.downloaded, artists: false), [
      'Down Album', 'Far Album', //
    ]);
    expect(await browse(LibrarySource.local, artists: false), [
      'Home Album', 'Shelf Album', 'Studio Album', //
    ]);
    expect(await browse(studio, artists: false), ['Studio Album']);
    expect(await browse(shelf, artists: false), ['Shelf Album']);
  });

  test('Artists follow the source', () async {
    expect(await browse(null, artists: true), [
      'Down Artist', 'Far Artist', 'Home Artist', 'Shelf Artist',
      'Studio Artist', //
    ]);
    expect(await browse(LibrarySource.onDevice, artists: true), [
      'Down Artist', 'Home Artist', 'Studio Artist', //
    ]);
    expect(await browse(LibrarySource.downloaded, artists: true), [
      'Down Artist', 'Far Artist', //
    ]);
    expect(await browse(LibrarySource.local, artists: true), [
      'Home Artist', 'Shelf Artist', 'Studio Artist', //
    ]);
    expect(await browse(studio, artists: true), ['Studio Artist']);
    expect(await browse(shelf, artists: true), ['Shelf Artist']);
    // A search inside a folder keeps to the folder.
    final found = await store.artistPage(
      QueueLibraryDbQuery(
        limit: 100,
        searchQuery: 'artist',
        source: LibrarySource.local,
        sourceId: 'studio',
      ),
    );
    expect([for (final row in found) row['artist_name']], ['Studio Artist']);
    // Scanned songs alone, while scanning is off: nothing to list.
    expect(
      await store.artistPage(
        const QueueLibraryDbQuery(
          source: LibrarySource.local,
          sourceId: 'studio',
          includeLocal: false,
        ),
      ),
      isEmpty,
    );
  });

  test('albums credited to several artists follow the source', () async {
    await addDownload(
      'd9',
      'Pair',
      1,
      '/downloads/d9.flac',
      albumArtist: 'Down Artist & Guest',
    );
    await addScanned(
      'g1',
      'Duo',
      1,
      folder: 'studio',
      path: '/music/studio/g1.flac',
      albumArtist: 'Studio Artist & Guest',
    );
    await addScanned(
      'g2',
      'Trio',
      1,
      folder: 'shelf',
      path: 'network://shelf/music/g2.flac',
      albumArtist: 'Guest; Shelf Artist',
    );

    // The default keeps the album credit intact. Switching to all credits
    // splits it without changing which sources are included.
    expect(await browse(studio, artists: true), [
      'Studio Artist', 'Studio Artist & Guest', //
    ]);
    Future<List<String>> allCredits(String? source) async {
      final rows = await store.artistPage(
        query(source, grouping: LibraryArtistGrouping.all),
      );
      return [for (final row in rows) row['artist_name'] as String]..sort();
    }

    expect(await allCredits(studio), [
      'Duo Artist', 'Guest', 'Studio Artist', //
    ]);
    expect(await allCredits(LibrarySource.downloaded), [
      'Down Artist', 'Far Artist', 'Guest', 'Pair Artist', //
    ]);
    expect(await allCredits(LibrarySource.onDevice), [
      'Down Artist', 'Duo Artist', 'Guest', 'Home Artist', 'Pair Artist',
      'Studio Artist', //
    ]);
    expect(await search(studio, LibrarySearchKind.artists, 'duo'), [
      'Duo Artist',
    ]);
    expect(await search(shelf, LibrarySearchKind.artists, 'duo'), isEmpty);

    QueueLibraryDbQuery guest(String? source, {bool songs = false}) =>
        QueueLibraryDbQuery(
          limit: 100,
          includeSingleTrackAlbums: true,
          albumArtist: songs ? null : 'Guest',
          creditedArtist: songs ? 'Guest' : null,
          source: LibrarySource.kind(source),
          sourceId: LibrarySource.folderId(source),
        );
    Future<List<String>> albums(String? source) async => [
      for (final row in (await store.albumPage(guest(source))).rows)
        '${row['album_name']}',
    ]..sort();
    Future<List<String>> credited(String? source) async => [
      for (final row in (await store.trackPage(
        guest(source, songs: true),
      )).rows)
        '${(row['item'] as Map)['id']}',
    ]..sort();

    for (final (source, albumNames, songIds) in [
      (null, ['Duo Album', 'Pair Album', 'Trio Album'], ['d9', 'g1', 'g2']),
      (LibrarySource.onDevice, ['Duo Album', 'Pair Album'], ['d9', 'g1']),
      (LibrarySource.downloaded, ['Pair Album'], ['d9']),
      (LibrarySource.local, ['Duo Album', 'Trio Album'], ['g1', 'g2']),
      (studio, ['Duo Album'], ['g1']),
      (shelf, ['Trio Album'], ['g2']),
    ]) {
      expect(await albums(source), albumNames, reason: '$source');
      expect(await credited(source), songIds, reason: '$source');
      expect(
        (await store.counts(guest(source))).allTrackCount,
        songIds.length,
        reason: '$source',
      );
    }
  });

  test('the Library search follows the source', () async {
    expect(await search(null, LibrarySearchKind.songs, 'song 1'), [
      'Down Song 1', 'Far Song 1', 'Home Song 1', 'Shelf Song 1',
      'Studio Song 1', //
    ]);
    expect(
      await search(LibrarySource.onDevice, LibrarySearchKind.songs, 'song 1'),
      ['Down Song 1', 'Home Song 1', 'Studio Song 1'],
    );
    expect(
      await search(LibrarySource.downloaded, LibrarySearchKind.songs, 'song 1'),
      ['Down Song 1', 'Far Song 1'],
    );
    expect(
      await search(LibrarySource.local, LibrarySearchKind.songs, 'song 1'),
      ['Home Song 1', 'Shelf Song 1', 'Studio Song 1'],
    );
    expect(await search(studio, LibrarySearchKind.songs, 'song'), [
      'Studio Song 1', 'Studio Song 2', //
    ]);
    expect(await search(shelf, LibrarySearchKind.albums, 'album'), [
      'Shelf Album',
    ]);
    expect(await search(studio, LibrarySearchKind.artists, 'artist'), [
      'Studio Artist',
    ]);
    expect(
      await search(LibrarySource.onDevice, LibrarySearchKind.albums, 'album'),
      ['Down Album', 'Home Album', 'Studio Album'],
    );
    // Scanned songs alone, while scanning is off: nothing to search.
    expect(
      await search(
        studio,
        LibrarySearchKind.songs,
        'song',
        includeLocal: false,
      ),
      isEmpty,
    );
  });
}
