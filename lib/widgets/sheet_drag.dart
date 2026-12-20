import 'dart:math' as math;

import 'package:flutter/services.dart' show HapticFeedback;
import 'package:material_ui/material_ui.dart';

/// How a finger is moving a sheet right now, for the parts of the sheet that
/// answer it (its handle). A sheet's scaffolding owns one and publishes it
/// with [SheetDragScope]; nothing else needs to know who moves the sheet.
class SheetDrag extends ChangeNotifier {
  double _pull = 0;
  bool _armed = false;
  bool _held = false;

  /// How far the finger has moved the sheet from where it rested, in logical
  /// pixels: positive down (toward closing), negative up (the sheet grows).
  double get pull => _pull;

  /// Whether letting go now would act: close the sheet, or snap it to the
  /// next size a sheet of its own kind snaps to.
  bool get armed => _armed;

  /// Whether a finger is moving the sheet.
  bool get held => _held;

  /// Reports the finger's place. One light tick plays as [armed] turns on;
  /// none while it stays on or off.
  void move(double pull, {bool armed = false}) {
    if (_held && pull == _pull && armed == _armed) return;
    if (armed && !_armed) HapticFeedback.lightImpact();
    _held = true;
    _pull = pull;
    _armed = armed;
    notifyListeners();
  }

  /// The finger let go, or stopped moving the sheet.
  void release() {
    if (!_held) return;
    _held = false;
    _pull = 0;
    _armed = false;
    notifyListeners();
  }
}

/// Publishes [drag] to the sheet below. Dependents rebuild only when the
/// notifier itself is replaced; they listen to it for each move.
class SheetDragScope extends InheritedWidget {
  const SheetDragScope({super.key, required this.drag, required super.child});

  final SheetDrag drag;

  static SheetDrag? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<SheetDragScope>()?.drag;

  @override
  bool updateShouldNotify(SheetDragScope oldWidget) => drag != oldWidget.drag;
}

/// Reads how a finger drags the modal sheet around [child], both ways a
/// modal sheet moves, and publishes it with [SheetDragScope]:
///
/// - the sheet's own drag (its header, or any part that does not scroll),
///   which moves the route: letting go under half the sheet's height
///   closes it;
/// - a [DraggableScrollableSheet] inside, dragged by its handle or by its
///   body scrolled to the top, which changes its size: letting go closes it
///   once it would settle at its smallest size.
///
/// What a release does is the sheet's own; this only reads it.
class ModalSheetDragSource extends StatefulWidget {
  const ModalSheetDragSource({super.key, required this.child});

  final Widget child;

  /// The route's value below which the sheet's own drag closes on release.
  static const closeBelow = 0.5;

  @override
  State<ModalSheetDragSource> createState() => _ModalSheetDragSourceState();
}

class _ModalSheetDragSourceState extends State<ModalSheetDragSource> {
  final _drag = SheetDrag();
  Animation<double>? _route;
  int? _pointer;

  // The sheet was open and still when the finger came down.
  bool _fromRest = false;
  double? _extent;
  double? _restExtent;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final route = ModalRoute.of(context)?.animation;
    if (route == _route) return;
    _route?.removeListener(_routeMoved);
    _route = route?..addListener(_routeMoved);
  }

  @override
  void dispose() {
    _route?.removeListener(_routeMoved);
    _drag.dispose();
    super.dispose();
  }

  void _down(PointerDownEvent event) {
    if (_pointer != null) return;
    _pointer = event.pointer;
    _fromRest = _route?.isCompleted ?? true;
    _restExtent = _extent;
  }

  void _up(PointerEvent event) {
    if (event.pointer != _pointer) return;
    _pointer = null;
    _restExtent = null;
    _drag.release();
  }

  void _routeMoved() {
    final route = _route;
    if (_pointer == null || !_fromRest || route == null) return;
    // Leaving: the drag has already closed the sheet.
    if (route.status == AnimationStatus.reverse) {
      _drag.release();
      return;
    }
    final box = context.findRenderObject();
    if (box is! RenderBox || !box.hasSize) return;
    final value = route.value;
    _drag.move(
      (1 - value) * box.size.height,
      armed: value < ModalSheetDragSource.closeBelow,
    );
  }

  bool _sized(DraggableScrollableNotification notification) {
    final previous = _extent;
    _extent = notification.extent;
    if (_pointer == null || !_fromRest) return false;
    final rest = _restExtent ??= previous ?? notification.initialExtent;
    var pull = (rest - notification.extent) * MediaQuery.sizeOf(context).height;
    // At its full height the sheet has nothing more to grow.
    if (pull < 0 && notification.extent >= notification.maxExtent - 0.001) {
      pull = 0;
    }
    _drag.move(pull, armed: pull > 0 && _closesOnRelease(notification));
    return false;
  }

  /// Whether a sheet held still and let go at its size closes: one that
  /// snaps settles at the nearest of its sizes, one that does not closes
  /// only at its smallest.
  static bool _closesOnRelease(DraggableScrollableNotification notification) {
    if (!notification.shouldCloseOnMinExtent) return false;
    final smallest = notification.minExtent;
    final extent = notification.extent;
    final sheet = notification.context
        .findAncestorWidgetOfExactType<DraggableScrollableSheet>();
    if (sheet == null || !sheet.snap) return extent <= smallest + 0.001;
    var next = notification.maxExtent;
    for (final size in sheet.snapSizes ?? const <double>[]) {
      if (size > smallest + 0.001) next = math.min(next, size);
    }
    return extent < (smallest + next) / 2;
  }

  @override
  Widget build(BuildContext context) => Listener(
    behavior: HitTestBehavior.translucent,
    onPointerDown: _down,
    onPointerUp: _up,
    onPointerCancel: _up,
    child: NotificationListener<DraggableScrollableNotification>(
      onNotification: _sized,
      child: SheetDragScope(drag: _drag, child: widget.child),
    ),
  );
}
