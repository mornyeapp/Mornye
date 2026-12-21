import 'dart:math' as math;
import 'dart:ui' show lerpDouble;

import 'package:flutter/foundation.dart' show listEquals;
import 'package:material_ui/material_ui.dart';
import 'package:mornye/theme/app_motion.dart';
import 'package:mornye/theme/app_tokens.dart';
import 'package:mornye/widgets/settings_group.dart';

/// A drawing that leads a settings group, such as a [SettingsPreviewRow].
mixin SettingsDrawing on Widget {}

/// A drawing of a window or of phones side by side at its own size, which
/// a wide band draws larger, as in a [SettingsPreviewRow] with `mockup`.
mixin SettingsMockup on Widget {
  /// False where it draws a lone phone, which keeps a phone's size.
  bool get scalesOnWide => true;
}

/// The room a phone gives a drawing, which a mock-up is drawn for.
const double _phoneBandWidth = 336;

/// The tallest a mock-up grows on a wide band, so it never fills the pane.
const double _mockupMaxHeight = 240;

/// A small drawing inside a settings group that shows what the options
/// below it do. It is decoration: the rows carry the words, so screen
/// readers skip it.
class SettingsPreviewRow extends StatelessWidget with SettingsDrawing {
  const SettingsPreviewRow({
    super.key,
    required this.child,
    this.height = 72,
    this.mockup = false,
  });

  final Widget child;
  final double height;

  /// Whether [child] draws a window or phones side by side at its own
  /// size; a [SettingsMockup] child says so itself.
  final bool mockup;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final wide = materialWideLayout(context);
    final scales = switch (child) {
      final SettingsMockup drawing => drawing.scalesOnWide,
      _ => mockup,
    };
    final Widget drawing = wide && scales
        ? LayoutBuilder(builder: _scaled)
        : SizedBox(
            height: height,
            width: double.infinity,
            child: RepaintBoundary(child: child),
          );
    return ExcludeSemantics(
      child: Padding(
        padding: EdgeInsets.symmetric(
          horizontal: tokens.rowPaddingH,
          vertical: tokens.gapLg,
        ),
        // A wide band centres a drawing held to that width.
        child: wide
            ? Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(
                    maxWidth: settingsDrawingMaxWidth,
                  ),
                  child: drawing,
                ),
              )
            : drawing,
      ),
    );
  }

  /// The mock-up drawn for a phone's band and scaled up to this one.
  Widget _scaled(BuildContext context, BoxConstraints constraints) {
    final width = constraints.maxWidth;
    final scale = math.min(
      math.max(1.0, width / _phoneBandWidth),
      math.max(1.0, _mockupMaxHeight / height),
    );
    return SizedBox(
      width: width,
      height: height * scale,
      child: FittedBox(
        child: SizedBox(
          width: width / scale,
          height: height,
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

  /// Compared by equality on rebuild so an unchanged drawing stays still.
  final T value;
  final T Function(T a, T b, double t) lerp;
  final Widget Function(BuildContext context, T value) builder;

  @override
  Widget build(BuildContext context) {
    final motion = AppMotion.spatial(
      context,
      const AppMotionSpec(Duration.zero, Curves.linear),
    );
    if (motion.duration == Duration.zero) return builder(context, value);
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

/// Several levels from 0 to 1 that move together.
@immutable
class PreviewLevels {
  const PreviewLevels(this.values);

  final List<double> values;

  double operator [](int index) => values[index];

  static PreviewLevels lerp(PreviewLevels a, PreviewLevels b, double t) =>
      PreviewLevels([
        for (var i = 0; i < b.values.length; i++)
          lerpDouble(i < a.values.length ? a[i] : 0, b[i], t)!,
      ]);

  @override
  bool operator ==(Object other) =>
      other is PreviewLevels && listEquals(other.values, values);

  @override
  int get hashCode => Object.hashAll(values);
}

/// What happens between two songs: a pause, a seamless join, or a blend
/// where one fades out as the next fades in.
enum TransitionPreviewMode { pause, gapless, blend }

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

  @override
  bool operator ==(Object other) =>
      other is _CoverValues &&
      other.fullScreen == fullScreen &&
      other.size == size &&
      other.fade == fade &&
      other.whole == whole;

  @override
  int get hashCode => Object.hash(fullScreen, size, fade, whole);
}

/// Two small phones, the card and the full screen player, with the one in
/// use drawn in full and its cover at the chosen size, fade and fit.
class PlayerCoverPreview extends StatelessWidget with SettingsMockup {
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
      old.values != values ||
      old.page != page ||
      old.frame != frame ||
      old.chosen != chosen;
}
