import 'dart:convert';

import 'package:audio_service/audio_service.dart';
import 'package:cupertino_ui/cupertino_ui.dart' show CupertinoIcons;
import 'package:flutter/rendering.dart' show debugOnProfilePaint;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/models/home_pin.dart';
import 'package:mornye/providers/home_pins_provider.dart';
import 'package:mornye/providers/music_player_provider.dart';
import 'package:mornye/services/shell_navigation_service.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/image_cache_utils.dart';
import 'package:mornye/widgets/album_detail_header.dart';
import 'package:mornye/widgets/app_icon.dart';
import 'package:mornye/widgets/app_sliver_header.dart' show SidebarRootPage;
import 'package:mornye/widgets/desktop/desktop_navigation.dart';
import 'package:mornye/widgets/mornye_tablet_player.dart';
import 'package:mornye/widgets/mornye_tablet_scope.dart';
import 'package:mornye/widgets/mornye_tablet_shell.dart';
import 'package:mornye/widgets/player_playback_controls.dart';
import 'package:mornye/widgets/profile_avatar.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/app_icon_finder.dart';

const _landscape = Size(1194, 834);
const _upright = Size(834, 1194);

const _destinations = [
  DesktopDestination(
    tab: ShellTab.home,
    icon: CupertinoIcons.house,
    selectedIcon: CupertinoIcons.house_fill,
    label: 'Home',
  ),
  DesktopDestination(
    tab: ShellTab.library,
    icon: CupertinoIcons.music_albums,
    selectedIcon: CupertinoIcons.music_albums_fill,
    label: 'Library',
  ),
  DesktopDestination(
    tab: ShellTab.search,
    icon: CupertinoIcons.search,
    selectedIcon: CupertinoIcons.search,
    label: 'Search',
  ),
];

const _links = [
  DesktopSidebarLink(
    id: 'artists',
    icon: CupertinoIcons.music_mic,
    label: 'Artists',
  ),
];

final _bar = find.byType(MornyeTabletTabBar);
final _sidebar = find.byType(MornyeTabletSidebar);
final _toggle = find.byKey(const ValueKey('mornye-tablet-sidebar'));
const _page = ValueKey('page');
const _page2 = ValueKey('bar action');

class _Controller implements MusicPlayerController {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// A tablet's frame around [page], with what it opened in the result.
Future<List<String>> _pump(
  WidgetTester tester, {
  Size size = _landscape,
  TextDirection direction = TextDirection.ltr,
  Widget page = const SizedBox.expand(),
  Map<String, Object> saved = const {},
  Brightness brightness = Brightness.dark,
}) async {
  SharedPreferences.setMockInitialValues(saved);
  mornyeTabletSidebar.value = false;
  addTearDown(() => mornyeTabletSidebar.value = false);
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final opened = <String>[];
  await tester.pumpWidget(
    ProviderScope(
      child: MaterialApp(
        theme: MornyeTheme.build(brightness),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Directionality(
          textDirection: direction,
          child: MornyeTabletFrame(
            destinations: _destinations,
            selected: ShellTab.home,
            onSelected: (tab) => opened.add(tab.name),
            onSearch: () => opened.add('search field'),
            libraryLinks: _links,
            onOpenLibraryLink: opened.add,
            onOpenPin: (pin) => opened.add(pin.key),
            blurEnabled: false,
            child: KeyedSubtree(key: _page, child: page),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return opened;
}

void main() {
  testWidgets('the tabs lie in the middle of the top and open their page', (
    tester,
  ) async {
    final opened = await _pump(tester);
    expect(tester.getCenter(_bar).dx, _landscape.width / 2);
    expect(tester.getRect(_bar).bottom, lessThan(kToolbarHeight));
    expect(_sidebar, findsNothing);
    expect(tester.getSize(find.byKey(_page)), _landscape);

    await tester.tap(find.text('Library'));
    await tester.tap(find.byKey(const ValueKey('mornye-tablet-search')));
    expect(opened, ['library', 'search field']);
  });

  for (final direction in TextDirection.values) {
    testWidgets('the sidebar takes the place of the tabs beside the page '
        '(${direction.name})', (tester) async {
      final opened = await _pump(tester, direction: direction);
      await tester.tap(_toggle);
      await tester.pumpAndSettle();

      final page = tester.getRect(find.byKey(_page));
      final sidebar = tester.getRect(_sidebar);
      expect(sidebar.width, MornyeTabletFrame.sidebarWidth);
      expect(page.width, _landscape.width - sidebar.width);
      expect(page.overlaps(sidebar.deflate(1)), isFalse);
      expect(sidebar.left < page.left, direction == TextDirection.ltr);
      expect(_bar, findsNothing);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getBool('mornye_tablet_sidebar'), isTrue);

      // A row opens its page and leaves the sidebar where it is.
      await tester.tap(find.text('Artists'));
      await tester.pumpAndSettle();
      expect(opened, ['artists']);
      expect(_sidebar, findsOneWidget);

      // A push toward its edge brings the tabs back.
      await tester.fling(
        _sidebar,
        Offset(direction == TextDirection.ltr ? -200 : 200, 0),
        1200,
      );
      await tester.pumpAndSettle();
      expect(_sidebar, findsNothing);
      expect(_bar, findsOneWidget);
      expect(prefs.getBool('mornye_tablet_sidebar'), isFalse);
    });
  }

  testWidgets('reversing before the first frame keeps the tabs', (
    tester,
  ) async {
    await _pump(tester);
    await tester.tap(_toggle);
    await tester.tap(_toggle);
    await tester.pumpAndSettle();
    expect(mornyeTabletSidebar.value, isFalse);
    expect(_sidebar, findsNothing);
    expect(_bar, findsOneWidget);
  });

  for (final size in [_landscape, _upright]) {
    testWidgets('a cancelled sidebar drag restores its position on $size', (
      tester,
    ) async {
      await _pump(tester, size: size);
      await tester.tap(_toggle);
      await tester.pumpAndSettle();
      final home = tester.getRect(_sidebar);
      final finger = await tester.startGesture(home.center);
      await finger.moveBy(const Offset(-30, 0));
      await finger.moveBy(const Offset(-170, 0));
      await tester.pump();
      expect(tester.getRect(_sidebar).left, lessThan(-140));
      await finger.cancel();
      await tester.pumpAndSettle();
      expect(tester.getRect(_sidebar), home);
      expect(mornyeTabletSidebar.value, size == _landscape);
    });
  }

  testWidgets('pushing to the edge before release keeps the next tap', (
    tester,
  ) async {
    await _pump(tester);
    await tester.tap(_toggle);
    await tester.pumpAndSettle();
    final finger = await tester.startGesture(tester.getCenter(_sidebar));
    await finger.moveBy(const Offset(-30, 0));
    await finger.moveBy(const Offset(-300, 0));
    await tester.pump();
    await finger.up();
    await tester.pumpAndSettle();
    expect(mornyeTabletSidebar.value, isFalse);
    expect(_sidebar, findsNothing);
    await tester.tap(_toggle);
    await tester.pumpAndSettle();
    expect(_sidebar, findsOneWidget);
  });

  testWidgets('the sidebar can come back from the edge on the same drag', (
    tester,
  ) async {
    await _pump(tester, size: _upright, direction: TextDirection.rtl);
    await tester.tap(_toggle);
    await tester.pumpAndSettle();
    final home = tester.getRect(_sidebar);
    final finger = await tester.startGesture(home.center);
    await finger.moveBy(const Offset(30, 0));
    await finger.moveBy(const Offset(300, 0));
    await tester.pump();
    expect(tester.getRect(_sidebar).left, home.right);
    await finger.moveBy(const Offset(-80, 0));
    await tester.pump();
    expect(tester.getRect(_sidebar).left, closeTo(home.right - 80, .01));
    await finger.cancel();
    await tester.pumpAndSettle();
    expect(tester.getRect(_sidebar), home);
  });

  testWidgets('sliding a resting sidebar reuses the painted rows', (
    tester,
  ) async {
    await _pump(tester);
    await tester.tap(_toggle);
    await tester.pumpAndSettle();
    final finger = await tester.startGesture(tester.getCenter(_sidebar));
    await finger.moveBy(const Offset(-30, 0));
    await tester.pump();
    final label = tester.renderObject(find.text('Artists'));
    final oldPaint = debugOnProfilePaint;
    var paints = 0;
    debugOnProfilePaint = (object) {
      oldPaint?.call(object);
      if (object == label) paints++;
    };
    addTearDown(() => debugOnProfilePaint = oldPaint);
    var last = tester.getTopLeft(_sidebar).dx;
    for (var i = 0; i < 12; i++) {
      await finger.moveBy(const Offset(-4, 0));
      await tester.pump(const Duration(microseconds: 8333));
      final x = tester.getTopLeft(_sidebar).dx;
      expect(x, closeTo(last - 4, .001));
      last = x;
    }
    expect(paints, 0);
    await finger.cancel();
    await tester.pumpAndSettle();
  });

  testWidgets('a cover is not read again as the sidebar comes', (tester) async {
    final widths = <int>{};
    await _pump(
      tester,
      page: Builder(
        builder: (context) {
          widths.add(detailHeaderCoverCacheWidth(context));
          return const SizedBox.expand();
        },
      ),
    );
    await tester.tap(_toggle);
    await tester.pumpAndSettle();
    expect(tester.getSize(find.byKey(_page)).width, lessThan(1000));
    expect(widths, hasLength(1));
  });

  testWidgets('an upright tablet has the sidebar over its page', (
    tester,
  ) async {
    final opened = await _pump(tester, size: _upright);
    await tester.tap(_toggle);
    await tester.pumpAndSettle();
    expect(_sidebar, findsOneWidget);
    expect(tester.getSize(find.byKey(_page)), _upright);

    await tester.tap(find.text('Artists'));
    await tester.pumpAndSettle();
    expect(opened, ['artists']);
    expect(_sidebar, findsNothing);

    // So does a touch on the page beside it.
    await tester.tap(_toggle);
    await tester.pumpAndSettle();
    await tester.tapAt(const Offset(700, 600));
    await tester.pumpAndSettle();
    expect(_sidebar, findsNothing);
    expect(opened, ['artists']);
  });

  testWidgets('a toolbar shares the row of the tabs only with room for it', (
    tester,
  ) async {
    late MornyeTabletScope scope;
    late double top;
    final page = Builder(
      builder: (context) {
        scope = MornyeTabletScope.maybeOf(context)!;
        top = MediaQuery.paddingOf(context).top;
        return const SizedBox.expand();
      },
    );
    await _pump(tester, page: page);
    expect(scope.barWidth, tester.getSize(_bar).width);
    expect(scope.rootInset, MornyeTabletTabBar.extent);
    expect(top, 0);

    await _pump(tester, size: const Size(640, 1000), page: page);
    expect(scope.barWidth, isNull);
    expect(scope.rootInset, 0);
    expect(top, MornyeTabletTabBar.extent);
  });

  testWidgets('a turned tablet keeps its page', (tester) async {
    final field = GlobalKey();
    await _pump(
      tester,
      page: Scaffold(
        body: Center(child: TextField(key: field)),
      ),
    );
    await tester.enterText(find.byKey(field), 'kept');
    tester.view.physicalSize = _upright;
    await tester.pumpAndSettle();
    expect(find.text('kept'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('an album has its details beside the cover', (tester) async {
    const cover = ValueKey('cover');
    const picture = ColoredBox(key: cover, color: Colors.teal);
    Widget album({required bool immersive}) => Scaffold(
      body: CustomScrollView(
        key: ValueKey(immersive),
        slivers: [
          AlbumDetailHeader(
            title: 'Album',
            expandedHeight: 534,
            showTitleInAppBar: false,
            immersive: immersive,
            squareArtwork: immersive,
            background: immersive ? picture : const SizedBox.expand(),
            coverBuilder: immersive ? null : (_, _) => picture,
            subtitle: const Text('Artist'),
            actions: AlbumPlayActions(
              playLabel: 'Play',
              shuffleTooltip: 'Shuffle',
              onPlay: () {},
              onShuffle: () {},
            ),
          ),
          const SliverToBoxAdapter(child: SizedBox(height: 2000)),
        ],
      ),
    );
    double barTitle() => tester
        .widget<AnimatedOpacity>(
          find.descendant(
            of: find.byType(SliverAppBar),
            matching: find.byType(AnimatedOpacity),
          ),
        )
        .opacity;

    for (final immersive in [false, true]) {
      await _pump(tester, page: album(immersive: immersive));
      final square = tester.getRect(find.byKey(cover));
      final title = tester.getRect(find.text('Album').last);
      final play = tester.getRect(find.byType(HeaderFilledButton));
      final shuffle = tester.getRect(find.byTooltip('Shuffle'));
      expect(square.width, square.height);
      expect(title.left, greaterThan(square.right));
      expect(title.top, lessThan(square.center.dy));
      expect(play.left, moreOrLessEquals(title.left, epsilon: 1));
      expect(play.bottom, lessThanOrEqualTo(square.bottom + 2));
      expect(shuffle.left, greaterThan(play.right));

      // The toolbar takes the name once it has left, before the cover does.
      expect(barTitle(), 0);
      await tester.drag(find.byType(CustomScrollView), const Offset(0, -90));
      await tester.pumpAndSettle();
      expect(barTitle(), 1);
      expect(tester.takeException(), isNull);
    }
  });

  testWidgets('the sidebar lists the pins, which fold, over the profile', (
    tester,
  ) async {
    final tabs = <ShellTab>[];
    final shell = Object();
    ShellNavigationService.registerTabSelectionHandler(
      owner: shell,
      handler: tabs.add,
    );
    addTearDown(
      () => ShellNavigationService.unregisterTabSelectionHandler(shell),
    );
    addTearDown(() => mornyeTabletFolded.value = const {});
    final opened = await _pump(
      tester,
      page: const Align(
        alignment: Alignment.topRight,
        child: HomeProfileButton(),
      ),
      saved: {
        HomePinsNotifier.prefsKey: jsonEncode([
          HomePin.artist(name: 'Mira Solen').toJson(),
          HomePin.loved.toJson(),
        ]),
      },
    );
    final avatar = find.byType(HomeProfileButton);
    expect(avatar.hitTestable(), findsOneWidget);
    await tester.tap(_toggle);
    await tester.pumpAndSettle();

    // The sidebar's own row takes the avatar's place.
    expect(avatar.hitTestable(), findsNothing);
    await tester.tap(find.byKey(const ValueKey('mornye-tablet-account')));
    expect(tabs, [ShellTab.settings]);

    final pin = find.text('Mira Solen');
    final open = tester.getRect(
      find.byKey(const ValueKey('mornye-tablet-pins')),
    );
    expect(tester.getRect(pin).top, greaterThan(open.bottom));
    expect(
      tester.getRect(pin).bottom,
      lessThan(tester.getRect(find.text('Artists')).top),
    );
    await tester.tap(pin);
    expect(opened, ['artist:mira solen']);

    await tester.tap(find.text('Pinned'));
    await tester.pumpAndSettle();
    expect(pin, findsNothing);
    expect(find.text('Artists'), findsOneWidget);
  });

  testWidgets('every icon of the sidebar has the accent and no name does', (
    tester,
  ) async {
    await _pump(tester);
    await tester.tap(_toggle);
    await tester.pumpAndSettle();
    final scheme = Theme.of(tester.element(_sidebar)).colorScheme;
    for (final (icon, name) in [
      (CupertinoIcons.house, 'Home'),
      (CupertinoIcons.music_mic, 'Artists'),
    ]) {
      expect(tester.widget<AppIcon>(findAppIcon(icon)).color, scheme.primary);
      expect(
        tester.widget<Text>(find.text(name)).style!.color,
        scheme.onSurface,
      );
    }
  });

  testWidgets('a collection the sidebar opened has no way back', (
    tester,
  ) async {
    Widget album({required bool active}) => SidebarRootPage(
      active: active,
      child: Scaffold(
        body: Builder(
          builder: (context) => CustomScrollView(
            slivers: [
              ...AlbumDetailHeader(
                title: 'Album',
                expandedHeight: 534,
                showTitleInAppBar: false,
                background: const SizedBox.expand(),
                coverBuilder: (_, _) => const SizedBox.expand(),
                subtitle: const Text('Artist'),
                appBarActions: const [SizedBox(key: _page2, width: 40)],
              ).buildSlivers(context),
            ],
          ),
        ),
      ),
    );
    for (final active in [false, true]) {
      await _pump(tester, page: album(active: active));
      expect(find.byTooltip('Back'), active ? findsNothing : findsOneWidget);
      // Its buttons then end with the songs instead of near the edge.
      expect(
        _landscape.width - tester.getRect(find.byKey(_page2)).right,
        active ? 34 : 16,
      );
    }
  });

  testWidgets('a dark page leaves a light sidebar as it is', (tester) async {
    addTearDown(() => ShellNavigationService.chromeSurface.value = null);
    await _pump(tester, brightness: Brightness.light);
    await tester.tap(_toggle);
    await tester.pumpAndSettle();
    Color panel() =>
        (tester
                    .widget<DecoratedBox>(
                      find
                          .descendant(
                            of: _sidebar,
                            matching: find.byType(DecoratedBox),
                          )
                          .first,
                    )
                    .decoration
                as BoxDecoration)
            .color!;
    final plain = panel();
    ShellNavigationService.chromeSurface.value = const Color(0xff10201a);
    await tester.pumpAndSettle();
    expect(panel(), plain);
    ShellNavigationService.chromeSurface.value = const Color(0xfff6d8dc);
    await tester.pumpAndSettle();
    expect(panel(), isNot(plain));
  });

  testWidgets('the player ends in the menu, the lyrics and Up next', (
    tester,
  ) async {
    final opened = <Object>[];
    Future<void> pump(double width) => tester.pumpWidget(
      ProviderScope(
        overrides: [
          currentMediaItemProvider.overrideWithBuild(
            (ref, notifier) => Stream.value(
              const MediaItem(id: 'song', title: 'Song', artist: 'Artist'),
            ),
          ),
          playbackStateProvider.overrideWith((ref) => const Stream.empty()),
          playbackPlayingProvider.overrideWithValue(false),
          playbackLoadingProvider.overrideWithValue(false),
          musicPlayerControllerProvider.overrideWithValue(_Controller()),
        ],
        child: MaterialApp(
          theme: MornyeTheme.build(Brightness.light),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: Center(
              child: SizedBox(
                width: width,
                child: MornyeTabletPlayer(
                  cover: const SizedBox.square(
                    dimension: MornyeTabletPlayer.coverSide,
                  ),
                  titles: const Text('Song'),
                  onMore: (_) => opened.add('more'),
                  onOpenPage: opened.add,
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await pump(700);
    await tester.pump();
    for (final name in ['more', 'lyrics', 'up-next']) {
      await tester.tap(find.byKey(ValueKey('mornye-tablet-player-$name')));
    }
    expect(opened, ['more', 1, 2]);
    expect(find.byType(PlayerPlaybackModeButton), findsNWidgets(2));

    await pump(500);
    await tester.pump();
    expect(find.byType(PlayerPlaybackModeButton), findsNothing);
    expect(tester.takeException(), isNull);
  });

  test('the player is a capsule under a page and fills a narrow one', () {
    expect(MornyeTabletPlayer.widthFor(930), closeTo(688.2, 0.1));
    expect(MornyeTabletPlayer.widthFor(1376), 780);
    expect(MornyeTabletPlayer.widthFor(834), 640);
    expect(MornyeTabletPlayer.widthFor(600), 600);
  });
}
