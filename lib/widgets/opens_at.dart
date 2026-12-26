import 'package:flutter/rendering.dart';
import 'package:material_ui/material_ui.dart';

/// Scrolls the strip in [child] to the item it opens at before the first
/// paint, so no frame shows it at its start.
class OpensAt extends SingleChildRenderObjectWidget {
  const OpensAt({
    super.key,
    required this.controller,
    required this.item,
    this.centers = true,
    required super.child,
  });

  final ScrollController controller;

  /// The item to bring to the middle.
  final RenderObject? Function() item;

  /// False leaves an item alone that shows whole at the start.
  final bool centers;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderOpensAt(controller, item, centers);

  @override
  void updateRenderObject(BuildContext context, RenderObject renderObject) =>
      (renderObject as _RenderOpensAt)
        ..controller = controller
        ..item = item
        ..centers = centers;
}

class _RenderOpensAt extends RenderProxyBox {
  _RenderOpensAt(this.controller, this.item, this.centers);

  ScrollController controller;
  RenderObject? Function() item;
  bool centers;
  bool _opened = false;

  void _open() {
    final shown = item();
    final viewport = RenderAbstractViewport.maybeOf(shown);
    if (shown == null || viewport == null || !controller.hasClients) return;
    final position = controller.position;
    double reveal(double alignment) => viewport
        .getOffsetToReveal(shown, alignment, axis: Axis.horizontal)
        .offset;
    if (!centers &&
        position.pixels >= reveal(1) &&
        position.pixels <= reveal(0)) {
      return;
    }
    position.correctPixels(
      reveal(.5).clamp(position.minScrollExtent, position.maxScrollExtent),
    );
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    if (!_opened) {
      _opened = true;
      _open();
    }
    super.paint(context, offset);
  }
}
