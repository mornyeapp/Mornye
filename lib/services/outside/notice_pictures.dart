import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';
import 'package:mornye/models/outside_look.dart';
import 'package:mornye/screens/onboarding/onboarding_shapes.dart';
import 'package:mornye/services/cover_files.dart';
import 'package:mornye/services/outside/notice.dart';
import 'package:mornye/utils/logger.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

/// The app's color where there is no cover to take one from.
const outsideBrand = Color(0xff0b5a60);

/// A cover loaded to be drawn outside the app, with its average color.
typedef OutsideCover = ({ui.Image? image, Color color});

/// The colors of a dark card in one hue.
typedef OutsideTones = ({
  Color card,
  Color on,
  Color soft,
  Color accent,
  Color onAccent,
  Color tonal,
  Color onTonal,
});

OutsideTones outsideTones(Color seed) {
  final hsl = HSLColor.fromColor(seed);
  Color tone(double most, double lightness, [double least = 0]) => hsl
      .withSaturation(math.max(least, math.min(hsl.saturation, most)))
      .withLightness(lightness)
      .toColor();
  // A gray cover keeps a gray card, a faint one gets a little more color.
  final least = hsl.saturation < .08 ? 0.0 : .3;
  return (
    card: tone(.4, .17),
    on: tone(.3, .95),
    soft: tone(.22, .77),
    accent: tone(.75, .8, least),
    onAccent: tone(.55, .15),
    tonal: tone(.38, .28),
    onTonal: tone(.4, .92),
  );
}

/// The outline of a cover at a place; [soft] is its own among soft shapes.
Path outsideOutline(
  OutsideShape shape,
  SoftShape soft,
  Offset center,
  double radius,
) => switch (shape) {
  OutsideShape.shapes => placePath(soft.path, center.dx, center.dy, radius),
  OutsideShape.circle =>
    Path()..addOval(Rect.fromCircle(center: center, radius: radius * .96)),
  OutsideShape.rounded =>
    Path()..addRRect(
      RRect.fromRectAndRadius(
        Rect.fromCircle(center: center, radius: radius * .92),
        Radius.circular(radius * .4),
      ),
    ),
};

void paintOutsideCover(
  Canvas canvas,
  OutsideCover? cover,
  Path outline,
  Offset center,
  double radius, {
  double opacity = 1,
}) {
  final area = Rect.fromCircle(center: center, radius: radius);
  canvas
    ..save()
    ..clipPath(outline);
  if (cover?.image case final image?) {
    paintImage(
      canvas: canvas,
      rect: area,
      image: image,
      fit: BoxFit.cover,
      opacity: opacity,
      filterQuality: FilterQuality.medium,
    );
  } else {
    final tones = outsideTones(cover?.color ?? outsideBrand);
    canvas.drawRect(
      area,
      Paint()..color = tones.tonal.withValues(alpha: opacity),
    );
    paintOutsideIcon(
      canvas,
      Icons.music_note_rounded,
      center,
      radius * .9,
      tones.onTonal.withValues(alpha: opacity),
    );
  }
  canvas.restore();
}

void paintOutsideIcon(
  Canvas canvas,
  IconData icon,
  Offset center,
  double size,
  Color color,
) => _paintText(
  canvas,
  String.fromCharCode(icon.codePoint),
  center,
  TextStyle(
    fontFamily: icon.fontFamily,
    package: icon.fontPackage,
    fontSize: size,
    color: color,
  ),
);

void _paintText(Canvas canvas, String text, Offset center, TextStyle style) {
  final painter = TextPainter(
    text: TextSpan(text: text, style: style),
    textDirection: TextDirection.ltr,
  )..layout();
  painter.paint(canvas, center - Offset(painter.width / 2, painter.height / 2));
  painter.dispose();
}

/// The pictures of notices for the systems that only take finished ones;
/// Android draws the same itself (NoticePictures there).
abstract final class NoticePictures {
  static final _log = AppLogger('NoticePictures');
  static const _badge = 64.0;
  static const _poster = Size(360, 180);

  static const _spots = [
    (92.0, 92.0, 74.0, SoftShape.cookie9),
    (196.0, 52.0, 40.0, SoftShape.clover),
    (190.0, 132.0, 34.0, SoftShape.cookie4),
    (262.0, 104.0, 42.0, SoftShape.flower),
    (276.0, 34.0, 26.0, SoftShape.cookie6),
    (330.0, 60.0, 32.0, SoftShape.cookie9),
    (328.0, 136.0, 36.0, SoftShape.clover),
    (20.0, 22.0, 22.0, SoftShape.cookie4),
    (16.0, 164.0, 20.0, SoftShape.clover),
    (240.0, 176.0, 24.0, SoftShape.cookie6),
  ];

  /// Draws what [notice] shows and returns the files. Either is null when
  /// there is nothing to draw or it did not work: a notice never waits on
  /// its picture.
  static Future<({String? badge, String? poster})> draw(
    Notice notice,
    OutsideLook look,
  ) async {
    const none = (badge: null, poster: null);
    if (notice.covers.isEmpty &&
        notice.version == null &&
        notice.mark == NoticeMark.app) {
      return none;
    }
    try {
      final covers = await Future.wait([
        for (final source in notice.covers.take(_spots.length))
          loadOutsideCover(source),
      ]);
      try {
        final badge = await _save(
          notice.id,
          'badge',
          const Size.square(_badge),
          (canvas) => _paintBadge(canvas, notice, look, covers),
        );
        final wide = notice.picture && look.pictures && covers.isNotEmpty;
        final poster = wide
            ? await _save(
                notice.id,
                'poster',
                _poster,
                (canvas) => _paintPoster(canvas, look, covers),
              )
            : null;
        return (badge: badge, poster: poster);
      } finally {
        for (final cover in covers) {
          cover?.image?.dispose();
        }
      }
    } catch (error) {
      _log.w('No picture for notice ${notice.id}: $error');
      return none;
    }
  }

  static void _paintBadge(
    Canvas canvas,
    Notice notice,
    OutsideLook look,
    List<OutsideCover?> covers,
  ) {
    final shape = look.cut;
    void put(OutsideCover? cover, SoftShape soft, Offset at, double radius) =>
        paintOutsideCover(
          canvas,
          cover,
          outsideOutline(
            shape,
            notice.squareCovers ? SoftShape.roundSquare : soft,
            at,
            radius,
          ),
          at,
          radius,
        );
    const middle = Offset(_badge / 2, _badge / 2);
    if (covers.length > 1) {
      put(covers[1], SoftShape.clover, const Offset(47, 17), 16);
      if (covers.length > 2) {
        put(covers[2], SoftShape.cookie4, const Offset(48, 48), 15);
      }
      put(covers[0], SoftShape.cookie9, const Offset(24, 33), 23.5);
      return;
    }
    if (covers.isNotEmpty) return put(covers[0], SoftShape.cookie9, middle, 32);
    canvas.drawPath(
      outsideOutline(shape, SoftShape.cookie9, middle, 32),
      Paint()..color = outsideBrand,
    );
    if (notice.version case final version?) {
      final number = version.split('-').first;
      _paintText(
        canvas,
        number,
        middle,
        TextStyle(
          fontFamily: 'Google Sans Flex',
          fontWeight: FontWeight.w700,
          fontSize: math.min(19, 96 / number.length),
          color: Colors.white,
        ),
      );
      return;
    }
    paintOutsideIcon(
      canvas,
      switch (notice.mark) {
        NoticeMark.folder => Icons.folder_rounded,
        NoticeMark.laptop => Icons.laptop_rounded,
        NoticeMark.phone => Icons.smartphone_rounded,
        NoticeMark.done => Icons.check_rounded,
        NoticeMark.pause => Icons.pause_rounded,
        NoticeMark.app || NoticeMark.music => Icons.music_note_rounded,
      },
      middle,
      33,
      Colors.white,
    );
  }

  static void _paintPoster(
    Canvas canvas,
    OutsideLook look,
    List<OutsideCover?> covers,
  ) {
    final shape = look.cut;
    final tones = outsideTones(
      look.coverColors ? covers.first?.color ?? outsideBrand : outsideBrand,
    );
    canvas.drawColor(tones.tonal, BlendMode.src);
    if (covers.length > 1) {
      for (final (index, (x, y, radius, soft)) in _spots.indexed) {
        final at = Offset(x, y);
        paintOutsideCover(
          canvas,
          covers[index % covers.length],
          outsideOutline(shape, soft, at, radius),
          at,
          radius,
        );
      }
      return;
    }
    for (final (x, y, radius, soft, color) in [
      (290.0, 46.0, 58.0, SoftShape.clover, tones.card),
      (60.0, 150.0, 52.0, SoftShape.cookie6, tones.card),
      (304.0, 142.0, 30.0, SoftShape.flower, tones.accent),
      (58.0, 44.0, 20.0, SoftShape.cookie4, tones.accent),
    ]) {
      canvas.drawPath(
        outsideOutline(shape, soft, Offset(x, y), radius),
        Paint()..color = color,
      );
    }
    const at = Offset(178, 92);
    paintOutsideCover(
      canvas,
      covers.first,
      outsideOutline(shape, SoftShape.cookie9, at, 82),
      at,
      82,
    );
  }

  /// Three pixels for each point, enough for a sharp screen.
  static Future<String> _save(
    int id,
    String kind,
    Size size,
    void Function(Canvas canvas) paint,
  ) async {
    final png = await drawOutsidePng(size, 3, paint);
    final folder = Directory(
      p.join((await getTemporaryDirectory()).path, 'outside_notices'),
    );
    await folder.create(recursive: true);
    final name = '${id}_$kind';
    // Apple's systems take the file away; the others read it later.
    await for (final old in folder.list()) {
      if (p.basename(old.path).startsWith('${name}_')) {
        await old.delete().then<void>((_) {}, onError: (_) {});
      }
    }
    final now = DateTime.now().microsecondsSinceEpoch;
    final file = File(p.join(folder.path, '${name}_$now.png'));
    await file.writeAsBytes(png);
    return file.path;
  }
}

/// A picture of [size] points at [scale], drawn by [paint] in points.
Future<Uint8List> drawOutsidePng(
  Size size,
  double scale,
  void Function(Canvas canvas) paint, {
  ui.ImageByteFormat format = ui.ImageByteFormat.png,
}) async {
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder)
    ..scale(scale)
    ..clipRect(Offset.zero & size);
  paint(canvas);
  final picture = recorder.endRecording();
  try {
    final image = await picture.toImage(
      (size.width * scale).round(),
      (size.height * scale).round(),
    );
    try {
      final data = await image.toByteData(format: format);
      return data!.buffer.asUint8List();
    } finally {
      image.dispose();
    }
  } finally {
    picture.dispose();
  }
}

/// The cover at [source], a file or URL; null when it cannot be read.
Future<OutsideCover?> loadOutsideCover(String source) async {
  if (source.isEmpty) return null;
  try {
    final file = await coverFileOf(coverUriOf(source));
    if (file == null) return null;
    final (:image, :average) = await decodeCover(file, 256);
    return (image: image, color: average);
  } catch (_) {
    return null;
  }
}
