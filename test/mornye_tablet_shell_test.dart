import 'package:cupertino_ui/cupertino_ui.dart' show CupertinoIcons;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/services/shell_navigation_service.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/image_cache_utils.dart';
import 'package:mornye/widgets/album_detail_header.dart';
import 'package:mornye/widgets/desktop/desktop_navigation.dart';
import 'package:mornye/widgets/mornye_tablet_player.dart';
import 'package:mornye/widgets/mornye_tablet_scope.dart';
import 'package:mornye/widgets/mornye_tablet_shell.dart';
import 'package:shared_preferences/shared_preferences.dart';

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

/// A tablet's frame around [page], with what it opened in the result.
Future<List<String>> _pump(
  WidgetTester tester, {
  Size size = _landscape,
  TextDirection direction = TextDirection.ltr,
  Widget page = const SizedBox.expand(),
}) async {
  SharedPreferences.setMockInitialValues({});
  mornyeTabletSidebar.value = false;
  addTearDown(() => mornyeTabletSidebar.value = false);
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final opened = <String>[];
  await tester.pumpWidget(
    ProviderScope(
      child: MaterialApp(
        theme: MornyeTheme.build(Brightness.dark),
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

  test('the player is a capsule under a wide page and fills a narrow one', () {
    expect(MornyeTabletPlayer.widthFor(995), closeTo(835.8, 0.1));
    expect(MornyeTabletPlayer.widthFor(1400), 1000);
    expect(MornyeTabletPlayer.widthFor(695), 695);
  });
}
