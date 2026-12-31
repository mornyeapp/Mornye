import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/widgets/player_hold.dart';

void main() {
  const cover = ValueKey('cover');

  Future<List<Completer<void>>> show(
    WidgetTester tester, {
    bool opens = true,
    bool still = false,
  }) async {
    final opened = <Completer<void>>[];
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.dark(),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(disableAnimations: still),
          child: child!,
        ),
        home: PlayerHoldStage(
          onHeld: !opens
              ? null
              : () {
                  opened.add(Completer());
                  return opened.last.future;
                },
          child: Column(
            children: [
              const Expanded(
                child: PlayerHold(
                  child: ColoredBox(
                    key: cover,
                    color: Color(0xFF336699),
                    child: SizedBox.expand(),
                  ),
                ),
              ),
              Material(
                child: TextButton(onPressed: () {}, child: const Text('Play')),
              ),
            ],
          ),
        ),
      ),
    );
    return opened;
  }

  double width(WidgetTester tester) => tester.getRect(find.byKey(cover)).width;

  testWidgets('a held cover gives in and opens the designs', (tester) async {
    final opened = await show(tester);
    final finger = await tester.startGesture(const Offset(400, 200));
    await tester.pump(const Duration(milliseconds: 120));
    await tester.pump(const Duration(milliseconds: 16));
    expect(width(tester), 800);
    await tester.pump(const Duration(milliseconds: 40));
    await tester.pump(const Duration(milliseconds: 200));
    expect(width(tester), lessThan(800));
    expect(opened, isEmpty);
    await tester.pump(const Duration(milliseconds: 200));
    expect(opened, hasLength(1));
    await tester.pump();
    expect(width(tester), closeTo(760, .01));
    // A page that opens takes the finger away from the one below.
    await finger.cancel();
    await tester.pump(const Duration(milliseconds: 16));
    await tester.pump(const Duration(milliseconds: 300));
    // It waits like this under the page that goes on from there.
    expect(width(tester), closeTo(760, .01));
    opened.single.complete();
    await tester.pump();
    await tester.pump();
    expect(width(tester), 800);
  });

  testWidgets('a swipe or a short press lets it go', (tester) async {
    final opened = await show(tester);
    final finger = await tester.startGesture(const Offset(400, 200));
    await tester.pump(const Duration(milliseconds: 200));
    await tester.pump(const Duration(milliseconds: 100));
    expect(width(tester), lessThan(800));
    await finger.moveBy(const Offset(60, 0));
    await tester.pumpAndSettle();
    expect(width(tester), 800);
    await tester.pump(const Duration(seconds: 1));
    await finger.up();
    await tester.pumpAndSettle();
    expect(opened, isEmpty);
    await tester.longPress(find.text('Play'));
    await tester.pumpAndSettle();
    expect(opened, isEmpty);
    expect(width(tester), 800);
  });

  testWidgets('reduced motion opens them without moving the page', (
    tester,
  ) async {
    final opened = await show(tester, still: true);
    final finger = await tester.startGesture(const Offset(400, 200));
    await tester.pump(const Duration(milliseconds: 400));
    expect(width(tester), 800);
    await tester.pump(const Duration(milliseconds: 200));
    expect(opened, hasLength(1));
    expect(width(tester), 800);
    await finger.up();
  });

  testWidgets('a player without designs ignores a hold', (tester) async {
    final opened = await show(tester, opens: false);
    await tester.longPress(find.byKey(cover));
    await tester.pump();
    expect(opened, isEmpty);
    expect(width(tester), 800);
  });

  testWidgets('a cover on its own still answers a hold', (tester) async {
    var held = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: PlayerHold(
          otherwise: () => held++,
          child: const ColoredBox(key: cover, color: Color(0xFF336699)),
        ),
      ),
    );
    await tester.longPress(find.byKey(cover));
    expect(held, 1);
  });
}
