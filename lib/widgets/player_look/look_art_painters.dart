import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:mornye/models/player_look.dart';
import 'package:mornye/services/look_textures.dart';
import 'package:mornye/theme/look_colors.dart';
import 'package:mornye/utils/still_drawings.dart';

const _white = Color(0xFFFFFFFF);
const _black = Color(0xFF000000);

Color _light(double alpha) => _white.withValues(alpha: alpha);
Color _dark(double alpha) => _black.withValues(alpha: alpha);

Paint _fill(Color color) => Paint()..color = color;
Paint _stroke(Color color, double width) => Paint()
  ..color = color
  ..style = PaintingStyle.stroke
  ..strokeWidth = width;

/// The shadow of [path], as soft as [blur] and [drop] below it.
void lookShadow(
  Canvas canvas,
  Path path, {
  required double blur,
  required double drop,
  required double alpha,
}) => canvas.drawPath(
  path.shift(Offset(0, drop)),
  Paint()
    ..color = _dark(alpha)
    ..maskFilter = MaskFilter.blur(BlurStyle.normal, blur / 2),
);

Path lookRound(double x, double y, double w, double h, double radius) =>
    Path()
      ..addRRect(RRect.fromLTRBR(x, y, x + w, y + h, Radius.circular(radius)));

Path _circle(Offset at, double radius) =>
    Path()..addOval(Rect.fromCircle(center: at, radius: radius));

void _texture(
  Canvas canvas,
  LookTexture texture,
  Rect at, {
  BlendMode blend = BlendMode.srcOver,
  double alpha = 1,
}) {
  final image = LookTextures.of(texture);
  if (image == null) return;
  canvas.drawImageRect(
    image,
    Offset.zero & Size(image.width + 0.0, image.height + 0.0),
    at,
    Paint()
      ..color = _light(alpha)
      ..blendMode = blend
      ..filterQuality = FilterQuality.medium,
  );
}

/// The grain of paper or plastic over [path].
void lookGrain(Canvas canvas, Path path) {
  final image = LookTextures.of(LookTexture.grain);
  if (image == null) return;
  canvas.drawPath(
    path,
    Paint()
      ..blendMode = BlendMode.overlay
      ..shader = ui.ImageShader(
        image,
        TileMode.repeated,
        TileMode.repeated,
        Matrix4.identity().storage,
      ),
  );
}

/// A record as light finds it, under its label ([over] false) and over it.
/// The light stays still while the label turns.
class LookVinylPainter extends CustomPainter {
  LookVinylPainter({
    required this.finish,
    required this.dye,
    required this.page,
    required this.label,
    required this.over,
  }) : super(repaint: LookTextures.ready);

  final LookFinish finish;
  final LookDye dye;

  /// What shows through the hole.
  final Color page;

  /// The label's radius for a record of 1.
  final double label;
  final bool over;

  @override
  void paint(Canvas canvas, Size size) {
    final r = size.width / 2;
    final at = Offset(r, r);
    final all = Rect.fromCircle(center: at, radius: r);
    void ring(double radius, double width, Color color) =>
        canvas.drawCircle(at, r * radius, _stroke(color, width));
    void gaps(double width, Color color) {
      for (final gap in lookRecordGaps) {
        ring(gap, r * width, color);
      }
    }

    void lit(double alpha) => _texture(
      canvas,
      LookTexture.vinyl,
      all,
      blend: BlendMode.screen,
      alpha: alpha,
    );

    if (over) {
      if (finish == LookFinish.picture) {
        gaps(.008, _dark(.13));
        lit(.62);
        ring(.985, r * .02, _dark(.12));
      } else {
        ring(
          label,
          math.max(.6, r * .006),
          _dark(finish == LookFinish.black ? .6 : .27),
        );
      }
      canvas.drawCircle(at, r * .023, _fill(page));
      ring(.026, math.max(.5, r * .005), _light(.4));
      return;
    }
    if (finish == LookFinish.clear) {
      canvas.drawCircle(
        at.translate(0, r * .05),
        r * .985,
        _stroke(_dark(.3), r * .03)
          ..maskFilter = MaskFilter.blur(BlurStyle.normal, r * .05),
      );
      canvas.drawCircle(at, r * .995, _fill(dye(.74, .07, .36)));
      lit(.85);
      gaps(.006, _light(.19));
      ring(.985, r * .018, _light(.3));
      return;
    }
    lookShadow(
      canvas,
      _circle(at, r * .995),
      blur: r * .12,
      drop: r * .04,
      alpha: .34,
    );
    canvas.drawCircle(
      at,
      r * .995,
      _fill(
        finish == LookFinish.color ? dye(.56, .17) : const Color(0xFF0C0C0D),
      ),
    );
    if (finish == LookFinish.color) {
      gaps(.008, _dark(.13));
      lit(.8);
      ring(.985, r * .02, _dark(.12));
    } else if (finish == LookFinish.black) {
      _texture(canvas, LookTexture.vinyl, all);
    }
  }

  @override
  bool shouldRepaint(LookVinylPainter old) =>
      old.finish != finish ||
      old.dye != dye ||
      old.page != page ||
      old.label != label ||
      old.over != over;
}

/// A CD, under its print ([over] false) and over it. [silver] has none and
/// shows the mirror.
class LookCdPainter extends CustomPainter {
  LookCdPainter({required this.silver, required this.dark, required this.over})
    : super(repaint: LookTextures.ready);

  final bool silver;
  final bool dark;
  final bool over;

  /// Where the print begins, for a disc of 1.
  static const inner = .325;
  static const outer = .985;

  static Path band(Offset at, double from, double to) => Path()
    ..fillType = PathFillType.evenOdd
    ..addOval(Rect.fromCircle(center: at, radius: to))
    ..addOval(Rect.fromCircle(center: at, radius: from));

  @override
  void paint(Canvas canvas, Size size) {
    final r = size.width / 2;
    final at = Offset(r, r);
    final all = Rect.fromCircle(center: at, radius: r);
    if (!over) {
      // For a radius of 100, whatever the size.
      const reach = Rect.fromLTRB(-120, -120, 120, 122);
      StillDrawings.draw(
        canvas,
        'cd shadow',
        reach,
        (canvas) => lookShadow(
          canvas,
          band(Offset.zero, 21, 99),
          blur: 10,
          drop: 3,
          alpha: .3,
        ),
        detail: 1,
        at: Rect.fromLTRB(
          at.dx + reach.left * r / 100,
          at.dy + reach.top * r / 100,
          at.dx + reach.right * r / 100,
          at.dy + reach.bottom * r / 100,
        ),
      );
      canvas.drawPath(
        band(at, r * .21, r * .987),
        _fill(const Color(0xFF999999)),
      );
      if (silver) _texture(canvas, LookTexture.mirror, all);
      return;
    }
    canvas
      ..drawPath(band(at, r * .21, r * inner), _fill(const Color(0xFFB4B7BD)))
      ..drawPath(
        band(at, r * .13, r * .21),
        _fill(dark ? _light(.17) : _dark(.12)),
      );
    _texture(canvas, LookTexture.sheen, all);
    final w = math.max(.5, r * .006);
    void ring(double radius, double width, Color color) =>
        canvas.drawCircle(at, r * radius, _stroke(color, width));
    ring(.987, w * 1.4, _light(.4));
    ring(inner, w, _dark(.2));
    ring(.262, w * .7, _dark(.13));
    ring(.21, w, _light(.53));
    ring(.168, w * .8, _light(.33));
    ring(.132, w, _light(.47));
  }

  @override
  bool shouldRepaint(LookCdPainter old) =>
      old.silver != silver || old.dark != dark || old.over != over;
}

/// Clips to the printed band of a CD.
class LookCdClipper extends CustomClipper<Path> {
  const LookCdClipper();

  @override
  Path getClip(Size size) {
    final r = size.width / 2;
    return LookCdPainter.band(
      Offset(r, r),
      r * LookCdPainter.inner,
      r * LookCdPainter.outer,
    );
  }

  @override
  bool shouldReclip(LookCdClipper oldClipper) => false;
}

/// Where a turntable's arm stands, for a deck of width 1.
abstract final class LookArm {
  static const pivot = Offset(.935, .085);
  static const radius = .47;
  static const middle = Offset(radius, 1 - radius);
  static const length = .6;

  /// How far from the middle the needle is at the song's start and end.
  static const first = .437;
  static const last = .2;

  static double get _reach => (pivot - middle).distance;

  /// The arm's direction with the needle at [place] of the song, [on] the
  /// record or beside it.
  static double angle(double place, double on) {
    final rho = first + (last - first) * place;
    final d = _reach;
    final onto = math.acos(
      ((d * d + length * length - rho * rho) / (2 * d * length)).clamp(-1, 1),
    );
    final turn = .92 + (onto - .92) * on;
    return (middle - pivot).direction - turn;
  }

  static Offset needle(double place, double on) =>
      pivot + Offset.fromDirection(angle(place, on), length - .01);

  /// The song's place for a finger at [at].
  static double placeOf(Offset at) =>
      ((first - (at - middle).distance) / (first - last)).clamp(0.0, 1.0);
}

class LookArmPainter extends CustomPainter {
  LookArmPainter({required this.place, required this.on, required this.accent})
    : super(repaint: Listenable.merge([place, on]));

  final ValueListenable<double> place;
  final Animation<double> on;
  final Color accent;

  @override
  void paint(Canvas canvas, Size size) {
    final s = size.width;
    final u = s / 100;
    final resting = 1 - on.value;
    final up = resting * 1.2 * u;
    final angle = LookArm.angle(place.value, on.value);
    final at = LookArm.pivot * s;
    canvas
      ..save()
      ..translate(at.dx + 1.1 * u + up, at.dy + 1.9 * u + up)
      ..rotate(angle);
    _arm(canvas, u, shadow: true);
    canvas
      ..restore()
      ..save()
      ..translate(at.dx, at.dy);
    lookShadow(
      canvas,
      _circle(Offset.zero, 5.6 * u),
      blur: 3 * u,
      drop: u,
      alpha: .4,
    );
    canvas
      ..drawCircle(Offset.zero, 5.6 * u, _fill(const Color(0xFF303236)))
      ..drawCircle(Offset.zero, 5.3 * u, _stroke(_light(.2), .35 * u))
      ..drawCircle(Offset.zero, 3.5 * u, _fill(const Color(0xFF1A1B1D)))
      ..rotate(angle);
    _arm(canvas, u, shadow: false);
    canvas
      ..drawCircle(Offset.zero, 2.1 * u, _fill(const Color(0xFFC3C6CB)))
      ..drawCircle(
        Offset(-.3 * u, -.3 * u),
        1.2 * u,
        _fill(const Color(0xFFECEEF0)),
      )
      ..restore();
  }

  void _arm(Canvas canvas, double u, {required bool shadow}) {
    const length = LookArm.length * 100;
    final dark = _dark(.28);
    void tube(double width, Color color, [double across = 0]) =>
        canvas.drawLine(
          Offset(-9 * u, across * u),
          Offset((length - 6) * u, across * u),
          _stroke(color, width * u)..strokeCap = StrokeCap.round,
        );
    void box(double x, double y, double w, double h, double r, Color color) =>
        canvas.drawPath(
          lookRound(x * u, y * u, w * u, h * u, r * u),
          _fill(color),
        );

    if (shadow) {
      tube(1.7, dark);
    } else {
      tube(1.75, const Color(0xFF5D6066));
      tube(1.25, const Color(0xFFB9BCC2));
      tube(.4, const Color(0xFFF4F5F7), -.22);
    }
    canvas
      ..save()
      ..translate((length - 6.4) * u, 0)
      ..rotate(.36);
    box(0, -1.7, 9, 3.4, .7, shadow ? dark : const Color(0xFF17181A));
    if (!shadow) {
      box(.5, -1.35, 8, .35, .1, _light(.2));
      box(6.6, -1.7, 1.1, 3.4, 0, accent);
      canvas.drawPath(
        Path()
          ..moveTo(5.2 * u, -1.6 * u)
          ..quadraticBezierTo(6 * u, -3.6 * u, 8.4 * u, -3.9 * u),
        _stroke(const Color(0xFFC8CBD0), .5 * u),
      );
    }
    canvas.restore();
    box(-14.5, -2.6, 6.4, 5.2, .9, shadow ? dark : const Color(0xFF26282B));
    if (!shadow) {
      box(-14.5, -1.9, 6.4, .5, 0, _light(.2));
      box(-9.4, -2.6, .6, 5.2, 0, const Color(0xFFB9BCC2));
    }
  }

  @override
  bool shouldRepaint(LookArmPainter old) =>
      old.place != place || old.on != on || old.accent != accent;
}

/// The sleeve's shadow on the record that comes out of it, and its spine.
class LookSleevePainter extends CustomPainter {
  const LookSleevePainter();

  @override
  void paint(Canvas canvas, Size size) {
    final h = size.height;
    final line = math.max(.6, h * .00375);
    canvas
      ..drawRect(
        Rect.fromLTWH(size.width - line, 0, line, h),
        _fill(_dark(.33)),
      )
      ..drawRect(
        Rect.fromLTWH(size.width - line * 2.1, 0, line, h),
        _fill(_light(.2)),
      );
  }

  @override
  bool shouldRepaint(LookSleevePainter old) => false;
}

/// Only a clear cassette shows the tape behind the label as well as
/// through the window. The label, foot and screws never move.
enum LookTapeLayer { backing, shell, window }

/// A compact cassette in its real measure, 100 by 63.7.
class LookTapePainter extends CustomPainter {
  LookTapePainter({
    required this.finish,
    required this.dye,
    required this.place,
    required this.turn,
    required this.title,
    required this.artist,
    required this.length,
    required this.fontFamily,
    required this.layer,
  }) : super(
         repaint: switch (layer) {
           LookTapeLayer.backing => place,
           LookTapeLayer.shell =>
             finish == LookFinish.tapeClear ? null : LookTextures.ready,
           LookTapeLayer.window => Listenable.merge([place, turn]),
         },
       );

  final LookFinish finish;
  final LookDye dye;
  final ValueListenable<double> place;

  /// The reels' angle.
  final ValueListenable<double> turn;
  final String title;
  final String artist;
  final String length;
  final String? fontFamily;
  final LookTapeLayer layer;

  static const tall = 63.7;

  /// The cover's strip on the label.
  static const strip = Rect.fromLTWH(6, 16.6, 88, 29.4);
  static const _window = Rect.fromLTWH(19.5, 19.6, 61, 19);
  static const _reels = [29.2, 70.8];

  Color _tone(double lightness, double chroma) => switch (finish) {
    LookFinish.tapeClear => dye(
      .62 + lightness * .6,
      .03,
      (.16 + (lightness - .31).abs() * 1.6).clamp(0, 1),
    ),
    LookFinish.tapeCream => dye(.9 - (lightness - .31).abs() * .75, .022),
    LookFinish.tapeColor => dye(.5 + (lightness - .31) * 1.1, .135),
    _ => dye(lightness, chroma),
  };

  /// How much tape is on either reel.
  double _pack(int reel, double most, double least) {
    final heard = reel == 0 ? place.value : 1 - place.value;
    return math.sqrt(most + (least - most) * heard);
  }

  @override
  void paint(Canvas canvas, Size size) {
    final big = size.width > 170;
    canvas.scale(size.width / 100);
    switch (layer) {
      case LookTapeLayer.backing:
        _backing(canvas);
      case LookTapeLayer.shell:
        _shell(canvas, big);
        _details(canvas, big);
      case LookTapeLayer.window:
        _front(canvas, big);
    }
  }

  void _backing(Canvas canvas) {
    StillDrawings.draw(
      canvas,
      'clear tape shadow',
      const Rect.fromLTRB(-9, -7, 109, tall + 11),
      (canvas) => canvas.drawPath(
        lookRound(.6, 2.6, 98.8, tall - 1.2, 2.4),
        _stroke(_dark(.28), 1.6)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 2.5),
      ),
      detail: 2,
    );
    canvas.drawPath(lookRound(0, 0, 100, tall, 2.6), _fill(dye(.85, .03, .2)));
    for (final (i, x) in _reels.indexed) {
      canvas.drawCircle(
        Offset(x, 29.1),
        _pack(i, 595, 121),
        _fill(const Color(0xB0241A15)),
      );
    }
  }

  void _shell(Canvas canvas, bool big) {
    if (finish != LookFinish.tapeClear) {
      final shape = lookRound(0, 0, 100, tall, 2.6);
      lookShadow(canvas, shape, blur: 5, drop: 1.6, alpha: .34);
      canvas.drawPath(shape, _fill(_tone(.31, .035)));
      if (big) lookGrain(canvas, shape);
    }
    canvas
      ..drawPath(
        lookRound(.35, .35, 99.3, tall - .7, 2.3),
        _stroke(_tone(.5, .035), .35),
      )
      ..drawPath(
        lookRound(1.6, 1.6, 96.8, tall - 3.2, 1.6),
        _fill(_tone(.285, .035)),
      );
    final label = lookRound(6, 5, 88, 41, 1.6);
    lookShadow(canvas, label, blur: .8, drop: .2, alpha: .4);
    canvas.drawPath(label, _fill(const Color(0xFFF3EFE6)));
    if (!big) return;
    void write(
      String text,
      double x,
      double baseline,
      double size,
      FontWeight weight,
      Color color, {
      double? width,
      bool end = false,
    }) {
      final painter = TextPainter(
        text: TextSpan(
          text: text,
          style: TextStyle(
            fontFamily: fontFamily,
            fontSize: size,
            fontWeight: weight,
            color: color,
          ),
        ),
        textDirection: TextDirection.ltr,
        maxLines: 1,
        ellipsis: '…',
      )..layout(maxWidth: width ?? double.infinity);
      painter.paint(
        canvas,
        Offset(
          end ? x - painter.width : x,
          baseline -
              painter.computeDistanceToActualBaseline(TextBaseline.alphabetic),
        ),
      );
      painter.dispose();
    }

    const ink = Color(0xFF1B1A18);
    const soft = Color(0xFF5D584F);
    write(title, 15.5, 10.4, 4.5, FontWeight.w600, ink, width: 58);
    write(artist, 15.5, 14.2, 2.9, FontWeight.w500, soft, width: 58);
    write('A', 9.2, 13, 6.4, FontWeight.w800, ink);
    write(length, 91, 10.4, 3, FontWeight.w500, soft, end: true);
  }

  void _front(Canvas canvas, bool big) {
    const middle = 29.1;
    final window = RRect.fromRectAndRadius(_window, const Radius.circular(9.5));
    if (big) {
      canvas.drawRect(const Rect.fromLTWH(6, 16.2, 88, .4), _fill(_dark(.13)));
    }
    canvas
      ..drawRRect(window.inflate(1), _fill(_tone(.24, .03)))
      ..save()
      ..clipRRect(window)
      ..drawRect(_window, _fill(_tone(.38, .02)))
      ..drawRect(
        Rect.fromLTWH(44, _window.top, 12, _window.height),
        _fill(_tone(.44, .02)),
      );
    for (final (i, x) in _reels.indexed) {
      final pack = _pack(i, 595.4, 121);
      canvas.drawCircle(
        Offset(x, middle),
        pack,
        _fill(const Color(0xFF241A15)),
      );
      for (var ring = 0; ring < 3; ring++) {
        canvas.drawCircle(
          Offset(x, middle),
          11 + (pack - 11) * (ring + .7) / 3.2,
          _stroke(_light(.07), .16),
        );
      }
      canvas.drawCircle(
        Offset(x, middle),
        pack - .15,
        _stroke(_light(.18), .3),
      );
    }
    canvas.restore();
    const hub = Color(0xFFECEAE4);
    final tooth = lookRound(-.75, -5.5, 1.5, 2.3, .35);
    final plastic = _fill(hub);
    for (final (i, x) in _reels.indexed) {
      canvas
        ..save()
        ..translate(x, middle)
        ..drawCircle(Offset.zero, 7.6, plastic)
        ..drawCircle(Offset.zero, 7.4, _stroke(_dark(.2), .3))
        ..drawCircle(Offset.zero, 5.2, _fill(_tone(.2, .02)))
        ..rotate(-turn.value + i * .3);
      for (var j = 0; j < 6; j++) {
        canvas
          ..rotate(math.pi / 3)
          ..drawPath(tooth, plastic);
      }
      canvas.restore();
    }
    // A streak of light on the window.
    canvas
      ..save()
      ..clipRRect(window)
      ..drawPath(
        Path()..addPolygon([
          Offset(_window.left + 34, _window.top),
          Offset(_window.left + 41, _window.top),
          Offset(_window.left + 33, _window.bottom),
          Offset(_window.left + 26, _window.bottom),
        ], true),
        _fill(_light(.06)),
      )
      ..restore();
  }

  void _details(Canvas canvas, bool big) {
    final foot = Path()
      ..addPolygon(const [
        Offset(21.5, tall - .5),
        Offset(25, 49.4),
        Offset(75, 49.4),
        Offset(78.5, tall - .5),
      ], true);
    canvas
      ..drawPath(foot, _fill(_tone(.345, .035)))
      ..drawPath(foot, _stroke(_tone(.46, .035), .3));
    final hole = switch (finish) {
      LookFinish.tapeClear => _dark(.33),
      LookFinish.tapeCream => const Color(0xFF6D675C),
      _ => _tone(.15, .02),
    };
    for (final (x, y, r) in const [
      (34.0, 58.6, 1.9),
      (66.0, 58.6, 1.9),
      (43.5, 57.0, 1.15),
      (56.5, 57.0, 1.15),
    ]) {
      canvas
        ..drawCircle(Offset(x, y), r, _fill(hole))
        ..drawCircle(Offset(x, y), r, _stroke(_tone(.46, .03), .22));
    }
    for (final (x, y) in const [
      (3.9, 3.9),
      (96.1, 3.9),
      (3.9, tall - 3.9),
      (96.1, tall - 3.9),
      (50.0, 52.6),
    ]) {
      canvas
        ..drawCircle(Offset(x, y), 1.25, _fill(_tone(.22, .02)))
        ..drawCircle(Offset(x, y), 1.25, _stroke(_tone(.48, .02), .2));
      if (!big) continue;
      final slot = _stroke(_tone(.5, .02), .32);
      canvas
        ..drawLine(Offset(x - .7, y - .4), Offset(x + .7, y + .4), slot)
        ..drawLine(Offset(x + .4, y - .7), Offset(x - .4, y + .7), slot);
    }
  }

  @override
  bool shouldRepaint(LookTapePainter old) =>
      old.finish != finish ||
      old.dye != dye ||
      old.place != place ||
      old.turn != turn ||
      old.title != title ||
      old.artist != artist ||
      old.length != length ||
      old.fontFamily != fontFamily ||
      old.layer != layer;
}

/// Photo paper around a cover.
class LookPaperPainter extends CustomPainter {
  LookPaperPainter({this.color = const Color(0xFFF6F3EC)})
    : super(repaint: LookTextures.ready);

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final s = size.width;
    final shape = lookRound(0, 0, s, size.height, s * .008);
    lookShadow(canvas, shape, blur: s * .05, drop: s * .014, alpha: .3);
    canvas.drawPath(shape, _fill(color));
    lookGrain(canvas, shape);
  }

  @override
  bool shouldRepaint(LookPaperPainter old) => old.color != color;
}
