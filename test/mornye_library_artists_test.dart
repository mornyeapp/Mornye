import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/models/library_database_models.dart';
import 'package:mornye/models/settings.dart';
import 'package:mornye/models/unified_library_item.dart';
import 'package:mornye/providers/artist_picture_provider.dart';
import 'package:mornye/providers/download_history_provider.dart';
import 'package:mornye/providers/library_artist_provider.dart';
import 'package:mornye/providers/library_artist_songs_provider.dart';
import 'package:mornye/providers/library_browse_provider.dart';
import 'package:mornye/providers/library_collections_provider.dart';
import 'package:mornye/providers/music_player_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/screens/library_mix_screen.dart';
import 'package:mornye/screens/mornye_library_artist_page.dart';
import 'package:mornye/screens/mornye_library_artists_screen.dart';
import 'package:mornye/services/playable_media.dart' show PlayableMedia;
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/widgets/desktop/desktop_selection.dart';
import 'package:mornye/widgets/mornye_artist_page_parts.dart';
import 'package:mornye/widgets/mornye_letter_index.dart';
import 'package:mornye/widgets/mornye_section_list.dart';
import 'package:mornye/widgets/mornye_tablet_scope.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/fixed_settings.dart';
import 'support/tooltip_finder.dart';

/// Keeps the chosen orders in memory only.
class _Settings extends FixedSettingsNotifier {
  _Settings(super.initial);

  @override
  void setLibraryArtistSort(String sort) =>
      state = state.copyWith(libraryArtistSort: sort);

  @override
  void setLibraryArtistAlbumSort(String sort) =>
      state = state.copyWith(libraryArtistAlbumSort: sort);
}

class _History extends DownloadHistoryNotifier {
  @override
  DownloadHistoryState build() => DownloadHistoryState();
}

/// Favorite artists in memory only.
class _Collections extends LibraryCollectionsNotifier {
  _Collections(this.names);

  final List<String> names;

  static CollectionArtistEntry _entry(String name) => CollectionArtistEntry(
    key: name,
    artistId: CollectionArtistEntry.idByName(name),
    providerId: null,
    name: name,
    addedAt: DateTime(2026, 12, 1),
  );

  @override
  LibraryCollectionsState build() => LibraryCollectionsState(
    isLoaded: true,
    favoriteArtists: [for (final name in names) _entry(name)],
  );

  @override
  Future<bool> toggleFavoriteArtist({
    required String artistId,
    required String? providerId,
    required String name,
    String? imageUrl,
  }) async {
    state = state.copyWith(
      favoriteArtists: [...state.favoriteArtists, _entry(name)],
    );
    return true;
  }

  @override
  Future<void> removeFavoriteArtist(String key) async => state = state.copyWith(
    favoriteArtists: [
      for (final entry in state.favoriteArtists)
        if (entry.key != key) entry,
    ],
  );
}

class _Player implements MusicPlayerController {
  final queues = <(List<String>, int)>[];
  final shuffles = <bool>[];

  @override
  Future<void> playAll(
    List<PlayableMedia> items, {
    int initialIndex = 0,
    Duration? initialPosition,
  }) async => queues.add((
    [
      for (final media in items)
        media.source.split('/').last.replaceAll('.flac', ''),
    ],
    initialIndex,
  ));

  @override
  Future<void> setShuffle(bool enabled) async => shuffles.add(enabled);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

UnifiedLibraryItem _song(
  String title,
  String album,
  int track, {
  required String year,
  String artist = 'Mira Solen',
  String albumArtist = 'Mira Solen',
}) => UnifiedLibraryItem.fromLocalLibrary(
  LocalLibraryItem(
    id: title,
    trackName: title,
    artistName: artist,
    albumArtist: albumArtist,
    albumName: album,
    // Network songs need no file on disk to play.
    filePath: 'network://example/$title.flac',
    trackNumber: track,
    discNumber: 1,
    duration: 180,
    releaseDate: year,
    scannedAt: DateTime(2026, 11, 30),
  ),
);

final _songs = [
  _song('Tide', 'Paper Moons', 1, year: '2026'),
  _song('Ember', 'Paper Moons', 2, year: '2026'),
  _song('Harbor', 'Kite Season', 1, year: '2021'),
  _song('Lantern', 'Kite Season', 2, year: '2021'),
  _song(
    'Duet',
    'Petrichor',
    3,
    year: '2024',
    artist: 'Hana Mori, Mira Solen',
    albumArtist: 'Hana Mori',
  ),
];

const _names = [
  'Aurora Lane',
  'Blue Harbour',
  'Cass Verne',
  'Daon',
  'Elio Marsh',
  'Hana Mori',
  'The Lantern Club',
  'Mira Solen',
  'Okami Drive',
  'Paloma West',
  'Rue Anders',
  'Vera Lindqvist',
];

LibraryBrowseEntry _artist(int index) => LibraryBrowseEntry(
  source: 'local',
  key: _names[index].toLowerCase(),
  name: _names[index],
  artist: _names[index],
  samplePath: '',
  trackCount: _names[index] == 'Mira Solen' ? 4 : 20 - index,
  albumCount: _names[index] == 'Mira Solen' ? 2 : 1,
  // The last name came last.
  addedAt: DateTime(2026, 1, index + 1),
);

const _phone = Size(411, 923);
const _tablet = Size(1067, 667);
const _computer = Size(1300, 850);

class _CountingScaler extends TextScaler {
  const _CountingScaler(this.onScale);

  final VoidCallback onScale;

  @override
  double get textScaleFactor => 1.3;

  @override
  double scale(double fontSize) {
    onScale();
    return fontSize * 1.3;
  }
}

class _CountedArtist extends LibraryBrowseEntry {
  _CountedArtist(String title)
    : super(
        source: 'local',
        key: title,
        name: title,
        artist: title,
        samplePath: '',
        trackCount: 1,
      );

  int reads = 0;

  @override
  String get artist {
    reads++;
    return super.artist;
  }
}

Future<(_Player, ProviderContainer)> _pump(
  WidgetTester tester,
  Size size, {
  List<String> favorites = const [],
  List<LibraryBrowseEntry>? artists,
  bool played = true,
  Widget? home,
}) async {
  SharedPreferences.setMockInitialValues({});
  debugDesktopPlatformOverride = size == _computer;
  addTearDown(() => debugDesktopPlatformOverride = null);
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final player = _Player();
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        settingsProvider.overrideWith(
          () => _Settings(const AppSettings(listeningStatisticsEnabled: false)),
        ),
        downloadHistoryProvider.overrideWith(_History.new),
        libraryCollectionsProvider.overrideWith(() => _Collections(favorites)),
        libraryBrowsePageLoaderProvider.overrideWithValue(
          (request) async => LibraryBrowsePage(
            artists ?? [for (var i = 0; i < _names.length; i++) _artist(i)],
          ),
        ),
        libraryArtistPictureProvider.overrideWith((ref, artist) async => null),
        libraryArtistSongsProvider.overrideWith(
          (ref, artist) async => artist == 'Mira Solen' ? _songs : const [],
        ),
        libraryArtistPlaysProvider.overrideWith(
          (ref, artist) async => played
              ? {
                  ('lantern', 'kite season'): 9,
                  ('ember', 'paper moons'): 5,
                  ('duet', 'petrichor'): 2,
                }
              : const {},
        ),
        libraryAllSongsProvider.overrideWith((ref) async => _songs),
        currentMediaItemProvider.overrideWithBuild(
          (ref, notifier) => const Stream.empty(),
        ),
        playbackPlayingProvider.overrideWith((ref) => false),
        musicPlayerControllerProvider.overrideWithValue(player),
      ],
      child: MaterialApp(
        theme: MornyeTheme.build(Brightness.dark),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: home ?? const Scaffold(body: MornyeLibraryArtistsScreen()),
      ),
    ),
  );
  await _settle(tester);
  return (
    player,
    ProviderScope.containerOf(tester.element(find.byType(Scaffold).first)),
  );
}

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 14; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

/// A row's ink lies over its text, so taps go by position.
Future<void> _tap(WidgetTester tester, Finder finder) async {
  await tester.tapAt(tester.getCenter(finder));
  await _settle(tester);
}

Finder get _list => find.byKey(const ValueKey('artist-rows'));
Finder _row(String name) =>
    find.descendant(of: _list, matching: find.text(name));
Finder get _page => find.byType(MornyeLibraryArtistPage);
Finder _onPage(String text) =>
    find.descendant(of: _page, matching: find.text(text));
Finder _button(String tooltip) =>
    find.descendant(of: _page, matching: findByTooltip(tooltip)).first;

String get _more => const DefaultMaterialLocalizations().showMenuTooltip;
String get _back => const DefaultMaterialLocalizations().backButtonTooltip;

Future<void> _openMira(WidgetTester tester) async {
  await tester.scrollUntilVisible(
    _row('Mira Solen'),
    120,
    scrollable: find
        .descendant(
          of: find.byType(MornyeLibraryArtistsScreen),
          matching: find.byWidgetPredicate(
            (widget) =>
                widget is Scrollable &&
                widget.axisDirection == AxisDirection.down,
          ),
        )
        .first,
  );
  await _settle(tester);
  await _tap(tester, _row('Mira Solen'));
}

Future<void> _choose(WidgetTester tester, Finder button, String label) async {
  await _tap(tester, button);
  await _tap(tester, find.text(label).last);
}

void main() {
  setUp(DesktopDoubleClick.reset);

  test('All Artists and the gap after favorites keep their own heights', () {
    const layout = MornyeSectionLayout(
      starts: [1, 4],
      rows: 6,
      row: 48,
      header: 34,
      lastHeader: 12,
    );
    const heights = [48, 34, 48, 48, 48, 12, 48, 48];
    var offset = 0.0;
    for (final (index, height) in heights.indexed) {
      expect(layout.offsetOf(index), offset);
      expect(layout.indexAt(offset), index);
      offset += height;
      expect(layout.indexAt(offset - .1), index);
    }
    expect(layout.extent, offset);
    expect(layout.offsetOfLetter(0), 48);
    expect(layout.offsetOfLetter(1), 226);
  });

  testWidgets('a phone lists artists by letter under the favorites', (
    tester,
  ) async {
    await _pump(tester, _phone, favorites: const ['daon', 'Vera Lindqvist']);

    expect(find.text('Favorites'), findsOneWidget);
    // On the shelf and once more under D; Vera's own row is further down.
    expect(find.text('Daon'), findsNWidgets(2));
    expect(find.text('Vera Lindqvist'), findsOneWidget);
    for (final letter in ['A', 'B', 'C', 'D']) {
      expect(
        find.descendant(of: _list, matching: find.text(letter)),
        findsOneWidget,
      );
    }
    expect(find.text('1 album, 20 songs'), findsOneWidget);
    expect(_page, findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('the search finds names, and nothing says so', (tester) async {
    await _pump(tester, _phone, favorites: const ['Daon']);
    final field = find.byType(TextField);

    await tester.enterText(field, 'LANTERN');
    await _settle(tester);
    expect(find.text('The Lantern Club'), findsOneWidget);
    expect(find.text('Aurora Lane'), findsNothing);
    expect(find.text('Favorites'), findsNothing);

    await tester.enterText(field, 'zzz');
    await _settle(tester);
    expect(find.text('The Lantern Club'), findsNothing);
    expect(_list, findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('typing does not reread the whole artist list', (tester) async {
    final names = [
      for (var i = 0; i < 2500; i++) _CountedArtist('Music $i'),
      _CountedArtist('The Lantern Club'),
    ];
    await _pump(tester, _phone, artists: names);
    for (final artist in names) {
      artist.reads = 0;
    }
    for (final query in ['lan', 'lantern', 'THE LANTERN']) {
      await tester.enterText(find.byType(TextField), query);
      await _settle(tester);
      expect(find.text('The Lantern Club'), findsOneWidget);
    }
    final reads = names.fold<int>(0, (sum, entry) => sum + entry.reads);
    // Reading visible rows is fine. Unmatched rows stay out of the work.
    expect(reads, lessThan(100));
  });

  testWidgets('tablet resizing keeps the first artist without reordering', (
    tester,
  ) async {
    final names = [
      for (var i = 0; i < 2500; i++) _CountedArtist('Music $i'),
      _CountedArtist('Aurora Lane'),
    ];
    await _pump(tester, _tablet, artists: names);
    expect(_onPage('Aurora Lane'), findsWidgets);
    for (final artist in names) {
      artist.reads = 0;
    }
    for (var step = 1; step <= 8; step++) {
      tester.view.physicalSize = Size(_tablet.width - step * 6, _tablet.height);
      await tester.pump(const Duration(microseconds: 8333));
    }
    expect(_onPage('Aurora Lane'), findsWidgets);
    final reads = names.fold<int>(0, (sum, entry) => sum + entry.reads);
    expect(reads, lessThan(1000));
  });

  testWidgets('a new collection replaces the index while filtering', (
    tester,
  ) async {
    final names = [_CountedArtist('Lantern Club'), _CountedArtist('Music')];
    final (_, container) = await _pump(tester, _tablet, artists: names);
    expect(_onPage('Lantern Club'), findsWidgets);
    await tester.enterText(find.byType(TextField).first, 'Lan');
    await _settle(tester);
    expect(_row('Lantern Club'), findsOneWidget);
    await _choose(tester, findByTooltip('Sort Results'), 'Most Songs');
    expect(_row('Lantern Club'), findsOneWidget);
    expect(_row('Music'), findsNothing);
    names
      ..clear()
      ..add(_CountedArtist('Lane North'))
      ..add(_CountedArtist('Music'));
    container.invalidate(libraryBrowseProvider);
    await _settle(tester);
    expect(find.text('Lantern Club'), findsNothing);
    expect(_onPage('Lane North'), findsWidgets);
    expect(_row('Lane North'), findsOneWidget);
    expect(_row('Music'), findsNothing);
    await tester.enterText(find.byType(TextField).first, 'Music');
    await _settle(tester);
    expect(_row('Lane North'), findsNothing);
    expect(_row('Music'), findsOneWidget);
  });

  testWidgets('the list orders by songs and by newest music, without letters', (
    tester,
  ) async {
    final (_, container) = await _pump(tester, _phone);
    double top(String name) => tester.getTopLeft(_row(name)).dy;

    await _choose(tester, findByTooltip('Sort Results'), 'Most Songs');
    expect(container.read(settingsProvider).libraryArtistSort, 'songs');
    expect(top('Aurora Lane'), lessThan(top('Blue Harbour')));
    expect(find.descendant(of: _list, matching: find.text('A')), findsNothing);
    expect(find.byType(MornyeLetterIndex), findsNothing);

    await _choose(tester, findByTooltip('Sort Results'), 'Recently Added');
    expect(container.read(settingsProvider).libraryArtistSort, 'latest');
    expect(top('Vera Lindqvist'), lessThan(top('Rue Anders')));
    expect(tester.takeException(), isNull);
  });

  testWidgets('a letter brings its artists to the top', (tester) async {
    await _pump(tester, _tablet);
    final index = tester.getRect(find.byType(MornyeLetterIndex));
    // The column of 27 letters is centered in its room.
    const line = 16.0;
    final first = index.center.dy - 27 * line / 2;

    // Nothing starts with G, so the next letter comes: H.
    await tester.tapAt(Offset(index.center.dx, first + 6.5 * line));
    await _settle(tester);
    final heading = tester.getTopLeft(
      find.descendant(of: _list, matching: find.text('H')),
    );
    expect(heading.dy, lessThan(120));
    expect(tester.takeException(), isNull);
  });

  testWidgets('a far letter skips measuring intervening artist rows', (
    tester,
  ) async {
    var scales = 0;
    final scaler = _CountingScaler(() => scales++);
    await _pump(
      tester,
      _tablet,
      artists: [
        for (var i = 0; i < 2500; i++) _CountedArtist('Music $i'),
        for (var i = 0; i < 40; i++) _CountedArtist('Zinnia $i'),
      ],
      favorites: const ['Music 1', 'Zinnia 2'],
      home: Builder(
        builder: (context) => MediaQuery(
          data: MediaQuery.of(context).copyWith(textScaler: scaler),
          child: const Scaffold(body: MornyeLibraryArtistsScreen()),
        ),
      ),
    );
    final index = tester.widget<MornyeLetterIndex>(
      find.byType(MornyeLetterIndex),
    );
    scales = 0;
    index.onLetter('Z');
    await tester.pump(const Duration(microseconds: 8333));
    expect(scales, lessThan(1000));
    expect(_row('Zinnia 0'), findsOneWidget);
    expect(tester.getTopLeft(_row('Z')).dy, lessThan(120));
    index.onLetter('M');
    await tester.pump(const Duration(microseconds: 8333));
    expect(_row('Music 0'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a phone opens an artist out of the list and closes back to it', (
    tester,
  ) async {
    await _pump(tester, _phone);
    await _openMira(tester);

    expect(_page, findsOneWidget);
    expect(_onPage('Newest Album'), findsOneWidget);
    expect(_onPage('Paper Moons'), findsWidgets);
    expect(_onPage('2026 · 2 songs'), findsOneWidget);
    expect(_onPage('Most Played'), findsOneWidget);

    await _tap(tester, _button(_back));
    expect(_page, findsNothing);
    expect(_row('Mira Solen'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a scrolled picture ends on a whole pixel, without a line', (
    tester,
  ) async {
    await _pump(tester, _phone);
    await _openMira(tester);
    final page = find.descendant(
      of: _page,
      matching: find.byWidgetPredicate(
        (widget) =>
            widget is Scrollable && widget.axisDirection == AxisDirection.down,
      ),
    );
    final picture = find
        .descendant(of: _page, matching: find.byType(ClipRRect))
        .first;
    final ratio = tester.view.devicePixelRatio;
    final position = tester.state<ScrollableState>(page.first).position;
    for (final offset in const [0.0, 1.3, 7.7, 33.1, 80.9]) {
      position.jumpTo(offset);
      await tester.pump();
      final end = tester.getRect(picture).bottom * ratio;
      expect(end, moreOrLessEquals(end.roundToDouble(), epsilon: 0.001));
    }
    expect(tester.getRect(picture).top, lessThan(-30));
  });

  testWidgets('the list stands still until the page grows out of it', (
    tester,
  ) async {
    await _pump(tester, _phone);
    final place = tester.getTopLeft(_row('Blue Harbour'));
    await tester.tapAt(tester.getCenter(_row('Blue Harbour')));
    // The page's first frame is laid out unseen.
    await tester.pump();
    expect(
      find.byType(MornyeLibraryArtistPage, skipOffstage: false),
      findsOneWidget,
    );
    expect(tester.getTopLeft(_row('Blue Harbour')), place);
    await _settle(tester);
    expect(_page, findsOneWidget);
  });

  testWidgets('the page plays the most played songs first, or from one', (
    tester,
  ) async {
    final (player, _) = await _pump(tester, _phone);
    await _openMira(tester);
    const order = ['Lantern', 'Ember', 'Duet', 'Tide', 'Harbor'];

    await _tap(tester, _button('Play'));
    expect(player.queues.single.$1, order);
    expect(player.queues.single.$2, 0);
    expect(player.shuffles.last, isFalse);

    await _tap(tester, _button('Shuffle'));
    expect(player.queues.last.$1, order);
    expect(player.shuffles.last, isTrue);

    final song = find.descendant(
      of: find.byType(ArtistSongRow),
      matching: find.text('Duet'),
    );
    await tester.scrollUntilVisible(
      song,
      80,
      scrollable: find.descendant(
        of: _page,
        matching: find.byWidgetPredicate(
          (widget) =>
              widget is Scrollable &&
              widget.axisDirection == AxisDirection.down,
        ),
      ),
    );
    await _settle(tester);
    await _tap(tester, song);
    expect(player.queues.last.$1, order);
    expect(player.queues.last.$2, 2);
    expect(tester.takeException(), isNull);
  });

  testWidgets('without plays the songs follow the albums', (tester) async {
    final (player, _) = await _pump(tester, _phone, played: false);
    await _openMira(tester);
    expect(_onPage('Most Played'), findsNothing);
    expect(_onPage('Songs'), findsOneWidget);
    await _tap(tester, _button('Play'));
    expect(player.queues.single.$1, [
      'Tide',
      'Ember',
      'Harbor',
      'Lantern',
      'Duet',
    ]);
  });

  testWidgets('the star makes a favorite and takes it back', (tester) async {
    final (_, container) = await _pump(tester, _phone);
    await _openMira(tester);
    Set<String> favorites() => container.read(favoriteArtistNamesProvider);

    await _tap(tester, _button('Add to Favorite Artists'));
    expect(favorites(), {'mira solen'});
    await _tap(tester, _button('Remove from Favorite Artists'));
    expect(favorites(), isEmpty);
    await tester.pump(const Duration(seconds: 5));
    expect(tester.takeException(), isNull);
  });

  testWidgets('More orders the albums, and Appears On keeps others\' apart', (
    tester,
  ) async {
    final (_, container) = await _pump(tester, _tablet);
    await _openMira(tester);
    final page = find.descendant(
      of: _page,
      matching: find.byWidgetPredicate(
        (widget) =>
            widget is Scrollable && widget.axisDirection == AxisDirection.down,
      ),
    );
    Finder tile(String album) => find.descendant(
      of: find.byType(ArtistAlbumTile),
      matching: find.text(album),
    );
    await tester.drag(page, const Offset(0, -700));
    await _settle(tester);
    expect(
      tester.getCenter(tile('Paper Moons')).dx,
      lessThan(tester.getCenter(tile('Kite Season')).dx),
    );
    expect(_onPage('Appears On'), findsOneWidget);
    expect(tile('Petrichor'), findsOneWidget);
    expect(_onPage('4 songs, 12 min'), findsOneWidget);

    // The bar's button lies over the songs and their own.
    final more = find.descendant(of: _page, matching: findByTooltip(_more));
    await _tap(tester, more.last);
    await _tap(tester, find.text('Sort Albums'));
    await _tap(tester, find.text('Year (Oldest first)'));
    expect(container.read(settingsProvider).libraryArtistAlbumSort, 'year-asc');
    expect(
      tester.getCenter(tile('Kite Season')).dx,
      lessThan(tester.getCenter(tile('Paper Moons')).dx),
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('the chevron opens every song, ready to search', (tester) async {
    await _pump(tester, _phone);
    await _openMira(tester);
    await _tap(tester, _button('Find in Mira Solen'));

    expect(find.byType(LibraryMixScreen), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'petri');
    await _settle(tester);
    expect(find.text('Duet'), findsOneWidget);
    expect(find.text('Lantern'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  for (final (name, size) in [('tablet', _tablet), ('computer', _computer)]) {
    testWidgets('a $name gives a chosen artist the whole pane, and Back '
        'brings the list to where it was', (tester) async {
      await _pump(tester, size);
      await _openMira(tester);

      // Only the page is left.
      expect(tester.getRect(_page), Offset.zero & size);
      expect(_row('Mira Solen'), findsNothing);

      await _tap(tester, _button(_back));
      expect(tester.getRect(_page).left, greaterThan(200));
      expect(tester.getRect(_page).right, size.width);
      // A screen reader is left with the list's Back too.
      expect(
        find.semantics.byPredicate((node) => node.tooltip == _back),
        findsOne,
      );
      final row = tester.getRect(_row('Mira Solen'));
      expect(row.top, inInclusiveRange(60, size.height));

      // The picture beside the list takes the pane too.
      await tester.tapAt(Offset(size.width * 0.75, size.height * 0.2));
      await _settle(tester);
      expect(tester.getRect(_page), Offset.zero & size);

      // The system's Back, or Esc on a computer, closes the page first.
      if (size == _computer) {
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      } else {
        await tester.binding.handlePopRoute();
      }
      await _settle(tester);
      expect(tester.getRect(_page).left, greaterThan(200));
      expect(tester.takeException(), isNull);
    });
  }

  group('under a tablet\'s tabs', () {
    Future<void> pump(
      WidgetTester tester, {
      double bar = 407,
      bool sidebar = false,
    }) async {
      const inset = 50.0;
      final page = Size(_tablet.width - (sidebar ? 260 : 0), _tablet.height);
      await _pump(
        tester,
        _tablet,
        home: Align(
          alignment: AlignmentDirectional.centerEnd,
          child: SizedBox.fromSize(
            size: page,
            child: MediaQuery(
              data: MediaQueryData(size: page),
              child: MornyeTabletScope(
                width: _tablet.width,
                barWidth: sidebar ? null : bar,
                rootInset: sidebar ? 0 : inset,
                besideSidebar: sidebar,
                child: const Scaffold(body: MornyeLibraryArtistsScreen()),
              ),
            ),
          ),
        ),
      );
    }

    double rowOf(WidgetTester tester) => tester
        .getCenter(
          find.descendant(
            of: find.byType(MornyeLibraryArtistsScreen),
            matching: findByTooltip('Sort Results'),
          ),
        )
        .dy;

    testWidgets('the list shares their row unless they reach over it', (
      tester,
    ) async {
      await pump(tester);
      expect(rowOf(tester), kToolbarHeight / 2);
      expect(tester.getRect(_page).left, 300);

      // The list gives up what they lack by a little.
      await pump(tester, bar: 500);
      expect(rowOf(tester), kToolbarHeight / 2);
      expect(tester.getRect(_page).left, (_tablet.width - 500) / 2 - 8);

      await pump(tester, bar: 560);
      expect(rowOf(tester), kToolbarHeight / 2 + 50);
      expect(tester.getRect(_page).left, 300);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a scrolled page has its name before them', (tester) async {
      await pump(tester);
      await _openMira(tester);
      await tester.drag(_page, const Offset(0, -500));
      await _settle(tester);

      final name = _onPage('Mira Solen').last;
      expect(tester.getTopLeft(name).dy, lessThan(kToolbarHeight));
      expect(tester.getTopRight(name).dx, lessThan((_tablet.width - 407) / 2));
    });

    testWidgets('the sidebar leaves the page beside the list', (tester) async {
      await pump(tester, sidebar: true);
      expect(_page, findsOneWidget);
      expect(tester.getSize(_page).width, _tablet.width - 260 - 300);
      expect(tester.takeException(), isNull);
    });
  });

  testWidgets('a computer plays an album\'s songs with a double click', (
    tester,
  ) async {
    final (player, _) = await _pump(tester, _computer);
    await _openMira(tester);
    final song = find.descendant(of: _page, matching: find.text('Harbor')).last;
    await tester.ensureVisible(song);
    await _settle(tester);
    for (var i = 0; i < 2; i++) {
      final mouse = await tester.startGesture(
        tester.getCenter(song),
        kind: PointerDeviceKind.mouse,
      );
      await mouse.up();
      await tester.pump(const Duration(milliseconds: 50));
    }
    await _settle(tester);
    // The albums as shown, newest first.
    expect(player.queues.single.$1, ['Tide', 'Ember', 'Harbor', 'Lantern']);
    expect(player.queues.single.$2, 2);
    expect(tester.takeException(), isNull);
  });

  testWidgets('typing in a computer\'s field brings the list back', (
    tester,
  ) async {
    await _pump(tester, _computer);
    await _openMira(tester);
    expect(tester.getRect(_page), Offset.zero & _computer);

    await tester.enterText(find.byType(TextField), 'daon');
    await _settle(tester);
    expect(tester.getRect(_page).left, greaterThan(200));
    expect(_row('Daon'), findsOneWidget);
    expect(_row('Aurora Lane'), findsNothing);
    final field = tester.state<EditableTextState>(find.byType(EditableText));
    expect(field.widget.focusNode.hasFocus, isTrue);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a small computer window shows the list or the page', (
    tester,
  ) async {
    tester.view.physicalSize = _computer;
    await _pump(tester, _computer);
    tester.view.physicalSize = const Size(720, 700);
    await _settle(tester);
    expect(_page, findsNothing);
    await _openMira(tester);
    expect(tester.getRect(_page), const Rect.fromLTWH(0, 0, 720, 700));
    await _tap(tester, _button(_back));
    expect(_page, findsNothing);
    expect(_row('Mira Solen'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('an artist opened from elsewhere has the page to itself', (
    tester,
  ) async {
    for (final size in [_phone, _tablet, _computer]) {
      await _pump(
        tester,
        size,
        home: const Scaffold(
          body: MornyeLibraryArtistPage(artist: 'Mira Solen'),
        ),
      );
      expect(tester.getRect(_page), Offset.zero & size);
      expect(_onPage('Most Played'), findsOneWidget);
      expect(tester.takeException(), isNull, reason: '$size');
      await tester.pumpWidget(const SizedBox());
      debugDesktopPlatformOverride = null;
    }
  });
}
