import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/screens/onboarding/onboarding_shapes.dart';
import 'package:mornye/screens/settings/places/pictures/picture_canvas.dart';
import 'package:mornye/screens/settings/places/pictures/picture_facts.dart';
import 'package:mornye/screens/settings/places/pictures/playback_pictures.dart';

typedef _Bar = ({double left, double height, Color ink});

// Keep the beat fixed so only resizing the preview moves the bars.
class _Preview extends PictureCanvas {
  _Preview() {
    canvas = TestRecordingCanvas();
    onGround = Colors.black;
    addTearDown(dispose);
  }

  late final _pictures = PlaybackPictures(this);
  final _bars = <_Bar>[];
  final covers = <double>[];

  @override
  void box(
    double x,
    double y,
    double width,
    double height,
    double corner,
    Color color,
  ) {
    _bars.add((left: x, height: height, ink: fillPaint(color).color));
  }

  @override
  void cover(
    int index,
    double x,
    double y,
    double half, {
    double corner = 0,
    double round = 0,
    SoftOutline outline = SoftShape.cookie9,
    double turn = 0,
    CoverBite? bite,
  }) {
    covers.add(fillPaint(onGround).color.a);
  }

  List<_Bar> sound(double open) {
    _bars.clear();
    const tile = Size(186, 86);
    const head = Size(380, 226);
    _pictures.sound(
      Offset.zero & Size.lerp(tile, head, open)!,
      open,
      tile: tile,
      head: head,
    );
    return List.of(_bars);
  }

  List<_Bar> playback(double width, {double? height}) {
    _bars.clear();
    covers.clear();
    final open = (width - 205.2) / 174.8;
    _pictures.upNext(
      Rect.fromLTWH(0, 0, width, height ?? 126 + 100 * open),
      open,
      tile: const Size(205.2, 126),
      head: const Size(380, 226),
    );
    return List.of(_bars);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('Playback covers fade as the header grows and shrinks past 150 dp', () {
    final preview = _Preview();
    double opacity(double height) {
      preview.playback(380, height: height);
      return preview.covers.firstOrNull ?? 0;
    }

    expect(opacity(128), 0);
    final before = opacity(149.99);
    expect(opacity(150.01), closeTo(before, .02));
    final middle = opacity(140);
    expect(middle, inExclusiveRange(0, 1));
    opacity(226);
    expect(preview.covers, [1, 1]);
    expect(opacity(140), middle);
    expect(opacity(128), 0);
  });

  test('Playback makes room for its last bar without a full-height flash', () {
    final preview = _Preview();
    double extent(double width) {
      final last = preview.playback(width).last;
      return last.left < 272 ? 0 : last.height * last.ink.a;
    }

    final before = extent(299.99);
    expect(extent(300.01), closeTo(before, .5));
    expect(extent(305), greaterThan(0));
    expect(extent(299.99), before);
  });

  test('Playback eases the boundary before the autoplay bars', () {
    final preview = _Preview()..facts = const PictureFacts(autoplay: true);
    double extent(double width) {
      final bar = preview
          .playback(width)
          .where((bar) => bar.left == 222)
          .firstOrNull;
      return bar == null ? 0 : bar.height * bar.ink.a;
    }

    final threshold = 44 + 203 / .84;
    expect(extent(threshold + .01), closeTo(extent(threshold - .01), .5));
  });

  test('Playback keeps a gapless bar lit when it changes songs', () {
    final preview = _Preview();
    double extent(double width) {
      final bar = preview
          .playback(width)
          .where((bar) => bar.left == 142)
          .firstOrNull;
      return bar == null ? 0 : bar.height * bar.ink.a;
    }

    final middle = extent(290);
    expect(middle, greaterThan(6));
    expect(extent(289.99), closeTo(middle, .5));
    expect(extent(290.01), closeTo(middle, .5));
  });

  test('Sound keeps existing bars in place as the next one fits', () {
    final preview = _Preview();
    // The 20th bar fits at this point in the opening of a 412 dp phone.
    const crossing = (20 * 11.34 - 154.34) / 182;
    final before = preview.sound(crossing - .0001);
    final after = preview.sound(crossing + .0001);
    expect(after.first.left, closeTo(before.first.left, .1));
    expect(after[6].height, closeTo(before[6].height, .2));
    expect(after[6].ink.r, closeTo(before[6].ink.r, .01));
    expect(preview.sound(crossing - .0001), before);
  });

  test('Sound and Playback retain their tile and header bar layouts', () {
    final preview = _Preview();
    final tile = preview.sound(0);
    expect(tile, hasLength(13));
    expect(tile.first.left, closeTo(21.46, .01));
    final header = preview.sound(1);
    expect(header, hasLength(21));
    expect(header.first.left, closeTo(31.35, .01));
    expect(preview.sound(0), tile);
    expect(preview.playback(205.2), hasLength(16));
    expect(preview.playback(380), hasLength(34));
    expect(preview.isSettling, isFalse);
  });

  test('New Sound bars start transparent without shifting the whole row', () {
    final preview = _Preview();
    for (var i = 1; i < 8; i++) {
      final before = preview.sound(i / 8 - .0001);
      final after = preview.sound(i / 8 + .0001);
      expect(after.length, before.length + 1);
      expect(after.last.ink.a, lessThan(.01));
      expect(after.first.left, closeTo(before.first.left, .1));
      for (var bar = 0; bar < before.length; bar++) {
        expect(after[bar].height, closeTo(before[bar].height, .2));
      }
    }
  });

  test('Changing direction retraces the same bars without extra motion', () {
    for (final facts in const [
      PictureFacts(gapless: false, autoplay: true, spatial: true),
      PictureFacts(mix: .8, sameLoudness: true, equalizer: [2, -4, 3]),
    ]) {
      final preview = _Preview()..facts = facts;
      final sound = preview.sound(.47);
      final playback = preview.playback(281);
      preview.sound(1);
      preview.playback(380);
      expect(preview.sound(.47), sound);
      expect(preview.playback(281), playback);
      expect(preview.isSettling, isFalse);
    }
  });
}
