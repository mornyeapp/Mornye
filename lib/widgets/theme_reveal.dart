import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/screens/onboarding/onboarding_shapes.dart'
    show placePath;
import 'package:mornye/theme/app_motion.dart';
import 'package:mornye/theme/material_motion.dart';
import 'package:mornye/utils/raster_snapshots.dart';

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
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  final _page = GlobalKey();
  late final _opening = AnimationController(vsync: this);
  ui.Image? _before;
  Offset _at = Offset.zero;
  late MaterialMotionTier _tier;
  bool _enabled = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _tier = MaterialMotionScope.of(context, MotionArea.pages);
    _enabled =
        _tier.atLeast(MaterialMotionTier.mid) &&
        !MediaQuery.disableAnimationsOf(context) &&
        TickerMode.valuesOf(context).enabled;
    if (!_enabled) _release();
  }

  void _start(Offset at) {
    if (!_enabled || !RasterSnapshots.ready) return;
    final page = _page.currentContext?.findRenderObject();
    if (page is! RenderRepaintBoundary || !page.hasSize || page.size.isEmpty) {
      return;
    }
    final ui.Image image;
    try {
      image = page.toImageSync(
        pixelRatio: MaterialMotionScope.deviceOf(
          context,
        ).snapshotRatio(page.size, View.of(context).devicePixelRatio),
      );
    } on Object {
      // Without a picture of the page the theme changes as it does elsewhere.
      return;
    }
    if (_before == null) {
      WidgetsBinding.instance.addObserver(this);
      RasterSnapshots.readiness.addListener(_checkSurface);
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
      setState(_release);
    });
  }

  void _checkSurface() {
    if (!RasterSnapshots.ready) _interrupt();
  }

  @override
  void didHaveMemoryPressure() => _interrupt();

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.hidden ||
        state == AppLifecycleState.paused ||
        state == AppLifecycleState.detached) {
      _interrupt();
    }
  }

  void _interrupt() {
    if (mounted && _before != null) setState(_release);
  }

  void _release() {
    final image = _before;
    if (image == null) return;
    WidgetsBinding.instance.removeObserver(this);
    RasterSnapshots.readiness.removeListener(_checkSurface);
    _before = null;
    _opening.stop();
    image.dispose();
    ThemeReveal.isRunning.value = false;
  }

  @override
  void dispose() {
    _release();
    _opening.dispose();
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

  // Only the position, scale and rotation change. Keep the outline instead
  // of rebuilding all the trigonometric samples every display frame.
  static final _shape = () {
    final path = Path();
    const steps = _waves * 16;
    for (var step = 0; step <= steps; step++) {
      final angle = step / steps * math.pi * 2;
      final reach = 1 - _depth * (1 - math.cos(angle * _waves)) / 2;
      final point = Offset(math.cos(angle), math.sin(angle)) * reach;
      step == 0
          ? path.moveTo(point.dx, point.dy)
          : path.lineTo(point.dx, point.dy);
    }
    return path..close();
  }();

  @override
  void paint(Canvas canvas, Size size) {
    final far = Offset(
      math.max(at.dx.abs(), (size.width - at.dx).abs()),
      math.max(at.dy.abs(), (size.height - at.dy).abs()),
    ).distance;
    final along = Curves.easeInOutCubic.transform(opening.value);
    final radius = far * along / (1 - _depth) * 1.02;
    // The image is confined to the page, so the even-odd fill cuts the
    // same opening without a path boolean operation at every tick.
    final mask = Path()
      ..fillType = PathFillType.evenOdd
      ..addRect(Offset.zero & size);
    if (radius > 0) {
      mask.addPath(
        placePath(_shape, at.dx, at.dy, radius, along * .8),
        Offset.zero,
      );
    }
    canvas
      ..save()
      ..clipPath(mask)
      ..drawImageRect(
        before,
        Offset.zero & Size(before.width.toDouble(), before.height.toDouble()),
        Offset.zero & size,
        Paint()..filterQuality = FilterQuality.low,
      )
      ..restore();
  }

  @override
  bool shouldRepaint(_RevealPainter old) =>
      before != old.before || at != old.at;
}
