import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/models/track.dart';
import 'package:mornye/providers/track_provider.dart';
import 'package:mornye/screens/artist_screen.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/tooltip_finder.dart';

void main() {
  tearDown(() => debugDesktopPlatformOverride = null);

  testWidgets('desktop artist singles shelf pages with hover arrows', (
    tester,
  ) async {
    debugDesktopPlatformOverride = true;
    SharedPreferences.setMockInitialValues({});
    await tester.binding.setSurfaceSize(const Size(1200, 1600));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    const channel = MethodChannel('com.zarz.mornye/backend');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (_) async => null);
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));

    final singles = [
      for (var i = 0; i < 24; i++)
        ArtistAlbum(
          id: 'single-$i',
          name: 'Single $i',
          releaseDate: '2020',
          totalTracks: 1,
          albumType: 'single',
          artists: 'Example Artist',
        ),
    ];
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: ArtistScreen(
            artistId: 'example-artist',
            artistName: 'Example Artist',
            albums: singles,
            // Supplied top tracks keep the screen from fetching again.
            topTracks: const [
              Track(
                id: 'example-song',
                name: 'Example Song',
                artistName: 'Example Artist',
                albumName: 'Example Album',
                duration: 180,
              ),
            ],
          ),
        ),
      ),
    );
    await tester.pump(const Duration(seconds: 1));

    final first = find.text('Single 0');
    expect(first, findsOneWidget);
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    addTearDown(mouse.removePointer);
    await mouse.addPointer(location: Offset.zero);
    await mouse.moveTo(tester.getCenter(first));
    await tester.pump();

    final forward = findByTooltip('Scroll forward');
    expect(forward, findsOneWidget);
    expect(findByTooltip('Scroll back'), findsNothing);
    await tester.tap(forward);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    // A page moves the first single past the list's cache extent.
    expect(first, findsNothing);
    expect(findByTooltip('Scroll back'), findsOneWidget);

    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
  });

  ArtistAlbum album(int index, String type) => ArtistAlbum(
    id: '$type-$index',
    name: '$type $index',
    releaseDate: '2020-01-01',
    totalTracks: 10,
    albumType: type,
    artists: 'Example Artist',
  );

  Future<void> open(
    WidgetTester tester, {
    required List<ArtistAlbum> albums,
    required bool mornye,
    Size size = const Size(430, 900),
    List<Track> topTracks = const [
      Track(
        id: 'example-song',
        name: 'Example Song',
        artistName: 'Example Artist',
        albumName: 'Example Album',
        duration: 180,
      ),
    ],
  }) async {
    SharedPreferences.setMockInitialValues({});
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    const channel = MethodChannel('com.zarz.mornye/backend');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (_) async => null);
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          theme: mornye ? MornyeTheme.build(Brightness.dark) : null,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: ArtistScreen(
            artistId: 'example-artist',
            artistName: 'Example Artist',
            albums: albums,
            topTracks: topTracks,
          ),
        ),
      ),
    );
    await tester.pump(const Duration(seconds: 1));
  }

  for (final mornye in [false, true]) {
    testWidgets('a title of two lines shows whole (Mornye: $mornye)', (
      tester,
    ) async {
      tester.platformDispatcher.textScaleFactorTestValue = 1.3;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      const name = 'An Example Album With a Rather Long Name (Edit) - Single';
      // The albums themselves have no shelf in the Material style.
      final shelf = ValueKey(mornye ? 'artist-albums' : 'artist-singles');
      await open(
        tester,
        mornye: mornye,
        size: mornye ? const Size(430, 900) : const Size(800, 1280),
        albums: [
          ArtistAlbum(
            id: 'long',
            name: name,
            releaseDate: '2020-01-01',
            totalTracks: 10,
            albumType: mornye ? 'album' : 'single',
            artists: 'Example Artist',
          ),
        ],
      );
      await tester.scrollUntilVisible(
        find.byKey(shelf),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      final title = tester.renderObject<RenderParagraph>(
        find.descendant(of: find.byKey(shelf), matching: find.text(name)),
      );
      expect(title.didExceedMaxLines, isTrue);
      expect(title.size.height, title.getMaxIntrinsicHeight(title.size.width));
    });

    testWidgets('a long shelf opens every album in a grid (Mornye: $mornye)', (
      tester,
    ) async {
      await open(
        tester,
        mornye: mornye,
        albums: [
          for (var i = 0; i < 9; i++) album(i, 'album'),
          album(0, 'single'),
        ],
      );
      final albums = find.byKey(
        ValueKey(mornye ? 'artist-albums' : 'artist-album-carousel'),
      );
      await tester.scrollUntilVisible(
        albums,
        200,
        scrollable: find.byType(Scrollable).first,
      );
      // A chevron after the heading on a phone in both styles.
      final showAll = find.bySemanticsLabel('Show all Albums');
      expect(showAll, findsWidgets);
      await tester.ensureVisible(showAll.first);
      await tester.pump(const Duration(seconds: 1));
      await tester.tap(showAll.first);
      await tester.pump();
      // Frames that come on time: one long step would read as a late frame.
      for (var i = 0; i < 50; i++) {
        await tester.pump(const Duration(milliseconds: 16));
      }
      await tester.pump(const Duration(seconds: 1));
      expect(albums, findsNothing);

      // Two columns on a phone: nine albums, more than the shelf shows, and
      // no single from the shelf beside it.
      final first = tester.getRect(find.text('album 0'));
      final second = tester.getRect(find.text('album 1'));
      expect(second.left, greaterThan(first.right));
      expect(tester.getRect(find.text('album 2')).top, greaterThan(first.top));
      expect(find.text('single 0'), findsNothing);
      expect(tester.takeException(), isNull);

      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 1));
    });
  }

  testWidgets('a shelf that fits its pane offers no grid', (tester) async {
    await open(
      tester,
      mornye: false,
      albums: [for (var i = 0; i < 2; i++) album(i, 'album')],
    );
    await tester.scrollUntilVisible(
      find.byKey(const ValueKey('artist-album-carousel')),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.bySemanticsLabel('Show all Albums'), findsNothing);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
  });

  List<Track> songs(int count) => [
    for (var i = 0; i < count; i++)
      Track(
        id: 'song-$i',
        name: 'Song $i',
        artistName: 'Example Artist',
        albumName: 'Example Album',
        duration: 180,
      ),
  ];

  for (final mornye in [false, true]) {
    testWidgets('distant artist shelves reserve their space before building '
        'covers and keep their position (Mornye: $mornye)', (tester) async {
      debugDesktopPlatformOverride = false;
      await open(
        tester,
        mornye: mornye,
        size: const Size(390, 740),
        albums: [
          for (final type in ['album', 'single', 'compilation'])
            for (var i = 0; i < 12; i++) album(i, type),
        ],
        topTracks: songs(12),
      );
      final page = tester
          .state<ScrollableState>(find.byType(Scrollable).first)
          .position;
      final end = page.maxScrollExtent;
      final lastShelf = find.byKey(
        const ValueKey('artist-compilations'),
        skipOffstage: false,
      );
      final row = find.descendant(
        of: lastShelf,
        matching: find.byType(Scrollable, skipOffstage: false),
        skipOffstage: false,
      );
      final covers = find.byWidgetPredicate(
        (widget) => switch (widget.key) {
          ValueKey<String>(:final value) => value.startsWith('compilation-'),
          _ => false,
        },
        skipOffstage: false,
      );
      expect(covers, findsNothing);
      expect(row, findsNothing);
      page.jumpTo(end);
      await tester.pump();
      expect(row, findsOneWidget);
      expect(covers, findsWidgets);
      expect(page.maxScrollExtent, end);
      final horizontal = tester.state<ScrollableState>(row).position;
      horizontal.jumpTo(200);
      await tester.pump();
      page.jumpTo(0);
      await tester.pump();
      page.jumpTo(end);
      await tester.pump();
      expect(tester.state<ScrollableState>(row).position.pixels, 200);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 1));
    });
  }

  Finder pagerButton(String tooltip) => find.byWidgetPredicate(
    (widget) => widget is IconButton && widget.tooltip == tooltip,
  );

  bool enabled(WidgetTester tester, Finder button) =>
      tester.widget<IconButton>(button).onPressed != null;

  for (final (look, desktop, mornye) in [
    ('Material computer', true, false),
    ('Material tablet', false, false),
    ('Mornye computer', true, true),
  ]) {
    testWidgets('Popular past one page steps with arrows by its heading '
        '($look)', (tester) async {
      debugDesktopPlatformOverride = desktop;
      await open(
        tester,
        mornye: mornye,
        size: const Size(1280, 1600),
        albums: [album(0, 'album')],
        topTracks: songs(24),
      );
      final back = pagerButton('Scroll back');
      final forward = pagerButton('Scroll forward');
      if (!desktop || mornye) {
        expect(forward, findsNothing);
        expect(back, findsNothing);
        await tester.pumpWidget(const SizedBox());
        await tester.pump(const Duration(seconds: 1));
        return;
      }
      // Beside the heading, clear of the rows below it.
      final heading = tester.getRect(find.text('Popular'));
      expect(tester.getCenter(forward).dy, closeTo(heading.center.dy, 1));
      expect(
        tester.getRect(forward).bottom,
        lessThan(tester.getRect(find.text('Song 0')).top),
      );
      expect(enabled(tester, back), isFalse);
      expect(enabled(tester, forward), isTrue);
      expect(find.text('Song 5'), findsNothing);

      Future<void> click(Finder button) async {
        await tester.tap(button, kind: PointerDeviceKind.mouse);
        await tester.pump();
        await tester.pump(const Duration(seconds: 1));
      }

      await click(forward);
      expect(find.text('Song 5'), findsOneWidget);
      expect(find.text('Song 0'), findsNothing);
      expect(enabled(tester, back), isTrue);

      for (final first in [10, 15, 20]) {
        await click(forward);
        expect(find.text('Song $first'), findsOneWidget);
      }
      expect(enabled(tester, forward), isFalse);

      await click(back);
      expect(find.text('Song 15'), findsOneWidget);
      expect(tester.takeException(), isNull);

      // Five songs fill one page beside the portrait and need no arrows.
      await tester.pumpWidget(const SizedBox());
      await open(
        tester,
        mornye: false,
        size: const Size(1280, 1600),
        albums: [album(0, 'album')],
        topTracks: songs(5),
      );
      expect(forward, findsNothing);
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 1));
    });
  }
}
