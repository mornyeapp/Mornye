import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/widgets/song_details/song_pager.dart';

const _side = 240.0;
const _title = ValueKey('title');
const _frame = Duration(microseconds: 8333);

Future<SongPull> _show(
  WidgetTester tester, {
  int start = 0,
  bool still = false,
}) async {
  final index = ValueNotifier(start);
  final pull = SongPull(
    vsync: tester,
    turn: (step, {required ask}) {
      final next = index.value + step;
      if (next < 0 || next >= 8) return false;
      if (!ask) index.value = next;
      return true;
    },
  );
  addTearDown(() {
    pull.dispose();
    index.dispose();
  });

  await tester.pumpWidget(
    MediaQuery(
      data: MediaQueryData(disableAnimations: still),
      child: Directionality(
        textDirection: TextDirection.ltr,
        child: Center(
          child: SongPullArea(
            pull: pull,
            child: ValueListenableBuilder<int>(
              valueListenable: index,
              builder: (context, song, _) => Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  SizedBox.square(
                    dimension: _side,
                    child: SongCovers(
                      pull: pull,
                      index: song,
                      length: 8,
                      side: _side,
                      beside: true,
                      coverAt: (_, number) => ColoredBox(
                        key: ValueKey('art $number'),
                        color: const Color(0xff334455),
                      ),
                    ),
                  ),
                  PulledWords(
                    pull: pull,
                    child: Text('Song $song', key: _title),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    ),
  );
  return pull;
}

void main() {
  for (final still in [false, true]) {
    testWidgets('a cancelled full pull keeps the song (still $still)', (
      tester,
    ) async {
      final pull = await _show(tester, still: still);
      final hand = await tester.startGesture(
        tester.getCenter(find.byType(SongCovers)),
      );
      await hand.moveBy(const Offset(-25, 0));
      await hand.moveBy(const Offset(-100, 0));
      await tester.pump(_frame);
      expect(pull.offset.value, lessThan(-90));
      await hand.cancel();
      if (still) expect(pull.offset.value, 0);
      await tester.pumpAndSettle();
      expect(find.text('Song 0'), findsOneWidget);
      expect(pull.offset.value, 0);
      expect(pull.words, 0);
    });
  }

  testWidgets(
    'a mouse selects on desktop while a finger still turns the page',
    (tester) async {
      final previous = debugDesktopPlatformOverride;
      addTearDown(() => debugDesktopPlatformOverride = previous);
      debugDesktopPlatformOverride = true;
      await _show(tester);
      final cover = find.byType(SongCovers);
      await tester.drag(
        cover,
        const Offset(-130, 0),
        kind: PointerDeviceKind.mouse,
      );
      await tester.pumpAndSettle();
      expect(find.text('Song 0'), findsOneWidget);
      await tester.drag(cover, const Offset(-130, 0));
      await tester.pumpAndSettle();
      expect(find.text('Song 1'), findsOneWidget);
    },
  );

  testWidgets('the cover follows the first accepted movement', (tester) async {
    final pull = await _show(tester);
    final cover = find.byKey(const ValueKey('art 0'));
    final center = tester.getCenter(cover);
    final hand = await tester.startGesture(center);
    await hand.moveBy(const Offset(-30, 0));
    await tester.pump(_frame);
    expect(tester.getCenter(cover).dx, center.dx - 30);
    expect(pull.words, -30);
    await hand.cancel();
    await tester.pumpAndSettle();
  });

  testWidgets('catching the outgoing song does not tug its words across', (
    tester,
  ) async {
    final pull = await _show(tester, start: 2);
    pull.go(1, still: false);
    await tester.pump();
    await tester.pump(_frame * 4);
    final title = find.byKey(_title);
    final x = tester.getCenter(title).dx;
    final cover = pull.offset.value;
    expect(cover, greaterThan(100));
    final hand = await tester.startGesture(
      tester.getCenter(find.byType(SongCovers)),
    );
    await hand.moveBy(const Offset(-25, 0));
    await hand.moveBy(const Offset(-3, 0));
    await tester.pump(_frame);
    expect(tester.getCenter(title).dx, closeTo(x - 28 * .22, .01));
    expect(pull.offset.value, closeTo(cover - 28, .01));
    await hand.up();
    await tester.pumpAndSettle();
    expect(find.text('Song 3'), findsOneWidget);
    expect(pull.words, 0);
  });

  testWidgets('moving covers and words only repaint under the hand', (
    tester,
  ) async {
    await _show(tester, start: 1);
    final cover = find.byKey(const ValueKey('art 1'));
    final title = find.byKey(_title);
    final finger = await tester.startGesture(tester.getCenter(cover));
    await finger.moveBy(const Offset(-27, 0));
    await tester.pump(_frame);
    final art = tester.getCenter(cover).dx;
    final text = tester.getCenter(title).dx;
    final tree = find
        .descendant(
          of: find.byType(SongPullArea),
          matching: find.byWidgetPredicate((_) => true),
        )
        .evaluate()
        .toSet();
    final previous = debugOnRebuildDirtyWidget;
    var builds = 0;
    debugOnRebuildDirtyWidget = (element, builtOnce) {
      previous?.call(element, builtOnce);
      if (tree.contains(element)) builds++;
    };
    try {
      for (var i = 1; i <= 12; i++) {
        await finger.moveBy(const Offset(-1.5, 0));
        await tester.pump(_frame);
        expect(tester.getCenter(cover).dx, closeTo(art - i * 1.5, .01));
        expect(tester.getCenter(title).dx, closeTo(text - i * .33, .01));
      }
    } finally {
      debugOnRebuildDirtyWidget = previous;
    }
    await finger.cancel();
    await tester.pumpAndSettle();
    expect(builds, 0);
  });

  testWidgets('a key turn during a pull does not turn again on release', (
    tester,
  ) async {
    final pull = await _show(tester);
    final hand = await tester.startGesture(
      tester.getCenter(find.byType(SongCovers)),
    );
    await hand.moveBy(const Offset(-26, 0));
    await hand.moveBy(const Offset(-70, 0));
    await tester.pump(_frame);
    pull.go(1, still: false);
    await tester.pump(_frame);
    await hand.moveBy(const Offset(-40, 0));
    await hand.up();
    await tester.pumpAndSettle();
    expect(find.text('Song 1'), findsOneWidget);
    expect(pull.words, 0);
    expect(pull.offset.value, 0);
  });

  testWidgets('a returning edge only resists new movement once', (
    tester,
  ) async {
    final pull = await _show(tester);
    pull.start(DragStartDetails());
    pull.update(
      DragUpdateDetails(
        globalPosition: Offset.zero,
        delta: const Offset(112, 0),
      ),
    );
    pull.cancel(still: false);
    await tester.pump();
    await tester.pump(_frame * 3);
    final before = pull.offset.value;
    expect(before, greaterThan(10));
    final words = pull.words;
    pull.start(DragStartDetails());
    pull.update(
      DragUpdateDetails(globalPosition: Offset.zero, delta: const Offset(2, 0)),
    );
    expect(pull.offset.value, closeTo(before + .5, .01));
    expect(pull.words, closeTo(words + .5, .01));
    pull.cancel(still: false);
    await tester.pumpAndSettle();
  });

  testWidgets('two quick turns keep the outgoing cover in view', (
    tester,
  ) async {
    final pull = await _show(tester);
    final outgoing = find.byKey(const ValueKey('art 0'));
    pull.go(1, still: false);
    await tester.pump();
    await tester.pump(_frame * 4);
    final x = tester.getCenter(outgoing).dx;
    pull.go(1, still: false);
    await tester.pump();
    expect(tester.getCenter(outgoing).dx, closeTo(x, .01));
    await tester.pumpAndSettle();
    expect(find.text('Song 2'), findsOneWidget);
    expect(outgoing, findsNothing);
  });
}
