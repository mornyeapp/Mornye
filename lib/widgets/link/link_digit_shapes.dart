import 'package:flutter/widgets.dart';
import 'package:mornye/screens/onboarding/onboarding_shapes.dart';

/// How one digit of a pairing code looks. It is the same on every device,
/// so two codes can be told apart at a glance.
class LinkDigitLook {
  const LinkDigitLook(this.shape, this.color, this.ink, {this.drop = 0});

  final SoftShape shape;
  final Color color;
  final Color ink;

  /// How far below its middle the shape has the most room.
  final double drop;
}

const _white = Color(0xFFFFFFFF);

/// The looks of 0 to 9.
const linkDigitLooks = [
  LinkDigitLook(SoftShape.circle, Color(0xFF2F63E6), _white),
  LinkDigitLook(SoftShape.pill, Color(0xFFE8431F), _white),
  LinkDigitLook(
    SoftShape.heart,
    Color(0xFFFF86B6),
    Color(0xFF4A0D28),
    drop: -.06,
  ),
  LinkDigitLook(SoftShape.triangle, Color(0xFF0B806A), _white, drop: .12),
  LinkDigitLook(SoftShape.square, Color(0xFF6B4DF0), _white),
  LinkDigitLook(
    SoftShape.star,
    Color(0xFFFF9318),
    Color(0xFF432000),
    drop: .04,
  ),
  LinkDigitLook(SoftShape.hexagon, Color(0xFF17365F), _white),
  LinkDigitLook(
    SoftShape.arch,
    Color(0xFF86CDFB),
    Color(0xFF0D3350),
    drop: .06,
  ),
  LinkDigitLook(SoftShape.clover, Color(0xFFC2375F), _white),
  LinkDigitLook(SoftShape.cookie9, Color(0xFF7B4B2C), Color(0xFFFFE9B4)),
];

/// The paper every pairing code lies on, in light and dark themes alike.
const linkCodePaper = Color(0xFFFFE7AD);

/// Draws digits as their shapes.
class LinkDigitPainter {
  LinkDigitPainter([TextStyle font = const TextStyle()])
    : _texts = [
        for (final (digit, look) in linkDigitLooks.indexed)
          TextPainter(
            text: TextSpan(
              text: '$digit',
              style: TextStyle(
                fontFamily: font.fontFamily,
                fontFamilyFallback: font.fontFamilyFallback,
                fontSize: _textSize,
                fontWeight: FontWeight.w700,
                height: 1,
                color: look.ink,
              ),
            ),
            textDirection: TextDirection.ltr,
          )..layout(),
      ];

  static const _textSize = 100.0;

  /// The height of a digit over the radius of its shape.
  static const _digitSize = .84;

  final List<TextPainter> _texts;

  /// [turn] moves only the shape, [tilt] the digit too. [toward] is what the
  /// colours fade to by [fade].
  void paint(
    Canvas canvas,
    int digit,
    double x,
    double y,
    double radius, {
    double turn = 0,
    double tilt = 0,
    double fade = 0,
    Color toward = linkCodePaper,
  }) {
    if (radius <= .2) return;
    final look = linkDigitLooks[digit];
    final text = _texts[digit];
    canvas
      ..save()
      ..translate(x, y)
      ..rotate(tilt)
      ..save()
      ..rotate(turn)
      ..scale(radius)
      ..drawPath(
        look.shape.path,
        Paint()..color = Color.lerp(look.color, toward, fade)!,
      )
      ..restore();
    if (fade > 0) {
      canvas.saveLayer(
        Rect.fromCircle(center: Offset.zero, radius: radius),
        Paint()..color = Color.fromRGBO(0, 0, 0, 1 - fade * .8),
      );
    }
    canvas.scale(radius * _digitSize / _textSize);
    text.paint(
      canvas,
      Offset(
        -text.width / 2,
        -text.height / 2 + look.drop * _textSize / _digitSize,
      ),
    );
    if (fade > 0) canvas.restore();
    canvas.restore();
  }

  void dispose() {
    for (final text in _texts) {
      text.dispose();
    }
  }
}
