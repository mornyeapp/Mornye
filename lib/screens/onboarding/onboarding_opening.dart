import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/scheduler.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/screens/onboarding/onboarding_shapes.dart';
import 'package:mornye/screens/onboarding/onboarding_step.dart';
import 'package:mornye/theme/app_motion.dart';
import 'package:mornye/utils/raster_snapshots.dart';

/// The last picture of the first run, above the app. Growing shapes cut it
/// away and show the app below.
class OnboardingOpening with WidgetsBindingObserver {
  OnboardingOpening({
    required this.picture,
    required this.from,
    required this.echo,
    this.onOpen,
  });

  final ui.Image picture;

  /// The middle of the button that was pressed.
  final Offset from;
  final (Color, Color) echo;

  /// The app below begins to show.
  final VoidCallback? onOpen;

  static const _quickFrame = Duration(milliseconds: 24);
  static const _longestWait = Duration(milliseconds: 1200);

  final _started = ValueNotifier(false);
  bool _removed = false;
  Timer? _timeout;
  int? _pending;

  late final OverlayEntry entry = _makeEntry();

  OverlayEntry _makeEntry() {
    // The surface can disappear and return between two frames, even before
    // the overlay first builds while setup is still saving.
    WidgetsBinding.instance.addObserver(this);
    RasterSnapshots.readiness.addListener(_checkSurface);
    return OverlayEntry(builder: (_) => _Opening(opening: this));
  }

  void _checkSurface() {
    if (!RasterSnapshots.ready) cancel();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Only Android reports its surface. A brief interruption that leaves
    // the app visible can keep its picture.
    if (state == AppLifecycleState.hidden ||
        state == AppLifecycleState.paused ||
        state == AppLifecycleState.detached) {
      cancel();
    }
  }

  @override
  void didHaveMemoryPressure() => cancel();

  /// Opens once the app below is built and its frames come quickly.
  void start() {
    if (_removed || _timeout != null) return;
    Duration? first;
    Duration? last;
    var quick = 0;
    void wait(Duration now) {
      _pending = null;
      if (_removed) return;
      final frame = now - (last ?? now);
      quick = frame > Duration.zero && frame < _quickFrame ? quick + 1 : 0;
      last = now;
      if (quick < 3 && now - (first ??= now) < _longestWait) {
        _pending = SchedulerBinding.instance.scheduleFrameCallback(wait);
      } else {
        _started.value = true;
        onOpen?.call();
      }
    }

    _pending = SchedulerBinding.instance.scheduleFrameCallback(wait);
    // Never keep the app covered, whatever happens to the frames.
    _timeout = Timer(const Duration(seconds: 6), cancel);
  }

  void cancel() {
    if (_removed) return;
    _removed = true;
    WidgetsBinding.instance.removeObserver(this);
    RasterSnapshots.readiness.removeListener(_checkSurface);
    _timeout?.cancel();
    if (_pending case final id?) {
      SchedulerBinding.instance.cancelFrameCallbackWithId(id);
    }
    if (!_started.value) onOpen?.call();
    entry
      ..remove()
      ..dispose();
    picture.dispose();
    _started.dispose();
  }
}

class _Opening extends StatefulWidget {
  const _Opening({required this.opening});

  final OnboardingOpening opening;

  @override
  State<_Opening> createState() => _OpeningState();
}

class _OpeningState extends State<_Opening>
    with SingleTickerProviderStateMixin {
  late final _controller =
      AnimationController(
        vsync: this,
        duration: MotionPace.duration(const Duration(milliseconds: 1050)),
      )..addStatusListener((status) {
        if (status.isCompleted) widget.opening.cancel();
      });

  @override
  void initState() {
    super.initState();
    widget.opening._started.addListener(_controller.forward);
  }

  void _cancelAfterFrame() {
    final opening = widget.opening;
    WidgetsBinding.instance.addPostFrameCallback((_) => opening.cancel());
  }

  @override
  void dispose() {
    if (!widget.opening._removed) {
      widget.opening._started.removeListener(_controller.forward);
      // The navigator went away before the opening could finish.
      _cancelAfterFrame();
    }
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!RasterSnapshots.ready ||
        MediaQuery.disableAnimationsOf(context) ||
        !TickerMode.valuesOf(context).enabled) {
      _cancelAfterFrame();
      return const SizedBox.shrink();
    }
    return ExcludeSemantics(
      child: AbsorbPointer(
        child: CustomPaint(
          size: Size.infinite,
          painter: _OpeningPainter(widget.opening, _controller),
        ),
      ),
    );
  }
}

class _OpeningPainter extends CustomPainter {
  _OpeningPainter(this.opening, this.progress) : super(repaint: progress);

  static const _around = [
    SoftShape.clover,
    SoftShape.sun,
    SoftShape.heart,
    SoftShape.flower,
    SoftShape.cookie4,
  ];

  final OnboardingOpening opening;
  final Animation<double> progress;

  Path _shapes(Size size, double f) {
    final along = math.pow(f, 1.3).toDouble();
    final reach = math.sqrt(
      size.width * size.width + size.height * size.height,
    );
    final path = Path();
    final from = opening.from;
    OnboardingStep.grow(
      path,
      SoftShape.cookie9,
      from.dx,
      from.dy,
      reach * 1.18 * along,
      f,
    );
    for (final (i, shape) in _around.indexed) {
      final angle = (i / 4 - .5) * 2.3;
      OnboardingStep.grow(
        path,
        shape,
        from.dx + math.sin(angle) * reach * .9 * along,
        from.dy - math.cos(angle) * reach * .9 * along,
        reach * .15 * math.sqrt(f),
        angle + (shape == SoftShape.heart ? 0 : f * 4),
      );
    }
    return path;
  }

  @override
  void paint(Canvas canvas, Size size) {
    final screen = Offset.zero & size;
    final f = Curves.easeInOutSine.transform(progress.value);
    void paintPicture() => canvas.drawImageRect(
      opening.picture,
      Offset.zero &
          Size(
            opening.picture.width.toDouble(),
            opening.picture.height.toDouble(),
          ),
      screen,
      Paint(),
    );
    if (f <= .001) return paintPicture();
    final lead = math.sin(f * math.pi);
    canvas.saveLayer(screen, Paint());
    paintPicture();
    canvas
      ..drawPath(
        _shapes(size, math.min(1, f + .12 * lead)),
        Paint()..color = opening.echo.$1,
      )
      ..drawPath(
        _shapes(size, math.min(1, f + .06 * lead)),
        Paint()..color = opening.echo.$2,
      )
      ..drawPath(_shapes(size, f), Paint()..blendMode = BlendMode.clear)
      ..restore();
  }

  @override
  bool shouldRepaint(_OpeningPainter oldDelegate) => true;
}
