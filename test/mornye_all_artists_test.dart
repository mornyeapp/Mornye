import 'package:cupertino_ui/cupertino_ui.dart' show CupertinoIcons;
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/models/library_artist_grouping.dart';
import 'package:mornye/models/library_database_models.dart';
import 'package:mornye/models/settings.dart';
import 'package:mornye/models/unified_library_item.dart';
import 'package:mornye/providers/download_history_provider.dart';
import 'package:mornye/providers/library_artist_songs_provider.dart';
import 'package:mornye/providers/library_browse_provider.dart';
import 'package:mornye/providers/library_collections_provider.dart';
import 'package:mornye/providers/music_player_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/screens/library_artist_screen.dart';
import 'package:mornye/screens/library_mix_screen.dart';
import 'package:mornye/screens/mornye_library_screen.dart';
import 'package:mornye/services/playable_media.dart' show PlayableMedia;
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/widgets/app_sliver_header.dart';
import 'package:mornye/widgets/desktop/artist_album_sections.dart';
import 'package:mornye/widgets/desktop/desktop_selection.dart';
import 'package:mornye/widgets/desktop/track_table.dart'
    show SliverTrackTable, albumRowSelectionColor;
import 'package:mornye/widgets/library_track_selection_bar.dart';

import 'support/fixed_settings.dart';
import 'support/tooltip_finder.dart';

class _History extends DownloadHistoryNotifier {
  @override
  DownloadHistoryState build() => DownloadHistoryState();
}

class _Collections extends LibraryCollectionsNotifier {
  @override
  LibraryCollectionsState build() => LibraryCollectionsState(isLoaded: true);
}

class _Player implements MusicPlayerController {
  final queues = <(List<String>, int)>[];

  @override
  Future<void> playAll(
    List<PlayableMedia> items, {
    int initialIndex = 0,
    Duration? initialPosition,
  }) async =>
      queues.add(([for (final media in items) media.source], initialIndex));

  @override
  Future<void> setShuffle(bool enabled) async {}

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

UnifiedLibraryItem _song(
  String title, {
  required String artist,
  required String album,
  required int track,
  String? albumArtist,
}) => UnifiedLibraryItem.fromLocalLibrary(
  LocalLibraryItem(
    id: title,
    trackName: title,
    artistName: artist,
    albumName: album,
    albumArtist: albumArtist,
    // Network songs need no file on disk to play.
    filePath: 'network://example/$title.flac',
    trackNumber: track,
    discNumber: 1,
    duration: 200,
    releaseDate: '2020',
    genre: 'Pop',
    scannedAt: DateTime(2026, 11, 30),
  ),
);

final _songs = [
  _song('Light', artist: 'Bea', album: 'Bright', track: 1),
  _song('Glow', artist: 'Bea', album: 'Bright', track: 2),
  _song('Rain', artist: 'Ana', album: 'Grey', track: 1),
  // A guest credit stays under the album's artist.
  _song(
    'Duet',
    artist: 'Ana, Bea',
    album: 'Grey',
    track: 2,
    albumArtist: 'Ana',
  ),
];

LibraryBrowseEntry _artist(String name) => LibraryBrowseEntry(
  source: 'local',
  key: name.toLowerCase(),
  name: name,
  artist: name,
  samplePath: '',
  trackCount: 2,
);

List<Override> _overrides(
  _Player player, {
  List<UnifiedLibraryItem>? songs,
  LibraryArtistGrouping grouping = LibraryArtistGrouping.album,
}) => [
  settingsProvider.overrideWith(
    () => FixedSettingsNotifier(
      AppSettings(
        libraryArtistGrouping: grouping,
        listeningStatisticsEnabled: false,
        libraryAlbumSortMode: 'a-z',
      ),
    ),
  ),
  downloadHistoryProvider.overrideWith(_History.new),
  libraryCollectionsProvider.overrideWith(_Collections.new),
  libraryBrowsePageLoaderProvider.overrideWithValue(
    (request) async => LibraryBrowsePage([_artist('Ana'), _artist('Bea')]),
  ),
  libraryAllSongsProvider.overrideWith((ref) async => songs ?? _songs),
  libraryArtistSongsProvider.overrideWith(
    (ref, artist) async => [
      for (final song in _songs)
        if (song.artistName.contains(artist)) song,
    ],
  ),
  currentMediaItemProvider.overrideWithBuild(
    (ref, notifier) => const Stream.empty(),
  ),
  playbackPlayingProvider.overrideWith((ref) => false),
  musicPlayerControllerProvider.overrideWithValue(player),
];

Widget _app(List<Override> overrides, Widget body, {bool mornye = true}) =>
    ProviderScope(
      overrides: overrides,
      child: MaterialApp(
        theme: mornye ? MornyeTheme.build(Brightness.dark) : AppTheme.dark(),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(body: body),
      ),
    );

/// The All Artists page in a 1400 x 887 window, beside a 508 pt list and
/// its 1 pt border.
Future<_Player> _pumpPage(
  WidgetTester tester, {
  List<UnifiedLibraryItem>? songs,
  LibraryArtistGrouping grouping = LibraryArtistGrouping.album,
}) async {
  tester.view.physicalSize = const Size(1400, 887);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final player = _Player();
  await tester.pumpWidget(
    _app(
      _overrides(player, songs: songs, grouping: grouping),
      const Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(width: 509),
          Expanded(
            child: SidebarRootPage(child: LibraryMixScreen.allArtists()),
          ),
        ],
      ),
    ),
  );
  await _settle(tester);
  return player;
}

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 12; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

/// The 1 pt hairlines of the names and the albums, top to bottom.
Finder get _hairlines => find.byWidgetPredicate(
  (widget) =>
      widget is SizedBox && widget.height == 1 && widget.child is ColoredBox,
);

void main() {
  setUp(() {
    DesktopDoubleClick.reset();
    debugDesktopPlatformOverride = true;
  });
  tearDown(() => debugDesktopPlatformOverride = null);

  test('songs group under their album artist, A to Z', () {
    final groups = artistAlbumGroups(_songs, sort: 'a-z');
    expect([for (final group in groups) group.name], ['Ana', 'Bea']);
    expect(
      [for (final song in groups.first.items) song.trackName],
      ['Rain', 'Duet'],
    );
    expect(
      [for (final song in groups.last.items) song.trackName],
      ['Light', 'Glow'],
    );
  });

  test('all credits include album collaborators and guests once each', () {
    final groups = artistAlbumGroups(
      [
        _song('Pair', artist: 'Ana & Cleo', album: 'Pairs', track: 1),
        _song(
          'Guest',
          artist: 'Ana feat. Dan',
          album: 'Guests',
          track: 1,
          albumArtist: 'Ana, Cleo',
        ),
        _song('Solo', artist: 'Cleo', album: 'Solo', track: 1),
        _song('Group', artist: 'Simon & Garfunkel', album: 'Hits', track: 1),
      ],
      sort: 'a-z',
      grouping: LibraryArtistGrouping.all,
    );
    expect(
      {
        for (final group in groups)
          group.name: [for (final song in group.items) song.trackName],
      },
      {
        'Ana': ['Guest', 'Pair'],
        'Cleo': ['Guest', 'Pair', 'Solo'],
        'Dan': ['Guest'],
        'Simon & Garfunkel': ['Group'],
      },
    );
  });

  testWidgets('a song under two artists plays and selects once', (
    tester,
  ) async {
    final player = await _pumpPage(
      tester,
      grouping: LibraryArtistGrouping.all,
      songs: [
        _song('Pair', artist: 'Ana & Cleo', album: 'Pairs', track: 1),
        _song('Solo', artist: 'Cleo', album: 'Solo', track: 1),
      ],
    );
    // Ana's Pairs, then Cleo's Pairs; Solo is built when scrolled near.
    final tables = find.byType(SliverTrackTable);
    expect(tables, findsAtLeastNWidgets(2));

    // Opening the song under either artist starts there, and the queue
    // has it once, followed by the rest of the page.
    for (final table in [0, 1]) {
      tester.widget<SliverTrackTable>(tables.at(table)).onActivate('Pair');
      await _settle(tester);
      final (queue, index) = player.queues.removeLast();
      expect(queue, [
        'network://example/Pair.flac',
        'network://example/Solo.flac',
      ], reason: '$table');
      expect(index, 0, reason: '$table');
    }

    tester
        .widget<DesktopListScope>(find.byType(DesktopListScope))
        .onSelectAll!();
    await _settle(tester);
    final bar = tester.widget<LibraryTrackSelectionBar>(
      find.byType(LibraryTrackSelectionBar),
    );
    expect(bar.selectedCount, 2);
    expect(bar.allSelected, isTrue);
    expect(tester.takeException(), isNull);
  });

  testWidgets('each artist stacks a smaller name, a hairline and albums', (
    tester,
  ) async {
    final player = await _pumpPage(tester);

    // A 24 pt name 13.5 pt under the toolbar, with no count under it.
    final ana = find.text('Ana');
    expect(tester.widget<Text>(ana).style?.fontSize, 24);
    expect(tester.widget<Text>(ana).style?.fontWeight, FontWeight.w700);
    expect(tester.getRect(ana).left, 549);
    expect(tester.getRect(ana).top, 65.5);
    expect(tester.getSize(ana).height, 29);
    expect(find.textContaining('songs'), findsNothing);

    // Its hairline at y 109, the albums 30 pt under it.
    expect(
      tester.getRect(_hairlines.first),
      const Rect.fromLTRB(549, 109, 1370, 110),
    );
    final covers = find.byType(LibraryBrowseArtwork);
    expect(
      tester.getRect(covers.first),
      const Rect.fromLTWH(539, 140, 240, 240),
    );

    // The next artist 48.5 pt under the album gap, its hairline at y 512.
    final bea = find.text('Bea');
    expect(tester.getRect(bea).top, 140 + 240 + 40 + 48.5);
    expect(tester.getRect(_hairlines.at(2)).top, 512);

    // Play beside a name plays that artist alone.
    await tester.tap(findByTooltip('Play').at(1));
    await _settle(tester);
    final (queue, start) = player.queues.single;
    expect(queue, [
      'network://example/Light.flac',
      'network://example/Glow.flac',
    ]);
    expect(start, 0);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a long Library builds its albums as they scroll near', (
    tester,
  ) async {
    await _pumpPage(
      tester,
      songs: [
        for (var i = 10; i < 70; i++)
          _song('Song $i', artist: 'Artist $i', album: 'Album $i', track: 1),
      ],
    );
    expect(find.byType(LibraryBrowseArtwork).evaluate().length, lessThan(6));
    expect(find.text('Artist 40'), findsNothing);

    await tester.scrollUntilVisible(
      find.text('Artist 40'),
      500,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('Artist 40'), findsOneWidget);
    expect(find.byType(LibraryBrowseArtwork).evaluate().length, lessThan(30));
    expect(tester.takeException(), isNull);
  });

  testWidgets('the artist list starts with All Artists, shown at first', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1400, 887);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      _app(
        _overrides(_Player()),
        MornyeLibraryScreen(
          page: MornyeLibraryPage.artists,
          onOpenSection: (_) {},
        ),
      ),
    );
    await _settle(tester);

    final all = find.text('All Artists');
    expect(all, findsOneWidget);
    expect(find.byIcon(CupertinoIcons.music_mic), findsOneWidget);
    // The first row, over the artists' 54 pt rows.
    expect(
      tester.getTopLeft(all).dy,
      lessThan(tester.getTopLeft(find.text('Ana').first).dy),
    );
    expect(find.byType(LibraryArtistScreen), findsNothing);
    expect(
      tester.widget<LibraryMixScreen>(find.byType(LibraryMixScreen)).allArtists,
      isTrue,
    );

    // A click on an artist shows that artist; All Artists comes back.
    await tester.tap(find.text('Bea').first);
    await _settle(tester);
    expect(
      tester
          .widget<LibraryArtistScreen>(find.byType(LibraryArtistScreen))
          .artist,
      'Bea',
    );
    await tester.tap(all);
    await _settle(tester);
    expect(find.byType(LibraryArtistScreen), findsNothing);

    // Open in a name's More menu shows that artist too.
    final more = const DefaultMaterialLocalizations().showMenuTooltip;
    await tester.tap(findByTooltip(more).first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Open').last);
    await _settle(tester);
    expect(
      tester
          .widget<LibraryArtistScreen>(find.byType(LibraryArtistScreen))
          .artist,
      'Ana',
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('the shown row turns accent with the keyboard and arrows move '
      'it', (tester) async {
    tester.view.physicalSize = const Size(1400, 887);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      _app(
        _overrides(_Player()),
        MornyeLibraryScreen(
          page: MornyeLibraryPage.artists,
          onOpenSection: (_) {},
        ),
      ),
    );
    await _settle(tester);
    final scheme = Theme.of(
      tester.element(find.text('All Artists')),
    ).colorScheme;
    final gray = Color.alphaBlend(
      scheme.onSurface.withValues(alpha: 0.12),
      scheme.surface,
    );

    // The shown row's rounded fill, found from a row's text.
    Color? fillOf(String row) {
      final fill = find.descendant(
        of: find.ancestor(
          of: find.text(row).first,
          matching: find.byType(Stack),
        ),
        matching: find.byWidgetPredicate(
          (widget) =>
              widget is DecoratedBox &&
              widget.decoration is BoxDecoration &&
              (widget.decoration as BoxDecoration).borderRadius ==
                  BorderRadius.circular(7),
        ),
      );
      if (fill.evaluate().isEmpty) return null;
      return (tester.widget<DecoratedBox>(fill.first).decoration
              as BoxDecoration)
          .color;
    }

    // Gray until a click in the list gives it the keyboard.
    expect(fillOf('All Artists'), gray);
    await tester.tap(find.text('Ana').first);
    await _settle(tester);
    expect(fillOf('Ana'), albumRowSelectionColor(scheme));

    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await _settle(tester);
    expect(
      tester
          .widget<LibraryArtistScreen>(find.byType(LibraryArtistScreen))
          .artist,
      'Bea',
    );
    // Up stops at All Artists.
    for (var i = 0; i < 3; i++) {
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
    }
    await _settle(tester);
    expect(find.byType(LibraryArtistScreen), findsNothing);
    expect(fillOf('All Artists'), albumRowSelectionColor(scheme));

    // A click in the pane takes the keyboard there and grays the row.
    await tester.tapAt(const Offset(1100, 600));
    await _settle(tester);
    expect(fillOf('All Artists'), gray);
    expect(tester.takeException(), isNull);
  });

  testWidgets('the Material style lists only the artists', (tester) async {
    tester.view.physicalSize = const Size(1400, 887);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      _app(
        _overrides(_Player()),
        MornyeLibraryScreen(
          page: MornyeLibraryPage.artists,
          onOpenSection: (_) {},
        ),
        mornye: false,
      ),
    );
    await _settle(tester);
    expect(find.text('All Artists'), findsNothing);
    expect(
      tester
          .widget<LibraryArtistScreen>(find.byType(LibraryArtistScreen))
          .artist,
      'Ana',
    );
    expect(tester.takeException(), isNull);
  });
}
