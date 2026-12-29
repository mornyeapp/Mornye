import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

/// Repaint the nearest boundary on each tick without rebuilding its contents.
class RepaintOnChange extends SingleChildRenderObjectWidget {
  const RepaintOnChange({
    super.key,
    required this.repaint,
    required super.child,
  });

  final Listenable repaint;

  @override
  RenderRepaintOnChange createRenderObject(BuildContext context) =>
      RenderRepaintOnChange(repaint);

  @override
  void updateRenderObject(
    BuildContext context,
    RenderRepaintOnChange renderObject,
  ) => renderObject.repaint = repaint;
}

class RenderRepaintOnChange extends RenderProxyBox {
  RenderRepaintOnChange(this._repaint);

  Listenable _repaint;
  set repaint(Listenable value) {
    if (identical(value, _repaint)) return;
    if (attached) _repaint.removeListener(markNeedsPaint);
    _repaint = value;
    if (attached) _repaint.addListener(markNeedsPaint);
    markNeedsPaint();
  }

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _repaint.addListener(markNeedsPaint);
  }

  @override
  void detach() {
    _repaint.removeListener(markNeedsPaint);
    super.detach();
  }
}
