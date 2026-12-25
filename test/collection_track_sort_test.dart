import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/models/track.dart';
import 'package:mornye/providers/collection_track_sort_provider.dart';
import 'package:mornye/providers/download_queue_provider.dart';
import 'package:mornye/providers/library_collections_provider.dart';
import 'package:mornye/providers/local_library_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/screens/library_tracks_folder_screen.dart';
import 'package:mornye/services/link/desktop/link_desktop_host.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/widgets/album_detail_header.dart'
    show HeaderFilledButton;
import 'package:mornye/widgets/collection_reorder_sliver.dart';
import 'package:mornye/widgets/desktop/track_list_table.dart';
import 'package:mornye/widgets/in_library_badge.dart';
import 'package:mornye/widgets/track_card.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/fixed_settings.dart';
import 'support/tooltip_finder.dart';

CollectionTrackEntry _entry(
  String key,
  String name,
  String artist,
  String album,
  int day, {
  int? number,
  String? releaseDate,
}) => CollectionTrackEntry(
  key: key,
  addedAt: DateTime(2026, 1, day),
  track: Track(
    id: key,
    name: name,
    artistName: artist,
    albumName: album,
    trackNumber: number,
    duration: 180,
    releaseDate: releaseDate,
  ),
);

/// Saved order a, b, c. By title c, b, a; by artist b, c, a; by album
/// b, a, c; newest first c, a, b.
final _entries = [
  _entry('a', 'Zebra', 'Cara', 'Blue', 2, number: 2),
  _entry('b', 'apple 10', 'Ana', 'Blue', 1, number: 1),
  _entry('c', 'Apple 2', 'Ben', 'Red', 3),
];

/// Same shape, with release dates: the May album's second track is named
/// Zebra, so only the track number keeps it in order; Amber shares the May
/// date; one song has no release date.
final _dated = [
  _entry('a', 'Zebra', 'Cara', 'Blue', 2, number: 2, releaseDate: '2026-05-20'),
  _entry(
    'b',
    'apple 10',
    'Ana',
    'Blue',
    1,
    number: 1,
    releaseDate: '2026-05-20',
  ),
  _entry('c', 'Apple 2', 'Ben', 'Red', 3, releaseDate: '2026-03-10'),
  _entry('d', 'Song', 'Dan', 'Green', 4, number: 1, releaseDate: '2026-07-01'),
  _entry('e', 'Song', 'Eve', 'Green', 5, number: 2, releaseDate: '2026-07-01'),
  _entry('f', 'Song', 'Fay', 'Yellow', 6),
  _entry('g', 'Song', 'Gus', 'Amber', 7, number: 1, releaseDate: '2026-05-20'),
];

List<String> _keys(Iterable<CollectionTrackEntry> entries) => [
  for (final entry in entries) entry.key,
];

class _Collections extends LibraryCollectionsNotifier {
  @override
  LibraryCollectionsState build() => LibraryCollectionsState(
    isLoaded: true,
    loved: _entries,
    wishlist: _entries,
    playlists: [
      UserPlaylistCollection(
        id: 'mix',
        name: 'My mix',
        createdAt: DateTime(2026),
        updatedAt: DateTime(2026),
        tracks: _entries,
      ),
    ],
  );

  @override
  Future<void> ensurePlaylistLoaded(String id) async {}

  /// Takes the song [key] out of Loved, as its heart turned off.
  void unlove(String key) => state = state.copyWith(
    loved: [
      for (final entry in state.loved)
        if (entry.key != key) entry,
    ],
  );
}

class _Library extends LocalLibraryNotifier {
  @override
  LocalLibraryState build() => LocalLibraryState();
}

class _History extends DownloadHistoryNotifier {
  @override
  DownloadHistoryState build() => DownloadHistoryState();
}

class _Host extends LinkDesktopHost {
  @override
  LinkDesktopHostState build() => const LinkDesktopHostState();
}

Future<void> _open(
  WidgetTester tester, {
  bool desktop = false,
  bool mornye = false,
  LibraryTracksFolderMode mode = LibraryTracksFolderMode.playlist,
  Provider<bool>? downloaded,
}) async {
  debugDesktopPlatformOverride = desktop;
  tester.view.physicalSize = desktop
      ? const Size(1200, 900)
      : const Size(430, 1000);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        settingsProvider.overrideWith(FixedSettingsNotifier.new),
        libraryCollectionsProvider.overrideWith(_Collections.new),
        linkDesktopHostProvider.overrideWith(_Host.new),
        localLibraryProvider.overrideWith(_Library.new),
        downloadHistoryProvider.overrideWith(_History.new),
        downloadHistoryVisibleBatchExistsProvider.overrideWith(
          (ref, request) => downloaded != null && ref.watch(downloaded)
              ? {
                  for (final track in request.tracks)
                    if (track.trackName == 'Zebra') track.lookupKey,
                }
              : const {},
        ),
        localLibraryCoverProvider.overrideWith((ref, request) async => null),
        localLibraryFirstCoverProvider.overrideWith(
          (ref, request) async => null,
        ),
      ],
      child: MaterialApp(
        theme: mornye ? MornyeTheme.build(Brightness.dark) : AppTheme.light(),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: LibraryTracksFolderScreen(
          mode: mode,
          playlistId: mode == LibraryTracksFolderMode.playlist ? 'mix' : null,
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

/// The song titles from the top of the page down.
List<String> _shown(WidgetTester tester, {bool desktop = false}) {
  if (desktop) {
    return [
      for (final track
          in tester.widget<TrackListTable>(find.byType(TrackListTable)).tracks)
        track.name,
    ];
  }
  final names = ['Zebra', 'apple 10', 'Apple 2'];
  return names..sort(
    (a, b) => tester
        .getTopLeft(find.text(a))
        .dy
        .compareTo(tester.getTopLeft(find.text(b)).dy),
  );
}

Future<void> _openMore(WidgetTester tester) async {
  await tester.tap(findByTooltip('Show menu').hitTestable().first);
  await tester.pumpAndSettle();
}

Future<void> _pick(WidgetTester tester, String label) async {
  if (isDesktopPlatform) {
    await tester.tap(findByTooltip('Sort Songs').hitTestable().first);
  } else {
    // A phone keeps Sort as the first row of More.
    expect(findByTooltip('Sort Songs'), findsNothing);
    await _openMore(tester);
    await tester.tap(find.text('Sort Songs'));
  }
  await tester.pumpAndSettle();
  // The last choices start below the menu's edge.
  await tester.ensureVisible(find.text(label));
  await tester.pumpAndSettle();
  await tester.tap(find.text(label));
  await tester.pumpAndSettle();
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));
  tearDown(() => debugDesktopPlatformOverride = null);

  test('each sort orders the songs and ties keep the saved order', () {
    List<String> sorted(CollectionTrackSort sort) =>
        _keys(sortCollectionEntries(_entries, sort));

    expect(sorted(CollectionTrackSort.custom), ['a', 'b', 'c']);
    // Case is ignored and "2" comes before "10".
    expect(sorted(CollectionTrackSort.title), ['c', 'b', 'a']);
    expect(sorted(CollectionTrackSort.artist), ['b', 'c', 'a']);
    // An album lists its songs by number.
    expect(sorted(CollectionTrackSort.album), ['b', 'a', 'c']);
    expect(sorted(CollectionTrackSort.latest), ['c', 'a', 'b']);

    final same = [
      _entry('x', 'Same', 'One', 'Album', 1),
      _entry('y', 'Same', 'One', 'Album', 1),
      _entry('z', 'Same', 'One', 'Album', 1),
    ];
    for (final sort in CollectionTrackSort.values) {
      expect(_keys(sortCollectionEntries(same, sort)), ['x', 'y', 'z']);
    }
    // The saved list itself is never reordered.
    expect(_keys(_entries), ['a', 'b', 'c']);
  });

  test('a song numbered 0 has no number and follows the numbered ones', () {
    final album = [
      _entry('x', 'Intro', 'One', 'Album', 1, number: 0),
      _entry('y', 'Second', 'One', 'Album', 2, number: 2),
      _entry('z', 'First', 'One', 'Album', 3, number: 1),
    ];
    expect(_keys(sortCollectionEntries(album, CollectionTrackSort.album)), [
      'z',
      'y',
      'x',
    ]);
  });

  test('the release date sort keeps albums whole, newest first and '
      'undated last', () {
    List<String> sorted(CollectionTrackSort sort) =>
        _keys(sortCollectionEntries(_dated, sort));

    // The May album's second track is named Zebra, so only the track
    // number can keep the album in order; Amber shares the May date and
    // sorts before Blue by album name.
    expect(sorted(CollectionTrackSort.release), [
      'd',
      'e',
      'g',
      'b',
      'a',
      'c',
      'f',
    ]);
  });

  for (final mode in LibraryTracksFolderMode.values) {
    testWidgets('history updates just the sorted ${mode.name} song', (
      tester,
    ) async {
      var hasFile = false;
      final downloaded = Provider<bool>((_) => hasFile);
      await _open(tester, mode: mode, downloaded: downloaded);
      await _pick(tester, 'Title (A-Z)');
      expect(_shown(tester).last, 'Zebra');
      final page = find.byType(LibraryTracksFolderScreen);
      final container = ProviderScope.containerOf(tester.element(page));
      final rebuilt = <String>[];
      final previous = debugOnRebuildDirtyWidget;
      debugOnRebuildDirtyWidget = (element, builtOnce) {
        previous?.call(element, builtOnce);
        final widget = element.widget;
        if (widget is LibraryTracksFolderScreen) rebuilt.add('page');
        if (widget is TrackCard) rebuilt.add(widget.title);
      };
      addTearDown(() => debugOnRebuildDirtyWidget = previous);
      for (final available in [true, false]) {
        rebuilt.clear();
        hasFile = available;
        container.invalidate(downloaded);
        await tester.pumpAndSettle();
        expect(rebuilt, ['Zebra']);
        expect(
          find.byType(InLibraryBadge),
          available ? findsOneWidget : findsNothing,
        );
      }
    });
  }

  for (final mornye in [false, true]) {
    testWidgets(
      'a song taken out of Loved ${mornye ? 'goes at once' : 'closes '
                'up, the songs after it sliding up'} (Mornye: $mornye)',
      (tester) async {
        await _open(
          tester,
          mornye: mornye,
          mode: LibraryTracksFolderMode.loved,
        );
        final page = find.byType(LibraryTracksFolderScreen);
        final collections =
            ProviderScope.containerOf(
                  tester.element(page),
                ).read(libraryCollectionsProvider.notifier)
                as _Collections;
        final after = find.text('Apple 2');
        final rest = tester.getTopLeft(after).dy;
        final step = rest - tester.getTopLeft(find.text('apple 10')).dy;

        collections.unlove('b');
        await tester.pump();
        if (mornye) {
          expect(find.text('apple 10'), findsNothing);
          expect(tester.getTopLeft(after).dy, rest - step);
          return;
        }
        // The gone song still stands, fading, and takes no touch.
        expect(find.text('apple 10'), findsOneWidget);
        await tester.pump(const Duration(milliseconds: 64));
        expect(
          tester.getTopLeft(after).dy,
          inExclusiveRange(rest - step + 1, rest - 1),
        );
        await tester.pumpAndSettle();
        expect(find.text('apple 10'), findsNothing);
        expect(tester.getTopLeft(after).dy, moreOrLessEquals(rest - step));
      },
    );
  }

  for (final desktop in [false, true]) {
    for (final mornye in [false, true]) {
      testWidgets('a playlist lists its songs by the chosen sort and keeps '
          'the choice (desktop: $desktop, Mornye: $mornye)', (tester) async {
        await _open(tester, desktop: desktop, mornye: mornye);
        expect(_shown(tester, desktop: desktop), [
          'Zebra',
          'apple 10',
          'Apple 2',
        ]);

        await _pick(tester, 'Title (A-Z)');
        expect(_shown(tester, desktop: desktop), [
          'Apple 2',
          'apple 10',
          'Zebra',
        ]);
        final prefs = await SharedPreferences.getInstance();
        expect(jsonDecode(prefs.getString('collection_track_sorts')!), {
          'playlist:mix': 'title',
        });

        await _pick(tester, 'Custom Order');
        expect(_shown(tester, desktop: desktop), [
          'Zebra',
          'apple 10',
          'Apple 2',
        ]);
        expect(jsonDecode(prefs.getString('collection_track_sorts')!), isEmpty);
        expect(tester.takeException(), isNull);
      });
    }
  }

  testWidgets('the release date choice is offered in the sort menu and saved', (
    tester,
  ) async {
    await _open(tester);
    await _pick(tester, 'Release Date (Newest)');
    final prefs = await SharedPreferences.getInstance();
    expect(jsonDecode(prefs.getString('collection_track_sorts')!), {
      'playlist:mix': 'release',
    });
    expect(tester.takeException(), isNull);
  });

  testWidgets('a saved choice applies when the playlist opens, and to that '
      'playlist only', (tester) async {
    SharedPreferences.setMockInitialValues({
      'collection_track_sorts': jsonEncode({'playlist:mix': 'artist'}),
    });
    await _open(tester);
    expect(_shown(tester), ['apple 10', 'Apple 2', 'Zebra']);

    await _open(tester, mode: LibraryTracksFolderMode.loved);
    expect(_shown(tester), ['Zebra', 'apple 10', 'Apple 2']);
  });

  testWidgets('Edit order works on the saved order whatever the page shows', (
    tester,
  ) async {
    await _open(tester);
    await _pick(tester, 'Title (A-Z)');

    await _openMore(tester);
    await tester.tap(find.text('Edit order'));
    await tester.pumpAndSettle();

    expect(
      _keys(
        tester
            .widget<CollectionReorderSliver>(
              find.byType(CollectionReorderSliver),
            )
            .entries,
      ),
      ['a', 'b', 'c'],
    );
    // Sorting waits until the order is saved or the edit is cancelled.
    expect(findByTooltip('Sort Songs'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  for (final mornye in [false, true]) {
    testWidgets('a playlist header on a computer, Mornye=$mornye', (
      tester,
    ) async {
      await _open(tester, desktop: true, mornye: mornye);
      double x(Finder finder) => tester.getCenter(finder).dx;
      final shuffle = x(find.byKey(const ValueKey('collection-shuffle')));
      final play = x(find.text('Play'));
      final download = x(find.byKey(const ValueKey('collection-download-all')));
      final toolbarTitle = tester.widget<AnimatedOpacity>(
        find
            .ancestor(
              of: find.text('My mix'),
              matching: find.byType(AnimatedOpacity),
            )
            .first,
      );
      if (mornye) {
        // As on an album page: Shuffle, Play, then Download All, from the
        // title's edge, and no second title in the toolbar.
        expect(shuffle, lessThan(play));
        expect(play, lessThan(download));
        expect(
          tester
              .getTopLeft(find.byKey(const ValueKey('collection-shuffle')))
              .dx,
          tester.getTopLeft(find.text('My mix').last).dx,
        );
        expect(toolbarTitle.opacity, 0);
        expect(tester.getSize(findByTooltip('Back')), const Size(36, 36));
      } else {
        expect(download, lessThan(play));
        expect(play, lessThan(shuffle));
        // Play is as wide as its label, not as the window.
        expect(
          tester.getSize(find.byType(HeaderFilledButton)).width,
          lessThan(160),
        );
        expect(toolbarTitle.opacity, 1);
      }
      expect(tester.takeException(), isNull);
    });
  }
}
