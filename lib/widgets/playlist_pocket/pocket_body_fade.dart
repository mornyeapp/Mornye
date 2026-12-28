import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/theme/app_motion.dart';
import 'package:mornye/theme/material_motion.dart';
import 'package:mornye/utils/raster_snapshots.dart';

/// Pockets at the top open over the header, which nothing scrolls under while
/// the page is at its start; past it the page is cut at its edge.
class PocketTopClipper extends CustomClipper<Rect> {
  PocketTopClipper(this.scroll) : super(reclip: scroll);

  final ScrollController? scroll;

  @override
  Rect getClip(Size size) {
    final positions = scroll?.positions ?? const <ScrollPosition>[];
    final free = positions.length != 1 || positions.single.pixels <= 0.5;
    return Rect.fromLTRB(-40, free ? -140 : 0, size.width + 40, size.height);
  }

  @override
  bool shouldReclip(PocketTopClipper oldClipper) =>
      !identical(oldClipper.scroll, scroll);
}

/// Lets a page give way to the next one while one of its pockets goes on
/// moving: a picture of the old page fades out under the new one.
class PocketBodyFade extends StatefulWidget {
  const PocketBodyFade({super.key, required this.child});

  final Widget child;

  @override
  State<PocketBodyFade> createState() => PocketBodyFadeState();
}

class PocketBodyFadeState extends State<PocketBodyFade>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  final _shown = GlobalKey();
  late final _fade = AnimationController(
    vsync: this,
    duration: MotionPace.duration(const Duration(milliseconds: 170)),
  );
  ui.Image? _was;
  Size _size = Size.zero;
  Rect _hole = Rect.zero;
  bool _enabled = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _enabled =
        MaterialMotionScope.allows(context, MaterialMotionTier.high) &&
        TickerMode.valuesOf(context).enabled;
    if (!_enabled) _release();
  }

  // A paused app may not draw another frame to finish the fade.
  void _release() {
    if (_was == null) return;
    WidgetsBinding.instance.removeObserver(this);
    RasterSnapshots.readiness.removeListener(_checkSurface);
    _fade.stop();
    _was!.dispose();
    _was = null;
  }

  void _discard() {
    if (_was != null) setState(_release);
  }

  void _checkSurface() {
    if (!RasterSnapshots.ready) _discard();
  }

  @override
  void didHaveMemoryPressure() => _discard();

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.hidden ||
        state == AppLifecycleState.paused ||
        state == AppLifecycleState.detached) {
      _discard();
    }
  }

  /// Call it before the page changes. [moving] is the pocket that the next
  /// page draws, on the screen, so the picture leaves it out.
  void leave(Rect? moving) {
    if (!_enabled ||
        !WidgetsBinding.instance.framesEnabled ||
        !RasterSnapshots.ready) {
      return;
    }
    final box = _shown.currentContext?.findRenderObject();
    if (box is! RenderRepaintBoundary || !box.hasSize || box.size.isEmpty) {
      return;
    }
    final ui.Image picture;
    try {
      picture = box.toImageSync(
        pixelRatio: MaterialMotionScope.deviceOf(
          context,
        ).snapshotRatio(box.size, MediaQuery.devicePixelRatioOf(context)),
      );
    } catch (_) {
      // Nothing was drawn yet, so there is nothing to fade.
      return;
    }
    final origin = box.localToGlobal(Offset.zero);
    setState(() {
      if (_was == null) {
        WidgetsBinding.instance.addObserver(this);
        RasterSnapshots.readiness.addListener(_checkSurface);
      } else {
        _was!.dispose();
      }
      _was = picture;
      _size = box.size;
      // With the covers that stand out over it.
      _hole = moving == null
          ? Rect.zero
          : Rect.fromLTRB(
              moving.left - 3,
              moving.top - moving.height * .24,
              moving.right + 3,
              moving.bottom + 3,
            ).shift(-origin);
    });
    _fade.forward(from: 0).whenCompleteOrCancel(() {
      if (mounted && identical(_was, picture)) _discard();
    });
  }

  @override
  void dispose() {
    _release();
    _fade.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Stack(
    clipBehavior: Clip.none,
    fit: StackFit.passthrough,
    children: [
      if (_was case final was?)
        Positioned(
          left: 0,
          top: 0,
          width: _size.width,
          height: _size.height,
          child: IgnorePointer(
            child: CustomPaint(painter: _Leaving(was, _hole, _fade)),
          ),
        ),
      RepaintBoundary(key: _shown, child: widget.child),
    ],
  );
}

class _Leaving extends CustomPainter {
  _Leaving(this.picture, this.hole, this.fade) : super(repaint: fade);

  final ui.Image picture;
  final Rect hole;
  final Animation<double> fade;

  @override
  void paint(Canvas canvas, Size size) {
    final all = Offset.zero & size;
    canvas
      ..save()
      ..clipPath(
        Path()
          ..fillType = PathFillType.evenOdd
          ..addRect(all)
          ..addRect(hole),
      )
      ..drawImageRect(
        picture,
        Offset.zero & Size(picture.width.toDouble(), picture.height.toDouble()),
        all,
        Paint()
          ..filterQuality = FilterQuality.low
          ..color = Color.fromRGBO(
            0,
            0,
            0,
            1 - Curves.easeOut.transform(fade.value),
          ),
      )
      ..restore();
  }

  @override
  bool shouldRepaint(_Leaving oldDelegate) =>
      !identical(oldDelegate.picture, picture) || oldDelegate.hole != hole;
}
