import 'dart:math' as math;

import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';
import 'package:mornye/theme/app_motion.dart';
import 'package:mornye/theme/material_motion.dart';
import 'package:mornye/widgets/decorative_phase.dart';

/// A gesture or an entrance follows vsync. Once the controls have settled,
/// drifting shapes can share the decorative clock. With reduced motion the
/// step can stop altogether once any delayed state changes have happened.
enum StagePace { moving, idle, waiting, still }

class StageClock {
  StageClock(TickerProvider vsync, this._advance, {this.settleSeconds = 1}) {
    _display = vsync.createTicker(_tick);
  }

  final StagePace Function(double seconds) _advance;

  /// A step can still be showing delayed feedback after the last tap.
  /// A picture whose motion is entirely in its springs needs no extra time.
  final double settleSeconds;
  late final Ticker _display;
  late final _decoration = DecorativeFrameTicker(_tick);
  bool _visible = false;
  bool _fullRate = false;
  Duration? _last;
  double _sinceInput = 0;

  bool get isActive => _display.isActive || _decoration.isActive;

  /// Called as the flow builds. Discovery, restored setup data and a changed
  /// accessibility preference can all arrive while the scene is standing still.
  void sync(BuildContext context, {bool enabled = true, bool leaving = false}) {
    _visible =
        enabled &&
        TickerMode.valuesOf(context).enabled &&
        (leaving || ModalRoute.isCurrentOf(context) != false);
    _fullRate =
        MaterialMotionScope.of(context, MotionArea.pictures) ==
        MaterialMotionTier.flagship;
    if (!_visible) {
      _stop();
    } else if (!isActive) {
      wake();
    }
  }

  void wake() {
    _sinceInput = 0;
    if (!_visible || _display.isActive) return;
    _decoration.stop();
    _display.start();
  }

  void _tick(Duration _) {
    // Both tickers start their own elapsed time at zero. Use their common
    // frame time so switching between them never rewinds a spring.
    final now = SchedulerBinding.instance.currentFrameTimeStamp;
    final last = _last;
    _last = now;
    final seconds = last == null
        ? 0.0
        : math.min(.05, (now - last).inMicroseconds / 1e6) /
              MotionPace.timeScale;
    _sinceInput += seconds;
    final pace = _advance(seconds);
    if (!_visible) return;
    if (pace == StagePace.still && _sinceInput >= settleSeconds) {
      _stop();
    } else if (pace == StagePace.moving ||
        pace == StagePace.idle && (_fullRate || _sinceInput < settleSeconds)) {
      if (!_display.isActive) {
        _decoration.stop();
        _display.start();
      }
    } else if (!_decoration.isActive) {
      _display.stop();
      _decoration.start();
    }
  }

  void _stop() {
    _last = null;
    _display.stop();
    _decoration.stop();
  }

  void dispose() {
    _visible = false;
    _display.dispose();
    _decoration.dispose();
  }
}
