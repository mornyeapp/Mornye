import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/models/player_look.dart';
import 'package:mornye/services/look_pictures.dart';
import 'package:mornye/theme/app_motion.dart';
import 'package:mornye/theme/look_colors.dart';
import 'package:mornye/widgets/player_look/look_art.dart';

/// Where [picture] lies so that it fills [size], moved and enlarged as
/// [background] says.
Rect lookPictureRect(
  LookPicture picture,
  LookBackground background,
  Size size,
) {
  final scale =
      math.max(
        size.width / picture.image.width,
        size.height / picture.image.height,
      ) *
      background.zoom;
  final width = picture.image.width * scale;
  final height = picture.image.height * scale;
  return Rect.fromLTWH(
    (size.width - width) / 2 + background.dx * (width - size.width) / 2,
    (size.height - height) / 2 + background.dy * (height - size.height) / 2,
    width,
    height,
  );
}

/// How much of the page's color a text at [at] needs behind it: only what is
/// missing for light text on a dark page, or dark text on a light one.
double lookShadeFor(
  LookPicture picture,
  Rect lies,
  Rect at, {
  required double fade,
  required double page,
  required bool dark,
}) {
  var most = 0.0;
  for (var row = 0; row < 4; row++) {
    for (var column = 0; column < 6; column++) {
      final light = picture.lightAt(
        (at.left + at.width * (column + .5) / 6 - lies.left) / lies.width,
        (at.top + at.height * (row + .5) / 4 - lies.top) / lies.height,
      );
      final seen = light + (page - light) * fade;
      final missing = dark
          ? seen > .5
                ? (seen - .5) / math.max(.02, seen - page)
                : 0.0
          : seen < .72
          ? (.72 - seen) / math.max(.02, page - seen)
          : 0.0;
      most = math.max(most, missing.clamp(0.0, 1.0));
    }
  }
  return math.min(most, .82);
}

/// A soft patch of the page's color behind a text.
class LookShadePainter extends CustomPainter {
  const LookShadePainter({required this.color, required this.strength});

  final Color color;
  final double strength;

  static void shade(Canvas canvas, Rect at, Color color, double strength) =>
      // Wide enough that a thin line of text still has nearly all of it.
      canvas.drawRect(
        at.inflate(22),
        Paint()
          ..color = color.withValues(alpha: strength)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 23),
      );

  @override
  void paint(Canvas canvas, Size size) {
    if (strength > .02) shade(canvas, Offset.zero & size, color, strength);
  }

  @override
  bool shouldRepaint(LookShadePainter old) =>
      old.color != color || old.strength != strength;
}

/// The page behind a player: its color, and the picture people chose.
class LookGround extends StatelessWidget {
  const LookGround({
    super.key,
    required this.background,
    this.texts = const [],
    this.header = 0,
  });

  final LookBackground? background;

  /// Where text without a ground of its own stands on the picture.
  final List<Rect> texts;

  /// How far down the page's own buttons reach.
  final double header;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final fade = AppMotion.effects(
      context,
      const AppMotionSpec(Duration(milliseconds: 320), Curves.easeOut),
    );
    final background = this.background;
    return AnimatedSwitcher(
      duration: fade.duration,
      layoutBuilder: (current, previous) =>
          Stack(fit: StackFit.expand, children: [...previous, ?current]),
      child: background == null
          ? const SizedBox.expand()
          : LookPictureBuilder(
              key: ValueKey(background.picture),
              id: background.picture,
              builder: (context, picture) => picture == null
                  ? const SizedBox.expand()
                  : RepaintBoundary(
                      child: CustomPaint(
                        size: Size.infinite,
                        painter: _GroundPainter(
                          picture: picture,
                          background: background,
                          texts: texts,
                          header: header,
                          page: scheme.surface,
                          tint: scheme.primary,
                          dark: scheme.brightness == Brightness.dark,
                        ),
                      ),
                    ),
            ),
    );
  }
}

class _GroundPainter extends CustomPainter {
  const _GroundPainter({
    required this.picture,
    required this.background,
    required this.texts,
    required this.header,
    required this.page,
    required this.tint,
    required this.dark,
  });

  final LookPicture picture;
  final LookBackground background;
  final List<Rect> texts;
  final double header;
  final Color page;
  final Color tint;
  final bool dark;

  @override
  void paint(Canvas canvas, Size size) {
    final all = Offset.zero & size;
    final lies = lookPictureRect(picture, background, size);
    final image = picture.soft(background.blur);
    canvas
      ..save()
      ..clipRect(all)
      ..drawImageRect(
        image,
        Offset.zero & Size(image.width + 0.0, image.height + 0.0),
        lies,
        Paint()..filterQuality = FilterQuality.medium,
      );
    if (background.tint) {
      canvas.drawRect(
        all,
        Paint()
          ..color = tint
          ..blendMode = BlendMode.color,
      );
    }
    canvas.drawRect(
      all,
      Paint()..color = page.withValues(alpha: background.fade),
    );
    final (light, _, _) = oklabOf(page);
    double need(Rect at) => lookShadeFor(
      picture,
      lies,
      at,
      fade: background.fade,
      page: light,
      dark: dark,
    );
    if (header > 0) {
      lookTopFade(
        canvas,
        Rect.fromLTWH(0, 0, size.width, header + 48),
        page,
        need(Rect.fromLTWH(0, 0, size.width, header)),
      );
    }
    for (final at in texts) {
      LookShadePainter.shade(canvas, at, page, need(at));
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_GroundPainter old) =>
      old.picture != picture ||
      old.background != background ||
      !listEquals(old.texts, texts) ||
      old.header != header ||
      old.page != page ||
      old.tint != tint ||
      old.dark != dark;
}

/// The page's color coming down from the top, behind its own buttons.
void lookTopFade(Canvas canvas, Rect at, Color color, double strength) {
  if (strength < .02) return;
  canvas.drawRect(
    at,
    Paint()
      ..shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        stops: const [0, .5, .8, 1],
        colors: [
          for (final share in const [1.0, .8, .3, 0.0])
            color.withValues(alpha: strength * share),
        ],
      ).createShader(at),
  );
}
