import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

/// Leaves every touch that is not [near] to what lies under it.
class LookNearHit extends SingleChildRenderObjectWidget {
  const LookNearHit({super.key, required this.near, required super.child});

  final bool Function(Offset at) near;

  @override
  RenderObject createRenderObject(BuildContext context) => _RenderNearHit(near);

  @override
  void updateRenderObject(BuildContext context, RenderObject renderObject) =>
      (renderObject as _RenderNearHit).near = near;
}

class _RenderNearHit extends RenderProxyBox {
  _RenderNearHit(this.near);

  bool Function(Offset at) near;

  @override
  bool hitTest(BoxHitTestResult result, {required Offset position}) =>
      near(position) && super.hitTest(result, position: position);
}
