import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/providers/runtime_profile_provider.dart';
import 'package:mornye/theme/app_motion.dart';
import 'package:mornye/theme/app_theme.dart';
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
  bool mark = true,
  ScrollController? controller,
}) {
  return ProviderScope(
    overrides: [backdropBlurEnabledProvider.overrideWithValue(true)],
    child: MaterialApp(
      theme: theme ?? AppTheme.dark(),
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
}
