import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/models/download_history.dart';
import 'package:mornye/models/settings.dart';
import 'package:mornye/providers/folder_playlists_provider.dart';
import 'package:mornye/providers/local_library_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/services/folder_playlists.dart';
import 'package:mornye/services/history_database.dart';
import 'package:mornye/services/library_database.dart';
import 'package:sqflite/sqflite.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart'
    show databaseFactoryFfi, sqfliteFfiInit;

import 'support/fixed_settings.dart';

class _Library extends LocalLibraryNotifier {
  _Library(this.sources);

  final List<LocalLibrarySource> sources;

  @override
  LocalLibraryState build() => LocalLibraryState(sources: sources);

  void show(List<LocalLibrarySource> next) =>
      state = state.copyWith(sources: next);
}

void main() {
  test('only a changed or scanned folder is walked again', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    final folder = await Directory.systemTemp.createTemp('folder-playlists-');
    addTearDown(() => folder.delete(recursive: true));
    await File('${folder.path}/one.m3u').writeAsString('');
    LocalLibrarySource source({DateTime? scanned}) => LocalLibrarySource(
      id: 'disk',
      path: folder.path,
      displayName: 'Disk',
      lastScannedAt: scanned,
    );
    final container = ProviderContainer(
      overrides: [
        settingsProvider.overrideWith(
          () => FixedSettingsNotifier(
            const AppSettings(localLibraryEnabled: true),
          ),
        ),
        localLibraryProvider.overrideWith(() => _Library([source()])),
      ],
    );
    addTearDown(container.dispose);
    Future<List<String>> found() async => [
      for (final file in await container.read(folderPlaylistsProvider.future))
        file.relativePath,
    ]..sort();
    container.listen(folderPlaylistsProvider, (_, _) {});
    expect(await found(), ['one.m3u']);

    await File('${folder.path}/two.m3u').writeAsString('');
    final library = container.read(localLibraryProvider.notifier) as _Library;
    library.show([source()]);
    expect(await found(), ['one.m3u']);
    library.show([source(scanned: DateTime(2026))]);
    expect(await found(), ['one.m3u', 'two.m3u']);
  });

  test(
    'opaque Android documents play in file order including an excluded download',
    () async {
      final messenger =
          TestWidgetsFlutterBinding.ensureInitialized().defaultBinaryMessenger;
      const bridge = MethodChannel('com.zarz.mornye/backend');
      const paths = MethodChannel('plugins.flutter.io/path_provider');
      final dir = await Directory.systemTemp.createTemp('folder-playlist-db-');
      sqfliteFfiInit();
      final previous = databaseFactoryOrNull;
      databaseFactory = databaseFactoryFfi;
      messenger.setMockMethodCallHandler(paths, (_) async => dir.path);
      const root = 'content://example.test/tree/7';
      const song = '$root/document/31';
      const download = '$root/document/79';
      const source = LocalLibrarySource(
        id: 'phone',
        path: root,
        displayName: 'Phone',
      );
      var content = 'two.m4a\none.flac\ntwo.m4a\ngone.mp3';
      messenger.setMockMethodCallHandler(bridge, (call) async {
        if (call.method == 'readSafText') return content;
        if (call.method == 'listSafFolder') {
          expect(call.arguments, {'folder_uri': '$root/document/7'});
          return [
            {'name': 'set.m3u8', 'folder': false, 'uri': '$root/document/12'},
            {'name': 'one.flac', 'folder': false, 'uri': song},
            {'name': 'two.m4a', 'folder': false, 'uri': download},
          ];
        }
        return null;
      });
      final library = LibraryDatabase.instance;
      final history = HistoryDatabase.instance;
      addTearDown(() async {
        await library.close();
        await history.close();
        messenger.setMockMethodCallHandler(paths, null);
        messenger.setMockMethodCallHandler(bridge, null);
        databaseFactory = previous;
        await dir.delete(recursive: true);
      });
      await library.upsertSource(source);
      await history.upsert(
        DownloadHistoryItem(
          id: 'download',
          trackName: 'Two',
          artistName: 'Band',
          albumName: 'Demo',
          filePath: download,
          service: 'Local',
          downloadedAt: DateTime.utc(2026),
        ).toJson(),
      );
      await library.upsertBatchExcludingHistory([
        LocalLibraryItem(
          id: 'song',
          sourceId: source.id,
          trackName: 'One',
          artistName: 'Band',
          albumName: 'Demo',
          filePath: song,
          scannedAt: DateTime.utc(2026),
        ).toJson(),
      ], sourceId: source.id);
      final playlist = (await discoverFolderPlaylists([source])).single;
      final result = await readFolderPlaylist(playlist);
      expect(result.tracks.map((track) => track.filePath), [
        download,
        song,
        download,
      ]);
      expect(result.missing, 1);
      content = 'one.flac';
      expect(
        (await readFolderPlaylist(playlist)).tracks.single.trackName,
        'One',
      );
    },
  );
  test(
    'relative paths stay anchored, foreign paths use the longest unique suffix',
    () {
      final matches = resolveFolderPlaylist(
        '\uFEFF#EXTM3U\r\n../A/Song.m4a\n../B/Song.m4a\n../A/Song.m4a\n'
            'C:\\Export\\B\\Song.m4a\nfile:///mnt/A/Space%20song.flac\n'
            '../A/Space%20song.flac\n/moved/Song.m4a\n../../Song.m4a\n'
            'https://example.test/A/Song.m4a\nMissing.ogg',
        'Lists/test.m3u8',
        {'a': 'A/Song.m4a', 'b': 'B/Song.m4a', 'c': 'A/Space song.flac'},
      );
      expect(matches.ids, ['a', 'b', 'a', 'b', 'c', 'c']);
      expect(matches.missing, 3);
      expect(matches.ambiguous, 1);
      expect(
        resolveFolderPlaylist(
          '#EXTM3U\n#EXT-X-TARGETDURATION:8\nSong.m4a',
          'stream.m3u8',
          {'a': 'Song.m4a'},
        ).ids,
        isEmpty,
      );
    },
  );

  test(
    'rescanning a folder follows added, edited and removed playlists',
    () async {
      final root = await Directory.systemTemp.createTemp('folder-playlist-');
      addTearDown(() => root.delete(recursive: true));
      final source = LocalLibrarySource(
        id: 'music',
        path: root.path,
        displayName: 'Music',
      );
      final album = await Directory('${root.path}/Album').create();
      final song = await File('${album.path}/song.m4a').create();
      final file = await File(
        '${root.path}/My Mix.M3U8',
      ).writeAsString('Album/song.m4a');
      final catalog = await discoverFolderPlaylists([source]);
      expect(catalog.single.name, 'My Mix');
      expect(catalog.single.filePaths[song.path], 'Album/song.m4a');
      await file.writeAsString('Album/song.m4a\nAlbum/song.m4a');
      final updated = (await discoverFolderPlaylists([source])).single;
      expect(
        resolveFolderPlaylist(
          await file.readAsString(),
          updated.relativePath,
          updated.filePaths,
        ).ids,
        [song.path, song.path],
      );
      await file.delete();
      expect(await discoverFolderPlaylists([source]), isEmpty);
    },
  );
}
