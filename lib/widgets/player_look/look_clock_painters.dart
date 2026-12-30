import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:mornye/models/look_clock.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/theme/look_colors.dart';
import 'package:mornye/utils/still_drawings.dart';
import 'package:mornye/widgets/player_look/look_art_painters.dart';

const _white = Color(0xFFFFFFFF);
const _black = Color(0xFF000000);

double _mix(double a, double b, double t) => a + (b - a) * t;

/// One of the four digits of the time, and what it was a minute ago. The
/// first is empty before ten where the day has two halves.
@immutable
class LookDigit {
  const LookDigit(this.now, [String? before]) : before = before ?? now;

  final String now;
  final String before;

  bool get changes => now != before;

  @override
  bool operator ==(Object other) =>
      other is LookDigit && other.now == now && other.before == before;

  @override
  int get hashCode => Object.hash(now, before);
}

/// The letters of a clock in the app's own font, laid out once.
class LookGlyphs {
  final _kept = <(String, int, double, double, bool), TextPainter>{};

  /// [text] in letters of [size]; [weight] from 1 to 1000.
  TextPainter of(
    String text,
    Color color,
    double size,
    double weight, {
    bool round = false,
  }) {
    final key = (text, color.toARGB32(), size, weight, round);
    if (_kept[key] case final painter?) return painter;
    if (_kept.length > 60) clear();
    return _kept[key] = TextPainter(
      text: TextSpan(
        text: text,
        style: TextStyle(
          fontFamily: AppTheme.bundledFontFamily,
          fontSize: size,
          color: color,
          fontVariations: [
            FontVariation('wght', weight),
            FontVariation('ROND', round ? AppTheme.brandRoundness : 0),
          ],
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
  }

  /// Writes it with its middle at [x] and its baseline at [y].
  void write(Canvas canvas, TextPainter painter, double x, double y) =>
      painter.paint(
        canvas,
        Offset(
          x - painter.width / 2,
          y - painter.computeDistanceToActualBaseline(TextBaseline.alphabetic),
        ),
      );

  void clear() {
    for (final painter in _kept.values) {
      painter.dispose();
    }
    _kept.clear();
  }
}

/// Where the four digits and the colon stand in a room that is filled to its
/// edges.
({Size digit, List<Offset> at, double colon}) _places(
  Size size,
  LookFlow flow,
  double gapX,
  double gapY,
  double colon, {
  required bool three,
}) {
  final Size(width: w, height: h) = size;
  switch (flow) {
    case LookFlow.row:
      final count = three ? 3 : 4;
      final width = (w - colon - gapX * count) / count;
      final before = count - 2;
      double x(int digit) =>
          digit * (width + gapX) + (digit >= before ? colon + gapX : 0);
      return (
        digit: Size(width, h),
        at: [
          if (three) Offset.zero,
          for (var i = 0; i < count; i++) Offset(x(i), 0),
        ],
        colon: before * (width + gapX),
      );
    case LookFlow.two:
      final width = (w - gapX) / 2;
      final height = (h - gapY) / 2;
      return (
        digit: Size(width, height),
        at: [
          for (var i = 0; i < 4; i++)
            Offset((i % 2) * (width + gapX), (i ~/ 2) * (height + gapY)),
        ],
        colon: 0,
      );
    case LookFlow.column:
      final height = (h - gapY * 3) / 4;
      return (
        digit: Size(w, height),
        at: [for (var i = 0; i < 4; i++) Offset(0, i * (height + gapY))],
        colon: 0,
      );
  }
}

/// The digits that take a color, the cover or the song's place: round
/// letters, tall lines of one thickness, and dots.
class LookDigitsPainter extends CustomPainter {
  LookDigitsPainter({
    required this.clock,
    required this.digits,
    required this.change,
    required this.glyphs,
    required this.strong,
    required this.ink,
    required this.quiet,
    this.align = 0,
    this.place,
    this.phase,
    this.swell = const AlwaysStoppedAnimation(0.0),
    this.masked = false,
  }) : super(
         repaint: Listenable.merge([
           change,
           if (clock.fill == LookFill.song) ...[place, phase, swell],
         ]),
       );

  final LookClock clock;
  final List<LookDigit> digits;
  final Animation<double> change;
  final LookGlyphs glyphs;
  final Color strong;
  final Color ink;

  /// The part of the digits the song has not reached.
  final Color quiet;

  /// Which side three digits keep to: 0 left, 1 right.
  final double align;

  /// How far the song is, and its wave, which is 1 while it plays.
  final ValueListenable<double>? place;
  final ValueListenable<double>? phase;
  final Animation<double> swell;

  /// Only their shape, for what fills them.
  final bool masked;

  bool get _three => digits.first.now.isEmpty;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    if (masked) return _shape(canvas, size, _white);
    paintOff(canvas, size);
    switch (clock.fill) {
      case LookFill.color || LookFill.cover:
        _shape(canvas, size, strong);
      case LookFill.plain:
        _shape(canvas, size, ink);
      case LookFill.song:
        _shape(canvas, size, quiet);
        canvas
          ..save()
          ..clipPath(_heard(size));
        _shape(canvas, size, strong);
        canvas.restore();
    }
  }

  /// The dots that are off, faint under the ones that are on.
  void paintOff(Canvas canvas, Size size) {
    if (clock.face == LookFace.dots) _dots(canvas, size, null);
  }

  /// The part the song has filled: upwards where the digits are tall, along
  /// the line where they are wide.
  Path _heard(Size size) {
    final Size(width: w, height: h) = size;
    final part = (place?.value ?? .4).clamp(0.0, 1.0);
    final swing = swell.value * math.min(7.0, math.min(w, h) * .03);
    final turn = (phase?.value ?? 0) * 2 * math.pi;
    double sway(double along) =>
        swing == 0 ? 0 : math.sin(along / 54 * 2 * math.pi + turn) * swing;
    final out = 8 + math.min(w, h) * .03;
    final path = Path();
    if (w / h > 1.6) {
      path.moveTo(-out, -out);
      for (var y = -out; y <= h + out; y += 3) {
        path.lineTo(w * part + sway(y), y);
      }
      path.lineTo(-out, h + out);
    } else {
      path.moveTo(-out, h + out);
      for (var x = -out; x <= w + out; x += 3) {
        path.lineTo(x, h * (1 - part) + sway(x));
      }
      path.lineTo(w + out, h + out);
    }
    return path..close();
  }

  void _shape(Canvas canvas, Size size, Color color) => switch (clock.face) {
    LookFace.tall => _tall(canvas, size, color),
    LookFace.dots => _dots(canvas, size, color),
    _ => _round(canvas, size, color),
  };

  /// A digit gives way to the next: the old one leaves upwards and the new
  /// one follows it.
  void _roll(
    Canvas canvas,
    LookDigit digit,
    Rect at,
    void Function(String digit) draw,
  ) {
    final t = change.value;
    if (t >= 1 || !digit.changes) return draw(digit.now);
    final moved = 1 - math.pow(1 - t, 3).toDouble();
    canvas
      ..save()
      ..clipRect(at.inflate(2 + at.height * .03));
    for (final (text, way) in [
      (digit.before, -moved),
      (digit.now, 1 - moved),
    ]) {
      canvas
        ..save()
        ..translate(0, way * at.height * 1.08);
      draw(text);
      canvas.restore();
    }
    canvas.restore();
  }

  void _round(Canvas canvas, Size size, Color color) {
    final Size(width: w, height: h) = size;
    final flow = LookFlow.of(size);
    final letters = switch (flow) {
      LookFlow.row => math.min(w / 2.69, h / .74),
      LookFlow.two => math.min(w * .978 / 1.266, (h - w * .04) / 1.48),
      LookFlow.column => math.min(w / .605, h / 3.14),
    };
    final weight = (_mix(500, 900, clock.weight) / 20).round() * 20.0;
    final wide = letters * (flow == LookFlow.two ? .633 : .605);
    final tall = letters * .74;
    final gap = switch (flow) {
      LookFlow.row => 0.0,
      LookFlow.two => w * .04,
      LookFlow.column => letters * .06,
    };
    final beside = w * .022;
    final (across, down) = switch (flow) {
      LookFlow.row => (letters * 2.69, tall),
      LookFlow.two => (wide * 2 + beside, tall * 2 + gap),
      LookFlow.column => (wide, tall * 4 + gap * 3),
    };
    final three = _three && flow == LookFlow.row;
    final start = Offset(
      (w - across) / 2 + (three ? wide * (align - 1) : 0),
      (h - down) / 2,
    );
    for (final (i, digit) in digits.indexed) {
      final at =
          start +
          switch (flow) {
            LookFlow.row => Offset(i * wide + (i > 1 ? letters * .27 : 0), 0),
            LookFlow.two => Offset(
              (i % 2) * (wide + beside),
              (i ~/ 2) * (tall + gap),
            ),
            LookFlow.column => Offset(0, i * (tall + gap)),
          };
      _roll(
        canvas,
        digit,
        at & Size(wide, tall),
        (text) => glyphs.write(
          canvas,
          glyphs.of(text, color, letters, weight, round: true),
          at.dx + wide / 2,
          at.dy + tall * .985,
        ),
      );
    }
    if (flow != LookFlow.row) return;
    for (final y in const [.3, .7]) {
      canvas.drawCircle(
        start + Offset(wide * 2 + letters * .135, tall * y),
        letters * _mix(.05, .074, clock.weight),
        Paint()..color = color,
      );
    }
  }

  void _tall(Canvas canvas, Size size, Color color) {
    final Size(width: w, height: h) = size;
    final flow = LookFlow.of(size);
    final three = _three && flow == LookFlow.row;
    final (share, most) = switch (flow) {
      LookFlow.row => (w / (three ? 4 : 5), .17),
      LookFlow.two => (w / 2, .085),
      LookFlow.column => (w, .042),
    };
    final thick = math.min(share * _mix(.09, .34, clock.weight), h * most);
    final gap = thick * .42 + share * .05;
    final places = _places(size, flow, gap, gap * 1.15, thick, three: three);
    for (final (i, digit) in digits.indexed) {
      if (digit.now.isEmpty && three) continue;
      final at = places.at[i] & places.digit;
      _roll(
        canvas,
        digit,
        at,
        (text) => drawLookStroke(canvas, text, at, thick, color),
      );
    }
    if (flow != LookFlow.row) return;
    for (final y in const [.33, .67]) {
      canvas.drawCircle(
        Offset(places.colon + thick / 2, h * y),
        thick * .56,
        Paint()..color = color,
      );
    }
  }

  /// Seven rows of five dots. Without a [color], the ones that are off.
  void _dots(Canvas canvas, Size size, Color? color) {
    final flow = LookFlow.of(size);
    final (columns, rows) = switch (flow) {
      LookFlow.row => (25, 7),
      LookFlow.two => (11, 15),
      LookFlow.column => (5, 31),
    };
    final step = math.min(size.width / columns, size.height / rows);
    final three = _three && flow == LookFlow.row;
    final start = Offset(
      (size.width - step * columns) / 2 + (three ? step * 6 * (align - 1) : 0),
      (size.height - step * rows) / 2,
    );
    final at = switch (flow) {
      LookFlow.row => const [(0, 0), (6, 0), (14, 0), (20, 0)],
      LookFlow.two => const [(0, 0), (6, 0), (0, 8), (6, 8)],
      LookFlow.column => const [(0, 0), (0, 8), (0, 16), (0, 24)],
    };
    final paint = Paint()..color = color ?? ink.withValues(alpha: ink.a * .1);
    void dot(int column, int row, double open) => canvas.drawOval(
      Rect.fromCenter(
        center: start + Offset((column + .5) * step, (row + .5) * step),
        width: step * .86 * math.max(.04, open),
        height: step * .86,
      ),
      paint,
    );
    for (final (i, digit) in digits.indexed) {
      if (digit.now.isEmpty && three) continue;
      final now = _dotsOf[int.tryParse(digit.now) ?? 0];
      final before = _dotsOf[int.tryParse(digit.before) ?? 0];
      for (var row = 0; row < 7; row++) {
        for (var column = 0; column < 5; column++) {
          final to = now[row] >> (4 - column) & 1 == 1;
          final from = before[row] >> (4 - column) & 1 == 1;
          final t = (change.value * 2.2 - (column + row) * .11).clamp(0.0, 1.0);
          if ((t < .5 ? from : to) != (color != null)) continue;
          dot(
            at[i].$1 + column,
            at[i].$2 + row,
            to == from ? 1 : math.cos(t * math.pi).abs(),
          );
        }
      }
    }
    if (color == null || flow != LookFlow.row) return;
    dot(12, 2, 1);
    dot(12, 4, 1);
  }

  static const _dotsOf = [
    [0x0E, 0x11, 0x13, 0x15, 0x19, 0x11, 0x0E],
    [0x04, 0x0C, 0x04, 0x04, 0x04, 0x04, 0x0E],
    [0x0E, 0x11, 0x01, 0x06, 0x08, 0x10, 0x1F],
    [0x1E, 0x01, 0x01, 0x0E, 0x01, 0x01, 0x1E],
    [0x02, 0x06, 0x0A, 0x12, 0x1F, 0x02, 0x02],
    [0x1F, 0x10, 0x1E, 0x01, 0x01, 0x11, 0x0E],
    [0x06, 0x08, 0x10, 0x1E, 0x11, 0x11, 0x0E],
    [0x1F, 0x01, 0x02, 0x04, 0x08, 0x08, 0x08],
    [0x0E, 0x11, 0x11, 0x0E, 0x11, 0x11, 0x0E],
    [0x0E, 0x11, 0x11, 0x0F, 0x01, 0x02, 0x0C],
  ];

  @override
  bool shouldRepaint(LookDigitsPainter old) {
    if (old.clock != clock ||
        !listEquals(old.digits, digits) ||
        old.align != align ||
        old.masked != masked) {
      return true;
    }
    // The cover mask is white. Changing the colors behind it does not
    // change its shape, even when the cover itself is fading.
    if (masked) return false;
    return old.strong != strong ||
        old.ink != ink ||
        old.quiet != quiet ||
        old.phase != phase ||
        old.swell != swell ||
        old.place != place;
  }
}

/// The digit [text] as one line [thick] thick, stretched to fill [at].
void drawLookStroke(
  Canvas canvas,
  String text,
  Rect at,
  double thick,
  Color color, {
  MaskFilter? blur,
}) {
  final a = at.width - thick;
  final b = at.height - thick;
  if (a <= 0 || b <= 0) return;
  final six = text == '9' ? '6' : text;
  final path = _strokes(six, a, b);
  final paint = Paint()
    ..color = color
    ..style = PaintingStyle.stroke
    ..strokeCap = StrokeCap.round
    ..strokeJoin = StrokeJoin.round
    ..strokeWidth = thick
    ..maskFilter = blur;
  canvas
    ..save()
    ..translate(at.left + thick / 2, at.top + thick / 2);
  if (text == '9') {
    canvas
      ..translate(a, b)
      ..rotate(math.pi);
  }
  canvas
    ..drawPath(path, paint)
    ..restore();
}

/// Goes along [points] and rounds each corner by its radius in [radii].
void _bend(Path path, List<Offset> points, List<double> radii) {
  path.moveTo(points.first.dx, points.first.dy);
  for (var i = 1; i < points.length - 1; i++) {
    final at = points[i];
    final back = points[i - 1] - at;
    final on = points[i + 1] - at;
    final radius = math.min(radii[i - 1], math.min(back.distance, on.distance));
    if (radius <= 0) {
      path.lineTo(at.dx, at.dy);
      continue;
    }
    final angle = (back.direction - on.direction).abs();
    final cut =
        radius / math.tan((angle > math.pi ? 2 * math.pi - angle : angle) / 2);
    final from = at + back / back.distance * cut;
    final to = at + on / on.distance * cut;
    path
      ..lineTo(from.dx, from.dy)
      ..arcToPoint(
        to,
        radius: Radius.circular(radius),
        clockwise: back.dx * on.dy - back.dy * on.dx < 0,
      );
  }
  path.lineTo(points.last.dx, points.last.dy);
}

Path _strokes(String digit, double a, double b) {
  double turn(double from, double to) => math.min(a / 2, (to - from) / 2);
  final path = Path();
  switch (digit) {
    case '0':
      path.addRRect(
        RRect.fromLTRBR(0, 0, a, b, Radius.circular(math.min(a, b) / 2)),
      );
    case '1':
      path
        ..moveTo(a * .16, math.min(a * .4, b * .2))
        ..lineTo(a * .62, 0)
        ..lineTo(a * .62, b);
    case '2':
      final m = b * .5;
      final r = turn(0, m);
      final s = turn(m, b);
      _bend(
        path,
        [
          Offset(0, math.min(r * 1.15, m * .6)),
          Offset.zero,
          Offset(a, 0),
          Offset(a, m),
          Offset(0, m),
          Offset(0, b),
          Offset(a, b),
        ],
        [r, r, r, s, 0],
      );
    case '3':
      final m = b * .48;
      final r = turn(0, m);
      final s = turn(m, b);
      _bend(
        path,
        [
          Offset(0, math.min(r * 1.1, m * .55)),
          Offset.zero,
          Offset(a, 0),
          Offset(a, m),
          Offset(a * .36, m),
        ],
        [r, r, r],
      );
      _bend(
        path,
        [
          Offset(a * .36, m),
          Offset(a, m),
          Offset(a, b),
          Offset(0, b),
          Offset(0, b - math.min(s * 1.1, (b - m) * .55)),
        ],
        [s, s, s],
      );
    case '4':
      final m = b * .7;
      path
        ..moveTo(a * .62, 0)
        ..lineTo(0, m)
        ..lineTo(a, m)
        ..moveTo(a * .76, m - b * .24)
        ..lineTo(a * .76, b);
    case '5':
      final m = b * .42;
      final s = turn(m, b);
      _bend(
        path,
        [
          Offset(a * .92, 0),
          Offset(a * .06, 0),
          Offset(0, m + s * .1),
          Offset(a * .3, m),
          Offset(a, m),
          Offset(a, b),
          Offset(0, b),
          Offset(0, b - math.min(s * 1.05, (b - m) * .5)),
        ],
        [0, 0, 0, s, s, s],
      );
    case '6':
      final m = b * .43;
      final r = turn(0, m);
      final s = turn(m, b);
      _bend(
        path,
        [
          Offset(a, math.min(r * 1.1, m * .6)),
          Offset(a, 0),
          Offset.zero,
          Offset(0, b),
          Offset(a, b),
          Offset(a, m),
          Offset(0, m),
          Offset(0, m + s),
        ],
        [r, r, s, s, s, s],
      );
    case '7':
      path
        ..lineTo(a, 0)
        ..cubicTo(a * .9, b * .3, a * .36, b * .5, a * .34, b);
    case '8':
      final m = b * .47;
      path
        ..addRRect(
          RRect.fromLTRBR(
            a * .03,
            0,
            a * .97,
            m,
            Radius.circular(math.min(a * .47, m / 2)),
          ),
        )
        ..addRRect(RRect.fromLTRBR(0, m, a, b, Radius.circular(turn(m, b))));
  }
  return path;
}

/// Two cards that fall over, as on a clock beside a bed.
class LookFlipPainter extends CustomPainter {
  LookFlipPainter({
    required this.card,
    required this.digits,
    required this.change,
    required this.glyphs,
    required this.dye,
  }) : super(repaint: change);

  final LookCard card;
  final List<LookDigit> digits;
  final Animation<double> change;
  final LookGlyphs glyphs;
  final LookDye dye;

  bool get _light => card == LookCard.light;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final share = size.width / size.height;
    final row = share > 1.2;
    final cards = share < .3 ? 4 : 2;
    final gap = size.width * .05;
    final each = row
        ? Size((size.width - gap) / 2, size.height)
        : Size(size.width, (size.height - gap * (cards - 1)) / cards);
    for (var i = 0; i < cards; i++) {
      final shown = cards == 4 ? [digits[i]] : digits.sublist(i * 2, i * 2 + 2);
      final at = row
          ? Offset(i * (each.width + gap), 0)
          : Offset(0, i * (each.height + gap));
      _card(
        canvas,
        at & each,
        shown.map((digit) => digit.now).join(),
        shown.map((digit) => digit.before).join(),
      );
    }
  }

  void _card(Canvas canvas, Rect at, String now, String before) {
    final Rect(left: x, top: y, width: w, height: h) = at;
    final (top, low, ink) = switch (card) {
      LookCard.light => (
        const Color(0xFFFBF9F4),
        const Color(0xFFEEEBE2),
        const Color(0xFF1D1C1A),
      ),
      LookCard.color => (dye(.5, .13), dye(.43, .13), const Color(0xFFFFFDF8)),
      LookCard.dark => (
        const Color(0xFF2B2B2F),
        const Color(0xFF1D1D20),
        const Color(0xFFF4F1EA),
      ),
    };
    final radius = Radius.circular(math.min(w, h) * .1);
    final shape = RRect.fromRectAndRadius(at, radius);
    final mid = y + h / 2;
    final gap = math.max(1.0, h * .011);
    final one = now.length == 1 && w < h * .9;
    final wide = glyphs.of(one ? '0' : '00', ink, 100, 760).width / 100;
    final letters = math.min(h * .98, w * (one ? .86 : .9) / wide);

    void half(
      String text, {
      required bool upper,
      double fold = 1,
      double dark = 0,
    }) {
      canvas
        ..save()
        ..translate(0, mid)
        ..scale(1, fold)
        ..translate(0, -mid)
        ..clipRect(
          upper
              ? Rect.fromLTRB(x - 1, y - 1, x + w + 1, mid - gap / 2)
              : Rect.fromLTRB(x - 1, mid + gap / 2, x + w + 1, y + h + 1),
        )
        ..drawRRect(
          shape,
          Paint()
            ..shader = ui.Gradient.linear(
              Offset(0, upper ? y : mid),
              Offset(0, upper ? mid : y + h),
              [upper ? top : low, low],
            ),
        );
      glyphs.write(
        canvas,
        glyphs.of(text, ink, letters, 760),
        x + w / 2,
        mid + letters * .358,
      );
      final (from, to) = upper ? (mid - h * .2, mid) : (mid, mid + h * .16);
      final shade = _black.withValues(
        alpha: upper ? (_light ? .05 : .12) : (_light ? .1 : .26),
      );
      const none = Color(0x00000000);
      canvas.drawRRect(
        shape,
        Paint()
          ..shader = ui.Gradient.linear(
            Offset(0, from),
            Offset(0, to),
            upper ? [none, shade] : [shade, none],
          ),
      );
      if (upper) {
        canvas.drawRect(
          Rect.fromLTWH(
            x + radius.x,
            y,
            w - radius.x * 2,
            math.max(.6, h * .006),
          ),
          Paint()..color = _white.withValues(alpha: _light ? .6 : .1),
        );
      }
      if (dark > .01) {
        canvas.drawRRect(
          shape,
          Paint()..color = _black.withValues(alpha: dark),
        );
      }
      canvas.restore();
    }

    lookShadow(
      canvas,
      Path()..addRRect(shape),
      blur: h * .09,
      drop: h * .035,
      alpha: .34,
    );
    canvas
      ..drawRRect(shape, Paint()..color = low)
      ..drawRect(
        Rect.fromLTRB(x, mid - gap, x + w, mid + gap),
        Paint()
          ..color = _light ? const Color(0xFF8D897E) : const Color(0xFF08080A),
      );
    final t = change.value;
    final falls = t < 1 && now != before;
    half(now, upper: true);
    half(falls ? before : now, upper: false);
    if (falls) {
      // It falls faster and faster, and bounces a little where it lands.
      final way = t < .8
          ? math.pow(t / .8, 1.7).toDouble()
          : 1 - math.sin((t - .8) / .2 * math.pi) * .05;
      final fold = math.cos(way * math.pi);
      if (fold > 0) {
        half(
          before,
          upper: true,
          fold: math.max(.01, fold),
          dark: (1 - fold) * .4,
        );
      } else {
        half(
          now,
          upper: false,
          fold: math.max(.01, -fold),
          dark: (1 + fold) * .34,
        );
      }
    }
    // The axle at both sides.
    final pin = Paint()
      ..color = _light ? const Color(0xFFBDB9AD) : const Color(0xFF0D0D0F);
    final round = Radius.circular(3 * w / 180);
    canvas
      ..drawRRect(
        RRect.fromLTRBAndCorners(
          x,
          mid - h * .055,
          x + w * .028,
          mid + h * .055,
          topRight: round,
          bottomRight: round,
        ),
        pin,
      )
      ..drawRRect(
        RRect.fromLTRBAndCorners(
          x + w - w * .028,
          mid - h * .055,
          x + w,
          mid + h * .055,
          topLeft: round,
          bottomLeft: round,
        ),
        pin,
      );
  }

  @override
  bool shouldRepaint(LookFlipPainter old) =>
      old.card != card || !listEquals(old.digits, digits) || old.dye != dye;
}

/// Glass tubes with ten wires each, of which one glows.
class LookTubesPainter extends CustomPainter {
  LookTubesPainter({
    required this.glow,
    required this.digits,
    required this.change,
    required this.dye,
  }) : super(repaint: change);

  final LookGlow glow;
  final List<LookDigit> digits;
  final Animation<double> change;
  final LookDye dye;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final Size(width: w, height: h) = size;
    final row = w / h > 1.2;
    final gap = w * (row ? .024 : .055);
    final colon = row ? w * .075 : 0.0;
    final each = row
        ? Size((w - colon - gap * 4) / 4, h)
        : Size((w - gap) / 2, (h - gap) / 2);
    final warm = glow == LookGlow.warm;
    final hot = warm ? const Color(0xFFFF7A2A) : dye(.7, .19);
    final core = warm ? const Color(0xFFFFD9B0) : dye(.94, .05);
    for (final (i, digit) in digits.indexed) {
      final at = row
          ? Offset(i * (each.width + gap) + (i > 1 ? colon + gap : 0), 0)
          : Offset(
              (i % 2) * (each.width + gap),
              (i ~/ 2) * (each.height + gap),
            );
      _tube(canvas, at & each, digit, hot, core);
    }
    if (!row) return;
    for (final y in const [.4, .62]) {
      final at = Offset(2 * each.width + 2 * gap + colon / 2, h * y);
      canvas
        ..drawCircle(
          at,
          colon * .34,
          Paint()
            ..color = hot.withValues(alpha: .7)
            ..maskFilter = MaskFilter.blur(BlurStyle.normal, colon * .3),
        )
        ..drawCircle(at, colon * .17, Paint()..color = core);
    }
  }

  void _tube(Canvas canvas, Rect at, LookDigit digit, Color hot, Color core) {
    final Rect(left: x, top: y, width: w, height: h) = at;
    final base = y + h * .87;
    final top = y + h * .035;
    final radius = Radius.circular(w * .47);
    final glass = Path()
      ..moveTo(x + w * .03, base)
      ..lineTo(x + w * .03, top + radius.x)
      ..arcToPoint(Offset(x + w / 2, top), radius: radius)
      ..arcToPoint(Offset(x + w * .97, top + radius.x), radius: radius)
      ..lineTo(x + w * .97, base)
      ..close();
    final wires = Rect.fromLTWH(x + w * .19, y + h * .2, w * .62, h * .56);
    final wire = w * .042;
    Paint across(List<Color> colors, List<double> stops) => Paint()
      ..shader = ui.Gradient.linear(
        Offset(x, 0),
        Offset(x + w, 0),
        colors,
        stops,
      );

    canvas
      ..drawRRect(
        RRect.fromLTRBR(
          x + w * .45,
          y,
          x + w * .55,
          y + h * .06,
          Radius.circular(w * .05),
        ),
        Paint()..color = const Color(0xFF5B5552),
      )
      ..save()
      ..clipPath(glass)
      ..drawPath(
        glass,
        across(
          const [
            Color(0xFF3A3331),
            Color(0xFF1D1817),
            Color(0xFF151112),
            Color(0xFF1D1817),
            Color(0xFF413937),
          ],
          const [0, .1, .5, .9, 1],
        ),
      );
    // The grid in front of the wires.
    final grid = Path();
    for (var i = 1; i < 15; i++) {
      grid
        ..moveTo(x + w * i / 15, wires.top - h * .06)
        ..lineTo(x + w * i / 15, wires.bottom + h * .05);
    }
    for (var i = 0; i < 26; i++) {
      final row = wires.top - h * .06 + (wires.height + h * .11) * i / 25;
      grid
        ..moveTo(x + w * .08, row)
        ..lineTo(x + w * .92, row);
    }
    canvas.drawPath(
      grid,
      Paint()
        ..color = const Color(0x0BFFFFFF)
        ..style = PaintingStyle.stroke
        ..strokeWidth = math.max(.4, w * .006),
    );
    for (final other in const ['3', '8', '4', '6']) {
      drawLookStroke(canvas, other, wires, wire * .8, const Color(0x10FFC9A0));
    }

    void lit(String text, double light) {
      if (light < .02 || text.isEmpty) return;
      Color at(Color color, [double share = 1]) =>
          color.withValues(alpha: light * share);
      canvas.drawRect(
        Rect.fromLTWH(x, y, w, h),
        Paint()
          ..shader = ui.Gradient.radial(
            Offset(x + w / 2, y + h * .48),
            w * .85,
            [at(hot, .3), hot.withValues(alpha: 0)],
            const [.12, 1],
          ),
      );
      void glow(Canvas canvas) {
        for (final (thick, blur) in [(1.6, .12), (1.2, .035)]) {
          drawLookStroke(
            canvas,
            text,
            wires,
            wire * thick,
            at(hot),
            blur: MaskFilter.blur(BlurStyle.normal, w * blur),
          );
        }
      }

      if (light < 1) {
        glow(canvas);
      } else {
        final corner = Offset(x, y);
        final reach = wires.inflate(w * .42);
        StillDrawings.draw(
          canvas,
          ('tube', text, hot, w, h),
          reach.shift(-corner),
          (canvas) => glow(canvas..translate(-x, -y)),
          // Three pixels for the narrower blur.
          detail: 3 / (w * .035),
          at: reach,
        );
      }
      drawLookStroke(canvas, text, wires, wire * 1.4, at(hot));
      drawLookStroke(canvas, text, wires, wire * .8, at(core));
    }

    final t = change.value;
    if (t < 1 && digit.changes) {
      lit(digit.before, (1 - t * 3).clamp(0, 1));
      // The next wire stutters before it holds.
      final steady = t > .72 || math.sin(t * 60) > -.4;
      lit(
        digit.now,
        t > .3 ? ((t - .3) * 2.4).clamp(0.0, 1.0) * (steady ? 1 : .35) : 0,
      );
    } else {
      lit(digit.now, 1);
    }
    Color shine(double alpha) => _white.withValues(alpha: alpha);
    canvas
      ..drawRect(
        Rect.fromLTRB(x, top + radius.x * .55, x + w, y + h),
        across(
          [
            shine(0),
            shine(.3),
            shine(.05),
            shine(0),
            shine(0),
            shine(.16),
            shine(0),
          ],
          const [.06, .13, .2, .28, .86, .92, .96],
        ),
      )
      ..save()
      ..translate(x + w * .36, top + radius.x * .42)
      ..rotate(-.5)
      ..drawOval(
        Rect.fromCenter(center: Offset.zero, width: w * .34, height: w * .11),
        Paint()..color = shine(.15),
      )
      ..restore()
      ..restore();

    // The socket it stands in, with a little of the light on its rim.
    canvas
      ..drawRRect(
        RRect.fromLTRBAndCorners(
          x,
          base - h * .012,
          x + w,
          base + h * .13,
          topLeft: Radius.circular(w * .05),
          topRight: Radius.circular(w * .05),
          bottomLeft: Radius.circular(w * .09),
          bottomRight: Radius.circular(w * .09),
        ),
        across(
          const [
            Color(0xFF0D0C0D),
            Color(0xFF4A4646),
            Color(0xFF242122),
            Color(0xFF151314),
            Color(0xFF383435),
            Color(0xFF0D0C0D),
          ],
          const [0, .16, .3, .8, .93, 1],
        ),
      )
      ..drawRect(
        Rect.fromLTWH(
          x + w * .02,
          base - h * .012,
          w * .96,
          math.max(.5, h * .005),
        ),
        Paint()..color = shine(.12),
      )
      ..drawRect(
        Rect.fromLTWH(x + w * .14, base - h * .012, w * .72, h * .012),
        Paint()..color = hot.withValues(alpha: .22),
      );
  }

  @override
  bool shouldRepaint(LookTubesPainter old) =>
      old.glow != glow || !listEquals(old.digits, digits) || old.dye != dye;
}

/// Where a clock with hands lies over the cover: whether its middle does, and
/// whether its marks stand out past it.
typedef LookDialOn = ({bool cover, bool past});

/// Hour, minute and second hands. On a record they take the light ink that
/// shows on it.
class LookHandsPainter extends CustomPainter {
  LookHandsPainter({
    required this.dial,
    required this.time,
    required this.glyphs,
    required this.strong,
    required this.ink,
    required this.page,
    required this.on,
    required this.swings,
    super.repaint,
  });

  final LookDial dial;
  final DateTime Function() time;
  final LookGlyphs glyphs;
  final Color strong;
  final Color ink;
  final Color page;
  final LookDialOn on;

  /// Whether the second hand swings a little past where it stops.
  final bool swings;

  static const _onCover = Color(0xFFFAF7F1);

  @override
  void paint(Canvas canvas, Size size) {
    final radius = size.shortestSide / 2;
    if (radius <= 0) return;
    final middle = size.center(Offset.zero);
    final hands = on.cover ? _onCover : ink;
    final rim = on.past ? ink : hands;
    // The second hand keeps the page's color where it shows on a cover.
    final (lightness, _, _) = oklabOf(strong);
    final accent = on.cover && lightness < .6
        ? Color.lerp(strong, _onCover, .55)!
        : strong;
    canvas
      ..save()
      ..translate(middle.dx, middle.dy);
    _marks(canvas, radius, rim);

    void hand(
      double turn,
      double length,
      double tail,
      double wide,
      Color color,
    ) {
      final shape = RRect.fromLTRBR(
        -wide / 2,
        -length,
        wide / 2,
        tail,
        Radius.circular(wide / 2),
      );
      canvas
        ..save()
        ..rotate(turn * 2 * math.pi);
      if (on.cover) {
        canvas.drawRRect(
          shape,
          Paint()
            ..color = _black.withValues(alpha: .5)
            ..maskFilter = MaskFilter.blur(BlurStyle.normal, radius * .025),
        );
      }
      canvas
        ..drawRRect(shape, Paint()..color = color)
        ..restore();
    }

    final now = time();
    final part = now.microsecond / 1e6 + now.millisecond / 1000;
    final seconds = !swings
        ? now.second.toDouble()
        : now.second - math.exp(-part * 16) * math.cos(part * 34);
    final minutes = now.minute + now.second / 60;
    hand(
      (now.hour % 12 + minutes / 60) / 12,
      radius * .5,
      radius * .1,
      radius * .085,
      hands,
    );
    hand(minutes / 60, radius * .8, radius * .1, radius * .06, hands);
    hand(seconds / 60, radius * .86, radius * .18, radius * .018, accent);
    canvas
      ..drawCircle(Offset.zero, radius * .058, Paint()..color = accent)
      ..drawCircle(
        Offset.zero,
        radius * .02,
        Paint()..color = on.cover ? const Color(0xFF17161A) : page,
      )
      ..restore();
  }

  void _marks(Canvas canvas, double radius, Color rim) {
    if (dial == LookDial.only) return;
    final numbers = dial == LookDial.numbers;
    final count = numbers ? 12 : 60;
    for (var i = 0; i < count; i++) {
      final angle = i / count * 2 * math.pi;
      final way = Offset(math.sin(angle), -math.cos(angle));
      if (numbers) {
        final letters = radius * .17;
        final at = way * radius * .89;
        glyphs.write(
          canvas,
          glyphs.of('${i == 0 ? 12 : i}', rim, letters, 700, round: true),
          at.dx,
          at.dy + letters * .36,
        );
        continue;
      }
      final hour = i % 5 == 0;
      canvas.drawLine(
        way * radius * (hour ? .905 : .955),
        way * radius * .975,
        Paint()
          ..color = hour ? rim : rim.withValues(alpha: .3)
          ..strokeCap = StrokeCap.round
          ..strokeWidth = radius * .05 * (hour ? .82 : .3),
      );
    }
  }

  @override
  bool shouldRepaint(LookHandsPainter old) => true;
}

/// The sheet of a calendar with the month, the day and its name.
class LookSheetPainter extends CustomPainter {
  LookSheetPainter({
    required this.month,
    required this.day,
    required this.name,
    required this.glyphs,
    required this.dye,
  });

  final String month;
  final String day;
  final String name;
  final LookGlyphs glyphs;
  final LookDye dye;

  @override
  void paint(Canvas canvas, Size size) {
    final Size(width: w, height: h) = size;
    if (size.isEmpty) return;
    final corner = Radius.circular(w * .07);
    RRect sheet(double height) => RRect.fromLTRBR(0, 0, w, height, corner);
    lookShadow(
      canvas,
      Path()..addRRect(sheet(h)),
      blur: w * .1,
      drop: w * .04,
      alpha: .3,
    );
    // The sheets below stand out under the one on top.
    canvas
      ..drawRRect(sheet(h), Paint()..color = const Color(0xFFE8E4DA))
      ..drawRRect(sheet(h * .985), Paint()..color = const Color(0xFFF3F0E7))
      ..drawRRect(sheet(h * .965), Paint()..color = const Color(0xFFFDFBF6))
      ..drawRRect(
        RRect.fromLTRBAndCorners(
          0,
          0,
          w,
          h * .25,
          topLeft: corner,
          topRight: corner,
        ),
        Paint()..color = dye(.52, .17),
      );
    void write(String text, Color color, double size, double weight, double y) {
      var letters = size;
      final wide = glyphs.of(text, color, letters, weight).width;
      if (wide > w * .88) letters *= w * .88 / wide;
      glyphs.write(canvas, glyphs.of(text, color, letters, weight), w / 2, y);
    }

    write(month, const Color(0xFFFFFDF8), w * .145, 760, h * .175);
    write(day, const Color(0xFF1D1C1A), w * .52, 760, h * .7);
    write(name, const Color(0xFF6B675F), w * .125, 560, h * .87);
    for (final x in const [.28, .72]) {
      canvas.drawCircle(
        Offset(w * x, h * .035),
        w * .022,
        Paint()..color = const Color(0x3D000000),
      );
    }
  }

  @override
  bool shouldRepaint(LookSheetPainter old) =>
      old.month != month ||
      old.day != day ||
      old.name != name ||
      old.dye != dye;
}
