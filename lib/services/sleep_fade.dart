import 'dart:async';
import 'dart:math' as math;

import 'package:mornye/services/playback_deck.dart' show playbackSleepGain;

/// Moves [playbackSleepGain] for the sleep timer: down over the last minute
/// before it stops playback, and back up when the timer is moved or turned
/// off meanwhile. It counts its own steps, so the clock being set changes
/// nothing.
class SleepFade {
  /// How long the music takes to fall silent.
  static const length = Duration(minutes: 1);

  static const _step = Duration(milliseconds: 250);
  static const _riseStep = Duration(milliseconds: 50);
  static const _rise = Duration(seconds: 2);

  Timer? _wait;
  Timer? _ramp;

  /// The gain with [share] of the fade left, from 1 to 0. Squared, so it
  /// falls evenly to the ear and is near silence at the end.
  static double gainFor(double share) {
    final left = share.clamp(0.0, 1.0);
    return left * left;
  }

  /// Fades out so that silence comes in [left]: over [length], or over all
  /// of a shorter time.
  void follow(Duration left) {
    _stop();
    if (left <= length) {
      _fall(left);
      return;
    }
    release();
    _wait = Timer(left - length, () => _fall(length));
  }

  /// Back to full volume over a moment, for a timer moved or turned off
  /// while the music was already soft.
  void release() {
    _stop();
    final from = playbackSleepGain.value;
    if (from >= 1) return;
    _ramp = Timer.periodic(_riseStep, (timer) {
      final share =
          timer.tick * _riseStep.inMicroseconds / _rise.inMicroseconds;
      if (share >= 1) timer.cancel();
      playbackSleepGain.value = share >= 1 ? 1 : from + (1 - from) * share;
    });
  }

  /// Full volume at once, for playback that has stopped.
  void reset() {
    _stop();
    playbackSleepGain.value = 1;
  }

  void _fall(Duration over) {
    _stop();
    final from = playbackSleepGain.value;
    final total = math.max(1, over.inMicroseconds);
    _ramp = Timer.periodic(_step, (timer) {
      final share = 1 - timer.tick * _step.inMicroseconds / total;
      playbackSleepGain.value = from * gainFor(share);
      if (share <= 0) timer.cancel();
    });
  }

  void _stop() {
    _wait?.cancel();
    _wait = null;
    _ramp?.cancel();
    _ramp = null;
  }
}
