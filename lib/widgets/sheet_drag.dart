import 'dart:async' show scheduleMicrotask, unawaited;
import 'dart:math' as math;

import 'package:flutter/gestures.dart' show computeHitSlop;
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
/// The sheet still chooses what a release does.
class ModalSheetDragSource extends StatefulWidget {
  const ModalSheetDragSource({
    super.key,
    this.entrance,
    this.onPullCancelled,
    this.sheetOpen,
    required this.child,
  });

  /// A rising modal that follows a finger, even before its first drag update.
  final AnimationController? entrance;

  /// The host can distinguish a system cancellation from a real release.
  final VoidCallback? onPullCancelled;

  /// Set, while a finger pulls a scrolling sheet and it settles after, to
  /// how open it is as the route's value would be: 1 at its opening size,
  /// [closeBelow] where letting go closes it. The route's scrim follows it.
  final ValueNotifier<double>? sheetOpen;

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
  Offset? _origin;
  bool _caught = false;

  // The sheet was open and still when the finger came down.
  bool _fromRest = false;
  double? _extent;
  double? _restExtent;

  // [ModalSheetDragSource.sheetOpen] follows a pull until it settles open.
  bool _openFollows = false;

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
    if (!_fromRest && widget.entrance?.isAnimating == true) {
      _origin = event.position;
    }
    _restExtent = _extent;
  }

  // BottomSheet hands over on drag start but waits for a second move to
  // stop its controller. Hold the visible position if the finger rests
  // after crossing slop. Let a scrolling child claim the same event first.
  void _move(PointerMoveEvent event) {
    final origin = _origin;
    if (origin == null || event.pointer != _pointer) return;
    final offset = event.position - origin;
    final slop = computeHitSlop(
      event.kind,
      MediaQuery.maybeGestureSettingsOf(context),
    );
    if (offset.dy.abs() <= slop) return;
    scheduleMicrotask(() {
      if (!mounted || _origin == null || _pointer != event.pointer) return;
      _origin = null;
      final clock = widget.entrance;
      if (clock == null ||
          !clock.isAnimating ||
          clock.status != AnimationStatus.forward ||
          clock.value >= 1) {
        return;
      }
      _caught = true;
      clock.stop();
    });
  }

  void _up(PointerEvent event) {
    if (event.pointer != _pointer) return;
    _pointer = null;
    _origin = null;
    _restExtent = null;
    if (event is PointerCancelEvent) widget.onPullCancelled?.call();
    _drag.release();
    if ((widget.sheetOpen?.value ?? 1) >= 1) _openFollows = false;
    if (_caught) {
      _caught = false;
      // A cancel or an inner control can leave no drag end to settle it.
      scheduleMicrotask(() {
        if (!mounted || _pointer != null) return;
        final clock = widget.entrance;
        if (clock != null &&
            !clock.isAnimating &&
            clock.status == AnimationStatus.forward &&
            ModalRoute.of(context)?.isActive == true) {
          unawaited(clock.forward());
        }
      });
    }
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
    _followOpen(notification);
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

  // A sheet resizing to its content leaves the scrim alone.
  void _followOpen(DraggableScrollableNotification notification) {
    final open = widget.sheetOpen;
    if (open == null) return;
    if (_pointer != null && _fromRest) _openFollows = true;
    if (!_openFollows) return;
    open.value = _openAt(notification);
    if (_pointer == null && open.value >= 1) _openFollows = false;
  }

  /// How open a scrolling sheet at its size is, as the route's value would
  /// be: 1 at its opening size, [ModalSheetDragSource.closeBelow] where
  /// letting go closes it, 0 at twice that pull.
  static double _openAt(DraggableScrollableNotification notification) {
    if (!notification.shouldCloseOnMinExtent) return 1;
    final smallest = notification.minExtent;
    final next = _snapAbove(notification);
    final closes = next == null ? smallest : (smallest + next) / 2;
    final opening = notification.initialExtent;
    if (opening - closes < 0.001) return 1;
    final pulled = (opening - notification.extent) / (opening - closes);
    return (1 - ModalSheetDragSource.closeBelow * pulled).clamp(0.0, 1.0);
  }

  /// The size a snapping sheet settles at above its smallest; null for a
  /// sheet that does not snap.
  static double? _snapAbove(DraggableScrollableNotification notification) {
    final sheet = notification.context
        .findAncestorWidgetOfExactType<DraggableScrollableSheet>();
    if (sheet == null || !sheet.snap) return null;
    var next = notification.maxExtent;
    for (final size in sheet.snapSizes ?? const <double>[]) {
      if (size > notification.minExtent + 0.001) next = math.min(next, size);
    }
    return next;
  }

  /// Whether a sheet held still and let go at its size closes: one that
  /// snaps settles at the nearest of its sizes, one that does not closes
  /// only at its smallest.
  static bool _closesOnRelease(DraggableScrollableNotification notification) {
    if (!notification.shouldCloseOnMinExtent) return false;
    final smallest = notification.minExtent;
    final extent = notification.extent;
    final next = _snapAbove(notification);
    if (next == null) return extent <= smallest + 0.001;
    return extent < (smallest + next) / 2;
  }

  @override
  Widget build(BuildContext context) => Listener(
    behavior: HitTestBehavior.translucent,
    onPointerDown: _down,
    onPointerMove: _move,
    onPointerUp: _up,
    onPointerCancel: _up,
    child: NotificationListener<DraggableScrollableNotification>(
      onNotification: _sized,
      child: NotificationListener<ScrollStartNotification>(
        onNotification: (notice) {
          if (notice.dragDetails != null) _origin = null;
          return false;
        },
        child: SheetDragScope(drag: _drag, child: widget.child),
      ),
    ),
  );
}
