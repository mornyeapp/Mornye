import 'package:audio_service/audio_service.dart';
import 'package:cupertino_ui/cupertino_ui.dart' show CupertinoIcons;
import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_3_expressive/material_3_expressive.dart';
import 'package:mornye/controllers/queue_library_pager.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/models/download_item.dart';
import 'package:mornye/models/settings.dart';
import 'package:mornye/models/track.dart';
import 'package:mornye/providers/download_queue_provider.dart';
import 'package:mornye/providers/library_collections_provider.dart';
import 'package:mornye/providers/local_library_provider.dart';
import 'package:mornye/providers/music_player_provider.dart';
import 'package:mornye/providers/playback_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/screens/mornye_library_screen.dart';
import 'package:mornye/screens/queue_tab.dart';
import 'package:mornye/screens/track_metadata_screen.dart';
import 'package:mornye/services/history_database.dart';
import 'package:mornye/services/library_database.dart';
import 'package:mornye/services/playable_media.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/adaptive_layout.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/utils/page_choices.dart';
import 'package:mornye/widgets/app_choice_chip.dart';
import 'package:mornye/widgets/app_icon_button.dart';
import 'package:mornye/widgets/app_search_field.dart';
import 'package:mornye/widgets/desktop/compact_menu.dart' show CompactMenu;
import 'package:mornye/widgets/desktop/desktop_push_button.dart';
import 'package:mornye/widgets/desktop/desktop_selection.dart';
import 'package:mornye/widgets/desktop/desktop_table_columns.dart';
import 'package:mornye/widgets/desktop/sliver_wheel_zoom.dart';
import 'package:mornye/widgets/desktop/track_table.dart';
import 'package:mornye/widgets/library_track_selection_bar.dart';
import 'package:mornye/widgets/mornye_context_menu.dart';
import 'package:mornye/widgets/settings_form_choice.dart'
    show SettingsFormPopUp;
import 'package:mornye/widgets/song_row_tap.dart';
import 'package:mornye/widgets/track_card.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite/sqflite.dart';

import 'support/app_icon_finder.dart';
import 'support/tooltip_finder.dart';

class _Settings extends SettingsNotifier {
  _Settings(this.viewMode, {this.filterMode = 'all', this.songsTable = true});

  final String viewMode;
  final String filterMode;
  final bool songsTable;

  // The Rewind banner animates for as long as it is shown; keep it off so
  // the page settles.
  @override
  AppSettings build() => AppSettings(
    defaultLibraryView: filterMode,
    historyFilterMode: filterMode,
    historyViewMode: viewMode,
    listeningStatisticsEnabled: false,
    desktopSongsTable: songsTable,
  );
}

/// Two downloaded songs. With a queue item present and the database page
/// empty, the Library renders this in-memory snapshot.
class _History extends DownloadHistoryNotifier {
  @override
  DownloadHistoryState build() => DownloadHistoryState(
    items: [
      for (final (index, name) in ['Bravo', 'Alpha'].indexed)
        DownloadHistoryItem(
          id: 'song-$index',
          trackName: name,
          artistName: 'Artist',
          albumName: 'Album $index',
          filePath: '/music/$name.flac',
          service: 'example-provider',
          downloadedAt: DateTime(2026, 1, 10 + index),
        ),
    ],
    totalCount: 2,
  );
}

class _Local extends LocalLibraryNotifier {
  @override
  LocalLibraryState build() => LocalLibraryState();
}

class _Collections extends LibraryCollectionsNotifier {
  _Collections({this.withPlaylistTracks = false, this.lovedKeys = const {}});

  final bool withPlaylistTracks;
  final Set<String> lovedKeys;

  void replaceLovedKeys(Set<String> keys) {
    state = state.copyWith(lovedKeys: keys);
  }

  @override
  LibraryCollectionsState build() => LibraryCollectionsState(
    isLoaded: true,
    lovedKeys: lovedKeys,
    playlists: [
      if (withPlaylistTracks)
        UserPlaylistCollection(
          id: 'playlist',
          name: 'Playlist',
          createdAt: DateTime(2026),
          updatedAt: DateTime(2026),
          tracks: const [],
          tracksLoaded: false,
          trackKeys: {'example-provider:song-0', 'example-provider:song-1'},
        ),
    ],
  );
}

final class _PageObserver extends ProviderObserver {
  final requests = <QueueLibraryPageKey>[];

  @override
  void didAddProvider(ProviderObserverContext context, Object? value) {
    if (context.provider.argument case final QueueLibraryPageKey request) {
      requests.add(request);
    }
  }
}

class _Queue extends DownloadQueueNotifier {
  @override
  DownloadQueueState build() => DownloadQueueState();
}

class _Playback extends PlaybackController {
  final started = <String>[];
  List<PlayableMedia> _queue = [];
  int? _startIndex;

  @override
  Future<void> playMediaQueue(
    Iterable<PlayableMedia> queue, {
    required int startIndex,
    required String externalPath,
  }) async {
    started.add(externalPath);
    _queue = queue.toList();
    _startIndex = startIndex;
  }
}

class _Player extends MusicPlayerController {
  final toggles = <bool>[];

  @override
  Future<void> togglePlayPause(bool isPlaying) async {
    toggles.add(isPlaying);
  }
}

/// The Library's database page keeps a loading indicator spinning, so this
/// settles with bounded pumps.
Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 20; i++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
}

/// Opening the details reads the song's file first, which needs real time
/// between the frames.
Future<void> _settleDetails(WidgetTester tester) async {
  for (var i = 0; i < 20; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 50)),
    );
    await tester.pump(const Duration(milliseconds: 50));
  }
}

Future<void> _rightClick(WidgetTester tester, Finder finder) async {
  final gesture = await tester.startGesture(
    tester.getCenter(finder),
    kind: PointerDeviceKind.mouse,
    buttons: kSecondaryMouseButton,
  );
  await gesture.up();
  await _settle(tester);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    final previousFactory = databaseFactoryOrNull;
    databaseFactory = databaseFactorySqflitePlugin;
    addTearDown(() => databaseFactory = previousFactory);
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    const paths = MethodChannel('plugins.flutter.io/path_provider');
    messenger.setMockMethodCallHandler(paths, (_) async => '/test/documents');
    addTearDown(() => messenger.setMockMethodCallHandler(paths, null));
    // An empty database: every page query returns no rows.
    const sqlite = MethodChannel('com.tekartik.sqflite');
    final versions = <int, int>{};
    messenger.setMockMethodCallHandler(sqlite, (call) async {
      final args = (call.arguments as Map?) ?? {};
      if (call.method == 'openDatabase') {
        final id = versions.length + 1;
        versions[id] = (args['path'] as String).endsWith('history.db')
            ? HistoryDatabase.schemaVersion
            : LibraryDatabase.schemaVersion;
        return {'id': id};
      }
      final sql = args['sql'] as String? ?? '';
      if (call.method == 'execute' && sql.contains('CREATE VIRTUAL TABLE')) {
        throw PlatformException(code: 'sqlite_error', message: 'no fts5');
      }
      if (call.method != 'query') return null;
      if (sql.toLowerCase().contains('pragma user_version')) {
        return {
          'columns': ['user_version'],
          'rows': [
            [versions[args['id']]],
          ],
        };
      }
      return {'columns': <String>[], 'rows': <List<Object?>>[]};
    });
    addTearDown(() => messenger.setMockMethodCallHandler(sqlite, null));
  });
  // Clicks of one test must not complete a double click of the last one.
  setUp(DesktopDoubleClick.reset);
  tearDown(() => debugDesktopPlatformOverride = null);

  Future<void> pumpLibrary(
    WidgetTester tester, {
    required bool desktop,
    bool mornye = false,
    String viewMode = 'list',
    String filterMode = 'all',
    bool withPlaylistTracks = false,
    bool root = false,
    bool songsTable = true,
    PlaybackController? playback,
    MusicPlayerController? player,
    MediaItem? currentItem,
    bool playing = false,
    bool loading = false,
    bool? tapPlays,
    Set<String> lovedKeys = const {},
    _PageObserver? pageObserver,
    double interfaceSize = 1,
  }) async {
    debugDesktopPlatformOverride = desktop;
    tester.view.physicalSize = desktop
        ? const Size(1280, 900)
        : const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final queue = DownloadQueueLookup.fromItems([
      DownloadItem(
        id: 'completed',
        track: const Track(
          id: 'song',
          name: 'Song',
          artistName: 'Artist',
          albumName: 'Album',
          duration: 1000,
        ),
        service: 'example-provider',
        status: DownloadStatus.completed,
        createdAt: DateTime(2026),
      ),
    ]);
    await tester.pumpWidget(
      ProviderScope(
        observers: [?pageObserver],
        overrides: [
          settingsProvider.overrideWith(
            () => _Settings(
              viewMode,
              filterMode: filterMode,
              songsTable: songsTable,
            ),
          ),
          downloadHistoryProvider.overrideWith(_History.new),
          localLibraryProvider.overrideWith(_Local.new),
          libraryCollectionsProvider.overrideWith(
            () => _Collections(
              withPlaylistTracks: withPlaylistTracks,
              lovedKeys: lovedKeys,
            ),
          ),
          downloadQueueProvider.overrideWith(_Queue.new),
          downloadQueueLookupProvider.overrideWithValue(queue),
          if (playback != null) playbackProvider.overrideWith(() => playback),
          if (player != null)
            musicPlayerControllerProvider.overrideWith((ref) => player),
          currentMediaItemProvider.overrideWithBuild(
            (ref, notifier) => Stream.value(currentItem),
          ),
          playbackPlayingProvider.overrideWith((ref) => playing),
          playbackLoadingProvider.overrideWith((ref) => loading),
          // Without a choice these tests play songs with a tap on the row.
          librarySongTapPlaysProvider.overrideWithValue(tapPlays ?? true),
        ],
        child: MaterialApp(
          theme: mornye
              ? MornyeTheme.build(Brightness.light)
              : AppTheme.light(),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          builder: interfaceSize == 1
              ? null
              : (context, child) =>
                    AdaptiveUiScaler(userScale: interfaceSize, child: child!),
          // Mornye opens Songs as a section page from its Library root.
          home: Scaffold(
            body: QueueTab(librarySection: mornye && !root ? filterMode : null),
          ),
        ),
      ),
    );
    // The app's player bar keeps the current item loaded, which Mornye rows
    // do not watch themselves.
    ProviderScope.containerOf(
      tester.element(find.byType(QueueTab)),
    ).listen(currentMediaItemProvider, (_, _) {});
    await _settle(tester);
  }

  for (final size in [0.8, 1.3]) {
    testWidgets('a Songs divider follows the pointer at Interface size $size', (
      tester,
    ) async {
      addTearDown(() => desktopSongsListWidths.value = const {});
      await pumpLibrary(tester, desktop: true, interfaceSize: size);
      final edge = find.byKey(const ValueKey('resize-title'));
      final initial = tester.getCenter(edge);
      final drag = await tester.startGesture(
        initial,
        kind: PointerDeviceKind.mouse,
      );
      await drag.moveBy(const Offset(40, 0));
      await tester.pump();
      expect(tester.getCenter(edge).dx, closeTo(initial.dx + 40, 0.01));
      await drag.up();
      await _settle(tester);
    });
  }

  for (final mornye in [false, true]) {
    testWidgets('Songs widths survive a narrow pane (mornye: $mornye)', (
      tester,
    ) async {
      final widths = mornye ? desktopSongsWidths : desktopSongsListWidths;
      addTearDown(() => widths.value = const {});
      widths.value = {'title': 500, 'artist': 260};
      await pumpLibrary(tester, desktop: true, mornye: mornye);
      final edge = find.byKey(const ValueKey('resize-title'));
      final before = tester.getCenter(edge);
      tester.view.physicalSize = const Size(390, 900);
      await _settle(tester);
      expect(tester.takeException(), isNull);
      expect(tester.getCenter(edge).dx, lessThan(before.dx));
      tester.view.physicalSize = const Size(1280, 900);
      await _settle(tester);
      expect(tester.getCenter(edge), before);
      expect(widths.value, {'title': 500, 'artist': 260});
    });

    testWidgets('Songs divider resizes and restores (mornye: $mornye)', (
      tester,
    ) async {
      final widths = mornye ? desktopSongsWidths : desktopSongsListWidths;
      addTearDown(() => widths.value = const {});
      await pumpLibrary(tester, desktop: true, mornye: mornye);
      final edge = find.byKey(const ValueKey('resize-title'));
      final initial = tester.getCenter(edge);
      final album = tester.getTopLeft(find.text('Album 0')).dx;
      final drag = await tester.startGesture(
        initial,
        kind: PointerDeviceKind.mouse,
      );
      await drag.moveBy(const Offset(40, 0));
      await tester.pump();
      expect(tester.getCenter(edge).dx, closeTo(initial.dx + 40, 0.01));
      expect(
        tester.getTopLeft(find.text('Album 0')).dx,
        closeTo(album + 40, 0.01),
      );
      await drag.up();
      await _settle(tester);
      final prefs = await SharedPreferences.getInstance();
      expect(loadBootstrapSettings(prefs).historySortMode, 'latest');
      widths.value = const {};
      await tester.pump();
      expect(tester.getCenter(edge), initial);
      restoreDesktopSongsColumns(prefs);
      await tester.pump();
      expect(tester.getCenter(edge).dx, closeTo(initial.dx + 40, 0.01));

      // The divider handles a double click without sorting the title.
      for (var n = 0; n < 2; n++) {
        final click = await tester.startGesture(
          tester.getCenter(edge),
          kind: PointerDeviceKind.mouse,
        );
        await click.up();
        await tester.pump(const Duration(milliseconds: 80));
      }
      await _settle(tester);
      expect(tester.getCenter(edge).dx, lessThan(initial.dx));
      expect(loadBootstrapSettings(prefs).historySortMode, 'latest');
      expect(tester.takeException(), isNull);
    });

    testWidgets('desktop Songs list is the songs table (mornye: $mornye)', (
      tester,
    ) async {
      await pumpLibrary(tester, desktop: true, mornye: mornye);
      expect(find.byType(SliverTrackTable), findsOneWidget);
      expect(find.byType(TrackCard), findsNothing);
      expect(find.text('Alpha'), findsOneWidget);
      expect(find.text('Bravo'), findsOneWidget);
      // No month sections: the table sorts through its header instead.
      expect(find.text('January 2026'), findsNothing);
      final l10n = AppLocalizations.of(tester.element(find.byType(QueueTab)));
      await tester.tap(find.text(l10n.editMetadataFieldTitle));
      await _settle(tester);
      final preferences = await SharedPreferences.getInstance();
      expect(loadBootstrapSettings(preferences).historySortMode, 'a-z');
    });
  }

  // Material: Mornye's striped table marks a row on a click instead and has
  // no row buttons; see its own tests below.
  for (final mornye in const [false]) {
    testWidgets(
      'list play button starts the full queue without opening details '
      '(mornye: $mornye)',
      (tester) async {
        final playback = _Playback();
        await pumpLibrary(
          tester,
          desktop: true,
          mornye: mornye,
          playback: playback,
          tapPlays: false,
        );
        final l10n = AppLocalizations.of(tester.element(find.byType(QueueTab)));
        final button = findByTooltip(
          l10n.a11yPlayTrackByArtist('Alpha', 'Artist'),
        );
        expect(button.hitTestable(), findsOneWidget);
        expect(
          find.descendant(
            of: button,
            matching: findAppIcon(Icons.play_circle_outline_rounded),
          ),
          findsOneWidget,
        );

        await tester.tap(button);
        await _settle(tester);
        expect(playback.started, ['/music/Alpha.flac']);
        expect(playback._queue.map((item) => item.source), [
          '/music/Bravo.flac',
          '/music/Alpha.flac',
        ]);
        expect(playback._startIndex, 1);
        expect(find.byType(SliverTrackTable), findsOneWidget);
        expect(find.byType(LibraryTrackSelectionBar), findsNothing);
        expect(tester.takeException(), isNull);
      },
    );

    for (final playing in [false, true]) {
      testWidgets('current list play button toggles playback in place '
          '(mornye: $mornye, playing: $playing)', (tester) async {
        final playback = _Playback();
        final player = _Player();
        await pumpLibrary(
          tester,
          desktop: true,
          mornye: mornye,
          playback: playback,
          player: player,
          currentItem: const MediaItem(
            id: '/music/Alpha.flac',
            title: 'Alpha',
            artist: 'Artist',
          ),
          playing: playing,
          tapPlays: false,
        );
        final icon = findAppIcon(
          playing
              ? Icons.pause_circle_filled_rounded
              : Icons.play_circle_fill_rounded,
        );
        expect(icon, findsOneWidget);
        await tester.tap(icon);
        await _settle(tester);
        expect(player.toggles, [playing]);
        expect(playback.started, isEmpty);
        expect(find.byType(SliverTrackTable), findsOneWidget);
        expect(tester.takeException(), isNull);
      });
    }

    testWidgets('current list play button is disabled while loading '
        '(mornye: $mornye)', (tester) async {
      final player = _Player();
      await pumpLibrary(
        tester,
        desktop: true,
        mornye: mornye,
        player: player,
        currentItem: const MediaItem(
          id: '/music/Alpha.flac',
          title: 'Alpha',
          artist: 'Artist',
        ),
        loading: true,
        tapPlays: false,
      );
      final l10n = AppLocalizations.of(tester.element(find.byType(QueueTab)));
      final button = find.byWidgetPredicate(
        (widget) =>
            widget is AppIconButton &&
            widget.tooltip == l10n.a11yPlayTrackByArtist('Alpha', 'Artist'),
      );
      expect(tester.widget<AppIconButton>(button).onPressed, isNull);
      expect(player.toggles, isEmpty);
      expect(tester.takeException(), isNull);
    });

    // By default a click plays as the Play button does, and the button
    // opens the details instead.
    testWidgets('a click plays the full queue; the info button opens the '
        'details (mornye: $mornye)', (tester) async {
      final playback = _Playback();
      await pumpLibrary(
        tester,
        desktop: true,
        mornye: mornye,
        playback: playback,
      );
      final l10n = AppLocalizations.of(tester.element(find.byType(QueueTab)));
      expect(
        findByTooltip(l10n.a11yPlayTrackByArtist('Alpha', 'Artist')),
        findsNothing,
      );
      expect(findByTooltip('Show details'), findsNWidgets(2));

      await tester.tap(find.text('Alpha'));
      await _settle(tester);
      expect(playback.started, ['/music/Alpha.flac']);
      expect(playback._queue.map((item) => item.source), [
        '/music/Bravo.flac',
        '/music/Alpha.flac',
      ]);
      expect(playback._startIndex, 1);
      expect(find.byType(TrackMetadataScreen), findsNothing);
      expect(find.byType(LibraryTrackSelectionBar), findsNothing);

      // Material extracts the embedded cover before the details open, which
      // this host test cannot do, so only Mornye follows the route.
      if (!mornye) return;
      await tester.tap(findByTooltip('Show details').first);
      await _settleDetails(tester);
      expect(find.byType(TrackMetadataScreen), findsOneWidget);
      expect(playback.started, ['/music/Alpha.flac']);
    });

    testWidgets('with the details setting a click opens the details '
        '(mornye: $mornye)', (tester) async {
      final playback = _Playback();
      await pumpLibrary(
        tester,
        desktop: true,
        mornye: mornye,
        playback: playback,
        tapPlays: false,
      );
      expect(findByTooltip('Show details'), findsNothing);
      await tester.tap(find.text('Alpha'));
      await _settleDetails(tester);
      // See above: Material stops at the cover extraction.
      if (mornye) expect(find.byType(TrackMetadataScreen), findsOneWidget);
      expect(playback.started, isEmpty);
    });

    for (final playing in [false, true]) {
      testWidgets('a click on the current song toggles playback in place '
          '(mornye: $mornye, playing: $playing)', (tester) async {
        final playback = _Playback();
        final player = _Player();
        await pumpLibrary(
          tester,
          desktop: true,
          mornye: mornye,
          playback: playback,
          player: player,
          currentItem: const MediaItem(
            id: '/music/Alpha.flac',
            title: 'Alpha',
            artist: 'Artist',
          ),
          playing: playing,
        );
        await tester.tap(find.text('Alpha'));
        await _settle(tester);
        expect(player.toggles, [playing]);
        expect(playback.started, isEmpty);
        expect(find.byType(TrackMetadataScreen), findsNothing);
        expect(tester.takeException(), isNull);
      });
    }

    testWidgets('a click on the current song does nothing while it loads '
        '(mornye: $mornye)', (tester) async {
      final playback = _Playback();
      final player = _Player();
      await pumpLibrary(
        tester,
        desktop: true,
        mornye: mornye,
        playback: playback,
        player: player,
        currentItem: const MediaItem(
          id: '/music/Alpha.flac',
          title: 'Alpha',
          artist: 'Artist',
        ),
        loading: true,
      );
      await tester.tap(find.text('Alpha'));
      await _settle(tester);
      expect(player.toggles, isEmpty);
      expect(playback.started, isEmpty);
      expect(find.byType(TrackMetadataScreen), findsNothing);
    });
  }

  for (final mornye in [false, true]) {
    testWidgets('a Shift-click still selects instead of playing '
        '(mornye: $mornye)', (tester) async {
      final playback = _Playback();
      await pumpLibrary(
        tester,
        desktop: true,
        mornye: mornye,
        playback: playback,
      );
      await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      await tester.tap(find.text('Alpha'));
      await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      await _settle(tester);
      expect(find.byType(LibraryTrackSelectionBar), findsOneWidget);
      expect(playback.started, isEmpty);
      expect(find.byType(TrackMetadataScreen), findsNothing);
    });

    testWidgets('a right-click menu leaves the selection toolbar closed '
        '(mornye: $mornye)', (tester) async {
      final playback = _Playback();
      await pumpLibrary(
        tester,
        desktop: true,
        mornye: mornye,
        playback: playback,
      );
      final toolbar = find.byType(LibraryTrackSelectionBar);
      Finder menuRow(String label) => find.descendant(
        of: find.byType(mornye ? MornyeContextMenu : M3EMenuPopup<int>),
        matching: find.text(label),
      );

      // The menu acts on the song without opening the toolbar under it,
      // and closing the menu ends that selection.
      await _rightClick(tester, find.text('Alpha'));
      expect(menuRow('Play next'), findsOneWidget);
      expect(toolbar, findsNothing);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await _settle(tester);
      expect(menuRow('Play next'), findsNothing);
      expect(toolbar, findsNothing);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await _settle(tester);
      expect(toolbar, findsNothing);

      await _rightClick(tester, find.text('Alpha'));
      await tester.tap(menuRow('Play'));
      await _settle(tester);
      expect(playback.started, ['/music/Alpha.flac']);
      expect(toolbar, findsNothing);

      // A bulk action keeps the selection, so the toolbar returns.
      await _rightClick(tester, find.text('Bravo'));
      // The long menu scrolls inside the window.
      await tester.ensureVisible(menuRow('Delete 1 track'));
      await _settle(tester);
      await tester.tap(menuRow('Delete 1 track'));
      await _settle(tester);
      expect(toolbar, findsOneWidget);
    });
  }

  group('Mornye desktop striped table', () {
    const menu = DefaultMaterialLocalizations();
    Finder row(String title) => find
        .ancestor(of: find.text(title), matching: find.byType(InkWell))
        .first;
    Finder fill(String title) => find
        .ancestor(of: find.text(title), matching: find.byType(ColoredBox))
        .first;
    Color? fillColor(WidgetTester tester, String title) =>
        tester.widget<ColoredBox>(fill(title)).color;
    Color? textColor(WidgetTester tester, String title) =>
        tester.widget<Text>(find.text(title)).style?.color;
    ColorScheme schemeOf(WidgetTester tester) =>
        Theme.of(tester.element(find.text('Alpha'))).colorScheme;
    Future<void> click(WidgetTester tester, Finder finder) async {
      final gesture = await tester.startGesture(
        tester.getCenter(finder),
        kind: PointerDeviceKind.mouse,
      );
      await gesture.up();
      await _settle(tester);
    }

    testWidgets('a 23 pt header and 22 pt striped rows in the reference '
        'column order', (tester) async {
      await pumpLibrary(tester, desktop: true, mornye: true);
      final scheme = schemeOf(tester);
      final table = tester.widget<SliverTrackTable>(
        find.byType(SliverTrackTable),
      );
      expect(table.libraryLayout, isTrue);

      // The header sits right under the 52 pt toolbar, a 22 pt fill over a
      // 1 pt line, with 12 pt labels 5 pt into their columns.
      final title = find.text('Title');
      expect(tester.getCenter(title).dy, 52 + 11.5);
      expect(tester.getTopLeft(title).dx, 25 + 5);
      expect(tester.widget<Text>(title).style?.fontSize, 12);
      // Rows follow at a 22 pt pitch across the whole pane, every other one
      // a step off the page.
      expect(
        tester.getRect(row('Bravo')),
        const Rect.fromLTWH(0, 75, 1280, 22),
      );
      expect(tester.getRect(row('Alpha')).top, 97);
      expect(fillColor(tester, 'Bravo'), Colors.transparent);
      expect(
        fillColor(tester, 'Alpha'),
        scheme.onSurface.withValues(alpha: 0.05),
      );
      expect(tester.widget<Text>(find.text('Alpha')).style?.fontSize, 13);
      expect(tester.getTopLeft(find.text('Alpha')).dx, 25 + 5);

      // Title, Time, Artist, Album, Genre, the favorite star, Quality.
      double startOf(Finder finder) => tester.getTopLeft(finder).dx;
      final headerArtist = find.text('Artist').first;
      expect(tester.getCenter(headerArtist).dy, 52 + 11.5);
      expect(find.text('Duration'), findsNothing);
      expect(tester.getTopRight(find.text('Time')).dx, 25 + 200 + 59 - 6);
      expect(startOf(headerArtist), 284 + 5);
      expect(startOf(find.text('Album')), 409 + 5);
      expect(startOf(find.text('Genre')), 534 + 5);
      expect(tester.getCenter(findAppIcon(Icons.star_border)).dx, 614 + 27 / 2);
      expect(startOf(find.text('Quality')), 641 + 5);

      // A More button at the title's end on every row; no artwork and no
      // play or details button.
      final more = find.descendant(
        of: find.byType(SliverTrackTable),
        matching: findByTooltip(menu.showMenuTooltip),
      );
      expect(more, findsNWidgets(2));
      expect(tester.getCenter(more.first).dx, 25 + 200 - 12);
      expect(findByTooltip('Show details'), findsNothing);
      expect(findByTooltip(RegExp(r'^Play ')), findsNothing);

      // Empty stripes run on to the bottom of the pane.
      final stripes = find.descendant(
        of: find.byType(SliverTrackTableFill),
        matching: find.byType(CustomPaint),
      );
      expect(tester.getRect(stripes).top, 119);
      expect(tester.getRect(stripes).bottom, 900);
      expect(tester.takeException(), isNull);
    });

    for (final playing in [false, true]) {
      testWidgets('the current song shows a speaker (playing: $playing)', (
        tester,
      ) async {
        await pumpLibrary(
          tester,
          desktop: true,
          mornye: true,
          currentItem: const MediaItem(
            id: '/music/Alpha.flac',
            title: 'Alpha',
            artist: 'Artist',
          ),
          playing: playing,
        );
        final scheme = schemeOf(tester);
        final speaker = find.descendant(
          of: row('Alpha'),
          matching: find.byKey(const ValueKey('library-row-speaker')),
        );
        expect(speaker, findsOneWidget);
        // Two waves while it plays, none while paused, in the label color.
        final icon = tester.widget<Icon>(speaker);
        expect(
          icon.icon,
          playing ? CupertinoIcons.speaker_2_fill : CupertinoIcons.speaker_fill,
        );
        expect(icon.color, scheme.onSurface);
        expect(tester.getCenter(speaker).dx, 25 / 2);
        expect(tester.getCenter(speaker).dy, tester.getCenter(row('Alpha')).dy);
        // Every header label is as bright as the sorted one.
        final album = tester.widget<Text>(find.text('Album').first);
        expect(album.style?.color, scheme.onSurface);
        expect(album.style?.fontWeight, FontWeight.w400);
        expect(tester.takeException(), isNull);
      });
    }

    testWidgets('the toolbar holds More, Filters and the search field', (
      tester,
    ) async {
      await pumpLibrary(tester, desktop: true, mornye: true);
      final l10n = AppLocalizations.of(tester.element(find.byType(QueueTab)));
      // No band of tools over the table.
      expect(find.text(l10n.actionShuffle), findsNothing);
      expect(find.text('2 tracks'), findsNothing);
      expect(find.text(l10n.libraryFilterTitle), findsNothing);
      expect(find.text(l10n.collectionCreatePlaylist), findsNothing);
      final search = find.byType(AppSearchField);
      expect(search, findsOneWidget);
      expect(tester.widget<AppSearchField>(search).compact, isTrue);
      expect(tester.getSize(search).width, 220);
      expect(tester.getRect(search).bottom, lessThanOrEqualTo(52));
      expect(
        tester.widget<AppSearchField>(search).hintText,
        l10n.libraryFindIn(l10n.searchSongs),
      );

      final more = findByTooltip(menu.moreButtonTooltip);
      final filters = findByTooltip(l10n.libraryFilterTitle);
      expect(tester.getCenter(more).dx, lessThan(tester.getCenter(filters).dx));
      expect(
        tester.getCenter(filters).dx,
        lessThan(tester.getRect(search).left),
      );

      // More keeps Shuffle and Create playlist.
      await click(tester, more);
      expect(find.text(l10n.actionShuffle), findsOneWidget);
      expect(find.text(l10n.collectionCreatePlaylist), findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await _settle(tester);

      // Filters opens the page's filters.
      await click(tester, filters);
      expect(find.text(l10n.libraryFilterTitle), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('the filters are a form of pop-ups with capsule buttons', (
      tester,
    ) async {
      await pumpLibrary(tester, desktop: true, mornye: true);
      final l10n = AppLocalizations.of(tester.element(find.byType(QueueTab)));
      await click(tester, findByTooltip(l10n.libraryFilterTitle));
      expect(
        find.byKey(const ValueKey('library-filter-desktop')),
        findsOneWidget,
      );
      // One pop-up per group in place of rows of chips.
      expect(find.byType(SettingsFormPopUp), findsNWidgets(5));
      expect(find.byType(AppChoiceChip), findsNothing);
      final buttons = find.byType(DesktopPushButton);
      expect(buttons, findsNWidgets(3));
      // Nothing to reset yet; Apply is the accent capsule at the end.
      expect(tester.widget<DesktopPushButton>(buttons.first).onPressed, isNull);
      expect(tester.widget<DesktopPushButton>(buttons.last).accent, isTrue);
      expect(tester.getSize(buttons.last).height, 28);
      await click(tester, find.text(l10n.dialogCancel));
      expect(find.text(l10n.libraryFilterApply), findsNothing);
    });

    testWidgets('Material on a computer keeps the filter chips', (
      tester,
    ) async {
      await pumpLibrary(tester, desktop: true);
      final l10n = AppLocalizations.of(tester.element(find.byType(QueueTab)));
      await tester.tap(find.text(l10n.libraryFilterTitle).hitTestable());
      await _settle(tester);
      expect(find.byType(AppChoiceChip), findsWidgets);
      expect(find.byType(SettingsFormPopUp), findsNothing);
      expect(
        find.byKey(const ValueKey('library-filter-desktop')),
        findsNothing,
      );
      // Apply stays at the foot, as on a phone, while the choices scroll.
      final apply = find.text(l10n.libraryFilterApply);
      expect(apply, findsOneWidget);
      expect(
        find.ancestor(of: apply, matching: find.byType(SingleChildScrollView)),
        findsNothing,
      );
    });

    testWidgets('a click marks a row, a double click or Enter plays', (
      tester,
    ) async {
      final playback = _Playback();
      await pumpLibrary(
        tester,
        desktop: true,
        mornye: true,
        playback: playback,
      );
      final scheme = schemeOf(tester);

      await click(tester, find.text('Alpha'));
      expect(playback.started, isEmpty);
      expect(find.byType(LibraryTrackSelectionBar), findsNothing);
      expect(fillColor(tester, 'Alpha'), albumRowSelectionColor(scheme));
      expect(textColor(tester, 'Alpha'), Colors.white);
      expect(
        tester.getSize(fill('Alpha')).width,
        1280,
        reason: 'the fill spans the pane',
      );

      await click(tester, find.text('Alpha'));
      expect(playback.started, ['/music/Alpha.flac']);
      expect(playback._queue.map((item) => item.source), [
        '/music/Bravo.flac',
        '/music/Alpha.flac',
      ]);

      // One marked row at a time, and Enter plays it.
      DesktopDoubleClick.reset();
      await click(tester, find.text('Bravo'));
      expect(fillColor(tester, 'Alpha'), isNot(albumRowSelectionColor(scheme)));
      expect(fillColor(tester, 'Bravo'), albumRowSelectionColor(scheme));
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await _settle(tester);
      expect(playback.started, ['/music/Alpha.flac', '/music/Bravo.flac']);
    });

    testWidgets('the mark turns gray while the table does not take the keys', (
      tester,
    ) async {
      await pumpLibrary(tester, desktop: true, mornye: true);
      final scheme = schemeOf(tester);
      final gray = desktopRowSelectionColor(scheme, focused: false);
      expect(gray, isNot(albumRowSelectionColor(scheme)));

      await click(tester, find.text('Alpha'));
      expect(fillColor(tester, 'Alpha'), albumRowSelectionColor(scheme));

      await click(tester, find.byType(AppSearchField));
      expect(fillColor(tester, 'Alpha'), gray);
      expect(textColor(tester, 'Alpha'), scheme.onSurface);

      // Back in the table, then in an inactive window.
      DesktopDoubleClick.reset();
      await click(tester, find.text('Alpha'));
      expect(fillColor(tester, 'Alpha'), albumRowSelectionColor(scheme));
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      await _settle(tester);
      expect(fillColor(tester, 'Alpha'), gray);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await _settle(tester);
      expect(fillColor(tester, 'Alpha'), albumRowSelectionColor(scheme));
    });

    testWidgets('a right-click marks the row under its menu', (tester) async {
      await pumpLibrary(tester, desktop: true, mornye: true);
      final scheme = schemeOf(tester);
      await _rightClick(tester, find.text('Bravo'));
      expect(find.text('Play next'), findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await _settle(tester);
      expect(find.text('Play next'), findsNothing);
      expect(find.byType(LibraryTrackSelectionBar), findsNothing);
      expect(fillColor(tester, 'Bravo'), albumRowSelectionColor(scheme));
    });

    for (final (column, label) in [
      (TrackTableColumn.duration, 'Time'),
      (TrackTableColumn.genre, 'Genre'),
      (TrackTableColumn.favorite, 'Favorite'),
      (TrackTableColumn.quality, 'Quality'),
    ]) {
      testWidgets('Songs header sorts by $label', (tester) async {
        await pumpLibrary(tester, desktop: true, mornye: true);
        final header = column == TrackTableColumn.favorite
            ? findAppIcon(Icons.star_border)
            : find.text(label);
        await click(tester, header);
        final prefs = await SharedPreferences.getInstance();
        expect(
          loadBootstrapSettings(prefs).historySortMode,
          '${column.name}-asc',
        );
      });
    }

    testWidgets('Songs header refreshes favorite order when a star changes', (
      tester,
    ) async {
      final observer = _PageObserver();
      await pumpLibrary(
        tester,
        desktop: true,
        mornye: true,
        pageObserver: observer,
      );
      final container = ProviderScope.containerOf(
        tester.element(find.byType(QueueTab)),
      );
      await click(tester, findAppIcon(Icons.star_border));
      final before = observer.requests.last.pageScope;
      expect(container.read(libraryFavoriteSortKeysProvider), '[]');
      final collections =
          container.read(libraryCollectionsProvider.notifier) as _Collections;
      collections.replaceLovedKeys({'example-provider:song-0'});
      await _settle(tester);
      expect(
        container.read(libraryFavoriteSortKeysProvider),
        '["example-provider:song-0"]',
      );
      expect(observer.requests.last.offset, 0);
      expect(observer.requests.last.pageScope, isNot(before));
      expect(tester.takeException(), isNull);
    });

    testWidgets('Songs column widths fit visible columns and reset', (
      tester,
    ) async {
      addTearDown(() {
        desktopSongsWidths.value = const {};
        desktopSongsHiddenColumns.value = const {};
      });
      desktopSongsHiddenColumns.value = {'genre'};
      desktopSongsWidths.value = {'genre': 123};
      await pumpLibrary(tester, desktop: true, mornye: true);
      await _rightClick(tester, find.text('Title'));
      await tester.tap(find.text('Auto-fit All Columns'));
      await _settle(tester);
      expect(desktopSongsWidths.value['genre'], 123);
      expect(desktopSongsWidths.value['title'], lessThan(200));
      expect(desktopSongsWidths.value['album'], isPositive);
      await _rightClick(tester, find.text('Title'));
      await tester.tap(find.text('Reset Column Widths'));
      await _settle(tester);
      expect(desktopSongsWidths.value, isEmpty);
      expect(desktopSongsHiddenColumns.value, {'genre'});
      expect(tester.getTopRight(find.text('Time')).dx, 25 + 200 + 59 - 6);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a right-click on the header shows or hides a column', (
      tester,
    ) async {
      addTearDown(() => desktopSongsHiddenColumns.value = const {});
      await pumpLibrary(tester, desktop: true, mornye: true);
      Finder inMenu(String label) => find.descendant(
        of: find.byType(CompactMenu),
        matching: find.text(label),
      );

      // Every column but Title, by name, checked while shown.
      await _rightClick(tester, find.text('Genre'));
      for (final label in [
        'Album',
        'Artist',
        'Favorite',
        'Genre',
        'Quality',
        'Time',
      ]) {
        expect(inMenu(label), findsOneWidget, reason: label);
      }
      expect(inMenu('Title'), findsNothing);
      expect(find.byIcon(CupertinoIcons.checkmark), findsNWidgets(6));

      await tester.tap(inMenu('Genre'));
      await _settle(tester);
      expect(find.text('Genre'), findsNothing);
      expect(desktopSongsHiddenColumns.value, {'genre'});
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getStringList('desktop_songs_hidden_columns'), ['genre']);

      await _rightClick(tester, find.text('Title'));
      expect(find.byIcon(CupertinoIcons.checkmark), findsNWidgets(5));
      await tester.tap(inMenu('Genre'));
      await _settle(tester);
      expect(find.text('Genre'), findsOneWidget);
      expect(desktopSongsHiddenColumns.value, isEmpty);
    });

    testWidgets('favorites show a star; the pointer shows an empty one', (
      tester,
    ) async {
      await pumpLibrary(
        tester,
        desktop: true,
        mornye: true,
        lovedKeys: {'example-provider:song-1'},
      );
      Finder star(String title, IconData icon) =>
          find.descendant(of: row(title), matching: findAppIcon(icon));
      expect(star('Alpha', Icons.star), findsOneWidget);
      expect(star('Bravo', Icons.star), findsNothing);
      expect(star('Bravo', Icons.star_border), findsNothing);

      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await mouse.addPointer(location: tester.getCenter(row('Bravo')));
      addTearDown(mouse.removePointer);
      await tester.pump();
      expect(star('Bravo', Icons.star_border), findsOneWidget);
      await mouse.moveTo(const Offset(640, 600));
      await tester.pump();
      expect(star('Bravo', Icons.star_border), findsNothing);
    });

    testWidgets('Material keeps its table', (tester) async {
      await pumpLibrary(tester, desktop: true);
      final table = tester.widget<SliverTrackTable>(
        find.byType(SliverTrackTable),
      );
      expect(table.libraryLayout, isFalse);
      expect(table.columns, isNot(contains(TrackTableColumn.genre)));
      expect(find.byType(SliverTrackTableFill), findsNothing);
      // Search sits in the toolbar as a compact field, with no bar under the
      // title.
      expect(find.byType(AppSearchField), findsOneWidget);
      final field = tester.widget<AppSearchField>(
        find.byKey(const ValueKey('library-root-toolbar-search')),
      );
      expect(field.compact, isTrue);
    });

    testWidgets('turned off in Appearance, Songs is the earlier list', (
      tester,
    ) async {
      await pumpLibrary(tester, desktop: true, mornye: true, songsTable: false);
      final table = tester.widget<SliverTrackTable>(
        find.byType(SliverTrackTable),
      );
      expect(table.libraryLayout, isFalse);
      expect(table.columns, [
        TrackTableColumn.title,
        TrackTableColumn.artist,
        TrackTableColumn.album,
        TrackTableColumn.quality,
        TrackTableColumn.duration,
      ]);
      expect(find.byType(SliverTrackTableFill), findsNothing);
      expect(find.text('Alpha'), findsOneWidget);
    });
  });

  testWidgets('desktop Songs grid keeps the cover grid', (tester) async {
    await pumpLibrary(tester, desktop: true, viewMode: 'grid');
    expect(find.byType(SliverTrackTable), findsNothing);
    expect(find.text('Alpha'), findsOneWidget);
  });

  for (final (look, desktop, mornye) in [
    ('Material computer', true, false),
    ('Mornye computer', true, true),
    ('tablet', false, false),
  ]) {
    testWidgets('Ctrl and the wheel size the Songs grid ($look)', (
      tester,
    ) async {
      PageChoices.restore(await SharedPreferences.getInstance());
      addTearDown(PageChoices.debugReset);
      await pumpLibrary(
        tester,
        desktop: desktop,
        mornye: mornye,
        viewMode: 'grid',
      );
      if (!desktop) {
        // As a wide tablet.
        tester.view.physicalSize = const Size(1280, 900);
        await _settle(tester);
      }
      final cover = find.text('Alpha');
      // The two songs sit side by side, a cell's width apart.
      double width() =>
          (tester.getTopLeft(cover).dx -
                  tester.getTopLeft(find.text('Bravo')).dx)
              .abs();
      final before = width();
      // Mornye's computer Songs page is a list here.
      if (!mornye) expect(before, greaterThan(100));
      expect(
        find.byType(SliverWheelZoom),
        desktop && !mornye ? findsOneWidget : findsNothing,
      );
      Future<void> wheel(double dy) async {
        await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
        await tester.sendEventToBinding(
          PointerScrollEvent(
            position: tester.getCenter(cover),
            scrollDelta: Offset(0, dy),
          ),
        );
        await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
        await _settle(tester);
      }

      // Up for larger covers, within the pinch's range.
      await wheel(-100);
      if (desktop && !mornye) {
        expect(width(), greaterThan(before + 10));
        for (var i = 0; i < 12; i++) {
          await wheel(100);
        }
        final smallest = width();
        expect(smallest, lessThan(before));
        await wheel(100);
        expect(width(), smallest);

        // The next start of the app opens the grid at that size.
        await tester.pumpWidget(const SizedBox());
        await pumpLibrary(
          tester,
          desktop: desktop,
          mornye: mornye,
          viewMode: 'grid',
        );
        expect(width(), smallest);
      } else {
        expect(width(), before);
      }
    });
  }

  // A click starts a selection under the pointer, so the rows must not move
  // while the tools put themselves away, nor when they come back.
  for (final viewMode in ['list', 'grid']) {
    for (final end in ['Escape', 'the close button']) {
      testWidgets('on a Material computer a Ctrl-click keeps the songs in '
          'place, and so does $end ($viewMode)', (tester) async {
        await pumpLibrary(tester, desktop: true, viewMode: viewMode);
        Rect other() => tester.getRect(find.text('Alpha'));
        final before = other();
        Future<void> framesHold() async {
          for (var i = 0; i < 30; i++) {
            await tester.pump(const Duration(milliseconds: 16));
            expect(other(), before);
          }
          await _settle(tester);
          expect(other(), before);
        }

        await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
        final mouse = await tester.startGesture(
          tester.getCenter(find.text('Bravo')),
          kind: PointerDeviceKind.mouse,
        );
        await mouse.up();
        await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
        await framesHold();
        final toolbar = find.byType(LibraryTrackSelectionBar);
        expect(toolbar, findsOneWidget);
        // Shuffle, Filters and the rest are put away, not reachable.
        expect(find.byTooltip('Shuffle').hitTestable(), findsNothing);

        if (end == 'Escape') {
          await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        } else {
          final close = find.descendant(
            of: toolbar,
            matching: findByTooltip('Close'),
          );
          await mouse.moveTo(tester.getCenter(close));
          await mouse.down(tester.getCenter(close));
          await mouse.up();
        }
        await framesHold();
        expect(toolbar, findsNothing);
      });
    }
  }

  testWidgets('a wide tablet still folds the tools once a hold selects', (
    tester,
  ) async {
    await pumpLibrary(tester, desktop: false);
    tester.view.physicalSize = const Size(1280, 900);
    await _settle(tester);
    final before = tester.getRect(find.text('Alpha'));
    await tester.longPress(find.text('Bravo'));
    await _settle(tester);
    expect(find.byType(LibraryTrackSelectionBar), findsOneWidget);
    expect(tester.getRect(find.text('Alpha')).top, lessThan(before.top));
  });

  testWidgets('phones keep the sectioned song cards', (tester) async {
    await pumpLibrary(tester, desktop: false);
    expect(find.byType(SliverTrackTable), findsNothing);
    expect(find.byType(TrackCard), findsNWidgets(2));
    expect(find.text('January 2026'), findsOneWidget);
  });

  for (final mornye in [false, true]) {
    for (final tapPlays in [true, false]) {
      testWidgets('a phone Songs row ${tapPlays ? 'plays' : 'opens details'} '
          'on a tap (mornye: $mornye)', (tester) async {
        final playback = _Playback();
        await pumpLibrary(
          tester,
          desktop: false,
          mornye: mornye,
          playback: playback,
          // Null keeps the default setting.
          tapPlays: tapPlays ? null : false,
        );
        final l10n = AppLocalizations.of(tester.element(find.byType(QueueTab)));
        final row = find.widgetWithText(TrackCard, 'Alpha');
        expect(
          find.descendant(of: row, matching: findByTooltip('Show details')),
          tapPlays ? findsOneWidget : findsNothing,
        );
        expect(
          find.descendant(
            of: row,
            matching: findByTooltip(
              l10n.a11yPlayTrackByArtist('Alpha', 'Artist'),
            ),
          ),
          tapPlays ? findsNothing : findsOneWidget,
        );

        await tester.tap(find.text('Alpha'));
        await _settleDetails(tester);
        if (tapPlays) {
          expect(playback.started, ['/music/Alpha.flac']);
          expect(playback._queue.map((item) => item.source), [
            '/music/Bravo.flac',
            '/music/Alpha.flac',
          ]);
          expect(find.byType(TrackMetadataScreen), findsNothing);
        } else {
          expect(playback.started, isEmpty);
          // Material extracts the embedded cover first; see the desktop test.
          if (mornye) {
            expect(find.byType(TrackMetadataScreen), findsOneWidget);
          }
        }
      });
    }

    testWidgets('a phone Songs row keeps toggling selection on a tap '
        '(mornye: $mornye)', (tester) async {
      final playback = _Playback();
      await pumpLibrary(
        tester,
        desktop: false,
        mornye: mornye,
        playback: playback,
      );
      // The test font wraps the Mornye panel's labels: keep the rows clear.
      tester.view.physicalSize = const Size(390, 1200);
      await _settle(tester);
      await tester.longPress(find.text('Alpha'));
      await _settle(tester);
      expect(find.byType(LibraryTrackSelectionBar), findsOneWidget);
      await tester.tap(find.text('Bravo'));
      await _settle(tester);
      expect(
        tester
            .widget<TrackCard>(find.widgetWithText(TrackCard, 'Bravo'))
            .isSelected,
        isTrue,
      );
      expect(playback.started, isEmpty);
      expect(find.byType(TrackMetadataScreen), findsNothing);
    });
  }

  testWidgets('a phone Songs row whose file is missing keeps opening its '
      'details', (tester) async {
    final playback = _Playback();
    // Mornye, which opens the details without extracting a cover first.
    await pumpLibrary(tester, desktop: false, mornye: true, playback: playback);
    // The test songs have no files; the Library confirms the miss after its
    // retries.
    for (var i = 0; i < 14; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump(const Duration(milliseconds: 500));
    }
    final row = find.widgetWithText(TrackCard, 'Alpha');
    final l10n = AppLocalizations.of(tester.element(find.byType(QueueTab)));
    expect(
      find.descendant(
        of: row,
        matching: findByTooltip(l10n.queueDownloadedFileMissing),
      ),
      findsOneWidget,
    );
    expect(findByTooltip('Show details'), findsNothing);

    await tester.tap(find.text('Alpha'));
    await _settleDetails(tester);
    expect(playback.started, isEmpty);
    expect(find.byType(TrackMetadataScreen), findsOneWidget);
  });

  for (final desktop in [false, true]) {
    for (final mornye in [false, true]) {
      for (final viewMode in mornye ? ['list'] : ['list', 'grid']) {
        for (final mode in ['all', 'singles']) {
          testWidgets(
            'playlist members remain visible '
            '(desktop: $desktop, mornye: $mornye, view: $viewMode, mode: $mode)',
            (tester) async {
              await pumpLibrary(
                tester,
                desktop: desktop,
                mornye: mornye,
                viewMode: viewMode,
                filterMode: mode,
                withPlaylistTracks: true,
              );
              // The playlist's row and the song count: Mornye's table on a
              // computer lists songs alone and has neither.
              expect(
                find.text('2 tracks'),
                desktop && mornye ? findsNothing : findsWidgets,
              );
              expect(find.text('Alpha'), findsOneWidget);
              expect(find.text('Bravo'), findsOneWidget);
              expect(tester.takeException(), isNull);
            },
          );
        }
      }
    }
  }

  testWidgets(
    'switching from Mornye to Material keeps playlist songs visible',
    (tester) async {
      await pumpLibrary(
        tester,
        desktop: false,
        mornye: true,
        root: true,
        withPlaylistTracks: true,
      );
      expect(find.byType(MornyeLibraryScreen), findsOneWidget);
      await pumpLibrary(
        tester,
        desktop: false,
        viewMode: 'grid',
        withPlaylistTracks: true,
      );
      expect(find.byType(MornyeLibraryScreen), findsNothing);
      expect(find.text('2 tracks'), findsOneWidget);
      expect(find.text('Alpha'), findsOneWidget);
      expect(find.text('Bravo'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
}
