import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';
import 'package:mornye/screens/onboarding/onboarding_motion.dart';
import 'package:mornye/screens/onboarding/onboarding_shapes.dart';
import 'package:mornye/screens/settings/places/pictures/picture_facts.dart';
import 'package:mornye/screens/settings/places/pictures/picture_look.dart';
import 'package:mornye/screens/settings/places/pictures/picture_piece.dart';
import 'package:mornye/screens/settings/places/pictures/picture_type.dart';
import 'package:mornye/utils/raster_snapshots.dart';
import 'package:mornye/widgets/account_logo.dart';
import 'package:mornye/widgets/home_stage/stage_layout.dart';
import 'package:mornye/widgets/motion/brand_mark.dart';
import 'package:mornye/widgets/soft_cover_path.dart';

export 'package:mornye/screens/settings/places/pictures/picture_piece.dart';

class _RollingText {
  _RollingText(this.text) : before = text;

  String text;
  String before;
  double time = _whole;

  static const _whole = .34;
}

/// What all the pictures share: the pen they draw with, the clock they move
/// by and the springs that carry one setting over to the next.
///
/// A spring is aimed while a picture is painted and moves on in [step].
class PictureCanvas {
  final type = PictureType();

  late Canvas canvas;

  /// Lower edge of the caller's clip in picture coordinates. The miniature
  /// app can run well below it, especially on the Settings grid.
  double visibleBottom = double.infinity;

  PictureLook look = PictureLook(
    scheme: ColorScheme.fromSeed(seedColor: const Color(0xFF808080)),
    fontFamily: null,
    computer: false,
    tablet: false,
    still: false,
    textDirection: TextDirection.ltr,
  );
  PictureFacts facts = const PictureFacts();

  /// What is read on the ground of the picture.
  late Color onGround;

  ColorScheme get scheme => look.scheme;
  bool get isRtl => look.textDirection == TextDirection.rtl;

  /// Quieter than [onGround].
  Color get onGround2 => onGround.withValues(alpha: onGround.a * .72);

  // ---- time

  // Far enough in that nothing starts empty.
  static const _start = 21.3;

  double _now = _start;
  double _sound = _start;
  double _hop = _start;

  double get now => look.still ? _start : _now;

  /// The clock of what is heard, at the speed songs play.
  double get soundTime => look.still ? _start : _sound;

  /// The clock of the app's own motion, at the speed it is set to.
  double get hopTime => look.still ? _start : _hop;

  final _springs = <Object, StageSpring>{};
  final _morphs = <Object, ShapeMorph>{};
  final _rolls = <Object, _RollingText>{};

  /// A spring on its way to [target]; it starts there.
  double spring(
    Object key,
    double target, {
    double stiffness = 170,
    double damping = .78,
  }) {
    final spring = _springs[key] ??= StageSpring(
      target,
      stiffness: stiffness,
      damping: damping,
    );
    if (look.still) {
      spring.jump(target);
    } else {
      spring.target = target;
    }
    return spring.value;
  }

  /// How much of [on] is there, 0 to 1 with a little over.
  double flag(Object key, bool on) => spring(key, on ? 1 : 0);

  /// Moves the spring of [key] away, from where it comes back.
  void nudge(Object key, double value) {
    if (!look.still) _springs[key]?.value = value;
  }

  ShapeMorph morph(Object key, SoftShape shape) {
    final morph = _morphs[key] ??= ShapeMorph(shape);
    morph.to(shape);
    if (look.still) morph.step(double.infinity);
    return morph;
  }

  void aim(PicturePiece piece, bool shown, [double? x, double? y]) {
    if (shown && piece.shown.value < .02) {
      if (x != null) piece.x.jump(x);
      if (y != null) piece.y.jump(y);
    }
    piece.shown.target = shown ? 1 : 0;
    if (x != null) piece.x.target = x;
    if (y != null) piece.y.target = y;
    if (look.still) stepPiece(piece, double.infinity);
  }

  void stepPiece(PicturePiece piece, double seconds) {
    piece.shown.step(seconds);
    piece.x.step(seconds);
    piece.y.step(seconds);
  }

  static bool isPieceResting(PicturePiece piece) =>
      piece.shown.isResting && piece.x.isResting && piece.y.isResting;

  void forgetText(Object key) {
    _rolls.remove(key);
    _springs.remove(key);
  }

  bool get isSettling =>
      _springs.values.any((spring) => !spring.isResting) ||
      _morphs.values.any((morph) => !morph.isResting) ||
      _rolls.values.any((roll) => roll.time < _RollingText._whole);

  void step(double seconds, double drift) {
    if (look.still) {
      seconds = double.infinity;
    } else {
      final moved = seconds * drift;
      _now += moved;
      _sound += moved * facts.speed;
      _hop += moved * facts.animationSpeed * .8;
    }
    for (final spring in _springs.values) {
      spring.step(seconds);
    }
    for (final morph in _morphs.values) {
      morph.step(seconds);
    }
    for (final roll in _rolls.values) {
      if (roll.time < _RollingText._whole) roll.time += seconds;
    }
  }

  // ---- the pen

  final _fill = Paint();
  final _line = Paint()
    ..style = PaintingStyle.stroke
    ..strokeCap = StrokeCap.round
    ..strokeJoin = StrokeJoin.round;
  double _alpha = 1;

  Color _ink(Color color) =>
      _alpha >= 1 ? color : color.withValues(alpha: color.a * _alpha);

  /// The same ink for paragraphs and word masks, including the tile's fade.
  Color wordInk(Color color) {
    final alpha = clamped(color.a * _alpha);
    return color.withValues(alpha: (alpha * 32).round() / 32);
  }

  Paint fillPaint(Color color) => _fill
    ..shader = null
    ..color = _ink(color);

  Paint linePaint(Color color, double width) => _line
    ..color = _ink(color)
    ..strokeWidth = width;

  /// Draws at [alpha] of its strength.
  void faded(double alpha, VoidCallback draw) {
    final share = clamped(alpha);
    if (share < .01) return;
    final before = _alpha;
    _alpha *= share;
    draw();
    _alpha = before;
  }

  /// Draws with the origin at [x], [y], [scale] times as large.
  void placed(
    double x,
    double y,
    VoidCallback draw, {
    double scale = 1,
    double turn = 0,
  }) {
    canvas
      ..save()
      ..translate(x, y);
    if (turn != 0) canvas.rotate(turn);
    if (scale != 1) canvas.scale(scale);
    draw();
    canvas.restore();
  }

  void clipped(RRect box, VoidCallback draw) {
    canvas
      ..save()
      ..clipRRect(box);
    draw();
    canvas.restore();
  }

  void dot(double x, double y, double radius, Color color) {
    if (radius <= 0) return;
    canvas.drawCircle(Offset(x, y), radius, fillPaint(color));
  }

  void box(
    double x,
    double y,
    double width,
    double height,
    double corner,
    Color color,
  ) {
    if (width <= 0 || height <= 0) return;
    final round = clamped(corner, 0, math.min(width, height) / 2);
    canvas.drawRRect(
      RRect.fromLTRBR(x, y, x + width, y + height, Radius.circular(round)),
      fillPaint(color),
    );
  }

  void line(Offset from, Offset to, double width, Color color) =>
      canvas.drawLine(from, to, linePaint(color, width));

  void stroke(Path path, double width, Color color) =>
      canvas.drawPath(path, linePaint(color, width));

  void shape(
    SoftOutline outline,
    double x,
    double y,
    double radius,
    Color color, [
    double turn = 0,
  ]) {
    if (radius <= .2) return;
    canvas
      ..save()
      ..translate(x, y)
      ..rotate(turn)
      ..scale(radius)
      ..drawPath(outline.path, fillPaint(color))
      ..restore();
  }

  void glyph(
    IconData icon,
    double x,
    double y,
    double size,
    Color color, {
    double turn = 0,
    bool mirrored = false,
  }) {
    canvas
      ..save()
      ..translate(x, y)
      ..rotate(turn);
    if (mirrored) canvas.scale(-1, 1);
    type.paintGlyph(canvas, icon, size, wordInk(color));
    canvas.restore();
  }

  /// The app's own mark around [x], [y].
  void mark(double x, double y, double height, Color color) {
    BrandMark.paint(
      canvas,
      Offset(x - height * BrandMark.aspectRatio / 2, y - height / 2),
      height,
      _ink(color),
    );
  }

  /// A service's mark around [x], [y], in one [color] as the picture is.
  void logo(AccountLogo logo, double x, double y, double size, Color color) {
    logo.paint(canvas, Offset(x, y), size, ink: _ink(color));
    final lines = logo.words;
    if (lines.isEmpty) return;
    final height = size * .42;
    for (final (index, line) in lines.indexed) {
      text(
        line,
        x,
        y + height * ((index - (lines.length - 1) / 2) * .92 + .36),
        height,
        800,
        color,
        centered: true,
      );
    }
  }

  double widthOf(String text, double size, int weight) =>
      type.widthOf(text, size, weight);

  double text(
    String text,
    double x,
    double y,
    double size,
    int weight,
    Color color, {
    bool centered = false,
    double maxWidth = double.infinity,
  }) => type.paint(
    canvas,
    text,
    x,
    y,
    size,
    weight,
    wordInk(color),
    centered: centered,
    maxWidth: maxWidth,
  );

  /// Text that changes: the old one leaves upwards and the new one follows
  /// from below.
  void rolling(
    Object key,
    String words,
    double x,
    double y,
    double size,
    int weight,
    Color color, {
    bool centered = false,
    double maxWidth = double.infinity,
  }) {
    final roll = _rolls[key] ??= _RollingText(words);
    if (roll.text != words) {
      roll
        ..before = roll.text
        ..text = words
        ..time = look.still ? _RollingText._whole : 0;
    }
    void draw(String words, double y, double alpha) => faded(
      alpha,
      () => text(
        words,
        x,
        y,
        size,
        weight,
        color,
        centered: centered,
        maxWidth: maxWidth,
      ),
    );
    final along = clamped(roll.time / _RollingText._whole);
    if (along >= 1) {
      draw(words, y, 1);
      return;
    }
    final eased = easeOut(along);
    draw(roll.before, y - 12 * eased, 1 - along * 2.4);
    draw(words, y + 12 * (1 - eased), along * 1.9 - .55);
  }

  /// The player's line: a wave up to [share], then a straight rest.
  void wave(
    double x,
    double y,
    double width,
    double share, {
    required double height,
    required double thickness,
    required double length,
    required Color color,
    required Color rest,
  }) {
    final end = x + width * share;
    if (end + thickness * 2 < x + width) {
      line(
        Offset(end + thickness * 2, y),
        Offset(x + width, y),
        thickness,
        rest,
      );
    }
    final path = Path()..moveTo(x, y);
    final step = math.max(1.5, length / 14);
    for (var at = x; at < end; at += step) {
      final edge = math.min(1, math.min((at - x) / 9, (end - at) / 9));
      path.lineTo(
        at,
        y + math.sin((at - x - now * 26) / length * fullTurn) * height * edge,
      );
    }
    stroke(path, thickness, color);
  }

  // ---- covers

  /// The song at [index] of the pictures' own order. A Library of a few
  /// songs is not repeated all over the place.
  PictureSong? songAt(int index) {
    final songs = facts.songs;
    if (songs.length >= 5) return songs[index % songs.length];
    return index >= 0 && index < songs.length ? songs[index] : null;
  }

  // Eight and seven, so that a pair only comes back after 56 covers.
  static const _large = [
    SoftShape.flower,
    SoftShape.cookie9,
    SoftShape.arch,
    SoftShape.puff,
    SoftShape.sun,
    SoftShape.clover,
    SoftShape.cookie4,
    SoftShape.hexagon,
  ];
  static const _small = [
    SoftShape.circle,
    SoftShape.cookie12,
    SoftShape.roundSquare,
    SoftShape.clover,
    SoftShape.pill,
    SoftShape.cookie9,
    SoftShape.hexagon,
  ];

  /// The covers that differ from each other.
  static final int coverCount = _large.length * _small.length;

  /// Paints the cover at [index]: a large shape that runs out of the square
  /// and a small one before it, in the app's colours.
  void _paintCover(int index) {
    final surface = scheme.surface;
    Color soft(Color color, double share) => Color.lerp(surface, color, share)!;
    final (back, front, small) = switch (index % 7) {
      0 => (
        soft(scheme.primary, .24),
        scheme.primary,
        scheme.tertiaryContainer,
      ),
      1 => (
        soft(scheme.tertiary, .7),
        soft(scheme.tertiary, .16),
        scheme.primary,
      ),
      2 => (scheme.primary, scheme.primaryContainer, scheme.tertiary),
      3 => (
        soft(scheme.secondary, .2),
        scheme.secondary,
        scheme.primaryContainer,
      ),
      4 => (
        soft(scheme.tertiary, .24),
        scheme.tertiary,
        scheme.primaryContainer,
      ),
      5 => (
        scheme.inverseSurface,
        scheme.inversePrimary,
        scheme.tertiaryContainer,
      ),
      _ => (scheme.tertiaryContainer, scheme.primary, scheme.tertiary),
    };
    canvas.drawRect(_whole.inflate(12), fillPaint(back));
    // One of them in four looks the other way.
    final side = index % 4 == 2 ? -1 : 1;
    shape(_large[index % _large.length], side * 32, 6, 92, front, index * .7);
    shape(_small[index % _small.length], side * -44, 46, 38, small, side * .3);
  }

  /// The cover at [index], which follows the theme. The covers of the
  /// Library stay out: their colours have nothing to do with it.
  ///
  /// It is a rounded square of [half] to each side, a shape at [round] 1, or
  /// anything between them.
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
    if (half < 1) return;
    final scale = half / 100;
    canvas
      ..save()
      ..translate(x, y)
      ..scale(scale);
    final cut = _outline(
      corner / scale,
      round,
      outline,
      turn,
      bite,
      x,
      y,
      scale,
    );
    cut == null
        ? canvas.clipRRect(_rounded(corner / scale))
        : canvas.clipPath(cut);
    _paintCover(index);
    canvas.restore();
  }

  /// The cover at [index] in no more than [side] by [side] squares.
  void coarseCover(
    int index,
    int side,
    double x,
    double y,
    double half,
    double corner,
  ) {
    final image = _coarseImage(index, side);
    if (image == null) {
      // Until Android has a surface, use the same artwork without rasterizing.
      cover(index, x, y, half, corner: corner);
      return;
    }
    canvas
      ..save()
      ..translate(x, y)
      ..scale(half / 100)
      ..clipRRect(_rounded(corner / half * 100));
    this.image(image, _whole);
    canvas.restore();
  }

  /// Fills [box] with [image].
  void image(
    ui.Image image,
    Rect box, {
    FilterQuality quality = FilterQuality.none,
  }) => canvas.drawImageRect(
    image,
    Offset.zero & Size(image.width.toDouble(), image.height.toDouble()),
    box,
    Paint()
      ..filterQuality = quality
      ..color = Color.fromRGBO(0, 0, 0, _alpha),
  );

  /// What [draw] paints at its full strength, on [width] by [height] pixels.
  /// Null until Android has a surface.
  ui.Image? still(int width, int height, VoidCallback draw) {
    if (!RasterSnapshots.ready) return null;
    final recorder = ui.PictureRecorder();
    final (page, alpha) = (canvas, _alpha);
    canvas = Canvas(recorder);
    _alpha = 1;
    try {
      draw();
    } finally {
      canvas = page;
      _alpha = alpha;
    }
    final drawn = recorder.endRecording();
    final image = drawn.toImageSync(width, height);
    drawn.dispose();
    return image;
  }

  ({int index, int side, ColorScheme scheme, ui.Image image})? _coarse;

  ui.Image? _coarseImage(int index, int side) {
    final known = _coarse;
    if (known != null &&
        known.index == index &&
        known.side == side &&
        known.scheme == scheme) {
      return known.image;
    }
    final image = still(side, side, () {
      canvas
        ..scale(side / 200)
        ..translate(100, 100);
      _paintCover(index);
    });
    if (image == null) return null;
    known?.image.dispose();
    _coarse = (index: index, side: side, scheme: scheme, image: image);
    return image;
  }

  static const _whole = Rect.fromLTRB(-100, -100, 100, 100);

  static RRect _rounded(double corner) =>
      RRect.fromRectAndRadius(_whole, Radius.circular(math.min(corner, 100)));

  /// What a cover is cut to, or null where a rounded square of [corner] is
  /// enough.
  Path? _outline(
    double corner,
    double round,
    SoftOutline outline,
    double turn,
    CoverBite? bite,
    double x,
    double y,
    double scale,
  ) {
    if (round >= .999) {
      return placePath(outline.path, 0, 0, 100, turn);
    }
    if (round > .001) {
      return placePath(_between(corner / 100, round, outline, turn), 0, 0, 100);
    }
    if (bite != null && bite.radius > 1) {
      return stageOutline(
        _whole,
        corner,
        Offset((bite.x - x) / scale, (bite.y - y) / scale),
        bite.radius / scale,
      );
    }
    return null;
  }

  static Path _between(
    double corner,
    double round,
    SoftOutline outline,
    double turn,
  ) {
    final radii = outline.radii;
    final count = radii.length;
    final offset = (-turn / fullTurn * count) % count;
    return softPath([
      for (var i = 0; i < count; i++)
        mix(
          roundedBoxRadius(i / count * fullTurn, 1, 1, corner),
          _radiusAt(radii, i + offset),
          round,
        ),
    ]);
  }

  static double _radiusAt(List<double> radii, double at) {
    final i = at.floor();
    final count = radii.length;
    return mix(radii[i % count], radii[(i + 1) % count], at - i);
  }

  /// Fills [box] with the cover at [index], cut to it.
  void coverIn(int index, Rect box, {double alpha = 1}) {
    final half = math.max(box.width, box.height) / 2;
    faded(alpha, () {
      canvas
        ..save()
        ..clipRect(box, doAntiAlias: false)
        ..translate(box.center.dx, box.center.dy)
        ..scale(half / 100);
      _paintCover(index);
      canvas.restore();
    });
  }

  /// The title or artist of the song at [index], or a quiet bar.
  void songText(
    int index,
    double x,
    double y,
    double size,
    int weight,
    Color color, {
    bool artist = false,
    double maxWidth = double.infinity,
  }) {
    final song = songAt(index);
    final words = artist ? song?.artist : song?.title;
    if (words != null && words.isNotEmpty) {
      text(words, x, y, size, weight, color, maxWidth: maxWidth);
      return;
    }
    final share = artist ? .5 : .78;
    final width = size * (artist ? 5.4 : 7) * (.86 + index % 3 * .12);
    final height = size * .52;
    box(
      x,
      y - size * .36 - height / 2,
      math.min(width, maxWidth * share),
      height,
      height / 2,
      color.withValues(alpha: color.a * (artist ? .3 : .42)),
    );
  }

  /// A few words on what the head of a page shows, in its bottom corner.
  void caption(Rect room, double open, Object id, String words) {
    final alpha = open * clamped((room.width - 230) / 90);
    if (alpha < .02 || room.height < 100 || words.isEmpty) return;
    const height = 36.0;
    final most = room.width - 28;
    final width = spring(
      ('caption', id),
      math.min(widthOf(words, 15, 640) + 30, most),
      stiffness: 260,
      damping: .9,
    );
    final x = isRtl ? room.right - 14 - width : room.left + 14;
    final y = room.bottom - height - 14;
    faded(alpha, () {
      box(x, y, width, height, 18, scheme.surface);
      rolling(
        ('caption', id),
        words,
        x + 15,
        y + 23.5,
        15,
        640,
        scheme.onSurface,
        maxWidth: most - 30,
      );
    });
  }

  /// The cover at [index] in [box], the last [share] of it fading by
  /// [strength] towards the end or the bottom.
  ///
  /// It fades into [page]; without one, whatever moves behind it shows. The
  /// fade is not cut by the [corner], which would leave a line at the edge.
  void fadingCover(
    int index,
    Rect box, {
    required double corner,
    required double share,
    required double strength,
    required bool sideways,
    required Color? page,
  }) {
    if (page == null) canvas.saveLayer(box.inflate(1), Paint());
    clipped(
      RRect.fromRectAndRadius(box, Radius.circular(corner)),
      () => coverIn(index, box),
    );
    final edge = sideways
        ? Rect.fromLTRB(
            box.right - box.width * share,
            box.top,
            box.right,
            box.bottom,
          )
        : Rect.fromLTRB(
            box.left,
            box.bottom - box.height * share,
            box.right,
            box.bottom,
          );
    final color = page == null
        ? Color.fromRGBO(0, 0, 0, strength)
        : _ink(page.withValues(alpha: strength));
    canvas.drawRect(
      edge.inflate(1),
      Paint()
        ..blendMode = page == null ? BlendMode.dstOut : BlendMode.srcOver
        ..shader = ui.Gradient.linear(
          edge.topLeft,
          sideways ? edge.topRight : edge.bottomLeft,
          [color.withValues(alpha: 0), color],
        ),
    );
    if (page == null) canvas.restore();
  }

  void dispose() {
    _coarse?.image.dispose();
    type.dispose();
  }
}
