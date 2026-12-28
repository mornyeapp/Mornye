import 'package:flutter/rendering.dart' show RenderParagraph, RenderSliver;
import 'package:flutter/services.dart' show FontLoader, rootBundle;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/app_localizations.dart';
import 'package:mornye/providers/runtime_profile_provider.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/adaptive_layout.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/widgets/app_icon_button.dart';
import 'package:mornye/widgets/app_sliver_header.dart';
import 'package:mornye/widgets/mornye_library_sections.dart'
    show MornyeLibraryHeaderControls;
import 'package:mornye/widgets/motion/mark_title_latch.dart';
import 'package:mornye/widgets/top_bar_frost.dart';

/// [header] at rest in a window of [size] at Interface size [scale], over a
/// root so a page has somewhere to go back to.
Future<void> _pump(
  WidgetTester tester,
  Widget header, {
  required Size size,
  required double band,
  required double scale,
  required bool pushed,
  ScrollController? controller,
  ThemeData? theme,
}) async {
  tester.view.physicalSize = size * 2;
  tester.view.devicePixelRatio = 2;
  tester.view.padding = FakeViewPadding(top: band * 2);
  final navigator = GlobalKey<NavigatorState>();
  Widget page(BuildContext context) => Scaffold(
    body: CustomScrollView(
      controller: controller,
      slivers: [
        header,
        const SliverToBoxAdapter(child: SizedBox(height: 3000)),
      ],
    ),
  );
  await tester.pumpWidget(
    ProviderScope(
      overrides: [backdropBlurEnabledProvider.overrideWithValue(true)],
      child: MaterialApp(
        navigatorKey: navigator,
        theme: theme ?? AppTheme.dark(),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        builder: (context, child) =>
            AdaptiveUiScaler(userScale: scale, child: child!),
        home: pushed ? const SizedBox() : Builder(builder: page),
      ),
    ),
  );
  if (pushed) {
    navigator.currentState!.push(
      PageRouteBuilder<void>(
        transitionDuration: Duration.zero,
        pageBuilder: (context, _, _) => Builder(builder: page),
      ),
    );
  }
  await tester.pumpAndSettle();
}

/// How much of [finder] shows, through every fade above it.
double _opacity(WidgetTester tester, Finder finder) {
  var shown = 1.0;
  tester.element(finder).visitAncestorElements((element) {
    final widget = element.widget;
    if (widget is Opacity) shown *= widget.opacity;
    if (widget is FadeTransition) shown *= widget.opacity.value;
    return true;
  });
  return shown;
}

void main() {
  tearDown(() => debugDesktopPlatformOverride = null);

  // A short landscape, computer or scaled header once rested its large
  // title under the row, faded or gone.
  for (final (name, size, desktop, band, scale) in [
    ('an 800 x 600 computer', const Size(800, 600), true, 0.0, 1.0),
    ('a 1280 x 800 computer', const Size(1280, 800), true, 0.0, 1.0),
    ('a 1280 x 800 tablet', const Size(1280, 800), false, 24.0, 1.0),
    // A pane under the window's top, as beside a rail, has no band.
    ('a 1280 x 800 tablet pane', const Size(1280, 800), false, 0.0, 1.0),
    ('an 852 x 393 phone', const Size(852, 393), false, 24.0, 1.0),
    ('a 1000 x 700 computer at 1.3', const Size(1000, 700), true, 0.0, 1.3),
  ]) {
    for (final (kind, header, pushed) in <(String, Widget, bool)>[
      ('root', const AppSliverHeader.tabRoot(title: 'Good evening'), false),
      (
        'root with an action',
        AppSliverHeader.tabRoot(
          title: 'Good evening',
          actions: [
            AppIconButton(
              icon: const Icon(Icons.folder_outlined),
              tooltip: 'Folders',
              onPressed: () {},
            ),
          ],
        ),
        false,
      ),
      ('page', const AppSliverHeader.page(title: 'Good evening'), true),
    ]) {
      testWidgets('$name rests a $kind title whole', (tester) async {
        debugDesktopPlatformOverride = desktop;
        addTearDown(tester.view.reset);
        await _pump(
          tester,
          header,
          size: size,
          band: band,
          scale: scale,
          pushed: pushed,
        );
        final title = find.text('Good evening');
        expect(title, findsOneWidget);
        expect(_opacity(tester, title), 1);

        final scaffold = find.byType(Scaffold).last;
        final inner = tester.renderObject<RenderBox>(scaffold);
        final box = tester.renderObject<RenderBox>(title);
        final rect = box.localToGlobal(Offset.zero, ancestor: inner) & box.size;
        final sliver = tester.renderObject<RenderSliver>(
          find.byType(SliverAppBar),
        );
        expect(rect.top, greaterThanOrEqualTo(0));
        expect(rect.bottom, lessThanOrEqualTo(sliver.geometry!.paintExtent));
        // Clear of the row, unless a short window keeps it there.
        final window = MediaQuery.sizeOf(tester.element(scaffold));
        if (!isShortWindow(window)) {
          final top = MediaQuery.paddingOf(tester.element(scaffold)).top;
          expect(rect.top, greaterThanOrEqualTo(top + kToolbarHeight));
        }
      });
    }
  }

  testWidgets('a short computer pane keeps the large title on every page', (
    tester,
  ) async {
    debugDesktopPlatformOverride = true;
    addTearDown(tester.view.reset);
    for (final pushed in [false, true]) {
      // 1000 x 600 at 1.3 leaves a 461 dp tall window inside the app.
      await _pump(
        tester,
        pushed
            ? const AppSliverHeader.page(title: 'Library')
            : const AppSliverHeader.tabRoot(title: 'Library'),
        size: const Size(1000, 600),
        band: 0,
        scale: 1.3,
        pushed: pushed,
      );
      final scaffold = find.byType(Scaffold).last;
      expect(
        MediaQuery.sizeOf(tester.element(scaffold)).height,
        lessThan(shortWindowHeight),
      );
      final title = find.text('Library');
      expect(title, findsOneWidget);
      expect(_opacity(tester, title), 1);
      final inner = tester.renderObject<RenderBox>(scaffold);
      final top = tester
          .renderObject<RenderBox>(title)
          .localToGlobal(Offset.zero, ancestor: inner)
          .dy;
      // The large line under a see-through row, not a word in a filled row.
      expect(top, greaterThanOrEqualTo(kToolbarHeight));
      expect(find.byType(TopBarFrost), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    }
  });

  // 360 x 800 at 1.3 leaves a 615 dp tall window inside the app.
  for (final (name, size, scale, under) in [
    ('a 360 x 800 phone at 1.3', const Size(360, 800), 1.3, true),
    ('a 360 x 800 phone at 1.0', const Size(360, 800), 1.0, false),
  ]) {
    testWidgets('on $name a tab root sets its large title '
        '${under ? 'right under' : 'clear of'} the row', (tester) async {
      addTearDown(tester.view.reset);
      for (final pushed in [false, true]) {
        await _pump(
          tester,
          pushed
              ? const AppSliverHeader.page(title: 'Library')
              : const AppSliverHeader.tabRoot(title: 'Library'),
          size: size,
          band: 24,
          scale: scale,
          pushed: pushed,
        );
        final scaffold = find.byType(Scaffold).last;
        final inner = tester.renderObject<RenderBox>(scaffold);
        final box = tester.renderObject<RenderBox>(find.text('Library'));
        final top = box.localToGlobal(Offset.zero, ancestor: inner).dy;
        final row =
            MediaQuery.paddingOf(tester.element(scaffold)).top + kToolbarHeight;
        expect(top, greaterThanOrEqualTo(row));
        // A page's back button keeps the full headroom.
        if (under && !pushed) {
          expect(top, lessThan(row + 4));
        } else {
          expect(top, greaterThan(row + 24));
        }
        await tester.pumpWidget(const SizedBox());
      }
    });
  }

  for (final (name, size, scale) in [
    ('a 393 dp phone at 0.8', const Size(393, 852), 0.8),
    ('a 360 dp phone at 1.3', const Size(360, 780), 1.3),
  ]) {
    testWidgets('on $name the latch turns where the line meets the row', (
      tester,
    ) async {
      addTearDown(tester.view.reset);
      final controller = ScrollController();
      addTearDown(controller.dispose);
      await _pump(
        tester,
        const AppSliverHeader.tabRoot(title: 'Good evening', markTitle: 'Home'),
        size: size,
        band: 32,
        scale: scale,
        pushed: false,
        controller: controller,
      );
      final scaffold = find.byType(Scaffold).last;
      final inner = tester.renderObject<RenderBox>(scaffold);
      Rect rect(Finder finder) {
        final box = tester.renderObject<RenderBox>(finder);
        return box.localToGlobal(Offset.zero, ancestor: inner) & box.size;
      }

      final top = MediaQuery.paddingOf(tester.element(scaffold)).top;
      // The mark stands in the row under the status bar.
      expect(
        rect(find.byType(MarkTitle)).center.dy,
        closeTo(top + kToolbarHeight / 2, 1),
      );
      final latchAt =
          rect(find.text('Good evening')).center.dy - (top + kToolbarHeight);
      double progress() =>
          tester.widget<MarkTitle>(find.byType(MarkTitle)).progress.value;

      controller.jumpTo(latchAt - 2);
      await tester.pumpAndSettle();
      expect(progress(), 0);
      controller.jumpTo(latchAt + 2);
      await tester.pumpAndSettle();
      expect(progress(), 1);
    });
  }

  group('with real glyph widths', () {
    // The test font draws every letter a full em wide.
    setUpAll(() async {
      for (final (family, asset) in [
        ('Google Sans Flex', 'assets/fonts/GoogleSansFlex.ttf'),
        ('Inter', 'assets/fonts/InterVariable.ttf'),
      ]) {
        await (FontLoader(family)..addFont(rootBundle.load(asset))).load();
      }
    });

    // Its controls once cut a Mornye Library's title to 'Lib...' at 1.3.
    for (final locale in ['en', 'id']) {
      for (final scale in [0.8, 1.0, 1.3]) {
        testWidgets('a 360 dp Mornye Library root at $scale in $locale shows '
            'its whole title beside its controls', (tester) async {
          debugDesktopPlatformOverride = false;
          addTearDown(tester.view.reset);
          final title = lookupAppLocalizations(Locale(locale)).navLibrary;
          const controls = Key('controls');
          await _pump(
            tester,
            AppSliverHeader.tabRoot(
              title: title,
              titleTrailing: const SizedBox(
                key: controls,
                width: MornyeLibraryHeaderControls.width,
                height: 44,
              ),
              titleTrailingWidth: MornyeLibraryHeaderControls.width,
              alignToContent: true,
            ),
            size: const Size(360, 800),
            band: 24,
            scale: scale,
            pushed: false,
            theme: MornyeTheme.build(Brightness.dark),
          );
          final text = find.text(title);
          expect(
            tester.renderObject<RenderParagraph>(text).didExceedMaxLines,
            isFalse,
          );
          final line = tester.getRect(text);
          final buttons = tester.getRect(find.byKey(controls));
          expect(line.right, lessThanOrEqualTo(buttons.left));
          expect(
            line.center.dy,
            moreOrLessEquals(buttons.center.dy, epsilon: 1),
          );
        });
      }
    }

    // A paired computer's page once read 'What MacBook Pro ...' at 390 dp.
    for (final (width, scale) in [
      (360.0, 1.0),
      (390.0, 1.0),
      (412.0, 1.0),
      (360.0, 1.3),
    ]) {
      testWidgets('a ${width.round()} dp Mornye phone at $scale names a '
          'paired computer\'s page whole', (tester) async {
        debugDesktopPlatformOverride = false;
        addTearDown(tester.view.reset);
        final title = lookupAppLocalizations(
          const Locale('en'),
        ).linkComputerPermissionsTitle('MacBook Pro');
        await _pump(
          tester,
          AppSliverHeader.page(title: title),
          size: Size(width, 800),
          band: 24,
          scale: scale,
          pushed: true,
          theme: MornyeTheme.build(Brightness.dark),
        );
        final text = find.text(title);
        expect(
          tester.renderObject<RenderParagraph>(text).didExceedMaxLines,
          isFalse,
        );
        expect(tester.getRect(text).right, lessThanOrEqualTo(width));
      });
    }
  });

  testWidgets('a Mornye phone page hands its title to the middle of the bar', (
    tester,
  ) async {
    debugDesktopPlatformOverride = false;
    addTearDown(tester.view.reset);
    final controller = ScrollController();
    addTearDown(controller.dispose);
    await _pump(
      tester,
      const AppSliverHeader.page(title: 'Artists'),
      size: const Size(393, 852),
      band: 47,
      scale: 1,
      pushed: true,
      controller: controller,
      theme: MornyeTheme.build(Brightness.light),
    );
    final title = find.text('Artists');
    // At rest only the large title is there, on the page's margin.
    expect(title, findsOneWidget);
    expect(tester.getTopLeft(title).dx, 20);
    expect(_opacity(tester, title), 1);

    // Halfway neither shows whole, so the two never read as a double.
    final room = tester.getBottomLeft(title).dy - 47 - kToolbarHeight;
    for (var at = 0.0; at <= room; at += 4) {
      controller.jumpTo(at);
      await tester.pump();
      final shown = [
        for (final element in title.evaluate())
          _opacity(tester, find.byElementPredicate((e) => e == element)),
      ];
      expect(shown.fold(0.0, (sum, one) => sum + one), lessThanOrEqualTo(1.01));
    }

    controller.jumpTo(400);
    await tester.pump();
    final small = title.evaluate().singleWhere(
      (element) =>
          _opacity(tester, find.byElementPredicate((e) => e == element)) == 1,
    );
    final box = small.renderObject! as RenderBox;
    final middle = box.localToGlobal(box.size.center(Offset.zero)).dx;
    expect(middle, moreOrLessEquals(393 / 2, epsilon: 0.5));
  });
}
