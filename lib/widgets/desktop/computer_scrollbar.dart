import 'dart:ui' show lerpDouble;

import 'package:flutter/gestures.dart' show PointerExitEvent, PointerHoverEvent;
import 'package:material_ui/material_ui.dart';
import 'package:mornye/theme/app_motion.dart';

/// How near a page's end edge the pointer brings its scrollbar out.
const double computerScrollbarReach = 24;

/// The thumb's thickness, wider under the pointer and while dragged.
double computerScrollbarThickness(
  BuildContext context,
  Set<WidgetState> states,
) =>
    ScrollbarTheme.of(context).thickness?.resolve(states) ??
    (states.isEmpty ? 6 : 10);

Color computerScrollbarColor(BuildContext context, Set<WidgetState> states) {
  final theme = Theme.of(context);
  final dark = theme.brightness == Brightness.dark;
  return ScrollbarTheme.of(context).thumbColor?.resolve(states) ??
      theme.colorScheme.onSurface.withValues(
        alpha: states.isEmpty ? (dark ? 0.3 : 0.2) : 0.5,
      );
}

/// A computer's scrollbar. It stays out of sight, also while the page
/// scrolls, until the pointer comes to the edge: a mouse without a wheel has
/// no other way down. The thumb then grows and darkens under the pointer.
/// Where a theme asks for a visible thumb (a menu or dialog cut off at its
/// end) it stays in view.
class ComputerScrollbar extends RawScrollbar {
  const ComputerScrollbar({super.key, required super.child, super.controller})
    : super(
        fadeDuration: const Duration(milliseconds: 300),
        timeToFade: const Duration(milliseconds: 600),
      );

  @override
  RawScrollbarState<ComputerScrollbar> createState() =>
      _ComputerScrollbarState();
}

class _ComputerScrollbarState extends RawScrollbarState<ComputerScrollbar> {
  late final AnimationController _active = AnimationController(vsync: this)
    ..addListener(updateScrollbarPainter);
  late final AnimationController _shown = AnimationController(vsync: this)
    ..addListener(updateScrollbarPainter);
  bool _near = false;
  bool _hovered = false;
  bool _dragged = false;

  static const _rest = <WidgetState>{};

  ScrollbarThemeData get _theme => ScrollbarTheme.of(context);

  @override
  bool get showScrollbar =>
      _theme.thumbVisibility?.resolve({
        if (_hovered) WidgetState.hovered,
        if (_dragged) WidgetState.dragged,
      }) ??
      false;

  @override
  bool get enableGestures => _theme.interactive ?? true;

  void _settle() {
    // A drag held where the thumb is already wide only changes its colour.
    updateScrollbarPainter();
    final spec = AppMotion.effectsFast(
      context,
      const AppMotionSpec(Duration.zero, Curves.linear),
    );
    for (final (controller, on) in [
      (_active, _hovered || _dragged),
      (_shown, _near || _dragged),
    ]) {
      controller.animateTo(
        on ? 1 : 0,
        duration: spec.duration,
        curve: spec.curve,
      );
    }
  }

  @override
  void updateScrollbarPainter() {
    final theme = _theme;
    final active = {_dragged ? WidgetState.dragged : WidgetState.hovered};
    final t = _active.value;
    final color = Color.lerp(
      computerScrollbarColor(context, _rest),
      computerScrollbarColor(context, active),
      t,
    )!;
    scrollbarPainter
      ..color = color.withValues(
        alpha: showScrollbar ? color.a : color.a * _shown.value,
      )
      ..thickness = lerpDouble(
        computerScrollbarThickness(context, _rest),
        computerScrollbarThickness(context, active),
        t,
      )!
      ..trackColor = Colors.transparent
      ..trackBorderColor = Colors.transparent
      ..textDirection = Directionality.of(context)
      ..radius = theme.radius ?? const Radius.circular(8)
      ..crossAxisMargin = theme.crossAxisMargin ?? 2
      ..mainAxisMargin = theme.mainAxisMargin ?? 0
      ..minLength = theme.minThumbLength ?? 48
      ..padding = MediaQuery.paddingOf(context)
      ..scrollbarOrientation = widget.scrollbarOrientation
      ..ignorePointer = !enableGestures;
  }

  @override
  void handleHover(PointerHoverEvent event) {
    final box = context.findRenderObject()! as RenderBox;
    final at = box.globalToLocal(event.position);
    final rtl = Directionality.of(context) == TextDirection.rtl;
    final fromEdge = rtl ? at.dx : box.size.width - at.dx;
    final near = fromEdge <= computerScrollbarReach;
    // The base class wakes the bar only for a pointer on its own strip.
    super.handleHover(
      near
          ? event.copyWith(
              position: box.localToGlobal(
                Offset(rtl ? 4 : box.size.width - 4, at.dy),
              ),
            )
          : event,
    );
    final over = fromEdge <= scrollbarPainter.thickness + 4;
    if (over == _hovered && near == _near) return;
    _hovered = over;
    _near = near;
    _settle();
  }

  @override
  void handleHoverExit(PointerExitEvent event) {
    super.handleHoverExit(event);
    if (!_near) return;
    _near = false;
    _hovered = false;
    _settle();
  }

  @override
  void handleThumbPressStart(Offset localPosition) {
    super.handleThumbPressStart(localPosition);
    _dragged = true;
    _settle();
  }

  @override
  void handleThumbPressEnd(Offset localPosition, Velocity velocity) {
    super.handleThumbPressEnd(localPosition, velocity);
    _dragged = false;
    _settle();
  }

  @override
  void dispose() {
    _active.dispose();
    _shown.dispose();
    super.dispose();
  }
}
