import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/theme/app_motion.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/theme/material_motion.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/widgets/spoken/spoken_parts.dart';
import 'package:mornye/widgets/spoken/spoken_rows.dart';

class _Paints extends CustomPainter {
  int count = 0;

  @override
  void paint(Canvas canvas, Size size) {
    count++;
  }

  @override
  bool shouldRepaint(_Paints oldDelegate) => false;
}

Widget _page(
  Widget child, {
  MaterialMotionTier tier = MaterialMotionTier.flagship,
  bool reduced = false,
}) => MaterialApp(
  theme: AppTheme.light(),
  themeAnimationDuration: Duration.zero,
  home: MaterialMotionScope(
    tier: tier,
    child: MediaQuery(
      data: MediaQueryData(disableAnimations: reduced),
      child: Scaffold(body: child),
    ),
  ),
);

Future<void> _frames(WidgetTester tester) async {
  for (var i = 0; i < 12; i++) {
    await tester.pump(const Duration(microseconds: 8333));
  }
}

void main() {
  testWidgets('the row fade changes opacity without painting the rows again', (
    tester,
  ) async {
    final paints = _Paints();
    await tester.pumpWidget(
      _page(
        CustomScrollView(
          slivers: [
            SpokenFade(
              fades: true,
              sliver: SliverToBoxAdapter(
                child: CustomPaint(painter: paints, size: const Size(390, 280)),
              ),
            ),
          ],
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 16));
    expect(paints.count, greaterThan(0));
    expect(tester.binding.transientCallbackCount, greaterThan(0));
    paints.count = 0;
    await _frames(tester);
    expect(paints.count, 0);
    await tester.pumpAndSettle();
  });

  testWidgets('an inexpensive or reduced-motion page shows its rows at once', (
    tester,
  ) async {
    for (final reduced in [false, true]) {
      final paints = _Paints();
      await tester.pumpWidget(
        _page(
          CustomScrollView(
            slivers: [
              SpokenFade(
                fades: true,
                sliver: SliverToBoxAdapter(
                  child: CustomPaint(
                    painter: paints,
                    size: const Size(390, 280),
                  ),
                ),
              ),
            ],
          ),
          tier: reduced ? MaterialMotionTier.flagship : MaterialMotionTier.low,
          reduced: reduced,
        ),
      );
      expect(paints.count, 1);
      await tester.pump();
      expect(tester.binding.transientCallbackCount, 0);
      await tester.pumpWidget(const SizedBox());
    }
  });

  testWidgets('a hidden list finishes its fade and is ready when revisited', (
    tester,
  ) async {
    final enabled = ValueNotifier(true);
    addTearDown(enabled.dispose);
    await tester.pumpWidget(
      _page(
        ValueListenableBuilder(
          valueListenable: enabled,
          builder: (_, on, child) => TickerMode(enabled: on, child: child!),
          child: const CustomScrollView(
            slivers: [
              SpokenFade(
                fades: true,
                sliver: SliverToBoxAdapter(child: Text('Chapter 1')),
              ),
            ],
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 16));
    final chapter = tester.element(find.text('Chapter 1'));
    final fade = tester.widget<SliverFadeTransition>(
      find.byType(SliverFadeTransition),
    );
    expect(fade.opacity.value, inExclusiveRange(0, 1));
    enabled.value = false;
    await tester.pump();
    expect(fade.opacity.value, 1);
    enabled.value = true;
    await tester.pump();
    expect(tester.element(find.text('Chapter 1')), same(chapter));
    expect(tester.binding.transientCallbackCount, 0);
  });

  testWidgets('a moving return button keeps its label and tap action', (
    tester,
  ) async {
    final to = ValueNotifier<Duration?>(null);
    addTearDown(to.dispose);
    var taps = 0;
    await tester.pumpWidget(
      _page(
        Center(
          child: SpokenReturn(
            to: to,
            label: (time) => 'Back to ${time.inMinutes}:00',
            onReturn: () => taps++,
            child: const Text('Chapter 5'),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    to.value = const Duration(minutes: 10);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 16));
    final from = tester.getCenter(find.text('Back to 10:00'));
    var builds = 0;
    final previous = debugOnRebuildDirtyWidget;
    debugOnRebuildDirtyWidget = (element, builtOnce) {
      previous?.call(element, builtOnce);
      if (element.widget case Text(data: 'Back to 10:00')) builds++;
    };
    try {
      await _frames(tester);
    } finally {
      debugOnRebuildDirtyWidget = previous;
    }
    expect(tester.getCenter(find.text('Back to 10:00')), isNot(from));
    expect(builds, 0);
    await tester.pumpAndSettle();
    to.value = const Duration(minutes: 12);
    await tester.pump();
    await tester.tap(find.text('Back to 12:00'));
    expect(taps, 1);
    to.value = null;
    await tester.pumpAndSettle();
    expect(find.text('Chapter 5'), findsOne);
  });

  testWidgets('the chip shape finishes at the same time as its label', (
    tester,
  ) async {
    final selected = ValueNotifier(0);
    addTearDown(selected.dispose);
    for (final reduced in [false, true]) {
      await tester.pumpWidget(
        _page(
          ValueListenableBuilder(
            valueListenable: selected,
            builder: (_, value, _) => SpokenChips<int>(
              selected: value,
              onSelected: (index) => selected.value = index,
              chips: const [
                (value: 0, label: 'All', count: null),
                (value: 1, label: 'New', count: 3),
              ],
            ),
          ),
          reduced: reduced,
        ),
      );
      await tester.pumpAndSettle();
      final context = tester.element(find.byType(SpokenChips<int>));
      selected.value = 1 - selected.value;
      await tester.pump();
      final spec = AppMotion.spatialFast(
        context,
        const AppMotionSpec(Duration.zero, Curves.linear),
      );
      await tester.pump(spec.duration + const Duration(milliseconds: 1));
      expect(tester.binding.transientCallbackCount, 0);
      final expected = selected.value == 1 ? 'New 3' : 'All';
      expect(
        find.byWidgetPredicate(
          (widget) =>
              widget is Semantics &&
              widget.properties.label == expected &&
              widget.properties.selected == true,
        ),
        findsOne,
      );
    }
  });

  for (final tier in [MaterialMotionTier.low, MaterialMotionTier.high]) {
    testWidgets(
      'a ${tier.name} tier desktop highlight leaves the header alone',
      (tester) async {
        debugDesktopPlatformOverride = true;
        addTearDown(() => debugDesktopPlatformOverride = null);
        final paints = _Paints();
        int? pointed;
        await tester.pumpWidget(
          _page(
            CustomScrollView(
              slivers: [
                SliverToBoxAdapter(
                  child: CustomPaint(
                    painter: paints,
                    size: const Size(390, 120),
                  ),
                ),
                SpokenRows(
                  count: 4,
                  itemBuilder: (_, i) => SpokenRow(
                    place: (first: i == 0, last: i == 3),
                    height: 60,
                    onPointed: (on) => pointed = on ? i : null,
                    onTap: () {},
                    builder: (_, _) => Text('Episode $i'),
                  ),
                ),
              ],
            ),
            tier: tier,
          ),
        );
        await tester.pumpAndSettle();
        final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
        await mouse.addPointer(location: Offset.zero);
        await mouse.moveTo(tester.getCenter(find.text('Episode 0')));
        await tester.pumpAndSettle();
        expect(pointed, 0);
        await mouse.moveTo(tester.getCenter(find.text('Episode 2')));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 150));
        expect(pointed, 2);
        paints.count = 0;
        await _frames(tester);
        expect(paints.count, 0);
        expect(
          tester.binding.transientCallbackCount,
          tier == MaterialMotionTier.low ? isZero : greaterThan(0),
        );
        await mouse.removePointer();
        await tester.pumpAndSettle();
      },
    );
  }
}
