import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart'
    show RenderParagraph, RenderRepaintBoundary;
import 'package:flutter/services.dart' show FontLoader, rootBundle;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/models/settings.dart';
import 'package:mornye/providers/download_queue_provider.dart';
import 'package:mornye/providers/library_collections_provider.dart';
import 'package:mornye/providers/music_player_provider.dart';
import 'package:mornye/providers/playback_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/screens/queue_tab.dart';
import 'package:mornye/services/shell_navigation_service.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/widgets/album_detail_header.dart';
import 'package:mornye/widgets/app_search_field.dart';
import 'package:mornye/widgets/desktop/desktop_navigation.dart';
import 'package:mornye/widgets/mornye_bottom_bar.dart';
import 'package:mornye/widgets/mornye_context_menu.dart';
import 'package:mornye/widgets/mornye_letter_index.dart';
import 'package:mornye/widgets/mornye_pick_motion.dart';
import 'package:mornye/widgets/mornye_section_list.dart';
import 'package:mornye/widgets/mornye_selection_bar.dart';
import 'package:mornye/widgets/mornye_song_list.dart';
import 'package:mornye/widgets/mornye_tablet_shell.dart';
import 'package:mornye/widgets/selection_bottom_bar.dart';

import 'support/library_playback_recorder.dart';
import 'support/library_widget.dart';
import 'support/pump_frames.dart';

class _SongSettings extends AppSettings {
  const _SongSettings(String sort, this.onRead)
    : super(
        historySortMode: sort,
        historyFilterMode: 'all',
        listeningStatisticsEnabled: false,
      );

  final VoidCallback? onRead;

  @override
  String get historySortMode {
    onRead?.call();
    return super.historySortMode;
  }
}

class _Settings extends SettingsNotifier {
  _Settings(this.sort, this.onRead);

  final String sort;
  final VoidCallback? onRead;

  @override
  AppSettings build() => _SongSettings(sort, onRead);

  @override
  void setHistorySortMode(String mode) =>
      state = state.copyWith(historySortMode: mode);

  @override
  void setMornyeSongFormat(bool shown) =>
      state = state.copyWith(mornyeSongFormat: shown);
}

const _names = ['Alder', 'Amber', 'Birch', 'Cedar', 'Dune', 'Ember', 'Fern'];

/// How many songs the database holds.
int _count = 40;

Map<String, Object?>? _query(String sql, List<Object?> values) {
  if (sql.contains('AS all_count')) {
    return {
      'columns': ['all_count', 'album_count', 'single_count'],
      'rows': [
        [_count, 0, 0],
      ],
    };
  }
  if (!sql.contains('queue_source') || !sql.contains('LIMIT ?')) return null;
  final offset = values.last! as int;
  final end = offset + (values[values.length - 2]! as int);
  final rows = [
    for (var i = offset; i < end && i < _count; i++)
      {
        'queue_source': 'downloaded',
        'id': 'song-$i',
        'track_name':
            '${_names[i * _names.length ~/ _count]} ${'$i'.padLeft(3, '0')}',
        'artist_name': 'Artist ${i % 4}',
        'album_name': 'Album ${i % 6}',
        'file_path': '/music/song-$i.flac',
        'format': 'FLAC',
        'bit_depth': 24,
        'duration': 200,
        'service': 'example-provider',
        'downloaded_at': DateTime(
          2026,
          1,
        ).add(Duration(hours: i)).toIso8601String(),
      },
  ];
  return {
    'columns': rows.firstOrNull?.keys.toList() ?? const <String>[],
    'rows': [for (final row in rows) row.values.toList()],
  };
}

class _History extends DownloadHistoryNotifier {
  @override
  DownloadHistoryState build() =>
      DownloadHistoryState(items: const [], totalCount: _count);
}

class _Collections extends LibraryCollectionsNotifier {
  @override
  LibraryCollectionsState build() => LibraryCollectionsState(
    isLoaded: true,
    playlists: [
      UserPlaylistCollection(
        id: 'playlist',
        name: 'A playlist',
        createdAt: DateTime(2026),
        updatedAt: DateTime(2026),
        tracks: const [],
      ),
    ],
  );
}

final _picture = GlobalKey();

Widget _alone(Widget page) => Scaffold(body: page);

/// The page over a phone's own bar.
Widget _onPhone(Widget page) => Scaffold(
  extendBody: true,
  body: page,
  bottomNavigationBar: Padding(
    padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
    child: MornyeBottomBar(
      collapsed: false,
      destinations: const [
        NavigationDestination(icon: Icon(Icons.home), label: 'Home'),
        NavigationDestination(icon: Icon(Icons.album), label: 'Library'),
        NavigationDestination(icon: Icon(Icons.search), label: 'Search'),
      ],
      selectedIndex: 1,
      onSelected: (_) {},
      onHome: () {},
      onSearch: () {},
      blurEnabled: false,
    ),
  ),
);

/// The page in a tablet's frame, with a stand-in for its player.
Widget _onTablet(Widget page) => MornyeTabletFrame(
  destinations: const [
    DesktopDestination(
      tab: ShellTab.home,
      icon: Icons.home,
      selectedIcon: Icons.home,
      label: 'Home',
    ),
    DesktopDestination(
      tab: ShellTab.library,
      icon: Icons.album,
      selectedIcon: Icons.album,
      label: 'Library',
    ),
    DesktopDestination(
      tab: ShellTab.search,
      icon: Icons.radio,
      selectedIcon: Icons.radio,
      label: 'Radio and more',
    ),
  ],
  selected: ShellTab.library,
  onSelected: (_) {},
  onSearch: () {},
  libraryLinks: const [],
  onOpenLibraryLink: (_) {},
  onOpenPin: (_) {},
  blurEnabled: false,
  child: Scaffold(
    body: Stack(
      alignment: Alignment.bottomCenter,
      children: [
        page,
        const Padding(
          padding: EdgeInsets.fromLTRB(20, 0, 20, 18),
          child: MornyePickPillSeat(
            child: SizedBox(
              width: 900,
              height: 70,
              child: Card(child: Center(child: Text('player'))),
            ),
          ),
        ),
      ],
    ),
  ),
);

/// What a screen reader finds under [name], as a label or a tooltip.
SemanticsFinder _spoken(String name) => find.semantics.byPredicate(
  (node) => node.label == name || node.tooltip == name,
);

/// Saves what the test shows where MORNYE_PICTURES names a folder.
Future<void> _save(WidgetTester tester, String name) async {
  final folder = Platform.environment['MORNYE_PICTURES'];
  if (folder == null) return;
  await tester.runAsync(() async {
    final boundary =
        _picture.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final image = await boundary.toImage(pixelRatio: 2);
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    File('$folder/$name.png').writeAsBytesSync(bytes!.buffer.asUint8List());
  });
}

/// Saves the frames of a change, which only pictures can judge.
Future<void> _film(WidgetTester tester, String name) async {
  for (var frame = 0; frame < 24; frame++) {
    await tester.pump(const Duration(milliseconds: 32));
    await _save(tester, '$name-${frame.toString().padLeft(2, '0')}');
  }
}

void main() {
  setUpLibraryWidget(query: _query);
  setUpAll(() async {
    for (final (family, asset) in const [
      ('Inter', 'assets/fonts/InterVariable.ttf'),
      (
        'packages/cupertino_icons/CupertinoIcons',
        'packages/cupertino_icons/assets/CupertinoIcons.ttf',
      ),
    ]) {
      await (FontLoader(family)..addFont(rootBundle.load(asset))).load();
    }
  });

  // The database answers outside the test's own clock.
  Future<void> settle(WidgetTester tester) async {
    await tester.runAsync(() => Future<void>.delayed(Duration.zero));
    await pumpFrames(tester);
  }

  Future<LibraryPlaybackRecorder> pumpSongs(
    WidgetTester tester, {
    Size size = const Size(390, 844),
    int count = 40,
    String sort = 'a-z',
    VoidCallback? onReadSort,
    Widget Function(Widget page)? shell,
  }) async {
    debugDesktopPlatformOverride = false;
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    _count = count;
    final playback = LibraryPlaybackRecorder();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          settingsProvider.overrideWith(() => _Settings(sort, onReadSort)),
          downloadHistoryProvider.overrideWith(_History.new),
          ...librarySources(collections: _Collections.new),
          downloadQueueLookupProvider.overrideWithValue(
            DownloadQueueLookup.fromItems([completedLibraryDownload()]),
          ),
          playbackProvider.overrideWith(() => playback),
          currentMediaItemProvider.overrideWithBuild(
            (ref, notifier) => Stream.value(null),
          ),
        ],
        child: RepaintBoundary(
          key: _picture,
          child: MaterialApp(
            theme: MornyeTheme.build(Brightness.dark),
            debugShowCheckedModeBanner: false,
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: SelectionOverlayHost(
              child: (shell ?? _alone)(const QueueTab(librarySection: 'all')),
            ),
          ),
        ),
      ),
    );
    await settle(tester);
    return playback;
  }

  Finder row(String title) =>
      find.ancestor(of: find.text(title), matching: find.byType(MornyeSongRow));

  test('a letter leads straight to its songs', () {
    const layout = MornyeSectionLayout(
      starts: [0, 3, 7],
      rows: 10,
      row: 64,
      header: 34,
    );
    expect(layout.count, 13);
    var offset = 0.0;
    var song = 0;
    for (var index = 0; index < layout.count; index++) {
      expect(layout.offsetOf(index), offset);
      expect(layout.indexAt(offset), index);
      expect(layout.indexAt(offset + 33), index);
      final at = layout.at(index);
      if (at.letter case final letter?) {
        expect(layout.offsetOfLetter(letter), offset);
        expect(at.row, layout.starts[letter]);
        offset += 34;
      } else {
        expect(at.row, song++);
        offset += 64;
      }
    }
    expect(layout.extent, offset);
    const plain = MornyeSectionLayout(starts: [], rows: 5, row: 64, header: 34);
    expect(plain.at(3), (letter: null, row: 3));
    expect(plain.indexAt(130), 2);
  });

  testWidgets('the songs stand alone under their letters', (tester) async {
    await pumpSongs(tester);
    expect(find.byType(MornyeSongRow), findsWidgets);
    expect(find.text('A playlist'), findsNothing);
    expect(find.widgetWithText(MornyeSongHeader, 'A'), findsOneWidget);
    expect(find.widgetWithText(HeaderFilledButton, 'Play'), findsOneWidget);
    expect(find.widgetWithText(HeaderFilledButton, 'Shuffle'), findsOneWidget);
    expect(tester.getSize(find.byType(MornyeSongRow).first).height, 64);
    await _save(tester, 'phone');
    expect(tester.takeException(), isNull);
  });

  testWidgets('the letters show past the buttons and lead to a song', (
    tester,
  ) async {
    await pumpSongs(tester, count: 700);
    AnimatedOpacity index() => tester.widget(
      find.ancestor(
        of: find.byType(MornyeLetterIndex),
        matching: find.byType(AnimatedOpacity),
      ),
    );
    expect(index().opacity, 0);
    await tester.drag(find.byType(MornyeSongRow).at(2), const Offset(0, -700));
    await pumpFrames(tester);
    expect(index().opacity, 1);
    await _save(tester, 'phone-index');
    await tester.tapAt(tester.getCenter(find.text('E').last));
    await pumpFrames(tester);
    final header = tester.getRect(find.widgetWithText(MornyeSongHeader, 'E'));
    expect(header.top, closeTo(kToolbarHeight, 1));
    // No song starts with X: the last ones there are.
    await tester.tapAt(tester.getCenter(find.text('X').last));
    await settle(tester);
    await tester.drag(find.byType(MornyeSongRow).last, const Offset(0, -9000));
    await settle(tester);
    expect(find.text('Fern 699'), findsOneWidget);
    expect(find.text('700 songs, 2333 minutes'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('returning to a loaded letter does not wait for another page', (
    tester,
  ) async {
    await pumpSongs(tester, count: 700);
    await tester.drag(find.byType(MornyeSongRow).at(2), const Offset(0, -700));
    await pumpFrames(tester);
    final index = tester.widget<MornyeLetterIndex>(
      find.byType(MornyeLetterIndex),
    );
    final position = Scrollable.of(
      tester.element(find.byType(MornyeSongRow).first),
    ).position;
    final before = position.pixels;
    // X needs the next page. B is already in the first one.
    index.onLetter('X');
    index.onLetter('B');
    expect(position.pixels, greaterThan(before));
    final atB = position.pixels;
    await settle(tester);
    expect(position.pixels, atB);
    final header = tester.getRect(find.widgetWithText(MornyeSongHeader, 'B'));
    expect(header.top, closeTo(kToolbarHeight, 1));
  });

  testWidgets('a cancelled index request leaves the current rows in place', (
    tester,
  ) async {
    await pumpSongs(tester, count: 700);
    await tester.drag(find.byType(MornyeSongRow).at(2), const Offset(0, -700));
    await pumpFrames(tester);
    final position = Scrollable.of(
      tester.element(find.byType(MornyeSongRow).first),
    ).position;
    final before = position.pixels;
    final finger = await tester.startGesture(
      tester.getCenter(find.text('X').last),
    );
    await finger.cancel();
    await settle(tester);
    expect(position.pixels, before);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'paging down the index reads the sort once per list, not per song',
    (tester) async {
      var reads = 0;
      await pumpSongs(tester, count: 1400, onReadSort: () => reads++);
      reads = 0;
      final index = tester.widget<MornyeLetterIndex>(
        find.byType(MornyeLetterIndex),
      );
      index.onLetter('X');
      await settle(tester);
      expect(find.widgetWithText(MornyeSongHeader, 'F'), findsOneWidget);
      expect(reads, lessThan(400));
    },
  );

  testWidgets('a hold opens the menu and Select begins picking', (
    tester,
  ) async {
    await pumpSongs(tester);
    await tester.longPress(row('Alder 001'));
    await pumpFrames(tester);
    expect(find.byType(MornyeMenuPreview), findsWidgets);
    expect(find.text('Go to Album'), findsOneWidget);
    await _save(tester, 'phone-menu');
    await tester.tap(find.text('Edit File'));
    await pumpFrames(tester);
    expect(find.text('Convert Format'), findsOneWidget);
    expect(find.text('Go to Album'), findsNothing);
    await _save(tester, 'phone-menu-file');
    await tester.tap(find.text('Edit File'));
    await pumpFrames(tester);
    await tester.tap(find.text('Select'));
    await pumpFrames(tester);
    expect(find.byType(MornyeMenuPreview), findsNothing);
    expect(find.text('1 selected'), findsOneWidget);
    expect(tester.widget<MornyeSongRow>(row('Alder 001')).picked, isTrue);
    await _save(tester, 'phone-picking');
    expect(tester.takeException(), isNull);
  });

  testWidgets('the bar of a phone turns into the actions and back', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    await pumpSongs(tester, shell: _onPhone);
    expect(find.text('Library'), findsWidgets);
    expect(_spoken('Filters'), findsOneWidget);
    await tester.longPress(row('Alder 001'));
    await pumpFrames(tester);
    await tester.tap(find.text('Select'));
    await _film(tester, 'phone-turn');
    await pumpFrames(tester);
    expect(find.text('1 selected'), findsOneWidget);
    expect(find.text('Play next'), findsOneWidget);
    // Select All and Done stand over the toolbar, also when read aloud.
    expect(_spoken('Filters'), findsNothing);
    expect(_spoken('Done'), findsOneWidget);
    await tester.tap(find.byTooltip('Done'));
    await _film(tester, 'phone-back');
    await pumpFrames(tester);
    expect(_spoken('Filters'), findsOneWidget);
    semantics.dispose();
    expect(find.text('Play next'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('reduced motion hands a returning bar straight to the tabs', (
    tester,
  ) async {
    await pumpSongs(tester, shell: _onPhone);
    await tester.longPress(row('Alder 001'));
    await pumpFrames(tester);
    await tester.tap(find.text('Select'));
    await pumpFrames(tester);
    final motion = tester
        .widget<MornyePickState>(find.byType(MornyePickState))
        .motion;
    expect(motion.actions.value, 1);
    await tester.tap(find.byTooltip('Done'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 48));
    expect(motion.actions.value, inExclusiveRange(0, 1));
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    await tester.pump();
    await tester.pump();
    expect(motion.tabs.value, 1);
    expect(motion.actions.value, 0);
    expect(find.text('Play next'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a finger along the circles picks what it passes', (
    tester,
  ) async {
    await pumpSongs(tester);
    await tester.tap(find.byTooltip('More').first);
    await pumpFrames(tester);
    await tester.tap(find.text('Select Songs'));
    await pumpFrames(tester);
    expect(find.byType(MornyeSelectionBar), findsWidgets);
    final first = tester.getRect(row('Alder 000'));
    final finger = await tester.startGesture(Offset(32, first.center.dy));
    for (var i = 0; i < 8; i++) {
      await finger.moveBy(const Offset(0, 24));
      await tester.pump(const Duration(milliseconds: 16));
    }
    await finger.up();
    await pumpFrames(tester);
    expect(find.text('4 selected'), findsOneWidget);
    // Nothing picked keeps the page ready to pick, until Done.
    for (final name in ['000', '001', '002', '003']) {
      await tester.tap(row('Alder $name'));
      await pumpFrames(tester, 4);
    }
    expect(tester.widget<MornyeSongRow>(row('Alder 000')).picking, isTrue);
    await tester.tap(find.byTooltip('Done'));
    await pumpFrames(tester);
    expect(tester.widget<MornyeSongRow>(row('Alder 000')).picking, isFalse);
    expect(tester.takeException(), isNull);
  });

  testWidgets('the menu sorts, and Show Format names each file', (
    tester,
  ) async {
    await pumpSongs(tester);
    await tester.tap(find.byTooltip('Filters'));
    await pumpFrames(tester);
    expect(find.text('Sort by'), findsOneWidget);
    await _save(tester, 'phone-sort');
    await tester.tap(find.text('Recently Added'));
    await pumpFrames(tester);
    expect(find.byType(MornyeSongHeader), findsNothing);
    expect(find.textContaining(' · Jan'), findsWidgets);
    await tester.tap(find.byTooltip('More').first);
    await pumpFrames(tester);
    await tester.tap(find.text('Show Format'));
    await pumpFrames(tester);
    expect(find.textContaining('Lossless'), findsWidgets);
    await _save(tester, 'phone-recent-format');
    expect(tester.takeException(), isNull);
  });

  testWidgets('a tablet names the date column in full', (tester) async {
    await pumpSongs(tester, size: const Size(1280, 800), sort: 'latest');
    final date = find.text('Date added');
    final words = tester.renderObject<RenderParagraph>(date);
    expect(words.didExceedMaxLines, isFalse);
    expect(
      tester.getTopRight(date).dx,
      closeTo(tester.getTopRight(find.text('Jan 1').first).dx, 1),
    );
    await _save(tester, 'tablet-date');
  });

  testWidgets('a tablet gives the artist and album columns', (tester) async {
    await pumpSongs(tester, size: const Size(1280, 800));
    expect(find.byType(MornyeSongColumnHeader), findsOneWidget);
    expect(find.text('3:20'), findsWidgets);
    await _save(tester, 'tablet');
    await tester.longPress(row('Alder 001'));
    await pumpFrames(tester);
    await tester.tap(find.text('Select'));
    await pumpFrames(tester);
    await _save(tester, 'tablet-picking');
    // The names of the columns go aside with what they stand over.
    expect(
      tester.getTopLeft(find.text('Title')).dx,
      tester.getTopLeft(find.text('Alder 000')).dx,
    );
    expect(
      tester.getTopLeft(find.text('Artist')).dx,
      tester.getTopLeft(find.text('Artist 0').first).dx,
    );
    expect(tester.takeException(), isNull);
  });

  for (final (name, size, sidebar) in const [
    ('tabs', Size(1194, 834), false),
    ('sidebar', Size(1194, 834), true),
    ('upright', Size(834, 1194), false),
  ]) {
    testWidgets('a tablet picks in its frame: $name', (tester) async {
      mornyeTabletSidebar.value = sidebar;
      addTearDown(() => mornyeTabletSidebar.value = false);
      await pumpSongs(tester, size: size, shell: _onTablet);
      await _save(tester, 'frame-$name');
      // The field keeps clear of the tabs that share its row.
      final tabs = find.byType(MornyeTabletTabBar).hitTestable();
      if (tabs.evaluate().isNotEmpty) {
        expect(
          tester
              .getRect(find.byType(AppSearchField))
              .overlaps(tester.getRect(tabs)),
          isFalse,
        );
      }
      await tester.longPress(row('Alder 001'));
      await pumpFrames(tester);
      await tester.tap(find.text('Select'));
      await _film(tester, 'frame-$name-turn');
      await pumpFrames(tester);
      await _save(tester, 'frame-$name-picking');
      expect(find.text('1 selected'), findsOneWidget);
      // The controls stand over the page, not under the sidebar.
      final start = sidebar ? MornyeTabletFrame.sidebarWidth : 0.0;
      final middle = (start + size.width) / 2;
      expect(tester.getCenter(find.text('1 selected')).dx, closeTo(middle, 1));
      final next = tester.getRect(find.text('Play next'));
      expect(next.left, greaterThan(start));
      await tester.tap(find.byTooltip('Done'));
      await pumpFrames(tester);
      expect(find.text('Play next'), findsNothing);
      expect(tester.takeException(), isNull);
    });
  }
}
