import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';

import 'blur_snapshot.dart';
import 'motion/repaint_on_change.dart';

/// Defocus blur for one lyric line.
///
/// While [sigma] changes the blur uses a live [ImageFiltered]. Once it has
/// [settled] and [deferCapture] is false, the blurred line is rasterized once.
/// Later frames draw that image, so scrolling, fading or scaling the row
/// does not run the blur again. A new [child] widget (unless an equal
/// `contentKey` marks it unchanged), a new sigma or device
/// pixel ratio, a relayout below it, or a repaint below it that is not inside
/// a nested layer drops the image; the line then blurs live until it is
/// unchanged for a frame. A paint-only change inside a nested layer (such as
/// an [Opacity] or [FadeTransition]) does not, unless it comes with a rebuild
/// or, for [fadeTransition], an animation tick.
class LyricBlur extends StatefulWidget {
  const LyricBlur({
    super.key,
    required this.sigma,
    required this.settled,
    this.deferCapture = false,
    this.contentKey,
    required this.child,
  });

  final double sigma;
  final bool settled;

  /// Postpone new snapshots during a scrub. A line that already has a
  /// matching snapshot can keep using it while the viewport moves.
  final bool deferCapture;

  /// When provided, a rebuild whose [contentKey] equals the previous one keeps
  /// its rasterized blur snapshot instead of invalidating on widget identity.
  final Object? contentKey;
  final Widget child;

  /// The [AnimatedSwitcher] fade for content under a [LyricBlur]. The fade
  /// has its own layer, so each of its frames also reports a repaint here and
  /// the line is not snapshotted halfway through.
  static Widget fadeTransition(Widget child, Animation<double> animation) =>
      RepaintOnChange(
        key: ValueKey<Key?>(child.key),
        repaint: animation,
        child: FadeTransition(opacity: animation, child: child),
      );

  @override
  State<LyricBlur> createState() => _LyricBlurState();
}

class _LyricBlurState extends State<LyricBlur> {
  static final _zeroBlur = ui.ImageFilter.blur(sigmaX: 0, sigmaY: 0);

  // A new tween starts at the old sigma. Replacing a matching snapshot
  // with a live filter on that frame shifts the ink before the row moves.
  late bool _atRest = widget.settled;

  @override
  void didUpdateWidget(LyricBlur oldWidget) {
    super.didUpdateWidget(oldWidget);
    _atRest = widget.settled || (_atRest && oldWidget.sigma == widget.sigma);
  }

  @override
  Widget build(BuildContext context) {
    final sigma = widget.sigma;
    final live = sigma > 0 && !_atRest;
    return ImageFiltered(
      enabled: live,
      imageFilter: live
          ? ui.ImageFilter.blur(sigmaX: sigma, sigmaY: sigma)
          : _zeroBlur,
      child: _BlurSnapshot(
        sigma: _atRest ? sigma : 0,
        deferCapture: widget.deferCapture || !widget.settled,
        devicePixelRatio: MediaQuery.devicePixelRatioOf(context),
        source: widget.child,
        contentKey: widget.contentKey,
        child: widget.child,
      ),
    );
  }
}

class _BlurSnapshot extends SingleChildRenderObjectWidget {
  const _BlurSnapshot({
    required this.sigma,
    required this.deferCapture,
    required this.devicePixelRatio,
    required this.source,
    required this.contentKey,
    required super.child,
  });

  final double sigma;
  final bool deferCapture;
  final double devicePixelRatio;
  final Widget source;
  final Object? contentKey;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      RenderLyricBlurSnapshot(
        sigma,
        devicePixelRatio,
        source,
        contentKey: contentKey,
      )..deferCapture = deferCapture;

  @override
  void updateRenderObject(
    BuildContext context,
    RenderLyricBlurSnapshot renderObject,
  ) => renderObject
    ..sigma = sigma
    ..pixelRatio = devicePixelRatio
    ..deferCapture = deferCapture
    ..updateSource(source, contentKey: contentKey);
}

/// Paints its child blurred by [sigma], from a cached image once the child
/// has not changed for a frame. With a zero [sigma] it is a plain repaint
/// boundary.
class RenderLyricBlurSnapshot extends RenderBlurSnapshot<ImageFilterLayer> {
  RenderLyricBlurSnapshot(
    super.sigma,
    super.pixelRatio,
    this._source, {
    Object? contentKey,
  }) : _contentKey = contentKey;

  // Fades inside the line repaint without reaching this box, so a rebuild
  // counts as a change unless an equal contentKey says the content is the same.
  Widget _source;
  Object? _contentKey;

  void updateSource(Widget value, {Object? contentKey}) {
    final unchanged = contentKey != null && _contentKey != null
        ? contentKey == _contentKey
        : identical(value, _source) && contentKey == _contentKey;
    _source = value;
    _contentKey = contentKey;
    if (!unchanged && sigma > 0) markNeedsPaint();
  }

  // No repaint was requested since the last live paint.
  bool _unchanged = false;

  bool _deferCapture = false;
  bool get deferCapture => _deferCapture;
  set deferCapture(bool value) {
    if (value == _deferCapture) return;
    _deferCapture = value;
    _unchanged = false;
    if (!value && sigma > 0 && snapshot == null) markNeedsPaint();
  }

  bool get _canCapture => !deferCapture && canSnapshot;

  @visibleForTesting
  ui.Image? get debugSnapshot => snapshot;

  @override
  void resetCapture() => _unchanged = false;

  @override
  void paintBlur(PaintingContext context, Offset offset) {
    // A Gaussian blur fades out within three sigma of the text. Whole device
    // pixels keep the image on the same pixel grid as the live blur.
    final bounds = (offset & size).inflate(
      (sigma * 3 * pixelRatio).ceil() / pixelRatio,
    );
    final live = liveLayer;
    if (_canCapture && snapshot == null && _unchanged && live != null) {
      // The previous frame's live layer still holds the same, unchanged line.
      snapshot = live.toImageSync(bounds, pixelRatio: pixelRatio);
    }
    if (snapshot != null) return paintSnapshot(context, bounds);
    paintLive(context, offset, ImageFilterLayer.new);
    if (!_canCapture) return;
    _unchanged = true;
    SchedulerBinding.instance.addPostFrameCallback((_) {
      if (attached && _canCapture && _unchanged && snapshot == null) {
        repaintForSnapshot();
      }
    });
  }
}
