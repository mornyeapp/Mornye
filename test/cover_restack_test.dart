import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/theme/material_motion.dart';
import 'package:mornye/widgets/cover_restack.dart';

void main() {
  late ui.Image picture;
  late ValueNotifier<bool> albums;
  final arrived = <String>[];

  setUp(() async {
    arrived.clear();
    albums = ValueNotifier(false);
    final recorder = ui.PictureRecorder();
    Canvas(recorder).drawPaint(Paint()..color = const Color(0xFF3060C0));
    picture = await recorder.endRecording().toImage(8, 8);
  });
  tearDown(() {
    albums.dispose();
    picture.dispose();
  });

  final pile = GlobalKey<CoverRestackState>();

  // Songs, or the albums they are from: two pages of one pile.
  Widget pages({
    bool reduceMotion = false,
    VoidCallback? onTap,
    ValueChanged<String>? onNames,
    MaterialMotionTier tier = MaterialMotionTier.flagship,
  }) {
    Widget cover(String id, double side, List<String> names, int index) =>
        SizedBox.square(
          key: ValueKey(id),
          dimension: side,
          child: GestureDetector(
            onTap: onTap,
            child: RestackCover(
              names: () {
                onNames?.call(id);
                return [id, ...names];
              },
              radius: side / 8,
              index: index,
              onArrived: () => arrived.add(id),
              child: RawImage(image: picture),
            ),
          ),
        );
    return MaterialApp(
      builder: (_, child) => MaterialMotionScope(tier: tier, child: child!),
      home: MediaQuery(
        data: MediaQueryData(
          size: const Size(400, 600),
          disableAnimations: reduceMotion,
        ),
        child: CoverRestack(
          key: pile,
          child: Align(
            alignment: Alignment.topLeft,
            child: ValueListenableBuilder(
              valueListenable: albums,
              builder: (context, albums, _) => Wrap(
                children: albums
                    ? [
                        cover('album-a', 180, const [], 0),
                        cover('album-b', 180, const [], 1),
                      ]
                    : [
                        cover('song-1', 90, const ['album-a'], 0),
                        cover('song-2', 90, const ['album-b'], 1),
                        cover('song-3', 90, const ['album-a'], 2),
                      ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  bool away(WidgetTester tester, String id) => tester
      .renderObject<RenderRestackCover>(
        find.descendant(
          of: find.byKey(ValueKey(id)),
          matching: find.byType(RestackCover),
        ),
      )
      .away;

  Future<void> frames(WidgetTester tester, int count) async {
    for (var i = 0; i < count; i++) {
      await tester.pump(const Duration(milliseconds: 16));
    }
  }

  testWidgets('covers leave their places free until they arrive', (
    tester,
  ) async {
    await tester.pumpWidget(pages());
    pile.currentState!.run(() => albums.value = true);
    await frames(tester, 1);
    expect(albums.value, isFalse, reason: 'the words fade out first');
    for (var i = 0; i < 30 && !albums.value; i++) {
      await frames(tester, 1);
    }
    expect(albums.value, isTrue);
    await frames(tester, 4);
    expect(pile.currentState!.isRunning, isTrue);
    expect(away(tester, 'album-a'), isTrue);
    expect(away(tester, 'album-b'), isTrue);
    expect(arrived, isEmpty);

    await tester.pumpAndSettle();
    expect(pile.currentState!.isRunning, isFalse);
    expect(away(tester, 'album-a'), isFalse);
    expect(away(tester, 'album-b'), isFalse);
    expect(arrived, ['album-a', 'album-b']);
  });

  testWidgets('a cover can be tapped while it is on its way', (tester) async {
    var taps = 0;
    await tester.pumpWidget(pages(onTap: () => taps++));
    pile.currentState!.run(() => albums.value = true, leave: false);
    await frames(tester, 5);
    expect(pile.currentState!.isRunning, isTrue);
    await tester.tap(find.byKey(const ValueKey('album-a')));
    expect(taps, 1);
    await tester.pumpAndSettle();
  });

  testWidgets('a second change replaces one that is still leaving', (
    tester,
  ) async {
    await tester.pumpWidget(pages());
    final made = <int>[];
    pile.currentState!.run(() => made.add(1));
    await frames(tester, 1);
    pile.currentState!.run(() => made.add(2));
    await tester.pumpAndSettle();
    expect(made, [2]);
    expect(pile.currentState!.isRunning, isFalse);
  });

  testWidgets('reduced motion changes the page at once', (tester) async {
    await tester.pumpWidget(pages(reduceMotion: true));
    pile.currentState!.run(() => albums.value = true);
    expect(albums.value, isTrue);
    expect(pile.currentState!.isRunning, isFalse);
  });

  testWidgets('a restack reads each visible cover once on each page', (
    tester,
  ) async {
    final names = <String>[];
    await tester.pumpWidget(pages(onNames: names.add));
    pile.currentState!.run(() => albums.value = true);
    await tester.pumpAndSettle();
    expect(names, ['song-1', 'song-2', 'song-3', 'album-a', 'album-b']);
    expect(arrived, ['album-a', 'album-b']);
  });

  for (final tier in [MaterialMotionTier.low, MaterialMotionTier.mid]) {
    testWidgets('a ${tier.name} page keeps taps and scroll placement without '
        'collecting covers', (tester) async {
      final names = <String>[];
      var laidOut = 0;
      var taps = 0;
      await tester.pumpWidget(
        pages(tier: tier, onNames: names.add, onTap: () => taps++),
      );
      pile.currentState!.run(
        () => albums.value = true,
        laidOut: () => laidOut++,
      );
      expect(albums.value, isTrue);
      await tester.pump();
      expect(laidOut, 1);
      await tester.tap(find.byKey(const ValueKey('album-a')));
      expect(taps, 1);
      await tester.pumpAndSettle();
      expect(names, isEmpty);
      expect(pile.currentState!.isRunning, isFalse);
    });
  }

  testWidgets('reducing motion during a restack keeps the page and anchor', (
    tester,
  ) async {
    var laidOut = 0;
    await tester.pumpWidget(pages());
    pile.currentState!.run(() => albums.value = true, laidOut: () => laidOut++);
    await frames(tester, 2);
    await tester.pumpWidget(pages(reduceMotion: true));
    await tester.pumpAndSettle();
    expect(albums.value, isTrue);
    expect(laidOut, 1);
    expect(pile.currentState!.isRunning, isFalse);
    expect(away(tester, 'album-a'), isFalse);
  });

  testWidgets('the cover nearest a point is found by its place in the grid', (
    tester,
  ) async {
    await tester.pumpWidget(pages());
    expect(pile.currentState!.nearestIndex(const Offset(130, 40)), 1);
    expect(pile.currentState!.nearestIndex(const Offset(10, 500)), 0);
  });
}
