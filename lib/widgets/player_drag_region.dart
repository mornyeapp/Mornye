import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/widgets.dart';

/// Separate hit regions can move the same vertical surface. Only the first
/// drag to win its arena may drive that surface until release or cancellation.
class PlayerDragGroup {
  bool _busy = false;
}

/// Only a drag that has won the gesture arena may move or settle the player.
/// A tap on a child control and a loss to another drag leave it at rest.
class PlayerDragRegion extends StatefulWidget {
  const PlayerDragRegion({
    super.key,
    required this.axis,
    required this.onStart,
    required this.onUpdate,
    required this.onEnd,
    required this.onCancel,
    this.group,
    this.target,
    this.behavior,
    this.supportedDevices,
    required this.child,
  });

  final Axis axis;
  final GestureDragStartCallback onStart;
  final GestureDragUpdateCallback onUpdate;
  final GestureDragEndCallback onEnd;
  final GestureDragCancelCallback onCancel;
  final PlayerDragGroup? group;

  /// The item under the pointer may change before the drag threshold.
  final ValueGetter<Object>? target;
  final HitTestBehavior? behavior;
  final Set<PointerDeviceKind>? supportedDevices;
  final Widget child;

  @override
  State<PlayerDragRegion> createState() => _PlayerDragRegionState();
}

class _PlayerDragRegionState extends State<PlayerDragRegion> {
  bool _dragging = false;
  bool _cancelled = false;
  PlayerDragGroup? _held;
  Object? _downTarget;

  void _release() {
    _dragging = false;
    _held?._busy = false;
    _held = null;
  }

  void _cancel() {
    if (!_dragging) return;
    _release();
    widget.onCancel();
  }

  @override
  void dispose() {
    // Rotation can remove the region before pointer up. Its route or the
    // titles it was moving can survive the layout change.
    if (_dragging) {
      _release();
      scheduleMicrotask(widget.onCancel);
    }
    super.dispose();
  }

  void _configure(DragGestureRecognizer drag) {
    drag
      ..supportedDevices = widget.supportedDevices
      ..gestureSettings = MediaQuery.maybeGestureSettingsOf(context)
      ..multitouchDragStrategy = ScrollConfiguration.of(
        context,
      ).getMultitouchDragStrategy(context)
      // Count the first movement even with a competing button. A sole
      // recognizer must also wait for movement before starting the drag.
      ..dragStartBehavior = DragStartBehavior.down
      ..onlyAcceptDragOnThreshold = true
      ..onDown = (_) {
        _downTarget = widget.target?.call();
      }
      ..onStart = (details) {
        if (!identical(_downTarget, widget.target?.call())) return;
        final group = widget.group;
        if (group?._busy == true) return;
        _held = group;
        group?._busy = true;
        _cancelled = false;
        _dragging = true;
        widget.onStart(details);
      }
      ..onUpdate = (details) {
        if (_dragging) widget.onUpdate(details);
      }
      ..onEnd = (details) {
        if (!_dragging) return;
        if (_cancelled) return _cancel();
        _release();
        widget.onEnd(details);
      }
      ..onCancel = _cancel;
  }

  @override
  Widget build(BuildContext context) => Listener(
    behavior: widget.behavior ?? HitTestBehavior.deferToChild,
    // An accepted drag ends on either up or cancel. Let the recognizer
    // decide which pointer actually ends it. A child may have won another.
    onPointerCancel: (_) => _cancelled = true,
    onPointerUp: (_) => _cancelled = false,
    onPointerPanZoomEnd: (_) => _cancelled = false,
    child: RawGestureDetector(
      behavior: widget.behavior,
      gestures: {
        if (widget.axis == Axis.horizontal)
          HorizontalDragGestureRecognizer:
              GestureRecognizerFactoryWithHandlers<
                HorizontalDragGestureRecognizer
              >(HorizontalDragGestureRecognizer.new, _configure)
        else
          VerticalDragGestureRecognizer:
              GestureRecognizerFactoryWithHandlers<
                VerticalDragGestureRecognizer
              >(VerticalDragGestureRecognizer.new, _configure),
      },
      child: widget.child,
    ),
  );
}
