import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart';
import 'package:material_3_expressive/components/sliders/components/m3e_slider_track_painter.dart';
import 'package:material_3_expressive/material_3_expressive.dart';
import 'package:mornye/theme/app_motion.dart';
import 'package:mornye/widgets/decorative_phase.dart';
import 'package:mornye/widgets/settings_group.dart'
    show materialRefreshedLayout;
import 'package:mornye/widgets/slider_hold.dart' show springHold;

/// Expressive track motion around the native slider's seeking and accessibility.
class ExpressiveSeekTrack extends StatefulWidget {
  const ExpressiveSeekTrack({
    super.key,
    required this.playing,
    required this.child,
    this.held = false,
  });

  final bool playing;
  final Widget child;

  /// A finger is scrubbing: in the refreshed Material look the track
  /// doubles to [heldTrack] and the handle grows to [heldHandle] until it
  /// lets go.
  final bool held;

  static const double restTrack = 4;
  static const double heldTrack = 8;
  static const Size restHandle = Size(4, 24);
  static const Size heldHandle = Size(4, 32);

  @override
  State<ExpressiveSeekTrack> createState() => _ExpressiveSeekTrackState();
}

class _ExpressiveSeekTrackState extends State<ExpressiveSeekTrack>
    with TickerProviderStateMixin {
  final _phase = DecorativePhase(const Duration(milliseconds: 1800));
  late final _amplitude =
      AnimationController(
        vsync: this,
        duration: const Duration(milliseconds: 250),
      )..addStatusListener((status) {
        if (status == AnimationStatus.dismissed) _phase.stop();
      });
  late final _amplitudeCurve = CurvedAnimation(
    parent: _amplitude,
    curve: Curves.easeInOutCubic,
  );
  late final _hold = AnimationController.unbounded(vsync: this);
  late final _animation = Listenable.merge([_phase, _amplitude, _hold]);
  late final _trackShape = ExpressiveSeekTrackShape(
    phase: _phase,
    amplitude: _amplitudeCurve,
    hold: _hold,
  );
  late final _thumbShape = _HeldHandleShape(_hold);
  bool _motionEnabled = false;
  bool _answersHold = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _motionEnabled =
        !MediaQuery.disableAnimationsOf(context) &&
        TickerMode.valuesOf(context).enabled;
    _answersHold = materialRefreshedLayout(context);
    _syncHold();
    final motion = AppMotion.effects(
      context,
      const AppMotionSpec(Duration(milliseconds: 250), Curves.easeInOutCubic),
    );
    _amplitude.duration = motion.duration;
    _amplitudeCurve.curve = motion.curve;
    _amplitudeCurve.reverseCurve = motion.leaving;
    _syncAnimation();
  }

  @override
  void didUpdateWidget(ExpressiveSeekTrack oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.playing != widget.playing) _syncAnimation();
    if (oldWidget.held != widget.held) _syncHold();
  }

  void _syncHold() => springHold(
    _hold,
    _answersHold && widget.held,
    still: MediaQuery.disableAnimationsOf(context),
  );

  void _syncAnimation() {
    if (!_motionEnabled) {
      _phase.stop();
      _amplitude.value = 0;
    } else if (widget.playing) {
      _phase.start();
      _amplitude.forward();
    } else {
      _amplitude.reverse();
      if (_amplitude.isDismissed) _phase.stop();
    }
  }

  @override
  void dispose() {
    _hold.dispose();
    _amplitudeCurve.dispose();
    _amplitude.dispose();
    _phase.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => RepaintBoundary(
    child: _AnimatedTrackRepaint(
      repaint: _animation,
      child: SliderTheme(
        data: SliderTheme.of(context).copyWith(
          trackHeight: ExpressiveSeekTrack.restTrack,
          trackShape: _trackShape,
          thumbShape: _answersHold ? _thumbShape : const HandleThumbShape(),
          thumbSize: const WidgetStatePropertyAll(
            ExpressiveSeekTrack.restHandle,
          ),
        ),
        child: widget.child,
      ),
    ),
  );
}

/// The handle bar, grown toward [ExpressiveSeekTrack.heldHandle] by [hold].
class _HeldHandleShape extends HandleThumbShape {
  const _HeldHandleShape(this.hold);

  final Animation<double> hold;

  @override
  void paint(
    PaintingContext context,
    Offset center, {
    required Animation<double> activationAnimation,
    required Animation<double> enableAnimation,
    required bool isDiscrete,
    required TextPainter labelPainter,
    required RenderBox parentBox,
    required SliderThemeData sliderTheme,
    required TextDirection textDirection,
    required double value,
    required double textScaleFactor,
    required Size sizeWithOverflow,
  }) {
    final t = hold.value;
    super.paint(
      context,
      center,
      activationAnimation: activationAnimation,
      enableAnimation: enableAnimation,
      isDiscrete: isDiscrete,
      labelPainter: labelPainter,
      parentBox: parentBox,
      sliderTheme: t <= 0
          ? sliderTheme
          : sliderTheme.copyWith(
              thumbSize: WidgetStatePropertyAll(
                Size.lerp(
                  ExpressiveSeekTrack.restHandle,
                  ExpressiveSeekTrack.heldHandle,
                  t,
                ),
              ),
            ),
      textDirection: textDirection,
      value: value,
      textScaleFactor: textScaleFactor,
      sizeWithOverflow: sizeWithOverflow,
    );
  }
}

/// A wave tick changes paint only. In particular it must not invalidate the
/// SliderTheme dependency of the native slider on every tick.
class _AnimatedTrackRepaint extends SingleChildRenderObjectWidget {
  const _AnimatedTrackRepaint({required this.repaint, required super.child});

  final Listenable repaint;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderAnimatedTrackRepaint(repaint);

  @override
  void updateRenderObject(
    BuildContext context,
    _RenderAnimatedTrackRepaint renderObject,
  ) => renderObject.repaint = repaint;
}

class _RenderAnimatedTrackRepaint extends RenderProxyBox {
  _RenderAnimatedTrackRepaint(this._repaint);

  Listenable _repaint;

  set repaint(Listenable value) {
    if (identical(value, _repaint)) return;
    if (attached) _repaint.removeListener(markNeedsPaint);
    _repaint = value;
    if (attached) _repaint.addListener(markNeedsPaint);
    markNeedsPaint();
  }

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _repaint.addListener(markNeedsPaint);
  }

  @override
  void detach() {
    _repaint.removeListener(markNeedsPaint);
    super.detach();
  }
}

/// Uses the package's wave renderer without changing the slider gesture cycle.
class ExpressiveSeekTrackShape extends RoundedRectSliderTrackShape {
  const ExpressiveSeekTrackShape({
    required ValueListenable<double> phase,
    required Animation<double> amplitude,
    ValueListenable<double>? hold,
  }) : _phase = phase,
       _amplitude = amplitude,
       _hold = hold;

  final ValueListenable<double> _phase;
  final Animation<double> _amplitude;
  final ValueListenable<double>? _hold;

  double get phase => _phase.value * 2 * math.pi;
  double get amplitude => _amplitude.value;

  /// How far a scrub has thickened the track, 0 to 1.
  double get hold => _hold?.value ?? 0;

  @override
  void paint(
    PaintingContext context,
    Offset offset, {
    required RenderBox parentBox,
    required SliderThemeData sliderTheme,
    required Animation<double> enableAnimation,
    required TextDirection textDirection,
    required Offset thumbCenter,
    Offset? secondaryOffset,
    bool isDiscrete = false,
    bool isEnabled = false,
    double additionalActiveTrackHeight = 2,
  }) {
    final preferred = getPreferredRect(
      parentBox: parentBox,
      offset: offset,
      sliderTheme: sliderTheme,
      isEnabled: isEnabled,
      isDiscrete: isDiscrete,
    );
    if (preferred.isEmpty) return;
    // A scrub thickens the track about its centre line; touch and layout
    // keep the resting track.
    final held = hold;
    final track = held <= 0
        ? preferred
        : Rect.fromCenter(
            center: preferred.center,
            width: preferred.width,
            height:
                preferred.height *
                (1 +
                    held *
                        (ExpressiveSeekTrack.heldTrack /
                                ExpressiveSeekTrack.restTrack -
                            1)),
          );
    final rtl = textDirection == TextDirection.rtl;
    final fraction =
        ((rtl ? track.right - thumbCenter.dx : thumbCenter.dx - track.left) /
                track.width)
            .clamp(0.0, 1.0);
    final active = Color.lerp(
      sliderTheme.disabledActiveTrackColor,
      sliderTheme.activeTrackColor,
      enableAnimation.value,
    )!;
    final inactive = Color.lerp(
      sliderTheme.disabledInactiveTrackColor,
      sliderTheme.inactiveTrackColor,
      enableAnimation.value,
    )!;
    final painter = M3ESliderTrackPainter(
      mode: M3ESliderPaintMode.single,
      trackKind: M3ESliderTrackKind.standard,
      activeStartFraction: 0,
      activeEndFraction: fraction,
      tickFractions: const [],
      colors: M3ESliderColors(
        thumb: active,
        activeTrack: active,
        inactiveTrack: inactive,
        activeTick: inactive,
        inactiveTick: active,
        stopIndicator: active,
        valueIndicator: active,
        valueIndicatorLabel: inactive,
      ),
      trackHeight: track.height,
      handleGap: 6,
      handleThickness: 4,
      insideCornerSize: 2,
      cornerRadius: track.height / 2,
      stopIndicatorSize: 4,
      tickSize: 0,
      edgeInset: 2,
      axis: Axis.horizontal,
      // Mirror the complete logical track, including waves and the end marker.
      textDirection: TextDirection.ltr,
      isWavy: amplitude > 0,
      waveAmplitude: 3,
      wavelength: 40,
      phase: phase,
      amplitudeFactor: amplitude,
    );
    final canvas = context.canvas;
    canvas.save();
    canvas.translate(rtl ? track.right : track.left, track.top);
    if (rtl) canvas.scale(-1, 1);
    painter.paint(canvas, track.size);
    canvas.restore();
  }
}
