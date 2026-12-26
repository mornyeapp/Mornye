import 'dart:math' as math;

import 'package:flutter/rendering.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/theme/app_motion.dart';
import 'package:mornye/widgets/settings_group.dart'
    show materialRefreshedLayout;

/// Turns [child] once round when [value] changes, to say a mode such as
/// shuffle or repeat just turned on. A turn never passes edge-on, so the
/// glyph shows on every frame.
///
/// Only the Material style turns, at every size but TV, and not under
/// reduced motion. Paint only; nothing ticks at rest, where the child paints
/// as it is.
class TurnOnChange extends StatefulWidget {
  const TurnOnChange({
    super.key,
    required this.value,
    required this.child,
    this.when,
  });

  /// A new value turns the glyph.
  final Object? value;
  final Widget child;

  /// Turns only for changes it accepts, as a mode turned on; null turns for
  /// every change.
  final bool Function(Object? from, Object? to)? when;

  @override
  State<TurnOnChange> createState() => _TurnOnChangeState();
}

class _TurnOnChangeState extends State<TurnOnChange>
    with SingleTickerProviderStateMixin {
  // A whole turn is far for the M3E springs, which smear it over a few
  // frames; asked for by a tap, it may settle a few degrees past upright.
  static final _turn = SpringCurve.of(
    SpringDescription.withDampingRatio(mass: 1, stiffness: 150, ratio: 0.8),
  );

  AnimationController? _controller;
  final _run = ProxyAnimation(kAlwaysDismissedAnimation);

  bool get _moves =>
      TickerMode.valuesOf(context).enabled &&
      !MediaQuery.disableAnimationsOf(context) &&
      materialRefreshedLayout(context);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_controller?.isAnimating == true && !_moves) _controller!.value = 0;
  }

  @override
  void didUpdateWidget(TurnOnChange oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.value == widget.value) return;
    if (!_moves ||
        !(widget.when?.call(oldWidget.value, widget.value) ?? true)) {
      _controller?.value = 0;
      return;
    }
    var controller = _controller;
    if (controller == null) {
      controller = _controller = AnimationController(vsync: this);
      _run.parent = CurvedAnimation(parent: controller, curve: _turn);
    }
    controller
      ..duration = MotionPace.duration(_turn.duration)
      ..forward(from: 0);
  }

  @override
  void dispose() {
    _controller?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => _Turn(run: _run, child: widget.child);
}

class _Turn extends SingleChildRenderObjectWidget {
  const _Turn({required this.run, super.child});

  final Animation<double> run;

  @override
  _RenderTurn createRenderObject(BuildContext context) => _RenderTurn(run);

  @override
  void updateRenderObject(BuildContext context, _RenderTurn renderObject) {
    renderObject.run = run;
  }
}

class _RenderTurn extends RenderProxyBox {
  _RenderTurn(this._run);

  Animation<double> _run;
  set run(Animation<double> value) {
    if (identical(value, _run)) return;
    if (attached) {
      _run.removeListener(markNeedsPaint);
      value.addListener(markNeedsPaint);
    }
    _run = value;
    markNeedsPaint();
  }

  final _transform = LayerHandle<TransformLayer>();

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _run.addListener(markNeedsPaint);
  }

  @override
  void detach() {
    _run.removeListener(markNeedsPaint);
    super.detach();
  }

  @override
  void dispose() {
    _transform.layer = null;
    super.dispose();
  }

  Matrix4? get _matrix {
    final t = _run.value;
    // Past 1 the spring carries the glyph a few degrees on and back.
    if (t == 0 || t == 1) return null;
    final centre = size.center(Offset.zero);
    return Matrix4.identity()
      ..translateByDouble(centre.dx, centre.dy, 0, 1)
      ..rotateZ(2 * math.pi * t)
      ..translateByDouble(-centre.dx, -centre.dy, 0, 1);
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    final child = this.child;
    if (child == null) return;
    final matrix = _matrix;
    if (matrix == null) {
      _transform.layer = null;
      context.paintChild(child, offset);
      return;
    }
    _transform.layer = context.pushTransform(
      needsCompositing,
      offset,
      matrix,
      super.paint,
      oldLayer: _transform.layer,
    );
  }

  @override
  void applyPaintTransform(RenderBox child, Matrix4 transform) {
    final matrix = _matrix;
    if (matrix != null) transform.multiply(matrix);
  }
}
