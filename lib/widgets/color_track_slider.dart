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
  });

  /// From 0 at the start of the track to 1 at its end.
  final double value;
  final List<Color> colors;
  final String semanticLabel;
  final ValueChanged<double> onChanged;

  /// The person let go; the last change stands.
  final VoidCallback onChangeEnd;

  @override
  State<ColorTrackSlider> createState() => _ColorTrackSliderState();
}

class _ColorTrackSliderState extends State<ColorTrackSlider> {
  bool _held = false;
  bool _focused = false;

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

  void _hold(bool held) => setState(() => _held = held);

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
              _hold(true);
              _to(details.localPosition);
            },
            onHorizontalDragUpdate: (details) => _to(details.localPosition),
            onHorizontalDragEnd: (_) => _letGo(),
            onHorizontalDragCancel: () => _hold(false),
            child: SizedBox(
              height: compact ? 36 : 48,
              width: double.infinity,
              child: TweenAnimationBuilder<double>(
                tween: Tween(end: _held ? 1 : 0),
                duration: const Duration(milliseconds: 160),
                curve: Curves.easeOutCubic,
                builder: (context, held, _) => CustomPaint(
                  painter: _Track(
                    value: widget.value,
                    colors: widget.colors,
                    handle: colors.onSurface,
                    // A TV frames whatever its remote is on.
                    focus: _focused && !isAndroidTv ? colors.primary : null,
                    thickness: (compact ? 20 : 28) + held * 4,
                    rtl: Directionality.of(context) == TextDirection.rtl,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  void _letGo() {
    _hold(false);
    widget.onChangeEnd();
  }
}

class _Track extends CustomPainter {
  const _Track({
    required this.value,
    required this.colors,
    required this.handle,
    required this.focus,
    required this.thickness,
    required this.rtl,
  });

  final double value;
  final List<Color> colors;
  final Color handle;

  /// The ring of a slider the keyboard is on.
  final Color? focus;
  final double thickness;
  final bool rtl;

  /// How far the handle stays inside the track's ends.
  static const double edge = 8;
  static const double _bar = 4;
  static const double _gap = 5;

  /// A shorter piece beside the handle at an end would look like a fault.
  static const double _least = 4;

  @override
  void paint(Canvas canvas, Size size) {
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
      old.thickness != thickness ||
      old.rtl != rtl;
}
