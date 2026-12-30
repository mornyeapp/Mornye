import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';

import 'blur_snapshot.dart';

/// A Gaussian blur of [child] that is drawn from a cached image once the
/// child has stopped changing.
///
/// A simple [Image] that is already decoded on its first paint can use the
/// cached blur directly. A changed child blurs live, like [ImageFiltered].
/// On the first unchanged frame after that, the blurred child is rasterized
/// once at [resolution] of the physical pixels, and from then on that image
/// is drawn: moving, scrolling, fading or scaling the blur, and frames
/// elsewhere on screen, do not run the blur again.
///
/// The image is dropped, and the child blurs live until it settles again, on
/// a new [child] widget, a new [sigma], [resolution] or device pixel ratio, a
/// new size, or a repaint below it. While the child blurs live, animations in
/// nested layers below it (such as a [FadeTransition]) also count, so a
/// fading image is not captured halfway. Once settled, a paint-only change in
/// a nested layer is not seen unless it comes with a rebuild of [child] or a
/// relayout. A [Texture] or platform view below keeps the blur live.
///
/// The image covers the widget's own bounds: the blur that spreads past its
/// edges is not drawn once settled, so use it where those edges are clipped
/// or off screen.
class SettledBlur extends SingleChildRenderObjectWidget {
  const SettledBlur({
    super.key,
    required this.sigma,
    this.resolution = 0.25,
    this.tileMode,
    required Widget super.child,
  }) : assert(resolution > 0);

  /// The blur radius in logical pixels, as for [ui.ImageFilter.blur].
  final double sigma;

  /// Image pixels per physical pixel along each axis. The default, a quarter
  /// (a sixteenth of the pixels), loses no visible detail of a wide blur.
  final double resolution;

  /// What the blur takes for the space past the child's edges, as for
  /// [ui.ImageFilter.blur]. Set once.
  final TileMode? tileMode;

  @override
  RenderSettledBlur createRenderObject(BuildContext context) =>
      RenderSettledBlur(
        sigma: sigma,
        pixelRatio: MediaQuery.devicePixelRatioOf(context) * resolution,
        source: child!,
        tileMode: tileMode,
      );

  @override
  void updateRenderObject(
    BuildContext context,
    RenderSettledBlur renderObject,
  ) => renderObject
    ..sigma = sigma
    ..pixelRatio = MediaQuery.devicePixelRatioOf(context) * resolution
    ..source = child!;
}

/// Paints its child blurred by [sigma]: live while the child changes, then
/// from one image with [pixelRatio] image pixels per logical pixel. With a
/// zero [sigma] it is a plain repaint boundary.
class RenderSettledBlur extends RenderBlurSnapshot<_LiveBlurLayer> {
  RenderSettledBlur({
    required double sigma,
    required double pixelRatio,
    required Widget source,
    super.tileMode,
  }) : _source = source,
       super(sigma, pixelRatio);

  // A rebuild can change what a nested layer below paints without reaching
  // this box, so a new child widget counts as a change.
  Widget _source;
  set source(Widget value) {
    if (identical(value, _source)) return;
    _source = value;
    markNeedsPaint();
  }

  Rect _bounds = Rect.zero;
  // The live layer's scene count at the last check; null after a change.
  int? _checkedScenes;
  bool _checkScheduled = false;
  bool _firstPaint = true;

  @visibleForTesting
  ui.Image? get debugImage => snapshot;

  @override
  void resetCapture() => _checkedScenes = null;

  @override
  void paintBlur(PaintingContext context, Offset offset) {
    final first = _firstPaint;
    _firstPaint = false;
    _bounds = offset & size;
    if (snapshot == null) {
      final layer = paintLive(context, offset, _LiveBlurLayer.new);
      if (!first || !canSnapshot || _bounds.isEmpty || !_readyImage) {
        _scheduleCheck();
        return;
      }
      // A prewarmed photo needs no full-size live blur in the first frames
      // of a push. A new image frame still invalidates this boundary.
      snapshot = layer.toImageSync(_bounds, pixelRatio: pixelRatio);
      layer.remove();
    }
    paintSnapshot(context, _bounds);
  }

  bool get _readyImage {
    if (_source is! Image || child!.needsCompositing) return false;
    final box = child;
    final photo = box is RenderSemanticsAnnotations ? box.child : box;
    return photo is RenderImage && photo.image != null && photo.opacity == null;
  }

  void _scheduleCheck() {
    if (_checkScheduled || !canSnapshot) return;
    _checkScheduled = true;
    SchedulerBinding.instance.addPostFrameCallback(_check);
  }

  /// Runs after frames that show the live blur. A frame that retained the
  /// live layer as it was at the previous check changed nothing below it, so
  /// its blur is rasterized for the later frames.
  void _check(Duration _) {
    _checkScheduled = false;
    final live = liveLayer;
    if (!attached || !canSnapshot || live == null || snapshot != null) return;
    if (!live.attached) {
      // Off screen: it paints live again, and settles, once it is back.
      markNeedsPaint();
      return;
    }
    if (live.scenes != _checkedScenes) {
      _checkedScenes = live.scenes;
      _scheduleCheck();
      return;
    }
    if (_bounds.isEmpty || !_isStill(live)) return;
    snapshot = live.toImageSync(_bounds, pixelRatio: pixelRatio);
    repaintForSnapshot();
  }

  // Textures and platform views change without a new layer tree.
  static bool _isStill(Layer layer) {
    if (layer is TextureLayer ||
        layer is PlatformViewLayer ||
        layer is PerformanceOverlayLayer) {
      return false;
    }
    if (layer is ContainerLayer) {
      for (
        var child = layer.firstChild;
        child != null;
        child = child.nextSibling
      ) {
        if (!_isStill(child)) return false;
      }
    }
    return true;
  }
}

/// The live blur. [scenes] counts the frames that added it to the scene
/// instead of retaining it, which happens when it or anything below changed.
class _LiveBlurLayer extends ImageFilterLayer {
  int scenes = 0;

  @override
  void addToScene(ui.SceneBuilder builder) {
    scenes += 1;
    super.addToScene(builder);
  }
}
