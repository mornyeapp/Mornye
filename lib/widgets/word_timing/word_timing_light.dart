import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/providers/runtime_profile_provider.dart';
import 'package:mornye/theme/app_motion.dart';
import 'package:mornye/theme/material_motion.dart';
import 'package:mornye/theme/mornye_theme.dart';

/// A light that runs down over the lyrics once, when the words of the song
/// on show have been found. Lies over them and paints nothing at rest.
class WordTimingLight extends ConsumerStatefulWidget {
  const WordTimingLight({
    super.key,
    required this.song,
    required this.timed,
    required this.colors,
  });

  /// The lyrics as the song has them; other lyrics bring no light.
  final Object song;

  /// Whether their words light up as heard on this device.
  final bool timed;
  final ColorScheme colors;

  @override
  ConsumerState<WordTimingLight> createState() => _WordTimingLightState();
}

class _WordTimingLightState extends ConsumerState<WordTimingLight>
    with SingleTickerProviderStateMixin {
  AnimationController? _run;

  @override
  void didUpdateWidget(WordTimingLight oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.song, widget.song) || !widget.timed) {
      _run?.stop();
    } else if (!oldWidget.timed) {
      final run = _run ??= (AnimationController(vsync: this)
        ..addStatusListener((status) {
          if (status.isCompleted) setState(() {});
        }));
      run
        ..duration = MotionPace.duration(const Duration(milliseconds: 1500))
        ..forward(from: 0);
    }
  }

  @override
  void dispose() {
    _run?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final run = _run;
    if (run == null || !run.isAnimating) return const SizedBox.shrink();
    if (!TickerMode.valuesOf(context).enabled ||
        !MaterialMotionScope.allows(
          context,
          MaterialMotionTier.mid,
          MotionArea.lyrics,
        ) ||
        (context.isMornye &&
            ref.watch(calmAnimationsProvider(MotionArea.lyrics)))) {
      // This is a one-time acknowledgement, even if the page reappears.
      run.stop();
      return const SizedBox.shrink();
    }
    return IgnorePointer(
      child: RepaintBoundary(
        child: CustomPaint(
          painter: _LightPainter(
            run,
            // On a light page the ink of the lyrics would pass as a shadow.
            widget.colors.brightness == Brightness.dark
                ? widget.colors.onSurface
                : widget.colors.primary.withValues(alpha: 0.7),
          ),
        ),
      ),
    );
  }
}

class _LightPainter extends CustomPainter {
  _LightPainter(this.run, this.color) : super(repaint: run);

  final Animation<double> run;
  final Color color;

  static const _reach = 120.0;

  @override
  void paint(Canvas canvas, Size size) {
    final t = run.value;
    if (t <= 0 || t >= 1 || size.isEmpty) return;
    final eased = t * 0.55 + 0.45 * t * t * (3 - 2 * t);
    final y = eased * size.height;
    // It comes up at the top and dies down at the bottom.
    final strength = math.sin(t * math.pi).clamp(0.0, 1.0);
    final band = Rect.fromLTRB(
      0,
      y - _reach,
      size.width,
      y + _reach,
    ).intersect(Offset.zero & size);
    final light = Rect.fromLTRB(0, y - _reach, size.width, y + _reach);
    canvas
      ..saveLayer(band, Paint())
      ..drawRect(
        band,
        Paint()
          ..shader = LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [
              for (final alpha in const [0.0, 0.05, 0.16, 0.26, 0.16, 0.05, 0])
                color.withValues(alpha: color.a * alpha * strength),
            ],
            stops: const [0, 0.2, 0.38, 0.5, 0.62, 0.8, 1],
          ).createShader(light),
      )
      // Beside a cover the lyrics end in the middle of the page.
      ..drawRect(
        band,
        Paint()
          ..blendMode = BlendMode.dstIn
          ..shader = const LinearGradient(
            colors: [
              Color(0x00000000),
              Color(0xFF000000),
              Color(0xFF000000),
              Color(0x00000000),
            ],
            stops: [0, 0.18, 0.7, 1],
          ).createShader(light),
      )
      ..restore();
  }

  @override
  bool shouldRepaint(_LightPainter old) => old.color != color || old.run != run;
}
