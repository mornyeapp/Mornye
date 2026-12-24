import 'dart:math' as math;

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/semantics.dart' show SemanticsRole;
import 'package:material_ui/material_ui.dart';
import 'package:material_3_expressive/components/progress_indicators/components/m3e_circular_wavy_progress_painter.dart';
import 'package:material_3_expressive/material_3_expressive.dart';
import 'package:mornye/theme/material_expressive.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/widgets/decorative_phase.dart';

/// Task progress (downloads, scans, updates), determinate or not.
///
/// The Material theme draws the expressive wavy indicators. Mornye and
/// reduced motion keep Flutter's flat indicators with the same parameters.
class AppProgressIndicator extends StatelessWidget {
  const AppProgressIndicator.linear({
    super.key,
    this.value,
    this.color,
    this.trackColor,
    this.minHeight,
    this.borderRadius,
    this.semanticsLabel,
    this.semanticsValue,
    this.wavy = true,
  }) : valueListenable = null,
       strokeWidth = null,
       strokeCap = null,
       _circular = false;

  /// Fills the smaller side of its parent, or 48dp when unbounded.
  const AppProgressIndicator.circular({
    super.key,
    this.value,
    this.valueListenable,
    this.color,
    this.trackColor,
    this.strokeWidth,
    this.strokeCap,
    this.semanticsLabel,
    this.semanticsValue,
    this.wavy = true,
  }) : assert(value == null || valueListenable == null),
       minHeight = null,
       borderRadius = null,
       _circular = true;

  /// Progress in `0..1`, or null for indeterminate.
  final double? value;

  /// For progress interpolated at display refresh rate, in place of [value].
  final ValueListenable<double>? valueListenable;
  final Color? color;
  final Color? trackColor;

  /// Height of the flat linear fallback; the wavy track keeps its own height.
  final double? minHeight;
  final BorderRadiusGeometry? borderRadius;
  final double? strokeWidth;

  /// Cap of the flat circular fallback; the wavy stroke is always round.
  final StrokeCap? strokeCap;
  final String? semanticsLabel;
  final String? semanticsValue;

  /// Whether determinate progress waves. Values that only change on a new
  /// step or refresh, such as goals, use the flat expressive track at the
  /// caller's thickness instead.
  final bool wavy;
  final bool _circular;

  @override
  Widget build(BuildContext context) {
    final progress = valueListenable;
    if (progress == null) return _indicator(context, value);
    if (wavy && semanticsValue == null && materialExpressiveEnabled(context)) {
      return MaterialExpressiveScope(
        child: _AnimatedRing(
          progress: progress,
          color: color ?? Theme.of(context).colorScheme.primary,
          trackColor: trackColor,
          strokeWidth: strokeWidth,
          semanticsLabel: semanticsLabel,
        ),
      );
    }
    return ValueListenableBuilder<double>(
      valueListenable: progress,
      builder: (context, value, _) => _indicator(context, value),
    );
  }

  Widget _indicator(BuildContext context, double? progress) {
    final value = progress?.clamp(0.0, 1.0);
    if (!materialExpressiveEnabled(context)) {
      return _circular
          ? CircularProgressIndicator(
              value: value,
              color: color,
              backgroundColor: trackColor,
              strokeWidth: strokeWidth,
              strokeCap: strokeCap,
              semanticsLabel: semanticsLabel,
              semanticsValue: semanticsValue,
            )
          : LinearProgressIndicator(
              value: value,
              color: color,
              // Mornye's own track is the colour of its boxes and sheets; a
              // veil shows on all of them.
              backgroundColor:
                  trackColor ??
                  (context.isMornye ? MornyeTheme.controlFill(context) : null),
              minHeight: minHeight,
              borderRadius: borderRadius,
              semanticsLabel: semanticsLabel,
              semanticsValue: semanticsValue,
            );
    }
    final scheme = Theme.of(context).colorScheme;
    final wavy = this.wavy || value == null;
    if (!_circular) {
      return _scope(
        value,
        wavy
            ? M3EProgressIndicator.linearWavy(
                value: value,
                color: color ?? scheme.primary,
                trackColor: trackColor,
                semanticsLabel: semanticsLabel,
                semanticsValue: semanticsValue,
              )
            : M3EProgressIndicator.linear(
                value: value,
                linearSize: M3EProgressIndicatorSize.s,
                strokeWidth: minHeight,
                trackStrokeWidth: minHeight,
                color: color ?? scheme.primary,
                trackColor: trackColor,
                semanticsLabel: semanticsLabel,
                semanticsValue: semanticsValue,
              ),
      );
    }
    return LayoutBuilder(
      builder: (context, constraints) {
        final side = constraints.biggest.shortestSide;
        final size = side.isFinite ? side : null;
        return _scope(
          value,
          wavy
              ? M3EProgressIndicator.circularWavy(
                  value: value,
                  size: size,
                  color: color ?? scheme.primary,
                  trackColor: trackColor,
                  strokeWidth: strokeWidth,
                  trackStrokeWidth: strokeWidth,
                  semanticsLabel: semanticsLabel,
                  semanticsValue: semanticsValue,
                )
              : M3EProgressIndicator.circular(
                  value: value,
                  size: size,
                  color: color ?? scheme.primary,
                  trackColor: trackColor,
                  strokeWidth: strokeWidth,
                  trackStrokeWidth: strokeWidth,
                  semanticsLabel: semanticsLabel,
                  semanticsValue: semanticsValue,
                ),
        );
      },
    );
  }

  /// The theme draws determinate waves flat near either end, where the
  /// wave phase has no visible effect, so the ticker is muted there.
  Widget _scope(double? value, Widget indicator) {
    return MaterialExpressiveScope(
      child: Builder(
        builder: (context) {
          final theme = M3ETheme.of(context).progressIndicatorTheme;
          final flat =
              value != null &&
              (_circular
                      ? theme.circular.amplitudeForProgress(value)
                      : theme.linear.amplitudeForProgress(value)) <=
                  0;
          return TickerMode(enabled: !flat, child: indicator);
        },
      ),
    );
  }
}

/// The arc follows every progress tick. Only the decorative wave uses the
/// shared clock, so a paused transfer doesn't keep a display-rate ticker.
class _AnimatedRing extends StatefulWidget {
  const _AnimatedRing({
    required this.progress,
    required this.color,
    required this.trackColor,
    required this.strokeWidth,
    required this.semanticsLabel,
  });

  final ValueListenable<double> progress;
  final Color color;
  final Color? trackColor;
  final double? strokeWidth;
  final String? semanticsLabel;

  @override
  State<_AnimatedRing> createState() => _AnimatedRingState();
}

class _AnimatedRingState extends State<_AnimatedRing> {
  final _phase = DecorativePhase(const Duration(seconds: 1));
  late M3ECircularProgressTheme _theme;
  late bool _visible;
  late int _percent;

  @override
  void initState() {
    super.initState();
    widget.progress.addListener(_onProgress);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _theme = M3ETheme.of(context).progressIndicatorTheme.circular;
    _visible = TickerMode.valuesOf(context).enabled;
    _sync();
  }

  @override
  void didUpdateWidget(_AnimatedRing oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.progress != widget.progress) {
      oldWidget.progress.removeListener(_onProgress);
      widget.progress.addListener(_onProgress);
      _sync();
    }
  }

  void _onProgress() {
    final previous = _percent;
    _sync();
    // The painter listens directly. Only a new spoken percentage needs a build.
    if (_percent != previous) setState(() {});
  }

  void _sync() {
    final progress = widget.progress.value.clamp(0.0, 1.0);
    _percent = (progress * 100).round();
    if (_visible && _theme.amplitudeForProgress(progress) > 0) {
      _phase.start();
    } else {
      _phase.stop();
    }
  }

  @override
  void dispose() {
    widget.progress.removeListener(_onProgress);
    _phase.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final track =
        widget.trackColor ??
        _theme.trackColor(M3ETheme.of(context).colorScheme);
    return Semantics(
      label: widget.semanticsLabel,
      role: SemanticsRole.progressBar,
      minValue: '0',
      maxValue: '100',
      value: '$_percent%',
      child: RepaintBoundary(
        child: LayoutBuilder(
          builder: (context, constraints) {
            final side = constraints.biggest.shortestSide;
            return CustomPaint(
              size: Size.square(side.isFinite ? side : _theme.wavySize),
              painter: _RingPainter(
                progress: widget.progress,
                phase: _phase,
                theme: _theme,
                color: widget.color,
                trackColor: track,
                strokeWidth: widget.strokeWidth,
              ),
            );
          },
        ),
      ),
    );
  }
}

class _RingPainter extends CustomPainter {
  _RingPainter({
    required this.progress,
    required this.phase,
    required this.theme,
    required this.color,
    required this.trackColor,
    required this.strokeWidth,
  }) : super(repaint: Listenable.merge([progress, phase]));

  final ValueListenable<double> progress;
  final DecorativePhase phase;
  final M3ECircularProgressTheme theme;
  final Color color;
  final Color trackColor;
  final double? strokeWidth;

  @override
  void paint(Canvas canvas, Size size) {
    final value = progress.value.clamp(0.0, 1.0);
    M3ECircularWavyProgressPainter(
      progress: value,
      activeColor: color,
      trackColor: trackColor,
      strokeWidth: strokeWidth ?? theme.defaultStrokeWidth,
      trackStrokeWidth: strokeWidth ?? theme.trackStrokeWidth,
      gapSize: theme.gapSize,
      amplitudeFactor: theme.amplitudeForProgress(value),
      maxAmplitude: theme.waveAmplitude,
      wavelength: theme.wavelength,
      phase: phase.value * 2 * math.pi,
    ).paint(canvas, size);
  }

  @override
  bool shouldRepaint(_RingPainter oldDelegate) =>
      progress != oldDelegate.progress ||
      phase != oldDelegate.phase ||
      theme != oldDelegate.theme ||
      color != oldDelegate.color ||
      trackColor != oldDelegate.trackColor ||
      strokeWidth != oldDelegate.strokeWidth;
}
