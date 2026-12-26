import 'package:flutter/gestures.dart';
import 'package:flutter/widgets.dart';

/// Observes a two-finger pinch without competing in Flutter's gesture arena.
///
/// A regular [GestureDetector.onScaleUpdate] also recognizes one-finger pans.
/// When wrapped around a scrollable, it can therefore win against the
/// scrollable's drag recognizer and make a vertical scroll stop unexpectedly.
/// Raw pointer observation keeps normal one-finger scrolling untouched while
/// still exposing a scale factor once exactly two touch pointers are present.
/// Only [_RestingFingersRecognizer] takes part, to keep two resting fingers
/// from also pressing what lies under them.
///
/// A trackpad's pinch counts too, from the first change in its scale: the
/// same gesture without one is a scroll.
class TwoFingerPinchListener extends StatefulWidget {
  const TwoFingerPinchListener({
    super.key,
    required this.child,
    required this.onStart,
    required this.onUpdate,
    required this.onEnd,
    this.onStartAt,
    this.enabled = true,
  });

  final Widget child;

  /// Whether pinches count. Turning this off keeps [child] and its state,
  /// which taking the listener away would not.
  final bool enabled;
  final VoidCallback onStart;

  /// Called with [onStart], with the point between the fingers on the screen.
  final ValueChanged<Offset>? onStartAt;
  final ValueChanged<double> onUpdate;
  final VoidCallback onEnd;

  @override
  State<TwoFingerPinchListener> createState() => _TwoFingerPinchListenerState();
}

class _TwoFingerPinchListenerState extends State<TwoFingerPinchListener> {
  /// How far a trackpad's scale moves before the gesture is a pinch.
  static const _trackpadSlop = 0.02;

  final Map<int, Offset> _touchPositions = <int, Offset>{};
  double? _initialSpan;
  bool _pinching = false;

  void _handlePointerDown(PointerDownEvent event) {
    if (event.kind != PointerDeviceKind.touch) return;
    _touchPositions[event.pointer] = event.localPosition;

    if (_touchPositions.length == 2) {
      _beginPinch();
    } else if (_touchPositions.length > 2) {
      _endPinch();
    }
  }

  void _handlePointerMove(PointerMoveEvent event) {
    if (!_touchPositions.containsKey(event.pointer)) return;
    _touchPositions[event.pointer] = event.localPosition;

    final initialSpan = _initialSpan;
    if (!_pinching || initialSpan == null || _touchPositions.length != 2) {
      return;
    }

    final span = _currentSpan;
    if (span <= 0) return;
    widget.onUpdate(span / initialSpan);
  }

  void _handlePointerEnd(PointerEvent event) {
    if (_touchPositions.remove(event.pointer) == null) return;
    _endPinch();

    // If a third finger was present, resume with the two remaining pointers
    // using their current distance as a fresh scale baseline.
    if (_touchPositions.length == 2) {
      _beginPinch();
    }
  }

  double get _currentSpan {
    final positions = _touchPositions.values.take(2).toList(growable: false);
    if (positions.length != 2) return 0;
    return (positions[0] - positions[1]).distance;
  }

  void _beginPinch() {
    final span = _currentSpan;
    if (span <= 0) return;
    _initialSpan = span;
    _pinching = true;
    widget.onStart();
    if (widget.onStartAt case final onStartAt?) {
      final fingers = _touchPositions.values.toList(growable: false);
      final box = context.findRenderObject()! as RenderBox;
      onStartAt(box.localToGlobal((fingers[0] + fingers[1]) / 2));
    }
  }

  void _endPinch() {
    if (_pinching) widget.onEnd();
    _pinching = false;
    _initialSpan = null;
  }

  void _handleTrackpadUpdate(PointerPanZoomUpdateEvent event) {
    if (_touchPositions.isNotEmpty) return;
    if (!_pinching) {
      if ((event.scale - 1).abs() < _trackpadSlop) return;
      _pinching = true;
      widget.onStart();
      widget.onStartAt?.call(event.position);
    }
    widget.onUpdate(event.scale);
  }

  @override
  void didUpdateWidget(TwoFingerPinchListener oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.enabled || !oldWidget.enabled) return;
    _endPinch();
    _touchPositions.clear();
  }

  @override
  Widget build(BuildContext context) {
    final enabled = widget.enabled;
    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: enabled ? _handlePointerDown : null,
      onPointerMove: enabled ? _handlePointerMove : null,
      onPointerUp: enabled ? _handlePointerEnd : null,
      onPointerCancel: enabled ? _handlePointerEnd : null,
      onPointerPanZoomUpdate: enabled ? _handleTrackpadUpdate : null,
      onPointerPanZoomEnd: enabled ? (_) => _endPinch() : null,
      child: RawGestureDetector(
        behavior: HitTestBehavior.translucent,
        excludeFromSemantics: true,
        gestures: {
          if (enabled)
            _RestingFingersRecognizer:
                GestureRecognizerFactoryWithHandlers<_RestingFingersRecognizer>(
                  _RestingFingersRecognizer.new,
                  (_) {},
                ),
        },
        child: widget.child,
      ),
    );
  }
}

/// Wins two fingers that came down before either one scrolled, tapped or
/// pressed, so a slow pinch never plays or picks the item under a finger.
class _RestingFingersRecognizer extends OneSequenceGestureRecognizer {
  _RestingFingersRecognizer()
    : super(supportedDevices: const {PointerDeviceKind.touch});

  final Set<int> _undecided = {};

  @override
  void addAllowedPointer(PointerDownEvent event) {
    super.addAllowedPointer(event);
    _undecided.add(event.pointer);
    if (_undecided.length == 2) resolve(GestureDisposition.accepted);
  }

  @override
  void handleEvent(PointerEvent event) {
    if (event is! PointerUpEvent && event is! PointerCancelEvent) return;
    resolvePointer(event.pointer, GestureDisposition.rejected);
    stopTrackingPointer(event.pointer);
  }

  @override
  void acceptGesture(int pointer) => _undecided.remove(pointer);

  @override
  void rejectGesture(int pointer) => _undecided.remove(pointer);

  @override
  void didStopTrackingLastPointer(int pointer) => _undecided.clear();

  @override
  String get debugDescription => 'resting fingers';
}
