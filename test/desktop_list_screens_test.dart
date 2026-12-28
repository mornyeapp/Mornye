import 'dart:async';

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/providers/library_album_artwork_provider.dart';
import 'package:mornye/providers/music_player_provider.dart';
import 'package:mornye/providers/playback_provider.dart';
import 'package:mornye/screens/local_album_screen.dart';
import 'package:mornye/services/library_album_artwork.dart';
import 'package:mornye/services/library_database.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/theme/page_transitions.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/widgets/album_detail_header.dart';
import 'package:mornye/widgets/album_track_tile.dart';
import 'package:mornye/widgets/app_snack_bar.dart';
import 'package:mornye/widgets/desktop/mornye_selection_line.dart';
import 'package:mornye/widgets/collection_hero/hero_buttons.dart';
import 'package:mornye/widgets/desktop/desktop_selection.dart';
import 'package:mornye/widgets/desktop/track_table.dart';
import 'package:mornye/widgets/mornye_context_menu.dart';
import 'package:mornye/widgets/selection_bottom_bar.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/tooltip_finder.dart';

class _Player extends MusicPlayerController {
  @override
  Future<void> setShuffle(bool enabled) async {}
}

class _Playback extends PlaybackController {
  final started = <String>[];

  @override
  Future<void> playLocalLibraryQueue(
    List<LocalLibraryItem> items, {
    required LocalLibraryItem startItem,
  }) async {
    started.add(startItem.id);
  }
}

class _Artwork extends LibraryAlbumArtworkNotifier {
  final lookup = Completer<AlbumArtworkSummary?>();

  @override
  bool canLookUp() => true;

  @override
  Future<AlbumArtworkSummary?> findForAlbum(
    String albumKey, {
    required bool motion,
  }) => lookup.future;
}

final _tracks = [
  for (final (number, name) in [(1, 'Bravo'), (2, 'Alpha'), (3, 'Charlie')])
    LocalLibraryItem(
      id: '$number',
      trackName: name,
      artistName: 'Artist',
      albumName: 'Album',
      filePath: '/music/$name.flac',
      trackNumber: number,
      duration: 60 * (4 - number),
      scannedAt: DateTime(2026),
    ),
];

Future<_Playback> _pumpAlbum(
  WidgetTester tester, {
  bool mornye = false,
  String? coverPath,
  double pixelRatio = 1,
  _Artwork? artwork,
  bool clicked = false,
  Future<List<LocalLibraryItem>>? loaded,
}) async {
  SharedPreferences.setMockInitialValues({});
  tester.view.physicalSize = const Size(1280, 900) * pixelRatio;
  tester.view.devicePixelRatio = pixelRatio;
  addTearDown(tester.view.reset);
  final playback = _Playback();
  final navigator = GlobalKey<NavigatorState>();
  void open() => navigator.currentState!.push(
    SteadyPageRoute<void>(
      builder: (_) => LocalAlbumScreen(
        albumName: 'Album',
        artistName: 'Artist',
        tracks: loaded == null ? _tracks : const [],
        loadTracks: loaded == null ? null : () => loaded,
        coverPath: coverPath,
      ),
    ),
  );
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        currentMediaItemProvider.overrideWithBuild(
          (ref, notifier) => const Stream.empty(),
        ),
        playbackPlayingProvider.overrideWith((ref) => false),
        musicPlayerControllerProvider.overrideWithValue(_Player()),
        playbackProvider.overrideWith(() => playback),
        if (artwork != null) ...[
          libraryAlbumArtworkProvider.overrideWith(() => artwork),
          libraryAlbumArtworkForSongProvider.overrideWith(
            (ref, path) async => (albumKey: 'album', record: null),
          ),
        ],
      ],
      child: MaterialApp(
        theme: mornye ? MornyeTheme.build(Brightness.light) : AppTheme.light(),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        navigatorKey: navigator,
        // The app's messenger, where a new message replaces the shown one.
        builder: (_, child) => AppScaffoldMessenger(child: child!),
        home: Scaffold(
          body: DesktopListScope(
            child: Center(
              child: TextButton(onPressed: open, child: const Text('Open')),
            ),
          ),
        ),
      ),
    ),
  );
  // Opened from another page, as from the Library, so it has a way back.
  if (clicked) {
    await _click(tester, find.text('Open'));
  } else {
    open();
  }
  if (loaded == null) {
    await tester.pumpAndSettle();
  } else {
    // The skeleton shimmers while the songs load.
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 1));
  }
  return playback;
}

/// The song table's selection on the page on top.
Set<String> _selectedRows(WidgetTester tester) =>
    tester.widget<SliverTrackTable>(find.byType(SliverTrackTable)).selectedIds;

Future<void> _click(WidgetTester tester, Finder finder, {int buttons = 1}) =>
    tester
        .startGesture(
          tester.getCenter(finder),
          kind: PointerDeviceKind.mouse,
          buttons: buttons,
        )
        .then((gesture) => gesture.up());

void main() {
  setUp(DesktopDoubleClick.reset);
  tearDown(() => debugDesktopPlatformOverride = null);

  testWidgets('a desktop header cover decodes once at its largest size', (
    tester,
  ) async {
    debugDesktopPlatformOverride = true;
    await _pumpAlbum(tester, coverPath: '/music/cover.jpg', pixelRatio: 2);
    final cover = find.byWidgetPredicate(
      (widget) => widget is Image && widget.image is ResizeImage,
    );
    int decodeWidth() =>
        (tester.widget<Image>(cover).image as ResizeImage).width!;
    // 412 dp at 2x, wide enough for a 16:9 cover to fill the square.
    expect(decodeWidth(), 1465);
    // A pane that narrows, as when a panel opens beside it, keeps the decode.
    for (final width in [1180.0, 1060.0, 940.0]) {
      tester.view.physicalSize = Size(width, 900) * 2;
      await tester.pump();
      expect(decodeWidth(), 1465, reason: '$width');
    }
  });

  for (final mornye in [false, true]) {
    testWidgets('Find Artwork shows that it runs (mornye: $mornye)', (
      tester,
    ) async {
      debugDesktopPlatformOverride = true;
      final artwork = _Artwork();
      await _pumpAlbum(tester, mornye: mornye, artwork: artwork);
      await tester.tap(find.byType(HeaderMoreButton));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Find Artwork'));
      await tester.pump();
      // A Mornye menu row blinks before its action runs.
      await tester.pump(const Duration(milliseconds: 120));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.text('Finding artwork...'), findsOneWidget);

      artwork.lookup.complete(const AlbumArtworkSummary());
      // The running message gives way to the result.
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      await tester.pump(const Duration(seconds: 1));
      expect(find.text('Finding artwork...'), findsNothing);
      expect(find.text('No matching album found'), findsOneWidget);
    });
  }

  testWidgets('an album opened with a click takes the first Down, also in a '
      'window in the background', (tester) async {
    debugDesktopPlatformOverride = true;
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    addTearDown(
      () => tester.binding.handleAppLifecycleStateChanged(
        AppLifecycleState.resumed,
      ),
    );
    await _pumpAlbum(tester, clicked: true);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pump();
    expect(_selectedRows(tester), {'1'});
  });

  testWidgets('an album whose songs arrive after it opens takes the first '
      'Down once they show', (tester) async {
    debugDesktopPlatformOverride = true;
    final songs = Completer<List<LocalLibraryItem>>();
    await _pumpAlbum(tester, clicked: true, loaded: songs.future);
    expect(find.byType(SliverTrackTable), findsNothing);
    songs.complete(_tracks);
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pump();
    expect(_selectedRows(tester), {'1'});
  });

  testWidgets('phones keep the album track tiles', (tester) async {
    debugDesktopPlatformOverride = false;
    await _pumpAlbum(tester);
    expect(find.byType(AlbumTrackTile), findsNWidgets(3));
    expect(find.byType(SliverTrackTable), findsNothing);
  });

  for (final mornye in [false, true]) {
    testWidgets('desktop album lists songs in a table (mornye: $mornye)', (
      tester,
    ) async {
      debugDesktopPlatformOverride = true;
      final playback = await _pumpAlbum(tester, mornye: mornye);
      expect(find.byType(AlbumTrackTile), findsNothing);
      expect(find.byType(SliverTrackTable), findsOneWidget);

      // A right-click opens the long-press actions, the selection bar's, as
      // a menu on the row, without the bar under it.
      await _click(tester, find.text('Charlie'), buttons: kSecondaryButton);
      await tester.pumpAndSettle();
      final menu = mornye
          ? find.byType(MornyeContextMenu)
          : find.byKey(const ValueKey('song-menu'));
      expect(menu, findsOneWidget);
      expect(
        find.descendant(of: menu, matching: find.text('Play next')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: menu, matching: find.textContaining('Delete')),
        findsOneWidget,
      );
      expect(find.byType(SelectionBottomBar), findsNothing);

      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(menu, findsNothing);
      expect(find.byType(SelectionBottomBar), findsNothing);
      expect(find.text('Play next'), findsNothing);

      // Material plays on a click, as a tap does on a phone, and the second
      // click of a double click does not play it again. Mornye album rows
      // mark on the first click and play on the second.
      await _click(tester, find.text('Alpha'));
      await tester.pump();
      expect(playback.started, mornye ? isEmpty : ['2']);
      await _click(tester, find.text('Alpha'));
      await tester.pumpAndSettle();
      expect(playback.started, ['2']);
      expect(find.text('Play next'), findsNothing);

      await _click(tester, find.text('Charlie'), buttons: kSecondaryButton);
      await tester.pumpAndSettle();
      await tester.tap(
        mornye
            ? find.descendant(of: menu, matching: find.text('Play'))
            : find.byKey(const ValueKey('song-menu-play')),
      );
      await tester.pumpAndSettle();
      expect(playback.started, ['2', '3']);
      expect(find.byType(SelectionBottomBar), findsNothing);
    });

    testWidgets('desktop selection bar stays bounded, or docks as a line in '
        'Material (mornye: $mornye)', (tester) async {
      debugDesktopPlatformOverride = true;
      await _pumpAlbum(tester, mornye: mornye);

      final toggle = defaultTargetPlatform == TargetPlatform.macOS
          ? LogicalKeyboardKey.metaLeft
          : LogicalKeyboardKey.controlLeft;
      await tester.sendKeyDownEvent(toggle);
      await _click(tester, find.text('Alpha'));
      if (mornye) {
        // One picked song has its menu and keys; two have a line of actions.
        await tester.pumpAndSettle();
        expect(find.byType(MornyeSelectionLine), findsNothing);
        await _click(tester, find.text('Bravo'));
      }
      await tester.sendKeyUpEvent(toggle);
      await tester.pumpAndSettle();

      if (!mornye) {
        // One line in the middle of the page's foot.
        final line = tester.getRect(
          find.byKey(const ValueKey('desktop-selection-toolbar')),
        );
        expect(line.bottom, lessThan(900));
        expect(line.center.dx, closeTo(640, 0.5));
        return;
      }

      final line = find.byType(MornyeSelectionLine);
      final close = tester.getRect(
        find.descendant(
          of: line,
          matching: findByTooltip(
            const DefaultMaterialLocalizations().closeButtonTooltip,
          ),
        ),
      );
      expect(find.textContaining('2 songs'), findsOneWidget);
      expect(close.bottom, lessThan(900));
      expect(close.right, lessThan(1280));
      expect(find.text('Edit Files'), findsOneWidget);
    });

    testWidgets('desktop album header and rows are compact (mornye: $mornye)', (
      tester,
    ) async {
      debugDesktopPlatformOverride = true;
      final playback = await _pumpAlbum(tester, mornye: mornye);

      // No hero: the back control sits at the top of the pane and the
      // details start beside the artwork, at the list's left edge.
      expect(find.byType(FlexibleSpaceBar), findsNothing);
      // Material's tooltip also names the Back shortcut.
      final back = findByTooltip(RegExp(r'^Back( \(.+\))?$'));
      expect(back, findsOneWidget);
      expect(tester.getTopLeft(back).dy, lessThan(52));

      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      addTearDown(mouse.removePointer);
      if (!mornye) {
        // Material keeps the cover in a column beside the songs, with Play in
        // its corner. A song's number turns into Play under the pointer.
        final song = find.text('Alpha');
        final play = tester.getRect(find.byType(HeroMainButton));
        expect(play.right, lessThan(tester.getTopLeft(song).dx));
        expect(play.bottom, greaterThan(tester.getBottomLeft(song).dy));
        expect(find.byKey(const ValueKey('row-number-play')), findsNothing);
        await mouse.addPointer(location: tester.getCenter(song));
        await tester.pumpAndSettle();
        await tester.tap(
          find.byKey(const ValueKey('row-number-play')),
          kind: PointerDeviceKind.mouse,
        );
        await tester.pumpAndSettle();
        expect(playback.started, ['2']);
        return;
      }

      final row = find
          .ancestor(of: find.text('Alpha'), matching: find.byType(InkWell))
          .first;
      final playAll = find.text('Play').first;
      expect(
        tester.getTopLeft(playAll).dx,
        greaterThan(tester.getTopLeft(row).dx + 200),
      );
      expect(
        tester.getTopLeft(playAll).dy,
        lessThan(tester.getTopLeft(row).dy),
      );
      // The Play button keeps its own width.
      final playButton = find
          .ancestor(
            of: playAll,
            matching: find.byWidgetPredicate(
              (widget) =>
                  widget is ButtonStyleButton || widget is CupertinoButton,
            ),
          )
          .first;
      expect(tester.getSize(playButton).width, lessThan(200));

      // Compact album rows: 46pt, no column headers, "More" always shown,
      // and the number stays under the pointer; a double click plays.
      expect(find.text('#'), findsNothing);
      expect(tester.getSize(row).height, 46);
      expect(
        find.descendant(
          of: row,
          matching: findByTooltip(
            const DefaultMaterialLocalizations().showMenuTooltip,
          ),
        ),
        findsOne,
      );
      expect(find.descendant(of: row, matching: find.text('2')), findsOne);
      await mouse.addPointer(location: tester.getCenter(find.text('Alpha')));
      await tester.pumpAndSettle();
      expect(find.descendant(of: row, matching: find.text('2')), findsOne);
      expect(
        find.descendant(of: row, matching: findByTooltip('Play')),
        findsNothing,
      );
      await tester.tap(find.text('Alpha'), kind: PointerDeviceKind.mouse);
      await tester.pump(const Duration(milliseconds: 50));
      await tester.tap(find.text('Alpha'), kind: PointerDeviceKind.mouse);
      await tester.pumpAndSettle();
      expect(playback.started, ['2']);
    });
  }
}
