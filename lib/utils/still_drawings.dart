import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';
import 'package:mornye/utils/raster_snapshots.dart';

/// Blurs and cutouts that stay as they are, each drawn once into a small
/// image.
///
/// Impeller keeps no drawing between frames. It blurs a stroke, a ring or a
/// jagged shape in two passes over a texture of its own each time anything on
/// the page moves. A filled, convex shape is cheap and needs none of this.
abstract final class StillDrawings {
  static const _most = 40;
  static final _kept = <Object, ui.Image>{};
  static bool _listens = false;

  @visibleForTesting
  static int get length => _kept.length;

  /// What [paint] draws within [bounds] for [key], with [detail] pixels for
  /// each of its units, put into [at] at [opacity]. Equal keys mean equal
  /// drawings.
  static void draw(
    Canvas canvas,
    Object key,
    Rect bounds,
    void Function(Canvas canvas) paint, {
    required double detail,
    Rect? at,
    double opacity = 1,
  }) {
    var image = _kept.remove(key);
    if (image == null) {
      // Android may not have a surface to draw it with yet.
      if (!RasterSnapshots.ready) {
        return _live(canvas, bounds, paint, at, opacity);
      }
      if (!_listens) {
        _listens = true;
        RasterSnapshots.readiness.addListener(_surfaceChanged);
      }
      final recorder = ui.PictureRecorder();
      paint(
        Canvas(recorder)
          ..scale(detail)
          ..translate(-bounds.left, -bounds.top),
      );
      final drawn = recorder.endRecording();
      image = drawn.toImageSync(
        (bounds.width * detail).ceil(),
        (bounds.height * detail).ceil(),
      );
      drawn.dispose();
    }
    _kept[key] = image;
    canvas.drawImageRect(
      image,
      Offset.zero & bounds.size * detail,
      at ?? bounds,
      Paint()
        ..filterQuality = FilterQuality.low
        ..color = Color.fromRGBO(0, 0, 0, opacity),
    );
    if (_kept.length > _most) _drop(_kept.keys.first);
  }

  static void _live(
    Canvas canvas,
    Rect bounds,
    void Function(Canvas canvas) paint,
    Rect? at,
    double opacity,
  ) {
    canvas.save();
    if (at != null) {
      canvas
        ..translate(at.left, at.top)
        ..scale(at.width / bounds.width, at.height / bounds.height)
        ..translate(-bounds.left, -bounds.top);
    }
    if (opacity < 1) {
      canvas.saveLayer(
        bounds,
        Paint()..color = Color.fromRGBO(0, 0, 0, opacity),
      );
      paint(canvas);
      canvas.restore();
    } else {
      paint(canvas);
    }
    canvas.restore();
  }

  static void _drop(Object key) {
    final image = _kept.remove(key)!;
    // The frame on the screen may still show it.
    WidgetsBinding.instance.addPostFrameCallback((_) => image.dispose());
  }

  /// A hidden surface may lose what it drew.
  static void _surfaceChanged() {
    if (!RasterSnapshots.ready) _kept.keys.toList().forEach(_drop);
  }
}
