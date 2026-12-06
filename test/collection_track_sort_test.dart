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
import 'package:mornye/widgets/app_alert_dialog.dart';
import 'package:mornye/widgets/app_bottom_sheet.dart';
import 'package:mornye/widgets/collection_reorder_sliver.dart';
import 'package:mornye/widgets/desktop/track_list_table.dart';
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
  int? disc,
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
    discNumber: disc,
    duration: 180,
    releaseDate: releaseDate,
  ),
);

/// Saved order a, b, c. By title c, b, a; by artist b, c, a; by album
/// b, a, c; by track number b, a, c; newest first c, a, b.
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
          (ref, request) => const {},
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

/// Opens the sort sheet: the header button on desktop, the first row of More
/// on a phone.
Future<void> _openSortSheet(WidgetTester tester) async {
  if (isDesktopPlatform) {
    await tester.tap(findByTooltip('Sort Songs').hitTestable().first);
  } else {
    // A phone keeps Sort as the first row of More.
    expect(findByTooltip('Sort Songs'), findsNothing);
    await _openMore(tester);
    await tester.tap(find.text('Sort Songs'));
  }
  await tester.pumpAndSettle();
}

/// Opens the sort sheet, taps [labels] in order and saves.
Future<void> _pick(WidgetTester tester, List<String> labels) async {
  await _openSortSheet(tester);
  await tester.pumpAndSettle();
  for (final label in labels) {
    await tester.tap(find.text(label));
    await tester.pumpAndSettle();
  }
  await tester.tap(find.text('Save'));
  await tester.pumpAndSettle();
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));
  tearDown(() => debugDesktopPlatformOverride = null);

  test('each sort orders the songs and ties keep the saved order', () {
    List<String> sorted(CollectionTrackSort sort) =>
        _keys(sortCollectionEntries(_entries, [sort]));

    expect(sorted(CollectionTrackSort.custom), ['a', 'b', 'c']);
    // Case is ignored and "2" comes before "10".
    expect(sorted(CollectionTrackSort.title), ['c', 'b', 'a']);
    expect(sorted(CollectionTrackSort.artist), ['b', 'c', 'a']);
    // An album lists its songs by number.
    expect(sorted(CollectionTrackSort.album), ['b', 'a', 'c']);
    expect(sorted(CollectionTrackSort.trackNumber), ['b', 'a', 'c']);
    expect(sorted(CollectionTrackSort.latest), ['c', 'a', 'b']);
    expect(_keys(sortCollectionEntries(_entries, const [])), ['a', 'b', 'c']);

    final same = [
      _entry('x', 'Same', 'One', 'Album', 1),
      _entry('y', 'Same', 'One', 'Album', 1),
      _entry('z', 'Same', 'One', 'Album', 1),
    ];
    for (final sort in CollectionTrackSort.values) {
      expect(_keys(sortCollectionEntries(same, [sort])), ['x', 'y', 'z']);
    }
    // The saved list itself is never reordered.
    expect(_keys(_entries), ['a', 'b', 'c']);
  });

  test('track number follows the disc, and a song with no number ends its '
      'disc', () {
    final discs = [
      _entry('d2t1', 'Four', 'Ana', 'Box', 1, disc: 2, number: 1),
      _entry('none', 'Five', 'Ana', 'Box', 2),
      _entry('d1t5', 'Three', 'Ana', 'Box', 3, disc: 1, number: 5),
      _entry('d1t2', 'Two', 'Ana', 'Box', 4, number: 2),
    ];
    // No disc means disc 1.
    expect(
      _keys(sortCollectionEntries(discs, [CollectionTrackSort.trackNumber])),
      ['d1t2', 'd1t5', 'none', 'd2t1'],
    );
  });

  test('a disc or track number of zero counts as missing', () {
    final songs = [
      _entry('zero', 'Three', 'Ana', 'Box', 1, number: 0),
      _entry('two', 'Two', 'Ana', 'Box', 2, number: 2),
      _entry('disc0', 'One', 'Ana', 'Box', 3, disc: 0, number: 1),
    ];
    // Disc 0 is disc 1, and track 0 ends its disc.
    expect(
      _keys(sortCollectionEntries(songs, [CollectionTrackSort.trackNumber])),
      ['disc0', 'two', 'zero'],
    );
  });

  test('combined sorts apply in the order they were picked', () {
    final songs = [
      _entry('k1', 'Gamma', 'Ana', 'Red', 1, number: 2),
      _entry('k2', 'Alpha', 'Ben', 'Blue', 2, number: 1),
      _entry('k3', 'Beta', 'Ana', 'Blue', 3, number: 3),
      _entry('k4', 'Delta', 'Ana', 'Blue', 4, number: 1),
      _entry('k5', 'Epsilon', 'Ben', 'Red', 5, number: 1),
    ];
    List<String> sorted(List<CollectionTrackSort> sorts) =>
        _keys(sortCollectionEntries(songs, sorts));
    const artist = CollectionTrackSort.artist;
    const album = CollectionTrackSort.album;
    const number = CollectionTrackSort.trackNumber;

    // The same picks in another order list the songs another way.
    expect(sorted([artist, album, number]), ['k4', 'k3', 'k1', 'k2', 'k5']);
    expect(sorted([album, artist, number]), ['k4', 'k3', 'k2', 'k1', 'k5']);
    expect(sorted([artist, CollectionTrackSort.title]), [
      'k3',
      'k4',
      'k1',
      'k2',
      'k5',
    ]);
    expect(sorted([artist, CollectionTrackSort.latest]), [
      'k4',
      'k3',
      'k1',
      'k5',
      'k2',
    ]);
    // The last sort settles what is left as it does alone: an album by
    // number, an artist by album and number.
    expect(sorted([artist, album]), ['k4', 'k3', 'k1', 'k2', 'k5']);
    expect(sorted([album, artist]), ['k4', 'k3', 'k2', 'k1', 'k5']);
    // Custom Order and repeated picks add nothing.
    expect(
      sorted([artist, artist, CollectionTrackSort.custom, album]),
      sorted([artist, album]),
    );
    expect(sorted([CollectionTrackSort.custom]), [
      'k1',
      'k2',
      'k3',
      'k4',
      'k5',
    ]);
  });

  test(
    'picks are saved in order and an older single sort still loads',
    () async {
      SharedPreferences.setMockInitialValues({
        'collection_track_sorts': jsonEncode({
          'old': 'artist',
          'mix': ['title', 'unknown', 'title', 'latest'],
          'gone': 'custom',
        }),
      });
      final container = ProviderContainer();
      addTearDown(container.dispose);
      container.read(collectionTrackSortsProvider);
      await pumpEventQueue();
      expect(container.read(collectionTrackSortsProvider), {
        'old': [CollectionTrackSort.artist],
        'mix': [CollectionTrackSort.title, CollectionTrackSort.latest],
      });

      final sorts = container.read(collectionTrackSortsProvider.notifier);
      sorts.setSorts('mix', [
        CollectionTrackSort.album,
        CollectionTrackSort.trackNumber,
      ]);
      await pumpEventQueue();
      final prefs = await SharedPreferences.getInstance();
      expect(jsonDecode(prefs.getString('collection_track_sorts')!), {
        'old': ['artist'],
        'mix': ['album', 'trackNumber'],
      });

      sorts.setSorts('mix', const []);
      await pumpEventQueue();
      expect(jsonDecode(prefs.getString('collection_track_sorts')!), {
        'old': ['artist'],
      });
    },
  );

  test('a song numbered 0 has no number and follows the numbered ones', () {
    final album = [
      _entry('x', 'Intro', 'One', 'Album', 1, number: 0),
      _entry('y', 'Second', 'One', 'Album', 2, number: 2),
      _entry('z', 'First', 'One', 'Album', 3, number: 1),
    ];
    expect(_keys(sortCollectionEntries(album, [CollectionTrackSort.album])), [
      'z',
      'y',
      'x',
    ]);
  });

  test('the release date sort keeps albums whole, newest first and '
      'undated last', () {
    List<String> sorted(List<CollectionTrackSort> sorts) =>
        _keys(sortCollectionEntries(_dated, sorts));
    const release = CollectionTrackSort.release;

    // The May album's second track is named Zebra, so only the track
    // number can keep the album in order; Amber shares the May date and
    // sorts before Blue by album name.
    expect(sorted([release]), ['d', 'e', 'g', 'b', 'a', 'c', 'f']);
    // A later sort settles the songs that share a release date.
    expect(sorted([release, CollectionTrackSort.latest]), [
      'e',
      'd',
      'g',
      'a',
      'b',
      'c',
      'f',
    ]);
  });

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

        // Nothing changes before Save.
        await _openSortSheet(tester);
        await tester.tap(find.text('Title (A-Z)'));
        await tester.pumpAndSettle();
        expect(_shown(tester, desktop: desktop), [
          'Zebra',
          'apple 10',
          'Apple 2',
        ]);
        await tester.tap(find.text('Save'));
        await tester.pumpAndSettle();
        expect(_shown(tester, desktop: desktop), [
          'Apple 2',
          'apple 10',
          'Zebra',
        ]);
        final prefs = await SharedPreferences.getInstance();
        expect(jsonDecode(prefs.getString('collection_track_sorts')!), {
          'playlist:mix': ['title'],
        });

        // Tapping Title takes it back, so Artist alone lists Ana, Ben, Cara.
        await _pick(tester, ['Title (A-Z)', 'Artist (A-Z)']);
        expect(_shown(tester, desktop: desktop), [
          'apple 10',
          'Apple 2',
          'Zebra',
        ]);
        expect(jsonDecode(prefs.getString('collection_track_sorts')!), {
          'playlist:mix': ['artist'],
        });

        await _pick(tester, ['Custom Order']);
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

  testWidgets('the sheet numbers the picks in the order they were made', (
    tester,
  ) async {
    await _open(tester);
    await _openSortSheet(tester);
    await tester.tap(find.text('Album (A-Z)'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Track Number'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Title (A-Z)'));
    await tester.pumpAndSettle();
    for (final (label, number) in [
      ('Album (A-Z)', '1'),
      ('Track Number', '2'),
      ('Title (A-Z)', '3'),
    ]) {
      expect(
        find.descendant(
          of: find.widgetWithText(AppSheetOption, label),
          matching: find.text(number),
        ),
        findsOneWidget,
      );
    }

    // A second tap takes a pick back and the rest close ranks.
    await tester.tap(find.text('Track Number'));
    await tester.pumpAndSettle();
    expect(
      find.descendant(
        of: find.widgetWithText(AppSheetOption, 'Title (A-Z)'),
        matching: find.text('2'),
      ),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('Save stays off until the picks differ from the saved ones', (
    tester,
  ) async {
    await _open(tester);
    await _openSortSheet(tester);
    VoidCallback? onSave() => tester
        .widget<AppDialogAction>(find.widgetWithText(AppDialogAction, 'Save'))
        .onPressed;
    expect(onSave(), isNull);
    await tester.tap(find.text('Title (A-Z)'));
    await tester.pumpAndSettle();
    expect(onSave(), isNotNull);
    await tester.tap(find.text('Title (A-Z)'));
    await tester.pumpAndSettle();
    expect(onSave(), isNull);
  });

  testWidgets(
    'the release date choice is offered in the sort sheet and saved',
    (tester) async {
      await _open(tester);
      await _pick(tester, ['Release Date (Newest)']);
      final prefs = await SharedPreferences.getInstance();
      expect(jsonDecode(prefs.getString('collection_track_sorts')!), {
        'playlist:mix': ['release'],
      });
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('a saved choice applies when the playlist opens, and to that '
      'playlist only', (tester) async {
    // A single name is how earlier versions saved a choice.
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
    await _pick(tester, ['Title (A-Z)']);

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
        expect(toolbarTitle.opacity, 1);
      }
      expect(tester.takeException(), isNull);
    });
  }
}
