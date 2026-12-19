import 'dart:math' as math;
import 'dart:ui' show lerpDouble;

import 'package:material_ui/material_ui.dart';
import 'package:mornye/theme/app_motion.dart';
import 'package:mornye/theme/app_tokens.dart';

/// A small drawing inside a settings group that shows what the options
/// below it do. It is decoration: the rows carry the words, so screen
/// readers skip it.
class SettingsPreviewRow extends StatelessWidget {
  const SettingsPreviewRow({super.key, required this.child, this.height = 72});

  final Widget child;
  final double height;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    return ExcludeSemantics(
      child: Padding(
        padding: EdgeInsets.symmetric(
          horizontal: tokens.rowPaddingH,
          vertical: tokens.gapLg,
        ),
        child: SizedBox(
          height: height,
          width: double.infinity,
          child: RepaintBoundary(child: child),
        ),
      ),
    );
  }
}

/// Animates a preview's drawing to [value] on the spatial spring; reduced
/// motion and the animation speed setting apply.
class SettingsPreviewMotion<T> extends StatelessWidget {
  const SettingsPreviewMotion({
    super.key,
    required this.value,
    required this.lerp,
    required this.builder,
  });

  final T value;
  final T Function(T a, T b, double t) lerp;
  final Widget Function(BuildContext context, T value) builder;

  @override
  Widget build(BuildContext context) {
    final motion = AppMotion.spatial(
      context,
      const AppMotionSpec(Duration.zero, Curves.linear),
    );
    return TweenAnimationBuilder<T>(
      tween: _LerpTween<T>(end: value, mix: lerp),
      duration: motion.duration,
      curve: motion.curve,
      builder: (context, value, _) => builder(context, value),
    );
  }
}

class _LerpTween<T> extends Tween<T> {
  _LerpTween({required super.end, required this.mix});

  final T Function(T a, T b, double t) mix;

  // A spring passes its end; a drawing stops there instead.
  @override
  T lerp(double t) => mix(begin as T, end as T, t.clamp(0.0, 1.0));
}

/// What happens between two songs: a pause, a seamless join, or a blend
/// where one fades out as the next fades in.
enum TransitionPreviewMode { pause, gapless, blend }

/// Two songs drawn as bars on a timeline, joined the way playback joins
/// them now.
class TransitionPreview extends StatelessWidget {
  const TransitionPreview({super.key, required this.mode});

  final TransitionPreviewMode mode;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final target = switch (mode) {
      TransitionPreviewMode.pause => const Offset(1, 0),
      TransitionPreviewMode.gapless => Offset.zero,
      TransitionPreviewMode.blend => const Offset(0, 1),
    };
    return SettingsPreviewMotion<Offset>(
      value: target,
      lerp: (a, b, t) => Offset.lerp(a, b, t)!,
      builder: (context, value) => CustomPaint(
        size: Size.infinite,
        painter: _TransitionPainter(
          separation: value.dx,
          blend: value.dy,
          current: colorScheme.primary,
          next: colorScheme.onSurfaceVariant.withValues(alpha: 0.6),
        ),
      ),
    );
  }
}

class _TransitionPainter extends CustomPainter {
  _TransitionPainter({
    required this.separation,
    required this.blend,
    required this.current,
    required this.next,
  });

  final double separation;
  final double blend;
  final Color current;
  final Color next;

  @override
  void paint(Canvas canvas, Size size) {
    final width = size.width;
    final barHeight = math.min(26.0, size.height * 0.4);
    final radius = barHeight * 0.32;
    final middle = width / 2;
    // A pause leaves a clear gap, gapless a hairline seam, a blend overlaps.
    final gap = separation * width * 0.08 + (1 - separation) * (1 - blend) * 2;
    final overlap = blend * width * 0.14;
    final taper = blend * width * 0.2;
    final lane = (barHeight / 2 + 3) * blend;
    final center = size.height / 2;

    void bar({
      required double left,
      required double right,
      required double y,
      required Color color,
      required bool fadesOut,
    }) {
      final top = y - barHeight / 2;
      final bottom = y + barHeight / 2;
      final paint = Paint()..color = color;
      final end = barHeight * (1 - 0.75 * blend);
      final soft = Radius.circular(radius * (1 - blend));
      final round = Radius.circular(radius);
      if (fadesOut) {
        canvas.drawRRect(
          RRect.fromLTRBAndCorners(
            left,
            top,
            right - taper,
            bottom,
            topLeft: round,
            bottomLeft: round,
            topRight: soft,
            bottomRight: soft,
          ),
          paint,
        );
        if (taper > 0) {
          canvas.drawPath(
            Path()
              ..moveTo(right - taper - 0.5, top)
              ..lineTo(right, y - end / 2)
              ..lineTo(right, y + end / 2)
              ..lineTo(right - taper - 0.5, bottom)
              ..close(),
            paint,
          );
        }
      } else {
        canvas.drawRRect(
          RRect.fromLTRBAndCorners(
            left + taper,
            top,
            right,
            bottom,
            topLeft: soft,
            bottomLeft: soft,
            topRight: round,
            bottomRight: round,
          ),
          paint,
        );
        if (taper > 0) {
          canvas.drawPath(
            Path()
              ..moveTo(left + taper + 0.5, top)
              ..lineTo(left, y - end / 2)
              ..lineTo(left, y + end / 2)
              ..lineTo(left + taper + 0.5, bottom)
              ..close(),
            paint,
          );
        }
      }
    }

    bar(
      left: 0,
      right: middle - gap / 2 + overlap,
      y: center - lane,
      color: current,
      fadesOut: true,
    );
    bar(
      left: middle + gap / 2 - overlap,
      right: width,
      y: center + lane,
      color: next,
      fadesOut: false,
    );
  }

  @override
  bool shouldRepaint(_TransitionPainter old) =>
      old.separation != separation ||
      old.blend != blend ||
      old.current != current ||
      old.next != next;
}

/// Songs of different loudness as bars, evened out while volume leveling
/// is [on].
class LevelingPreview extends StatelessWidget {
  const LevelingPreview({super.key, required this.on});

  final bool on;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return SettingsPreviewMotion<double>(
      value: on ? 1 : 0,
      lerp: (a, b, t) => lerpDouble(a, b, t)!,
      builder: (context, value) => CustomPaint(
        size: Size.infinite,
        painter: _LevelingPainter(
          level: value,
          loud: colorScheme.onSurfaceVariant.withValues(alpha: 0.6),
          even: colorScheme.primary,
          guide: colorScheme.outline,
        ),
      ),
    );
  }
}

class _LevelingPainter extends CustomPainter {
  _LevelingPainter({
    required this.level,
    required this.loud,
    required this.even,
    required this.guide,
  });

  /// 0 shows each song's own loudness, 1 the evened-out level.
  final double level;
  final Color loud;
  final Color even;
  final Color guide;

  static const _heights = [
    0.42, 0.78, 0.34, 0.9, 0.56, 1.0, 0.4, 0.7, //
    0.3, 0.86, 0.5, 0.64, 0.36, 0.94, 0.48,
  ];
  static const _even = 0.62;

  @override
  void paint(Canvas canvas, Size size) {
    const barWidth = 8.0;
    final count = _heights.length;
    final step = (size.width - barWidth) / (count - 1);
    final center = size.height / 2;
    final paint = Paint()..color = Color.lerp(loud, even, level)!;
    for (var index = 0; index < count; index++) {
      final height = size.height * lerpDouble(_heights[index], _even, level)!;
      final left = index * step;
      canvas.drawRRect(
        RRect.fromLTRBR(
          left,
          center - height / 2,
          left + barWidth,
          center + height / 2,
          const Radius.circular(barWidth / 2),
        ),
        paint,
      );
    }
    if (level <= 0) return;
    // Dashes at the shared level once leveling is on.
    final line = Paint()
      ..color = guide.withValues(alpha: 0.6 * level)
      ..strokeWidth = 1.5;
    for (final y in [
      center - size.height * _even / 2 - 4,
      center + size.height * _even / 2 + 4,
    ]) {
      for (var x = 0.0; x < size.width; x += 10) {
        canvas.drawLine(
          Offset(x, y),
          Offset(math.min(x + 5, size.width), y),
          line,
        );
      }
    }
  }

  @override
  bool shouldRepaint(_LevelingPainter old) =>
      old.level != level ||
      old.loud != loud ||
      old.even != even ||
      old.guide != guide;
}

/// The values a [PlayerCoverPreview] animates between.
@immutable
class _CoverValues {
  const _CoverValues({
    required this.fullScreen,
    required this.size,
    required this.fade,
    required this.whole,
  });

  /// 0 for the card, 1 for the full screen cover.
  final double fullScreen;

  /// The card's size, a fraction of the largest card.
  final double size;

  /// How far up the full screen cover fades, a fraction of its height.
  final double fade;

  /// 1 shows the whole square cover, 0 crops it to fill the top.
  final double whole;

  static _CoverValues lerp(_CoverValues a, _CoverValues b, double t) =>
      _CoverValues(
        fullScreen: lerpDouble(a.fullScreen, b.fullScreen, t)!,
        size: lerpDouble(a.size, b.size, t)!,
        fade: lerpDouble(a.fade, b.fade, t)!,
        whole: lerpDouble(a.whole, b.whole, t)!,
      );
}

/// Two small phones, the card and the full screen player, with the one in
/// use drawn in full and its cover at the chosen size, fade and fit.
class PlayerCoverPreview extends StatelessWidget {
  const PlayerCoverPreview({
    super.key,
    required this.fullScreen,
    required this.size,
    required this.fade,
    required this.whole,
  });

  final bool fullScreen;

  /// The card cover size setting, a share of the width from 0.5 to 1.
  final double size;

  /// The fade setting: short, medium or long.
  final String fade;
  final bool whole;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return SettingsPreviewMotion<_CoverValues>(
      value: _CoverValues(
        fullScreen: fullScreen ? 1 : 0,
        size: size.clamp(0.5, 1).toDouble(),
        fade: switch (fade) {
          'short' => 0.14,
          'long' => 0.42,
          _ => 0.26,
        },
        whole: whole ? 1 : 0,
      ),
      lerp: _CoverValues.lerp,
      builder: (context, values) => CustomPaint(
        size: Size.infinite,
        painter: _CoverPainter(
          values: values,
          page: colorScheme.surface,
          frame: colorScheme.outlineVariant,
          chosen: colorScheme.primary,
          cover: colorScheme.primary,
          text: colorScheme.onSurface,
          quiet: colorScheme.onSurfaceVariant,
        ),
      ),
    );
  }
}

class _CoverPainter extends CustomPainter {
  _CoverPainter({
    required this.values,
    required this.page,
    required this.frame,
    required this.chosen,
    required this.cover,
    required this.text,
    required this.quiet,
  });

  final _CoverValues values;
  final Color page;
  final Color frame;
  final Color chosen;
  final Color cover;
  final Color text;
  final Color quiet;

  @override
  void paint(Canvas canvas, Size size) {
    final height = size.height;
    final width = height * 0.5;
    const gap = 28.0;
    final left = (size.width - width * 2 - gap) / 2;
    _phone(canvas, Offset(left, 0), Size(width, height), full: false);
    _phone(
      canvas,
      Offset(left + width + gap, 0),
      Size(width, height),
      full: true,
    );
  }

  void _phone(Canvas canvas, Offset origin, Size size, {required bool full}) {
    // How much this phone is the one in use.
    final use = full ? values.fullScreen : 1 - values.fullScreen;
    final emphasis = 0.35 + 0.65 * use;
    final bounds = origin & size;
    final outer = RRect.fromRectAndRadius(bounds, const Radius.circular(10));
    canvas.drawRRect(outer, Paint()..color = page);
    canvas.save();
    canvas.clipRRect(outer);
    final coverPaint = Paint()
      ..color = cover.withValues(alpha: cover.a * emphasis);
    final w = size.width;
    final h = size.height;
    double textTop;
    if (full) {
      final coverHeight = lerpDouble(h * 0.62, w, values.whole)!;
      final fadeHeight = coverHeight * values.fade;
      canvas.drawRect(
        Rect.fromLTWH(origin.dx, origin.dy, w, coverHeight - fadeHeight),
        coverPaint,
      );
      // The fade drawn as two quieter steps, not a gradient.
      final step = fadeHeight / 2;
      canvas.drawRect(
        Rect.fromLTWH(origin.dx, origin.dy + coverHeight - fadeHeight, w, step),
        Paint()..color = cover.withValues(alpha: cover.a * emphasis * 0.55),
      );
      canvas.drawRect(
        Rect.fromLTWH(origin.dx, origin.dy + coverHeight - step, w, step),
        Paint()..color = cover.withValues(alpha: cover.a * emphasis * 0.22),
      );
      textTop = origin.dy + coverHeight + 6;
    } else {
      final side = w * 0.74 * (full ? 1 : values.size);
      final top = origin.dy + h * 0.14 + (w * 0.74 - side) / 2;
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(origin.dx + (w - side) / 2, top, side, side),
          const Radius.circular(5),
        ),
        coverPaint,
      );
      textTop = origin.dy + h * 0.14 + w * 0.74 + 8;
    }
    final line = Paint()
      ..color = text.withValues(alpha: 0.75 * emphasis)
      ..strokeCap = StrokeCap.round
      ..strokeWidth = 3;
    final inset = w * 0.16;
    canvas.drawLine(
      Offset(origin.dx + inset, textTop),
      Offset(origin.dx + w * 0.7, textTop),
      line,
    );
    canvas.drawLine(
      Offset(origin.dx + inset, textTop + 6),
      Offset(origin.dx + w * 0.5, textTop + 6),
      line..color = quiet.withValues(alpha: 0.6 * emphasis),
    );
    canvas.drawCircle(
      Offset(origin.dx + w / 2, math.min(textTop + 20, origin.dy + h - 9)),
      5,
      Paint()..color = text.withValues(alpha: 0.85 * emphasis),
    );
    canvas.restore();
    canvas.drawRRect(
      outer.deflate(0.75),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5
        ..color = Color.lerp(frame, chosen, use)!,
    );
  }

  @override
  bool shouldRepaint(_CoverPainter old) =>
      old.values.fullScreen != values.fullScreen ||
      old.values.size != values.size ||
      old.values.fade != values.fade ||
      old.values.whole != values.whole ||
      old.page != page ||
      old.frame != frame ||
      old.chosen != chosen;
}
