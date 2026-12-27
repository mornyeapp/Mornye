import 'package:flutter/gestures.dart' show PointerScrollEvent;
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/providers/runtime_profile_provider.dart';
import 'package:mornye/theme/app_motion.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/theme/material_motion.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/android_tv.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/widgets/app_sliver_header.dart';
import 'package:mornye/widgets/motion/mark_title_latch.dart';

const _title = 'Good evening';
const _word = 'Home';
const _trailingKey = ValueKey('trailing');

Widget _app({
  ThemeData? theme,
  bool reduceMotion = false,
  MaterialMotionTier tier = MaterialMotionTier.flagship,
  bool mark = true,
  ScrollController? controller,
}) {
  return ProviderScope(
    overrides: [backdropBlurEnabledProvider.overrideWithValue(true)],
    child: MaterialApp(
      theme: theme ?? AppTheme.dark(),
      builder: (_, child) => MaterialMotionScope(tier: tier, child: child!),
      home: Builder(
        builder: (context) => MediaQuery(
          data: MediaQuery.of(context).copyWith(
            disableAnimations: reduceMotion,
            padding: const EdgeInsets.only(top: 32),
          ),
          child: Scaffold(
            body: CustomScrollView(
              controller: controller,
              slivers: [
                AppSliverHeader.tabRoot(
                  title: _title,
                  markTitle: mark ? _word : null,
                  titleTrailing: const SizedBox.square(
                    key: _trailingKey,
                    dimension: 44,
                  ),
                ),
                const SliverToBoxAdapter(
                  child: SizedBox(key: ValueKey('content'), height: 3000),
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}

/// The large line; it paints before the bar's row, which may show the same
/// words.
Finder _large() => find.text(_title).first;

/// How much of the large line shows.
double _largeShown(WidgetTester tester) => tester
    .widget<Opacity>(
      find.ancestor(of: _large(), matching: find.byType(Opacity)).first,
    )
    .opacity;

void _phone(WidgetTester tester, {Size size = const Size(1078, 2398)}) {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 2.75;
  addTearDown(tester.view.reset);
}

/// Where the mark stands: 0 for the mark, 1 for the word.
double _progress(WidgetTester tester) =>
    tester.widget<MarkTitle>(find.byType(MarkTitle)).progress.value;

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 80 && tester.binding.transientCallbackCount > 0; i++) {
    await tester.pump(const Duration(milliseconds: 16));
  }
}

void main() {
  tearDown(() => MotionPace.speed = 1);

  testWidgets('the mark stands at rest with the picture in its row', (
    tester,
  ) async {
    _phone(tester);
    await tester.pumpWidget(_app());
    await tester.pump();
    expect(_progress(tester), 0);
    expect(tester.binding.transientCallbackCount, 0);
    expect(tester.binding.hasScheduledFrame, isFalse);
    expect(
      tester.renderObject<RenderMarkTitle>(find.byType(MarkTitle)).blending,
      isFalse,
    );
    // The mark's row is the bar; the large line sits under it.
    final word = tester.getRect(find.text(_word));
    final trailing = tester.getCenter(find.byKey(_trailingKey));
    expect(trailing.dy, closeTo(32 + kToolbarHeight / 2, 1));
    expect(word.bottom, lessThanOrEqualTo(32 + kToolbarHeight));
    expect(
      tester.getRect(find.text(_title)).top,
      greaterThan(32 + kToolbarHeight),
    );
  });

  testWidgets('the header is as tall as without the mark', (tester) async {
    _phone(tester);
    await tester.pumpWidget(_app(mark: false));
    final plain = tester.getTopLeft(find.byKey(const ValueKey('content')));
    final title = tester.getRect(_large());
    await tester.pumpWidget(_app());
    await tester.pump();
    expect(tester.getTopLeft(find.byKey(const ValueKey('content'))), plain);
    // The large line keeps its baseline; only the picture moved up.
    expect(tester.getRect(_large()).bottom, title.bottom);
  });

  testWidgets('a page without the mark hands its title over the same way', (
    tester,
  ) async {
    _phone(tester);
    final semantics = tester.ensureSemantics();
    final controller = ScrollController();
    addTearDown(controller.dispose);
    await tester.pumpWidget(_app(mark: false, controller: controller));
    // Nothing shows in the row at rest, so the large line is the one title.
    expect(find.byType(MarkTitle), findsNothing);
    expect(find.text(_title), findsOneWidget);
    expect(_largeShown(tester), 1);

    controller.jumpTo(70);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 16));
    await tester.pump(const Duration(milliseconds: 32));
    final latch = tester.widget<MarkTitle>(find.byType(MarkTitle));
    expect(latch.mark, isFalse);
    expect(
      find.descendant(of: find.byType(MarkTitle), matching: find.text(_title)),
      findsOneWidget,
    );
    expect(_progress(tester), inExclusiveRange(0, 1));
    await _settle(tester);
    expect(_progress(tester), 1);
    expect(_largeShown(tester), 0);
    // Still one heading, the large line's.
    expect(
      find.semantics
          .byFlag(SemanticsFlag.isHeader)
          .evaluate()
          .map((node) => node.label),
      [_title],
    );

    // Back at rest, the row's word leaves again.
    controller.jumpTo(0);
    await tester.pump();
    await _settle(tester);
    expect(find.byType(MarkTitle), findsNothing);
    expect(find.text(_title), findsOneWidget);
    semantics.dispose();
  });

  testWidgets('a change of tab builds nothing again and rests the turn', (
    tester,
  ) async {
    final shown = ValueNotifier(true);
    final latched = ValueNotifier(false);
    addTearDown(shown.dispose);
    addTearDown(latched.dispose);
    var builds = 0;
    late Animation<double> progress;
    await tester.pumpWidget(
      MaterialMotionScope(
        tier: MaterialMotionTier.flagship,
        child: MediaQuery(
          data: const MediaQueryData(),
          child: ValueListenableBuilder(
            valueListenable: shown,
            builder: (context, enabled, child) =>
                TickerMode(enabled: enabled, child: child!),
            child: ValueListenableBuilder(
              valueListenable: latched,
              builder: (context, value, _) => MarkTitleLatch(
                latched: value,
                builder: (context, value) {
                  builds++;
                  progress = value;
                  return const SizedBox();
                },
              ),
            ),
          ),
        ),
      ),
    );
    expect(builds, 1);
    for (final value in [false, true]) {
      shown.value = value;
      await tester.pump();
    }
    expect(builds, 1);

    // Left in the middle of the turn, it is done at once.
    latched.value = true;
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 16));
    await tester.pump(const Duration(milliseconds: 32));
    expect(progress.value, inExclusiveRange(0, 1));
    shown.value = false;
    await tester.pump();
    expect(progress.value, 1);

    // Turned while hidden, it stands complete on return.
    latched.value = false;
    await tester.pump();
    expect(progress.value, 0);
    shown.value = true;
    await tester.pump();
    expect(progress.value, 0);
    expect(tester.binding.transientCallbackCount, 0);
    expect(builds, 3);
  });

  testWidgets('past the latch the word comes in on a spring, and back', (
    tester,
  ) async {
    _phone(tester);
    final controller = ScrollController();
    addTearDown(controller.dispose);
    await tester.pumpWidget(_app(controller: controller));

    // Less than half way: the mark stays, nothing ticks.
    controller.jumpTo(30);
    await tester.pump();
    expect(_progress(tester), 0);
    expect(tester.binding.transientCallbackCount, 0);

    controller.jumpTo(70);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 16));
    await tester.pump(const Duration(milliseconds: 32));
    final midway = _progress(tester);
    expect(midway, inExclusiveRange(0, 1));
    expect(
      tester.renderObject<RenderMarkTitle>(find.byType(MarkTitle)).blending,
      isTrue,
    );
    await _settle(tester);
    expect(_progress(tester), 1);
    expect(tester.binding.transientCallbackCount, 0);
    expect(tester.binding.hasScheduledFrame, isFalse);
    expect(
      tester.renderObject<RenderMarkTitle>(find.byType(MarkTitle)).blending,
      isFalse,
    );
    // The large line has left under the bar.
    expect(_largeShown(tester), 0);

    controller.jumpTo(0);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 16));
    expect(_progress(tester), inExclusiveRange(0, 1));
    await _settle(tester);
    expect(_progress(tester), 0);
    expect(tester.binding.transientCallbackCount, 0);
  });

  for (final tier in MaterialMotionTier.values) {
    testWidgets('$tier budgets the title change while scrolling', (
      tester,
    ) async {
      _phone(tester);
      final controller = ScrollController();
      addTearDown(controller.dispose);
      final theme = AppTheme.dark();
      await tester.pumpWidget(
        _app(tier: tier, controller: controller, theme: theme),
      );
      final before = tester.layers.whereType<ImageFilterLayer>().length;
      controller.jumpTo(70);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 16));
      await tester.pump(const Duration(milliseconds: 32));
      if (tier == MaterialMotionTier.low) {
        expect(_progress(tester), 1);
        expect(tester.binding.transientCallbackCount, 0);
      } else {
        expect(_progress(tester), inExclusiveRange(0, 1));
      }
      expect(
        tester.layers.whereType<ImageFilterLayer>().length - before,
        tier.atLeast(MaterialMotionTier.high) ? 1 : 0,
      );
      await tester.pumpWidget(
        _app(
          tier: tier,
          controller: controller,
          theme: theme,
          reduceMotion: true,
        ),
      );
      expect(_progress(tester), 1);
      expect(tester.layers.whereType<ImageFilterLayer>().length, before);
      expect(tester.binding.transientCallbackCount, 0);
    });
  }

  testWidgets('a turn cut short goes back from where it stands', (
    tester,
  ) async {
    _phone(tester);
    final controller = ScrollController();
    addTearDown(controller.dispose);
    await tester.pumpWidget(_app(controller: controller));
    controller.jumpTo(70);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 16));
    await tester.pump(const Duration(milliseconds: 16));
    final turned = _progress(tester);
    expect(turned, inExclusiveRange(0, 1));

    controller.jumpTo(0);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 16));
    // Still close to where it was, still moving on toward the word for a
    // moment before it turns back.
    expect((_progress(tester) - turned).abs(), lessThan(0.25));
    await _settle(tester);
    expect(_progress(tester), 0);
  });

  testWidgets('animation speed stretches the turn', (tester) async {
    _phone(tester);
    final controller = ScrollController();
    addTearDown(controller.dispose);
    Future<double> after48ms() async {
      controller.jumpTo(0);
      await tester.pump();
      await _settle(tester);
      controller.jumpTo(70);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 16));
      await tester.pump(const Duration(milliseconds: 32));
      return _progress(tester);
    }

    await tester.pumpWidget(_app(controller: controller));
    final normal = await after48ms();
    MotionPace.speed = 0.5;
    final slow = await after48ms();
    expect(slow, lessThan(normal));
    await _settle(tester);
  });

  testWidgets('reduced motion swaps at once', (tester) async {
    _phone(tester);
    final controller = ScrollController();
    addTearDown(controller.dispose);
    await tester.pumpWidget(_app(reduceMotion: true, controller: controller));
    controller.jumpTo(70);
    await tester.pump();
    expect(_progress(tester), 1);
    expect(tester.binding.transientCallbackCount, 0);
    controller.jumpTo(0);
    await tester.pump();
    expect(_progress(tester), 0);
    expect(tester.binding.transientCallbackCount, 0);
  });

  testWidgets('the large line is the one heading', (tester) async {
    _phone(tester);
    final semantics = tester.ensureSemantics();
    final controller = ScrollController();
    addTearDown(controller.dispose);
    await tester.pumpWidget(_app(controller: controller));

    List<String> headings() => [
      for (final node
          in find.semantics.byFlag(SemanticsFlag.isHeader).evaluate())
        node.label,
    ];

    expect(headings(), [_title]);
    expect(find.bySemanticsLabel(_word), findsNothing);
    controller.jumpTo(140);
    await tester.pump();
    await _settle(tester);
    expect(headings(), [_title]);
    expect(find.bySemanticsLabel(_word), findsNothing);
    semantics.dispose();
  });

  testWidgets('Mornye and TV keep their header', (tester) async {
    _phone(tester);
    await tester.pumpWidget(_app(theme: MornyeTheme.build(Brightness.dark)));
    expect(find.byType(MarkTitle), findsNothing);
    expect(find.text(_word), findsNothing);

    await tester.pumpWidget(const SizedBox());
    debugAndroidTvOverride = true;
    addTearDown(() => debugAndroidTvOverride = null);
    _phone(tester, size: const Size(2640, 1485));
    await tester.pumpWidget(_app());
    expect(find.byType(MarkTitle), findsNothing);
    expect(find.text(_title), findsOneWidget);
  });

  testWidgets('a tablet and a computer hand over the word without the mark', (
    tester,
  ) async {
    for (final desktop in [false, true]) {
      debugDesktopPlatformOverride = desktop;
      addTearDown(() => debugDesktopPlatformOverride = null);
      // A 1455 by 873 point tablet; a 1280 by 800 point window.
      _phone(
        tester,
        size: desktop ? const Size(3520, 2200) : const Size(4000, 2400),
      );
      final controller = ScrollController();
      addTearDown(controller.dispose);
      await tester.pumpWidget(_app(controller: controller));
      // The window's rail or sidebar carries the app; Home's row starts
      // empty and takes its name past the latch.
      expect(find.byType(MarkTitle), findsNothing);
      expect(find.text(_word), findsNothing);
      controller.jumpTo(200);
      await tester.pump();
      await _settle(tester);
      expect(tester.widget<MarkTitle>(find.byType(MarkTitle)).mark, isFalse);
      expect(_progress(tester), 1);
      expect(
        find.descendant(of: find.byType(MarkTitle), matching: find.text(_word)),
        findsOneWidget,
      );
      await tester.pumpWidget(const SizedBox());
    }
  });

  // A first frame at the smallest or a very short window, then the size the
  // window opens at: nothing turns, at launch or on the resize.
  for (final (name, desktop, first, size) in [
    ('phone', false, const Size(1, 1), const Size(393, 851)),
    ('short phone', false, const Size(393, 40), const Size(393, 851)),
    ('tablet', false, const Size(800, 40), const Size(800, 1280)),
    ('computer', true, const Size(800, 600), const Size(1280, 800)),
    ('computer pane', true, const Size(1280, 40), const Size(1280, 800)),
  ]) {
    testWidgets('a $name keeps its bar still from the first frame', (
      tester,
    ) async {
      debugDesktopPlatformOverride = desktop;
      addTearDown(() => debugDesktopPlatformOverride = null);
      tester.view.physicalSize = first;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(_app());
      Future<void> expectStill() async {
        for (var frame = 0; frame < 8; frame++) {
          await tester.pump(const Duration(milliseconds: 16));
          // A phone's very short window keeps the title in the toolbar.
          for (final latch in find.byType(MarkTitleLatch).evaluate()) {
            expect((latch.widget as MarkTitleLatch).latched, isFalse);
          }
          if (find.byType(MarkTitle).evaluate().isNotEmpty) {
            expect(_progress(tester), 0);
          }
          expect(tester.binding.transientCallbackCount, 0);
        }
      }

      await expectStill();
      tester.view.physicalSize = size;
      await expectStill();
      // A phone rests on the mark; a wider window's row holds nothing.
      final phone = size.width < 600;
      expect(find.byType(MarkTitle), phone ? findsOneWidget : findsNothing);
    });
  }

  testWidgets('a computer drops the word once the page is back at the top', (
    tester,
  ) async {
    debugDesktopPlatformOverride = true;
    addTearDown(() => debugDesktopPlatformOverride = null);
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(_app());
    void wheel(double dy) => tester.binding.handlePointerEvent(
      PointerScrollEvent(
        position: const Offset(640, 500),
        scrollDelta: Offset(0, dy),
      ),
    );

    wheel(200);
    await tester.pump();
    await _settle(tester);
    expect(_progress(tester), 1);

    wheel(-200);
    await tester.pump();
    // A still taken this soon catches the word on its way out, faint and
    // soft, over a page already at the top.
    await tester.pump(const Duration(milliseconds: 136));
    expect(_progress(tester), inExclusiveRange(0, 0.5));
    expect(
      tester.renderObject<RenderMarkTitle>(find.byType(MarkTitle)).blending,
      isTrue,
    );
    await _settle(tester);
    expect(find.byType(MarkTitle), findsNothing);
    expect(find.text(_word), findsNothing);
    expect(tester.binding.transientCallbackCount, 0);
    expect(tester.binding.hasScheduledFrame, isFalse);
  });
}
