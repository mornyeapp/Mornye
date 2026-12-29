import 'package:flutter/rendering.dart' show ShaderMaskLayer;
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/theme/app_motion.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/theme/material_motion.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/android_tv.dart';
import 'package:mornye/widgets/animation_utils.dart';
import 'package:mornye/widgets/app_loading_indicator.dart';
import 'package:mornye/widgets/decorative_phase.dart';
import 'package:mornye/widgets/loaded_sliver_fade_in.dart';

// Keep theme transitions out of the pending frame counts.
final _theme = AppTheme.light();

Widget _app(Widget child, {bool reduced = false}) => MaterialApp(
  theme: _theme,
  home: Builder(
    builder: (context) => MediaQuery(
      data: MediaQuery.of(context).copyWith(disableAnimations: reduced),
      child: Scaffold(body: child),
    ),
  ),
);

Widget _page({
  required bool loading,
  bool enabled = true,
  bool reduced = false,
  int build = 0,
}) => _app(
  CustomScrollView(
    slivers: [
      LoadedSliverFadeIn(
        key: const ValueKey('tracks'),
        loading: loading,
        enabled: enabled,
        sliver: SliverToBoxAdapter(
          child: SizedBox(
            height: 100,
            child: Text(loading ? 'skeleton' : 'loaded $build'),
          ),
        ),
      ),
    ],
  ),
  reduced: reduced,
);

/// The opacity of the content's fade; a skeleton kept beneath has its own.
double _sliverOpacity(WidgetTester tester) {
  final content = find.ancestor(
    of: find.textContaining('loaded'),
    matching: find.byType(SliverFadeTransition),
  );
  final fade = content.evaluate().isEmpty
      ? find.byType(SliverFadeTransition)
      : content;
  return tester.widget<SliverFadeTransition>(fade).opacity.value;
}

void main() {
  tearDown(DecorativePhase.debugResetClock);

  group('LoadedSliverFadeIn', () {
    for (final low in [true, false]) {
      final mode = low ? 'a small device' : 'a parked tab';
      testWidgets('$mode paints the new rows without the old sliver', (
        tester,
      ) async {
        Widget page(bool loading) => MaterialMotionScope(
          tier: low ? MaterialMotionTier.low : MaterialMotionTier.high,
          child: TickerMode(
            enabled: low,
            child: _page(loading: loading),
          ),
        );
        await tester.pumpWidget(page(true));
        await tester.pumpWidget(page(false));
        expect(find.text('skeleton'), findsNothing);
        expect(_sliverOpacity(tester), 1);
        expect(tester.binding.transientCallbackCount, 0);
      });

      testWidgets('$mode drops whole-page placeholders immediately', (
        tester,
      ) async {
        Widget page(String key) => _app(
          MaterialMotionScope(
            tier: low ? MaterialMotionTier.low : MaterialMotionTier.high,
            child: TickerMode(
              enabled: low,
              child: SkeletonCrossfade(child: Text(key, key: ValueKey(key))),
            ),
          ),
        );
        await tester.pumpWidget(page('loading'));
        await tester.pumpWidget(page('failed'));
        await tester.pumpWidget(page('retry'));
        await tester.pumpWidget(page('ready'));
        expect(find.text('loading'), findsNothing);
        expect(find.text('failed'), findsNothing);
        expect(find.text('retry'), findsNothing);
        expect(find.text('ready'), findsOneWidget);
        expect(tester.binding.transientCallbackCount, 0);
      });
    }

    testWidgets('turning off motion settles a whole page and keeps its state', (
      tester,
    ) async {
      Widget page(String key, {bool reduced = false}) => _app(
        SkeletonCrossfade(child: Text(key, key: ValueKey(key))),
        reduced: reduced,
      );
      await tester.pumpWidget(page('loading'));
      await tester.pumpWidget(page('ready'));
      await tester.pump(const Duration(milliseconds: 16));
      final loaded = tester.element(find.text('ready'));
      expect(find.text('loading'), findsOneWidget);
      await tester.pumpWidget(page('ready', reduced: true));
      expect(find.text('loading'), findsNothing);
      expect(tester.element(find.text('ready')), same(loaded));
      expect(tester.binding.transientCallbackCount, 0);
      await tester.pumpWidget(page('ready'));
      expect(tester.element(find.text('ready')), same(loaded));
    });

    group('in a tab', () {
      final shown = ValueNotifier(true);
      final label = ValueNotifier('loading');
      final fades = find.descendant(
        of: find.byType(SkeletonCrossfade),
        matching: find.byType(FadeTransition),
      );
      setUp(() {
        shown.value = true;
        label.value = 'loading';
      });
      tearDownAll(() {
        shown.dispose();
        label.dispose();
      });

      // As a tab does: only the ticker mode changes, not what is inside.
      Future<void> pump(WidgetTester tester) => tester.pumpWidget(
        _app(
          ValueListenableBuilder(
            valueListenable: shown,
            builder: (context, enabled, child) =>
                TickerMode(enabled: enabled, child: child!),
            child: ValueListenableBuilder(
              valueListenable: label,
              builder: (context, value, _) =>
                  SkeletonCrossfade(child: Text(value, key: ValueKey(value))),
            ),
          ),
        ),
      );

      testWidgets('leaving and coming back builds nothing again', (
        tester,
      ) async {
        await pump(tester);
        final built = tester.widget(fades);
        for (final value in [false, true]) {
          shown.value = value;
          await tester.pump();
          expect(tester.widget(fades), same(built));
          expect(tester.binding.hasScheduledFrame, isFalse);
        }
      });

      testWidgets('what arrives while hidden stands complete on return', (
        tester,
      ) async {
        await pump(tester);
        shown.value = false;
        await tester.pump();
        label.value = 'ready';
        await tester.pump();
        shown.value = true;
        await tester.pump();
        expect(find.text('loading'), findsNothing);
        expect(tester.widget<FadeTransition>(fades).opacity.value, 1);
        expect(tester.binding.transientCallbackCount, 0);

        // Seen again, the next page fades in as before.
        label.value = 'later';
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 16));
        expect(find.text('ready'), findsOneWidget);
        await tester.pumpAndSettle();
        expect(find.text('ready'), findsNothing);
      });

      testWidgets('leaving mid-fade completes it in the same frame', (
        tester,
      ) async {
        await pump(tester);
        label.value = 'ready';
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 16));
        double opacity(String text) => tester
            .widget<FadeTransition>(
              find
                  .ancestor(
                    of: find.text(text),
                    matching: find.byType(FadeTransition),
                  )
                  .first,
            )
            .opacity
            .value;
        expect(opacity('ready'), inExclusiveRange(0, 1));
        shown.value = false;
        await tester.pump();
        expect(opacity('ready'), 1);
        expect(opacity('loading'), 0);
        await tester.pump();
        expect(find.text('loading'), findsNothing);
        shown.value = true;
        await tester.pump();
        expect(opacity('ready'), 1);
        expect(tester.binding.transientCallbackCount, 0);
      });
    });

    testWidgets('a covered retry button cannot trigger a second request', (
      tester,
    ) async {
      var retries = 0;
      await tester.pumpWidget(
        _app(
          SkeletonCrossfade(
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => retries++,
              child: const SizedBox.square(
                dimension: 128,
                child: Text('Retry'),
              ),
            ),
          ),
        ),
      );
      final at = tester.getCenter(find.byType(SkeletonCrossfade));
      expect(find.semantics.byLabel('Retry'), findsOne);
      await tester.tapAt(at);
      expect(retries, 1);
      await tester.pumpWidget(
        _app(const SkeletonCrossfade(child: SizedBox.square(dimension: 128))),
      );
      await tester.pump(const Duration(milliseconds: 16));
      expect(find.text('Retry'), findsOneWidget);
      await tester.tapAt(at);
      expect(retries, 1);
      expect(find.semantics.byLabel('Retry'), findsNothing);
      expect(
        TickerMode.valuesOf(tester.element(find.text('Retry'))).enabled,
        isFalse,
      );
      await tester.pumpAndSettle();
    });

    for (final (rate, lead) in [(60.0, 16000), (90.0, 11111), (120.0, 8333)]) {
      testWidgets('the first loaded frame follows $rate Hz', (tester) async {
        tester.view.display.refreshRate = rate;
        addTearDown(tester.view.display.resetRefreshRate);
        await tester.pumpWidget(_page(loading: true));
        await tester.pumpWidget(_page(loading: false));
        final motion = AppMotion.effects(
          tester.element(find.byType(LoadedSliverFadeIn)),
          const AppMotionSpec(Duration(milliseconds: 150), Curves.easeOut),
        );
        final first = motion.curve.transform(
          lead / motion.duration.inMicroseconds,
        );
        expect(_sliverOpacity(tester), closeTo(first, 1e-6));
        await tester.pumpAndSettle();
      });
    }

    for (final hz in [60.0, 120.0]) {
      testWidgets('a slow first layout keeps the fade in step at $hz Hz', (
        tester,
      ) async {
        tester.view.display.refreshRate = hz;
        addTearDown(tester.view.display.resetRefreshRate);
        await tester.pumpWidget(_page(loading: true));
        await tester.pumpWidget(_page(loading: false));
        final first = _sliverOpacity(tester);
        final frame = SteadyStartTicks.frameForRate(hz);
        await tester.pump(frame);
        final second = _sliverOpacity(tester);
        await tester.pumpAndSettle();
        await tester.pumpWidget(_page(loading: true));
        await tester.pumpWidget(_page(loading: false));
        await tester.pump(const Duration(milliseconds: 85));
        expect(second, greaterThan(first));
        expect(_sliverOpacity(tester), closeTo(second, 1e-5));
        await tester.pumpAndSettle();
        expect(_sliverOpacity(tester), 1);
      });
    }

    testWidgets('fades loaded content in once over the skeleton', (
      tester,
    ) async {
      await tester.pumpWidget(_page(loading: true));
      expect(_sliverOpacity(tester), 1);

      await tester.pumpWidget(_page(loading: false));
      final first = _sliverOpacity(tester);
      expect(first, greaterThan(0));
      expect(first, lessThan(1));

      for (var frame = 0; frame < 3; frame++) {
        await tester.pump(const Duration(milliseconds: 17));
      }
      final mid = _sliverOpacity(tester);
      expect(mid, greaterThan(first));
      expect(mid, lessThan(1));

      await tester.pump(const Duration(milliseconds: 500));
      expect(_sliverOpacity(tester), 1);

      await tester.pumpWidget(_page(loading: false, build: 1));
      expect(_sliverOpacity(tester), 1);
      expect(find.text('loaded 1'), findsOneWidget);
    });

    testWidgets('content that takes another form fades in with no skeleton', (
      tester,
    ) async {
      Widget page(String form) => _app(
        CustomScrollView(
          slivers: [
            LoadedSliverFadeIn(
              loading: false,
              form: form,
              sliver: SliverToBoxAdapter(child: Text('loaded $form')),
            ),
          ],
        ),
      );
      await tester.pumpWidget(page('list'));
      expect(_sliverOpacity(tester), 1);
      await tester.pumpWidget(page('grid'));
      expect(find.text('loaded list'), findsNothing);
      expect(_sliverOpacity(tester), lessThan(.3));
      await tester.pump(const Duration(milliseconds: 50));
      expect(_sliverOpacity(tester), inExclusiveRange(0, 1));
      await tester.pumpAndSettle();
      expect(_sliverOpacity(tester), 1);
    });

    testWidgets('content there on the first build does not fade', (
      tester,
    ) async {
      await tester.pumpWidget(_page(loading: false));
      expect(_sliverOpacity(tester), 1);
    });

    testWidgets('a TV drops the skeleton as the content fades in', (
      tester,
    ) async {
      debugAndroidTvOverride = true;
      addTearDown(() => debugAndroidTvOverride = null);
      await tester.pumpWidget(_page(loading: true));
      await tester.pumpWidget(_page(loading: false));
      expect(find.text('skeleton'), findsNothing);
      expect(_sliverOpacity(tester), inExclusiveRange(0, 1));
      await tester.pumpAndSettle();
    });

    testWidgets('a Material page keeps the skeleton under the content '
        'until it is solid', (tester) async {
      tester.view.physicalSize = const Size(412, 915);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      var taps = 0;
      Widget page(bool loading) => _app(
        CustomScrollView(
          slivers: [
            LoadedSliverFadeIn(
              loading: loading,
              sliver: SliverToBoxAdapter(
                child: SizedBox(
                  height: 300,
                  child: loading
                      ? const Text('skeleton')
                      : TextButton(
                          onPressed: () => taps++,
                          child: const Text('loaded'),
                        ),
                ),
              ),
            ),
          ],
        ),
      );
      double opacityOf(String text) => tester
          .widget<SliverFadeTransition>(
            find.ancestor(
              of: find.text(text),
              matching: find.byType(SliverFadeTransition),
            ),
          )
          .opacity
          .value;

      await tester.pumpWidget(page(true));
      await tester.pumpWidget(page(false));
      // The frame that brings the rows still draws the skeleton almost
      // whole beneath them, so the boxes they share do not blink out.
      expect(find.text('skeleton'), findsOneWidget);
      expect(opacityOf('loaded'), lessThan(0.2));
      expect(opacityOf('skeleton'), greaterThan(0.95));
      // Only the content takes taps.
      await tester.tap(find.text('loaded'), warnIfMissed: false);
      expect(taps, 1);

      for (var frame = 0; frame < 3; frame++) {
        await tester.pump(const Duration(milliseconds: 17));
      }
      // It leaves as the content arrives, so nothing is left to drop.
      expect(opacityOf('skeleton'), inExclusiveRange(0, 0.6));
      await tester.pumpAndSettle();
      expect(find.text('skeleton'), findsNothing);
      expect(opacityOf('loaded'), 1);
    });

    for (final hz in [60.0, 90.0, 120.0]) {
      testWidgets('a whole page keeps its first fade step at $hz Hz', (
        tester,
      ) async {
        tester.view.display.refreshRate = hz;
        addTearDown(tester.view.display.resetRefreshRate);
        Future<double> arrive(Duration step) async {
          await tester.pumpWidget(const SizedBox());
          await tester.pumpWidget(
            _app(const SkeletonCrossfade(child: Text('loading'))),
          );
          await tester.pumpWidget(
            _app(const SkeletonCrossfade(child: Center(child: Text('ready')))),
          );
          await tester.pump(step);
          final fade = tester.widget<FadeTransition>(
            find
                .ancestor(
                  of: find.text('ready'),
                  matching: find.byType(FadeTransition),
                )
                .first,
          );
          final value = fade.opacity.value;
          await tester.pumpAndSettle();
          expect(find.text('loading'), findsNothing);
          expect(fade.opacity.value, 1);
          return value;
        }

        final first = await arrive(SteadyStartTicks.frameForRate(hz));
        expect(first, inExclusiveRange(0, 1));
        final late = await arrive(const Duration(milliseconds: 85));
        expect(late, closeTo(first, 1e-5));
      });
    }

    testWidgets('only the incoming cover can fly during a dissolve', (
      tester,
    ) async {
      final label = ValueNotifier('loading');
      addTearDown(label.dispose);
      HeroMode mode(String label) => tester.widget<HeroMode>(
        find
            .ancestor(of: find.text(label), matching: find.byType(HeroMode))
            .first,
      );

      await tester.pumpWidget(
        _app(
          ValueListenableBuilder<String>(
            valueListenable: label,
            builder: (context, value, _) => SkeletonCrossfade(
              child: Hero(
                key: ValueKey(value),
                tag: 'cover',
                child: Text(value),
              ),
            ),
          ),
        ),
      );
      expect(mode('loading').enabled, isTrue);
      label.value = 'loaded';
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 16));
      final outgoing = mode('loading');
      final incoming = mode('loaded');
      expect(outgoing.enabled, isFalse);
      expect(incoming.enabled, isTrue);
      for (var i = 0; i < 4; i++) {
        await tester.pump(const Duration(milliseconds: 16));
        expect(mode('loading'), same(outgoing));
        expect(mode('loaded'), same(incoming));
      }
      await tester.pumpAndSettle();
      expect(mode('loaded').enabled, isTrue);
      expect(find.text('loading'), findsNothing);
    });

    testWidgets('retrying mid-fade preserves each page until covered', (
      tester,
    ) async {
      Widget page(String name, String label) => _app(
        SkeletonCrossfade(
          child: Hero(key: ValueKey(name), tag: 'cover', child: Text(label)),
        ),
      );
      Element item(String name) => tester.element(find.byKey(ValueKey(name)));

      await tester.pumpWidget(page('load', 'loading'));
      final loading = item('load');
      await tester.pumpWidget(page('error', 'failed'));
      await tester.pump(const Duration(milliseconds: 16));
      await tester.pumpWidget(page('load', 'retry'));
      await tester.pump(const Duration(milliseconds: 16));
      expect(loading.mounted, isTrue);
      expect(find.text('failed'), findsOneWidget);
      expect(find.text('retry'), findsOneWidget);
      final enabled = tester
          .widgetList<HeroMode>(
            find.descendant(
              of: find.byType(SkeletonCrossfade),
              matching: find.byType(HeroMode),
            ),
          )
          .where((mode) => mode.enabled);
      expect(enabled, hasLength(1));

      await tester.pumpWidget(page('result', 'ready'));
      final ready = item('result');
      await tester.pumpWidget(page('result', 'ready again'));
      await tester.pumpAndSettle();
      expect(item('result'), same(ready));
      expect(find.text('ready again'), findsOneWidget);
      expect(find.byType(Hero), findsOneWidget);
      expect(loading.mounted, isFalse);

      await tester.pumpWidget(page('load', 'loading'));
      await tester.pump(const Duration(milliseconds: 16));
      await tester.pumpWidget(const SizedBox());
      expect(tester.binding.transientCallbackCount, 0);
    });

    testWidgets('a loaded screen dissolves over its loading one, '
        'which stays whole', (tester) async {
      addTearDown(() => debugAndroidTvOverride = null);
      for (final (size, tv) in [
        (const Size(412, 915), false),
        (const Size(1280, 800), false),
        (const Size(1280, 800), true),
      ]) {
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1;
        debugAndroidTvOverride = tv;
        await tester.pumpWidget(const SizedBox());
        await tester.pumpWidget(
          _app(const SkeletonCrossfade(child: Text('loading'))),
        );
        await tester.pumpWidget(
          _app(const SkeletonCrossfade(child: Center(child: Text('loaded')))),
        );
        await tester.pump(const Duration(milliseconds: 40));
        double opacityOf(String text) => tester
            .widget<FadeTransition>(
              find
                  .ancestor(
                    of: find.text(text),
                    matching: find.byType(FadeTransition),
                  )
                  .first,
            )
            .opacity
            .value;
        expect(opacityOf('loaded'), inExclusiveRange(0, 1));
        expect(opacityOf('loading'), 1);
        await tester.pumpAndSettle();
        expect(find.text('loading'), findsNothing);
      }
      tester.view.reset();
    });

    testWidgets('reduced motion and a disabled fade cut', (tester) async {
      await tester.pumpWidget(_page(loading: true, reduced: true));
      await tester.pumpWidget(_page(loading: false, reduced: true));
      expect(_sliverOpacity(tester), 1);

      await tester.pumpWidget(_page(loading: true, enabled: false));
      await tester.pumpWidget(_page(loading: false, enabled: false));
      expect(_sliverOpacity(tester), 1);
    });

    testWidgets('turning motion or fading off settles a running dissolve', (
      tester,
    ) async {
      for (final reduced in [true, false]) {
        await tester.pumpWidget(_page(loading: true));
        await tester.pumpWidget(_page(loading: false));
        await tester.pump(const Duration(milliseconds: 32));
        expect(_sliverOpacity(tester), inExclusiveRange(0, 1));
        await tester.pumpWidget(
          _page(loading: false, reduced: reduced, enabled: reduced),
        );
        expect(_sliverOpacity(tester), 1);
        expect(find.text('skeleton'), findsNothing);
      }
    });
  });

  group('fadeLoadedState', () {
    Widget states({
      required bool loading,
      required bool empty,
      bool delay = false,
      bool reduced = false,
    }) => _app(
      reduced: reduced,
      Builder(
        builder: (context) => CustomScrollView(
          slivers: fadeLoadedState(
            context,
            loading: loading,
            key: const ValueKey('state'),
            delayLoading: delay,
            [
              if (loading)
                const SliverToBoxAdapter(child: Text('spinner'))
              else if (empty)
                const SliverToBoxAdapter(child: Text('empty'))
              else
                const SliverToBoxAdapter(child: Text('rows')),
            ],
          ),
        ),
      ),
    );
    double opacityOf(WidgetTester tester, String text) => tester
        .widget<SliverFadeTransition>(
          find
              .ancestor(
                of: find.text(text),
                matching: find.byType(SliverFadeTransition),
              )
              .first,
        )
        .opacity
        .value;

    testWidgets('a Material page fades its loaded, failed or empty state in '
        'as one', (tester) async {
      await tester.pumpWidget(states(loading: true, empty: false));
      await tester.pumpWidget(states(loading: false, empty: true));
      expect(opacityOf(tester, 'empty'), inExclusiveRange(0, 1));
      // The spinner stays beneath until the state is solid.
      expect(find.text('spinner'), findsOneWidget);
      await tester.pumpAndSettle();
      expect(opacityOf(tester, 'empty'), 1);
      expect(find.text('spinner'), findsNothing);
    });

    testWidgets('an invisible loading mark schedules no animation frames', (
      tester,
    ) async {
      await tester.pumpWidget(
        _app(
          const CustomScrollView(
            slivers: [
              LoadedSliverFadeIn(
                loading: true,
                loadingDelay: loadingMarkDelay,
                sliver: SliverToBoxAdapter(child: AppLoadingIndicator()),
              ),
            ],
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 100));
      expect(tester.binding.transientCallbackCount, 0);
      await tester.pump(const Duration(milliseconds: 50));
      await tester.pump(const Duration(milliseconds: 16));
      expect(tester.binding.transientCallbackCount, greaterThan(0));
      await tester.pumpWidget(const SizedBox.shrink());
    });

    testWidgets('a partially visible spinner never flashes at full opacity', (
      tester,
    ) async {
      await tester.pumpWidget(states(loading: true, empty: false, delay: true));
      await tester.pump(loadingMarkDelay);
      await tester.pump(const Duration(milliseconds: 16));
      final before = opacityOf(tester, 'spinner');
      expect(before, inExclusiveRange(0, 0.5));
      await tester.pumpWidget(
        states(loading: false, empty: false, delay: true),
      );
      expect(opacityOf(tester, 'spinner'), inInclusiveRange(0, before));
      expect(opacityOf(tester, 'rows'), greaterThan(0));
      await tester.pumpAndSettle();
      expect(find.text('spinner'), findsNothing);
    });

    testWidgets('a held back loading mark shows only after 150 ms', (
      tester,
    ) async {
      await tester.pumpWidget(states(loading: true, empty: false, delay: true));
      expect(opacityOf(tester, 'spinner'), 0);
      await tester.pump(const Duration(milliseconds: 140));
      expect(opacityOf(tester, 'spinner'), 0);
      await tester.pump(const Duration(milliseconds: 10));
      await tester.pump(const Duration(milliseconds: 16));
      // It fades in rather than popping up.
      expect(opacityOf(tester, 'spinner'), inExclusiveRange(0, 1));
      await tester.pumpAndSettle();
      expect(opacityOf(tester, 'spinner'), 1);
      // Gone again under the state, as without the delay.
      await tester.pumpWidget(states(loading: false, empty: true, delay: true));
      expect(find.text('spinner'), findsOneWidget);
      await tester.pumpAndSettle();
      expect(find.text('spinner'), findsNothing);
    });

    testWidgets('a load sooner than that never shows the mark', (tester) async {
      await tester.pumpWidget(states(loading: true, empty: false, delay: true));
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pumpWidget(states(loading: false, empty: true, delay: true));
      // Nothing to fade from: the state fades in over the page alone.
      expect(find.text('spinner'), findsNothing);
      expect(opacityOf(tester, 'empty'), inExclusiveRange(0, 1));
      await tester.pump(const Duration(milliseconds: 200));
      await tester.pumpAndSettle();
      expect(opacityOf(tester, 'empty'), 1);
    });

    testWidgets('reduced motion holds the mark back too, then shows it at '
        'once', (tester) async {
      await tester.pumpWidget(
        states(loading: true, empty: false, delay: true, reduced: true),
      );
      expect(opacityOf(tester, 'spinner'), 0);
      await tester.pump(const Duration(milliseconds: 150));
      expect(opacityOf(tester, 'spinner'), 1);
      expect(tester.binding.transientCallbackCount, 0);
    });

    for (final (look, mornye, tv) in [
      ('Mornye', true, false),
      ('a TV', false, true),
    ]) {
      testWidgets('$look keeps the slivers as they are', (tester) async {
        debugAndroidTvOverride = tv;
        addTearDown(() => debugAndroidTvOverride = null);
        Widget app(bool loading) => MaterialApp(
          theme: mornye ? MornyeTheme.build(Brightness.light) : null,
          home: Scaffold(
            body: Builder(
              builder: (context) => CustomScrollView(
                slivers: fadeLoadedState(
                  context,
                  loading: loading,
                  key: const ValueKey('state'),
                  [
                    SliverToBoxAdapter(
                      child: Text(loading ? 'spinner' : 'rows'),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
        await tester.pumpWidget(app(true));
        await tester.pumpWidget(app(false));
        expect(find.byType(LoadedSliverFadeIn), findsNothing);
        expect(find.byType(SliverFadeTransition), findsNothing);
        expect(find.text('rows'), findsOneWidget);
      });
    }
  });

  group('StaggeredListItem', () {
    Iterable<double> itemOpacities(WidgetTester tester) => tester
        .widgetList<FadeTransition>(
          find.descendant(
            of: find.byType(StaggeredListItem),
            matching: find.byType(FadeTransition),
          ),
        )
        .map((fade) => fade.opacity.value);

    testWidgets('the first row shows on the first frame', (tester) async {
      await tester.pumpWidget(
        _app(
          ListView(
            children: [
              for (var i = 0; i < 3; i++)
                StaggeredListItem(
                  index: i,
                  child: SizedBox(height: 40, child: Text('row $i')),
                ),
            ],
          ),
        ),
      );
      final opacities = itemOpacities(tester).toList();
      expect(opacities.first, greaterThan(0));
      final frames = await tester.pumpAndSettle(
        const Duration(milliseconds: 16),
      );
      expect(frames, lessThanOrEqualTo(62));
      expect(itemOpacities(tester), everyElement(1));
    });

    testWidgets('shelves built while the page scrolls do not replay it', (
      tester,
    ) async {
      final controller = ScrollController();
      addTearDown(controller.dispose);
      await tester.pumpWidget(
        _app(
          ListView.builder(
            controller: controller,
            itemExtent: 200,
            itemCount: 30,
            itemBuilder: (context, shelf) => ListView.builder(
              scrollDirection: Axis.horizontal,
              itemCount: 6,
              itemBuilder: (context, index) => StaggeredListItem(
                index: index,
                child: SizedBox(width: 120, child: Text('$shelf-$index')),
              ),
            ),
          ),
        ),
      );
      expect(itemOpacities(tester), isNotEmpty);
      await tester.pump(const Duration(seconds: 1));

      controller.jumpTo(1200);
      await tester.pump();
      expect(find.text('7-0'), findsOneWidget);
      expect(itemOpacities(tester), everyElement(1));
    });

    testWidgets('reduced motion shows rows at once', (tester) async {
      await tester.pumpWidget(
        _app(
          const StaggeredListItem(index: 0, child: Text('row')),
          reduced: true,
        ),
      );
      expect(itemOpacities(tester), isEmpty);
    });

    testWidgets('reducing motion settles a moving row and stops its ticker', (
      tester,
    ) async {
      Widget app(bool reduced) => MaterialApp(
        home: MediaQuery(
          data: MediaQueryData(disableAnimations: reduced),
          child: const StaggeredListItem(index: 0, child: Text('row')),
        ),
      );
      await tester.pumpWidget(app(false));
      await tester.pump(const Duration(milliseconds: 32));
      expect(itemOpacities(tester).single, inExclusiveRange(0, 1));
      await tester.pumpWidget(app(true));
      expect(itemOpacities(tester), isEmpty);
      expect(tester.getTopLeft(find.text('row')).dy, 0);
      expect(tester.binding.transientCallbackCount, 0);
    });

    testWidgets('Mornye skips list stagger and shows rows at once', (
      tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: MornyeTheme.build(Brightness.light),
          home: const Scaffold(
            body: StaggeredListItem(index: 2, child: Text('row')),
          ),
        ),
      );
      expect(itemOpacities(tester), isEmpty);
      expect(find.text('row'), findsOneWidget);
    });
  });

  group('ShimmerLoading', () {
    const box = SizedBox(
      width: 200,
      height: 20,
      child: ColoredBox(color: Colors.grey),
    );

    testWidgets('sweeps at most 30 times a second without rebuilding', (
      tester,
    ) async {
      await tester.pumpWidget(_app(const ShimmerLoading(child: box)));
      final mask = find.bySubtype<ShaderMask>();
      final original = tester.widget(mask);
      final shaders = <Shader?>{};
      for (var frame = 0; frame < 120; frame++) {
        await tester.pump(const Duration(microseconds: 8333));
        expect(tester.widget(mask), same(original));
        shaders.add(tester.layers.whereType<ShaderMaskLayer>().single.shader);
      }
      // 120 frames at 120 Hz span one second.
      expect(shaders.length, inInclusiveRange(20, 31));
      expect(DecorativePhase.debugClockRunning, isTrue);

      await tester.pumpWidget(_app(const SizedBox()));
      expect(DecorativePhase.debugClockRunning, isFalse);
    });

    testWidgets('reduced motion keeps the placeholders still', (tester) async {
      await tester.pumpWidget(
        _app(const ShimmerLoading(child: box), reduced: true),
      );
      expect(find.bySubtype<ShaderMask>(), findsNothing);
      expect(DecorativePhase.debugClockRunning, isFalse);
    });

    testWidgets('low keeps the placeholder size and drops the sweep', (
      tester,
    ) async {
      const run = ShimmerLoading(child: SkeletonBox(width: 192, height: 40));
      for (final tier in [MaterialMotionTier.mid, MaterialMotionTier.low]) {
        await tester.pumpWidget(
          _app(MaterialMotionScope(tier: tier, child: run)),
        );
        expect(tester.getSize(find.byType(SkeletonBox)), const Size(192, 40));
        expect(
          DecorativePhase.debugClockRunning,
          tier != MaterialMotionTier.low,
        );
        expect(
          find.bySubtype<ShaderMask>(),
          tier == MaterialMotionTier.low ? findsNothing : findsOneWidget,
        );
      }
    });
  });
}
