import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/physics.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart' show SchedulerBinding;
import 'package:material_3_expressive/material_3_expressive.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/theme/app_motion.dart';
import 'package:mornye/widgets/settings_group.dart'
    show materialRefreshedLayout;

/// Builds a surface that keeps its own ink: pass [onHighlightChanged] to
/// its `InkWell`.
typedef ExpressivePressBuilder =
    Widget Function(
      BuildContext context,
      ValueChanged<bool> onHighlightChanged,
    );

/// A Material surface that gives a little under a press and springs back,
/// and with [pressedShape] tightens its corners as a pressed button. On a
/// phone, tablet or computer alike; a mouse click gives too.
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
    this.pressedScale = defaultPressedScale,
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
    this.pressedScale = defaultPressedScale,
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
    this.pressedScale = defaultPressedScale,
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

  /// How far a pressed surface gives.
  static const defaultPressedScale = 0.97;

  /// How far, in dp, a pressed control's longer side gives in all.
  static const defaultPressedGive = 6.0;

  /// The deepest a [pressedGive] goes, for the smallest controls.
  static const smallestGiveScale = 0.9;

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

  /// The scale under a press; 1 keeps the size.
  final double pressedScale;

  /// When set, the surface's longer side gives this many dp under a press,
  /// whatever its size (no deeper than [smallestGiveScale]), in place of
  /// [pressedScale]: a wide row and a small chip then give alike.
  final double? pressedGive;

  /// Whether a tap too quick to show still gives a little. Off for a
  /// surface that something opening out of it covers at once.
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

  /// See [ExpressivePressable.pressedGive]; null keeps the default scale.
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
  });

  final Widget child;

  /// False for a disabled control, which does not give.
  final bool enabled;
  final double pressedGive;

  @override
  Widget build(BuildContext context) => materialRefreshedLayout(context)
      ? ExpressivePressable.tracking(
          enabled: enabled,
          pressedGive: pressedGive,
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
    this.enabled = true,
    this.yieldToInnerControls = false,
    required this.child,
  });

  final ValueChanged<bool>? onHighlightChanged;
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

  /// Whether [event] lands on a control inside [PressTracker.child] other
  /// than the row's own ink: more than one pointer listener on its way up.
  bool _onInnerControl(PointerDownEvent event) {
    final own = context.findRenderObject();
    if (own == null) return false;
    final result = HitTestResult();
    RendererBinding.instance.hitTestInView(
      result,
      event.position,
      event.viewId,
    );
    var handlers = 0;
    for (final entry in result.path) {
      if (identical(entry.target, own)) break;
      if (entry.target is RenderPointerListener) handlers++;
    }
    return handlers > 1;
  }

  void _down(PointerDownEvent event) {
    if (_pointer != null ||
        !widget.enabled ||
        widget.onHighlightChanged == null ||
        (event.kind == PointerDeviceKind.mouse &&
            event.buttons != kPrimaryButton) ||
        (widget.yieldToInnerControls && _onInnerControl(event))) {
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
    if ((event.position - _origin).distance > _slop) _end();
  }

  void _up(PointerUpEvent event) {
    if (event.pointer == _pointer) _end();
  }

  void _cancel(PointerCancelEvent event) {
    if (event.pointer == _pointer) _end();
  }

  void _end() {
    if (_pointer == null) return;
    _pointer = null;
    _report(false);
  }

  @override
  void didUpdateWidget(PressTracker oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!widget.enabled) _end();
  }

  @override
  Widget build(BuildContext context) => Listener(
    onPointerDown: _down,
    onPointerMove: _move,
    onPointerUp: _up,
    onPointerCancel: _cancel,
    child: widget.child,
  );
}

class _ExpressivePressableState extends State<ExpressivePressable>
    with SingleTickerProviderStateMixin {
  // In on the expressive buttons' shape spring, out on the press spring.
  static final _inSpring = M3EMotion.spatialFast.toDescription();
  static final _outSpring = M3EMotion.expressiveSpatialPress.toDescription();
  // A fiftieth of the press is a fraction of a pixel of scale.
  static const _tolerance = Tolerance(distance: 0.02, velocity: 0.1);

  /// The push a release gives a press too quick to show: about half way in.
  static const _quickTapVelocity = 20.0;

  /// Made on the first press, so a surface never pressed has no ticker.
  AnimationController? _controller;
  final _press = ProxyAnimation(kAlwaysDismissedAnimation);

  /// How deep a touch in a scroll view presses before [_scrollWindow] has
  /// passed, so a scroll that starts on the surface stays calm.
  static const _tentativeDepth = 0.5;

  /// About three frames: a scroll has taken the finger by then.
  static const _scrollWindow = Duration(milliseconds: 50);

  /// Pressed by whichever report came first: a finger or the ink.
  bool _pressed = false;

  /// A release waits for its pointer event to reach every listener.
  bool _releasing = false;

  // The fingers on the surface, to tell a tap from a scroll taking one.
  final _fingers = <int, Offset>{};
  bool _slid = false;
  bool? _lifted;

  /// Whether a scroll view around the surface can take a finger from it.
  bool _inScroll = false;
  Timer? _window;

  bool _moves(BuildContext context) =>
      !MediaQuery.disableAnimationsOf(context) &&
      materialRefreshedLayout(context);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _inScroll = Scrollable.maybeOf(context) != null;
    final controller = _controller;
    if (controller != null && !_moves(context)) {
      _pressed = false;
      _window?.cancel();
      controller.value = 0;
    }
  }

  void _onHighlightChanged(bool pressed) {
    if (!mounted || !_moves(context)) return;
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
      _springTo(controller, 1, _inSpring, controller.velocity);
      return;
    }
    // In a scroll view the first frames go half as deep; a finger still
    // there after the window, or a mouse, presses all the way.
    _springTo(controller, _tentativeDepth, _inSpring, controller.velocity);
    _window = Timer(_scrollWindow, () {
      // Restarted inside a frame, after this one's tick, the deeper spring
      // moves on the very next frame instead of holding one still.
      SchedulerBinding.instance
        ..scheduleFrameCallback((_) => _pressFully())
        ..ensureVisualUpdate();
    });
  }

  void _pressFully() {
    _window?.cancel();
    _window = null;
    final controller = _controller;
    if (!mounted || !_pressed || controller == null) return;
    _springTo(controller, 1, _inSpring, controller.velocity);
  }

  void _release() {
    _releasing = false;
    final controller = _controller;
    if (!mounted || _pressed || controller == null) return;
    // Only a finger lifted in place, or a key, is a tap; a tap whose down
    // and up land in one frame still gives a little.
    final tapped = _fingers.isEmpty && (_lifted ?? true);
    _lifted = null;
    if (!tapped) {
      // A scroll took the finger: straight back, never deeper.
      _springTo(controller, 0, _outSpring, math.min(controller.velocity, 0));
      return;
    }
    final kick = widget.tapBounce && controller.value < 0.5
        ? _quickTapVelocity / MotionPace.timeScale
        : 0.0;
    _springTo(controller, 0, _outSpring, controller.velocity + kick);
  }

  void _fingerDown(PointerDownEvent event) {
    _fingers[event.pointer] = event.position;
    _slid = false;
    _lifted = null;
    // A mouse cannot scroll by dragging, so its click needs no window.
    if (event.kind == PointerDeviceKind.mouse && _window != null) {
      _pressFully();
    }
  }

  void _fingerMove(PointerMoveEvent event) {
    final origin = _fingers[event.pointer];
    if (origin == null || _slid) return;
    final slop = computeHitSlop(
      event.kind,
      MediaQuery.maybeGestureSettingsOf(context),
    );
    if ((event.position - origin).distance > slop) _slid = true;
  }

  void _fingerUp(PointerUpEvent event) {
    if (_fingers.remove(event.pointer) != null) _lifted = !_slid;
  }

  void _fingerCancel(PointerCancelEvent event) {
    if (_fingers.remove(event.pointer) != null) _lifted = false;
  }

  void _springTo(
    AnimationController controller,
    double target,
    SpringDescription spring,
    double velocity,
  ) {
    controller
        .animateWith(
          SpringSimulation(
            MotionPace.spring(spring),
            controller.value,
            target,
            velocity,
            tolerance: _tolerance,
          ),
        )
        // A settled spring stops near its end; at rest it is exact.
        .then((_) {
          if (mounted && !controller.isAnimating) controller.value = target;
        });
  }

  @override
  void dispose() {
    _window?.cancel();
    _controller?.dispose();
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
        onHighlightChanged: _onHighlightChanged,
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
        onHighlightChanged: _onHighlightChanged,
        child: widget.child!,
      );
    } else if (builder != null) {
      // Its ink paints here, inside the scale, in the text style around it.
      surface = Material(
        type: MaterialType.transparency,
        textStyle: DefaultTextStyle.of(context).style,
        animationDuration: Duration.zero,
        child: builder(context, _onHighlightChanged),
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
          pressedScale: widget.pressedScale,
          pressedGive: widget.pressedGive,
          child: surface,
        ),
      ),
    );
  }
}

/// Scales its child about its centre as [press] runs, in paint only.
class _PressScale extends SingleChildRenderObjectWidget {
  const _PressScale({
    required this.press,
    required this.pressedScale,
    required this.pressedGive,
    super.child,
  });

  final Animation<double> press;
  final double pressedScale;
  final double? pressedGive;

  @override
  _RenderPressScale createRenderObject(BuildContext context) =>
      _RenderPressScale(press, pressedScale, pressedGive);

  @override
  void updateRenderObject(
    BuildContext context,
    _RenderPressScale renderObject,
  ) {
    renderObject
      ..press = press
      ..pressedScale = pressedScale
      ..pressedGive = pressedGive;
  }
}

class _RenderPressScale extends RenderProxyBox {
  _RenderPressScale(this._press, this._pressedScale, this._pressedGive);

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

  double _pressedScale;
  set pressedScale(double value) {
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

  /// The scale at a full press: [_pressedGive] dp off the longer side.
  double get _fullScale {
    final give = _pressedGive;
    if (give == null) return _pressedScale;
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
