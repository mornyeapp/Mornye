import 'dart:ui' as ui;

import 'package:flutter/rendering.dart' show PaintingContextCallback;
import 'package:flutter/widgets.dart';
import 'package:mornye/utils/raster_snapshots.dart';
import 'package:mornye/widgets/motion_header_banner.dart';

/// Holds a picture only for the duration of a transition. The live child
/// takes over if Android removes the surface or a video starts playing.
class TransitionSnapshotController extends SnapshotController
    with WidgetsBindingObserver {
  TransitionSnapshotController({this.watchVideo = true});

  /// An isolated settings sample has no video, even if a banner is playing
  /// on the page behind it.
  final bool watchVideo;
  bool _active = false;
  bool _released = false;

  set active(bool value) {
    if (_active == value) return;
    _active = value;
    if (value) {
      WidgetsBinding.instance.addObserver(this);
      RasterSnapshots.readiness.addListener(_sync);
      if (watchVideo) MotionHeaderBanner.activeVideoCount.addListener(_sync);
    } else {
      WidgetsBinding.instance.removeObserver(this);
      RasterSnapshots.readiness.removeListener(_sync);
      if (watchVideo) {
        MotionHeaderBanner.activeVideoCount.removeListener(_sync);
      }
      _released = false;
    }
    _sync();
  }

  void _sync() {
    allowSnapshotting =
        _active &&
        !_released &&
        RasterSnapshots.ready &&
        !(watchVideo && MotionHeaderBanner.hasActiveVideo);
  }

  /// Keep painting live until this transition ends, even if the surface
  /// becomes available again before then.
  void release() {
    if (!_active) return;
    _released = true;
    _sync();
  }

  @override
  void didHaveMemoryPressure() => release();

  @override
  void dispose() {
    active = false;
    super.dispose();
  }
}

/// A tab fading out or a page under the player stays at its native size.
/// Sampling lower resolutions adds work without improving its image.
class NativeSnapshotPainter extends SnapshotPainter {
  final _paint = Paint()..filterQuality = FilterQuality.none;

  /// How the picture is sampled where its page also changes size.
  set filterQuality(FilterQuality value) {
    if (_paint.filterQuality == value) return;
    _paint.filterQuality = value;
    notifyListeners();
  }

  @override
  void paint(
    PaintingContext context,
    Offset offset,
    Size size,
    PaintingContextCallback painter,
  ) => painter(context, offset);

  @override
  void paintSnapshot(
    PaintingContext context,
    Offset offset,
    Size size,
    ui.Image image,
    Size sourceSize,
    double pixelRatio,
  ) {
    context.canvas.drawImageRect(
      image,
      Offset.zero & sourceSize,
      offset & size,
      _paint,
    );
  }

  @override
  bool shouldRepaint(NativeSnapshotPainter old) => false;
}

/// [child] as one picture while it is [moving], so a frame does not draw
/// everything on it again.
class MovesAsPicture extends StatefulWidget {
  const MovesAsPicture({super.key, required this.moving, required this.child});

  final bool moving;
  final Widget child;

  @override
  State<MovesAsPicture> createState() => _MovesAsPictureState();
}

class _MovesAsPictureState extends State<MovesAsPicture> {
  final _picture = TransitionSnapshotController();
  // It stops between two pixels on the way.
  final _painter = NativeSnapshotPainter()..filterQuality = FilterQuality.low;

  @override
  void dispose() {
    _picture.dispose();
    _painter.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => SnapshotWidget(
    controller: _picture..active = widget.moving,
    painter: _painter,
    mode: SnapshotMode.permissive,
    autoresize: true,
    child: widget.child,
  );
}
