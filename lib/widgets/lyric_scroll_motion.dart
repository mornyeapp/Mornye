import 'dart:math' as math;

import 'package:flutter/physics.dart';
import 'package:flutter/rendering.dart';
import 'package:material_ui/material_ui.dart';

/// Shares the translation with the row's edge fade during paint. The list
/// and the stagger use the same clock but finish at different times.
class LyricScrollTranslation {
  double _offset = 0;
  double get offset => _offset;
}

/// One shared clock adds a small, staggered spring to upcoming visible rows.
/// Only painting moves: lyric timings and list extents stay fixed.
class LyricScrollMotion extends SingleChildRenderObjectWidget {
  const LyricScrollMotion({
    super.key,
    required this.progress,
    required this.distance,
    required this.rowsAfterFocus,
    required Widget super.child,
    this.enabled = true,
    this.motionRevision = 0,
    this.previousProgress = 1,
    this.translation,
  });

  final Animation<double> progress;
  final double distance;
  final int rowsAfterFocus;
  final bool enabled;
  final LyricScrollTranslation? translation;

  /// A new shared scroll preserves each row's unfinished visual displacement.
  final int motionRevision;
  final double previousProgress;

  static const duration = Duration(seconds: 1);

  /// How much later each row follows the one above it, for the first
  /// [_trailingRows]: the lines pull each other up. Going back they close in
  /// on each other instead, so they keep nearer together.
  static const _trail = 0.055, _trailBack = 0.035;
  static const _trailingRows = 7;

  /// The list scroll to a new line. It starts from rest with no acceleration
  /// either and settles without overshoot. A plain critically damped spring
  /// accelerates hardest on its first frame, which read as a jerk, above all
  /// when that frame was late; this one arrives just as soon.
  static const scrollDuration = Duration(milliseconds: 550);
  static final Curve scrollCurve = _SoftSpringCurve(20, scrollDuration);

  // Softer than the scroll, so later rows keep trailing it.
  static final _spring = SpringSimulation(
    SpringDescription.withDampingRatio(mass: 1, stiffness: 121, ratio: 0.85),
    0,
    1,
    0,
  );

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderLyricScrollMotion()
        ..update(this, enabled && !MediaQuery.disableAnimationsOf(context));

  @override
  void updateRenderObject(BuildContext context, RenderObject renderObject) {
    (renderObject as _RenderLyricScrollMotion).update(
      this,
      enabled && !MediaQuery.disableAnimationsOf(context),
    );
  }
}

/// The shared clock moves several rows at once. Keep the translation in
/// paint so none of them needs a widget build or a new matrix each frame.
class _RenderLyricScrollMotion extends RenderProxyBox {
  Animation<double>? _progress;
  LyricScrollTranslation? _translation;
  int _revision = 0;
  double _distance = 0;
  double _delay = 0;
  double _initialOffset = 0;
  double _dy = 0;

  void update(LyricScrollMotion motion, bool enabled) {
    if (!enabled) {
      _initialOffset = 0;
    } else if (_revision != motion.motionRevision) {
      // A fast phrase can interrupt the spring, even on the row that has
      // just become the focus. Carry over exactly what was on screen.
      _initialOffset = _offset(motion.previousProgress);
    }
    _revision = motion.motionRevision;
    _translation = motion.translation;
    _distance = enabled && motion.rowsAfterFocus > 0
        ? motion.distance.clamp(-96.0, 96.0)
        : 0;
    _delay =
        motion.rowsAfterFocus.clamp(1, LyricScrollMotion._trailingRows) *
        (_distance > 0
            ? LyricScrollMotion._trail
            : LyricScrollMotion._trailBack);
    final progress = _initialOffset == 0 && _distance == 0
        ? null
        : motion.progress;
    if (_progress != progress) {
      if (attached) _progress?.removeListener(_tick);
      _progress = progress;
      if (attached) _progress?.addListener(_tick);
    }
    _tick();
  }

  double _offset(double progress) {
    if (progress >= 1) return 0;
    final t = progress * LyricScrollMotion.duration.inMilliseconds / 1000;
    final scroll = LyricScrollMotion.scrollCurve.transform(
      (t * 1000 / LyricScrollMotion.scrollDuration.inMilliseconds).clamp(
        0.0,
        1.0,
      ),
    );
    final inherited = _initialOffset * (1 - scroll);
    if (_distance == 0) return inherited;
    final following = t <= _delay
        ? 0.0
        : LyricScrollMotion._spring.x(t - _delay);
    return inherited + _distance * (scroll - following);
  }

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _progress?.addListener(_tick);
    _tick();
  }

  @override
  void detach() {
    _progress?.removeListener(_tick);
    super.detach();
  }

  void _tick() {
    final dy = _offset(_progress?.value ?? 1);
    _translation?._offset = dy;
    if (_dy == dy) return;
    _dy = dy;
    markNeedsPaint();
    markNeedsSemanticsUpdate();
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    super.paint(context, offset.translate(0, _dy));
  }

  @override
  void applyPaintTransform(RenderBox child, Matrix4 transform) {
    transform.translateByDouble(0, _dy, 0, 1);
  }

  @override
  bool hitTest(BoxHitTestResult result, {required Offset position}) {
    if (_dy == 0) return super.hitTest(result, position: position);
    return result.addWithPaintOffset(
      offset: Offset(0, _dy),
      position: position,
      hitTest: (result, transformed) =>
          super.hitTest(result, position: transformed),
    );
  }
}

/// Two critically damped springs in a row, the second following the first:
/// position, speed and acceleration all start at zero. Sampled over
/// [duration] and scaled to end exactly at 1. [rate] is in 1/s.
class _SoftSpringCurve extends Curve {
  _SoftSpringCurve(this.rate, Duration duration)
    : _seconds = duration.inMicroseconds / Duration.microsecondsPerSecond {
    _end = _position(_seconds);
  }

  final double rate;
  final double _seconds;
  late final double _end;

  double _position(double seconds) {
    final x = rate * seconds;
    return 1 - math.exp(-x) * (1 + x + x * x / 2);
  }

  @override
  double transformInternal(double t) => _position(t * _seconds) / _end;
}
