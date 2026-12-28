import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/widgets/motion/mornye_glyph_replace.dart';

void main() {
  Future<void> pump(
    WidgetTester tester, {
    required bool playing,
    bool loading = false,
    bool still = false,
  }) => tester.pumpWidget(
    MaterialApp(
      home: MediaQuery(
        data: MediaQueryData(disableAnimations: still),
        child: Center(
          child: MornyeTransportGlyph(
            loading: loading,
            spinner: const Text('spinner'),
            glyph: Text(playing ? 'pause' : 'play', key: ValueKey(playing)),
          ),
        ),
      ),
    ),
  );

  double scaleOf(WidgetTester tester, String glyph) => tester
      .widget<Transform>(
        find
            .ancestor(of: find.text(glyph), matching: find.byType(Transform))
            .first,
      )
      .transform
      .storage[0];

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
