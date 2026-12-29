import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

/// Like [SlideTransition], with the offset applied directly to the render box.
/// The contents and layout stay fixed while a finger or spring moves them.
class RepaintingSlideTransition extends SingleChildRenderObjectWidget {
  const RepaintingSlideTransition({
    super.key,
    required this.position,
    required super.child,
  });

  final Animation<Offset> position;

  @override
  RenderFractionalTranslation createRenderObject(BuildContext context) =>
      _RenderSlide(position);

  @override
  void updateRenderObject(
    BuildContext context,
    RenderFractionalTranslation renderObject,
  ) {
    (renderObject as _RenderSlide).position = position;
  }
}

class _RenderSlide extends RenderFractionalTranslation {
  _RenderSlide(this._position) : super(translation: _position.value);

  Animation<Offset> _position;

  set position(Animation<Offset> value) {
    if (identical(value, _position)) return;
    if (attached) _position.removeListener(_move);
    _position = value;
    if (attached) _position.addListener(_move);
    _move();
  }

  void _move() => translation = _position.value;

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _position.addListener(_move);
    _move();
  }

  @override
  void detach() {
    _position.removeListener(_move);
    super.detach();
  }
}

/// A slide measured in logical pixels, independent of the child's size.
/// Reuse one matrix while a whole page of rows moves together.
class RepaintingTranslation extends SingleChildRenderObjectWidget {
  const RepaintingTranslation({
    super.key,
    required this.distance,
    this.direction = AxisDirection.down,
    required super.child,
  });

  final Animation<double>? distance;
  final AxisDirection direction;

  @override
  RenderTransform createRenderObject(BuildContext context) =>
      _RenderTranslation()..update(distance, direction);

  @override
  void updateRenderObject(BuildContext context, RenderTransform renderObject) =>
      (renderObject as _RenderTranslation).update(distance, direction);
}

class _RenderTranslation extends RenderTransform {
  _RenderTranslation() : super(transform: Matrix4.identity());

  Animation<double>? _distance;
  AxisDirection _direction = AxisDirection.down;
  double _x = 0;
  double _y = 0;

  void update(Animation<double>? distance, AxisDirection direction) {
    if (!identical(distance, _distance)) {
      if (attached) _distance?.removeListener(_move);
      _distance = distance;
      if (attached) _distance?.addListener(_move);
    }
    _direction = direction;
    _move();
  }

  void _move() {
    final value = _distance?.value ?? 0.0;
    final (x, y) = switch (_direction) {
      AxisDirection.up => (0.0, -value),
      AxisDirection.down => (0.0, value),
      AxisDirection.left => (-value, 0.0),
      AxisDirection.right => (value, 0.0),
    };
    if (_x == x && _y == y) return;
    _x = x;
    _y = y;
    setIdentity();
    if (value != 0) translate(x, y);
  }

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _distance?.addListener(_move);
    _move();
  }

  @override
  void detach() {
    _distance?.removeListener(_move);
    super.detach();
  }
}
