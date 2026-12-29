import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/gestures.dart';
import 'package:flutter/physics.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart' show SchedulerBinding, SchedulerPhase;
import 'package:material_ui/material_ui.dart';
import 'package:mornye/theme/app_motion.dart';
import 'package:mornye/theme/material_motion.dart';
import 'package:mornye/widgets/settings_group.dart'
    show materialRefreshedLayout;

/// Builds a surface that keeps its own ink: pass [onHighlightChanged] to
/// its `InkWell`.
typedef ExpressivePressBuilder =
    Widget Function(
      BuildContext context,
      ValueChanged<bool> onHighlightChanged,
    );

/// A Material surface that gives under a press and springs back, and with
/// [pressedShape] tightens its corners as a pressed button. On a phone,
/// tablet or computer alike; a mouse click gives too, less deeply.
///
/// Nothing ticks at rest, and the press only repaints the surface. Reduced
/// motion, Mornye and TV keep the ink alone.
class ExpressivePressable extends StatefulWidget {
  const ExpressivePressable({
    super.key,
    required Widget this.child,
    this.onTap,
    this.onLongPress,
    this.color,
    this.shape = const RoundedRectangleBorder(),
    this.pressedShape,
    this.pressedScale,
    this.pressedGive,
    this.tapBounce = true,
    this.underlay,
    this.splashFactory,
  }) : builder = null,
       _tracks = false,
       enabled = true;

  /// For a surface that builds its own `InkWell`: [builder] hands it the
  /// press, and the surface gives under it without a change of shape.
  const ExpressivePressable.builder({
    super.key,
    required ExpressivePressBuilder this.builder,
    this.pressedScale,
    this.pressedGive,
    this.tapBounce = true,
  }) : child = null,
       onTap = null,
       onLongPress = null,
       color = null,
       shape = const RoundedRectangleBorder(),
       pressedShape = null,
       underlay = null,
       splashFactory = null,
       _tracks = false,
       enabled = true;

  /// For a control whose ink is out of reach, such as a package button:
  /// the press is read from the finger on [child], which keeps its taps.
  const ExpressivePressable.tracking({
    super.key,
    required Widget this.child,
    this.enabled = true,
    this.pressedScale,
    this.pressedGive = defaultPressedGive,
    this.tapBounce = true,
  }) : builder = null,
       onTap = null,
       onLongPress = null,
       color = null,
       shape = const RoundedRectangleBorder(),
       pressedShape = null,
       underlay = null,
       splashFactory = null,
       _tracks = true;

  /// How far a surface gives under a mouse click, unless [pressedGive] says.
  static const defaultPressedScale = 0.97;

  /// How far, in dp, a clicked control's longer side gives in all.
  static const defaultPressedGive = 6.0;

  /// The deepest a give goes, for the smallest controls: the bar's depth.
  static const smallestGiveScale = 0.9;

  /// The most a finger presses any surface in, in dp.
  static const largestTouchGive = 12.0;

  /// How far, in dp, a finger presses in a surface whose longer side is
  /// [longest]: 8 at 100 (a chip, 0.92), 11 at 190 (a tile, 0.94), 12 from
  /// 225 on (a phone-wide row, 0.97), so each reads alike at arm's length.
  static double touchGive(double longest) =>
      math.min(8 * math.sqrt(math.max(longest, 1.0) / 100), largestTouchGive);

  /// The scale a finger's full press gives a surface of [size].
  static double touchScale(Size size) {
    final longest = math.max(size.longestSide, 1.0);
    return (1 - touchGive(longest) / longest).clamp(smallestGiveScale, 1.0);
  }

  final Widget? child;
  final ExpressivePressBuilder? builder;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;

  /// The surface's fill, clipped to [shape]; null draws only the ink and
  /// leaves [child] unclipped.
  final Color? color;

  /// The resting shape of the fill and the ink.
  final ShapeBorder shape;

  /// The shape under a press; null keeps [shape].
  final ShapeBorder? pressedShape;

  /// Wraps the ink and [child] inside the press, given the shape they have
  /// now, for a surface that paints its own fill under them (with a null
  /// [color], so nothing clips it), such as a pill in a choice group.
  final Widget Function(ShapeBorder shape, Widget surface)? underlay;

  /// The ink's splash; null takes the theme's.
  final InteractiveInkFeatureFactory? splashFactory;

  /// The scale under any press; 1 keeps the size. Null sizes a finger's
  /// press by the surface ([touchGive]) and a click by [pressedGive].
  final double? pressedScale;

  /// When set, the surface's longer side gives this many dp under a mouse
  /// click, whatever its size (no deeper than [smallestGiveScale]); null
  /// clicks to [defaultPressedScale].
  final double? pressedGive;

  /// Whether a tap let go before the press showed still goes most of the
  /// way in before it springs back. Off for a surface that something
  /// opening out of it covers at once.
  final bool tapBounce;

  /// For [ExpressivePressable.tracking]: false lets a disabled control stay.
  final bool enabled;

  final bool _tracks;

  @override
  State<ExpressivePressable> createState() => _ExpressivePressableState();
}

/// [ExpressivePressable.builder] in the refreshed Material look, on a phone,
/// tablet or computer. In Mornye and on TV [builder]'s surface is built as
/// it is, with no press, so its tree does not change.
class PhonePressable extends StatelessWidget {
  const PhonePressable({super.key, required this.builder, this.pressedGive});

  final Widget Function(
    BuildContext context,
    ValueChanged<bool>? onHighlightChanged,
  )
  builder;

  /// See [ExpressivePressable.pressedGive]: a click's give; a finger's is
  /// sized by the surface either way.
  final double? pressedGive;

  @override
  Widget build(BuildContext context) => materialRefreshedLayout(context)
      ? ExpressivePressable.builder(pressedGive: pressedGive, builder: builder)
      : builder(context, null);
}

/// [ExpressivePressable.tracking] in the refreshed Material look, for a
/// control that keeps its own ink. In Mornye and on TV [child] is returned
/// as it is.
class PhonePressGive extends StatelessWidget {
  const PhonePressGive({
    super.key,
    required this.child,
    this.enabled = true,
    this.pressedGive = ExpressivePressable.defaultPressedGive,
    this.tapBounce = true,
  });

  final Widget child;

  /// False for a disabled control, which does not give.
  final bool enabled;
  final double pressedGive;

  /// See [ExpressivePressable.tapBounce].
  final bool tapBounce;

  @override
  Widget build(BuildContext context) => materialRefreshedLayout(context)
      ? ExpressivePressable.tracking(
          enabled: enabled,
          pressedGive: pressedGive,
          tapBounce: tapBounce,
          child: child,
        )
      : child;
}

/// Reports a finger held on [child] the way an `InkWell` reports its
/// highlight, without taking part in the gesture arena and without its tap
/// delay: on at the touch, off once the finger lifts, slides past the touch
/// slop (a scroll taking it) or is cancelled.
class PressTracker extends StatefulWidget {
  const PressTracker({
    super.key,
    required this.onHighlightChanged,
    this.onTakenBack,
    this.enabled = true,
    this.yieldToInnerControls = false,
    required this.child,
  });

  final ValueChanged<bool>? onHighlightChanged;

  /// Follows the highlight's end when the finger slid away or the touch was
  /// cancelled, and so opens nothing.
  final VoidCallback? onTakenBack;
  final bool enabled;

  /// For a row that holds controls of its own, such as a button: a touch on
  /// one of them leaves the press to it and its ink.
  final bool yieldToInnerControls;

  final Widget child;

  @override
  State<PressTracker> createState() => _PressTrackerState();
}

class _PressTrackerState extends State<PressTracker> {
  int? _pointer;
  Offset _origin = Offset.zero;
  double _slop = kTouchSlop;

  void _report(bool pressed) => widget.onHighlightChanged?.call(pressed);

  void _down(PointerDownEvent event) {
    if (_pointer != null ||
        !widget.enabled ||
        widget.onHighlightChanged == null ||
        (event.kind == PointerDeviceKind.mouse &&
            event.buttons != kPrimaryButton) ||
        (widget.yieldToInnerControls && _landsOnInnerControl(context, event))) {
      return;
    }
    _pointer = event.pointer;
    _origin = event.position;
    _slop = computeHitSlop(
      event.kind,
      MediaQuery.maybeGestureSettingsOf(context),
    );
    _report(true);
  }

  void _move(PointerMoveEvent event) {
    if (event.pointer != _pointer) return;
    if ((event.position - _origin).distance > _slop) _end(takenBack: true);
  }

  void _up(PointerUpEvent event) {
    if (event.pointer == _pointer) _end();
  }

  void _cancel(PointerCancelEvent event) {
    if (event.pointer == _pointer) _end(takenBack: true);
  }

  void _end({bool takenBack = false}) {
    if (_pointer == null) return;
    _pointer = null;
    // Pointer cancel can reach the original hit path after the row is gone.
    if (!mounted) return;
    _report(false);
    if (takenBack) widget.onTakenBack?.call();
  }

  @override
  void didUpdateWidget(PressTracker oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!widget.enabled) _end(takenBack: true);
  }

  @override
  Widget build(BuildContext context) => _PressObserver(
    onPointerDown: _down,
    onPointerMove: _move,
    onPointerUp: _up,
    onPointerCancel: _cancel,
    child: widget.child,
  );
}

/// A highlight or cover warmup observes the touch without owning a tap.
/// Keep it distinct from a nested button in the parent's hit test.
class _PressObserver extends Listener {
  const _PressObserver({
    required super.onPointerDown,
    required super.onPointerMove,
    required super.onPointerUp,
    required super.onPointerCancel,
    required super.child,
  });

  @override
  RenderPointerListener createRenderObject(BuildContext context) {
    final box = _RenderPressObserver();
    updateRenderObject(context, box);
    return box;
  }
}

class _RenderPressObserver extends RenderPointerListener {}

class _ExpressivePressableState extends State<ExpressivePressable>
    with SingleTickerProviderStateMixin {
  // A quick press with a softer expressive return.
  static const _inSpring = Springs.standardFastSpatial;
  static const _outSpring = Springs.expressiveDefaultSpatial;
  // A fiftieth of the press is a fraction of a pixel of scale.
  static const _tolerance = Tolerance(distance: 0.02, velocity: 0.1);

  /// How far a tap let go early goes in before it springs back.
  static const _tapDepth = 0.75;

  /// Made on the first press, so a surface never pressed has no ticker.
  AnimationController? _controller;
  final _press = ProxyAnimation(kAlwaysDismissedAnimation);

  /// Whether the press now running came from a mouse, which gives less.
  final _clicked = ValueNotifier(false);

  /// How deep a touch in a scroll view presses before [_scrollWindow] has
  /// passed, so a scroll that starts on the surface stays calm.
  static const _tentativeDepth = 0.2;

  /// About five frames: even a slow scroll has taken the finger by then.
  static const _scrollWindow = Duration(milliseconds: 80);

  /// Past the tap delay: an ink that has not lit by then never will.
  static const _inkWait = Duration(milliseconds: 140);

  /// Pressed by whichever report came first: a finger or the ink.
  bool _pressed = false;

  /// A release waits for its pointer event to reach every listener.
  bool _releasing = false;

  // The fingers on the surface, to tell a tap from a scroll taking one.
  final _fingers = <int, Offset>{};
  bool _slid = false;
  bool? _lifted;

  /// The finger that pressed the surface while its ink waits on a gesture.
  int? _ahead;

  /// Whether the ink lit for the press now running, so it is a live tap.
  bool _inkLit = false;
  Timer? _inkCheck;

  /// Whether a scroll view around the surface can take a finger from it.
  bool _inScroll = false;
  Timer? _window;

  bool _moves(BuildContext context) =>
      !MaterialMotionScope.reduced(context) && materialRefreshedLayout(context);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _inScroll = Scrollable.maybeOf(context) != null;
    final controller = _controller;
    if (controller != null && !_moves(context)) {
      _pressed = false;
      _inkLit = false;
      _ahead = null;
      _runs++;
      _window?.cancel();
      _window = null;
      _inkCheck?.cancel();
      _inkCheck = null;
      controller.value = 0;
    }
  }

  /// The ink, or a tracker standing in for it, lit or went out.
  void _onInk(bool pressed) {
    if (!mounted || !_moves(context)) return;
    if (pressed && !_inkLit) {
      _inkLit = true;
      // A finger that went ahead goes deeper once its ink is sure.
      if (_inScroll && _pressed && _ahead != null && _window == null) {
        _pressFully();
      }
    }
    _onHighlightChanged(pressed);
  }

  void _onHighlightChanged(bool pressed) {
    // A finger and its ink report one press twice; a tap just lifted
    // cannot press again in the same turn.
    if (pressed == _pressed || (pressed && _releasing)) return;
    _pressed = pressed;
    _window?.cancel();
    _window = null;
    if (!pressed) {
      _releasing = true;
      scheduleMicrotask(_release);
      return;
    }
    final controller = _controller ??= AnimationController.unbounded(
      vsync: this,
    );
    _press.parent = controller;
    if (!_inScroll) {
      _springTo(controller, 1, _inSpring);
      return;
    }
    // In a scroll view the first frames go a fifth as deep; a finger still
    // there after the window, or a mouse, presses all the way.
    _springTo(controller, _tentativeDepth, _inSpring);
    _window = Timer(_scrollWindow, _pressFully);
  }

  void _pressFully() {
    _window?.cancel();
    _window = null;
    final controller = _controller;
    if (!mounted || !_pressed || controller == null) return;
    // A finger ahead of an ink that has not lit yet waits for it.
    if (_ahead != null && !_inkLit) return;
    _springTo(controller, 1, _inSpring);
  }

  void _release() {
    _releasing = false;
    final lit = _inkLit;
    _inkLit = false;
    final controller = _controller;
    if (!mounted || _pressed || controller == null) return;
    // Only a finger lifted in place, or a key, is a tap.
    final tapped = _fingers.isEmpty && (_lifted ?? true);
    _lifted = null;
    if (!tapped || !widget.tapBounce) {
      // A scroll or an opening page takes over at the visible depth.
      _springTo(controller, 0, _outSpring, inward: false);
      return;
    }
    if (!lit) {
      _springTo(controller, 0, _outSpring);
      return;
    }
    // A tap let go before the press showed goes most of the way in first.
    _run(
      controller,
      () => _TapBounce(
        inSpring: MotionPace.spring(_inSpring),
        outSpring: MotionPace.spring(_outSpring),
        from: controller.value,
        velocity: controller.velocity,
        depth: _tapDepth,
        tolerance: _tolerance,
      ),
      0,
    );
  }

  void _fingerDown(PointerDownEvent event) {
    if (!_moves(context)) return;
    _fingers[event.pointer] = event.position;
    _slid = false;
    _lifted = null;
    final mouse = event.kind == PointerDeviceKind.mouse;
    _clicked.value = mouse;
    // A mouse cannot scroll by dragging, so its click needs no window.
    if (mouse && _window != null) {
      _pressFully();
    }
    // A long press competes with the tap even outside a scroll view. Give
    // visual feedback on contact and leave both actions to the ink.
    if ((_inScroll || widget.onLongPress != null) &&
        !mouse &&
        !widget._tracks &&
        _ahead == null &&
        !_pressed &&
        !_releasing &&
        event.buttons == kPrimaryButton &&
        _canPress &&
        !_landsOnInnerControl(context, event)) {
      _ahead = event.pointer;
      _inkCheck?.cancel();
      _inkCheck = Timer(_inkWait, () {
        _inkCheck = null;
        if (_ahead != null && !_inkLit) _letFingerGo();
      });
      _onHighlightChanged(true);
    }
  }

  /// Whether the surface's own ink can answer a touch at all.
  bool get _canPress =>
      widget.builder != null ||
      widget.onTap != null ||
      widget.onLongPress != null;

  void _letFingerGo() {
    _ahead = null;
    _inkCheck?.cancel();
    _inkCheck = null;
    _onHighlightChanged(false);
  }

  void _fingerMove(PointerMoveEvent event) {
    final origin = _fingers[event.pointer];
    // A finger still down on a cell rebuilt away, as one turning selected.
    if (origin == null || _slid || !mounted) return;
    final slop = computeHitSlop(
      event.kind,
      MediaQuery.maybeGestureSettingsOf(context),
    );
    if ((event.position - origin).distance > slop) {
      _slid = true;
      if (_ahead == event.pointer) _letFingerGo();
    }
  }

  void _fingerUp(PointerUpEvent event) {
    if (_fingers.remove(event.pointer) != null) _lifted = !_slid;
    if (_ahead == event.pointer) _letFingerGo();
  }

  void _fingerCancel(PointerCancelEvent event) {
    if (_fingers.remove(event.pointer) != null) _lifted = false;
    if (_ahead == event.pointer) _letFingerGo();
  }

  /// Springs to [target] from where the press stands; without [inward] it
  /// never carries a speed deeper in.
  void _springTo(
    AnimationController controller,
    double target,
    SpringDescription spring, {
    bool inward = true,
  }) => _run(
    controller,
    () => SpringSimulation(
      MotionPace.spring(spring),
      controller.value,
      target,
      inward ? controller.velocity : math.min(controller.velocity, 0),
      tolerance: _tolerance,
    ),
    target,
  );

  /// Bumped by every run, so one still waiting for its frame gives way.
  int _runs = 0;

  void _run(
    AnimationController controller,
    Simulation Function() simulation,
    double target,
  ) {
    final run = ++_runs;
    void start() {
      if (!mounted || run != _runs) return;
      var motion = simulation();
      if (controller.value == 0 &&
          !controller.isAnimating &&
          (target > 0 || motion is _TapBounce)) {
        // This callback is already the first frame after contact. Give it
        // one sample of the spring. A retarget keeps its exact position.
        // A scroll can still take the finger. Keep that preview within
        // the first half of a 60 Hz frame even on a slow display.
        final frame = SteadyStartTicks.frameFor(context);
        final lead = target == _tentativeDepth
            ? math.min(frame.inMicroseconds, 8333) /
                  Duration.microsecondsPerSecond
            : frame.inMicroseconds / Duration.microsecondsPerSecond;
        motion = TimeShiftedSimulation(motion, lead);
        controller.value = motion.x(0);
      }
      controller.animateWith(motion)
      // A settled spring stops near its end; at rest it is exact.
      .then((_) {
        if (mounted && !controller.isAnimating) controller.value = target;
      });
    }

    // Started inside a frame, after the running spring's own tick, a new
    // spring moves on the very next frame instead of holding one still.
    final phase = SchedulerBinding.instance.schedulerPhase;
    if (phase.index > SchedulerPhase.idle.index &&
        phase.index < SchedulerPhase.postFrameCallbacks.index) {
      start();
      return;
    }
    SchedulerBinding.instance
      ..scheduleFrameCallback((_) => start())
      ..ensureVisualUpdate();
  }

  @override
  void dispose() {
    _window?.cancel();
    _inkCheck?.cancel();
    _controller?.dispose();
    _clicked.dispose();
    super.dispose();
  }

  /// The fill and its ink in [shape]; the ink paints inside the scale.
  Widget _surface(ShapeBorder shape) {
    final fill = widget.color;
    final surface = Material(
      type: fill == null ? MaterialType.transparency : MaterialType.canvas,
      color: fill,
      shape: fill == null ? null : shape,
      clipBehavior: fill == null ? Clip.none : Clip.antiAlias,
      animationDuration: Duration.zero,
      child: InkWell(
        onTap: widget.onTap,
        onLongPress: widget.onLongPress,
        onHighlightChanged: _onInk,
        customBorder: fill == null ? shape : null,
        splashFactory: widget.splashFactory,
        child: widget.child,
      ),
    );
    return widget.underlay?.call(shape, surface) ?? surface;
  }

  @override
  Widget build(BuildContext context) {
    final builder = widget.builder;
    final pressedShape = widget.pressedShape;
    final Widget surface;
    if (widget._tracks) {
      surface = PressTracker(
        enabled: widget.enabled,
        onHighlightChanged: _onInk,
        child: widget.child!,
      );
    } else if (builder != null) {
      // Its ink paints here, inside the scale, in the text style around it.
      surface = Material(
        type: MaterialType.transparency,
        textStyle: DefaultTextStyle.of(context).style,
        animationDuration: Duration.zero,
        child: builder(context, _onInk),
      );
    } else if (pressedShape == null) {
      surface = _surface(widget.shape);
    } else {
      // Only the fill and the ink rebuild as the corners move.
      surface = AnimatedBuilder(
        animation: _press,
        builder: (context, _) => _surface(
          ShapeBorder.lerp(
            widget.shape,
            pressedShape,
            _press.value.clamp(0.0, 1.0),
          )!,
        ),
      );
    }
    return Listener(
      onPointerDown: _fingerDown,
      onPointerMove: _fingerMove,
      onPointerUp: _fingerUp,
      onPointerCancel: _fingerCancel,
      child: RepaintBoundary(
        child: _PressScale(
          press: _press,
          clicked: _clicked,
          pressedScale: widget.pressedScale,
          pressedGive: widget.pressedGive,
          child: surface,
        ),
      ),
    );
  }
}

/// Whether [event] lands on a control inside the widget at [context] other
/// than its own ink. Passive observers and the cover's lift on pointer-up
/// do not compete with the ink for this press.
bool _landsOnInnerControl(BuildContext context, PointerDownEvent event) {
  final own = context.findRenderObject();
  if (own == null) return false;
  final result = HitTestResult();
  RendererBinding.instance.hitTestInView(result, event.position, event.viewId);
  var handlers = 0;
  for (final entry in result.path) {
    final target = entry.target;
    if (identical(target, own)) break;
    if (target is RenderPointerListener &&
        target is! _RenderPressObserver &&
        target.onPointerDown != null) {
      handlers++;
      if (handlers > 1) return true;
    }
  }
  return false;
}

/// A tap let go early: in on [inSpring] until [depth], then back to rest on
/// [outSpring] from there, with the speed it had.
class _TapBounce extends Simulation {
  _TapBounce({
    required SpringDescription inSpring,
    required SpringDescription outSpring,
    required double from,
    required double velocity,
    required double depth,
    required super.tolerance,
  }) {
    final going = SpringSimulation(
      inSpring,
      from,
      1,
      math.max(velocity, 0),
      tolerance: tolerance,
    );
    var turn = 0.0;
    while (going.x(turn) < depth && turn < 1) {
      turn += 0.002;
    }
    _in = going;
    _turn = turn;
    _out = SpringSimulation(
      outSpring,
      going.x(turn),
      0,
      going.dx(turn),
      tolerance: tolerance,
    );
  }

  late final SpringSimulation _in;
  late final SpringSimulation _out;
  late final double _turn;

  @override
  double x(double time) => time < _turn ? _in.x(time) : _out.x(time - _turn);

  @override
  double dx(double time) => time < _turn ? _in.dx(time) : _out.dx(time - _turn);

  @override
  bool isDone(double time) => time >= _turn && _out.isDone(time - _turn);
}

/// Scales its child about its centre as [press] runs, in paint only.
class _PressScale extends SingleChildRenderObjectWidget {
  const _PressScale({
    required this.press,
    required this.clicked,
    required this.pressedScale,
    required this.pressedGive,
    super.child,
  });

  final Animation<double> press;
  final ValueListenable<bool> clicked;
  final double? pressedScale;
  final double? pressedGive;

  @override
  _RenderPressScale createRenderObject(BuildContext context) =>
      _RenderPressScale(press, clicked, pressedScale, pressedGive);

  @override
  void updateRenderObject(
    BuildContext context,
    _RenderPressScale renderObject,
  ) {
    renderObject
      ..press = press
      ..clicked = clicked
      ..pressedScale = pressedScale
      ..pressedGive = pressedGive;
  }
}

class _RenderPressScale extends RenderProxyBox {
  _RenderPressScale(
    this._press,
    this.clicked,
    this._pressedScale,
    this._pressedGive,
  );

  /// Read at paint: the press under way came from a mouse.
  ValueListenable<bool> clicked;

  Animation<double> _press;
  set press(Animation<double> value) {
    if (identical(value, _press)) return;
    if (attached) {
      _press.removeListener(markNeedsPaint);
      value.addListener(markNeedsPaint);
    }
    _press = value;
    markNeedsPaint();
  }

  double? _pressedScale;
  set pressedScale(double? value) {
    if (value == _pressedScale) return;
    _pressedScale = value;
    markNeedsPaint();
  }

  double? _pressedGive;
  set pressedGive(double? value) {
    if (value == _pressedGive) return;
    _pressedGive = value;
    markNeedsPaint();
  }

  /// The scale at a full press: a set scale, else a finger's give sized by
  /// the surface, or a click's [_pressedGive] dp off the longer side.
  double get _fullScale {
    final scale = _pressedScale;
    if (scale != null) return scale;
    if (!clicked.value) return ExpressivePressable.touchScale(size);
    final give = _pressedGive;
    if (give == null) return ExpressivePressable.defaultPressedScale;
    final longest = math.max(size.longestSide, 1.0);
    return (1 - give / longest).clamp(
      ExpressivePressable.smallestGiveScale,
      1.0,
    );
  }

  double get _scale {
    final press = _press.value;
    return press == 0 ? 1 : 1 - (1 - _fullScale) * press;
  }

  Matrix4 _transform(double scale) {
    final centre = size.center(Offset.zero);
    return Matrix4.identity()
      ..translateByDouble(centre.dx, centre.dy, 0, 1)
      ..scaleByDouble(scale, scale, 1, 1)
      ..translateByDouble(-centre.dx, -centre.dy, 0, 1);
  }

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _press.addListener(markNeedsPaint);
  }

  @override
  void detach() {
    _press.removeListener(markNeedsPaint);
    super.detach();
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    final scale = _scale;
    if (scale == 1 || child == null) {
      layer = null;
      super.paint(context, offset);
      return;
    }
    layer = context.pushTransform(
      needsCompositing,
      offset,
      _transform(scale),
      super.paint,
      oldLayer: layer as TransformLayer?,
    );
  }

  @override
  void applyPaintTransform(RenderBox child, Matrix4 transform) {
    final scale = _scale;
    if (scale != 1) transform.multiply(_transform(scale));
  }
}
