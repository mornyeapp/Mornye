import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/utils/android_tv.dart';
import 'package:mornye/utils/desktop_platform.dart';

/// A slider whose track shows the colors it picks from, with the bar handle
/// of the expressive slider.
class ColorTrackSlider extends StatefulWidget {
  const ColorTrackSlider({
    super.key,
    required this.value,
    required this.colors,
    required this.semanticLabel,
    required this.onChanged,
    required this.onChangeEnd,
    this.onChangeCancel,
  });

  /// From 0 at the start of the track to 1 at its end.
  final double value;
  final List<Color> colors;
  final String semanticLabel;
  final ValueChanged<double> onChanged;

  /// The person let go; the last change stands.
  final VoidCallback onChangeEnd;

  /// A drag was interrupted after the track started following the pointer.
  final VoidCallback? onChangeCancel;

  @override
  State<ColorTrackSlider> createState() => _ColorTrackSliderState();
}

class _ColorTrackSliderState extends State<ColorTrackSlider>
    with SingleTickerProviderStateMixin {
  late final _press = AnimationController(vsync: this);
  bool _held = false;
  bool _focused = false;
  bool _dragging = false;
  int? _pointer;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context) && _press.isAnimating) {
      _press.value = _held ? 1 : 0;
    }
  }

  @override
  void dispose() {
    // A queued pointer cancel may still reach the old hit-test path.
    _pointer = null;
    _press.dispose();
    super.dispose();
  }

  void _to(Offset at) {
    final width = context.size!.width;
    final part = ((at.dx - _Track.edge) / (width - _Track.edge * 2)).clamp(
      0.0,
      1.0,
    );
    widget.onChanged(
      Directionality.of(context) == TextDirection.rtl ? 1 - part : part,
    );
  }

  static String _percent(double value) =>
      '${(value.clamp(0.0, 1.0) * 100).round()}%';

  void _hold(bool held) {
    if (_held == held) return;
    _held = held;
    final target = held ? 1.0 : 0.0;
    if (MediaQuery.disableAnimationsOf(context)) {
      _press.value = target;
    } else {
      _press.animateTo(
        target,
        duration: const Duration(milliseconds: 160),
        curve: Curves.easeOutCubic,
      );
    }
  }

  void _finishDrag({required bool cancelled}) {
    _hold(false);
    if (!_dragging) return;
    _dragging = false;
    if (cancelled) {
      widget.onChangeCancel?.call();
    } else {
      widget.onChangeEnd();
    }
  }

  void _step(double by) {
    widget.onChanged((widget.value + by).clamp(0.0, 1.0));
    widget.onChangeEnd();
  }

  KeyEventResult _key(FocusNode node, KeyEvent event) {
    if (event is KeyUpEvent) return KeyEventResult.ignored;
    final way = switch (event.logicalKey) {
      LogicalKeyboardKey.arrowRight => 1,
      LogicalKeyboardKey.arrowLeft => -1,
      _ => 0,
    };
    if (way == 0) return KeyEventResult.ignored;
    _step(way * (Directionality.of(context) == TextDirection.rtl ? -.01 : .01));
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) {
    final compact = isDesktopPlatform;
    final colors = Theme.of(context).colorScheme;
    return Focus(
      canRequestFocus: false,
      skipTraversal: true,
      onKeyEvent: _key,
      child: FocusableActionDetector(
        onShowFocusHighlight: (shown) => setState(() => _focused = shown),
        mouseCursor: SystemMouseCursors.click,
        child: Semantics(
          slider: true,
          label: widget.semanticLabel,
          value: _percent(widget.value),
          increasedValue: _percent(widget.value + .05),
          decreasedValue: _percent(widget.value - .05),
          onIncrease: () => _step(.05),
          onDecrease: () => _step(-.05),
          // Flutter can end an accepted horizontal drag on pointer cancel.
          // See the cancellation before the recognizer commits the preview.
          child: Listener(
            onPointerDown: (event) => _pointer ??= event.pointer,
            onPointerUp: (event) {
              if (_pointer == event.pointer) _pointer = null;
            },
            onPointerCancel: (event) {
              if (_pointer != event.pointer) return;
              _pointer = null;
              _finishDrag(cancelled: true);
            },
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              excludeFromSemantics: true,
              // A touch that turns into a scroll of the page changes nothing.
              onTapDown: (_) => _hold(true),
              onTapCancel: () => _hold(false),
              onTapUp: (details) {
                _hold(false);
                _to(details.localPosition);
                widget.onChangeEnd();
              },
              onHorizontalDragStart: (details) {
                _dragging = true;
                _hold(true);
                _to(details.localPosition);
              },
              onHorizontalDragUpdate: (details) {
                if (_dragging) _to(details.localPosition);
              },
              onHorizontalDragEnd: (_) => _finishDrag(cancelled: false),
              onHorizontalDragCancel: () => _finishDrag(cancelled: true),
              child: SizedBox(
                height: compact ? 36 : 48,
                width: double.infinity,
                child: RepaintBoundary(
                  child: CustomPaint(
                    painter: _Track(
                      press: _press,
                      value: widget.value,
                      colors: widget.colors,
                      handle: colors.onSurface,
                      // A TV frames whatever its remote is on.
                      focus: _focused && !isAndroidTv ? colors.primary : null,
                      restingThickness: compact ? 20 : 28,
                      rtl: Directionality.of(context) == TextDirection.rtl,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _Track extends CustomPainter {
  const _Track({
    required this.press,
    required this.value,
    required this.colors,
    required this.handle,
    required this.focus,
    required this.restingThickness,
    required this.rtl,
  }) : super(repaint: press);

  final Animation<double> press;
  final double value;
  final List<Color> colors;
  final Color handle;

  /// The ring of a slider the keyboard is on.
  final Color? focus;
  final double restingThickness;
  final bool rtl;

  /// How far the handle stays inside the track's ends.
  static const double edge = 8;
  static const double _bar = 4;
  static const double _gap = 5;

  /// A shorter piece beside the handle at an end would look like a fault.
  static const double _least = 4;

  @override
  void paint(Canvas canvas, Size size) {
    final thickness = restingThickness + press.value * 4;
    final middle = size.height / 2;
    final part = rtl ? 1 - value : value;
    final x = edge + part * (size.width - edge * 2);
    final track = Rect.fromLTWH(
      0,
      middle - thickness / 2,
      size.width,
      thickness,
    );
    final outer = RRect.fromRectAndRadius(
      track,
      Radius.circular(thickness / 2),
    );
    if (focus case final color?) {
      canvas.drawRRect(
        outer.inflate(4),
        Paint()
          ..color = color
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2,
      );
    }
    final paint = Paint()
      ..shader = LinearGradient(
        begin: rtl ? Alignment.centerRight : Alignment.centerLeft,
        end: rtl ? Alignment.centerLeft : Alignment.centerRight,
        colors: colors,
      ).createShader(track);
    const inner = Radius.circular(2);
    final before = x - _bar / 2 - _gap;
    final after = x + _bar / 2 + _gap;
    // The ends keep their round shape while the handle cuts into them.
    canvas
      ..save()
      ..clipRRect(outer);
    if (before > _least) {
      canvas.drawRRect(
        RRect.fromRectAndCorners(
          Rect.fromLTRB(0, track.top, before, track.bottom),
          topRight: inner,
          bottomRight: inner,
        ),
        paint,
      );
    }
    if (after < size.width - _least) {
      canvas.drawRRect(
        RRect.fromRectAndCorners(
          Rect.fromLTRB(after, track.top, size.width, track.bottom),
          topLeft: inner,
          bottomLeft: inner,
        ),
        paint,
      );
    }
    canvas
      ..restore()
      ..drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromCenter(
            center: Offset(x, middle),
            width: _bar,
            height: math.min(size.height, thickness + 16),
          ),
          const Radius.circular(_bar / 2),
        ),
        Paint()..color = handle,
      );
  }

  @override
  bool shouldRepaint(_Track old) =>
      old.value != value ||
      old.colors != colors ||
      old.handle != handle ||
      old.focus != focus ||
      old.press != press ||
      old.restingThickness != restingThickness ||
      old.rtl != rtl;
}
