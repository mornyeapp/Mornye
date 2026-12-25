import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/models/library_artist_grouping.dart';
import 'package:mornye/models/settings.dart';
import 'package:sqflite/sqflite.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart'
    show databaseFactoryFfi, sqfliteFfiInit;
import 'package:mornye/providers/library_artist_songs_provider.dart';
import 'package:mornye/providers/library_song_reads.dart';
import 'package:mornye/services/history_database.dart';
import 'package:mornye/services/library_database.dart';
import 'package:mornye/services/library_queue_store.dart';
import 'package:mornye/services/library_row_mapper.dart';
import 'package:mornye/services/library_search.dart';
import 'package:mornye/services/sqlite_helpers.dart' as sqlite;
import 'package:mornye/utils/library_artist_name.dart';

Map<String, dynamic> _download(
  String id,
  String artist, {
  String? albumArtist,
}) => {
  'id': id,
  'trackName': 'Song $id',
  'artistName': artist,
  'albumArtist': albumArtist,
  'albumName': 'Album $id',
  'filePath': '/downloads/$id.flac',
  'service': 'example-provider',
  'downloadedAt': DateTime.utc(2026, 11, 1).toIso8601String(),
};

Future<void> _addScanned(
  Database db,
  String id,
  String artist, {
  String? albumArtist,
  String source = 'legacy',
}) async {
  final filePath = '/music/$id.flac';
  await db.insert(
    'library',
    LibraryRowMapper.encode(
      LocalLibraryItem(
        id: id,
        sourceId: source,
        trackName: 'Song $id',
        artistName: artist,
        albumArtist: albumArtist,
        albumName: 'Album $id',
        filePath: filePath,
        scannedAt: DateTime.utc(2026, 11, 1),
      ).toJson(),
    ),
  );
  final batch = db.batch();
  sqlite.putPathKeysInBatch(batch, 'library_path_keys', id, filePath);
  await batch.commit(noResult: true);
}

/// Counts the reads that list every album artist.
class _CountingDatabase implements Database {
  _CountingDatabase(this._inner);

  final Database _inner;
  int artistLists = 0;
  int ownerReads = 0;

  @override
  Future<List<Map<String, Object?>>> rawQuery(
    String sql, [
    List<Object?>? arguments,
  ]) {
    if (sql.contains('GROUP BY artist_key')) artistLists++;
    if (sql.contains('AS owner')) ownerReads++;
    return _inner.rawQuery(sql, arguments);
  }

  @override
  Batch batch() => _inner.batch();

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// Songs of one artist's own albums, songs that credit the artist beside
/// others, a name that only contains the artist's name, another artist, and
/// a scanned song in a disabled folder.
Future<void> _seed() async {
  final library = await LibraryDatabase.instance.database;
  await library.insert('library_sources', {
    'id': 'disabled',
    'path': '/Volumes/disabled',
    'display_name': 'disabled',
    'available': 1,
    'enabled': 0,
  });
  await HistoryDatabase.instance.upsertBatch([
    _download('d1', 'Ana'),
    _download('d2', 'Ana feat. Ben', albumArtist: 'Ana'),
    _download('d3', 'Cleo & Ana', albumArtist: 'Various Artists'),
    _download('d4', 'Anabel'),
    _download('d5', 'Ben'),
  ]);
  await _addScanned(library, 'l1', 'ANA');
  await _addScanned(library, 'l2', 'Dan', albumArtist: 'Ana');
  await _addScanned(library, 'l3', 'Ana', source: 'disabled');
}

/// The songs the artist's Songs view shows, found as its provider finds
/// them.
Future<Set<String>> _songIds(String artist, {bool includeLocal = true}) async {
  final key = libraryArtistKey(artist);
  final songs = await readLibrarySongs(
    includeLocal: includeLocal,
    creditedArtist: artist,
  );
  return {
    for (final song in songs)
      if (libraryItemCreditsArtist(song, key)) song.id,
  };
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const paths = MethodChannel('plugins.flutter.io/path_provider');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  late Directory root;

  setUp(() async {
    root = await Directory.systemTemp.createTemp('library-artist-songs-');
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
    await _seed();
  });

  test('artist grouping defaults to album and persists across reloads', () {
    final old = AppSettings.fromJson({});
    expect(old.libraryArtistGrouping, LibraryArtistGrouping.album);
    for (final grouping in LibraryArtistGrouping.values) {
      final saved = old.copyWith(libraryArtistGrouping: grouping).toJson();
      expect(AppSettings.fromJson(saved).libraryArtistGrouping, grouping);
    }
  });

  test(
    'compilations stay together and switching credits needs no rescan',
    () async {
      const owner = 'Various Artists';
      await HistoryDatabase.instance.upsertBatch([
        for (final name in ['Dean Martin', 'Frank Sinatra', 'Mariah Carey'])
          _download(name, name, albumArtist: owner)
            ..['albumName'] = 'Best Christmas Hits',
        _download('collab', 'Duo', albumArtist: 'A & B'),
      ]);
      final library = LibraryDatabase.instance;
      Future<Map<String, int>> counts(LibraryArtistGrouping grouping) async {
        final rows = await library.getQueueArtistPage(
          QueueLibraryDbQuery(artistGrouping: grouping),
        );
        return {
          for (final row in rows)
            row['artist_key'] as String: row['track_count'] as int,
        };
      }

      final albums = await counts(LibraryArtistGrouping.album);
      expect(albums['various artists'], 4);
      expect(albums['a'], 1);
      expect(albums['b'], 1);
      expect(albums, isNot(contains('a & b')));
      expect(albums['ana'], 4);
      expect(albums, isNot(contains('dean martin')));
      expect(albums, isNot(contains('dan')));
      final tracks = await counts(LibraryArtistGrouping.track);
      expect(tracks['dean martin'], 1);
      expect(tracks['dan'], 1);
      expect(tracks, isNot(contains('various artists')));
      final all = await counts(LibraryArtistGrouping.all);
      expect(all['various artists'], 4);
      expect(all['dean martin'], 1);
      expect(all['a'], 1);
      expect(await counts(LibraryArtistGrouping.album), albums);

      for (final grouping in LibraryArtistGrouping.values) {
        final isAlbum = grouping == LibraryArtistGrouping.album;
        final rows = await library.getQueueAlbumPage(
          QueueLibraryDbQuery(
            artistGrouping: grouping,
            albumArtist: isAlbum ? owner : 'Dean Martin',
            includeSingleTrackAlbums: true,
            combineAlbumSources: true,
          ),
        );
        expect(rows, hasLength(isAlbum ? 2 : 1));
        expect(
          rows.singleWhere(
            (row) => row['album_name'] == 'Best Christmas Hits',
          )['track_count'],
          3,
        );
      }
    },
  );

  test('a shared album is under each of its artists, never under a joined '
      'name', () async {
    await HistoryDatabase.instance.upsertBatch([
      _download('solo', 'Eve Stone'),
      // One album credited to two, and singles without an album artist.
      _download('joint', 'Eve Stone', albumArtist: 'Eve Stone, Max Reed'),
      _download('single', 'eve stone, Jo-Lin'),
      _download('guest', 'Eve Stone feat. Guest', albumArtist: 'Eve Stone'),
      _download('duo', 'Simon & Garfunkel'),
    ]);
    final library = LibraryDatabase.instance;
    final rows = await library.getQueueArtistPage(
      const QueueLibraryDbQuery(artistGrouping: LibraryArtistGrouping.album),
    );
    final counts = {
      for (final row in rows) row['artist_name']: row['track_count'],
    };
    expect(counts['Eve Stone'], 4);
    expect(counts['Max Reed'], 1);
    expect(counts['Jo-Lin'], 1);
    expect(counts['Simon & Garfunkel'], 1);
    expect(counts, isNot(contains('Guest')));
    expect(counts.keys.where((name) => '$name'.contains(',')), isEmpty);

    Future<Set<Object?>> albumsOf(String artist) async => {
      for (final row in await library.getQueueAlbumPage(
        QueueLibraryDbQuery(
          artistGrouping: LibraryArtistGrouping.album,
          albumArtist: artist,
          includeSingleTrackAlbums: true,
          combineAlbumSources: true,
        ),
      ))
        row['album_name'],
    };
    expect(await albumsOf('Eve Stone'), {
      'Album solo',
      'Album joint',
      'Album single',
      'Album guest',
    });
    expect(await albumsOf('Max Reed'), {'Album joint'});
    expect(await albumsOf('Jo-Lin'), {'Album single'});
  });

  test('an artist has the songs of their albums and the songs that credit '
      'them, from downloads and scanned folders', () async {
    expect(await _songIds('Ana'), {
      'dl_d1',
      'dl_d2',
      'dl_d3',
      'local_l1',
      'local_l2',
    });
    expect(await _songIds('ana '), await _songIds('Ana'));
    expect(await _songIds('Ben'), {'dl_d2', 'dl_d5'});
    expect(await _songIds('Nobody'), isEmpty);
  });

  test(
    'search, browsing and the artist page count collaborations once',
    () async {
      const artist = 'Arijit Singh';
      final library = LibraryDatabase.instance;
      await HistoryDatabase.instance.upsertBatch([
        for (var i = 0; i < 5; i++) _download('solo$i', artist),
        _download('pair', '$artist, Sakina Khan'),
        _download('trio', 'A.R. Rahman, $artist, Shreya'),
        _download(
          'guest',
          'Rochak Kohli feat. $artist',
          albumArtist: 'Various Artists',
        ),
      ]);
      final db = await library.database;
      await _addScanned(
        db,
        'shared',
        '$artist, Asees Kaur',
        albumArtist: '$artist & Asees Kaur',
      );
      await _addScanned(db, 'hidden', artist, source: 'disabled');

      Future<List<LibrarySearchHit>> search(String query, {String? source}) =>
          library.searchLibrary(
            query: query,
            kind: LibrarySearchKind.artists,
            includeLocal: true,
            source: source,
          );

      final songs = await _songIds(artist);
      expect(songs, hasLength(9));
      final songHits = await library.searchLibrary(
        query: 'arijit singh',
        kind: LibrarySearchKind.songs,
        includeLocal: true,
      );
      expect(
        songHits.map(
          (hit) => '${hit.source == 'local' ? 'local' : 'dl'}_${hit.id}',
        ),
        unorderedEquals(songs),
      );
      final hit = (await search('arijit singh')).single;
      expect(hit.title, artist);
      expect(hit.trackCount, songs.length);
      final entry = (await library.getQueueArtistPage(
        const QueueLibraryDbQuery(searchQuery: artist),
      )).single;
      expect(entry['artist_key'], hit.id);
      expect(entry['track_count'], songs.length);
      expect((await search(artist, source: 'downloaded')).single.trackCount, 8);
      expect((await search(artist, source: 'local')).single.trackCount, 1);
      expect((await search('Sakina Khan')).single.trackCount, 1);
      expect((await search('Rochak Kohli')).single.trackCount, 1);
      expect((await search('Asees Kaur')).single.trackCount, 1);
      expect(await search('Arijit Khan'), isEmpty);
    },
  );

  test('a song by two artists is on both artist pages, and the artist list '
      'names each artist once', () async {
    final library = LibraryDatabase.instance;
    await HistoryDatabase.instance.upsertBatch([
      _download('pair', 'Eva & Finn'),
      _download('group', 'Simon & Garfunkel'),
    ]);
    final db = await library.database;
    await _addScanned(db, 'pair2', 'Finn, Eva', albumArtist: 'Finn; Eva');
    await _addScanned(db, 'eva', 'Eva');

    expect(await _songIds('Eva'), {'dl_pair', 'local_pair2', 'local_eva'});
    expect(await _songIds('Finn'), {'dl_pair', 'local_pair2'});
    expect(await _songIds('Simon & Garfunkel'), {'dl_group'});
    expect(await _songIds('Simon'), isEmpty);

    final artists = await library.getQueueArtistPage(
      const QueueLibraryDbQuery(limit: 500),
    );
    final keys = [for (final artist in artists) artist['artist_key']];
    expect(keys.toSet(), hasLength(keys.length));
    expect(keys, containsAll(['eva', 'finn', 'simon & garfunkel']));
    expect(keys, isNot(contains('eva & finn')));
    expect(keys, isNot(contains('finn; eva')));
    int count(String key) =>
        artists.singleWhere((a) => a['artist_key'] == key)['track_count']
            as int;
    expect(count('eva'), 3);
    expect(count('finn'), 2);
    expect(
      artists.singleWhere((a) => a['artist_key'] == 'finn')['artist_name'],
      'Finn',
    );

    final page = await library.getQueueArtistPage(
      const QueueLibraryDbQuery(searchQuery: 'FIN', limit: 1),
    );
    expect(page.single['artist_key'], 'finn');

    final albums = await library.getQueueAlbumPage(
      const QueueLibraryDbQuery(
        albumArtist: 'Finn',
        includeSingleTrackAlbums: true,
      ),
    );
    expect(
      albums.map((a) => a['album_name']),
      unorderedEquals(['Album pair', 'Album pair2']),
    );
    // The song tag stays as written.
    final song = (await readLibrarySongs(
      includeLocal: true,
      creditedArtist: 'Finn',
    )).singleWhere((song) => song.id == 'dl_pair');
    expect(song.artistName, 'Eva & Finn');
  });

  test(
    'a name that only contains the artist\'s name is not their song',
    () async {
      final found = await readLibrarySongs(
        includeLocal: true,
        creditedArtist: 'Ana',
      );
      // The database matches the artist tag as text.
      expect([for (final song in found) song.id], contains('dl_d4'));
      expect(await _songIds('Ana'), isNot(contains('dl_d4')));
    },
  );

  test(
    'a group and its guest each find the song under their full name',
    () async {
      await HistoryDatabase.instance.upsertBatch([
        _download(
          'band',
          'Above & Beyond, Zoë Johnston',
          albumArtist: 'Compilation',
        ),
      ]);
      final db = await LibraryDatabase.instance.database;
      await _addScanned(db, 'band', 'Above & Beyond');
      expect(await _songIds('Above & Beyond'), {'dl_band', 'local_band'});
      expect(await _songIds('Zoë Johnston'), {'dl_band'});
      expect(await _songIds('Above'), isEmpty);
      expect(await _songIds('Beyond'), isEmpty);
      final hits = await LibraryDatabase.instance.searchLibrary(
        query: 'beyond',
        kind: LibrarySearchKind.artists,
        includeLocal: true,
      );
      expect(hits.single.title, 'Above & Beyond');
      expect(hits.single.trackCount, 2);
    },
  );

  test('artist names are split once for each Library change', () async {
    final db = _CountingDatabase(
      await LibraryDatabase.instance.openWithHistory(),
    );
    final store = LibraryQueueStore(db, historyFts: false, localFts: false);
    await HistoryDatabase.instance.upsertBatch([
      _download('pair', 'Eva & Finn'),
    ]);
    final all = await store.artistPage(const QueueLibraryDbQuery(limit: 500));
    final keys = [for (final artist in all) artist['artist_key']];
    expect(keys, containsAll(['eva', 'finn']));
    final pages = [
      for (final offset in [0, 2, 4])
        ...await store.artistPage(
          QueueLibraryDbQuery(limit: 2, offset: offset),
        ),
    ];
    expect(pages, all.take(6));
    expect(
      (await store.artistPage(
        const QueueLibraryDbQuery(searchQuery: 'FIN'),
      )).single['artist_key'],
      'finn',
    );
    for (final read in [store.albumPage, store.counts, store.albumPage]) {
      await read(const QueueLibraryDbQuery(albumArtist: 'Finn'));
    }
    expect(db.artistLists, 1);
    expect(db.ownerReads, 1);

    // A write to either database makes the next read list it.
    await HistoryDatabase.instance.upsertBatch([
      _download('zed', 'Zed & Finn'),
    ]);
    final after = await store.artistPage(const QueueLibraryDbQuery(limit: 500));
    expect([for (final artist in after) artist['artist_key']], contains('zed'));
    final albums = await store.albumPage(
      const QueueLibraryDbQuery(
        albumArtist: 'Finn',
        includeSingleTrackAlbums: true,
      ),
    );
    expect(
      albums.rows.map((album) => album['album_name']),
      unorderedEquals(['Album pair', 'Album zed']),
    );
    expect(db.artistLists, 2);
    expect(db.ownerReads, 2);
  });

  test('scanned songs stay out while the scanned Library is off', () async {
    expect(await _songIds('Ana', includeLocal: false), {
      'dl_d1',
      'dl_d2',
      'dl_d3',
    });
  });

  for (final upgrade in [false, true]) {
    test(
      'artist variants share one entry in a ${upgrade ? 'migrated' : 'new'} library',
      () async {
        const name = 'Café Nova';
        const tagged = ' Cafe\u0301\u00a0  Nova ';
        const lookup = 'CAFE\u0301\t NOVA';
        final library = LibraryDatabase.instance;
        final history = HistoryDatabase.instance;
        final db = await library.database;
        await _addScanned(db, 'solo', tagged, albumArtist: '\u00a0');
        await _addScanned(db, 'guest', 'Sol feat. $tagged', albumArtist: 'Sol');
        await _addScanned(db, 'accentless', 'Cafe Nova');
        await _addScanned(db, 'punctuation', 'Café-Nova');
        await _addScanned(db, 'duo', 'Café Nova & Sol');
        await history.upsertBatch([
          _download('single', 'Guest', albumArtist: name),
        ]);

        if (upgrade) {
          final downloads = await history.database;
          // Emulate the keys produced by each previous writer, then reopen both
          // databases so their standard onUpgrade and FTS triggers run.
          await db.update(
            'library',
            {
              'artist_name_norm': tagged.trim().toLowerCase(),
              'album_artist_norm': '',
              'search_text': 'song solo cafe\u0301\u00a0  nova album solo',
            },
            where: 'id = ?',
            whereArgs: ['solo'],
          );
          await downloads.update(
            'history',
            {
              'album_artist': tagged,
              'sort_album_artist': tagged.trim().toLowerCase(),
              'search_text':
                  'song single guest album single cafe\u0301\u00a0  nova',
            },
            where: 'id = ?',
            whereArgs: ['single'],
          );
          await db.setVersion(22);
          await downloads.setVersion(18);
          await library.close();
          await history.close();
        }

        final artists = await library.getQueueArtistPage(
          const QueueLibraryDbQuery(),
        );
        final entry = artists.singleWhere(
          (a) => a['artist_key'] == 'café nova',
        );
        expect(entry['artist_name'], name);
        // Solo, album artist, guest and duo.
        expect(entry['track_count'], 4);
        expect(
          artists.map((a) => a['artist_key']),
          containsAll(['cafe nova', 'café-nova', 'sol']),
        );
        expect(
          artists.map((a) => a['artist_key']),
          isNot(contains('café nova & sol')),
        );
        final page = await library.getQueueArtistPage(
          const QueueLibraryDbQuery(searchQuery: lookup, limit: 1),
        );
        expect(page.single['artist_key'], 'café nova');

        final hits = await library.searchLibrary(
          query: lookup,
          kind: LibrarySearchKind.artists,
          includeLocal: true,
        );
        final found = hits.singleWhere((a) => a.id == 'café nova');
        expect(found.title, name);
        expect(found.trackCount, 4);
        final typoHits = await library.searchLibrary(
          query: 'Cafe\u0301  Nvoa',
          kind: LibrarySearchKind.artists,
          includeLocal: true,
          typosOnly: true,
        );
        expect(typoHits.singleWhere((a) => a.id == 'café nova').trackCount, 4);
        final albums = await library.getQueueAlbumPage(
          const QueueLibraryDbQuery(
            albumArtist: lookup,
            includeSingleTrackAlbums: true,
          ),
        );
        expect(
          albums.map((a) => a['album_name']),
          unorderedEquals(['Album single', 'Album solo', 'Album duo']),
        );
        expect(await _songIds(lookup), {
          'dl_single',
          'local_solo',
          'local_guest',
          'local_duo',
        });
        final original = (await (await library.database).query(
          'library',
          columns: ['artist_name', 'album_artist', 'album_key'],
          where: 'id = ?',
          whereArgs: ['solo'],
        )).single;
        expect(original, {
          'artist_name': tagged,
          'album_artist': '\u00a0',
          // A blank album artist uses the track credit in the album key.
          'album_key': 'album solo|cafe\u0301\u00a0  nova',
        });
      },
    );
  }
}
