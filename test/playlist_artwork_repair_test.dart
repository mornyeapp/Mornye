import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/models/track.dart';
import 'package:mornye/providers/download_history_provider.dart';
import 'package:mornye/providers/library_collections_provider.dart';
import 'package:mornye/services/artwork_repair.dart';
import 'package:mornye/services/history_database.dart';
import 'package:mornye/services/history_schema.dart';
import 'package:mornye/services/library_collections_database.dart';
import 'package:mornye/services/playlist_sources.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

String _id(int i) => i.toString().padLeft(22, '0');
String _cover(int i) => 'https://images.example.test/album/$i.jpg';

DownloadHistoryItem _download(int i, {String? cover}) => DownloadHistoryItem(
  id: 'download-$i',
  spotifyId: _id(i),
  trackName: 'Song $i',
  albumName: 'Album $i',
  artistName: 'Artist',
  filePath: '/music/$i.flac',
  coverUrl: cover,
  service: 'catalog',
  downloadedAt: DateTime.utc(2026),
);

Track _track(int i) => Track(
  id: _id(i),
  name: 'Song $i',
  albumName: 'Album $i',
  artistName: 'Artist',
  duration: 0,
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();
  late Database playlists;
  late Database history;
  late ProviderContainer container;
  late LibraryCollectionsNotifier collections;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    playlists = await LibraryCollectionsDatabase.openWithFactory(
      databaseFactoryFfi,
      inMemoryDatabasePath,
    );
    history = await databaseFactoryFfi.openDatabase(inMemoryDatabasePath);
    await HistorySchema.create(history, HistoryDatabase.schemaVersion);
    HistoryDatabase.debugReplaceDatabaseForTest(history);
    final database = LibraryCollectionsDatabase.withDatabase(playlists);
    container = ProviderContainer(
      overrides: [
        libraryCollectionsProvider.overrideWith(
          () => LibraryCollectionsNotifier(database: database),
        ),
      ],
    );
    collections = container.read(libraryCollectionsProvider.notifier);
  });

  tearDown(() async {
    container.dispose();
    HistoryDatabase.debugReplaceDatabaseForTest(null);
    await playlists.close();
    await history.close();
  });

  Future<List<Map<String, Object?>>> rows(String id) => playlists.query(
    'playlist_tracks',
    columns: ['rowid', 'track_key', 'track_json', 'added_at'],
    where: 'playlist_id = ?',
    whereArgs: [id],
    orderBy: 'added_at, rowid',
  );

  test(
    '410 CSV covers survive import and repair of legacy playlists and history',
    () async {
      final csv = [
        'Track URI,Track Name,Album Name,Artist Name(s),Album Image URL',
        for (var i = 0; i < 410; i++)
          'spotify:track:${_id(i)},Song $i,Album $i,Artist,"${_cover(i)}"',
      ].join('\r\n');
      final parsed = await parsePlaylistImportFile(
        Uint8List.fromList(utf8.encode(csv)),
        'playlist.csv',
      );
      final tracks = [for (final entry in parsed) entry.track];
      final expected = List.generate(410, _cover);
      expect(tracks.map((track) => track.coverUrl), expected);
      final fresh = await collections.createPlaylist('Fresh');
      await collections.addTracksToPlaylist(
        fresh,
        tracks,
        preserveOccurrences: true,
      );
      final legacy = await collections.createPlaylist('Legacy');
      await collections.addTracksToPlaylist(
        legacy,
        List.generate(410, _track),
        preserveOccurrences: true,
      );
      final before = await rows(legacy);
      await HistoryDatabase.instance.upsertBatch([
        for (var i = 0; i < 434; i++)
          _download(i, cover: i < 102 ? null : _cover(999)).toJson(),
      ]);
      final notifier = container.read(downloadHistoryProvider.notifier);
      await notifier.reloadFromStorage();
      expect(await notifier.repairMissingArtwork(tracks), (
        downloads: 102,
        entries: 410,
      ));
      expect(await notifier.repairMissingArtwork(tracks), (
        downloads: 0,
        entries: 0,
      ));
      final after = await rows(legacy);
      for (final field in ['rowid', 'track_key', 'added_at']) {
        expect(after.map((row) => row[field]), before.map((row) => row[field]));
      }
      for (final saved in [after, await rows(fresh)]) {
        expect(
          saved.map(
            (row) =>
                (jsonDecode(row['track_json'] as String) as Map)['coverUrl'],
          ),
          expected,
        );
      }
      final downloads = await history.query('history');
      expect(downloads, hasLength(434));
      for (final row in downloads) {
        final index = int.parse(row['spotify_id'] as String);
        expect(row['cover_url'], index < 102 ? _cover(index) : _cover(999));
        expect(row['file_path'], '/music/$index.flac');
      }
    },
  );

  test(
    'native completion keeps the queued identity after a catalog change',
    () async {
      final id = await collections.createPlaylist('Queued');
      final original = _track(1).copyWith(source: 'original-catalog');
      await collections.addTracksToPlaylist(id, [original]);
      final notifier = container.read(downloadHistoryProvider.notifier);
      await notifier.reloadFromStorage();
      await notifier.adoptNativeHistoryItem(
        _download(2, cover: _cover(1)).copyWith(albumName: original.albumName),
        requestedTrack: original,
      );
      final playlist = container
          .read(libraryCollectionsProvider)
          .playlistById(id)!;
      expect(playlist.tracks.single.track.coverUrl, _cover(1));
      expect(playlist.tracks.single.track.id, original.id);
    },
  );

  test(
    'a download fills repeated rows, preserving custom covers and other albums',
    () async {
      final id = await collections.createPlaylist('Test');
      final track = _track(1);
      await collections.addTracksToPlaylist(id, [
        track,
        track.copyWith(coverUrl: _cover(8)),
        track,
        track.copyWith(albumName: 'Another release'),
        _track(2),
      ], preserveOccurrences: true);
      final notifier = container.read(downloadHistoryProvider.notifier);
      await notifier.reloadFromStorage();
      await notifier.addToHistory(_download(1, cover: _cover(1)));
      final playlist = container
          .read(libraryCollectionsProvider)
          .playlistById(id)!;
      expect(playlist.tracks.map((e) => e.track.coverUrl), [
        _cover(1),
        _cover(8),
        _cover(1),
        null,
        null,
      ]);
      await collections.reloadFromDatabase();
      await collections.ensurePlaylistLoaded(id);
      expect(
        container
            .read(libraryCollectionsProvider)
            .playlistById(id)!
            .tracks
            .map((e) => e.track.coverUrl),
        [_cover(1), _cover(8), _cover(1), null, null],
      );
    },
  );

  test(
    'repair uses embedded art only for missing covers and respects concurrent edits',
    () async {
      await HistoryDatabase.instance.upsertBatch([
        _download(1).toJson(),
        _download(2).toJson(),
        _download(3, cover: _cover(3)).toJson(),
      ]);
      final result = await repairDownloadArtwork(
        HistoryDatabase.instance,
        extract: (path) async {
          if (path == '/music/2.flac') {
            await history.update(
              'history',
              {'cover_url': _cover(2)},
              where: 'id = ?',
              whereArgs: ['download-2'],
            );
          }
          expect(path, isNot('/music/3.flac'));
          return '/covers/embedded.jpg';
        },
      );
      expect(result.downloads, 1);
      expect(result.artwork.lookup(_id(2), null, 'Album 2'), isNull);
      final rows = await history.query('history', orderBy: 'id');
      expect(rows.map((row) => row['cover_url']), [
        '/covers/embedded.jpg',
        _cover(2),
        _cover(3),
      ]);
    },
  );
}
