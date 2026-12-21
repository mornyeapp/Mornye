import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

/// Hands a mouse wheel turned with Ctrl held (or Cmd on a Mac) over [sliver]
/// to [onZoom] as its vertical travel, in place of a scroll. Other wheels
/// scroll as before.
class SliverWheelZoom extends SingleChildRenderObjectWidget {
  const SliverWheelZoom({
    super.key,
    required this.onZoom,
    required Widget sliver,
  }) : super(child: sliver);

  final ValueChanged<double> onZoom;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderSliverWheelZoom(onZoom);

  @override
  void updateRenderObject(BuildContext context, RenderObject renderObject) {
    (renderObject as _RenderSliverWheelZoom).onZoom = onZoom;
  }
}

/// Whether the key that turns the wheel into a zoom is down: Ctrl, or Cmd on
/// a Mac.
bool desktopWheelZoomKeyHeld() {
  final keys = HardwareKeyboard.instance;
  return keys.isControlPressed ||
      (defaultTargetPlatform == TargetPlatform.macOS && keys.isMetaPressed);
}

/// Whether a wheel event at [event]'s position lands on a [SliverWheelZoom].
bool hitsDesktopWheelZoom(GestureBinding binding, PointerEvent event) {
  final result = HitTestResult();
  binding.hitTestInView(result, event.position, event.viewId);
  return result.path.any((entry) => entry.target is _RenderSliverWheelZoom);
}

class _RenderSliverWheelZoom extends RenderProxySliver {
  _RenderSliverWheelZoom(this.onZoom);

  ValueChanged<double> onZoom;

  // The gaps between cells count too. Being inside the scroll view, this
  // claims the wheel before the scroll view does.
  @override
  bool hitTestSelf({
    required double mainAxisPosition,
    required double crossAxisPosition,
  }) => true;

  @override
  void handleEvent(PointerEvent event, SliverHitTestEntry entry) {
    if (event is! PointerScrollEvent || !desktopWheelZoomKeyHeld()) return;
    GestureBinding.instance.pointerSignalResolver.register(event, (resolved) {
      if (resolved is PointerScrollEvent) onZoom(resolved.scrollDelta.dy);
    });
  }
}
