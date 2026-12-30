import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';
import 'package:mornye/models/player_look.dart';
import 'package:mornye/services/look_pictures.dart';
import 'package:mornye/services/look_textures.dart';
import 'package:mornye/theme/look_colors.dart';
import 'package:mornye/utils/still_drawings.dart';
import 'package:mornye/widgets/player_look/look_art_painters.dart';
import 'package:mornye/widgets/player_look/look_words.dart';

String _written(LookSticker sticker) => sticker.style == StickerStyle.label
    ? sticker.words!.toUpperCase()
    : sticker.words!;

LookLetters _lettersOf(BuildContext context, LookTitle title) =>
    (size) => lookTitleStyle(context, title, size, height: 1);

TextStyle _style(StickerStyle style, LookLetters letters, double size) =>
    switch (style) {
      StickerStyle.label => TextStyle(
        fontFamily: letters(size).fontFamily,
        fontSize: size,
        height: 1,
        letterSpacing: size * .09,
        fontWeight: FontWeight.w800,
        color: const Color(0xFFFDFCF9),
      ),
      StickerStyle.paper => TextStyle(
        fontFamily: letters(size).fontFamily,
        fontSize: size,
        height: 1,
        fontWeight: FontWeight.w600,
        color: const Color(0xFF23211D),
      ),
      _ => letters(size),
    };

/// The height of [sticker] for a width of 1.
double lookStickerTall(
  BuildContext context,
  LookSticker sticker,
  LookTitle title,
) => _tallOf(sticker, _lettersOf(context, title));

TextPainter _textOf(LookSticker sticker, LookLetters letters, double size) =>
    TextPainter(
      text: TextSpan(
        text: _written(sticker),
        style: _style(sticker.style, letters, size),
      ),
      textDirection: TextDirection.ltr,
      maxLines: 1,
    )..layout();

double _tallOf(LookSticker sticker, LookLetters letters) {
  if (sticker.words != null) {
    final painter = _textOf(sticker, letters, 100);
    final width = math.max(.3, painter.width / 100);
    painter.dispose();
    return switch (sticker.style) {
      StickerStyle.label => 1.75 / (width + 1.5),
      StickerStyle.paper => 1.9 / (width + 1.7),
      _ => 1.16 / width,
    };
  }
  final picture = LookPictures.instance.peek(sticker.picture!);
  if (picture == null) return 1;
  if (sticker.style != StickerStyle.print) return picture.tall;
  return picture.cutOut
      ? 1.18
      : picture.tall.clamp(.66, 1.25) * .89 + .055 + .17;
}

TextPainter? _textIn(LookSticker sticker, LookLetters letters, double height) =>
    sticker.words == null
    ? null
    : _textOf(sticker, letters, switch (sticker.style) {
        StickerStyle.label => height / 1.75,
        StickerStyle.paper => height / 1.9,
        _ => height / 1.16,
      });

/// Draws [sticker], [width] wide around the origin, where there are no
/// widgets.
void paintLookSticker(
  Canvas canvas,
  double width,
  LookSticker sticker, {
  required LookLetters letters,
  required LookDye dye,
  required Color ground,
}) {
  final size = Size(width, width * _tallOf(sticker, letters));
  final text = _textIn(sticker, letters, size.height);
  canvas
    ..save()
    ..translate(-size.width / 2, -size.height / 2);
  _StickerPainter(
    style: sticker.style,
    seed: sticker.id.hashCode % 997,
    picture: switch (sticker.picture) {
      final id? => LookPictures.instance.peek(id),
      null => null,
    },
    text: text,
    words: sticker.words,
    dye: dye,
    ground: ground,
    lifted: 0,
  ).paint(canvas, size);
  canvas.restore();
  text?.dispose();
}

/// A picture or a few words laid on a player, as wide as its box.
class LookStickerView extends StatelessWidget {
  const LookStickerView({
    super.key,
    required this.sticker,
    required this.title,
    required this.dye,
    this.lifted = 0,
  });

  final LookSticker sticker;
  final LookTitle title;
  final LookDye dye;

  /// How far it is up from the page, while a finger moves it.
  final double lifted;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        final words = sticker.words;
        final letters = _lettersOf(context, title);
        final text = _textIn(
          sticker,
          letters,
          width * _tallOf(sticker, letters),
        );
        return ListenableBuilder(
          listenable: LookPictures.instance.changesFor(sticker.picture),
          builder: (context, _) => Semantics(
            image: words == null,
            label: words,
            child: CustomPaint(
              size: Size(
                width,
                width * lookStickerTall(context, sticker, title),
              ),
              painter: _StickerPainter(
                style: sticker.style,
                seed: sticker.id.hashCode % 997,
                picture: words == null
                    ? LookPictures.instance.peek(sticker.picture!)
                    : null,
                text: text,
                words: words,
                dye: dye,
                ground: scheme.secondaryContainer,
                lifted: lifted,
              ),
            ),
          ),
        );
      },
    );
  }
}

class _StickerPainter extends CustomPainter {
  _StickerPainter({
    required this.style,
    required this.seed,
    required this.picture,
    required this.text,
    required this.words,
    required this.dye,
    required this.ground,
    required this.lifted,
  }) : super(repaint: LookTextures.ready);

  final StickerStyle style;
  final int seed;
  final LookPicture? picture;
  final TextPainter? text;
  final String? words;
  final LookDye dye;

  /// Behind a cut-out picture on photo paper.
  final Color ground;
  final double lifted;

  static Paint _fill(int color) => Paint()..color = Color(color);

  void _shadow(Canvas canvas, Path path, double width, [double share = 1]) =>
      lookShadow(
        canvas,
        path,
        blur: width * (.05 + lifted * .05) * share,
        drop: width * (.016 + lifted * .03) * share,
        alpha: .34,
      );

  void _put(Canvas canvas, ui.Image image, Rect at) => canvas.drawImageRect(
    image,
    Offset.zero & Size(image.width + 0.0, image.height + 0.0),
    at,
    Paint()..filterQuality = FilterQuality.medium,
  );

  /// The shadow of a cut-out picture has its shape.
  void _cutShadow(Canvas canvas, ui.Image image, Rect at, double width) {
    // For a width of 100, whatever the size.
    final whole = Rect.fromLTWH(0, 0, 100, 100 * image.height / image.width);
    const past = 4.0;
    final share = at.width / 100;
    StillDrawings.draw(
      canvas,
      ('cut shadow', image),
      whole.inflate(past),
      (canvas) => canvas.drawImageRect(
        image,
        Offset.zero & Size(image.width + 0.0, image.height + 0.0),
        whole,
        Paint()
          ..filterQuality = FilterQuality.medium
          ..colorFilter = const ColorFilter.mode(
            Color(0x52000000),
            BlendMode.srcIn,
          )
          ..imageFilter = ui.ImageFilter.blur(
            sigmaX: 1.2,
            sigmaY: 1.2,
            tileMode: TileMode.decal,
          ),
      ),
      detail: 2.4,
      at: at.translate(0, width * (.012 + lifted * .03)).inflate(past * share),
    );
  }

  @override
  void paint(Canvas canvas, Size size) {
    if (text != null) {
      _words(canvas, size);
    } else if (picture case final picture?) {
      _picture(canvas, size, picture);
    }
  }

  void _picture(Canvas canvas, Size size, LookPicture picture) {
    final Size(width: w, height: h) = size;
    final all = Offset.zero & size;
    final image = picture.image;
    switch (style) {
      case StickerStyle.print:
        final paper = lookRound(0, 0, w, h, w * .008);
        final margin = w * .055;
        final at = Rect.fromLTRB(margin, margin, w - margin, h - w * .17);
        _shadow(canvas, paper, w);
        canvas.drawPath(paper, _fill(0xFFF7F4ED));
        lookGrain(canvas, paper);
        canvas
          ..save()
          ..clipRect(at);
        final cut = picture.cutOut;
        if (cut) canvas.drawRect(at, Paint()..color = ground);
        final scale = cut
            ? math.min(at.width / image.width, at.height / image.height) * .88
            : math.max(at.width / image.width, at.height / image.height);
        _put(
          canvas,
          image,
          Rect.fromCenter(
            center: at.center,
            width: image.width * scale,
            height: image.height * scale,
          ),
        );
        canvas
          ..restore()
          ..drawRect(
            at,
            Paint()
              ..style = PaintingStyle.stroke
              ..strokeWidth = math.max(.4, w * .0025)
              ..color = const Color(0x22000000),
          );
      case StickerStyle.sticker when picture.cutOut:
        final rim = picture.rim;
        final wide = picture.rimWidth * w / image.width;
        final at = all.inflate(wide);
        _cutShadow(canvas, rim, at, w);
        _put(canvas, rim, at);
        _put(canvas, image, all);
      case StickerStyle.sticker:
        final rim = w * .03;
        final paper = lookRound(-rim, -rim, w + rim * 2, h + rim * 2, w * .09);
        _shadow(canvas, paper, w, .6);
        canvas
          ..drawPath(paper, _fill(0xFFFDFCF8))
          ..save()
          ..clipPath(lookRound(0, 0, w, h, w * .065));
        _put(canvas, image, all);
        canvas.restore();
      default:
        final taped = style == StickerStyle.tape;
        if (picture.cutOut) {
          _cutShadow(canvas, image, all, w);
          _put(canvas, image, all);
        } else {
          final shape = lookRound(0, 0, w, h, taped ? 2 : 18);
          _shadow(canvas, shape, w);
          canvas
            ..save()
            ..clipPath(shape);
          _put(canvas, image, all);
          canvas.restore();
        }
        if (taped) {
          _tape(canvas, Offset(w / 2, picture.cutOut ? h * .06 : 0), w);
        }
    }
  }

  /// A strip of tape with torn ends.
  void _tape(Canvas canvas, Offset at, double width) {
    final w = width * .34;
    final h = w * .3;
    double torn(int i) => i.isOdd ? h * .07 : 0;
    canvas
      ..save()
      ..translate(at.dx, at.dy)
      ..rotate(-.05)
      ..drawPath(
        Path()..addPolygon([
          Offset(-w / 2, -h / 2),
          Offset(w / 2, -h / 2),
          for (var i = 1; i <= 8; i++)
            Offset(w / 2 + torn(i), -h / 2 + h * i / 8),
          Offset(-w / 2, h / 2),
          for (var i = 7; i > 0; i--)
            Offset(-w / 2 - torn(i), -h / 2 + h * i / 8),
        ], true),
        _fill(0xA8EEE4C4),
      );
    for (final (y, alpha) in const [(-.3, .16), (.1, .1), (.32, .14)]) {
      canvas.drawRect(
        Rect.fromLTWH(-w / 2, h * y, w, h * .05),
        Paint()..color = Color.fromRGBO(255, 255, 255, alpha),
      );
    }
    canvas.restore();
  }

  void _words(Canvas canvas, Size size) {
    final Size(width: w, height: h) = size;
    final text = this.text!;
    void write(double x, [double drop = 0]) =>
        text.paint(canvas, Offset(x, (h - text.height) / 2 + drop));
    switch (style) {
      case StickerStyle.label:
        final shape = lookRound(0, 0, w, h, h * .07);
        _shadow(canvas, shape, w, .35);
        canvas
          ..drawPath(shape, Paint()..color = dye(.42, .15))
          ..save()
          ..clipPath(shape)
          ..drawRect(Rect.fromLTWH(0, 0, w, h * .05), _fill(0x38FFFFFF))
          ..drawRect(Rect.fromLTWH(0, h * .95, w, h * .05), _fill(0x2E000000))
          ..restore();
        write(h / 1.75 * .75);
      case StickerStyle.paper:
        double torn(int i) {
          final value = math.sin((i + seed) * 91.7) * 4375.85;
          return (value - value.floorToDouble() - .5) * h * .05;
        }

        final shape = Path()
          ..addPolygon([
            Offset(0, h * .02),
            Offset(w, 0),
            for (var i = 1; i <= 9; i++) Offset(w + torn(i), h * i / 9.2),
            Offset(0, h),
            for (var i = 8; i > 0; i--) Offset(torn(i + 20), h * i / 9),
          ], true);
        if (lifted > 0) {
          _shadow(canvas, shape, w, .5);
        } else {
          StillDrawings.draw(
            canvas,
            ('torn paper', seed, w, h),
            Rect.fromLTRB(-w * .06, -w * .06, w * 1.06, h + w * .07),
            (canvas) => _shadow(canvas, shape, w, .5),
            detail: 220 / w,
          );
        }
        canvas.drawPath(shape, _fill(0xFFF4EFE2));
        lookGrain(canvas, shape);
        write(h / 1.9 * .85);
      default:
        write(0);
    }
  }

  @override
  bool shouldRepaint(_StickerPainter old) =>
      old.style != style ||
      old.seed != seed ||
      old.picture != picture ||
      old.words != words ||
      old.text?.text != text?.text ||
      old.dye != dye ||
      old.ground != ground ||
      old.lifted != lifted;
}
