import 'package:flutter/physics.dart';
import 'package:flutter/rendering.dart';
import 'package:material_3_expressive/material_3_expressive.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/theme/app_motion.dart';
import 'package:mornye/widgets/settings_group.dart' show materialPhoneLayout;

/// Builds a surface that keeps its own ink: pass [onHighlightChanged] to
/// its `InkWell`.
typedef ExpressivePressBuilder =
    Widget Function(
      BuildContext context,
      ValueChanged<bool> onHighlightChanged,
    );

/// A Material phone surface that gives a little under a press and springs
/// back, and with [pressedShape] tightens its corners as a pressed button.
///
/// Nothing ticks at rest, and the press only repaints the surface. Reduced
/// motion, Mornye, computers, tablets and TV keep the ink alone.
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
    this.tapBounce = true,
  }) : builder = null;

  /// For a surface that builds its own `InkWell`: [builder] hands it the
  /// press, and the surface gives under it without a change of shape.
  const ExpressivePressable.builder({
    super.key,
    required ExpressivePressBuilder this.builder,
    this.pressedScale = defaultPressedScale,
    this.tapBounce = true,
  }) : child = null,
       onTap = null,
       onLongPress = null,
       color = null,
       shape = const RoundedRectangleBorder(),
       pressedShape = null;

  /// How far a pressed surface gives.
  static const defaultPressedScale = 0.97;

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

  /// The scale under a press; 1 keeps the size.
  final double pressedScale;

  /// Whether a tap too quick to show still gives a little. Off for a
  /// surface that something opening out of it covers at once.
  final bool tapBounce;

  @override
  State<ExpressivePressable> createState() => _ExpressivePressableState();
}

/// [ExpressivePressable.builder] on a Material phone. Elsewhere [builder]'s
/// surface is built as it is, with no press, so its tree does not change.
class PhonePressable extends StatelessWidget {
  const PhonePressable({super.key, required this.builder});

  final Widget Function(
    BuildContext context,
    ValueChanged<bool>? onHighlightChanged,
  )
  builder;

  @override
  Widget build(BuildContext context) => materialPhoneLayout(context)
      ? ExpressivePressable.builder(builder: builder)
      : builder(context, null);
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

  bool _moves(BuildContext context) =>
      !MediaQuery.disableAnimationsOf(context) && materialPhoneLayout(context);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final controller = _controller;
    if (controller != null && !_moves(context)) controller.value = 0;
  }

  void _onHighlightChanged(bool pressed) {
    if (!mounted || !_moves(context)) return;
    if (!pressed && _controller == null) return;
    final controller = _controller ??= AnimationController.unbounded(
      vsync: this,
    );
    _press.parent = controller;
    final from = controller.value;
    if (pressed) {
      _springTo(controller, 1, _inSpring, controller.velocity);
      return;
    }
    // A tap's down and up can land in one frame: it still gives a little.
    final kick = widget.tapBounce && from < 0.5
        ? _quickTapVelocity / MotionPace.timeScale
        : 0.0;
    _springTo(controller, 0, _outSpring, controller.velocity + kick);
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
    _controller?.dispose();
    super.dispose();
  }

  /// The fill and its ink in [shape]; the ink paints inside the scale.
  Widget _surface(ShapeBorder shape) {
    final fill = widget.color;
    return Material(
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
        child: widget.child,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final builder = widget.builder;
    final pressedShape = widget.pressedShape;
    final Widget surface;
    if (builder != null) {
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
    return RepaintBoundary(
      child: _PressScale(
        press: _press,
        pressedScale: widget.pressedScale,
        child: surface,
      ),
    );
  }
}

/// Scales its child about its centre as [press] runs, in paint only.
class _PressScale extends SingleChildRenderObjectWidget {
  const _PressScale({
    required this.press,
    required this.pressedScale,
    super.child,
  });

  final Animation<double> press;
  final double pressedScale;

  @override
  _RenderPressScale createRenderObject(BuildContext context) =>
      _RenderPressScale(press, pressedScale);

  @override
  void updateRenderObject(
    BuildContext context,
    _RenderPressScale renderObject,
  ) {
    renderObject
      ..press = press
      ..pressedScale = pressedScale;
  }
}

class _RenderPressScale extends RenderProxyBox {
  _RenderPressScale(this._press, this._pressedScale);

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

  double get _scale => 1 - (1 - _pressedScale) * _press.value;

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
