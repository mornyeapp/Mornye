import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/scheduler.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/screens/onboarding/onboarding_shapes.dart';
import 'package:mornye/screens/onboarding/onboarding_step.dart';

/// The last picture of the first run, above the app. Growing shapes cut it
/// away and show the app below.
class OnboardingOpening {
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

  late final entry = OverlayEntry(builder: (_) => _Opening(opening: this));

  /// Opens once the app below is built and its frames come quickly.
  void start() {
    Duration? first;
    Duration? last;
    var quick = 0;
    void wait(Duration now) {
      if (_removed) return;
      final frame = now - (last ?? now);
      quick = frame > Duration.zero && frame < _quickFrame ? quick + 1 : 0;
      last = now;
      if (quick < 3 && now - (first ??= now) < _longestWait) {
        SchedulerBinding.instance
          ..scheduleFrameCallback(wait)
          ..ensureVisualUpdate();
      } else {
        _started.value = true;
        onOpen?.call();
      }
    }

    SchedulerBinding.instance
      ..scheduleFrameCallback(wait)
      ..ensureVisualUpdate();
    // Never keep the app covered, whatever happens to the frames.
    unawaited(Future<void>.delayed(const Duration(seconds: 6), cancel));
  }

  void cancel() {
    if (_removed) return;
    _removed = true;
    onOpen?.call();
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
        duration: const Duration(milliseconds: 1050),
      )..addStatusListener((status) {
        if (status.isCompleted) widget.opening.cancel();
      });

  @override
  void initState() {
    super.initState();
    widget.opening._started.addListener(_controller.forward);
  }

  @override
  void dispose() {
    if (!widget.opening._removed) {
      widget.opening._started.removeListener(_controller.forward);
    }
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: AbsorbPointer(
      child: CustomPaint(
        size: Size.infinite,
        painter: _OpeningPainter(widget.opening, _controller),
      ),
    ),
  );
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
