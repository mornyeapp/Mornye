import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/widgets/motion/mornye_glyph_replace.dart';

void main() {
  Future<void> pump(
    WidgetTester tester, {
    required bool playing,
    bool loading = false,
    bool still = false,
    bool reduce = false,
    bool visible = true,
  }) => tester.pumpWidget(
    MaterialApp(
      home: MediaQuery(
        data: MediaQueryData(disableAnimations: still, reduceMotion: reduce),
        child: TickerMode(
          enabled: visible,
          child: Center(
            child: MornyeTransportGlyph(
              loading: loading,
              spinner: const Text('spinner'),
              glyph: Text(playing ? 'pause' : 'play', key: ValueKey(playing)),
            ),
          ),
        ),
      ),
    ),
  );

  double scaleOf(WidgetTester tester, String glyph) {
    final text = find.text(glyph);
    return tester.getRect(text).width / tester.getSize(text).width;
  }

  testWidgets('a second tap catches the arriving glyph at its visible size', (
    tester,
  ) async {
    await pump(tester, playing: false);
    await pump(tester, playing: true);
    await tester.pump(const Duration(milliseconds: 200));
    final caught = scaleOf(tester, 'pause');
    expect(caught, greaterThan(0.7));
    await pump(tester, playing: false);
    expect(scaleOf(tester, 'pause'), closeTo(caught, 0.001));
    await tester.pump(const Duration(milliseconds: 50));
    expect(scaleOf(tester, 'pause'), closeTo(caught / 2, 0.001));
    await tester.pump(const Duration(milliseconds: 60));
    expect(find.text('pause'), findsNothing);
    await tester.pumpAndSettle();
  });

  testWidgets('a returning glyph takes over the one already on screen', (
    tester,
  ) async {
    await pump(tester, playing: false);
    await pump(tester, playing: true);
    await tester.pump(const Duration(milliseconds: 55));
    for (var tap = 0; tap < 10; tap++) {
      final play = scaleOf(tester, 'play');
      final pause = scaleOf(tester, 'pause');
      await pump(tester, playing: tap.isOdd);
      expect(find.text('play'), findsOneWidget);
      expect(find.text('pause'), findsOneWidget);
      expect(scaleOf(tester, 'play'), closeTo(play, 0.001));
      expect(scaleOf(tester, 'pause'), closeTo(pause, 0.001));
      await tester.pump(const Duration(microseconds: 8333));
    }
    await tester.pumpAndSettle();
    expect(find.text('play'), findsNothing);
    expect(scaleOf(tester, 'pause'), closeTo(1, 0.001));
  });

  testWidgets('muting a route retires both the old glyph and pending motion', (
    tester,
  ) async {
    await pump(tester, playing: false);
    await pump(tester, playing: true);
    await tester.pump(const Duration(milliseconds: 48));
    await pump(tester, playing: true, visible: false);
    expect(find.text('play'), findsNothing);
    expect(scaleOf(tester, 'pause'), closeTo(1, 0.001));
    await pump(tester, playing: false, visible: false);
    await pump(tester, playing: false);
    expect(find.text('pause'), findsNothing);
    expect(scaleOf(tester, 'play'), closeTo(1, 0.001));
  });

  testWidgets(
    'iOS Reduce Motion stops growth and keeps a fade on the next tap',
    (tester) async {
      await pump(tester, playing: false);
      await pump(tester, playing: true);
      await tester.pump(const Duration(milliseconds: 40));
      await pump(tester, playing: true, reduce: true);
      expect(scaleOf(tester, 'pause'), closeTo(1, 0.001));
      await pump(tester, playing: false, reduce: true);
      await tester.pump(const Duration(milliseconds: 45));
      for (final name in ['play', 'pause']) {
        expect(scaleOf(tester, name), closeTo(1, 0.001));
        final transition = find.ancestor(
          of: find.text(name),
          matching: find.byType(FadeTransition),
        );
        final opacity = tester.widget<FadeTransition>(transition.first).opacity;
        expect(opacity.value, inExclusiveRange(0, 1));
      }
      await tester.pumpAndSettle();
    },
  );

  testWidgets('a new glyph grows a little past its size and settles', (
    tester,
  ) async {
    await pump(tester, playing: false);
    await pump(tester, playing: true);
    var largest = 0.0;
    for (var frame = 0; frame < 60; frame++) {
      await tester.pump(const Duration(milliseconds: 16));
      largest = largest < scaleOf(tester, 'pause')
          ? scaleOf(tester, 'pause')
          : largest;
    }
    expect(largest, inInclusiveRange(1.03, 1.2));
    await tester.pumpAndSettle();
    expect(scaleOf(tester, 'pause'), closeTo(1, 0.01));
    expect(find.text('play'), findsNothing);
  });

  testWidgets('a song that starts soon shows no spinner', (tester) async {
    await pump(tester, playing: false);
    await pump(tester, playing: true, loading: true);
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('spinner'), findsNothing);
    expect(find.text('pause'), findsOneWidget);
    await pump(tester, playing: true);
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('spinner'), findsNothing);
  });

  testWidgets('only the current glyph is read while the spinner leaves', (
    tester,
  ) async {
    await pump(tester, playing: false, loading: true);
    await tester.pump(const Duration(milliseconds: 405));
    await tester.pump(const Duration(milliseconds: 55));
    final size = scaleOf(tester, 'play');
    final spinner = tester.element(find.text('spinner'));
    await pump(tester, playing: true);
    expect(tester.element(find.text('spinner')), same(spinner));
    expect(scaleOf(tester, 'play'), closeTo(size, 0.001));
    expect(scaleOf(tester, 'spinner'), closeTo(1, 0.001));
    expect(find.semantics.byLabel('pause'), findsOne);
    expect(find.semantics.byLabel('spinner'), findsNothing);
    expect(find.semantics.byLabel('play'), findsNothing);
    await tester.pumpAndSettle();
    expect(find.text('play'), findsNothing);
    expect(find.text('spinner'), findsNothing);
  });

  testWidgets('a song that takes a while shows it until it plays', (
    tester,
  ) async {
    await pump(tester, playing: true, loading: true);
    await tester.pump(const Duration(milliseconds: 450));
    await tester.pumpAndSettle();
    expect(find.text('spinner'), findsOneWidget);
    expect(find.text('pause'), findsNothing);
    await pump(tester, playing: true);
    await tester.pumpAndSettle();
    expect(find.text('spinner'), findsNothing);
    expect(find.text('pause'), findsOneWidget);
  });

  testWidgets('Reduce Motion only fades', (tester) async {
    await pump(tester, playing: false, still: true);
    await pump(tester, playing: true, still: true);
    await tester.pump(const Duration(milliseconds: 60));
    expect(
      find.ancestor(
        of: find.text('pause'),
        matching: find.byType(FadeTransition),
      ),
      findsWidgets,
    );
    await tester.pumpAndSettle();
    expect(find.text('play'), findsNothing);
  });
}
