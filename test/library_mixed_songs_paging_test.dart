import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite/sqflite.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart'
    show databaseFactoryFfiNoIsolate, sqfliteFfiInit;
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/models/library_source.dart';
import 'package:mornye/models/settings.dart';
import 'package:mornye/providers/download_queue_provider.dart';
import 'package:mornye/providers/folder_playlists_provider.dart';
import 'package:mornye/providers/library_song_reads.dart';
import 'package:mornye/providers/library_source_provider.dart';
import 'package:mornye/providers/local_library_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/screens/queue_tab.dart';
import 'package:mornye/services/history_database.dart';
import 'package:mornye/services/library_database.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/utils/desktop_platform.dart';

import 'support/fixed_settings.dart';
import 'support/library_widget.dart';

const _total = 2413;
const _downloads = 1315;
const _folder = '/storage/emulated/0/Music';

String _title(int i) => 'Song ${i.toString().padLeft(4, '0')}';
DateTime _date(int i) => DateTime.utc(2020).subtract(Duration(minutes: i));

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    final temp = await Directory.systemTemp.createTemp('library-mixed-');
    final previousFactory = databaseFactoryOrNull;
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfiNoIsolate;
    const paths = MethodChannel('plugins.flutter.io/path_provider');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(paths, (_) async => temp.path);
    debugDesktopPlatformOverride = false;
    addTearDown(() async {
      await LibraryDatabase.instance.close();
      await HistoryDatabase.instance.close();
      messenger.setMockMethodCallHandler(paths, null);
      databaseFactory = previousFactory;
      debugDesktopPlatformOverride = null;
      await temp.delete(recursive: true);
    });
    final library = LibraryDatabase.instance;
    await library.upsertSource(
      const LocalLibrarySource(
        id: 'music',
        path: _folder,
        displayName: 'Music',
      ),
    );
    await HistoryDatabase.instance.upsertBatch([
      for (var i = 0; i < _downloads; i++)
        DownloadHistoryItem(
          id: 'd-$i',
          trackName: _title(i),
          artistName: 'Artist',
          albumName: 'Album ${i ~/ 12}',
          filePath:
              'content://com.android.externalstorage.documents/tree/primary%3AMusic/document/primary%3AMusic%2F$i.flac',
          service: 'example-provider',
          downloadedAt: _date(i),
        ).toJson(),
    ]);
    final scan = await library.upsertBatchExcludingHistory([
      for (var i = 0; i < _total; i++)
        LocalLibraryItem(
          id: 's-$i',
          trackName: _title(i),
          artistName: 'Artist',
          albumName: 'Album ${i ~/ 12}',
          filePath: '$_folder/$i.flac',
          scannedAt: _date(i),
        ).toJson(),
    ], sourceId: 'music');
    expect(scan, (upserted: _total - _downloads, skipped: _downloads));
  });

  test(
    'the thousand-row song reader includes the final partial page',
    () async {
      final songs = await readLibrarySongs(includeLocal: true);
      expect(
        songs.map((song) => song.trackName),
        List.generate(_total, _title),
      );
    },
  );

  for (final view in ['list', 'grid']) {
    testWidgets('Material Songs reaches the last of $_total files in $view', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final sources = await tester.runAsync(
        LibraryDatabase.instance.getSources,
      );
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            settingsProvider.overrideWith(
              () => FixedSettingsNotifier(
                AppSettings(
                  localLibraryEnabled: true,
                  defaultLibraryView: 'all',
                  historyFilterMode: 'all',
                  historySortMode: view == 'grid' ? 'latest' : 'a-z',
                  historyViewMode: view,
                  listeningStatisticsEnabled: false,
                ),
              ),
            ),
            downloadHistoryProvider.overrideWithBuild(
              (ref, notifier) => DownloadHistoryState(totalCount: _downloads),
            ),
            folderPlaylistsProvider.overrideWith((ref) async => const []),
            ...librarySources(
              local: LocalLibraryState(
                totalCount: _total - _downloads,
                sources: sources!,
              ),
            ),
            downloadQueueLookupProvider.overrideWithValue(
              DownloadQueueLookup.fromItems(const []),
            ),
          ],
          child: MaterialApp(
            theme: AppTheme.light(),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: const Scaffold(body: QueueTab()),
          ),
        ),
      );
      Future<void> settle() async {
        for (var frame = 0; frame < 10; frame++) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 2)),
          );
          await tester.pump(const Duration(milliseconds: 50));
        }
      }

      await settle();
      // Latest starts with the new scan. The downloads predate it.
      final newestFirst = view == 'grid';
      expect(find.text(_title(newestFirst ? _downloads : 0)), findsWidgets);
      if (view == 'list') {
        final container = ProviderScope.containerOf(
          tester.element(find.byType(QueueTab)),
          listen: false,
        );
        final source = container.read(librarySourceProvider.notifier);
        source.choose(LibrarySource.local);
        await settle();
        expect(find.text(_title(_downloads)), findsWidgets);
        expect(find.text(_title(0)), findsNothing);
        source.choose(null);
        await settle();
        expect(find.text(_title(0)), findsWidgets);
      }
      final inner = tester
          .state<NestedScrollViewState>(find.byType(NestedScrollView))
          .innerController;
      final last = find.text(_title((newestFirst ? _downloads : _total) - 1));
      for (var scroll = 0; scroll < 15 && last.evaluate().isEmpty; scroll++) {
        final end = inner.position.maxScrollExtent;
        inner.jumpTo(end);
        await settle();
      }
      expect(last, findsWidgets);
      expect(tester.takeException(), isNull);
    });
  }
}
