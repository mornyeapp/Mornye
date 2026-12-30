import 'dart:ui' show Tristate;

import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/models/lock_player_look.dart';
import 'package:mornye/models/lock_player_state.dart';
import 'package:mornye/widgets/lock_player/lock_player_layout.dart';
import 'package:mornye/widgets/lock_player/lock_player_scene.dart';
import 'package:mornye/widgets/lock_player/lock_player_view.dart';

LockPlayerSong _song(String id) => LockPlayerSong(
  id: id,
  title: 'Song $id',
  artist: 'Artist',
  length: const Duration(seconds: 200),
);

LockPlayerState _playing(
  String id, {
  String? before,
  String? after,
  List<String> later = const [],
}) => LockPlayerState(
  song: _song(id),
  previous: before == null ? null : _song(before),
  next: after == null ? null : _song(after),
  later: later.map(_song).toList(),
  index: before == null ? 0 : 1,
  playing: true,
  position: const Duration(seconds: 20),
  at: _now.millisecondsSinceEpoch,
  speed: 1,
  canLove: true,
);

final _now = DateTime(2026, 12, 28, 8, 26);
const _lyrics = LockPlayerLyrics('b', [
  LockPlayerLine(10, 'Paper boats on the evening tide'),
  LockPlayerLine(40, 'Carry my name to the other side'),
]);

class _Page {
  final asked = <String>[];
  final targets = <(int, String?)>[];
  LockPlayerState state = _playing('b', before: 'a', after: 'c');
  LockPlayerStyle style = LockPlayerStyle.clock;
  LockPlayerLyrics lyrics = _lyrics;
  bool swipeSkips = true;
  bool awake = true;
  bool mornye = false;
  bool reduced = false;
  int clocks = 0;
  late StateSetter _set;

  Future<void> pump(WidgetTester tester, {Size size = const Size(400, 860)}) {
    tester.view
      ..physicalSize = size
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    return tester.pumpWidget(
      MaterialApp(
        home: StatefulBuilder(
          builder: (context, set) {
            _set = set;
            return MediaQuery(
              data: MediaQuery.of(context).copyWith(reduceMotion: reduced),
              child: LockPlayerView(
                state: state,
                style: style,
                lyrics: lyrics,
                awake: awake,
                mornye: mornye,
                swipeSkips: swipeSkips,
                clock: () {
                  clocks++;
                  return _now;
                },
                onCommand: (command, [value = 0, target]) {
                  asked.add('${command.name} $value');
                  if (target != null) {
                    targets.add((target.index, target.song?.id));
                  }
                },
                onUnlock: () => asked.add('unlock'),
                onAside: () => asked.add('aside'),
                onCustomize: () => asked.add('customize'),
              ),
            );
          },
        ),
      ),
    );
  }

  Future<void> change(WidgetTester tester, VoidCallback how) async {
    _set(how);
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
  }
}

/// The wave never ends, so a page never settles.
Future<void> _wait(WidgetTester tester, [int milliseconds = 1600]) async {
  for (var i = 0; i < milliseconds; i += 50) {
    await tester.pump(const Duration(milliseconds: 50));
  }
}

void main() {
  group('every part has its place', () {
    const pages = [
      Size(320, 568),
      Size(360, 640),
      Size(412, 915),
      Size(600, 960),
      Size(673, 841),
      Size(800, 1280),
      Size(841, 673),
      Size(960, 600),
      Size(1280, 800),
      Size(2560, 1080),
    ];
    for (final page in pages) {
      for (final style in LockPlayerStyle.values) {
        for (final text in [1.0, 1.3, 2.0]) {
          test('${page.width.round()}x${page.height.round()} '
              '${style.name} text $text', () {
            const padding = EdgeInsets.only(top: 40, bottom: 24);
            final layout = LockPlayerLayout.of(
              page: page,
              style: style,
              padding: padding,
              text: text,
            );
            final whole = Offset.zero & layout.size;
            expect(layout.size.width * layout.scale, closeTo(page.width, .5));
            expect(layout.size.height * layout.scale, closeTo(page.height, .5));
            final buttons = {
              'previous': layout.previous,
              'play': layout.play,
              'next': layout.next,
              'lyrics': layout.lyrics,
              'favorite': layout.favorite,
            };
            buttons.forEach((name, rect) {
              expect(whole.contains(rect.topLeft), isTrue, reason: name);
              expect(whole.contains(rect.bottomRight), isTrue, reason: name);
              // Large enough for a thumb in the dark.
              final touch = LockPlayerScene.touchArea(layout, rect);
              expect(
                touch.shortestSide * layout.scale,
                greaterThanOrEqualTo(47.9),
                reason: name,
              );
              for (final MapEntry(:key, :value) in buttons.entries) {
                if (key == name) continue;
                expect(value.overlaps(touch), isFalse, reason: '$name, $key');
              }
            });
            expect(layout.title.x, greaterThanOrEqualTo(0));
            expect(
              layout.title.x + layout.title.width,
              lessThanOrEqualTo(layout.size.width + .5),
            );
            expect(layout.lineEnd.dy, lessThanOrEqualTo(layout.size.height));
          });
        }
      }
    }
  });

  test('the cover reaches every digit on its way to the lyrics and back', () {
    for (final page in const [
      Size(412, 915),
      Size(673, 841),
      Size(1280, 800),
    ]) {
      final clock = LockPlayerLayout.of(
        page: page,
        style: LockPlayerStyle.clock,
      );
      final lyrics = LockPlayerLayout.of(
        page: page,
        style: LockPlayerStyle.lyrics,
      );
      for (final (from, to) in [(clock, lyrics), (lyrics, clock)]) {
        for (var t = .1; t < 1; t += .1) {
          // The later digits stay behind.
          final now = LockPlayerLayout.lerp(from, to, t, [
            t,
            t,
            t * .8,
            t * .7,
          ]);
          for (final (:x, :y, :size) in now.digits) {
            final top = Offset(x, y);
            final bottom = Offset(x, y + size * lockDigitHeight - .01);
            expect(now.window.contains(top), isTrue, reason: '$page $t');
            expect(now.window.contains(bottom), isTrue, reason: '$page $t');
          }
        }
      }
      // It arrives where the clock has it.
      final last = LockPlayerLayout.lerp(lyrics, clock, 1, [1, 1, 1, 1]).window;
      expect(last.top, closeTo(clock.window.top, .01));
      expect(last.right, closeTo(clock.window.right, .01));
      expect(last.width, closeTo(clock.window.width, .01));
      expect(last.height, closeTo(clock.window.height, .01));
    }
  });

  testWidgets('the buttons ask the player', (tester) async {
    final page = _Page();
    await page.pump(tester);
    await _wait(tester);
    // The painted page handles the tap beneath the semantics label.
    await tester.tapAt(tester.getCenter(find.bySemanticsLabel('Pause')));
    await _wait(tester);
    // It answers at once, before the player does.
    expect(find.bySemanticsLabel('Play'), findsOneWidget);
    await tester.tapAt(tester.getCenter(find.bySemanticsLabel('Favorite')));
    await _wait(tester);
    expect(find.bySemanticsLabel('Remove from favorites'), findsOneWidget);
    // Twenty seconds in, Previous goes to the start.
    await tester.tapAt(tester.getCenter(find.bySemanticsLabel('Previous')));
    await tester.tapAt(tester.getCenter(find.bySemanticsLabel('Next')));
    await _wait(tester);
    expect(page.asked, ['toggle 0', 'favorite 0', 'seek 0', 'skip 1']);
    expect(find.bySemanticsLabel('Song c, Artist'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('held beside its buttons it asks to be changed', (tester) async {
    final page = _Page();
    await page.pump(tester);
    await _wait(tester);
    Future<TestGesture> hold(Offset at, [Offset moved = Offset.zero]) async {
      final finger = await tester.startGesture(at);
      await tester.pump(const Duration(milliseconds: 100));
      await finger.moveBy(moved);
      await _wait(tester, 700);
      return finger;
    }

    const middle = Offset(200, 420);
    final still = await hold(middle, const Offset(2, 2));
    expect(page.asked, ['customize']);
    // The finger that held it does nothing more.
    await still.moveBy(const Offset(0, -300));
    await still.up();
    await _wait(tester);
    expect(page.asked, ['customize']);

    page.asked.clear();
    for (final (at, moved) in [
      (middle, const Offset(0, -30)),
      (tester.getCenter(find.bySemanticsLabel('Pause')), Offset.zero),
    ]) {
      await (await hold(at, moved)).cancel();
    }
    await _wait(tester);
    expect(page.asked, isEmpty);
  });

  testWidgets('up unlocks, down steps aside, a little does neither', (
    tester,
  ) async {
    final page = _Page();
    await page.pump(tester);
    await _wait(tester);
    const from = Offset(200, 420);
    await tester.timedDragFrom(
      from,
      const Offset(0, -40),
      const Duration(milliseconds: 600),
    );
    await _wait(tester);
    expect(page.asked, isEmpty);
    await tester.timedDragFrom(
      from,
      const Offset(0, -320),
      const Duration(milliseconds: 300),
    );
    await _wait(tester);
    expect(page.asked, ['unlock']);

    // The unlock was given up: the page takes touches again.
    tester.state<LockPlayerViewState>(find.byType(LockPlayerView)).settle();
    await _wait(tester);
    await tester.timedDragFrom(
      from,
      const Offset(0, 320),
      const Duration(milliseconds: 300),
    );
    await _wait(tester);
    expect(page.asked, ['unlock', 'aside']);
  });

  testWidgets('the wide page accepts a tap on the button still in flight', (
    tester,
  ) async {
    final page = _Page()..style = LockPlayerStyle.cover;
    await page.pump(tester, size: const Size(1280, 800));
    await _wait(tester);
    final start = tester.getCenter(find.bySemanticsLabel('Pause'));
    await tester.tapAt(tester.getCenter(find.bySemanticsLabel('Lyrics')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 16));
    expect(
      (tester.getCenter(find.bySemanticsLabel('Pause')) - start).distance,
      greaterThan(60),
    );
    await tester.tapAt(start);
    await _wait(tester);
    expect(find.bySemanticsLabel('Play'), findsOneWidget);
    expect(page.asked, ['toggle 0']);
  });

  test('a turning seek bar takes only taps along the painted line', () {
    const size = Size(1280, 800);
    final now = LockPlayerLayout.lerp(
      LockPlayerLayout.of(page: size, style: LockPlayerStyle.cover),
      LockPlayerLayout.of(page: size, style: LockPlayerStyle.lyrics),
      .5,
      List.filled(4, .5),
    );
    final scene = LockPlayerScene()
      ..setState(_playing('b'))
      ..setLayout(now);
    addTearDown(scene.dispose);
    final along = now.lineEnd - now.lineStart;
    final normal = Offset(along.dy, -along.dx) / along.distance;
    final at = now.lineStart + along * .45;
    expect(scene.targetAt(at), LockTarget.line);
    expect(scene.targetAt(at + normal * 15), LockTarget.line);
    expect(scene.partAt(at + normal * 15), closeTo(.45, .001));
    expect(scene.targetAt(at + normal * 65), isNot(LockTarget.line));
  });

  for (final mornye in [false, true]) {
    final style = mornye ? 'Cupertino' : 'Material';
    testWidgets('the returning page stays under a second pull in $style', (
      tester,
    ) async {
      final page = _Page()..mornye = mornye;
      await page.pump(tester);
      await _wait(tester);
      final view = tester.state<LockPlayerViewState>(
        find.byType(LockPlayerView),
      );
      final scene = view.debugScene;
      const point = Offset(300, 420);
      final first = await tester.startGesture(point);
      await first.moveBy(const Offset(0, -110));
      await first.cancel();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 32));
      final at = scene.shift.value;
      expect(at, lessThan(-.07));
      final next = await tester.startGesture(point);
      await tester.pump(const Duration(milliseconds: 72));
      expect(scene.shift.value, at);
      await next.moveBy(const Offset(0, 24));
      expect(scene.shift.value, closeTo(at + .9 * 24 / 860, .001));
      await next.cancel();
      await _wait(tester);
      expect(scene.shift.value, 0);
      expect(page.asked, isEmpty);
    });

    testWidgets('catching a swipe does not count as a fresh skip in $style', (
      tester,
    ) async {
      final page = _Page()..mornye = mornye;
      await page.pump(tester);
      await _wait(tester);
      final scene = tester
          .state<LockPlayerViewState>(find.byType(LockPlayerView))
          .debugScene;
      const point = Offset(300, 420);
      final first = await tester.startGesture(point);
      await first.moveBy(const Offset(-184, 0));
      await first.cancel();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 32));
      final at = scene.debugSlide;
      expect(at, greaterThan(.3));
      final next = await tester.startGesture(point);
      await tester.pump(const Duration(milliseconds: 72));
      expect(scene.debugSlide, at);
      await next.moveBy(
        const Offset(-12, 0),
        timeStamp: const Duration(milliseconds: 110),
      );
      expect(scene.debugSlide, closeTo(at + 12 / (.9 * 400), .001));
      await next.up(timeStamp: const Duration(milliseconds: 250));
      await _wait(tester);
      expect(scene.debugSlide, 0);
      expect(page.asked, isEmpty);
    });

    testWidgets('catching a long pull cannot dismiss the $style page', (
      tester,
    ) async {
      final page = _Page()..mornye = mornye;
      await page.pump(tester);
      await _wait(tester);
      final scene = tester
          .state<LockPlayerViewState>(find.byType(LockPlayerView))
          .debugScene;
      const point = Offset(300, 420);
      final first = await tester.startGesture(point);
      await first.moveBy(const Offset(0, -244));
      await first.cancel();
      await tester.pump();
      expect(scene.shift.value, lessThan(-.2));
      final next = await tester.startGesture(point);
      await next.moveBy(const Offset(0, -18));
      await next.up(timeStamp: const Duration(milliseconds: 240));
      await _wait(tester);
      expect(page.asked, isEmpty);
      expect(scene.shift.value, 0);
    });

    testWidgets('a tap follows the visible button on a returning $style page', (
      tester,
    ) async {
      final page = _Page()..mornye = mornye;
      await page.pump(tester);
      await _wait(tester);
      final local = tester.getCenter(find.bySemanticsLabel('Pause'));
      final first = await tester.startGesture(const Offset(300, 420));
      await first.moveBy(const Offset(0, -125));
      await first.cancel();
      await tester.pump();
      final painting = find.descendant(
        of: find.byType(LockPlayerView),
        matching: find.byType(CustomPaint),
      );
      final box = tester.renderObject<RenderBox>(painting.first);
      final onPage = box.localToGlobal(local);
      expect((onPage - local).distance, greaterThan(80));
      await tester.tapAt(onPage);
      await _wait(tester);
      expect(find.bySemanticsLabel('Play'), findsOneWidget);
      expect(page.asked, hasLength(1));
    });

    testWidgets('holding a button keeps the committed $style skip moving', (
      tester,
    ) async {
      final page = _Page()..mornye = mornye;
      await page.pump(tester);
      await _wait(tester);
      final scene = tester
          .state<LockPlayerViewState>(find.byType(LockPlayerView))
          .debugScene;
      await tester.tapAt(tester.getCenter(find.bySemanticsLabel('Next')));
      await tester.pump();
      final at = scene.debugSlide.abs();
      expect(at, greaterThan(.6));
      final next = await tester.startGesture(
        tester.getCenter(find.bySemanticsLabel('Pause')),
      );
      await tester.pump(const Duration(milliseconds: 50));
      expect(scene.debugSlide.abs(), lessThan(at));
      await next.cancel();
      await _wait(tester);
      expect(page.asked, ['skip 1']);
      expect(scene.debugSlide, 0);
    });

    testWidgets('reducing motion completes an active return in $style', (
      tester,
    ) async {
      final page = _Page()..mornye = mornye;
      await page.pump(tester);
      await _wait(tester);
      final view = tester.state<LockPlayerViewState>(
        find.byType(LockPlayerView),
      );
      final scene = view.debugScene;
      final drag = await tester.startGesture(const Offset(300, 420));
      await drag.moveBy(const Offset(0, -125));
      await drag.cancel();
      await tester.pump();
      page._set(() => page.reduced = true);
      await tester.pump(const Duration(milliseconds: 8));
      expect(scene.reduced, isTrue);
      expect(scene.shift.value, 0);
      expect(scene.moves, isFalse);
      final other = await tester.startGesture(const Offset(300, 420));
      await other.moveBy(const Offset(0, 75));
      expect(scene.shift.value, greaterThan(.05));
      await other.up(timeStamp: const Duration(milliseconds: 210));
      await tester.pump();
      expect(scene.shift.value, 0);
      expect(scene.moves, isFalse);
      expect(page.asked, isEmpty);
    });

    testWidgets('reducing motion settles lyrics during a $style seek', (
      tester,
    ) async {
      final page = _Page()
        ..mornye = mornye
        ..style = LockPlayerStyle.lyrics;
      await page.pump(tester);
      await _wait(tester);
      final scene = tester
          .state<LockPlayerViewState>(find.byType(LockPlayerView))
          .debugScene;
      page._set(
        () => page.state = page.state.changed(
          at: _now.millisecondsSinceEpoch,
          position: const Duration(seconds: 50),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 30));
      expect(scene.moves, isTrue);
      page._set(() => page.reduced = true);
      await tester.pump();
      expect(scene.moves, isFalse);
      expect(scene.debugLyricOffsets[1], 0);
    });

    testWidgets('a paused seek in $style repaints only the changing layers', (
      tester,
    ) async {
      final page = _Page()
        ..mornye = mornye
        ..style = LockPlayerStyle.lyrics
        ..state = _playing(
          'b',
        ).changed(at: _now.millisecondsSinceEpoch, playing: false);
      await page.pump(tester);
      await _wait(tester, 4500);
      final view = tester.state<LockPlayerViewState>(
        find.byType(LockPlayerView),
      );
      final scene = view.debugScene;
      final layers = [...scene.under, ...scene.over];
      final marks = <LockLayer>[];
      for (final (layer, _) in layers) {
        layer.addListener(() => marks.add(layer));
      }
      final painting = find.descendant(
        of: find.byType(LockPlayerView),
        matching: find.byType(CustomPaint),
      );
      List<CustomPainter> painters() => [
        for (final paint in tester.widgetList<CustomPaint>(painting))
          ?paint.painter,
      ];
      final before = painters();
      page._set(
        () => page.state = page.state.changed(
          at: _now.millisecondsSinceEpoch,
          position: const Duration(seconds: 50),
        ),
      );
      await tester.pump();
      expect(marks, unorderedEquals([scene.line, scene.lyrics]));
      final after = painters();
      expect(after, hasLength(layers.length));
      for (final (i, painter) in after.indexed) {
        expect(painter, same(before[i]));
        expect(painter.shouldRepaint(before[i]), isFalse);
      }
      marks.clear();
      page._set(() => page.state = _playing('c', before: 'b'));
      await tester.pump();
      expect(marks, containsAll([scene.cover, scene.words, scene.buttons]));
    });

    testWidgets('the initial lyrics in $style start at the current line', (
      tester,
    ) async {
      final page = _Page()
        ..mornye = mornye
        ..style = LockPlayerStyle.lyrics
        ..state = _playing('b').changed(
          at: _now.millisecondsSinceEpoch,
          position: const Duration(seconds: 50),
          playing: false,
        );
      await page.pump(tester);
      final view = tester.state<LockPlayerViewState>(
        find.byType(LockPlayerView),
      );
      expect(view.debugScene.debugLyricOffsets[1], 0);
    });

    testWidgets(
      'lyrics arriving behind a paused cover in $style only affect its button',
      (tester) async {
        final page = _Page()
          ..mornye = mornye
          ..style = LockPlayerStyle.cover
          ..lyrics = LockPlayerLyrics.none
          ..state = _playing(
            'b',
          ).changed(at: _now.millisecondsSinceEpoch, playing: false);
        await page.pump(tester);
        await _wait(tester, 4500);
        final scene = tester
            .state<LockPlayerViewState>(find.byType(LockPlayerView))
            .debugScene;
        final marks = <LockLayer>[];
        for (final (layer, _) in [...scene.under, ...scene.over]) {
          layer.addListener(() => marks.add(layer));
        }
        page._set(() => page.lyrics = _lyrics);
        await tester.pump();
        expect(marks, [scene.buttons]);
        expect(scene.debugLyricOffsets, isEmpty);
        expect(find.bySemanticsLabel('Lyrics'), findsOneWidget);
      },
    );

    testWidgets('an external paused seek moves the lyrics in $style', (
      tester,
    ) async {
      final page = _Page()
        ..mornye = mornye
        ..style = LockPlayerStyle.lyrics
        ..state = _playing(
          'b',
        ).changed(at: _now.millisecondsSinceEpoch, playing: false);
      await page.pump(tester);
      await _wait(tester, 4500);
      final view = tester.state<LockPlayerViewState>(
        find.byType(LockPlayerView),
      );
      expect(view.debugScene.debugLyricOffsets[0], 0);
      page._set(
        () => page.state = page.state.changed(
          at: _now.millisecondsSinceEpoch,
          position: const Duration(seconds: 50),
        ),
      );
      await tester.pump();
      await _wait(tester, 2400);
      expect(view.debugScene.debugLyricOffsets[1], 0);
      expect(page.asked, isEmpty);
    });

    testWidgets('two quick skips keep the next title visible in $style', (
      tester,
    ) async {
      final page = _Page()
        ..mornye = mornye
        ..state = _playing('b', before: 'a', after: 'c', later: ['d']);
      await page.pump(tester);
      await _wait(tester);
      for (final title in ['c', 'd']) {
        await tester.tapAt(tester.getCenter(find.bySemanticsLabel('Next')));
        await tester.pump(const Duration(milliseconds: 24));
        expect(find.bySemanticsLabel('Song $title, Artist'), findsOneWidget);
      }
      expect(page.asked, ['skip 1', 'skip 1']);
      expect(page.targets, [(2, 'c'), (3, 'd')]);
      await page.change(
        tester,
        () => page.state = _playing('c', before: 'b', after: 'd'),
      );
      expect(find.bySemanticsLabel('Song d, Artist'), findsOneWidget);
      await page.change(tester, () => page.state = _playing('d', before: 'c'));
      await _wait(tester);
      expect(find.bySemanticsLabel('Song d, Artist'), findsOneWidget);
    });

    testWidgets('a cancelled swipe leaves the next song in place in $style', (
      tester,
    ) async {
      final page = _Page()..mornye = mornye;
      await page.pump(tester);
      await _wait(tester);
      final drag = await tester.startGesture(const Offset(300, 420));
      await drag.moveBy(const Offset(-205, 0));
      await tester.pump();
      await drag.cancel();
      await _wait(tester);
      expect(page.asked, isEmpty);
      await tester.tapAt(tester.getCenter(find.bySemanticsLabel('Next')));
      await _wait(tester);
      expect(page.asked, ['skip 1']);
      expect(find.bySemanticsLabel('Song c, Artist'), findsOneWidget);
    });

    testWidgets('the clock sleeps through new songs in $style', (tester) async {
      final page = _Page()..mornye = mornye;
      await page.pump(tester);
      await _wait(tester);
      await page.change(tester, () => page.awake = false);
      page._set(() => page.state = _playing('c', before: 'b'));
      await tester.pump();
      page.clocks = 0;
      await _wait(tester);
      await tester.pump(const Duration(minutes: 1));
      expect(page.clocks, 0);
      await page.change(tester, () => page.awake = true);
      await _wait(tester);
      expect(find.bySemanticsLabel('Song c, Artist'), findsOneWidget);
      expect(page.clocks, greaterThan(0));
    });
  }

  testWidgets('a swipe goes to the next song and stays there', (tester) async {
    final page = _Page();
    await page.pump(tester);
    await _wait(tester);
    await tester.timedDragFrom(
      const Offset(300, 420),
      const Offset(-220, 0),
      const Duration(milliseconds: 250),
    );
    await _wait(tester, 400);
    expect(page.asked, ['skip 1']);
    // The player still tells of the song before.
    await page.change(
      tester,
      () => page.state = _playing('b', before: 'a', after: 'c'),
    );
    expect(find.bySemanticsLabel('Song c, Artist'), findsOneWidget);
    await page.change(tester, () => page.state = _playing('c', before: 'b'));
    expect(find.bySemanticsLabel('Song c, Artist'), findsOneWidget);
  });

  testWidgets('a player that never follows gets its song back', (tester) async {
    final page = _Page();
    await page.pump(tester);
    await _wait(tester);
    await tester.tapAt(tester.getCenter(find.bySemanticsLabel('Next')));
    await _wait(tester, 1000);
    expect(find.bySemanticsLabel('Song c, Artist'), findsOneWidget);
    await _wait(tester, 4000);
    expect(find.bySemanticsLabel('Song b, Artist'), findsOneWidget);
  });

  testWidgets('without the swipe a song stays', (tester) async {
    final page = _Page()..swipeSkips = false;
    await page.pump(tester);
    await _wait(tester);
    await tester.timedDragFrom(
      const Offset(300, 420),
      const Offset(-220, 0),
      const Duration(milliseconds: 250),
    );
    await _wait(tester);
    expect(page.asked, isEmpty);
  });

  testWidgets('a finger on the line seeks', (tester) async {
    final page = _Page();
    await page.pump(tester);
    await _wait(tester);
    final line = tester.getRect(find.bySemanticsLabel('Position'));
    await tester.tapAt(line.center);
    await _wait(tester);
    final value = int.parse(page.asked.single.split(' ').last);
    expect(value / 1000, closeTo(100, 4));
  });

  for (final style in [LockPlayerStyle.cover, LockPlayerStyle.clock]) {
    testWidgets(
      'lyrics on their way leave the ${style.name} behind them whole',
      (tester) async {
        const size = Size(400, 860);
        final page = _Page()..style = style;
        await page.pump(tester, size: size);
        await _wait(tester);
        final layout = LockPlayerLayout.of(
          page: size,
          style: LockPlayerStyle.lyrics,
        );
        final top = (layout.lines.top * layout.scale).round();
        // The backdrop is one colour there, and no line of the song reaches it.
        Future<void> expectWhole() async {
          final root =
              tester.binding.renderViews.first.debugLayer! as OffsetLayer;
          final pixels = await tester.runAsync(() async {
            final image = await root.toImage(Offset.zero & size);
            final data = await image.toByteData();
            image.dispose();
            return data!;
          });
          int at(int y) => pixels!.getUint32((y * size.width.toInt() + 60) * 4);
          expect(at(top + 2), at(top - 3));
        }

        final button = find.bySemanticsLabel('Lyrics');
        void expectLyrics(Tristate toggled) => expect(
          tester.getSemantics(button).flagsCollection.isToggled,
          toggled,
        );

        // The scene handles touches under the semantics overlay.
        expectLyrics(Tristate.isFalse);
        await tester.tapAt(tester.getCenter(button));
        await tester.pump(const Duration(milliseconds: 16));
        await tester.pump(const Duration(milliseconds: 34));
        expectLyrics(Tristate.isTrue);
        await expectWhole();
        await _wait(tester);
        await tester.tapAt(tester.getCenter(button));
        await _wait(tester, 250);
        expectLyrics(Tristate.isFalse);
        await expectWhole();
      },
    );
  }

  testWidgets('a screen reader finds the buttons where the look has them', (
    tester,
  ) async {
    const size = Size(1280, 800);
    final page = _Page()..style = LockPlayerStyle.cover;
    await page.pump(tester, size: size);
    await _wait(tester);
    final button = find.bySemanticsLabel('Lyrics');
    void expectAt(LockPlayerStyle style) => expect(
      tester.getCenter(button),
      LockPlayerLayout.of(page: size, style: style).lyrics.center,
    );
    expectAt(LockPlayerStyle.cover);
    await tester.tapAt(tester.getCenter(button));
    await _wait(tester);
    expectAt(LockPlayerStyle.lyrics);
    expect(
      tester.getSemantics(button).flagsCollection.isToggled,
      Tristate.isTrue,
    );
    await tester.tapAt(tester.getCenter(button));
    await _wait(tester);
    expectAt(LockPlayerStyle.cover);
  });

  testWidgets('a song without lyrics keeps the time in the lyrics look', (
    tester,
  ) async {
    final page = _Page()
      ..style = LockPlayerStyle.lyrics
      ..lyrics = const LockPlayerLyrics('b', []);
    await page.pump(tester);
    await _wait(tester);
    SemanticsNode button() =>
        tester.getSemantics(find.bySemanticsLabel('Lyrics'));
    expect(button().flagsCollection.isEnabled, Tristate.isFalse);
    await page.change(tester, () => page.lyrics = _lyrics);
    expect(button().flagsCollection.isEnabled, Tristate.isTrue);
    expect(button().flagsCollection.isToggled, Tristate.isTrue);
    expect(tester.takeException(), isNull);
  });
}
