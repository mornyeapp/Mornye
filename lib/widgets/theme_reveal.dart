import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/theme/app_motion.dart';

/// Lets a new theme grow out of the button that chose it: the page as it was
/// stays on top, and a soft shape opens in it over the new one.
class ThemeReveal extends StatefulWidget {
  const ThemeReveal({super.key, required this.child});

  final Widget child;

  /// How long the shape takes to fill the screen.
  static const Duration duration = Duration(milliseconds: 900);

  /// Whether a reveal is on its way, while the theme changes at once below.
  static final ValueNotifier<bool> isRunning = ValueNotifier(false);

  /// Keeps the page as it is now and opens it from [at], a global position.
  /// Call it right before the theme changes.
  static void from(BuildContext context, Offset at) =>
      context.findAncestorStateOfType<_ThemeRevealState>()?._start(at);

  @override
  State<ThemeReveal> createState() => _ThemeRevealState();
}

class _ThemeRevealState extends State<ThemeReveal>
    with SingleTickerProviderStateMixin {
  final _page = GlobalKey();
  late final _opening = AnimationController(vsync: this);
  ui.Image? _before;
  Offset _at = Offset.zero;

  void _start(Offset at) {
    if (MediaQuery.disableAnimationsOf(context)) return;
    final page = _page.currentContext?.findRenderObject();
    if (page is! RenderRepaintBoundary || !page.hasSize) return;
    final ui.Image image;
    try {
      image = page.toImageSync(
        pixelRatio: MediaQuery.devicePixelRatioOf(context),
      );
    } on Object {
      // Without a picture of the page the theme changes as it does elsewhere.
      return;
    }
    _before?.dispose();
    setState(() {
      _before = image;
      _at = page.globalToLocal(at);
    });
    ThemeReveal.isRunning.value = true;
    _opening.duration = MotionPace.duration(ThemeReveal.duration);
    _opening.forward(from: 0).whenCompleteOrCancel(() {
      if (!mounted || _before != image) return;
      _end();
    });
  }

  void _end() {
    ThemeReveal.isRunning.value = false;
    setState(() {
      _before?.dispose();
      _before = null;
    });
  }

  @override
  void dispose() {
    if (_before != null) ThemeReveal.isRunning.value = false;
    _opening.dispose();
    _before?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Stack(
    fit: StackFit.passthrough,
    textDirection: TextDirection.ltr,
    children: [
      RepaintBoundary(key: _page, child: widget.child),
      if (_before case final before?)
        Positioned.fill(
          child: AbsorbPointer(
            child: CustomPaint(painter: _RevealPainter(before, _at, _opening)),
          ),
        ),
    ],
  );
}

class _RevealPainter extends CustomPainter {
  _RevealPainter(this.before, this.at, this.opening) : super(repaint: opening);

  final ui.Image before;
  final Offset at;
  final Animation<double> opening;

  /// The waves of the shape, which turns as it grows.
  static const int _waves = 9;
  static const double _depth = .08;

  Path _shape(double radius, double turn) {
    final path = Path();
    const steps = _waves * 16;
    for (var step = 0; step <= steps; step++) {
      final angle = step / steps * math.pi * 2;
      final reach = radius * (1 - _depth * (1 - math.cos(angle * _waves)) / 2);
      final point =
          at + Offset(math.cos(angle + turn), math.sin(angle + turn)) * reach;
      step == 0
          ? path.moveTo(point.dx, point.dy)
          : path.lineTo(point.dx, point.dy);
    }
    return path..close();
  }

  @override
  void paint(Canvas canvas, Size size) {
    final far = [
      Offset.zero,
      size.topRight(Offset.zero),
      size.bottomLeft(Offset.zero),
      size.bottomRight(Offset.zero),
    ].map((corner) => (corner - at).distance).reduce(math.max);
    final along = Curves.easeInOutCubic.transform(opening.value);
    final shape = _shape(far * along / (1 - _depth) * 1.02, along * .8);
    canvas
      ..save()
      ..clipPath(
        Path.combine(
          PathOperation.difference,
          Path()..addRect(Offset.zero & size),
          shape,
        ),
      )
      ..drawImageRect(
        before,
        Offset.zero & Size(before.width.toDouble(), before.height.toDouble()),
        Offset.zero & size,
        Paint()..filterQuality = FilterQuality.none,
      )
      ..restore();
  }

  @override
  bool shouldRepaint(_RevealPainter old) =>
      before != old.before || at != old.at;
}
