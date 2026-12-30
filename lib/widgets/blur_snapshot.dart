import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show defaultTargetPlatform;
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

import '../utils/raster_snapshots.dart';

/// Owns the live filter and its cached image. Covers and text decide
/// separately when the content has stopped changing enough to capture it.
abstract class RenderBlurSnapshot<T extends ImageFilterLayer>
    extends RenderProxyBox
    with WidgetsBindingObserver {
  RenderBlurSnapshot(double sigma, double pixelRatio, {this.tileMode})
    : _sigma = sigma,
      _pixelRatio = pixelRatio;

  /// What the blur takes for the space past the child's edges.
  final TileMode? tileMode;

  static final _paint = Paint()..filterQuality = FilterQuality.low;
  final _live = LayerHandle<T>();
  ui.ImageFilter? _filter;
  double _sigma;
  double _pixelRatio;

  double get sigma => _sigma;
  set sigma(double value) {
    if (value == _sigma) return;
    if (attached && (value > 0) != (_sigma > 0)) _observe(value > 0);
    _sigma = value;
    _filter = null;
    markNeedsPaint();
  }

  double get pixelRatio => _pixelRatio;
  set pixelRatio(double value) {
    if (value == _pixelRatio) return;
    _pixelRatio = value;
    markNeedsPaint();
  }

  @protected
  ui.Image? snapshot;

  @protected
  T? get liveLayer => _live.layer;

  @protected
  bool get canSnapshot {
    final state = WidgetsBinding.instance.lifecycleState;
    // A Linux window can stay visible behind another window. Throwing away
    // the image on focus loss makes each redraw filter the full layer again.
    return RasterSnapshots.ready &&
        (state == null ||
            state == AppLifecycleState.resumed ||
            (state == AppLifecycleState.inactive &&
                defaultTargetPlatform == TargetPlatform.linux));
  }

  @protected
  T paintLive(PaintingContext context, Offset offset, T Function() create) {
    final layer = _live.layer ??= create();
    layer.imageFilter = _filter ??= ui.ImageFilter.blur(
      sigmaX: sigma,
      sigmaY: sigma,
      tileMode: tileMode,
    );
    context.pushLayer(layer, super.paint, offset);
    return layer;
  }

  @protected
  void paintSnapshot(PaintingContext context, Rect bounds) {
    _live.layer = null;
    context.canvas.drawImageRect(
      snapshot!,
      Offset.zero & bounds.size * pixelRatio,
      bounds,
      _paint,
    );
  }

  /// Only the scheduled switch from a live layer to a snapshot can reuse
  /// the previous paint. Any other repaint invalidates the image.
  @protected
  void repaintForSnapshot() => super.markNeedsPaint();

  @override
  bool get isRepaintBoundary => true;

  @override
  void markNeedsPaint() {
    _discard();
    super.markNeedsPaint();
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    if (sigma <= 0 || child == null) {
      _live.layer = null;
      super.paint(context, offset);
    } else {
      paintBlur(context, offset);
    }
  }

  @protected
  void paintBlur(PaintingContext context, Offset offset);

  @protected
  void resetCapture();

  void _discard() {
    resetCapture();
    snapshot?.dispose();
    snapshot = null;
  }

  void _snapshotsChanged() {
    if (RasterSnapshots.ready) markNeedsPaint();
  }

  void _observe(bool active) {
    if (active) {
      WidgetsBinding.instance.addObserver(this);
      RasterSnapshots.readiness.addListener(_snapshotsChanged);
    } else {
      WidgetsBinding.instance.removeObserver(this);
      RasterSnapshots.readiness.removeListener(_snapshotsChanged);
    }
  }

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    if (sigma > 0) _observe(true);
    markNeedsPaint();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (snapshot != null && canSnapshot) return;
    // A hidden surface may lose its GPU context.
    _live.layer = null;
    markNeedsPaint();
  }

  @override
  void detach() {
    if (sigma > 0) _observe(false);
    _live.layer = null;
    _discard();
    super.detach();
  }

  @override
  void dispose() {
    _live.layer = null;
    _discard();
    super.dispose();
  }
}
