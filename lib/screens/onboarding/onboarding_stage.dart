import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/services.dart' show rootBundle;
import 'package:material_ui/material_ui.dart';
import 'package:mornye/screens/onboarding/onboarding_motion.dart';
import 'package:mornye/screens/onboarding/onboarding_shapes.dart';
import 'package:mornye/theme/material_motion.dart';

/// Where a step puts its picture. The picture is drawn 412 wide and 562
/// high and is placed and scaled to the room the screen leaves.
@immutable
class SceneFrame {
  const SceneFrame(this.centerX, this.top, this.scale);

  static const width = 412.0;
  static const height = 562.0;

  final double centerX;
  final double top;
  final double scale;

  double x(double value) => centerX + (value - width / 2) * scale;
  double y(double value) => top + value * scale;
}

/// The same on a computer, where a picture is drawn 640 wide and 600 high
/// around [centerX] and [centerY].
class DeskFrame extends SceneFrame {
  const DeskFrame(double centerX, this.centerY, double scale)
    : super(centerX, centerY - 300 * scale, scale);

  final double centerY;

  @override
  double x(double value) => centerX + (value - 320) * scale;

  /// The place on the picture of a point on the stage.
  Offset toScene(Offset at) =>
      Offset((at.dx - centerX) / scale + 320, (at.dy - centerY) / scale + 300);
}

/// Sample songs and covers of the tour, all made for it.
abstract final class SampleMusic {
  static const _titles = [
    'Starlight Road',
    'Paper Moons',
    'Tidewater',
    'Midnight Arcade',
    'Night Signals',
    'Daybreak Circuit',
    'Open Roads',
    'Quiet Hours',
    'Small Hours',
    'Brass City',
    'Late Set',
    'Low Orbit',
    'Kitchen Songs',
    'Parallel Lines',
    'Tide Tables',
    'Postcards',
    'Night Shift',
    'Quarter Past',
  ];
  static const _artists = [
    'Daon',
    'Mira Solen',
    'Vela Marin',
    'Okami Drive',
    'Aurora Lane',
    'Halcyon Grid',
    'Copper Fields',
    'Juniper Hollow',
    'Sunday Atlas',
    'Northern Parade',
    'Lantern Club',
    'The Gullwings',
  ];

  static const covers = 21;
  static String title(int index) => _titles[index];
  static String artist(int index) => _artists[index];
}

/// The clock, the size and the finger that every picture of the first run
/// shares. Painters repaint with it, so a frame builds no widgets.
class OnboardingStage extends ChangeNotifier {
  static const _coverSize = 240.0;
  static const _coverColumns = 6;

  /// Seconds since the first frame, and the length of this one.
  double now = 0;
  double frame = 0;

  /// Reduced motion: springs land at once and nothing drifts.
  bool still = false;
  MaterialMotionTier tier = MaterialMotionTier.flagship;

  Size size = const Size(412, 915);
  double scale = 1;

  /// Someone listens to the screen, so nothing changes by itself.
  bool isRead = false;

  /// How much larger the person reads, for the line under a headline.
  double textScale = 1;

  /// Words on the left and the picture on the right, on a wide screen.
  bool sideBySide = false;
  double wordsLeft = 28;
  double wordsTop = 84;
  double wordsWidth = 356;
  double barTop = 827;
  double barWidth = 364;
  double safeTop = 16;

  /// In a computer's window, laid out by [layoutDesk].
  bool isDesk = false;

  /// How wide the controls under the words are on a computer.
  double columnWidth = 460;

  final _touch = StageSpring(0, stiffness: 230, damping: .5);
  Offset _finger = Offset.zero;
  Offset? _fingerTarget;

  ui.Image? _covers;
  final _texts = <Object, TextPainter>{};
  TextStyle _font = const TextStyle();

  double get width => size.width;
  double get height => size.height;
  double get diagonal => size.bottomRight(Offset.zero).distance;

  /// Fits the 412 wide design to [view], whose bars take [padding].
  void layout(Size view, EdgeInsets padding) {
    sideBySide = view.width > view.height * 1.15;
    if (sideBySide) {
      scale = (view.height / 412).clamp(.8, 1.3);
    } else {
      scale = math.min(view.width / 412, view.height / 700).clamp(.5, 1.35);
    }
    size = view / scale;
    safeTop = math.max(padding.top / scale, 16);
    final foot = math.max(padding.bottom / scale + 12, 24.0);
    barTop = height - 64 - foot;
    if (sideBySide) {
      wordsLeft = math.max(padding.left / scale, 0) + 40;
      wordsWidth = math.min(width * .44, 380);
      wordsTop = math.max(safeTop + 48, height / 2 - 150);
      barWidth = wordsWidth;
    } else {
      wordsLeft = width / 2 - 206 + 28;
      wordsWidth = 356;
      wordsTop = math.max(height < 800 ? 66 : 84, safeTop + 50);
      barWidth = 364;
    }
  }

  /// Fits the 1280 by 800 design of a computer to the window [view], with the
  /// window's buttons in its top [titleBar]. A narrow window puts the picture
  /// under the words and their controls.
  void layoutDesk(Size view, double titleBar) {
    isDesk = true;
    sideBySide = view.width > view.height * 1.12;
    scale = sideBySide
        ? math.min(view.width / 1280, view.height / 800).clamp(.4, 2.0)
        : math.min(view.width / 700, view.height / 940).clamp(.4, 1.8);
    size = view / scale;
    safeTop = titleBar / scale;
    barTop = height - 60 - (sideBySide ? 32 : 26);
    wordsLeft = sideBySide ? 76 + math.max(0, width - 1280) * .2 : 46;
    wordsTop = sideBySide
        ? math.max(98, height / 2 - 296)
        : math.max(66, safeTop + 24);
    columnWidth = sideBySide ? 460 : width - 92;
    wordsWidth = sideBySide ? columnWidth + 20 : columnWidth;
  }

  double get barLeft => sideBySide ? wordsLeft : width / 2 - barWidth / 2;

  /// The room for a picture below words that end at [wordsBottom].
  SceneFrame frameBelow(double wordsBottom) {
    if (sideBySide) {
      final fit = ((height - 40) / SceneFrame.height).clamp(.5, 1.06);
      return SceneFrame(
        math.max(width * .73, width - 206 * fit - 24),
        (height - SceneFrame.height * fit) / 2,
        fit,
      );
    }
    final top = wordsBottom + 20;
    return SceneFrame(
      width / 2,
      top,
      ((barTop - top - 12) / SceneFrame.height).clamp(.56, 1.06),
    );
  }

  /// Moves the clock on. [repaint] shows what came of it.
  void advance(double seconds) {
    frame = still ? double.infinity : seconds;
    now += seconds;
    _touch.target = _fingerTarget == null || still ? 0 : 1;
    _touch.step(frame);
    final target = _fingerTarget;
    if (target != null) {
      final follow = _touch.value < .12 ? 1.0 : 1 - math.exp(-seconds * 22);
      _finger += (target - _finger) * follow;
    }
  }

  void repaint() => notifyListeners();

  /// Where a finger or the mouse is on the stage, or null once it has left.
  void point(Offset? at) => _fingerTarget = at;
  Offset? get pointer => _fingerTarget;

  /// A spring from 0 to 1 that started [t] seconds ago. With reduced motion
  /// everything on a computer's page is there at once.
  double rise(
    double t, {
    double after = 0,
    double stiffness = 260,
    double damping = .62,
  }) => still
      ? (t >= (isDesk ? 0 : after) ? 1 : 0)
      : springAt(t - after, stiffness: stiffness, damping: damping);

  /// Shapes give way to the finger, small ones most.
  Offset giveWay(double x, double y, double radius) {
    final force = _touch.value;
    if (force.abs() < .004) return Offset(x, y);
    final away = Offset(x, y) - _finger;
    final distance = away.distance + .01;
    // A mouse is always there, so it moves the shapes less than a finger.
    final (strength, spread, weight) = isDesk ? (20, 130, 40) : (30, 120, 34);
    final push =
        force *
        strength *
        math.exp(-math.pow(distance / spread, 2)) /
        (1 + math.max(0, radius - 26) / weight) /
        distance;
    return Offset(x + away.dx * push, y + away.dy * push);
  }

  Future<void> loadCovers() async {
    final data = await rootBundle.load('assets/images/onboarding_covers.webp');
    final codec = await ui.instantiateImageCodec(data.buffer.asUint8List());
    final image = (await codec.getNextFrame()).image;
    codec.dispose();
    if (_disposed) {
      image.dispose();
    } else {
      _covers = image;
      repaint();
    }
  }

  void paintCover(Canvas canvas, int index, Rect target) {
    final covers = _covers;
    if (covers == null) return;
    canvas.drawImageRect(
      covers,
      Rect.fromLTWH(
        index % _coverColumns * _coverSize,
        index ~/ _coverColumns * _coverSize,
        _coverSize,
        _coverSize,
      ),
      target,
      Paint()..filterQuality = FilterQuality.medium,
    );
  }

  /// The font of the app's own headings.
  set font(TextStyle style) {
    if (style.fontFamily == _font.fontFamily) return;
    _font = style;
    _clearTexts();
  }

  /// The same font for the text of buttons.
  TextStyle buttonFont(double size) => TextStyle(
    fontFamily: _font.fontFamily,
    fontFamilyFallback: _font.fontFamilyFallback,
    fontSize: size,
    fontWeight: FontWeight.w600,
  );

  /// Lays out a text the caller keeps and disposes of.
  TextPainter layOutText(
    String text, {
    required double size,
    required Color color,
    FontWeight weight = FontWeight.w600,
    double tracking = 0,
    double? height,
    double maxWidth = double.infinity,
    int? maxLines = 1,
    TextAlign align = TextAlign.start,
  }) => TextPainter(
    text: TextSpan(
      text: text,
      style: _font.copyWith(
        fontSize: size,
        fontWeight: weight,
        color: color,
        letterSpacing: tracking * size,
        height: height,
      ),
    ),
    textDirection: TextDirection.ltr,
    textAlign: align,
    maxLines: maxLines,
    ellipsis: maxLines == null ? null : '…',
  )..layout(maxWidth: maxWidth);

  /// A laid out text, kept for the next frame.
  TextPainter text(
    String text, {
    required double size,
    required Color color,
    FontWeight weight = FontWeight.w600,
    double tracking = 0,
    double? height,
    double maxWidth = double.infinity,
    int? maxLines = 1,
    TextAlign align = TextAlign.start,
  }) {
    if (_texts.length > 400) _clearTexts();
    return _texts[(
      text,
      size,
      color,
      weight,
      tracking,
      height,
      maxWidth,
      maxLines,
      align,
    )] ??= layOutText(
      text,
      size: size,
      color: color,
      weight: weight,
      tracking: tracking,
      height: height,
      maxWidth: maxWidth,
      maxLines: maxLines,
      align: align,
    );
  }

  /// The largest size from [size] down to [least] at which [text] fits
  /// [width] on one line, or null when even [least] is too wide.
  double? fitted(
    String text, {
    required double size,
    required double least,
    required double width,
    required Color color,
    FontWeight weight = FontWeight.w700,
    double tracking = 0,
  }) {
    for (var s = size; s >= least; s -= 1) {
      final painter = this.text(
        text,
        size: s,
        color: color,
        weight: weight,
        tracking: tracking,
      );
      if (painter.width <= width) return s;
    }
    return null;
  }

  TextPainter _icon(IconData icon, double size, Color color) =>
      _texts[(icon, size, color)] ??= TextPainter(
        text: TextSpan(
          text: String.fromCharCode(icon.codePoint),
          style: TextStyle(
            fontFamily: icon.fontFamily,
            package: icon.fontPackage,
            fontSize: size,
            color: color,
            height: 1,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();

  void _clearTexts() {
    for (final painter in _texts.values) {
      painter.dispose();
    }
    _texts.clear();
  }

  bool _disposed = false;

  @override
  void dispose() {
    _disposed = true;
    _clearTexts();
    _covers?.dispose();
    super.dispose();
  }
}

/// Draws shapes, covers and texts of one step for one frame.
class ShapeBrush {
  ShapeBrush(this.canvas, this.stage, {this.leaving = 0, this.loose = true});

  final Canvas canvas;
  final OnboardingStage stage;

  /// How far this step has left, 0 to 1. Its shapes are swept up just ahead
  /// of the next step.
  final double leaving;

  /// Whether shapes give way to the finger.
  final bool loose;

  double _gone(double x) => leaving <= 0
      ? 0
      : smooth(
          (leaving * 1.9 - (1 - x / stage.width).clamp(0.0, 1.0) * .7).clamp(
            0.0,
            1.0,
          ),
        );

  Offset _place(double x, double y, double radius) =>
      loose ? stage.giveWay(x, y, radius) : Offset(x, y);

  void fill(
    Color color,
    SoftOutline shape,
    double x,
    double y,
    double radius, [
    double turn = 0,
  ]) {
    final gone = _gone(x);
    final size = radius * (1 - gone);
    if (size <= .2) return;
    final at = _place(x - gone * 26, y, size);
    canvas
      ..save()
      ..translate(at.dx, at.dy)
      ..rotate(turn + gone * 2.4)
      ..scale(size)
      ..drawPath(shape.path, Paint()..color = color)
      ..restore();
  }

  /// An upright bar with round ends.
  void bar(Color color, double x, double y, double width, double height) {
    final left = 1 - _gone(x);
    final wide = width * left;
    if (wide < 1) return;
    final at = _place(x, y, width);
    box(
      Rect.fromCenter(
        center: at,
        width: wide,
        height: math.max(wide, height * left),
      ),
      wide / 2,
      color,
    );
  }

  /// A cover cut to [shape]. [fit] is its width over the shape's.
  void cover(
    int index,
    SoftOutline shape,
    double x,
    double y,
    double radius, {
    double turn = 0,
    double fit = 1.04,
  }) {
    final gone = _gone(x);
    final size = radius * (1 - gone);
    if (size < .5) return;
    final at = _place(x - gone * 26, y, size);
    canvas
      ..save()
      ..translate(at.dx, at.dy)
      ..rotate(turn + gone * 1.2)
      ..save()
      ..scale(size)
      ..clipPath(shape.path);
    // Back to stage units, so the cover keeps its own sharpness.
    canvas.scale(1 / size);
    stage.paintCover(
      canvas,
      index,
      Rect.fromCenter(
        center: Offset.zero,
        width: size * 2 * fit,
        height: size * 2 * fit,
      ),
    );
    canvas
      ..restore()
      ..restore();
  }

  /// The middle of [picture] cut to [shape].
  void picture(
    ui.Image picture,
    SoftOutline shape,
    double x,
    double y,
    double radius, {
    double turn = 0,
    double lean = 0,
  }) {
    if (radius < .5) return;
    final crop = math.min(picture.width, picture.height).toDouble();
    canvas
      ..save()
      ..clipPath(placePath(shape.path, x, y, radius, turn))
      ..translate(x, y)
      ..rotate(lean)
      ..drawImageRect(
        picture,
        Rect.fromCenter(
          center: Offset(picture.width / 2, picture.height / 2),
          width: crop,
          height: crop,
        ),
        Rect.fromCenter(
          center: Offset.zero,
          width: radius * 2.24,
          height: radius * 2.24,
        ),
        Paint()..filterQuality = FilterQuality.medium,
      )
      ..restore();
  }

  /// A cover with round corners, at its middle.
  void tile(int index, Offset center, double size, double radius) {
    final rect = Rect.fromCenter(center: center, width: size, height: size);
    canvas
      ..save()
      ..clipRRect(RRect.fromRectAndRadius(rect, Radius.circular(radius)));
    stage.paintCover(canvas, index, rect);
    canvas.restore();
  }

  void text(
    String text,
    Offset at, {
    required double size,
    required Color color,
    FontWeight weight = FontWeight.w600,
    double tracking = 0,
    double? height,
    double maxWidth = double.infinity,
    int? maxLines = 1,
    double anchor = 0,
    double anchorY = 0,
    double opacity = 1,
  }) {
    if (opacity <= .01) return;
    final painter = stage.text(
      text,
      size: size,
      color: opacity >= .99
          ? color
          : color.withValues(alpha: color.a * (opacity * 50).round() / 50),
      weight: weight,
      tracking: tracking,
      height: height,
      maxWidth: maxWidth,
      maxLines: maxLines,
      align: anchor == .5 ? TextAlign.center : TextAlign.start,
    );
    painter.paint(
      canvas,
      at - Offset(painter.width * anchor, painter.height * anchorY),
    );
  }

  /// [icon] around [center].
  void icon(IconData icon, Offset center, double size, Color color) {
    final painter = stage._icon(icon, size, color);
    painter.paint(
      canvas,
      center - Offset(painter.width / 2, painter.height / 2),
    );
  }

  void box(Rect rect, double radius, Color color) => canvas.drawRRect(
    RRect.fromRectAndRadius(rect, Radius.circular(radius)),
    Paint()..color = color,
  );

  /// A played line with waves and the rest of it straight.
  void wave(
    Rect rect,
    double fraction,
    double height,
    Color color,
    Color rest, {
    double stroke = 4,
    double length = 22,
  }) {
    final left = rect.left + stroke;
    final right = rect.right - stroke;
    final end = mix(left, right, fraction.clamp(0.0, 1.0));
    final middle = rect.center.dy;
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    if (end < right - stroke * 1.6) {
      canvas.drawLine(
        Offset(end + stroke * 2.2, middle),
        Offset(right, middle),
        paint..color = rest,
      );
    }
    final line = Path()..moveTo(left, middle);
    final drift = stage.still ? 0.0 : stage.now * 26;
    for (var x = left + 1.6; x <= end; x += 1.6) {
      final ends = math.min(1, math.min((x - left) / 9, (end - x) / 9));
      line.lineTo(
        x,
        middle +
            math.sin((x - left - drift) / length * math.pi * 2) * height * ends,
      );
    }
    line.lineTo(end, middle);
    canvas.drawPath(line, paint..color = color);
  }
}

/// The song the tour follows, drawn so that its shapes can move.
abstract final class SampleCover {
  static const _dim = [Color(0xFFC0B2F3), Color(0xFFAC9CE9), Color(0xFFB6A7EF)];
  static const _bright = [
    Color(0xFFEAE1FA),
    Color(0xFF6B52D6),
    Color(0xFFFA7BA5),
  ];

  static final Path _star = () {
    final path = Path();
    for (var i = 0; i < 160; i++) {
      final angle = i / 160 * math.pi * 2;
      final radius =
          43.5 * (.88 + .12 * math.asin(math.sin(10 * angle) * .955) / 1.27);
      final x = radius * math.sin(angle);
      final y = -radius * math.cos(angle);
      i == 0 ? path.moveTo(x, y) : path.lineTo(x, y);
    }
    return path..close();
  }();

  static final Path _heart = Path()
    ..moveTo(25.1, 64.1)
    ..lineTo(29.3, 57.1)
    ..arcToPoint(const Offset(44.6, 65.4), radius: const Radius.circular(8.7))
    ..lineTo(30.9, 91.3)
    ..lineTo(8.6, 73.8)
    ..arcToPoint(const Offset(18.9, 59.6), radius: const Radius.circular(8.7))
    ..close();

  /// Paints the cover in a square of 100. [saved] fills it with colour from
  /// the bottom up.
  static void paint(
    Canvas canvas,
    double now,
    double saved, {
    bool still = false,
  }) {
    if (saved < .999) _paint(canvas, now, _dim, still);
    if (saved <= 0) return;
    if (saved >= .999) {
      _paint(canvas, now, _bright, still);
      return;
    }
    final level = 100 - 107 * saved + 3.5;
    final fill = Path()..moveTo(0, 105);
    for (var x = 0.0; x <= 100; x += 4) {
      final swell = still ? 0.0 : math.sin(x * .09 + now * 4.2) * 3;
      fill.lineTo(x, level + swell * math.min(1, saved * 12));
    }
    fill
      ..lineTo(100, 105)
      ..close();
    canvas
      ..save()
      ..clipPath(fill);
    _paint(canvas, now, _bright, still);
    canvas.restore();
  }

  static void _paint(
    Canvas canvas,
    double now,
    List<Color> colors,
    bool still,
  ) {
    canvas
      ..drawRect(
        const Rect.fromLTWH(0, 0, 100, 100),
        Paint()..color = colors[0],
      )
      ..save()
      ..translate(64.5, 53.5)
      ..rotate(still ? 0 : now * .1)
      ..drawPath(_star, Paint()..color = colors[1])
      ..restore()
      ..save()
      ..translate(27, 74);
    final beat = still ? 0.0 : math.max(0.0, math.sin(now * 5.2));
    canvas
      ..scale(1 + .05 * beat * beat * beat)
      ..translate(-27, -74)
      ..drawPath(_heart, Paint()..color = colors[2])
      ..restore();
  }
}
