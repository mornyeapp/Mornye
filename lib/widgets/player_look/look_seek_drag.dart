import 'package:flutter/gestures.dart';
import 'package:flutter/scheduler.dart';

/// A seek follows one finger, including the movement that wins the drag.
/// An accepted Flutter pan calls onEnd even when the system cancels it.
class LookSeekDrag extends PanGestureRecognizer {
  LookSeekDrag({this.immediate = false}) {
    dragStartBehavior = DragStartBehavior.down;
    onEnd = (_) => finish(_released);
    onCancel = () => finish(false);
  }

  final bool immediate;
  late void Function(bool keep) finish;
  int? _finger;
  bool _released = false;

  @override
  void addAllowedPointer(PointerDownEvent event) {
    if (_finger != null) return;
    _finger = event.pointer;
    super.addAllowedPointer(event);
    if (immediate) resolve(GestureDisposition.accepted);
  }

  @override
  void addAllowedPointerPanZoom(PointerPanZoomStartEvent event) {
    if (_finger != null) return;
    _finger = event.pointer;
    super.addAllowedPointerPanZoom(event);
  }

  @override
  void handleEvent(PointerEvent event) {
    _released = event is PointerUpEvent || event is PointerPanZoomEndEvent;
    super.handleEvent(event);
  }

  @override
  void didStopTrackingLastPointer(int pointer) {
    _finger = null;
    super.didStopTrackingLastPointer(pointer);
  }

  @override
  void dispose() {
    if (_finger != null) {
      // A layout change can replace just the recognizer while the player
      // stays mounted. Release the preview once its listeners can rebuild.
      SchedulerBinding.instance.addPostFrameCallback((_) => finish(false));
    }
    super.dispose();
  }
}
