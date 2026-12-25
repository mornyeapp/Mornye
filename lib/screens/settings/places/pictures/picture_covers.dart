import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';
import 'package:mornye/screens/listening_rewind/rewind_covers.dart';

/// The covers the pictures show, each as a paint that fills a box from -100
/// to 100, so any outline drawn in that box holds the cover.
class PictureCovers {
  PictureCovers(this._changed) {
    _covers.addListener(_changed);
  }

  static const _most = 48;

  final VoidCallback _changed;
  RewindCovers _covers = RewindCovers();
  final _paints = <String, ({ui.Image image, Paint paint})>{};
  final _asked = <String>{};
  ({String uri, int side, ui.Image image, Paint paint})? _coarse;

  /// Starts afresh once many other covers were shown before [wanted].
  void keep(Iterable<String> wanted) {
    if (_asked.length + wanted.length <= _most) return;
    if (_asked.containsAll(wanted)) return;
    _forget();
    _covers
      ..removeListener(_changed)
      ..dispose();
    _covers = RewindCovers()..addListener(_changed);
  }

  CoverHue? hueOf(String? uri) => _covers.hueOf(uri);

  /// [uri]'s cover, or null while it loads and without one.
  Paint? paintOf(String? uri) {
    if (uri == null) return null;
    _asked.add(uri);
    final image = _covers.of(uri);
    if (image == null) return null;
    final known = _paints[uri];
    if (known != null && identical(known.image, image)) return known.paint;
    known?.paint.shader?.dispose();
    final paint = _fill(image, FilterQuality.medium);
    _paints[uri] = (image: image, paint: paint);
    return paint;
  }

  /// [uri]'s cover in no more than [side] by [side] squares.
  Paint? coarse(String? uri, int side) {
    if (uri == null) return null;
    final known = _coarse;
    if (known != null && known.uri == uri && known.side == side) {
      return known.paint;
    }
    final full = paintOf(uri);
    if (full == null) return null;
    final recorder = ui.PictureRecorder();
    Canvas(recorder)
      ..scale(side / 200)
      ..translate(100, 100)
      ..drawRect(const Rect.fromLTRB(-100, -100, 100, 100), full);
    final drawn = recorder.endRecording();
    final image = drawn.toImageSync(side, side);
    drawn.dispose();
    _dropCoarse();
    final paint = _fill(image, FilterQuality.none);
    _coarse = (uri: uri, side: side, image: image, paint: paint);
    return paint;
  }

  static Paint _fill(ui.Image image, FilterQuality quality) {
    final scale = 200 / math.min(image.width, image.height);
    return Paint()
      ..shader = ui.ImageShader(
        image,
        TileMode.clamp,
        TileMode.clamp,
        Float64List.fromList([
          scale, 0, 0, 0, //
          0, scale, 0, 0, //
          0, 0, 1, 0, //
          -image.width * scale / 2, -image.height * scale / 2, 0, 1,
        ]),
        filterQuality: quality,
      );
  }

  void _dropCoarse() {
    _coarse?.paint.shader?.dispose();
    _coarse?.image.dispose();
    _coarse = null;
  }

  void _forget() {
    for (final kept in _paints.values) {
      kept.paint.shader?.dispose();
    }
    _paints.clear();
    _asked.clear();
    _dropCoarse();
  }

  void dispose() {
    _forget();
    _covers
      ..removeListener(_changed)
      ..dispose();
  }
}
