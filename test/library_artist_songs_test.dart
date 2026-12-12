import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite/sqflite.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart'
    show databaseFactoryFfi, sqfliteFfiInit;
import 'package:mornye/providers/library_artist_songs_provider.dart';
import 'package:mornye/providers/library_song_reads.dart';
import 'package:mornye/services/history_database.dart';
import 'package:mornye/services/library_database.dart';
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
    },
  );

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
        expect(entry['track_count'], 2);
        expect(
          artists.map((a) => a['artist_key']),
          containsAll(['cafe nova', 'café-nova', 'café nova & sol']),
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
        expect(found.trackCount, 2);
        final typoHits = await library.searchLibrary(
          query: 'Cafe\u0301  Nvoa',
          kind: LibrarySearchKind.artists,
          includeLocal: true,
          typosOnly: true,
        );
        expect(typoHits.singleWhere((a) => a.id == 'café nova').trackCount, 2);
        final albums = await library.getQueueAlbumPage(
          const QueueLibraryDbQuery(
            albumArtist: lookup,
            includeSingleTrackAlbums: true,
          ),
        );
        expect(
          albums.map((a) => a['album_name']),
          unorderedEquals(['Album single', 'Album solo']),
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
