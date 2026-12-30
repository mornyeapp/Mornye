import 'dart:math' as math;

import 'package:flutter/physics.dart';
import 'package:flutter/rendering.dart' show PipelineOwner, RenderTransform;
import 'package:material_ui/material_ui.dart';
import 'package:mornye/theme/app_motion.dart';
import 'package:mornye/theme/material_motion.dart';

/// How far the press value rests while a mouse is over the control.
const double _hoverLevel = 0.3;

/// The liquid response of a glass control: it swells under the pointer, leans
/// towards a drag, carries a soft light at the pointer and springs back with a
/// small wobble.
///
/// Everything here is paint: the control's layout and hit target never move,
/// and [Listener] stays out of the gesture arena, so a cancelled press behaves
/// exactly as it does without this widget. No ticker runs at rest.
class MornyeGlassPress extends StatefulWidget {
  const MornyeGlassPress({
    super.key,
    required this.radius,
    required this.child,
    this.enabled = true,
  });

  /// Corner radius of the glass, which bounds the light.
  final double radius;
  final Widget child;

  /// Disabled controls stay still.
  final bool enabled;

  @override
  State<MornyeGlassPress> createState() => _MornyeGlassPressState();
}

class _MornyeGlassPressState extends State<MornyeGlassPress>
    with TickerProviderStateMixin {
  late final AnimationController _press = AnimationController.unbounded(
    vsync: this,
  );
  final _drag = ValueNotifier<Offset>(Offset.zero);
  late final _release = AnimationController.unbounded(vsync: this);
  late final _motion = Listenable.merge([_press, _drag, _release]);
  late final _light = Listenable.merge([_press, _pointer]);
  Offset _returnFrom = Offset.zero;

  /// The pointer in local coordinates, kept after release so the light fades
  /// where it was.
  final _pointer = ValueNotifier<Offset?>(null);
  Offset _origin = Offset.zero;
  int? _activePointer;
  bool _hovered = false;
  bool _still = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _still = MaterialMotionScope.reduced(context);
    if (!TickerMode.valuesOf(context).enabled) {
      _reset();
    } else if (widget.enabled && _still) {
      _release.value = 0;
      if (_press.isAnimating) _settle();
    }
  }

  @override
  void didUpdateWidget(MornyeGlassPress oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!oldWidget.enabled || widget.enabled) return;
    // Removing the listener mid-press can also remove the matching up event.
    _reset();
  }

  void _reset() {
    _activePointer = null;
    _hovered = false;
    _pointer.value = null;
    _drag.value = Offset.zero;
    _release.value = 0;
    _press.value = 0;
  }

  @override
  void dispose() {
    _pointer.dispose();
    _release.dispose();
    _press.dispose();
    _drag.dispose();
    super.dispose();
  }

  void _spring(AnimationController controller, double target) {
    controller.animateWith(
      SpringSimulation(
        MornyeMotion.glassPressSpring,
        controller.value,
        target,
        controller.velocity,
        // A 5 pt swell has only 0.02 pt left at this distance.
        tolerance: Tolerance(
          distance: 0.004,
          velocity: 0.1 / MotionPace.timeScale,
        ),
        snapToEnd: true,
      ),
    );
  }

  void _settle() {
    final target = _activePointer != null
        ? 1.0
        : _hovered
        ? _hoverLevel
        : 0.0;
    if (_still) {
      _press.value = target;
      return;
    }
    _spring(_press, target);
  }

  Offset get _lean {
    final drag = _drag.value;
    final bias = math.max(_press.value, 0.0);
    final tail = math.max(_release.value, 0.0);
    // Give the new drag the full range without adding the old one twice.
    double axis(double delta, double from) {
      final at = (delta / 40).clamp(-1.0, 1.0);
      return at * bias + from * tail * (1 - at.abs());
    }

    return Offset(axis(drag.dx, _returnFrom.dx), axis(drag.dy, _returnFrom.dy));
  }

  void _letGo(PointerEvent event) {
    if (event.pointer != _activePointer) return;
    _activePointer = null;
    // Only a drag needs a separate return. Hover can stay lifted, and
    // another press can start before the first tilt reaches the centre.
    if (_drag.value != Offset.zero && !_still) {
      _returnFrom = _lean;
      _release.value = 1;
      _spring(_release, 0);
    }
    _drag.value = Offset.zero;
    _settle();
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.enabled) return widget.child;
    final radius = widget.radius;
    return MouseRegion(
      opaque: false,
      onEnter: (event) {
        _hovered = true;
        _pointer.value = event.localPosition;
        _settle();
      },
      onHover: (event) => _pointer.value = event.localPosition,
      onExit: (_) {
        _hovered = false;
        _settle();
      },
      child: Listener(
        onPointerDown: (event) {
          if (_activePointer != null) return;
          _activePointer = event.pointer;
          _origin = event.localPosition;
          _pointer.value = event.localPosition;
          _drag.value = Offset.zero;
          _settle();
        },
        onPointerMove: (event) {
          if (event.pointer != _activePointer) return;
          _pointer.value = event.localPosition;
          _drag.value = event.localPosition - _origin;
        },
        onPointerUp: _letGo,
        onPointerCancel: _letGo,
        child: _GlassShape(
          motion: _motion,
          read: _deformation,
          child: CustomPaint(
            foregroundPainter: _GlassLightPainter(
              repaint: _light,
              readCenter: () => _pointer.value,
              readStrength: () => _press.value.clamp(0.0, 1.0),
              radius: radius,
            ),
            child: RepaintBoundary(child: widget.child),
          ),
        ),
      ),
    );
  }

  /// A fixed swell in points, so a wide bar moves no more than a small button,
  /// with the shape stretching along a drag and thinning across it.
  _Deformation? _deformation(Size size) {
    final press = _press.value;
    if (_still || size.isEmpty || press == 0 && _release.value <= 0) {
      return null;
    }
    final swell = (size.shortestSide * 0.10).clamp(2.0, 5.0) * press;
    var scaleX = 1 + swell / size.width;
    var scaleY = 1 + swell / size.height;
    final lean = _lean;
    scaleX += lean.dx.abs() * 0.05 - lean.dy.abs() * 0.025;
    scaleY += lean.dy.abs() * 0.05 - lean.dx.abs() * 0.025;
    return (lean: lean, scaleX: scaleX, scaleY: scaleY);
  }
}

typedef _Deformation = ({Offset lean, double scaleX, double scaleY});

/// Keep the hit test on the resting bounds, even mid-drag.
class _GlassShape extends SingleChildRenderObjectWidget {
  const _GlassShape({
    required this.motion,
    required this.read,
    required super.child,
  });

  final Listenable motion;
  final _Deformation? Function(Size) read;

  @override
  _RenderGlassShape createRenderObject(BuildContext context) =>
      _RenderGlassShape(this);

  @override
  void updateRenderObject(
    BuildContext context,
    _RenderGlassShape renderObject,
  ) => renderObject.update(this);
}

class _RenderGlassShape extends RenderTransform {
  _RenderGlassShape(this._shape)
    : super(
        transform: Matrix4.identity(),
        alignment: Alignment.center,
        transformHitTests: false,
      );

  _GlassShape _shape;
  _Deformation? _drawn;
  Size _bounds = Size.zero;

  void update(_GlassShape shape) {
    if (attached && shape.motion != _shape.motion) {
      _shape.motion.removeListener(_move);
      shape.motion.addListener(_move);
    }
    _shape = shape;
    _move();
  }

  void _move() {
    final next = _shape.read(_bounds);
    if (next == _drawn) return;
    _drawn = next;
    setIdentity();
    if (next == null) return;
    if (next.lean != Offset.zero) {
      translate(next.lean.dx * 3, next.lean.dy * 3);
    }
    scale(next.scaleX, next.scaleY, 1);
  }

  @override
  void performLayout() {
    super.performLayout();
    _bounds = size;
    _move();
  }

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _shape.motion.addListener(_move);
    _move();
  }

  @override
  void detach() {
    _shape.motion.removeListener(_move);
    super.detach();
  }
}

/// A soft light at the pointer, inside the control's shape. It adds no
/// backdrop read, so it costs the same over any page.
class _GlassLightPainter extends CustomPainter {
  const _GlassLightPainter({
    required Listenable repaint,
    required this.readCenter,
    required this.readStrength,
    required this.radius,
  }) : super(repaint: repaint);

  final Offset? Function() readCenter;
  final double Function() readStrength;
  final double radius;

  @override
  void paint(Canvas canvas, Size size) {
    final strength = readStrength();
    if (strength <= 0) return;
    final bounds = Offset.zero & size;
    final focus = readCenter() ?? bounds.center;
    final reach = size.longestSide.clamp(40.0, 180.0);
    canvas.drawRRect(
      RRect.fromRectAndRadius(bounds, Radius.circular(radius)),
      Paint()
        ..shader = RadialGradient(
          colors: [
            Colors.white.withValues(alpha: 0.20 * strength),
            Colors.white.withValues(alpha: 0),
          ],
        ).createShader(Rect.fromCircle(center: focus, radius: reach)),
    );
  }

  @override
  bool shouldRepaint(covariant _GlassLightPainter oldDelegate) =>
      radius != oldDelegate.radius;
}
