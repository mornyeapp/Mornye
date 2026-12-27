import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/screens/settings/places/pictures/lyrics_pictures.dart';
import 'package:mornye/screens/settings/places/pictures/picture_canvas.dart';
import 'package:mornye/screens/settings/places/pictures/picture_facts.dart';

typedef _Mark = ({String word, Offset at, double size, double ink});

class _Preview extends PictureCanvas {
  _Preview() {
    onGround = const Color(0xff000000);
    canvas = Canvas(_recorder);
  }

  final _recorder = ui.PictureRecorder();
  final marks = <_Mark>[];
  double card = 0;
  late final _lyrics = LyricsPictures(this);

  @override
  double widthOf(String text, double size, int weight) =>
      text.split(' ').fold(0.0, (width, word) => width + word.length * .49) *
          size +
      (text.split(' ').length - 1) * .24 * size;

  @override
  double text(
    String text,
    double x,
    double y,
    double size,
    int weight,
    Color color, {
    bool centered = false,
    double maxWidth = double.infinity,
  }) {
    marks.add((word: text, at: Offset(x, y), size: size, ink: color.a));
    return widthOf(text, size, weight);
  }

  @override
  void faded(double alpha, VoidCallback draw) => card = alpha;

  List<_Mark> read(Size size, {double open = 1, Size? tile, Size? head}) {
    marks.clear();
    card = 0;
    _lyrics.reading(Offset.zero & size, open, tile: tile, head: head);
    return marks.toList();
  }

  @override
  void dispose() {
    _recorder.endRecording().dispose();
    super.dispose();
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('wrapped words below the picture do not need a paragraph', () {
    final preview = _Preview()..facts = const PictureFacts(lyricsScale: 1.4);
    addTearDown(preview.dispose);
    const tile = Size(140, 106);
    const head = Size(288, 226);
    for (var i = 0; i <= 20; i++) {
      final t = i / 20;
      final size = Size.lerp(tile, head, t)!;
      final words = preview.read(size, open: t, tile: tile, head: head);
      expect(words, isNotEmpty);
      for (final word in words) {
        expect(
          word.at.dy,
          lessThanOrEqualTo(size.height + word.size * 1.5 + 1),
        );
      }
    }
  });

  test('the words grow continuously across a whole font size', () {
    final preview = _Preview();
    addTearDown(preview.dispose);
    final before = preview.read(const Size(380, 209.99));
    final after = preview.read(const Size(380, 210.01));
    expect(before, isNotEmpty);
    expect(after.first.size - before.first.size, closeTo(.003, .0001));
    for (final (i, mark) in before.indexed) {
      expect(after[i].word, mark.word);
      expect((after[i].at - mark.at).distance, lessThan(.1));
    }
  });

  test('the text size slider rewraps the lit line with no visible jumps', () {
    final preview = _Preview()..facts = const PictureFacts(lyricsScale: .8);
    addTearDown(preview.dispose);
    const head = Size(360, 226);
    const words = {'Leave', 'light', 'where', 'river', 'ends', 'I'};
    var previous = preview.read(head);
    var jump = 0.0;
    for (final size in [1.4, .8]) {
      preview.facts = PictureFacts(lyricsScale: size);
      for (var tick = 0; tick < 150; tick++) {
        preview.step(1 / 120, 0);
        final marks = preview.read(head);
        for (final mark in marks) {
          if (!words.contains(mark.word) || mark.ink < .15) continue;
          for (final old in previous) {
            if (old.word != mark.word || old.ink < .15) continue;
            final distance = (old.at - mark.at).distance;
            if (distance > jump) jump = distance;
          }
        }
        previous = marks;
      }
      final settled = _Preview()..facts = preview.facts;
      addTearDown(settled.dispose);
      expect(previous, settled.read(head));
    }
    expect(jump, lessThan(15));
  });

  test('reversing the size slider keeps the words already in view', () {
    final preview = _Preview()..facts = const PictureFacts(lyricsScale: .8);
    addTearDown(preview.dispose);
    const head = Size(360, 226);
    final start = preview.read(head);
    preview.facts = const PictureFacts(lyricsScale: 1.4);
    preview.read(head);
    for (var tick = 0; tick < 10; tick++) {
      preview.step(1 / 120, 0);
      preview.read(head);
    }
    final moving = preview.read(head);
    expect(moving, isNot(start));
    preview.facts = const PictureFacts(lyricsScale: .8);
    expect(preview.read(head), moving);
    preview.step(1.5, 0);
    expect(preview.read(head), start);
  });

  for (final scale in [.8, 1.0, 1.4]) {
    test('a visible word stays in place through a rewrap at scale $scale', () {
      final preview = _Preview()..facts = PictureFacts(lyricsScale: scale);
      addTearDown(preview.dispose);
      for (final phone in [320, 360, 392, 430]) {
        final tile = Size((phone - 40) / 2, 106);
        final header = Size(phone - 32, 226);
        List<_Mark> frame(int tick) {
          final open = tick / 500;
          return preview.read(
            Size.lerp(tile, header, open)!,
            open: open,
            tile: tile,
            head: header,
          );
        }

        final start = frame(0);
        expect(preview.read(tile, open: 0), start);
        expect(frame(500), preview.read(header));
        final half = frame(250);
        var previous = start;
        for (var i = 1; i <= 1000; i++) {
          final tick = i > 500 ? 1000 - i : i;
          final current = frame(tick);
          if (tick == 250) expect(current, half);
          for (final mark in current) {
            if (mark.ink < .2 || mark.at.dy > 100 + 120 * tick / 500) {
              continue;
            }
            if (!previous.any(
              (old) =>
                  old.word == mark.word &&
                  (old.at - mark.at).distance < 4 &&
                  (old.ink - mark.ink).abs() < .15,
            )) {
              fail('A word jumped at width $phone, step $i');
            }
          }
          previous = current;
        }
        expect(previous, start);
      }
    });
  }

  test('reflow keeps adjacent words clear of one another', () {
    final preview = _Preview();
    addTearDown(preview.dispose);
    const tile = Size(160, 106);
    const head = Size(328, 226);
    for (var tick = 0; tick <= 100; tick++) {
      final t = tick / 100;
      final marks = preview.read(
        Size.lerp(tile, head, t)!,
        open: t,
        tile: tile,
        head: head,
      );
      final boxes = <Rect>[];
      for (final mark in marks) {
        if (mark.ink < .04) continue;
        final box =
            mark.at &
            Size(preview.widthOf(mark.word, mark.size, 700), mark.size * .9);
        if (boxes.any(box.overlaps)) fail('Words overlap at $t');
        boxes.add(box);
      }
    }
  });

  test('the preview card fades in as the growing tile makes room', () {
    final preview = _Preview()..facts = const PictureFacts(lyricLine: true);
    addTearDown(preview.dispose);
    preview.read(const Size(360, 128));
    expect(preview.card, 0);
    preview.read(const Size(360, 169.99));
    final before = preview.card;
    preview.read(const Size(360, 170.01));
    expect(preview.card, closeTo(before, .01));
    preview.read(const Size(360, 226));
    expect(preview.card, 1);
  });

  test('the last line starts fading with its first movement', () {
    final preview = _Preview();
    addTearDown(preview.dispose);
    const header = Size(360, 226);
    preview.step(2.499, 1);
    final before = preview.read(header);
    preview.step(.002, 1);
    final after = preview.read(header);
    expect(before.first.ink, 1);
    expect(after.first.word, before.first.word);
    expect(after.first.at, before.first.at);
    expect(after.first.ink, closeTo(before.first.ink, .01));
    preview.step(.06, 1);
    final moving = preview.read(header);
    expect(moving.first.at.dy, lessThan(after.first.at.dy));
    expect(moving.first.ink, lessThan(after.first.ink));
  });
}
