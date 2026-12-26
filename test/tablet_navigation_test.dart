import 'dart:async';
import 'dart:math' show max, min;

import 'package:audio_service/audio_service.dart';
import 'package:flutter/gestures.dart' show kLongPressTimeout;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/screens/library_tracks_folder_screen.dart';
import 'package:mornye/screens/queue_tab.dart';
import 'package:mornye/services/shell_navigation_service.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/theme/material_motion.dart';
import 'package:mornye/widgets/desktop/desktop_navigation.dart'
    show desktopSidebarLink;
import 'package:mornye/widgets/expressive_navigation_bar.dart';
import 'package:mornye/widgets/floating_chrome_row.dart';
import 'package:mornye/widgets/mini_player.dart';
import 'package:mornye/widgets/navigation_pill.dart';
import 'package:mornye/widgets/playlist_pocket/library_pocket.dart';
import 'package:mornye/widgets/playlist_pocket/navigation_pocket.dart';
import 'package:mornye/widgets/tablet_navigation_bar.dart';

import 'support/app_icon_finder.dart';
import 'support/tablet_shell.dart';
import 'support/tooltip_finder.dart';

const _song = MediaItem(
  id: 'a',
  title: 'Paper Boats',
  artist: 'Aurora Lane',
  duration: Duration(minutes: 3),
);

final _bar = find.byType(TabletNavigationBar);

Finder _place(String label) =>
    find.descendant(of: _bar, matching: findByTooltip(label));

Finder _cover(int number) =>
    find.byKey(ValueKey('tablet-bar-playlist:list-$number'));

/// The pill of the bar beside the page.
Rect _pill(WidgetTester tester) => tester.getRect(
  find
      .descendant(
        of: _bar,
        matching: find.byWidgetPredicate(
          (w) => w is DecoratedBox && w.decoration is ShapeDecoration,
        ),
      )
      .first,
);

final _next = find.descendant(
  of: find.byType(MiniPlayer),
  matching: findAppIcon(Icons.skip_next),
);

Rect _player(WidgetTester tester) => tester.getRect(
  find.descendant(
    of: find.byType(MiniPlayer),
    matching: find.byType(FloatingChromeSurface),
  ),
);

void main() {
  setUpTabletShell();

  group('beside the page', () {
    testWidgets('the bar stands in the middle of the height, with a label '
        'under the chosen icon alone', (tester) async {
      await pumpTabletShell(tester, size: landscapeTablet);
      expect(_bar, findsOneWidget);
      expect(find.byType(ExpressiveNavigationRail), findsNothing);
      expect(find.byType(FloatingNavigationBar), findsNothing);
      expect(tester.getSize(_bar).width, TabletNavigationBar.width);

      final home = tester.getRect(_place('Home'));
      final settings = tester.getRect(_place('Settings'));
      expect(
        (home.top + settings.bottom) / 2,
        moreOrLessEquals(landscapeTablet.height / 2),
      );
      final pill = _pill(tester);
      expect(pill.center.dy, moreOrLessEquals(home.center.dy));
      expect(pill.width, 56);
      expect(
        find.descendant(of: _bar, matching: find.text('Home')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: _bar, matching: find.text('Settings')),
        findsNothing,
      );
    });

    testWidgets('the pill runs to a tapped place', (tester) async {
      await pumpTabletShell(tester, size: landscapeTablet);
      final from = _pill(tester);
      await tester.tap(_place('Library'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 80));
      final between = _pill(tester);
      expect(between.bottom, greaterThan(from.bottom));
      await settleShell(tester);
      expect(
        _pill(tester).center.dy,
        moreOrLessEquals(tester.getCenter(_place('Library')).dy),
      );
      expect(
        find.descendant(of: _bar, matching: find.text('Home')),
        findsNothing,
      );
      expect(find.byType(QueueTab).hitTestable(), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('reduced motion puts the pill there at once', (tester) async {
      await pumpTabletShell(tester, size: landscapeTablet, reducedMotion: true);
      await tester.tap(_place('Library'));
      await tester.pump();
      await tester.pump();
      expect(
        _pill(tester).center.dy,
        moreOrLessEquals(tester.getCenter(_place('Library')).dy),
      );
      await settleShell(tester);
    });

    testWidgets('a playlist opens its place in the bar, and one that goes '
        'closes it', (tester) async {
      await pumpTabletShell(tester, size: landscapeTablet);
      double home() => tester.getCenter(_place('Home')).dy;
      double shown(int number) => tester
          .widget<Opacity>(
            find
                .descendant(of: _cover(number), matching: find.byType(Opacity))
                .first,
          )
          .opacity;
      Future<void> change(List<int> lists, {required bool grows}) async {
        final from = home();
        showPlaylists(tester, [for (final i in lists) testPlaylist(i)]);
        await tester.pump();
        // Nothing has moved in the first frame.
        expect(home(), moreOrLessEquals(from, epsilon: 1));
        if (grows) expect(shown(lists.last), 0);
        await tester.pump(const Duration(milliseconds: 60));
        final between = home();
        if (grows) expect(shown(lists.last), inExclusiveRange(0, 1));
        await settleShell(tester);
        expect(between, inExclusiveRange(min(from, home()), max(from, home())));
        expect(home(), grows ? lessThan(from) : greaterThan(from));
      }

      final empty = home();
      await change([1], grows: true);
      await change([1, 2], grows: true);
      await change([1], grows: false);
      await change([], grows: false);
      expect(home(), moreOrLessEquals(empty));
      expect(tester.takeException(), isNull);
    });

    testWidgets('the first three playlists of the Library stand under the '
        'places as pockets, with a badge while they play', (tester) async {
      await pumpTabletShell(
        tester,
        size: landscapeTablet,
        playlists: [
          for (final i in [4, 2, 1, 3]) testPlaylist(i),
        ],
        playingPlaylist: 'list-2',
      );
      expect(_cover(4), findsNothing);
      final tops = [
        for (final i in [1, 2, 3]) tester.getRect(_cover(i)).top,
      ];
      expect(tops[0], greaterThan(tester.getRect(_place('Settings')).bottom));
      expect(tops[1] - tops[0], 56);
      expect(tops[2] - tops[1], 56);
      expect(
        [
          for (final pocket in tester.widgetList<NavigationPocket>(
            find.descendant(of: _bar, matching: find.byType(NavigationPocket)),
          ))
            pocket.playing,
        ],
        [false, true, false],
      );
      // The badge stands on the pocket's corner, inside the panel.
      final badge = tester.getRect(
        find.descendant(
          of: _cover(2),
          matching: find.byKey(const ValueKey('navigation-pocket-playing')),
        ),
      );
      final pocket = tester.getRect(
        find.descendant(of: _cover(2), matching: find.byType(LibraryPocket)),
      );
      expect(pocket.contains(badge.center), isTrue);
      expect(badge.right, lessThan(tester.getRect(_cover(2)).right));
    });

    testWidgets('a playlist opens in the Library with the pill on its cover, '
        'and Library leaves it', (tester) async {
      await pumpTabletShell(
        tester,
        size: landscapeTablet,
        playlists: [for (var i = 1; i <= 3; i++) testPlaylist(i)],
      );
      await tester.tap(_cover(2));
      await settleShell(tester);
      final page = find.byType(LibraryTracksFolderScreen);
      expect(page, findsOneWidget);
      expect(
        _pill(tester).center.dy,
        moreOrLessEquals(tester.getCenter(_cover(2)).dy),
      );
      expect(
        find.descendant(of: _bar, matching: find.text('Library')),
        findsNothing,
      );

      // Another playlist replaces it instead of lying over it.
      await tester.tap(_cover(3));
      await settleShell(tester);
      expect(find.byType(LibraryTracksFolderScreen), findsOneWidget);

      await tester.tap(_place('Library'));
      await settleShell(tester);
      expect(page, findsNothing);
      expect(desktopSidebarLink.value, isNull);
      expect(
        _pill(tester).center.dy,
        moreOrLessEquals(tester.getCenter(_place('Library')).dy),
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('Library shows its own page after another tab left a '
        'playlist open', (tester) async {
      await pumpTabletShell(
        tester,
        size: landscapeTablet,
        playlists: [testPlaylist(1)],
      );
      await tester.tap(_cover(1));
      await settleShell(tester);
      await tester.tap(_place('Home'));
      await settleShell(tester);
      expect(
        _pill(tester).center.dy,
        moreOrLessEquals(tester.getCenter(_place('Home')).dy),
      );
      await tester.tap(_place('Library'));
      await settleShell(tester);
      expect(
        find.byType(LibraryTracksFolderScreen, skipOffstage: false),
        findsNothing,
      );
      expect(find.byType(QueueTab).hitTestable(), findsOneWidget);
    });

    testWidgets('back leaves a playlist for the Library', (tester) async {
      await pumpTabletShell(
        tester,
        size: landscapeTablet,
        playlists: [testPlaylist(1)],
      );
      await tester.tap(_cover(1));
      await settleShell(tester);
      await tester.binding.handlePopRoute();
      await settleShell(tester);
      expect(find.byType(LibraryTracksFolderScreen), findsNothing);
      expect(
        _pill(tester).center.dy,
        moreOrLessEquals(tester.getCenter(_place('Library')).dy),
      );
    });

    testWidgets('holding a cover opens the playlist\'s menu', (tester) async {
      await pumpTabletShell(
        tester,
        size: landscapeTablet,
        playlists: [testPlaylist(1)],
      );
      final l10n = AppLocalizations.of(tester.element(_bar));
      final press = await tester.startGesture(tester.getCenter(_cover(1)));
      await tester.pump(kLongPressTimeout + const Duration(milliseconds: 50));
      await press.up();
      await settleShell(tester);
      expect(find.text(l10n.collectionDeletePlaylist), findsOneWidget);
      expect(find.byType(LibraryTracksFolderScreen), findsNothing);
    });

    testWidgets('the keyboard leaves the bar in its place', (tester) async {
      await pumpTabletShell(tester, size: landscapeTablet);
      final before = tester.getRect(_place('Home'));
      tester.view.viewInsets = const FakeViewPadding(bottom: 320);
      await settleShell(tester);
      expect(tester.getRect(_place('Home')), before);
    });

    testWidgets('it stands on the right in a right-to-left language', (
      tester,
    ) async {
      await pumpTabletShell(tester, size: landscapeTablet, rtl: true);
      expect(tester.getRect(_bar).right, landscapeTablet.width);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a window turned to it opens it out of its pill', (
      tester,
    ) async {
      await pumpTabletShell(tester, size: uprightTablet);
      expect(_bar, findsNothing);
      tester.view.physicalSize = landscapeTablet;
      await tester.pump();
      double open() => tester
          .widget<ClipRRect>(
            find.descendant(of: _bar, matching: find.byType(ClipRRect)).first,
          )
          .clipper!
          .getClip(const Size(72, 776))
          .height;
      final first = open();
      await tester.pump(const Duration(milliseconds: 60));
      expect(open(), greaterThan(first));
      await settleShell(tester);
      expect(
        open(),
        moreOrLessEquals(
          tester.getRect(_place('Settings')).bottom -
              tester.getRect(_place('Home')).top +
              16,
        ),
      );
      expect(tester.takeException(), isNull);
    });
  });

  testWidgets('the side bar stops opening immediately on reduced motion', (
    tester,
  ) async {
    final bar = ProviderScope(
      overrides: [tabletBarPlaylistsProvider.overrideWithValue(const [])],
      child: MaterialApp(
        theme: AppTheme.light(),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Align(
          alignment: AlignmentDirectional.centerStart,
          child: TabletNavigationBar(
            destinations: [
              for (final label in ['A', 'B', 'C', 'D'])
                NavigationDestination(
                  icon: const Icon(Icons.circle),
                  label: label,
                ),
            ],
            opens: true,
            selectedIndex: 0,
            onDestinationSelected: (_) {},
            openPlaylistId: null,
            onOpenPlaylist: (_) {},
          ),
        ),
      ),
    );
    double progress() {
      final clip = tester.widget<ClipRRect>(
        find.descendant(of: _bar, matching: find.byType(ClipRRect)).first,
      );
      return (clip.clipper! as NavigationBarOpening).opening.value;
    }

    await tester.pumpWidget(bar);
    await tester.pump(const Duration(milliseconds: 30));
    expect(progress(), inExclusiveRange(0, 1));
    final dispatcher = tester.platformDispatcher;
    addTearDown(dispatcher.clearAccessibilityFeaturesTestValue);
    dispatcher.accessibilityFeaturesTestValue = const FakeAccessibilityFeatures(
      disableAnimations: true,
    );
    await tester.pump();
    expect(progress(), 1);
    dispatcher.clearAccessibilityFeaturesTestValue();
    await tester.pumpWidget(
      MaterialMotionScope(tier: MaterialMotionTier.low, child: bar),
    );
    expect(progress(), 1);
    await tester.pumpAndSettle();
  });

  testWidgets('a low window keeps the places and drops covers', (tester) async {
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    Future<int> covers(double height) async {
      tester.view.physicalSize = Size(900, height);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            tabletBarPlaylistsProvider.overrideWithValue([
              for (var i = 1; i <= 3; i++) testPlaylist(i),
            ]),
          ],
          child: MaterialApp(
            theme: AppTheme.light(),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Align(
              alignment: AlignmentDirectional.centerStart,
              child: TabletNavigationBar(
                destinations: [
                  for (final label in ['A', 'B', 'C', 'D', 'E'])
                    NavigationDestination(
                      icon: const Icon(Icons.circle_outlined),
                      label: label,
                    ),
                ],
                selectedIndex: 0,
                onDestinationSelected: (_) {},
                openPlaylistId: null,
                onOpenPlaylist: (_) {},
              ),
            ),
          ),
        ),
      );
      await settleShell(tester);
      expect(tester.takeException(), isNull);
      expect(tester.getRect(_place('E')).bottom, lessThan(height - 12));
      return find
          .descendant(of: _bar, matching: find.byType(NavigationPocket))
          .evaluate()
          .length;
    }

    expect(await covers(560), 3);
    expect(await covers(470), 2);
    expect(await covers(360), 0);
    expect(await covers(280), 0);
  });

  group('upright', () {
    late StreamController<MediaItem?> items;
    setUp(() => items = StreamController<MediaItem?>.broadcast());
    tearDown(() => items.close());

    final floating = find.byType(FloatingNavigationBar);

    testWidgets('the bar alone stands in the middle and moves aside for the '
        'player', (tester) async {
      await pumpTabletShell(tester, size: uprightTablet, items: items.stream);
      final alone = tester.getRect(floating);
      expect(alone.center.dx, uprightTablet.width / 2);
      expect(alone.width, lessThan(420));

      items.add(_song);
      await tester.pump();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 40));
      await tester.pump(const Duration(milliseconds: 40));
      // On its way the player is behind the bar's end, which moves off.
      final moving = tester.getRect(floating);
      expect(moving.left, lessThan(alone.left));
      expect(moving.left, greaterThan(16));
      await settleShell(tester);

      final bar = tester.getRect(floating);
      final player = _player(tester);
      expect(bar.left, 16);
      expect(player.left, bar.right + FloatingChrome.gap);
      expect(player.right, uprightTablet.width - 16);
      expect(player.top, bar.top);
      expect(player.bottom, bar.bottom);
      expect(_next, findsOneWidget);

      items.add(null);
      await settleShell(tester);
      expect(tester.getRect(floating), alone);
      expect(tester.takeException(), isNull);
    });

    testWidgets('the row mirrors in a right-to-left language', (tester) async {
      await pumpTabletShell(
        tester,
        size: uprightTablet,
        items: items.stream,
        rtl: true,
      );
      items.add(_song);
      await settleShell(tester);
      final bar = tester.getRect(floating);
      expect(bar.right, uprightTablet.width - 16);
      expect(_player(tester).right, bar.left - FloatingChrome.gap);
      expect(_player(tester).left, 16);
    });

    testWidgets('reduced motion changes the row at once', (tester) async {
      await pumpTabletShell(
        tester,
        size: uprightTablet,
        items: items.stream,
        reducedMotion: true,
      );
      items.add(_song);
      await tester.pump();
      await tester.pump();
      expect(tester.getRect(floating).left, 16);
      items.add(null);
      await tester.pump();
      await tester.pump();
      await tester.pump();
      expect(tester.getCenter(floating).dx, uprightTablet.width / 2);
      await settleShell(tester);
    });

    testWidgets('a narrow player leaves out Next, and a window without room '
        'for both stacks them', (tester) async {
      await pumpTabletShell(
        tester,
        // The test font is wider than the app's.
        size: const Size(680, 765),
        items: items.stream,
      );
      items.add(_song);
      await settleShell(tester);
      var bar = tester.getRect(floating);
      expect(_player(tester).left, bar.right + FloatingChrome.gap);
      expect(_next, findsNothing);
      expect(
        find.descendant(
          of: find.byType(MiniPlayer),
          matching: findAppIcon(Icons.pause),
        ),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);

      await tester.pumpWidget(const SizedBox());
      await pumpTabletShell(
        tester,
        size: const Size(600, 765),
        items: items.stream,
        textScale: 2,
      );
      items.add(_song);
      await settleShell(tester);
      bar = tester.getRect(floating);
      expect(_player(tester).bottom, bar.top - FloatingChrome.gap);
      expect(_player(tester).width, bar.width);
      expect(_next, findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a chosen tab changes the pill inside the row', (tester) async {
      await pumpTabletShell(tester, size: uprightTablet, items: items.stream);
      items.add(_song);
      await settleShell(tester);
      ShellNavigationService.requestTab(ShellTab.library);
      await settleShell(tester);
      expect(tester.getRect(floating).left, 16);
      expect(tester.widget<FloatingNavigationBar>(floating).selectedIndex, 1);
    });
  });

  testWidgets('the bar stands in the middle while a song\'s row holds the '
      'player', (tester) async {
    final away = ValueNotifier(0.0);
    final docked = ValueNotifier(1.0);
    addTearDown(away.dispose);
    addTearDown(docked.dispose);
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: Align(
          alignment: Alignment.bottomCenter,
          child: FloatingChromeRow(
            barWidth: 300,
            away: away,
            docked: docked,
            bar: const SizedBox(key: ValueKey('bar'), height: 64),
            player: (beside) {
              beside.open.value = 1;
              return const SizedBox(key: ValueKey('player'), height: 64);
            },
          ),
        ),
      ),
    );
    final bar = find.byKey(const ValueKey('bar'));
    final player = find.byKey(const ValueKey('player'));
    final place = tester.getRect(player);
    expect(tester.getRect(bar).left, FloatingChromeRow.margin);
    away.value = 1;
    docked.value = 0;
    await tester.pump();
    expect(tester.getCenter(bar).dx, 400);
    // The player waits behind the bar's end, on the bar's own line.
    expect(tester.getRect(player).left, lessThan(tester.getRect(bar).right));
    expect(tester.getRect(player).top, place.top);
    away.value = 0;
    docked.value = 1;
    await tester.pump();
    expect(tester.getRect(bar).left, FloatingChromeRow.margin);
    expect(tester.getRect(player), place);
  });

  testWidgets('a pill in a new count of places stands still', (tester) async {
    final pill = NavigationPillMotion(tester, count: 3, selected: 0);
    pill.rest = (0, 50);
    expect(pill.pill, (0, 50));
    pill.reset(count: 5, selected: 2);
    pill.rest = (100, 170);
    expect(pill.pill, (100, 170));
    expect([for (final w in pill.weights(2)) w.value], [0, 0, 1, 0, 0]);
    pill.dispose();
  });
}
