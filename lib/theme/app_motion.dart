import 'package:flutter/physics.dart';
import 'package:flutter/scheduler.dart' show Ticker, TickerCallback;
import 'package:flutter/widgets.dart';
import 'package:material_ui/material_ui.dart' show Springs;
import 'package:mornye/theme/material_expressive.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/view_display.dart';

/// A duration and curve pair for implicit animations.
@immutable
class AppMotionSpec {
  const AppMotionSpec(this.duration, this.curve);

  final Duration duration;
  final Curve curve;

  /// [curve] for the child a switcher takes away (`switchOutCurve`, or a
  /// `reverseCurve`). Flutter runs that curve backwards, which would hold a
  /// leaving child in place for most of a spring and drop it at the end;
  /// flipped, the child leaves the way the spec moves, fastest first.
  Curve get leaving => curve.flipped;

  AppMotionSpec get paced => MotionPace.timeScale == 1
      ? this
      : AppMotionSpec(MotionPace.duration(duration), curve);
}

/// How fast the app's own motion plays (Settings > Appearance > Animation
/// speed). The presets of [AppMotion] and [MornyeMotion], page pushes, the
/// player's opening and the tab switch follow it. Motion that keeps time
/// with a song (lyrics, the seek bar), a finger's own movement and the
/// framework's built-in component motion do not.
abstract final class MotionPace {
  static double _timeScale = 1;

  /// The factor a designed duration is multiplied by: above 1 is slower.
  static double get timeScale => _timeScale;

  /// Sets the pace from a speed factor, where 2 is twice as fast.
  static set speed(double speed) {
    _timeScale = speed.isFinite && speed > 0 ? 1 / speed : 1;
  }

  static Duration duration(Duration designed) =>
      _timeScale == 1 ? designed : designed * _timeScale;

  /// [designed] with the same shape, played at the pace.
  static SpringDescription spring(SpringDescription designed) => _timeScale == 1
      ? designed
      : SpringDescription(
          mass: designed.mass,
          stiffness: designed.stiffness / (_timeScale * _timeScale),
          damping: designed.damping / _timeScale,
        );
}

/// A [Curve] that follows a spring released from rest at 0 toward 1.
///
/// [duration] is the spring's settling time, so implicit animations driven by
/// this curve end exactly when the physical motion does.
class SpringCurve extends Curve {
  // Share the simulation and its settling-time calculation across controls.
  // Custom springs and user-adjusted timing are never added to a global cache.
  static final standardFast = SpringCurve.of(Springs.standardFastSpatial);
  static final standardDefault = SpringCurve.of(Springs.standardDefaultSpatial);
  static final standardSlow = SpringCurve.of(Springs.standardSlowSpatial);
  static final expressiveFast = SpringCurve.of(Springs.expressiveFastSpatial);
  static final expressiveDefault = SpringCurve.of(
    Springs.expressiveDefaultSpatial,
  );
  static final expressiveSlow = SpringCurve.of(Springs.expressiveSlowSpatial);
  static final effectsFast = SpringCurve.of(Springs.expressiveFastEffects);
  static final effectsDefault = SpringCurve.of(
    Springs.expressiveDefaultEffects,
  );

  SpringCurve.of(SpringDescription spring)
    : this._(SpringSimulation(spring, 0, 1, 0));

  SpringCurve._(this._simulation, {bool stopAtTarget = false})
    : duration = _settleTime(_simulation, stopAtTarget);

  final SpringSimulation _simulation;
  final Duration duration;

  static Duration _settleTime(SpringSimulation simulation, bool stopAtTarget) {
    const step = 1 / 1000;
    var settledSince = 0.0;
    for (var t = 0.0; t < 2; t += step) {
      final position = simulation.x(t);
      if (stopAtTarget && position >= 1) {
        return Duration(microseconds: (t * 1e6).round());
      }
      final settled =
          (position - 1).abs() < 0.002 && simulation.dx(t).abs() < 0.02;
      if (!settled) {
        settledSince = t + step;
      } else if (t - settledSince >= 0.05) {
        break;
      }
    }
    return Duration(microseconds: (settledSince * 1e6).round());
  }

  @override
  double transformInternal(double t) =>
      _simulation.x(t * duration.inMicroseconds / 1e6);
}

/// Follow the control points of [source] even when a finger moves by less
/// than Flutter's default time tolerance. Rounding the time and then easing
/// again can otherwise hold a moving card in place for a frame.
///
/// An [inverse] is only defined for curves that rise monotonically.
class MotionCubic extends Curve {
  const MotionCubic(this.source, {this.inverse = false});

  final Curve source;
  final bool inverse;

  static double _point(double t, double first, double second) {
    final rest = 1 - t;
    return t * (3 * rest * (rest * first + t * second) + t * t);
  }

  @override
  double transformInternal(double t) {
    final curve = source;
    if (curve is! Cubic) {
      return inverse ? curveTimeFor(curve, t) : curve.transform(t);
    }
    // Both axes of the page curves are monotone. Swap them to find the
    // gesture time directly, with no second search over an eased value.
    final x1 = inverse ? curve.b : curve.a;
    final x2 = inverse ? curve.d : curve.c;
    var low = 0.0;
    var high = 1.0;
    for (var i = 0; i < 24; i++) {
      final mid = (low + high) / 2;
      if (_point(mid, x1, x2) < t) {
        low = mid;
      } else {
        high = mid;
      }
    }
    final at = (low + high) / 2;
    return inverse
        ? _point(at, curve.a, curve.c)
        : _point(at, curve.b, curve.d);
  }
}

/// The time at which [curve], which must only rise, reaches [value].
double curveTimeFor(Curve curve, double value) {
  if (value <= 0) return 0;
  if (value >= 1) return 1;
  var low = 0.0;
  var high = 1.0;
  for (var i = 0; i < 24; i++) {
    final middle = (low + high) / 2;
    if (curve.transform(middle) < value) {
      low = middle;
    } else {
      high = middle;
    }
  }
  return (low + high) / 2;
}

/// A display can still report its idle rate while delivering faster frames.
/// Infer a shorter period only from matching ticks of this run. A held
/// opening can have just one sample before its first visible frame.
class _FasterFrames {
  int _previous = 0;
  Duration? _reported;
  Duration? _observed;

  void reset() {
    _reported = null;
    _observed = null;
    _previous = 0;
  }

  Duration interval(Duration reported, Duration step, Duration? held) {
    if (reported != _reported) {
      reset();
      _reported = reported;
    }
    final sample = held ?? step;
    final micros = sample.inMicroseconds;
    final period = reported.inMicroseconds;
    final matches = (micros - _previous).abs() <= 500;
    // Ignore small jitter and tiny partial frames around a restart.
    if (micros >= period ~/ 4 &&
        micros * 5 < period * 4 &&
        (held != null || matches)) {
      _observed = sample;
    } else if (_observed case final observed?) {
      // Leave half-rate ticks to the gradual catch-up below. Two long
      // stalls, even if uneven, mean we cannot count on fast ticks now.
      final late = observed.inMicroseconds * SteadyStartTicks._late;
      if (micros > late && _previous > late) _observed = null;
    }
    _previous = step.inMicroseconds;
    return _observed ?? reported;
  }
}

/// Ticks that leave out the time a transition's first frames took.
///
/// A new page's first frames are its heaviest, and a ticker counts the time
/// they took: the next frame would show the transition already well under
/// way. Here a late frame among a run's first counts as one frame, so the
/// transition starts late and plays whole.
class SteadyStartTicks implements TickerProvider {
  const SteadyStartTicks(
    this.vsync, {
    this.held,
    this.enabled,
    this.smoothGaps = false,
    this.catchUpAfter,
  });

  final TickerProvider vsync;

  /// A controller shared with another transition can pass its ticks
  /// through unchanged, then start fresh when the next entrance begins.
  final bool Function()? enabled;

  /// True while a run that has not moved yet should stay at its start. No
  /// run waits longer than [holdLimit].
  final bool Function()? held;

  /// For an autonomous page transition, spread an occasional missed frame
  /// over the next few ticks. Never use this to sample a finger or playback.
  final bool smoothGaps;

  /// An interactive control should already be in place after a long stall.
  /// Page entrances leave this unset to keep the full opening.
  final Duration? catchUpAfter;

  /// The longest a run stays at its start: past it, waiting reads as a
  /// touch that did nothing.
  static const Duration holdLimit = Duration(milliseconds: 200);

  /// A frame is late when it brings more than this many frames at once.
  static const double _late = 2.5;

  /// Cover the first three frames and the same opening at higher refresh
  /// rates. Count real time here so a slow device cannot prolong the window.
  static const int _first = 3;
  static const Duration _opening = Duration(milliseconds: 50);

  // Treat a 100 ms gap consistently when the display's frame timestamps
  // round down. Allow the same half millisecond as for matching intervals.
  static const Duration _pause = Duration(microseconds: 99500);

  // Settings can still be around halfway through a close at 125 ms.
  // Cover that part of the spring without extending the wall-time limit.
  static const Duration _recovery = Duration(milliseconds: 150);

  // One listener for the app. It holds no reference to a page or its clocks.
  static final _visibility = _MotionVisibility();

  /// The lead for an entrance that must already show on its first frame.
  /// Keep the 60 Hz lead on a slow or missing display: a low idle rate
  /// reported before the touch must not skip most of the entrance.
  static Duration frameFor(BuildContext context) {
    final rate = displayOf(View.maybeOf(context))?.refreshRate;
    final frame = frameForRate(rate != null && rate > 60 ? rate : 60);
    // At half speed on a 480 Hz display, one tick of the effects spring
    // still rounds to zero alpha. Its first visible sample is at 2 ms
    // of designed time. Only the entrance lead needs this minimum.
    final visible = MotionPace.duration(const Duration(milliseconds: 2));
    return frame < visible ? visible : frame;
  }

  @visibleForTesting
  static Duration frameForRate(double? rate) {
    final hz = rate != null && rate.isFinite && rate > 0 ? rate : 60;
    return Duration(microseconds: (1e6 / hz).round());
  }

  // A smaller limit never releases accumulated time in a single frame.
  static Duration _defer(Duration pending, Duration extra, Duration limit) {
    if (pending >= limit) return pending;
    final total = pending + extra;
    return total < limit ? total : limit;
  }

  @override
  Ticker createTicker(TickerCallback onTick) {
    int? startedAt;
    var lastReturn = _visibility.returns;
    var last = Duration.zero;
    var leftOut = Duration.zero;
    var frames = 0;
    var openingEnd = Duration.zero;
    var lastRegular = Duration.zero;
    var slowerInterval = Duration.zero;
    var slower = false;
    var shortest = _pause;
    var pending = Duration.zero;
    final faster = smoothGaps ? _FasterFrames() : null;
    return vsync.createTicker((elapsed) {
      if (!(enabled?.call() ?? true)) {
        startedAt = null;
        onTick(elapsed);
        return;
      }
      // A run restarted inside a frame can have a first tick later than
      // the last tick of the previous run. Compare their actual start times.
      final binding = WidgetsBinding.instance;
      final start =
          binding.currentFrameTimeStamp.inMicroseconds - elapsed.inMicroseconds;
      final newRun = startedAt != start;
      final resumed = !newRun && lastReturn != _visibility.returns;
      lastReturn = _visibility.returns;
      if (newRun) {
        startedAt = start;
        last = Duration.zero;
        leftOut = Duration.zero;
        frames = 0;
        lastRegular = Duration.zero;
        slowerInterval = Duration.zero;
        slower = false;
        shortest = _pause;
        pending = Duration.zero;
        faster?.reset();
      }
      final previous = last;
      last = elapsed;
      final step = elapsed - previous;
      if (frames == 0 && elapsed < holdLimit && (held?.call() ?? false)) {
        // None of the wait counts, but it shows the display's cadence.
        // A missed tick just as the cover arrives is then a cold gap too.
        if (smoothGaps && step > Duration.zero && step < shortest) {
          shortest = step;
        }
        leftOut = elapsed;
        return;
      }
      final catchUp = catchUpAfter;
      if (catchUp != null && step >= catchUp) {
        faster?.reset();
        leftOut = pending = Duration.zero;
        lastRegular = Duration.zero;
        slowerInterval = Duration.zero;
        slower = false;
        shortest = _pause;
        frames = _first;
        onTick(elapsed);
        return;
      }
      if (step > Duration.zero) {
        final opening = frames < _first || previous < openingEnd;
        final onPace = lastRegular > Duration.zero;
        if (smoothGaps && !onPace && step < shortest) shortest = step;
        var late = false;
        var trimmed = false;
        var stepLimit = Duration.zero;
        if (opening || smoothGaps) {
          // The display may also slow down after the touch. Use its current
          // interval when deciding which frames can make up lost time.
          final dispatcher = binding.platformDispatcher;
          final display =
              displayOf(dispatcher.implicitView) ??
              dispatcher.displays.firstOrNull;
          var frame = frameForRate(display?.refreshRate);
          if (smoothGaps) {
            frame = faster!.interval(
              frame,
              step,
              frames == 0 && previous > Duration.zero ? shortest : null,
            );
            stepLimit = frame * 1.5;
            // The reported rate can stay high after a panel slows down.
            // Smooth one missed tick, then follow matching slower ticks.
            // A stall can interrupt that cadence but never establish it.
            if (step <= stepLimit || step >= _pause) {
              slowerInterval = Duration.zero;
              slower = false;
            } else if (step <= frame * _late) {
              slower = (step - slowerInterval).inMicroseconds.abs() <= 500;
              slowerInterval = step;
            } else if (!slower) {
              slowerInterval = Duration.zero;
            }
            if (slower) {
              frame = slowerInterval;
              stepLimit = frame * 1.5;
            }
          }
          if (frames == 0) {
            // Round to the nearest frame, excluding any hold before it.
            openingEnd = previous + _opening - frame * 0.5;
          }
          late = step > frame * _late;
          // A held route has yet to draw any motion. When its first free
          // tick is missing, start one frame into the spring. Advancing even
          // one and a half here more than doubles its first spatial step.
          final missedStart =
              smoothGaps &&
              frames == 0 &&
              previous > Duration.zero &&
              shortest <= stepLimit &&
              step > stepLimit;
          // A backgrounded sheet can have its first long gap before the
          // third tick. Let it finish instead of replaying the close.
          if ((late || missedStart) && !(resumed && step >= _pause)) {
            // A cold image can stall twice. The first pause may have used up
            // the wall-clock window with only a few frames drawn. Protect the
            // remaining opening on a display that has shown a regular tick,
            // for at most one extra window. Never extend a resume this way.
            if (opening ||
                (smoothGaps &&
                    onPace &&
                    step < _pause &&
                    previous < openingEnd + _opening &&
                    previous - leftOut - pending < _opening - frame * 0.5)) {
              leftOut += step - frame;
              trimmed = true;
            }
          }
        }
        if (smoothGaps && !trimmed) {
          // Catch up by at most a third of each regular interval.
          if (step >= _pause) {
            faster?.reset();
            // One stall just after a regular tick can skip most of a cold
            // opening. Bound the visible age as well as the time since the
            // first tick. A second stall pays back at most a third of its
            // interval. A resume or a gap of 200 ms clears all delay.
            final live = !resumed && step < holdLimit;
            if (live &&
                late &&
                onPace &&
                previous < holdLimit &&
                previous - lastRegular < _opening &&
                previous - leftOut < _recovery) {
              pending = _defer(pending, step - stepLimit, _recovery);
            } else if (live && pending > _opening && pending > step ~/ 3) {
              pending -= step ~/ 3;
            } else {
              pending = Duration.zero;
            }
            lastRegular = Duration.zero;
            shortest = _pause;
          } else if (step <= stepLimit) {
            lastRegular = elapsed;
            if (pending > Duration.zero) {
              // Give back a quarter of a slower frame over three ticks.
              final extra = step ~/ (slower ? 12 : 3);
              pending = pending > extra ? pending - extra : Duration.zero;
            }
          } else if (!onPace) {
            // The first few frames can all be late. Compare them with the
            // fastest interval actually seen and defer at most one gap.
            // A steady slow display adds no delay, even at a high Hz setting.
            if (previous < holdLimit && step > shortest) {
              final gap = step - stepLimit;
              pending = _defer(
                pending,
                step - shortest,
                gap < _opening ? gap : _opening,
              );
            }
          } else {
            // Several short gaps can use up the opening before its motion
            // has been shown. For a large stall count from the visible
            // start. A steady slower cadence still uses wall time and
            // loses the extra allowance once regular ticks stop coming.
            final end = openingEnd + _opening;
            final age = late ? previous - leftOut : previous;
            final catchingUp =
                previous - pending < end ||
                (leftOut > Duration.zero && age < holdLimit);
            final cold =
                previous < end ||
                (catchingUp && previous - lastRegular < _pause);
            final limit = cold ? _opening : const Duration(milliseconds: 24);
            pending = _defer(pending, step - stepLimit, limit);
          }
        }
        frames++;
      }
      final time = elapsed - leftOut;
      onTick(smoothGaps ? time - pending : time);
    });
  }
}

// Changing window focus alone is common on desktop. Only count a return
// when the app actually disappeared, including a pause without a hide event.
class _MotionVisibility with WidgetsBindingObserver {
  _MotionVisibility() {
    WidgetsBinding.instance.addObserver(this);
  }

  int returns = 0;
  bool _away = false;

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final away =
        state == AppLifecycleState.hidden ||
        state == AppLifecycleState.paused ||
        state == AppLifecycleState.detached;
    if (_away && !away) returns++;
    _away = away;
  }
}

/// Start partway along a simulation, keeping its position and velocity
/// on the same curve. A first paint can then already show a small movement.
class TimeShiftedSimulation extends Simulation {
  TimeShiftedSimulation(this.simulation, this.seconds)
    : super(tolerance: simulation.tolerance);

  final Simulation simulation;
  final double seconds;

  @override
  double x(double time) => simulation.x(time + seconds);

  @override
  double dx(double time) => simulation.dx(time + seconds);

  @override
  bool isDone(double time) => simulation.isDone(time + seconds);
}

/// Finishing a pop can remove the route and release a Hero placeholder.
/// Wait until after layout and leave a reversed or held transition alone.
void settleRouteAfterBuild(AnimationController clock, bool Function() still) {
  final direction = clock.status;
  WidgetsBinding.instance.addPostFrameCallback((_) {
    if (!clock.isAnimating || clock.status != direction || !still()) return;
    clock.value = direction == AnimationStatus.reverse ? 0 : 1;
  });
}

/// A route whose transition waits out its own slow first frames, on
/// [SteadyStartTicks].
mixin SteadyStartRoute<T> on TransitionRoute<T> {
  int _holds = 0;

  @protected
  bool get smoothFrameGaps => false;

  @override
  void handleCancelBackGesture() {
    if (isCurrent && !controller!.isCompleted) {
      // The page can be removed mid-return. Disposal cancels the ticker
      // without a final animation status, and detaches the navigator.
      final owner = navigator!;
      controller!.forward().whenCompleteOrCancel(() {
        if (owner.mounted) owner.didStopUserGesture();
      });
      return;
    }
    // The framework only restores the current route. A dialog may already
    // cover a page that the system swipe left partway through its pop.
    if (!isCurrent && isActive) controller!.value = 1;
    super.handleCancelBackGesture();
  }

  /// The real transition, even during the offstage layout used by Hero.
  Animation<double>? get entranceAnimation => controller?.view;

  /// Keeps the entrance at its start until [ready] completes, for a page
  /// that needs a moment before it can show whole. Bounded by
  /// [SteadyStartTicks.holdLimit]; an entrance already moving is left alone.
  void holdStart(Future<void> ready) {
    final controller = this.controller;
    if (controller == null ||
        controller.status != AnimationStatus.forward ||
        controller.value > 0) {
      return;
    }
    _holds++;
    void release([Object? _]) => _holds--;
    ready.then(release, onError: release);
  }

  @override
  AnimationController createAnimationController() => AnimationController(
    duration: transitionDuration,
    reverseDuration: reverseTransitionDuration,
    debugLabel: debugLabel,
    vsync: SteadyStartTicks(
      navigator!,
      smoothGaps: smoothFrameGaps,
      held: () => _holds > 0 && controller?.status == AnimationStatus.forward,
    ),
  );
}

/// Apple-style springs for the Mornye theme.
///
/// A spring is named the way SwiftUI's `spring(duration:bounce:)` names it:
/// by the time its motion reads as done and by its bounce. The system's
/// default spring (`smooth`) has no bounce, and so do these, except
/// [snappy]. A spring moves most of the way early and settles in a long,
/// quiet tail, so its [AppMotionSpec.duration] is longer than its name.
abstract final class MornyeMotion {
  static SpringDescription _spring(int milliseconds, [double bounce = 0]) =>
      SpringDescription.withDurationAndBounce(
        duration: Duration(milliseconds: milliseconds),
        bounce: bounce,
      );

  static final SpringDescription _fastSpring = _spring(250);
  static final SpringDescription _standardSpring = _spring(350);
  static final SpringDescription _slowSpring = _spring(500);
  static final SpringDescription _snappySpring = _spring(350, 0.15);
  static final SpringDescription _carrySpring = _spring(480, 0.15);
  static final SpringDescription _landingSpring = _spring(500, 0.22);
  static final SpringDescription _replaceSpring = _spring(480, 0.38);
  static final SpringDescription _stepForwardSpring = _spring(560, 0.35);
  static final SpringDescription _glassPressSpring = _spring(300, 0.25);
  static final SpringDescription _glassMorphSpring = _spring(480, 0.22);
  static final SpringDescription _effectsFastSpring = _spring(150);
  static final SpringDescription _effectsSpring = _spring(250);

  /// Small controls: a press, a check, a chip, a hover.
  static SpringDescription get fastSpring => MotionPace.spring(_fastSpring);

  /// Content that moves or resizes: rows, panels, a selection.
  static SpringDescription get standardSpring =>
      MotionPace.spring(_standardSpring);

  /// Full-screen surfaces, at the pace of the system's default spring.
  static SpringDescription get slowSpring => MotionPace.spring(_slowSpring);

  /// A control with a physical feel that lands with a slight bounce, as the
  /// system's `snappy` spring: a switch thumb. Not for a surface whose size
  /// resizes other content.
  static SpringDescription get snappySpring => MotionPace.spring(_snappySpring);

  /// A selection carried to another slot, in a tab bar or a segmented
  /// control: the bounce of [snappySpring], slow enough to see the glass
  /// travel.
  static SpringDescription get carrySpring => MotionPace.spring(_carrySpring);

  /// A full-screen surface dragged shut: it lands with its weight, a few
  /// points past its resting place, and returns.
  static SpringDescription get landingSpring =>
      MotionPace.spring(_landingSpring);

  /// Tactile Liquid Glass press and release: responsive swell with crisp
  /// elastic rebound, sitting between Apple's `snappy` and `bouncy` presets.
  static SpringDescription get glassPressSpring =>
      MotionPace.spring(_glassPressSpring);

  /// Liquid Glass surface morph: folding bars and pouring menus that expand
  /// smoothly and settle with a subtle ~2% glass overshoot.
  static SpringDescription get glassMorphSpring =>
      MotionPace.spring(_glassMorphSpring);

  /// Opacity and color of small controls.
  static SpringDescription get effectsFastSpring =>
      MotionPace.spring(_effectsFastSpring);

  /// Opacity and color of content.
  static SpringDescription get effectsSpring =>
      MotionPace.spring(_effectsSpring);

  static AppMotionSpec _spec(SpringDescription spring) {
    final curve = SpringCurve.of(spring);
    return AppMotionSpec(curve.duration, curve);
  }

  static final AppMotionSpec _fast = _spec(_fastSpring);
  static final Curve _fastLeaving = _fast.leaving;
  static final AppMotionSpec _standard = _spec(_standardSpring);
  static final AppMotionSpec _slow = _spec(_slowSpring);
  static final AppMotionSpec _snappy = _spec(_snappySpring);
  static final AppMotionSpec _replace = _spec(_replaceSpring);
  static final AppMotionSpec _stepForward = _spec(_stepForwardSpring);
  static final AppMotionSpec _glassPress = _spec(_glassPressSpring);
  static final AppMotionSpec _glassMorph = _spec(_glassMorphSpring);
  static final AppMotionSpec _effectsFast = _spec(_effectsFastSpring);
  static final AppMotionSpec _effects = _spec(_effectsSpring);

  static AppMotionSpec get fast => _fast.paced;
  static Curve get fastLeaving => _fastLeaving;
  static AppMotionSpec get standard => _standard.paced;
  static AppMotionSpec get slow => _slow.paced;
  static AppMotionSpec get snappy => _snappy.paced;

  /// A glyph that grows in where another was, with a clear bounce, fitted
  /// to the reference app: play turning to pause, a star filling.
  static AppMotionSpec get replace => _replace.paced;

  /// The player's cover coming forward as the music starts: a few points
  /// past its size, and back. It goes back on [slow] as the music stops.
  static AppMotionSpec get stepForward => _stepForward.paced;

  static AppMotionSpec get glassPress => _glassPress.paced;
  static AppMotionSpec get glassMorph => _glassMorph.paced;
  static AppMotionSpec get effectsFast => _effectsFast.paced;
  static AppMotionSpec get effects => _effects.paced;
}

/// The app's motion presets, by theme.
///
/// Material follows Material 3 Expressive: spatial springs (position, size,
/// scale) overshoot slightly; effects springs (opacity, color) settle
/// without overshoot. Mornye follows the Apple guidelines with the
/// [MornyeMotion] spring of the same role, which does not overshoot.
///
/// Reduced motion keeps each call site's `fallback`, and so does Mornye
/// where the fallback has no length: such a site does not animate outside
/// Material. A site that needs its own Mornye motion passes `mornye`.
abstract final class AppMotion {
  static final _spatialFast = SpringCurve.expressiveFast;
  static final _spatialDefault = SpringCurve.expressiveDefault;
  static final _spatialSlow = SpringCurve.expressiveSlow;
  static final Curve _spatialSlowLeaving = _spatialSlow.flipped;
  static final _effectsFast = SpringCurve.effectsFast;
  static final _effectsDefault = SpringCurve.effectsDefault;

  static AppMotionSpec _spec(SpringCurve curve) =>
      AppMotionSpec(MotionPace.duration(curve.duration), curve);

  static final _spatialStandard = SpringCurve.standardDefault;
  static final AppMotionSpec _materialPage = AppMotionSpec(
    _spatialStandard.duration,
    _spatialStandard,
  );

  /// Material's standard spatial spring, for a surface as large as a page:
  /// its overshoot is a thousandth of the travel, where the expressive
  /// springs would push a page past its own bounds.
  static AppMotionSpec get materialPage => _materialPage.paced;

  static const _still = AppMotionSpec(Duration.zero, Curves.linear);

  /// A move that must stop at its end: a section that opens above other
  /// content, a card that unfolds, a scroll most of a page long. Material's
  /// standard spatial spring and Mornye's standard spring, neither of which
  /// passes its target; nothing with reduced motion.
  static AppMotionSpec surface(BuildContext context) {
    if (MediaQuery.disableAnimationsOf(context)) return _still;
    return context.isMornye ? MornyeMotion.standard : materialPage;
  }

  static const _grow = Springs.expressiveDefaultSpatial;
  static final _shrink = SpringDescription.withDampingRatio(
    mass: 1,
    stiffness: Springs.expressiveFastSpatial.stiffness,
    ratio: 1,
  );
  static const _return = Springs.standardDefaultSpatial;

  /// A Material surface growing out of a smaller one, as the phone player out
  /// of its mini player: the expressive default spatial spring, [spatial]'s.
  static SpringDescription get growSpring => MotionPace.spring(_grow);

  /// The same surface shrinking back into the smaller one: critically damped
  /// at the fast spatial stiffness, about 330 ms, so it never passes it.
  static SpringDescription get shrinkSpring => MotionPace.spring(_shrink);

  /// A held surface let go short of either end, back where it was:
  /// Material's standard spatial spring, which stops at its end.
  static SpringDescription get returnSpring => MotionPace.spring(_return);

  static AppMotionSpec _resolve(
    BuildContext context,
    AppMotionSpec fallback,
    SpringCurve material,
    AppMotionSpec apple,
    AppMotionSpec? mornye,
  ) {
    if (MediaQuery.disableAnimationsOf(context)) return fallback;
    if (!context.isMornye) return _spec(material);
    if (mornye != null) return mornye;
    return fallback.duration == Duration.zero ? fallback : apple;
  }

  /// Fast spatial spring for small components: chips, checks, buttons.
  static AppMotionSpec spatialFast(
    BuildContext context,
    AppMotionSpec fallback, {
    AppMotionSpec? mornye,
  }) => _resolve(context, fallback, _spatialFast, MornyeMotion.fast, mornye);

  /// Default spatial spring for list items, panels and content changes.
  static AppMotionSpec spatial(
    BuildContext context,
    AppMotionSpec fallback, {
    AppMotionSpec? mornye,
  }) => _resolve(
    context,
    fallback,
    _spatialDefault,
    MornyeMotion.standard,
    mornye,
  );

  /// Slow spatial spring for full-screen surfaces such as the player.
  static AppMotionSpec spatialSlow(
    BuildContext context,
    AppMotionSpec fallback, {
    AppMotionSpec? mornye,
  }) => _resolve(context, fallback, _spatialSlow, MornyeMotion.slow, mornye);

  /// Fast effects spring for opacity and color.
  static AppMotionSpec effectsFast(
    BuildContext context,
    AppMotionSpec fallback, {
    AppMotionSpec? mornye,
  }) => _resolve(
    context,
    fallback,
    _effectsFast,
    MornyeMotion.effectsFast,
    mornye,
  );

  /// Default effects spring for opacity and color.
  static AppMotionSpec effects(
    BuildContext context,
    AppMotionSpec fallback, {
    AppMotionSpec? mornye,
  }) => _resolve(
    context,
    fallback,
    _effectsDefault,
    MornyeMotion.effects,
    mornye,
  );

  /// Sheets and popup menus enter on the style's full-screen spring and
  /// dismiss fastest-first on their leaving curve.
  /// Reduced motion removes the transition.
  static AnimationStyle? surfaceEntrance(BuildContext context) {
    if (MediaQuery.disableAnimationsOf(context)) {
      return AnimationStyle.noAnimation;
    }
    if (context.isMornye) {
      final enter = MornyeMotion.slow;
      final exit = MornyeMotion.fast;
      return AnimationStyle(
        duration: enter.duration,
        curve: enter.curve,
        reverseDuration: exit.duration,
        reverseCurve: MornyeMotion.fastLeaving,
      );
    }
    if (materialExpressiveEnabled(context)) {
      return AnimationStyle(
        duration: MotionPace.duration(_spatialSlow.duration),
        curve: _spatialSlow,
        reverseDuration: MotionPace.duration(const Duration(milliseconds: 200)),
        reverseCurve: _spatialSlowLeaving,
      );
    }
    return null;
  }

  // A sheet against the edge has nowhere to overshoot. Follow the same
  // spring at the same speed and stop ticking as soon as it gets there.
  static final _sheet = SpringCurve._(
    _spatialSlow._simulation,
    stopAtTarget: true,
  );
  static final _sheetExit =
      const Duration(milliseconds: 200) *
      (_sheet.duration.inMicroseconds / _spatialSlow.duration.inMicroseconds);

  /// The sheet route handles Reduce Motion, including changes during a drag.
  static AnimationStyle get materialSheet => AnimationStyle(
    duration: MotionPace.duration(_sheet.duration),
    curve: _sheet,
    reverseDuration: MotionPace.duration(_sheetExit),
    reverseCurve: _sheet.flipped,
  );
}
