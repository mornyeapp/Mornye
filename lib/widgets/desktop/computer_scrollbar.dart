import 'dart:ui' show lerpDouble;

import 'package:flutter/gestures.dart' show PointerExitEvent, PointerHoverEvent;
import 'package:material_ui/material_ui.dart';
import 'package:mornye/theme/app_motion.dart';

/// A Material computer's scrollbar: the thumb grows from its resting
/// thickness to its active one, and darkens, while the pointer is over it or
/// drags it. Both ends come from the [ScrollbarThemeData].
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
    _active.animateTo(
      _hovered || _dragged ? 1 : 0,
      duration: spec.duration,
      curve: spec.curve,
    );
  }

  @override
  void updateScrollbarPainter() {
    final theme = _theme;
    final ink = Theme.of(context).colorScheme.onSurface;
    final active = {_dragged ? WidgetState.dragged : WidgetState.hovered};
    final t = _active.value;
    scrollbarPainter
      ..color = Color.lerp(
        theme.thumbColor?.resolve(_rest) ?? ink.withValues(alpha: 0.1),
        theme.thumbColor?.resolve(active) ?? ink.withValues(alpha: 0.5),
        t,
      )!
      ..thickness = lerpDouble(
        theme.thickness?.resolve(_rest) ?? 8,
        theme.thickness?.resolve(active) ?? 12,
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
    super.handleHover(event);
    final over = isPointerOverScrollbar(
      event.position,
      event.kind,
      forHover: true,
    );
    if (over == _hovered) return;
    _hovered = over;
    _settle();
  }

  @override
  void handleHoverExit(PointerExitEvent event) {
    super.handleHoverExit(event);
    if (!_hovered) return;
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
    super.dispose();
  }
}
