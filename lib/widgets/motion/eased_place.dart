import 'dart:math' as math;

import 'package:flutter/rendering.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/theme/app_motion.dart';

/// Paints [child] where it stood when its parent moves its bottom edge in one
/// frame, then eases it there; paint only, and keyboard moves are followed.
class EasedPlace extends StatefulWidget {
  const EasedPlace({
    super.key,
    this.enabled = true,
    this.riseFrom,
    this.drop,
    this.dropChanges,
    required this.child,
  });

  /// Off, the child is painted where its parent puts it.
  final bool enabled;

  /// How far below its new place at most a move up starts, where chrome
  /// that took the old place at once would hide the child.
  final double? riseFrom;

  /// How far below its place the child is drawn, asked again whenever
  /// [dropChanges] says so.
  final double Function()? drop;
  final Listenable? dropChanges;

  final Widget child;

  @override
  State<EasedPlace> createState() => _EasedPlaceState();
}

class _EasedPlaceState extends State<EasedPlace>
    with SingleTickerProviderStateMixin {
  // Made on the first move, so a child that never moves runs no ticker.
  AnimationController? _controller;
  final _progress = _Progress();
  AppMotionSpec _motion = const AppMotionSpec(Duration.zero, Curves.linear);

  void _moved() {
    final motion = _motion;
    final controller = _controller ??= AnimationController(vsync: this);
    controller.duration = motion.duration;
    _progress.bind(controller, motion.curve);
    // The frame that found the move paints it at its start.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) controller.forward(from: 0);
    });
  }

  @override
  void dispose() {
    _controller?.dispose();
    _progress.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    _motion = AppMotion.surface(context);
    return _EasedPlaceBox(
      enabled: widget.enabled && _motion.duration > Duration.zero,
      riseFrom: widget.riseFrom ?? double.infinity,
      keyboard: MediaQuery.viewInsetsOf(context).bottom,
      progress: _progress,
      drop: widget.drop,
      dropChanges: widget.dropChanges,
      onMoved: _moved,
      child: widget.child,
    );
  }
}

/// The eased fraction of the current move, 1 at rest.
class _Progress extends ChangeNotifier {
  AnimationController? _controller;
  Curve _curve = Curves.linear;

  double get value {
    final controller = _controller;
    if (controller == null) return 1;
    return _curve.transform(controller.value.clamp(0.0, 1.0));
  }

  void bind(AnimationController controller, Curve curve) {
    _curve = curve;
    if (identical(controller, _controller)) return;
    _controller = controller..addListener(notifyListeners);
  }
}

class _EasedPlaceBox extends SingleChildRenderObjectWidget {
  const _EasedPlaceBox({
    required this.enabled,
    required this.riseFrom,
    required this.keyboard,
    required this.progress,
    required this.drop,
    required this.dropChanges,
    required this.onMoved,
    required super.child,
  });

  final bool enabled;
  final double riseFrom;
  final double keyboard;
  final _Progress progress;
  final double Function()? drop;
  final Listenable? dropChanges;
  final VoidCallback onMoved;

  @override
  _RenderEasedPlace createRenderObject(BuildContext context) =>
      _RenderEasedPlace(progress, onMoved)
        ..enabled = enabled
        ..riseFrom = riseFrom
        ..drop = drop
        ..dropChanges = dropChanges
        ..keyboard = keyboard;

  @override
  void updateRenderObject(
    BuildContext context,
    _RenderEasedPlace renderObject,
  ) {
    renderObject
      ..enabled = enabled
      ..riseFrom = riseFrom
      ..drop = drop
      ..dropChanges = dropChanges
      ..keyboard = keyboard
      ..onMoved = onMoved;
  }
}

class _RenderEasedPlace extends RenderProxyBox {
  _RenderEasedPlace(this._progress, this.onMoved);

  final _Progress _progress;
  VoidCallback onMoved;

  bool enabled = true;
  double riseFrom = double.infinity;
  double keyboard = 0;
  double Function()? drop;

  Listenable? _dropChanges;
  set dropChanges(Listenable? value) {
    if (identical(value, _dropChanges)) return;
    if (attached) {
      _dropChanges?.removeListener(markNeedsPaint);
      value?.addListener(markNeedsPaint);
    }
    _dropChanges = value;
    markNeedsPaint();
  }

  /// Where the bottom edge stood and the keyboard height at the last paint.
  double? _lastBottom;
  double _lastDrop = 0;
  double _lastKeyboard = 0;

  /// How far above or below its place the child stood when the move began.
  double _from = 0;

  /// Set from the frame that finds a move until its animation starts.
  bool _starting = false;

  double get _shift {
    if (_starting) return _from;
    final left = 1 - _progress.value;
    return left == 0 ? 0 : _from * left;
  }

  /// How far below its place the child is drawn now.
  double get _drawn => _shift + _lastDrop;

  double? get _bottom {
    final data = parentData;
    if (data is! BoxParentData || !hasSize) return null;
    return data.offset.dy + size.height;
  }

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _progress.addListener(_tick);
    _dropChanges?.addListener(markNeedsPaint);
  }

  @override
  void detach() {
    _progress.removeListener(_tick);
    _dropChanges?.removeListener(markNeedsPaint);
    super.detach();
  }

  void _tick() {
    _starting = false;
    markNeedsPaint();
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    final bottom = _bottom;
    final last = _lastBottom;
    final drop = this.drop?.call() ?? 0;
    if (bottom != null && last != null && (bottom - last).abs() > 0.5) {
      // What the drop makes up for is no move.
      final moved = last + _lastDrop - bottom - drop;
      if (enabled && keyboard == _lastKeyboard) {
        // A positive shift draws the child below its place: a move up.
        _from = math.min(_shift + moved, riseFrom);
        _starting = true;
        onMoved();
      } else {
        _from = 0;
        _starting = false;
      }
    }
    _lastBottom = bottom;
    _lastKeyboard = keyboard;
    _lastDrop = drop;
    final shift = _drawn;
    if (shift == 0 || child == null) {
      layer = null;
      super.paint(context, offset);
      return;
    }
    layer = context.pushTransform(
      needsCompositing,
      offset,
      Matrix4.translationValues(0, shift, 0),
      super.paint,
      oldLayer: layer is TransformLayer ? layer! as TransformLayer : null,
    );
  }

  // Touches land where the child is drawn, also outside its laid-out box.
  @override
  bool hitTest(BoxHitTestResult result, {required Offset position}) {
    final shift = _drawn;
    if (shift == 0) return super.hitTest(result, position: position);
    return result.addWithPaintOffset(
      offset: Offset(0, shift),
      position: position,
      hitTest: (result, transformed) =>
          super.hitTest(result, position: transformed),
    );
  }

  @override
  void applyPaintTransform(RenderBox child, Matrix4 transform) {
    final shift = _drawn;
    if (shift != 0) transform.translateByDouble(0, shift, 0, 1);
  }
}
