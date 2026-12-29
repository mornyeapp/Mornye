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
