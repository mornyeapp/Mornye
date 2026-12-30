import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:mornye/utils/still_drawings.dart';
import 'package:mornye/widgets/song_mixer/mixer_scene.dart';
import 'package:mornye/widgets/song_mixer/mixer_style.dart';

typedef MixerGlyph = ({IconData icon, bool filled});

/// The marks of the sliders. The app's icon font has the microphone and the
/// note; the instruments are drawn, the same in both styles.
class MixerMarks {
  MixerMarks(BuildContext context, this._scene)
    : _voice = mixerGlyph(context, Icons.mic),
      _music = mixerGlyph(context, Icons.music_note),
      _pixels = MediaQuery.devicePixelRatioOf(context);

  final MixerGlyph _voice, _music;
  final MixerScene _scene;
  final double _pixels;

  void paint(
    Canvas canvas,
    MixerTrack track,
    Offset center,
    double size,
    Color color, {

    /// From 0 to 1: how much of the line through it is drawn.
    double crossed = 0,
  }) {
    if (color.a < 0.01) return;
    final still = crossed <= 0.01
        ? 0.0
        : crossed >= 0.999
        ? 1.0
        : null;
    final plain =
        still == 0 && (track == MixerTrack.vocals || track == MixerTrack.music);
    if (still == null || plain) {
      _paint(canvas, track, center, size, color, crossed);
      return;
    }
    // A cutout needs a layer of its own, and the sound beside the marks moves
    // on every frame.
    final solid = color.withValues(alpha: 1);
    final glyph = track == MixerTrack.vocals ? _voice : _music;
    final radius = size * 0.56;
    StillDrawings.draw(
      canvas,
      ('mixer mark', track, glyph, size, solid, still, _pixels),
      Rect.fromCircle(center: Offset.zero, radius: radius),
      (canvas) => _paint(canvas, track, Offset.zero, size, solid, still),
      detail: _pixels * 2,
      at: Rect.fromCircle(center: center, radius: radius),
      opacity: color.a,
    );
  }

  void _paint(
    Canvas canvas,
    MixerTrack track,
    Offset center,
    double size,
    Color color,
    double crossed,
  ) {
    final scale = size / 24;
    // Only cutouts need an offscreen layer. A plain font glyph takes
    // the opacity directly.
    final cut =
        crossed > 0.01 ||
        track != MixerTrack.vocals && track != MixerTrack.music;
    if (cut) {
      canvas.saveLayer(
        Rect.fromCircle(center: center, radius: size),
        Paint()..color = Colors.black.withValues(alpha: color.a),
      );
    }
    final solid = cut ? color.withValues(alpha: 1) : color;
    switch (track) {
      case MixerTrack.vocals:
      case MixerTrack.music:
        paintMixerGlyph(
          canvas,
          _scene.caption(track, MixerCaption.mark),
          track == MixerTrack.vocals ? _voice : _music,
          center,
          size,
          solid,
        );
      default:
        canvas
          ..save()
          ..translate(center.dx - size / 2, center.dy - size / 2)
          ..scale(scale);
        switch (track) {
          case MixerTrack.drums:
            _drum(canvas, solid);
          case MixerTrack.bass:
            _guitar(canvas, solid);
          default:
            _keys(canvas, solid);
        }
        canvas.restore();
    }
    if (crossed > 0.01) {
      final from = center + const Offset(-8.6, -8.6) * scale;
      final to = Offset.lerp(
        from,
        center + const Offset(8.6, 8.6) * scale,
        crossed,
      )!;
      canvas
        ..drawLine(
          from,
          to,
          _line(5 * scale, Colors.black)..blendMode = BlendMode.dstOut,
        )
        ..drawLine(from, to, _line(2.1 * scale, solid));
    }
    if (cut) canvas.restore();
  }

  static Paint _line(double width, Color color) => Paint()
    ..style = PaintingStyle.stroke
    ..strokeCap = StrokeCap.round
    ..strokeJoin = StrokeJoin.round
    ..strokeWidth = width
    ..color = color;

  static final _gap = Paint()..blendMode = BlendMode.dstOut;

  static void _drum(Canvas canvas, Color color) {
    final sticks = _line(2, color);
    canvas
      ..drawLine(const Offset(3.6, 3.2), const Offset(10, 8.4), sticks)
      ..drawLine(const Offset(20.4, 3.2), const Offset(14, 8.4), sticks)
      ..drawPath(
        Path()
          ..addArc(const Rect.fromLTRB(3.4, 7.8, 20.6, 14.2), math.pi, math.pi)
          ..lineTo(20.6, 17)
          ..arcTo(const Rect.fromLTRB(3.4, 13.6, 20.6, 20.4), 0, math.pi, false)
          ..close(),
        Paint()..color = color,
      )
      // The rim of the skin.
      ..drawArc(
        const Rect.fromLTRB(3.2, 7.7, 20.8, 14.3),
        -0.04,
        math.pi + 0.08,
        false,
        _line(1.7, Colors.black)..blendMode = BlendMode.dstOut,
      );
  }

  static void _guitar(Canvas canvas, Color color) {
    final body = Paint()..color = color;
    canvas
      ..drawLine(const Offset(10, 14), const Offset(19, 5), _line(2.5, color))
      ..drawLine(
        const Offset(18.4, 5.6),
        const Offset(20, 4),
        _line(4.4, color),
      )
      ..drawCircle(const Offset(7.4, 16.6), 4.9, body)
      ..drawCircle(const Offset(11, 13), 3.5, body)
      ..drawCircle(const Offset(9.1, 14.9), 1.55, _gap);
  }

  static void _keys(Canvas canvas, Color color) {
    final cut = Paint()..blendMode = BlendMode.dstOut;
    canvas
      ..drawRRect(
        RRect.fromRectAndRadius(
          const Rect.fromLTRB(2.8, 2.8, 21.2, 21.2),
          const Radius.circular(2.6),
        ),
        Paint()..color = color,
      )
      ..drawRRect(
        RRect.fromRectAndRadius(
          const Rect.fromLTRB(5, 5, 19, 19),
          const Radius.circular(0.6),
        ),
        cut,
      );
    final key = Paint()..color = color;
    for (final x in [9.67, 14.33]) {
      canvas
        ..drawRect(Rect.fromLTRB(x - 0.85, 12, x + 0.85, 20), key)
        ..drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromLTRB(x - 1.7, 4, x + 1.7, 13.4),
            const Radius.circular(0.9),
          ),
          key,
        );
    }
  }
}
