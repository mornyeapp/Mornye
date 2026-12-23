import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/screens/radio_tab.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/adaptive_layout.dart' show AdaptiveUiScaler;
import 'package:mornye/utils/android_tv.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/widgets/app_choice_chip.dart' show AppChoiceChipGroup;
import 'package:mornye/widgets/library_view_toggle.dart' show LibraryPill;
import 'package:mornye/widgets/mornye_chrome.dart';
import 'package:mornye/widgets/radio/radio_tab_toolbar.dart';

/// A stand-in page that scrolls like the real ones, led by a computer's
/// toolbar with [buttons] and [search] where the tab gives one.
Widget _page(String name, {List<Widget> buttons = const [], Widget? search}) =>
    Builder(
      builder: (context) => CustomScrollView(
        slivers: [
          ...radioTabHeader(context, buttons: buttons, search: search),
          SliverList.builder(
            itemCount: 30,
            itemBuilder: (_, index) => ListTile(title: Text('$name $index')),
          ),
        ],
      ),
    );

/// A stand-in page that records each time it is created.
class _CountedPage extends StatefulWidget {
  const _CountedPage(this.name, this.created);

  final String name;
  final List<String> created;

  @override
  State<_CountedPage> createState() => _CountedPageState();
}

class _CountedPageState extends State<_CountedPage> {
  @override
  void initState() {
    super.initState();
    widget.created.add(widget.name);
  }

  @override
  Widget build(BuildContext context) => _page(widget.name);
}

Future<AppLocalizations> _pump(
  WidgetTester tester, {
  required bool mornye,
  List<Widget>? pages,
  double? interfaceSize,
}) async {
  tester.view.physicalSize = const Size(400, 900);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  addTearDown(() => radioTabPage.value = RadioTabPage.stations);
  await tester.pumpWidget(
    ProviderScope(
      child: MaterialApp(
        theme: mornye ? MornyeTheme.build(Brightness.dark) : AppTheme.light(),
        localizationsDelegates: appLocalizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        // With an [interfaceSize] the app is laid out in a scaled window.
        builder: interfaceSize == null
            ? null
            : (context, child) =>
                  AdaptiveUiScaler(userScale: interfaceSize, child: child!),
        home: RadioTab(
          pages: pages ?? [_page('station'), _page('show'), _page('book')],
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return AppLocalizations.of(tester.element(find.byType(RadioTab)));
}

void main() {
  for (final mornye in [false, true]) {
    final style = mornye ? 'Mornye' : 'Material';

    testWidgets('Radio switches between its three pages ($style)', (
      tester,
    ) async {
      final l10n = await _pump(tester, mornye: mornye);
      // A Material phone switches with the Library's pills.
      final switcher = mornye
          ? find.byType(MornyeSegmentedControl)
          : find.byKey(const ValueKey('radio-page-pills'));
      expect(switcher, findsOneWidget);
      expect(find.byType(TabBar), findsNothing);
      if (!mornye) expect(find.byType(MornyeSegmentedControl), findsNothing);
      expect(find.text(l10n.navRadio), findsWidgets);
      expect(find.text('station 0'), findsOneWidget);

      await tester.tap(
        find.descendant(
          of: switcher,
          matching: find.text(l10n.libraryPodcasts),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('show 0'), findsOneWidget);
      expect(find.text('station 0'), findsNothing);
      expect(radioTabPage.value, RadioTabPage.podcasts);

      // A link that opens a book picks the page first.
      radioTabPage.value = RadioTabPage.audiobooks;
      await tester.pumpAndSettle();
      expect(find.text('book 0'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('Mornye pages follow a swipe, and the selection moves as the '
      'page passes halfway', (tester) async {
    await _pump(tester, mornye: true);
    int selected() => tester
        .widget<MornyeSegmentedControl>(find.byType(MornyeSegmentedControl))
        .selectedIndex;
    final finger = await tester.startGesture(
      tester.getCenter(find.text('station 2')),
    );
    await finger.moveBy(const Offset(-40, 0));
    await finger.moveBy(const Offset(-100, 0));
    await tester.pump();
    // Both pages show under the finger, the new one beside the old.
    expect(find.text('station 2'), findsOneWidget);
    expect(find.text('show 2'), findsOneWidget);
    expect(selected(), 0);
    await finger.moveBy(const Offset(-120, 0));
    await tester.pump();
    expect(selected(), 1);
    expect(radioTabPage.value, RadioTabPage.stations);
    await finger.up();
    await tester.pumpAndSettle();
    expect(find.text('station 2'), findsNothing);
    expect(radioTabPage.value, RadioTabPage.podcasts);
    expect(selected(), 1);

    // The page swiped to scrolls with the header, as one opened by a tap.
    await tester.drag(find.text('show 6'), const Offset(0, -600));
    await tester.pumpAndSettle();
    expect(find.text('show 0'), findsNothing);
    await tester.fling(find.text('show 14'), const Offset(300, 0), 1000);
    await tester.pumpAndSettle();
    expect(find.text('station 2'), findsOneWidget);
    expect(radioTabPage.value, RadioTabPage.stations);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a short Mornye swipe goes back to the page it left', (
    tester,
  ) async {
    await _pump(tester, mornye: true);
    await tester.drag(find.text('station 2'), const Offset(-120, 0));
    await tester.pumpAndSettle();
    expect(find.text('station 2'), findsOneWidget);
    expect(find.text('show 2'), findsNothing);
    expect(radioTabPage.value, RadioTabPage.stations);
    expect(
      tester
          .widget<MornyeSegmentedControl>(find.byType(MornyeSegmentedControl))
          .selectedIndex,
      0,
    );
  });

  testWidgets('on a desktop, Mornye pages change only by the segmented '
      'control', (tester) async {
    debugDesktopPlatformOverride = true;
    addTearDown(() => debugDesktopPlatformOverride = null);
    await _pump(tester, mornye: true);
    await tester.fling(find.text('station 2'), const Offset(-300, 0), 1000);
    await tester.pumpAndSettle();
    expect(find.text('station 2'), findsOneWidget);
    expect(radioTabPage.value, RadioTabPage.stations);
  });

  testWidgets('a Mornye computer takes a compact control, centered', (
    tester,
  ) async {
    debugDesktopPlatformOverride = true;
    addTearDown(() => debugDesktopPlatformOverride = null);
    await _pump(tester, mornye: true);
    tester.view.physicalSize = const Size(1000, 900);
    await tester.pumpAndSettle();
    final control = find.byType(MornyeSegmentedControl);
    expect(tester.widget<MornyeSegmentedControl>(control).compact, isTrue);
    final rect = tester.getRect(control);
    expect(rect.height, 36);
    // As wide as its labels, not the page.
    expect(rect.width, lessThanOrEqualTo(480));
    expect(rect.center.dx, closeTo(500, 0.5));
  });

  testWidgets('on a Mornye computer the title leaves with the page', (
    tester,
  ) async {
    debugDesktopPlatformOverride = true;
    addTearDown(() => debugDesktopPlatformOverride = null);
    final l10n = await _pump(tester, mornye: true);
    tester.view.physicalSize = const Size(1000, 900);
    await tester.pumpAndSettle();
    expect(find.text(l10n.navRadio).hitTestable(), findsOneWidget);
    final title = tester.getRect(find.text(l10n.navRadio));
    // Under the toolbar's row.
    expect(title.top, greaterThanOrEqualTo(52));

    await tester.drag(find.text('station 3'), const Offset(0, -700));
    await tester.pumpAndSettle();
    // No bar keeps a small title, as on the reference app's Radio page.
    expect(find.text(l10n.navRadio).hitTestable(), findsNothing);
    // The toolbar stays, and with it the switcher.
    final control = find.byType(MornyeSegmentedControl);
    expect(tester.getRect(control).center.dy, closeTo(26, 0.5));
    await tester.tap(
      find.descendant(of: control, matching: find.text(l10n.libraryPodcasts)),
    );
    await tester.pumpAndSettle();
    expect(radioTabPage.value, RadioTabPage.podcasts);
  });

  testWidgets('a Mornye computer sets the page tools in the toolbar, after '
      'the switcher', (tester) async {
    debugDesktopPlatformOverride = true;
    addTearDown(() => debugDesktopPlatformOverride = null);
    const add = Key('add');
    const search = Key('search');
    await _pump(
      tester,
      mornye: true,
      pages: [
        _page(
          'station',
          buttons: [
            IconButton(
              key: add,
              tooltip: 'Add',
              icon: const Icon(Icons.add),
              onPressed: () {},
            ),
          ],
          search: const SizedBox(key: search, height: 36, width: 400),
        ),
        _page('show'),
        _page('book'),
      ],
    );
    tester.view.physicalSize = const Size(1400, 900);
    await tester.pumpAndSettle();
    final control = tester.getRect(find.byType(MornyeSegmentedControl));
    final button = tester.getRect(find.byKey(add));
    final field = tester.getRect(find.byKey(search));
    expect(control.center.dx, closeTo(700, 0.5));
    // The toolbar's round button and short field, at its end.
    expect(button.size, const Size.square(37));
    expect(field.width, 220);
    expect(field.right, 1400 - 8);
    expect(button.right, lessThan(field.left));
    for (final rect in [control, button, field]) {
      expect(rect.center.dy, closeTo(26, 0.5));
    }

    // A narrow window moves the switcher off the tools.
    tester.view.physicalSize = const Size(640, 900);
    await tester.pumpAndSettle();
    final narrow = tester.getRect(find.byType(MornyeSegmentedControl));
    expect(narrow.right, lessThan(tester.getRect(find.byKey(add)).left));
    expect(tester.takeException(), isNull);
    // A Mac's density: buttons keep no touch padding.
  }, variant: TargetPlatformVariant.only(TargetPlatform.macOS));

  testWidgets('a Mornye page left and returned to is not built again', (
    tester,
  ) async {
    final created = <String>[];
    final l10n = await _pump(
      tester,
      mornye: true,
      pages: [
        for (final name in ['station', 'show', 'book'])
          _CountedPage(name, created),
      ],
    );
    Future<void> open(String label) async {
      await tester.tap(find.text(label));
      await tester.pumpAndSettle();
    }

    await open(l10n.libraryPodcasts);
    await open(l10n.libraryLiveRadio);
    await open(l10n.libraryAudiobooks);
    await open(l10n.libraryPodcasts);
    expect(created, ['station', 'show', 'book']);
    expect(find.text('show 0'), findsOneWidget);
    expect(find.text('station 0'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a kept Mornye page stays where it was scrolled', (tester) async {
    await _pump(tester, mornye: true);
    // A link can open another page while the header is folded away.
    Future<void> open(RadioTabPage page) async {
      radioTabPage.value = page;
      await tester.pumpAndSettle();
    }

    await tester.drag(find.text('station 6'), const Offset(0, -600));
    await tester.pumpAndSettle();
    expect(find.text('station 0'), findsNothing);
    final left = tester.getTopLeft(find.text('station 12'));

    await open(RadioTabPage.podcasts);
    expect(find.text('show 0'), findsOneWidget);
    await tester.drag(find.text('show 6'), const Offset(0, -300));
    await tester.pumpAndSettle();
    expect(find.text('show 0'), findsNothing);

    await open(RadioTabPage.stations);
    expect(tester.getTopLeft(find.text('station 12')), left);
    await open(RadioTabPage.podcasts);
    expect(find.text('show 0'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Material pages also follow a swipe', (tester) async {
    await _pump(tester, mornye: false);
    await tester.fling(find.text('station 2'), const Offset(-300, 0), 1000);
    await tester.pumpAndSettle();
    expect(find.text('show 2'), findsOneWidget);
    expect(radioTabPage.value, RadioTabPage.podcasts);
  });

  testWidgets('a Material phone pill fills as a swipe reaches its page', (
    tester,
  ) async {
    await _pump(tester, mornye: false);
    LibraryPill pill(int index) => tester.widget<LibraryPill>(
      find.byKey(ValueKey('radio-page-pill-$index')),
    );
    expect(pill(0).selected, isTrue);
    expect(pill(0).selection, 1);
    expect(pill(1).selection, 0);

    // Halfway through a drag both pills are partly filled.
    final finger = await tester.startGesture(
      tester.getCenter(find.text('station 2')),
    );
    await finger.moveBy(const Offset(-40, 0));
    await finger.moveBy(const Offset(-160, 0));
    await tester.pump();
    expect(pill(0).selection, inExclusiveRange(0, 1));
    expect(pill(1).selection, inExclusiveRange(0, 1));
    await finger.moveBy(const Offset(-200, 0));
    await finger.up();
    await tester.pumpAndSettle();
    expect(pill(1).selected, isTrue);
    expect(pill(1).selection, 1);
    expect(pill(0).selection, 0);

    // A tapped pill opens its page.
    await tester.tap(find.byKey(const ValueKey('radio-page-pill-0')));
    await tester.pumpAndSettle();
    expect(radioTabPage.value, RadioTabPage.stations);
    expect(find.text('station 0'), findsOneWidget);
    expect(pill(0).selected, isTrue);
    expect(tester.takeException(), isNull);
  });

  for (final (label, size, computer, interfaceSize) in [
    ('phone pill', const Size(400, 900), false, null),
    ('tablet pill', const Size(1000, 900), false, null),
    ('computer pill', const Size(1200, 900), true, null),
    ('small interface pill', const Size(400, 900), false, 0.8),
    ('large interface pill', const Size(400, 900), false, 1.3),
  ]) {
    testWidgets('a picked Material $label fades to its page past no other', (
      tester,
    ) async {
      if (computer) {
        debugDesktopPlatformOverride = true;
        addTearDown(() => debugDesktopPlatformOverride = null);
      }
      final created = <String>[];
      // From the last page back to the first, whose pill is always on screen.
      radioTabPage.value = RadioTabPage.audiobooks;
      await _pump(
        tester,
        mornye: false,
        pages: [
          _CountedPage('station', created),
          _CountedPage('show', created),
          _CountedPage('book', created),
        ],
        interfaceSize: interfaceSize,
      );
      tester.view.physicalSize = size;
      await tester.pumpAndSettle();
      final l10n = AppLocalizations.of(tester.element(find.byType(RadioTab)));
      // The same pills at every size; a computer's lead the page.
      final switcher = find.byKey(const ValueKey('radio-page-pills'));
      expect(find.byType(TabBar), findsNothing);
      expect(find.text('book 0'), findsOneWidget);
      await tester.tap(
        find.descendant(
          of: switcher,
          matching: find.text(l10n.libraryLiveRadio),
        ),
      );
      var faded = false;
      for (var frame = 0; frame < 40; frame++) {
        await tester.pump(const Duration(milliseconds: 16));
        final fade = tester.widget<FadeTransition>(
          find
              .ancestor(
                of: find.byType(PageView),
                matching: find.byType(FadeTransition),
              )
              .first,
        );
        if (fade.opacity.value < 0.5) faded = true;
      }
      await tester.pumpAndSettle();
      expect(faded, isTrue);
      expect(find.text('station 0'), findsOneWidget);
      expect(created, isNot(contains('show')));
      expect(radioTabPage.value, RadioTabPage.stations);
      expect(tester.binding.hasScheduledFrame, isFalse);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('a Material tablet switches with the same pills and swipes', (
    tester,
  ) async {
    await _pump(tester, mornye: false);
    tester.view.physicalSize = const Size(1000, 900);
    await tester.pumpAndSettle();
    expect(find.byType(TabBar), findsNothing);
    expect(find.byType(LibraryPill), findsNWidgets(3));
    await tester.fling(find.text('station 2'), const Offset(-400, 0), 1000);
    await tester.pumpAndSettle();
    expect(radioTabPage.value, RadioTabPage.podcasts);
    expect(
      tester
          .widget<LibraryPill>(find.byKey(const ValueKey('radio-page-pill-1')))
          .selected,
      isTrue,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('a television keeps the primary tabs', (tester) async {
    debugAndroidTvOverride = true;
    addTearDown(() => debugAndroidTvOverride = null);
    await _pump(tester, mornye: false);
    tester.view.physicalSize = const Size(1000, 900);
    await tester.pumpAndSettle();
    expect(find.byType(TabBar), findsOneWidget);
    expect(find.byType(LibraryPill), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a Material computer leads each page with one row: the title, '
      'the pills, then the search and the buttons at its end', (tester) async {
    debugDesktopPlatformOverride = true;
    addTearDown(() => debugDesktopPlatformOverride = null);
    const add = Key('add');
    const search = Key('search');
    final created = <String>[];
    final l10n = await _pump(
      tester,
      mornye: false,
      pages: [
        _page(
          'station',
          buttons: [
            IconButton(
              key: add,
              tooltip: 'Add',
              icon: const Icon(Icons.add),
              onPressed: () {},
            ),
          ],
          search: const SizedBox(key: search, height: 36),
        ),
        _CountedPage('show', created),
        _CountedPage('book', created),
      ],
    );
    tester.view.physicalSize = const Size(1200, 900);
    await tester.pumpAndSettle();
    expect(find.byType(TabBar), findsNothing);
    expect(find.byType(MornyeSegmentedControl), findsNothing);
    final title = tester.getRect(find.text(l10n.navRadio));
    final first = tester.getRect(
      find.byKey(const ValueKey('radio-page-pill-0')),
    );
    final field = tester.getRect(find.byKey(search));
    final button = tester.getRect(find.byKey(add));
    // The pills follow the title; the tools stand at the end.
    expect(first.center.dy, closeTo(title.center.dy, 2));
    expect(first.left, greaterThan(title.right));
    expect(field.width, 320);
    expect(field.right, lessThan(button.left));
    expect(button.right, greaterThan(1200 - 80));
    expect(field.center.dy, closeTo(first.center.dy, 1));

    // A page shown once is kept with its place.
    await tester.tap(find.text(l10n.libraryPodcasts));
    await tester.pumpAndSettle();
    expect(radioTabPage.value, RadioTabPage.podcasts);
    expect(find.text('show 0'), findsOneWidget);
    expect(find.text('station 0'), findsNothing);
    await tester.tap(find.text(l10n.libraryLiveRadio).hitTestable());
    await tester.pumpAndSettle();
    await tester.tap(find.text(l10n.libraryPodcasts).hitTestable());
    await tester.pumpAndSettle();
    expect(created, ['show']);
    // A swipe does not change the page on a computer.
    await tester.fling(find.text('show 2'), const Offset(-300, 0), 1000);
    await tester.pumpAndSettle();
    expect(radioTabPage.value, RadioTabPage.podcasts);
    expect(tester.takeException(), isNull);
  });

  testWidgets('reduced motion swaps a Material computer page without a fade', (
    tester,
  ) async {
    debugDesktopPlatformOverride = true;
    addTearDown(() => debugDesktopPlatformOverride = null);
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    const add = Key('add');
    final l10n = await _pump(
      tester,
      mornye: false,
      pages: [
        _page(
          'station',
          buttons: [
            IconButton(
              key: add,
              tooltip: 'Add',
              icon: const Icon(Icons.add),
              onPressed: () {},
            ),
          ],
        ),
        _page('show'),
        _page('book'),
      ],
    );
    tester.view.physicalSize = const Size(1200, 900);
    await tester.pumpAndSettle();
    expect(find.byKey(add), findsOneWidget);
    await tester.tap(find.text(l10n.libraryPodcasts));
    await tester.pump();
    final fade = tester.widget<FadeTransition>(
      find
          .ancestor(
            of: find.text('show 0'),
            matching: find.byType(FadeTransition),
          )
          .first,
    );
    expect(fade.opacity.value, 1);
    // The page's tools leave at once too.
    await tester.pump();
    expect(find.byKey(add), findsNothing);
  });

  testWidgets('a Material computer holds the title and pills still while a '
      'page and its tools change', (tester) async {
    debugDesktopPlatformOverride = true;
    addTearDown(() => debugDesktopPlatformOverride = null);
    const add = Key('add');
    final l10n = await _pump(
      tester,
      mornye: false,
      pages: [
        _page(
          'station',
          buttons: [
            IconButton(
              key: add,
              tooltip: 'Add',
              icon: const Icon(Icons.add),
              onPressed: () {},
            ),
          ],
        ),
        _page('show'),
        _page('book'),
      ],
    );
    tester.view.physicalSize = const Size(1200, 900);
    await tester.pumpAndSettle();
    final title = find.text(l10n.navRadio);
    final pills = find.byType(RadioTabPills);
    expect(title, findsOneWidget);
    expect(pills, findsOneWidget);
    final titleAt = tester.getRect(title);
    final pillsAt = tester.getRect(pills);

    /// The least opacity painted over [finder].
    double opacity(Finder finder) {
      var least = 1.0;
      for (final fade in tester.widgetList<FadeTransition>(
        find.ancestor(of: finder, matching: find.byType(FadeTransition)),
      )) {
        least = math.min(least, fade.opacity.value);
      }
      return least;
    }

    await tester.tap(find.text(l10n.libraryPodcasts));
    var toolsFaded = false;
    for (var frame = 0; frame < 30; frame++) {
      await tester.pump(const Duration(milliseconds: 16));
      expect(tester.getRect(title), titleAt);
      expect(tester.getRect(pills), pillsAt);
      expect(opacity(title), 1);
      expect(opacity(pills), 1);
      if (find.byKey(add).evaluate().isNotEmpty) {
        final shown = opacity(find.byKey(add));
        if (shown > 0 && shown < 1) toolsFaded = true;
      }
    }
    await tester.pumpAndSettle();
    // The leaving page's button crossfaded out.
    expect(toolsFaded, isTrue);
    expect(find.byKey(add), findsNothing);
    expect(find.text('show 0'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a narrow Material computer pane sets the pills under the '
      'title and the tools', (tester) async {
    debugDesktopPlatformOverride = true;
    addTearDown(() => debugDesktopPlatformOverride = null);
    const add = Key('add');
    Widget page(String name) => _page(
      name,
      search: const TextField(),
      buttons: [
        IconButton(
          key: name == 'station' ? add : null,
          tooltip: 'Add',
          icon: const Icon(Icons.add),
          onPressed: () {},
        ),
      ],
    );
    await _pump(
      tester,
      mornye: false,
      pages: [page('station'), page('show'), page('book')],
    );
    final pills = find.byType(RadioTabPills);
    // A wide pane keeps one row.
    tester.view.physicalSize = const Size(1200, 900);
    await tester.pumpAndSettle();
    expect(
      tester.getCenter(find.byKey(add)).dy,
      moreOrLessEquals(tester.getCenter(pills).dy, epsilon: 1),
    );
    // An 800 x 600 window at Interface size 1.3 and the pane beside a rail
    // at 1.0 or a little more: too narrow for the pills and the tools in
    // one row.
    for (final width in [519.0, 615.0]) {
      tester.view.physicalSize = Size(width, 600);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      final pillsAt = tester.getRect(pills);
      final addAt = tester.getRect(find.byKey(add));
      final searchAt = tester.getRect(find.byType(TextField));
      final titleAt = tester.getRect(find.text('Radio'));
      // The tools share the title's line, over the pills.
      expect(searchAt.bottom, lessThanOrEqualTo(pillsAt.top));
      expect(addAt.center.dy, closeTo(titleAt.center.dy, 2));
      expect(searchAt.left, greaterThan(titleAt.right));
      expect(addAt.left, greaterThanOrEqualTo(searchAt.right));
      expect(addAt.right, lessThanOrEqualTo(width));
    }
    // At 615 every pill shows whole (the test font's labels are wide).
    expect(tester.getRect(pills).right, lessThanOrEqualTo(615));
    expect(tester.takeException(), isNull);
  });

  for (final (label, size, computer) in [
    ('phone', const Size(400, 900), false),
    ('tablet', const Size(1000, 900), false),
    ('computer', const Size(1200, 900), true),
  ]) {
    testWidgets('a tapped Material $label pill takes the chosen fill from '
        'the old one', (tester) async {
      debugDesktopPlatformOverride = computer ? true : null;
      addTearDown(() => debugDesktopPlatformOverride = null);
      await _pump(tester, mornye: false);
      tester.view.physicalSize = size;
      await tester.pumpAndSettle();
      // One group holds the three pills, so a tap's fill travels.
      expect(
        find.descendant(
          of: find.byType(AppChoiceChipGroup),
          matching: find.byType(LibraryPill),
        ),
        findsNWidgets(3),
      );
      // The test font's labels run past a phone's edge.
      await tester.ensureVisible(
        find.byKey(const ValueKey('radio-page-pill-2')),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('radio-page-pill-2')));
      await tester.pumpAndSettle();
      expect(find.text('book 0'), findsOneWidget);
      final pill = tester.widget<LibraryPill>(
        find.byKey(const ValueKey('radio-page-pill-2')),
      );
      expect(pill.selected, isTrue);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('a pill row too narrow for every pill scrolls the chosen one '
      'into view', (tester) async {
    await _pump(tester, mornye: false);
    // A narrow phone at the largest Interface size.
    tester.view.physicalSize = const Size(277, 600);
    await tester.pumpAndSettle();
    final last = find.byKey(const ValueKey('radio-page-pill-2'));
    expect(tester.getRect(last).right, greaterThan(277));
    radioTabPage.value = RadioTabPage.audiobooks;
    await tester.pumpAndSettle();
    expect(find.text('book 0'), findsOneWidget);
    expect(tester.getRect(last).right, lessThanOrEqualTo(277));
    // Back to the first page brings its pill back.
    radioTabPage.value = RadioTabPage.stations;
    await tester.pumpAndSettle();
    expect(find.text('station 0'), findsOneWidget);
    expect(
      tester.getRect(find.byKey(const ValueKey('radio-page-pill-0'))).left,
      greaterThanOrEqualTo(0),
    );
    expect(tester.takeException(), isNull);
  });
}
