import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/providers/music_player_provider.dart';
import 'package:mornye/providers/playback_provider.dart';
import 'package:mornye/screens/local_album_screen.dart';
import 'package:mornye/services/library_database.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/widgets/app_icon.dart';
import 'package:mornye/widgets/desktop/desktop_selection.dart';
import 'package:mornye/widgets/desktop/track_table.dart';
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

List<LocalLibraryItem> _tracks({bool twoDiscs = false}) => [
  for (final (index, name) in ['Alpha', 'Bravo', 'Charlie'].indexed)
    LocalLibraryItem(
      id: '${index + 1}',
      trackName: name,
      artistName: 'Artist',
      albumName: 'Album',
      filePath: '/music/$name.flac',
      trackNumber: twoDiscs && index == 2 ? 1 : index + 1,
      discNumber: twoDiscs && index == 2 ? 2 : 1,
      duration: 180 + index * 20,
      releaseDate: '2024-05-01',
      genre: 'Jazz',
      scannedAt: DateTime(2026),
    ),
];

Future<_Playback> _pumpAlbum(
  WidgetTester tester, {
  bool mornye = true,
  bool twoDiscs = false,
}) async {
  SharedPreferences.setMockInitialValues({});
  tester.view.physicalSize = const Size(1400, 887);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final playback = _Playback();
  final navigator = GlobalKey<NavigatorState>();
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        currentMediaItemProvider.overrideWithBuild(
          (ref, notifier) => const Stream.empty(),
        ),
        playbackPlayingProvider.overrideWith((ref) => false),
        musicPlayerControllerProvider.overrideWithValue(_Player()),
        playbackProvider.overrideWith(() => playback),
      ],
      child: MaterialApp(
        theme: mornye ? MornyeTheme.build(Brightness.dark) : AppTheme.dark(),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        navigatorKey: navigator,
        home: const SizedBox(),
      ),
    ),
  );
  // Opened from another page, as from the Library, so it has a way back.
  navigator.currentState!.push(
    MaterialPageRoute<void>(
      builder: (_) => LocalAlbumScreen(
        albumName: 'Album',
        artistName: 'Artist',
        tracks: _tracks(twoDiscs: twoDiscs),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return playback;
}

Future<void> _click(WidgetTester tester, Finder finder) => tester
    .startGesture(tester.getCenter(finder), kind: PointerDeviceKind.mouse)
    .then((gesture) => gesture.up());

Finder _row(String title) =>
    find.ancestor(of: find.text(title), matching: find.byType(InkWell)).first;

Finder _rowFill(String title) =>
    find.ancestor(of: find.text(title), matching: find.byType(Material)).first;

void main() {
  setUp(() {
    DesktopDoubleClick.reset();
    debugDesktopPlatformOverride = true;
  });
  tearDown(() => debugDesktopPlatformOverride = null);

  testWidgets('the header sets the artwork, details and Play capsule', (
    tester,
  ) async {
    await _pumpAlbum(tester);
    final scheme = Theme.of(tester.element(find.text('Alpha'))).colorScheme;

    // 270 pt artwork, 40 pt from the pane's edge, under the toolbar row.
    final artwork = find.byType(ClipRSuperellipse).first;
    expect(tester.getRect(artwork), const Rect.fromLTWH(40, 52, 270, 270));

    // A 36 pt round back button in the toolbar's corner.
    final back = findByTooltip(
      const DefaultMaterialLocalizations().backButtonTooltip,
    );
    final backButton = find
        .ancestor(of: back, matching: find.byType(IconButton))
        .first;
    expect(tester.getSize(backButton), const Size.square(36));
    expect(tester.getCenter(backButton), const Offset(26, 26));

    // The title starts 32 pt after the artwork, at 26 pt bold, with the
    // artist under it at the same size; the toolbar keeps its own title.
    final titleText = find.text('Album').at(1);
    final title = tester.widget<Text>(titleText);
    expect(title.style?.fontSize, 26);
    expect(title.style?.fontWeight, FontWeight.w700);
    expect(tester.getTopLeft(titleText).dx, 342);
    expect(tester.getCenter(titleText).dy, closeTo(107, 2));
    final artist = find.text('Artist');
    expect(tester.widget<Text>(artist).style?.fontSize, 26);
    expect(tester.getCenter(artist).dy, closeTo(139, 2));
    // Genre and year under the artist in 12 pt; the counts go under the
    // songs.
    final genre = find.text('Jazz');
    expect(tester.widget<Text>(genre).style?.fontSize, 12);
    expect(tester.getCenter(genre).dy, closeTo(164, 2));
    expect(find.text('2024'), findsOneWidget);
    expect(find.text('3 tracks'), findsNothing);
    expect(find.text('3 tracks • 10 min'), findsOneWidget);

    // Shuffle, then a 130 x 36 Play capsule that inverts the dark page.
    final play = find
        .ancestor(of: find.text('Play'), matching: find.byType(CupertinoButton))
        .first;
    final playButton = tester.widget<CupertinoButton>(play);
    // Labels are white at 85% there; the pill is brighter, at 95%.
    expect(scheme.onSurface, const Color(0xd9ffffff));
    expect(playButton.color, Colors.white.withValues(alpha: 0.95));
    expect(tester.widget<Text>(find.text('Play')).style?.color, scheme.surface);
    expect(tester.getSize(play), const Size(130, 36));
    expect(tester.getCenter(play).dy, 322 - 18);
    // Its triangle is large and close to the label.
    final triangle = tester.widget<AppIcon>(
      find.descendant(of: play, matching: find.byType(AppIcon)),
    );
    expect(triangle.size, 20);
    final shuffle = findByTooltip('Shuffle');
    expect(tester.getRect(shuffle).left, 342);
    expect(tester.getRect(shuffle).right + 12, tester.getRect(play).left);
  });

  testWidgets(
    'rows are one line and a click marks before a double click plays',
    (tester) async {
      final playback = await _pumpAlbum(tester);
      final scheme = Theme.of(tester.element(find.text('Alpha'))).colorScheme;

      // One line per song: the album's artist is only in the header.
      expect(find.text('Artist'), findsOneWidget);
      expect(tester.getSize(_row('Alpha')).height, 46);
      expect(tester.getTopLeft(_row('Alpha')).dx, 40);
      expect(tester.getRect(_row('Alpha')).right, 1400 - 40);
      expect(tester.getTopLeft(find.text('Alpha')).dx, 84);
      // The number's ink ends 22 pt before the title, as measured.
      expect(tester.getTopRight(find.text('2')).dx, 64);
      // The More button always shows; a single disc has no heading.
      expect(
        find.descendant(
          of: find.byType(SliverTrackTable),
          matching: findByTooltip(
            const DefaultMaterialLocalizations().showMenuTooltip,
          ),
        ),
        findsNWidgets(3),
      );
      expect(find.text('Disc 1'), findsNothing);
      expect(
        tester.widget<Material>(_rowFill('Bravo')).color,
        Colors.transparent,
      );

      // A click marks the row in the darkened accent, with white text and a
      // play glyph in place of its number, and plays nothing.
      await _click(tester, find.text('Bravo'));
      await tester.pumpAndSettle();
      expect(playback.started, isEmpty);
      expect(find.byType(SelectionBottomBar), findsNothing);
      expect(
        tester.widget<Material>(_rowFill('Bravo')).color,
        albumRowSelectionColor(scheme),
      );
      expect(
        tester.widget<Text>(find.text('Bravo')).style?.color,
        Colors.white,
      );
      expect(
        find.descendant(of: _row('Bravo'), matching: find.text('2')),
        findsNothing,
      );
      expect(
        find.descendant(of: _row('Bravo'), matching: findByTooltip('Play')),
        findsOneWidget,
      );

      // The second click of a double click plays it.
      await _click(tester, find.text('Bravo'));
      await tester.pumpAndSettle();
      expect(playback.started, ['2']);

      // Only one row is marked, and Enter plays it.
      DesktopDoubleClick.reset();
      await _click(tester, find.text('Charlie'));
      await tester.pumpAndSettle();
      expect(
        tester.widget<Material>(_rowFill('Bravo')).color,
        Colors.transparent,
      );
      expect(
        tester.widget<Material>(_rowFill('Charlie')).color,
        albumRowSelectionColor(scheme),
      );
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(playback.started, ['2', '3']);
    },
  );

  testWidgets('the mark turns gray in an inactive window', (tester) async {
    await _pumpAlbum(tester);
    final scheme = Theme.of(tester.element(find.text('Alpha'))).colorScheme;
    await _click(tester, find.text('Bravo'));
    await tester.pumpAndSettle();
    expect(
      tester.widget<Material>(_rowFill('Bravo')).color,
      albumRowSelectionColor(scheme),
    );

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await tester.pumpAndSettle();
    expect(
      tester.widget<Material>(_rowFill('Bravo')).color,
      desktopRowSelectionColor(scheme, focused: false),
    );

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(
      tester.widget<Material>(_rowFill('Bravo')).color,
      albumRowSelectionColor(scheme),
    );
  });

  testWidgets('an album of two discs heads each disc', (tester) async {
    await _pumpAlbum(tester, twoDiscs: true);
    expect(find.text('Disc 1'), findsOneWidget);
    expect(find.text('Disc 2'), findsOneWidget);
    final heading = tester.getRect(find.text('Disc 1'));
    expect(heading.left, 54);
    expect(tester.getTopLeft(_row('Alpha')).dy, greaterThan(heading.bottom));
    expect(
      tester.getTopLeft(find.text('Disc 2')).dy,
      greaterThan(tester.getRect(_row('Bravo')).bottom),
    );
  });

  testWidgets('a star shows before the row under the pointer', (tester) async {
    await _pumpAlbum(tester);
    final star = findByTooltip('Add to Loved');
    expect(star, findsNothing);

    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    addTearDown(mouse.removePointer);
    await mouse.addPointer(location: tester.getCenter(find.text('Alpha')));
    await tester.pump();
    expect(star, findsOneWidget);
    // Outside the row's fill, its ink centered 14.25 pt before it.
    final row = tester.getRect(_row('Alpha'));
    final glyph = find.descendant(of: star, matching: find.byType(Icon));
    expect(tester.getCenter(glyph).dx, row.left - 12.75);
    expect(tester.getCenter(glyph).dy, row.center.dy);

    // It stays while the pointer moves onto it.
    await mouse.moveTo(tester.getCenter(glyph));
    await tester.pump();
    expect(star, findsOneWidget);
    await mouse.moveTo(const Offset(700, 860));
    await tester.pump();
    expect(star, findsNothing);

    // A marked row shows its play glyph instead, with no star.
    await _click(tester, find.text('Alpha'));
    await tester.pumpAndSettle();
    await mouse.moveTo(tester.getCenter(find.text('Alpha')));
    await tester.pump();
    expect(star, findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Material desktop keeps play on a click', (tester) async {
    final playback = await _pumpAlbum(tester, mornye: false);
    await _click(tester, find.text('Bravo'));
    await tester.pumpAndSettle();
    expect(playback.started, ['2']);
    expect(find.text('Disc 1'), findsNothing);
  });
}
