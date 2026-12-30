import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

/// Only the first and last visible frames change which controls can be
/// reached. Keep the contents built while their opacity follows the page.
class ControlFade extends ValueNotifier<bool> {
  ControlFade(this.opacity) : super(_visible(opacity)) {
    opacity.addListener(_sync);
  }

  final Animation<double> opacity;

  // Match the alpha that FadeTransition actually paints.
  static bool _visible(Animation<double> opacity) => opacity.value * 255 >= .5;

  void _sync() => value = _visible(opacity);

  @override
  void dispose() {
    opacity.removeListener(_sync);
    super.dispose();
  }

  Widget fade({required Widget child}) => controls(
    child: FadeTransition(opacity: opacity, child: child),
  );

  Widget controls({
    required Widget child,
    bool sliver = false,
    bool current = true,
  }) => ValueListenableBuilder(
    valueListenable: this,
    child: child,
    builder: (context, visible, child) {
      final hidden = !visible || !current;
      return ExcludeFocus(
        excluding: hidden,
        child: sliver
            ? SliverTransitionTapGuard(ignoring: hidden, sliver: child)
            : TransitionTapGuard(ignoring: hidden, child: child),
      );
    },
  );
}

/// A fading option must stop both new taps and ones already on their way.
/// Keep its element in place in case the user immediately turns back.
class TransitionTapGuard extends IgnorePointer {
  const TransitionTapGuard({
    super.key,
    required super.ignoring,
    required super.child,
  });

  @override
  RenderIgnorePointer createRenderObject(BuildContext context) =>
      _Row(ignoring: ignoring)..readSlop(context);

  @override
  void updateRenderObject(
    BuildContext context,
    RenderIgnorePointer renderObject,
  ) {
    super.updateRenderObject(context, renderObject);
    (renderObject as _Row).readSlop(context);
  }
}

class SliverTransitionTapGuard extends SliverIgnorePointer {
  const SliverTransitionTapGuard({
    super.key,
    required super.ignoring,
    required super.sliver,
  });

  @override
  RenderSliverIgnorePointer createRenderObject(BuildContext context) =>
      _Rows(ignoring: ignoring)..readSlop(context);

  @override
  void updateRenderObject(
    BuildContext context,
    RenderSliverIgnorePointer renderObject,
  ) {
    super.updateRenderObject(context, renderObject);
    (renderObject as _Rows).readSlop(context);
  }
}

class _Row extends RenderIgnorePointer with _HeldTaps {
  _Row({required super.ignoring});

  @override
  set ignoring(bool value) {
    if (value) cancelTaps();
    super.ignoring = value;
  }
}

class _Rows extends RenderSliverIgnorePointer with _HeldTaps {
  _Rows({required super.ignoring});

  @override
  set ignoring(bool value) {
    if (value) cancelTaps();
    super.ignoring = value;
  }
}

mixin _HeldTaps on RenderObject {
  bool get ignoring;

  // Match PrimaryPointerGestureRecognizer, including for a mouse. A small
  // pointer movement can still end in a button press.
  late double _slop;

  void readSlop(BuildContext context) {
    _slop = MediaQuery.maybeGestureSettingsOf(context)?.touchSlop ?? kTouchSlop;
  }

  // Only pointers that actually hit these controls. Leave an ongoing drag
  // alone, including a scroll that began over a row now sliding away.
  Map<int, Offset>? _down;

  @override
  void handleEvent(PointerEvent event, HitTestEntry entry) {
    super.handleEvent(event, entry);
    if (event is PointerDownEvent) {
      (_down ??= {})[event.pointer] = event.position;
    } else if (event is PointerUpEvent || event is PointerCancelEvent) {
      _down?.remove(event.pointer);
    } else if (event is PointerMoveEvent) {
      final start = _down?[event.pointer];
      if (start != null &&
          (event.position - start).distanceSquared > _slop * _slop) {
        _down!.remove(event.pointer);
      }
    }
  }

  void cancelTaps() {
    final down = _down;
    if (down == null) return;
    for (final pointer in down.keys) {
      GestureBinding.instance.cancelPointer(pointer);
    }
    _down = null;
  }

  // IgnorePointer normally only blocks actions. These labels belong to the
  // previous part and must also leave the accessibility tree.
  @override
  void visitChildrenForSemantics(RenderObjectVisitor visitor) {
    if (!ignoring) super.visitChildrenForSemantics(visitor);
  }
}
