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
