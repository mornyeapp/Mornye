import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/models/lock_player_look.dart';
import 'package:mornye/models/lock_player_state.dart';
import 'package:mornye/widgets/lock_player/lock_glass.dart';
import 'package:mornye/widgets/lock_player/lock_player_layout.dart';
import 'package:mornye/widgets/lock_player/lock_player_scene.dart';
import 'package:mornye/widgets/lock_player/lock_player_view.dart';

LockPlayerSong _song(String id, Duration length) =>
    LockPlayerSong(id: id, title: 'Song $id', artist: 'Artist', length: length);

final _now = DateTime(2026, 12, 28, 21, 41);
const _lyrics = LockPlayerLyrics('b', [
  LockPlayerLine(10, 'Paper boats on the evening tide', [(10, 0), (12, 6)]),
  LockPlayerLine(40, 'Carry my name to the other side'),
]);

class _Page {
  final asked = <String>[];
  LockPlayerStyle style = LockPlayerStyle.clock;
  LockPlayerLyrics lyrics = _lyrics;
  Duration length = const Duration(seconds: 200);
  bool mornye = true;
  bool calm = false;
  bool leftAlone = false;
  late StateSetter _set;

  Future<void> pump(WidgetTester tester, {Size size = const Size(412, 915)}) {
    tester.view
      ..physicalSize = size
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    return tester.pumpWidget(
      MaterialApp(
        home: StatefulBuilder(
          builder: (context, set) {
            _set = set;
            return LockPlayerView(
              mornye: mornye,
              state: LockPlayerState(
                song: _song('b', length),
                previous: _song('a', length),
                next: _song('c', length),
                playing: true,
                position: const Duration(seconds: 20),
                at: _now.millisecondsSinceEpoch,
                speed: 1,
                canLove: true,
              ),
              style: style,
              lyrics: lyrics,
              calm: calm,
              leftAlone: leftAlone,
              clock: () => _now,
              date: (_) => 'Mon Dec 28',
              onCommand: (command, [value = 0, target]) =>
                  asked.add('${command.name} $value'),
              onUnlock: () => asked.add('unlock'),
              onAside: () => asked.add('aside'),
            );
          },
        ),
      ),
    );
  }

  Future<void> change(WidgetTester tester, VoidCallback how) async {
    _set(how);
    await tester.pump();
    await _wait(tester);
  }
}

/// The bars never rest, so a page never settles; the glass is made elsewhere.
Future<void> _wait(WidgetTester tester, [int milliseconds = 1600]) async {
  for (var i = 0; i < milliseconds; i += 50) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 5)),
    );
    await tester.pump(const Duration(milliseconds: 50));
  }
}

Future<ByteData> _picture(WidgetTester tester, Size size) async {
  final root = tester.binding.renderViews.first.debugLayer! as OffsetLayer;
  final data = await tester.runAsync(() async {
    final image = await root.toImage(Offset.zero & size);
    final data = await image.toByteData();
    image.dispose();
    return data!;
  });
  return data!;
}

void main() {
  group('every part has its place on the card', () {
    const pages = [
      Size(320, 568),
      Size(360, 640),
      Size(412, 915),
      Size(600, 960),
      Size(673, 841),
      Size(800, 1280),
      Size(640, 360),
      Size(915, 412),
      Size(841, 673),
      Size(1280, 800),
      Size(2560, 1080),
    ];
    for (final page in pages) {
      for (final style in LockPlayerStyle.values) {
        for (final text in [1.0, 1.3, 2.0]) {
          test('${page.width.round()}x${page.height.round()} '
              '${style.name} text $text', () {
            const padding = EdgeInsets.only(top: 40, bottom: 24);
            final layout = LockPlayerLayout.mornye(
              page: page,
              style: style,
              padding: padding,
              text: text,
            );
            final whole = Offset.zero & layout.size;
            expect(layout.size.width * layout.scale, closeTo(page.width, .5));
            expect(whole.contains(layout.card.topLeft), isTrue);
            expect(whole.contains(layout.card.bottomRight), isTrue);
            final buttons = {
              'previous': layout.previous,
              'play': layout.play,
              'next': layout.next,
              'lyrics': layout.lyrics,
              'favorite': layout.favorite,
            };
            for (final MapEntry(key: name, value: rect) in buttons.entries) {
              expect(layout.card.contains(rect.center), isTrue, reason: name);
              final touch = LockPlayerScene.touchArea(layout, rect);
              expect(
                touch.shortestSide * layout.scale,
                greaterThanOrEqualTo(47.9),
                reason: name,
              );
              for (final MapEntry(:key, :value) in buttons.entries) {
                if (key == name) continue;
                expect(
                  touch.contains(value.center),
                  isFalse,
                  reason: '$name, $key',
                );
              }
            }
            final card = layout.card;
            for (final words in [layout.title, layout.artist]) {
              expect(words.x, greaterThan(card.left));
              expect(words.x + words.width, lessThan(card.right));
              expect(words.y, greaterThan(card.top));
              expect(words.y + words.size, lessThan(layout.lineStart.dy));
            }
            expect(layout.lineStart.dx, greaterThan(card.left));
            expect(layout.lineEnd.dx, lessThan(card.right));
            expect(layout.lineStart.dy, lessThan(layout.play.center.dy));
            if (style == LockPlayerStyle.lyrics) {
              expect(layout.lines.height, greaterThan(layout.lineSize * 2));
              expect(layout.lines.overlaps(card), isFalse);
            }
            if (style == LockPlayerStyle.cover) {
              expect(whole.contains(layout.cover.topLeft), isTrue);
              expect(layout.cover.overlaps(card), isFalse);
            }
          });
        }
      }
    }
  });

  test('the glass of the clock covers its digits and nothing else', () {
    const text = '10:28';
    const size = 60.0;
    final (:room, :pixel) = lockClockRoom(text, size);
    final wide = (room.width / pixel).ceil();
    final tall = (room.height / pixel).ceil();
    final tone = lockToneOf(.3, .3, .8);
    final behind = Uint8List(wide * tall * 4);
    for (var i = 0; i < behind.length; i += 4) {
      behind.setAll(i, [70, 70, 200, 255]);
    }
    final glass = drawLockClock((
      text: text,
      size: size,
      sharpness: 1.0,
      behind: behind,
      width: wide,
      hue: tone.hue,
      strength: tone.strength,
    ));
    int seen(double x, double y) {
      final at =
          (y * glass.height).floor() * glass.width + (x * glass.width).floor();
      return glass.pixels[at * 4 + 3];
    }

    expect(glass.pixels, hasLength(glass.width * glass.height * 4));
    expect(seen(.01, .01), 0);
    expect(seen(.99, .99), 0);
    expect(
      [for (var i = 0; i < 100; i++) seen(i / 100, .5)].any((a) => a > 200),
      isTrue,
    );
  });

  testWidgets('the buttons ask the player', (tester) async {
    final page = _Page();
    await page.pump(tester);
    await _wait(tester);
    await tester.tapAt(tester.getCenter(find.bySemanticsLabel('Pause')));
    await _wait(tester);
    expect(find.bySemanticsLabel('Play'), findsOneWidget);
    await tester.tapAt(tester.getCenter(find.bySemanticsLabel('Favorite')));
    await tester.tapAt(tester.getCenter(find.bySemanticsLabel('Next')));
    await _wait(tester);
    expect(page.asked, ['toggle 0', 'favorite 0', 'skip 1']);
    expect(find.bySemanticsLabel('Song c, Artist'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a finger on the line seeks, in a long song too', (tester) async {
    for (final minutes in [4, 90]) {
      final page = _Page()..length = Duration(minutes: minutes);
      await page.pump(tester);
      await _wait(tester);
      final line = tester.getRect(find.bySemanticsLabel('Position'));
      await tester.tapAt(line.center);
      await _wait(tester);
      final value = int.parse(page.asked.single.split(' ').last);
      expect(value / 60000, closeTo(minutes / 2, minutes * .03));
      await tester.pumpWidget(const SizedBox());
    }
  });

  testWidgets('up unlocks and down steps aside', (tester) async {
    final page = _Page()..style = LockPlayerStyle.cover;
    await page.pump(tester);
    await _wait(tester);
    for (final way in [-320.0, 320.0]) {
      await tester.timedDragFrom(
        const Offset(200, 460),
        Offset(0, way),
        const Duration(milliseconds: 300),
      );
      await _wait(tester);
      tester.state<LockPlayerViewState>(find.byType(LockPlayerView)).settle();
      await _wait(tester);
    }
    expect(page.asked, ['unlock', 'aside']);
  });

  testWidgets('the style can change while the page is up', (tester) async {
    final page = _Page()..calm = true;
    await page.pump(tester);
    await _wait(tester);
    for (final style in LockPlayerStyle.values) {
      for (final mornye in [false, true]) {
        await page.change(tester, () {
          page
            ..style = style
            ..mornye = mornye;
        });
        expect(find.bySemanticsLabel('Song b, Artist'), findsOneWidget);
      }
    }
    expect(tester.takeException(), isNull);
  });

  testWidgets('a computer nobody uses has no buttons', (tester) async {
    final page = _Page()..leftAlone = true;
    for (final style in LockPlayerStyle.values) {
      page.style = style;
      await page.pump(tester, size: const Size(1920, 1080));
      await _wait(tester);
      expect(find.bySemanticsLabel('Pause'), findsNothing);
      expect(find.bySemanticsLabel('Next'), findsNothing);
    }
    expect(tester.takeException(), isNull);
  });

  testWidgets('the clock is there without its glass, and with it', (
    tester,
  ) async {
    const size = Size(412, 915);
    final page = _Page();
    await page.pump(tester, size: size);
    // The glass never comes: the digits show plain after a moment.
    for (var i = 0; i < 40; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    final layout = LockPlayerLayout.mornye(
      page: size,
      style: LockPlayerStyle.clock,
    );
    final place = layout.digits.first;
    Future<int> bright() async {
      final pixels = await _picture(tester, size);
      var most = 0;
      final y = ((place.y - place.size * .32) * layout.scale).round();
      for (var x = 60; x < 350; x++) {
        most = most < pixels.getUint8((y * 412 + x) * 4 + 1)
            ? pixels.getUint8((y * 412 + x) * 4 + 1)
            : most;
      }
      return most;
    }

    expect(await bright(), greaterThan(200));
    await _wait(tester);
    // On the quiet page the glass is a grey of its own.
    expect(await bright(), inInclusiveRange(90, 250));
    expect(tester.takeException(), isNull);
  });

  testWidgets('the clock is white until a slow cover is there', (tester) async {
    const page = Size(412, 915);
    final scene = LockPlayerScene.mornye(reduced: true)..pixelRatio = 1;
    addTearDown(scene.dispose);
    final layout = scene.layoutOf(
      page: page,
      style: LockPlayerStyle.clock,
      padding: EdgeInsets.zero,
      text: 1,
      leftAlone: false,
    );
    scene
      ..setState(
        LockPlayerState(
          song: const LockPlayerSong(
            id: 'b',
            title: 'Song b',
            artist: 'Artist',
            cover: 'b.jpg',
          ),
          playing: true,
        ),
      )
      ..setTime('21', '41', 'Mon Dec 28')
      ..setLayout(layout, jump: true)
      ..setCovers(const {})
      ..wake();
    Future<int> brightest() async {
      for (var i = 0; i < 30; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 10)),
        );
        await tester.pump(const Duration(milliseconds: 50));
        scene.step(.05, 20 + i * .05);
      }
      final recorder = ui.PictureRecorder();
      scene.paintDigits(Canvas(recorder));
      final data = await tester.runAsync(() async {
        final image = await recorder.endRecording().toImage(412, 915);
        final data = await image.toByteData();
        image.dispose();
        return data!.buffer.asUint8List();
      });
      return data!.reduce(math.max);
    }

    final white = await brightest();
    expect(white, inInclusiveRange(220, 228));
    // The file holds no picture: now the glass is made for the grey page.
    scene.setCovers(const {'b.jpg': null});
    expect(await brightest(), isNot(white));
  });

  test('white words can be read over a cover of any colour', () {
    double light(double x) =>
        x <= .04045 ? x / 12.92 : math.pow((x + .055) / 1.055, 2.4).toDouble();
    for (final (red, green, blue) in [
      (1.0, 1.0, 1.0),
      (1.0, .9, .2),
      (.2, .9, .9),
      (.5, .5, .5),
      (.02, .02, .02),
    ]) {
      final tone = lockToneOf(red, green, blue);
      for (final sharp in [0.0, 1.0]) {
        // The shade multiplies what lies under it.
        for (final (i, shade) in lockShade(tone, sharp).indexed) {
          // The cover itself has no words in its upper middle.
          final least = i == 1 && sharp == 1 ? 2.1 : 3.2;
          final seen =
              .2126 * light(shade.r * red) +
              .7152 * light(shade.g * green) +
              .0722 * light(shade.b * blue);
          expect(
            1.05 / (seen + .05),
            greaterThan(least),
            reason: '$red $green $blue, $sharp',
          );
        }
      }
    }
  });
}
