import 'package:flutter/gestures.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/models/library_database_models.dart';
import 'package:mornye/models/settings.dart';
import 'package:mornye/models/track.dart';
import 'package:mornye/models/unified_library_item.dart';
import 'package:mornye/providers/download_history_provider.dart';
import 'package:mornye/providers/library_artist_songs_provider.dart';
import 'package:mornye/providers/library_browse_provider.dart';
import 'package:mornye/providers/library_collections_provider.dart';
import 'package:mornye/providers/music_player_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/screens/library_artist_screen.dart';
import 'package:mornye/services/playable_media.dart' show PlayableMedia;
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/widgets/app_sliver_header.dart';
import 'package:mornye/widgets/collection_hero/album_row.dart';
import 'package:mornye/widgets/desktop/artist_album_sections.dart';
import 'package:mornye/widgets/desktop/desktop_selection.dart';
import 'package:mornye/widgets/desktop/track_table.dart';
import 'package:mornye/screens/mornye_library_screen.dart';

import 'support/fixed_settings.dart';
import 'support/tooltip_finder.dart';

/// Keeps the chosen view and album order in memory only.
class _Settings extends FixedSettingsNotifier {
  _Settings(super.initial);

  @override
  void setLibraryArtistShowsSongs(bool songs) =>
      state = state.copyWith(libraryArtistShowsSongs: songs);

  @override
  void setLibraryAlbumSortMode(String mode) =>
      state = state.copyWith(libraryAlbumSortMode: mode);
}

class _History extends DownloadHistoryNotifier {
  @override
  DownloadHistoryState build() => DownloadHistoryState();
}

/// No loved songs; a star click is recorded, not stored.
class _Collections extends LibraryCollectionsNotifier {
  final toggled = <String>[];

  @override
  LibraryCollectionsState build() => LibraryCollectionsState(isLoaded: true);

  @override
  Future<bool> toggleLoved(Track track) async {
    toggled.add(track.name);
    return true;
  }
}

late _Collections _collections;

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
  required String album,
  required int track,
  required String genre,
  required String date,
  int duration = 200,
}) => UnifiedLibraryItem.fromLocalLibrary(
  LocalLibraryItem(
    id: title,
    trackName: title,
    artistName: 'Ana',
    albumName: album,
    // Network songs need no file on disk to play.
    filePath: 'network://example/$title.flac',
    trackNumber: track,
    discNumber: 1,
    duration: duration,
    releaseDate: date,
    genre: genre,
    scannedAt: DateTime(2026, 11, 30),
  ),
);

final _songs = [
  _song('Morning', album: 'First Light', track: 5, genre: 'Pop', date: '2018'),
  _song('Dawn', album: 'First Light', track: 2, genre: 'Pop', date: '2018'),
  _song(
    'Tide',
    album: 'Second Wind',
    track: 1,
    genre: 'Jazz',
    date: '2021-03-04',
    duration: 251,
  ),
];

/// The artist page in a [width] x 887 window, beside a 508 pt list and its
/// 1 pt border, as the desktop Artists split lays it out.
Future<(_Player, ProviderContainer)> _pump(
  WidgetTester tester, {
  bool mornye = true,
  String sort = 'a-z',
  double width = 1400,
}) async {
  tester.view.physicalSize = Size(width, 887);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final player = _Player();
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        settingsProvider.overrideWith(
          () => _Settings(
            AppSettings(
              listeningStatisticsEnabled: false,
              libraryAlbumSortMode: sort,
            ),
          ),
        ),
        downloadHistoryProvider.overrideWith(_History.new),
        libraryCollectionsProvider.overrideWith(
          () => _collections = _Collections(),
        ),
        libraryBrowsePageLoaderProvider.overrideWithValue(
          (request) async => const LibraryBrowsePage([
            LibraryBrowseEntry(
              source: 'local',
              key: 'first light|ana',
              name: 'First Light',
              artist: 'Ana',
              samplePath: '',
              trackCount: 2,
            ),
          ]),
        ),
        libraryArtistSongsProvider.overrideWith((ref, artist) async => _songs),
        currentMediaItemProvider.overrideWithBuild(
          (ref, notifier) => const Stream.empty(),
        ),
        playbackPlayingProvider.overrideWith((ref) => false),
        musicPlayerControllerProvider.overrideWithValue(player),
      ],
      child: MaterialApp(
        theme: mornye ? MornyeTheme.build(Brightness.dark) : AppTheme.dark(),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const SizedBox(width: 509),
              Expanded(
                child: SidebarRootPage(
                  child: LibraryArtistScreen(
                    artist: 'Ana',
                    embedded: true,
                    toolbarSearch: const SizedBox(
                      key: ValueKey('toolbar-search'),
                      width: 220,
                      height: 30,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );
  await _settle(tester);
  return (
    player,
    ProviderScope.containerOf(tester.element(find.byType(LibraryArtistScreen))),
  );
}

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 12; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

Future<void> _click(WidgetTester tester, Finder finder) => tester
    .startGesture(tester.getCenter(finder), kind: PointerDeviceKind.mouse)
    .then((gesture) => gesture.up());

Finder _row(String title) =>
    find.ancestor(of: find.text(title), matching: find.byType(InkWell)).first;

Finder _rowFill(String title) =>
    find.ancestor(of: find.text(title), matching: find.byType(Material)).first;

/// The 1 pt hairlines of the header and the albums, top to bottom.
Finder get _hairlines => find.byWidgetPredicate(
  (widget) =>
      widget is SizedBox && widget.height == 1 && widget.child is ColoredBox,
);

String get _more => const DefaultMaterialLocalizations().showMenuTooltip;

Finder _button(Finder tooltip) =>
    find.ancestor(of: tooltip, matching: find.byType(IconButton)).first;

void main() {
  setUp(() {
    DesktopDoubleClick.reset();
    debugDesktopPlatformOverride = true;
  });
  tearDown(() => debugDesktopPlatformOverride = null);

  testWidgets('the header sets the name, glyph buttons, hairline and count', (
    tester,
  ) async {
    await _pump(tester);

    // The toolbar keeps only its buttons: the name shows once, below it.
    final name = find.text('Ana');
    expect(name, findsOneWidget);
    final nameText = tester.widget<Text>(name);
    expect(nameText.style?.fontSize, 26);
    expect(nameText.style?.fontWeight, FontWeight.w700);
    expect(tester.getRect(name).left, 549);
    expect(tester.getRect(name).top, 76);
    expect(tester.getSize(name).height, 31);
    expect(find.byKey(const ValueKey('toolbar-search')), findsOneWidget);
    expect(tester.getCenter(findByTooltip('Sort Results')).dy, 26);

    // Play, Shuffle and More: 25 pt faint discs 36 pt apart, ending 32 pt
    // before the pane's end, centered at y 93.
    final play = _button(findByTooltip('Play'));
    final shuffle = _button(findByTooltip('Shuffle'));
    final more = _button(findByTooltip(_more).first);
    for (final button in [play, shuffle, more]) {
      expect(tester.getSize(button), const Size.square(25));
      expect(tester.getCenter(button).dy, 93);
    }
    expect(tester.getRect(more).right, 1400 - 32);
    expect(tester.getCenter(more).dx - tester.getCenter(shuffle).dx, 36);
    expect(tester.getCenter(shuffle).dx - tester.getCenter(play).dx, 36);

    // A hairline at y 116 from the name's start to 30 pt before the end,
    // then the album and song counts in 11 pt.
    expect(
      tester.getRect(_hairlines.first),
      const Rect.fromLTRB(549, 116, 1370, 117),
    );
    final count = find.text('2 albums, 3 songs');
    expect(tester.widget<Text>(count).style?.fontSize, 11);
    expect(tester.getRect(count).top, 125);
    expect(tester.takeException(), isNull);
  });

  testWidgets('each album sets its cover, heading and compact song rows', (
    tester,
  ) async {
    await _pump(tester);

    // A 240 pt cover 30 pt into the pane, under the header.
    final covers = find.byType(LibraryBrowseArtwork);
    expect(covers, findsNWidgets(2));
    expect(
      tester.getRect(covers.first),
      const Rect.fromLTWH(539, 176, 240, 240),
    );

    // The title in 18 pt bold beside it, genre and year under it, and the
    // album's More disc level with both, ending with the header's.
    final title = find.text('First Light');
    expect(tester.widget<Text>(title).style?.fontSize, 18);
    expect(tester.getRect(title).topLeft, const Offset(809, 176));
    final details = find.text('Pop · 2018');
    expect(tester.widget<Text>(details).style?.fontSize, 11);
    expect(tester.getRect(details).top, 211);
    final albumMore = _button(findByTooltip(_more).at(1));
    expect(tester.getRect(albumMore).right, 1400 - 32);
    expect(tester.getCenter(albumMore).dy, closeTo(200.5, 0.5));

    // A hairline at y 245 over the songs, which end 60 pt before the end.
    expect(
      tester.getRect(_hairlines.at(1)),
      const Rect.fromLTRB(809, 245, 1340, 246),
    );

    // Songs in track order, 54 pt rows right under the hairline, their fill
    // from 25 pt before the list: the number at the list's start in 13 pt,
    // the title 35 pt in, the duration 60 pt and More 24 pt from the end.
    expect(
      tester.getRect(_row('Dawn')),
      const Rect.fromLTWH(784, 246, 556, 54),
    );
    expect(tester.getRect(_row('Morning')).top, 300);
    expect(tester.getRect(find.text('2')).left, 809);
    expect(tester.widget<Text>(find.text('2')).style?.fontSize, 13);
    expect(tester.getRect(find.text('Dawn')).left, 844);
    // The box ends 59 pt from the end; the digits' ink 60.
    expect(tester.getRect(find.text('3:20').first).right, 1340 - 59);
    final rowMore = find.descendant(
      of: _row('Dawn'),
      matching: find.byType(IconButton),
    );
    expect(tester.getCenter(rowMore).dx, 1340 - 24);
    expect(tester.getSize(rowMore).height, 54);
    expect(find.text('Ana'), findsOneWidget);

    // The next album starts 40 pt under the taller of cover and songs.
    expect(tester.getRect(covers.at(1)).top, 416 + 40);
    expect(find.text('Jazz · 2021'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a pane under 780 pt stacks each album under a smaller cover', (
    tester,
  ) async {
    // A 741 pt pane, as the reference app has in a 1250 pt window.
    await _pump(tester, width: 1250);

    final covers = find.byType(LibraryBrowseArtwork);
    expect(
      tester.getRect(covers.first),
      const Rect.fromLTWH(539, 176, 117, 117),
    );
    // The heading 39 pt under the cover, from the cover's edge.
    final title = find.text('First Light');
    expect(tester.getRect(title).topLeft, const Offset(539, 332));
    expect(tester.getRect(find.text('Pop · 2018')).top, 367);
    final albumMore = _button(findByTooltip(_more).at(1));
    expect(tester.getRect(albumMore).right, 1250 - 32);
    expect(tester.getCenter(albumMore).dy, closeTo(356.5, 0.5));

    // The hairline and songs run from 30 pt in to 30 pt before the end.
    expect(
      tester.getRect(_hairlines.at(1)),
      const Rect.fromLTRB(539, 401, 1220, 402),
    );
    expect(
      tester.getRect(_row('Dawn')),
      const Rect.fromLTWH(514, 402, 706, 54),
    );
    expect(tester.getRect(find.text('2')).left, 539);
    expect(tester.getRect(find.text('Dawn')).left, 574);
    expect(tester.getRect(find.text('3:20').first).right, 1220 - 59);
    expect(
      tester
          .getCenter(
            find.descendant(
              of: _row('Dawn'),
              matching: find.byType(IconButton),
            ),
          )
          .dx,
      1220 - 24,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('albums follow the Library album order', (tester) async {
    await _pump(tester, sort: 'year-desc');

    expect(
      tester.getRect(find.text('Second Wind')).top,
      lessThan(tester.getRect(find.text('First Light')).top),
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('one row is marked across albums and a double click plays '
      'in the order shown', (tester) async {
    final (player, _) = await _pump(tester);
    final scheme = Theme.of(tester.element(find.text('Dawn'))).colorScheme;

    await _click(tester, find.text('Dawn'));
    await tester.pump(const Duration(milliseconds: 400));
    expect(
      tester.widget<Material>(_rowFill('Dawn')).color,
      albumRowSelectionColor(scheme),
    );
    expect(player.queues, isEmpty);

    // A click in the next album moves the mark there.
    await _click(tester, find.text('Tide'));
    await tester.pump(const Duration(milliseconds: 400));
    expect(
      tester.widget<Material>(_rowFill('Tide')).color,
      albumRowSelectionColor(scheme),
    );
    expect(tester.widget<Material>(_rowFill('Dawn')).color, Colors.transparent);

    await _click(tester, find.text('Morning'));
    await tester.pump(const Duration(milliseconds: 50));
    await _click(tester, find.text('Morning'));
    await _settle(tester);
    final (queue, start) = player.queues.single;
    expect(queue, [
      'network://example/Dawn.flac',
      'network://example/Morning.flac',
      'network://example/Tide.flac',
    ]);
    expect(start, 1);

    // The header's Play plays from the first song.
    await tester.tap(findByTooltip('Play').first);
    await _settle(tester);
    expect(player.queues.last.$2, 0);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a row under the pointer keeps its number and shows a star', (
    tester,
  ) async {
    await _pump(tester);
    final star = findByTooltip('Add to Loved');
    expect(star, findsNothing);

    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    addTearDown(mouse.removePointer);
    await mouse.addPointer(location: tester.getCenter(find.text('Morning')));
    await tester.pump();
    expect(find.text('5'), findsOneWidget);
    expect(findByTooltip('Play'), findsOneWidget);
    // The star's ink is centered 10.75 pt into the row, level with it.
    expect(star, findsOneWidget);
    final row = tester.getRect(_row('Morning'));
    final glyph = find.descendant(of: star, matching: find.byType(Icon));
    expect(tester.getCenter(glyph).dx, row.left + 10.75);
    expect(tester.getCenter(glyph).dy, row.center.dy);

    await tester.tap(star);
    await tester.pump();
    expect(_collections.toggled, ['Morning']);
    expect(tester.takeException(), isNull);
  });

  testWidgets('the More menu keeps the Songs view and the artist link', (
    tester,
  ) async {
    final (_, container) = await _pump(tester);

    await tester.tap(findByTooltip(_more).first);
    await tester.pumpAndSettle();
    expect(find.text('Artist Page'), findsOneWidget);
    expect(find.text('Albums'), findsOneWidget);
    await tester.tap(find.text('Songs'));
    await _settle(tester);

    expect(container.read(settingsProvider).libraryArtistShowsSongs, isTrue);
    expect(find.byType(DesktopArtistHeader), findsNothing);
    // The songs view keeps its switch back to the albums.
    expect(find.text('Albums'), findsWidgets);
    expect(find.text('Artist Page'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('the Material style keeps its row of albums', (tester) async {
    await _pump(tester, mornye: false);

    expect(find.byType(DesktopArtistHeader), findsNothing);
    expect(find.byType(DesktopArtistAlbumSection), findsNothing);
    expect(find.byType(ArtistAlbumStrip), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  test('songs group by album in disc and track order', () {
    final sections = artistAlbumSections(_songs, sort: 'a-z');
    expect(
      [for (final section in sections) section.album.name],
      ['First Light', 'Second Wind'],
    );
    expect(
      [for (final song in sections.first.items) song.trackName],
      ['Dawn', 'Morning'],
    );
    expect(sections.first.details, 'Pop · 2018');
    expect(sections.last.year, 2021);
    expect(sections.first.album.source, 'local');
    expect(sections.first.album.key, 'first light|ana');
  });
}
