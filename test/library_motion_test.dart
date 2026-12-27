import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/models/download_item.dart';
import 'package:mornye/models/settings.dart';
import 'package:mornye/models/track.dart';
import 'package:mornye/providers/download_queue_provider.dart';
import 'package:mornye/providers/folder_playlists_provider.dart';
import 'package:mornye/providers/library_collections_provider.dart';
import 'package:mornye/providers/library_counts_provider.dart';
import 'package:mornye/providers/local_library_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/screens/queue_tab.dart';
import 'package:mornye/services/history_database.dart';
import 'package:mornye/services/library_database.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/widgets/app_loading_indicator.dart';
import 'package:mornye/widgets/genre_card.dart';
import 'package:mornye/widgets/motion/step_swap.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite/sqflite.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart'
    show databaseFactoryFfi, sqfliteFfiInit;

import 'support/app_icon_finder.dart';

class _Settings extends SettingsNotifier {
  _Settings(this.page);

  final String page;

  @override
  AppSettings build() => AppSettings(
    defaultLibraryView: 'last',
    historyFilterMode: page,
    historyViewMode: 'grid',
    localLibraryEnabled: true,
    listeningStatisticsEnabled: false,
  );

  @override
  void setHistoryFilterMode(String mode) =>
      state = state.copyWith(historyFilterMode: mode);

  @override
  void setHistoryViewMode(String mode) =>
      state = state.copyWith(historyViewMode: mode);
}

class _History extends DownloadHistoryNotifier {
  @override
  DownloadHistoryState build() => DownloadHistoryState();
}

final _downloads = NotifierProvider<_Downloads, List<DownloadItem>>(
  _Downloads.new,
);

class _Downloads extends Notifier<List<DownloadItem>> {
  @override
  List<DownloadItem> build() => const [];

  void put(List<DownloadItem> items) => state = items;
}

DownloadItem _download(DownloadStatus status) => DownloadItem(
  id: 'download',
  track: const Track(
    id: 'coming',
    name: 'Coming song',
    artistName: 'Artist',
    albumName: 'Album',
    duration: 200,
  ),
  service: 'example-provider',
  status: status,
  createdAt: DateTime(2026, 6),
);

/// The Library over a real database, whose reads take real time.
void main() {
  const songs = 6;
  late Directory root;
  late ProviderContainer container;
  final shown = ValueNotifier(false);

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    shown.value = false;
    root = await Directory.systemTemp.createTemp('library-motion-');
    final previous = databaseFactoryOrNull;
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    const paths = MethodChannel('plugins.flutter.io/path_provider');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(paths, (_) async => root.path);
    addTearDown(() async {
      await LibraryDatabase.instance.close();
      await HistoryDatabase.instance.close();
      messenger.setMockMethodCallHandler(paths, null);
      databaseFactory = previous;
      await root.delete(recursive: true);
    });
  });

  /// Real and fake time go on together.
  Future<void> live(WidgetTester tester, [int frames = 1]) async {
    for (var i = 0; i < frames; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
      await tester.pump(const Duration(milliseconds: 16));
    }
  }

  /// [section] opens that page of the Mornye Library. With [lateCount] the
  /// songs are read before their count.
  Future<void> open(
    WidgetTester tester, {
    String page = 'all',
    String? section,
    bool lateCount = false,
  }) async {
    tester.view.physicalSize = const Size(412, 915);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.runAsync(() async {
      final recorder = ui.PictureRecorder();
      Canvas(recorder).drawPaint(Paint()..color = const Color(0xFF3060C0));
      final picture = await recorder.endRecording().toImage(16, 16);
      final cover = await picture.toByteData(format: ui.ImageByteFormat.png);
      picture.dispose();
      final file = File('${root.path}/cover.png')
        ..writeAsBytesSync(cover!.buffer.asUint8List());
      for (var i = 0; i < songs; i++) {
        File('${root.path}/song-$i.flac').writeAsBytesSync([1]);
      }
      await LibraryDatabase.instance.upsertSource(
        LocalLibrarySource(id: 'a', path: root.path, displayName: 'Music'),
      );
      await LibraryDatabase.instance.upsertBatchExcludingHistory([
        for (var i = 0; i < songs; i++)
          LocalLibraryItem(
            id: 'local-$i',
            filePath: '${root.path}/song-$i.flac',
            trackName: 'Song $i',
            artistName: 'Artist ${i ~/ 2}',
            albumName: 'Album ${i ~/ 2}',
            albumArtist: 'Artist ${i ~/ 2}',
            genre: 'Genre $i',
            coverPath: file.path,
            scannedAt: DateTime(2026, 6, 20 - i),
            duration: 180,
          ).toJson(),
      ], sourceId: 'a');
    });
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          settingsProvider.overrideWith(() => _Settings(page)),
          downloadHistoryProvider.overrideWith(_History.new),
          localLibraryProvider.overrideWithBuild(
            (ref, notifier) => LocalLibraryState(
              totalCount: songs,
              loadedIndexVersion: 1,
              sources: [
                LocalLibrarySource(
                  id: 'a',
                  path: root.path,
                  displayName: 'Music',
                ),
              ],
            ),
          ),
          libraryCollectionsProvider.overrideWithBuild(
            (ref, notifier) => LibraryCollectionsState(
              isLoaded: true,
              playlists: [
                if (section != null)
                  UserPlaylistCollection(
                    id: 'playlist',
                    name: 'Playlist',
                    createdAt: DateTime(2026),
                    updatedAt: DateTime(2026),
                    tracks: const [],
                  ),
              ],
            ),
          ),
          downloadQueueProvider.overrideWithBuild(
            (ref, notifier) => DownloadQueueState(items: ref.watch(_downloads)),
          ),
          downloadQueueLookupProvider.overrideWith(
            (ref) => DownloadQueueLookup.fromItems(ref.watch(_downloads)),
          ),
          if (lateCount)
            libraryCountsProvider.overrideWith((ref, request) async {
              await Future<void>.delayed(const Duration(milliseconds: 120));
              return const QueueLibraryCounts(
                allTrackCount: songs,
                albumCount: 3,
                singleTrackCount: 0,
              );
            }),
        ],
        child: MaterialApp(
          theme: section == null
              ? AppTheme.dark()
              : MornyeTheme.build(Brightness.dark),
          localizationsDelegates: appLocalizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: ValueListenableBuilder(
              valueListenable: shown,
              builder: (context, on, _) {
                container = ProviderScope.containerOf(context);
                return on
                    ? QueueTab(librarySection: section)
                    : const SizedBox.expand();
              },
            ),
          ),
        ),
      ),
    );
    await live(tester, 4);
    shown.value = true;
  }

  Future<void> close(WidgetTester tester) async {
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 2));
  }

  /// How strongly the fades over [finder] let it show.
  double strength(WidgetTester tester, Finder finder) {
    var value = 1.0;
    tester.element(finder.first).visitAncestorElements((element) {
      final widget = element.widget;
      if (widget is FadeTransition) value *= widget.opacity.value;
      if (widget is SliverFadeTransition) value *= widget.opacity.value;
      return true;
    });
    return value;
  }

  /// Runs up to a second and returns what [finder] showed frame by frame.
  Future<List<double>> strengths(
    WidgetTester tester,
    Finder finder, {
    int frames = 60,
  }) async => [
    for (var i = 0; i < frames; i++)
      await () async {
        await live(tester);
        return finder.evaluate().isEmpty ? 0.0 : strength(tester, finder);
      }(),
  ];

  /// How many frames show it neither gone nor whole.
  int between(List<double> values) =>
      values.where((value) => value > .02 && value < .98).length;

  final cells = find.byWidgetPredicate(
    (widget) => widget.runtimeType.toString() == '_CoverCell',
  );

  testWidgets('the first visit fades the songs in with no loading mark', (
    tester,
  ) async {
    await open(tester);
    final marks = <double>[];
    final songs = <double>[];
    final covers = <double>[];
    final cover = find.descendant(
      of: cells,
      matching: find.byWidgetPredicate((w) => w is RawImage && w.image != null),
    );
    for (var i = 0; i < 90; i++) {
      await live(tester);
      final mark = find.byType(AppLoadingIndicator);
      marks.add(mark.evaluate().isEmpty ? 0 : strength(tester, mark));
      songs.add(cells.evaluate().isEmpty ? 0 : strength(tester, cells));
      covers.add(cover.evaluate().isEmpty ? 0 : strength(tester, cover));
    }
    expect(marks, everyElement(lessThan(.02)));
    expect(songs.last, 1);
    expect(between(songs), greaterThan(3));
    expect(covers.last, 1);
    // The covers have a fade of their own once they are decoded.
    expect(between(covers), greaterThan(3));
    await close(tester);
  });

  testWidgets('shuffle waits for no count, which fades in beside the title', (
    tester,
  ) async {
    await open(tester);
    await tester.pump();
    final l10n = AppLocalizations.of(tester.element(find.byType(QueueTab)));
    final count = find.text(l10n.queueTrackCount(songs));
    expect(findAppIcon(Icons.shuffle), findsOneWidget);
    expect(count, findsNothing);
    var fading = 0;
    for (var i = 0; i < 60; i++) {
      await live(tester);
      if (count.evaluate().isEmpty) continue;
      final swap = find.ancestor(of: count, matching: find.byType(StepSwap));
      final box = tester.renderObject(swap.first);
      RenderObject? found;
      void visit(RenderObject object) {
        if (StepSwap.debugMotionOf(object) != null) found ??= object;
        object.visitChildren(visit);
      }

      visit(box);
      if (found != null) fading++;
    }
    expect(count, findsOneWidget);
    expect(fading, greaterThan(3));
    await close(tester);
  });

  testWidgets('parts built ahead read nothing and never tick', (tester) async {
    final asked = <String>[];
    // A database is asked for its place before it is read.
    const paths = MethodChannel('plugins.flutter.io/path_provider');
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(paths, (
      call,
    ) async {
      asked.add(call.method);
      return root.path;
    });
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          settingsProvider.overrideWith(() => _Settings('all')),
          downloadHistoryProvider.overrideWithBuild(
            (ref, notifier) => DownloadHistoryState(totalCount: 3),
          ),
          localLibraryProvider.overrideWithBuild(
            (ref, notifier) => LocalLibraryState(totalCount: 3),
          ),
          libraryCollectionsProvider.overrideWithBuild(
            (ref, notifier) => LibraryCollectionsState(isLoaded: true),
          ),
          downloadQueueProvider.overrideWithBuild(
            (ref, notifier) => const DownloadQueueState(),
          ),
          libraryCountsProvider.overrideWith((ref, request) {
            asked.add('counts');
            return const QueueLibraryCounts(
              allTrackCount: 3,
              albumCount: 3,
              singleTrackCount: 0,
            );
          }),
          folderPlaylistsProvider.overrideWith((ref) {
            asked.add('folders');
            return const [];
          }),
        ],
        key: const ValueKey('ahead'),
        child: MaterialApp(
          theme: AppTheme.dark(),
          localizationsDelegates: appLocalizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: const Scaffold(body: QueueTab(ahead: QueueTab.aheadParts)),
        ),
      ),
    );
    await live(tester, 20);
    expect(findAppIcon(Icons.shuffle), findsOneWidget);
    expect(find.byType(PageView), findsNothing);
    expect(asked, isEmpty);
    expect(tester.binding.transientCallbackCount, 0);
    await close(tester);
  });

  testWidgets('a pressed pill leaves the covers under it as they are', (
    tester,
  ) async {
    await open(tester);
    await live(tester, 60);
    final cell = cells.evaluate().first;
    final built = cell.widget;
    var kept = 0;
    final l10n = AppLocalizations.of(tester.element(find.byType(QueueTab)));
    await tester.tap(find.text(l10n.historyFilterAlbums));
    for (var i = 0; i < 60; i++) {
      await live(tester);
      if (!cell.mounted) break;
      expect(cell.widget, same(built));
      kept++;
    }
    expect(kept, greaterThan(2));
    expect(find.text('Album 0'), findsOneWidget);
    await close(tester);
  });

  testWidgets('the covers fade in when the list turns into a grid', (
    tester,
  ) async {
    await open(tester);
    await live(tester, 60);
    final settings = container.read(settingsProvider.notifier);
    settings.setHistoryViewMode('list');
    final rows = await strengths(tester, find.text('Song 2'), frames: 40);
    expect(rows.last, 1);
    expect(between(rows), greaterThan(3));
    settings.setHistoryViewMode('grid');
    final grid = await strengths(tester, cells, frames: 40);
    expect(grid.last, 1);
    expect(between(grid), greaterThan(3));
    await close(tester);
  });

  testWidgets('a page swiped in for the first time never looks empty', (
    tester,
  ) async {
    await open(tester);
    await live(tester, 60);
    final empty = find.byWidgetPredicate(
      (widget) => widget.runtimeType.toString() == 'EmptyState',
    );
    final finger = await tester.startGesture(const Offset(350, 500));
    for (var i = 0; i < 12; i++) {
      await finger.moveBy(const Offset(-28, 0));
      await live(tester);
      expect(empty, findsNothing);
    }
    await finger.up();
    for (var i = 0; i < 60; i++) {
      await live(tester);
      expect(empty, findsNothing);
    }
    expect(find.text('Album 0'), findsOneWidget);
    await close(tester);
  });

  for (final lateCount in [false, true]) {
    testWidgets('playlists over the Mornye songs come in where they stay '
        '(late count: $lateCount)', (tester) async {
      await open(tester, section: 'all', lateCount: lateCount);
      final list = find.text('Playlist');
      final tops = <double>{};
      final shown = <double>[];
      for (var i = 0; i < 90; i++) {
        await live(tester);
        if (list.evaluate().isEmpty) continue;
        tops.add(tester.getTopLeft(list).dy);
        shown.add(strength(tester, list));
      }
      expect(tops, hasLength(1));
      expect(between(shown), greaterThan(3));
      expect(shown.last, 1);
      await close(tester);
    });
  }

  testWidgets('picking songs in Mornye slides the list, never jumps it', (
    tester,
  ) async {
    await open(tester, section: 'all');
    await live(tester, 60);
    final list = find.text('Playlist');
    final rest = tester.getTopLeft(list).dy;
    await tester.longPress(find.text('Song 1'));
    final tops = <double>{rest};
    for (var i = 0; i < 60; i++) {
      await live(tester);
      tops.add(tester.getTopLeft(list).dy);
    }
    expect(tops.last, lessThan(rest - 40));
    expect(tops.length, greaterThan(6));
    await close(tester);
  });

  testWidgets('artists fade in when their page is read', (tester) async {
    await open(tester, page: 'artists');
    final names = await strengths(tester, find.text('Artist 2'), frames: 90);
    expect(names.last, 1);
    expect(between(names), greaterThan(3));
    await close(tester);
  });

  testWidgets('a genre card eases into the colour of its cover', (
    tester,
  ) async {
    await open(tester, page: 'genres');
    final box = find.descendant(
      of: find.byType(GenreCard),
      matching: find.byWidgetPredicate((w) => w is Material && w.color != null),
    );
    final colors = <Color?>{};
    for (var i = 0; i < 90; i++) {
      await live(tester);
      if (box.evaluate().isEmpty) continue;
      colors.add(tester.widget<Material>(box.first).color);
    }
    expect(colors.length, greaterThan(4));
    await close(tester);
  });

  testWidgets('the downloads heading opens and folds, and a finished cover '
      'loses its veil slowly', (tester) async {
    await open(tester);
    await live(tester, 60);
    final queue = container.read(_downloads.notifier);
    double top() => tester.getTopLeft(find.text('Song 0')).dy;

    /// How far the songs move in the largest single frame, and altogether.
    Future<(double, double)> moves() async {
      final start = top();
      var last = start;
      var largest = 0.0;
      for (var i = 0; i < 50; i++) {
        await live(tester);
        final now = top();
        if ((now - last).abs() > largest) largest = (now - last).abs();
        last = now;
      }
      return (largest, (last - start).abs());
    }

    queue.put([_download(DownloadStatus.failed)]);
    await tester.pump();
    final (opening, opened) = await moves();
    expect(opened, greaterThan(20));
    expect(opening, lessThan(opened * .6));

    queue.put([_download(DownloadStatus.finalizing)]);
    await live(tester, 40);
    final veil = find.byWidgetPredicate(
      (widget) => widget.runtimeType.toString() == '_DownloadCoverScrim',
    );
    final dark = find.descendant(
      of: veil,
      matching: find.byType(TweenAnimationBuilder<double>),
    );
    expect(dark, findsOneWidget);
    queue.put([_download(DownloadStatus.completed)]);
    await tester.pump();
    final leaving = tester.widget<TweenAnimationBuilder<double>>(dark.first);
    expect((leaving.tween.begin, leaving.tween.end), (1, 0));

    queue.put(const []);
    await tester.pump();
    final (closing, closed) = await moves();
    expect(closed, greaterThan(20));
    expect(closing, lessThan(closed * .6));
    await close(tester);
  });
}
