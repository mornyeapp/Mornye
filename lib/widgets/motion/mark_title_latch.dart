import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/physics.dart';
import 'package:flutter/rendering.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/theme/app_motion.dart';
import 'package:mornye/theme/material_motion.dart';
import 'package:mornye/widgets/motion/brand_mark.dart';

/// One progress value between the app's mark (0) and a page's word (1)
/// that follows [latched]: a soft, nearly critically damped spring each
/// way, continuing from where it stands. Reduced motion swaps at once.
///
/// [builder] places what follows it: a [MarkTitle] for the mark and the
/// word, and anything that changes with them. Nothing ticks at rest.
class MarkTitleLatch extends StatefulWidget {
  const MarkTitleLatch({
    super.key,
    required this.latched,
    required this.builder,
  });

  /// Whether the word shows instead of the mark.
  final bool latched;

  final Widget Function(BuildContext context, Animation<double> progress)
  builder;

  @override
  State<MarkTitleLatch> createState() => _MarkTitleLatchState();
}

class _MarkTitleLatchState extends State<MarkTitleLatch>
    with SingleTickerProviderStateMixin {
  // Slightly under critical damping: soft, and the fades barely pass 1.
  static final _spring = SpringDescription.withDampingRatio(
    mass: 1,
    stiffness: 360,
    ratio: 0.9,
  );

  late final AnimationController _progress = AnimationController.unbounded(
    vsync: this,
    value: widget.latched ? 1 : 0,
  );

  // Heard rather than depended on: a change of tab must not build the
  // header again.
  ValueListenable<TickerModeData>? _tickers;

  bool get _moves =>
      MaterialMotionScope.allows(context, MaterialMotionTier.mid) &&
      _tickers!.value.enabled;

  void _hearTickers() {
    final tickers = TickerMode.getValuesNotifier(context);
    if (identical(tickers, _tickers)) return;
    _tickers?.removeListener(_onTickers);
    _tickers = tickers..addListener(_onTickers);
  }

  void _onTickers() {
    if (!_tickers!.value.enabled) _finish();
  }

  void _finish() {
    if (_progress.isAnimating) _progress.value = widget.latched ? 1 : 0;
  }

  @override
  void activate() {
    super.activate();
    // Another place in the tree can have another notifier.
    _hearTickers();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _hearTickers();
    if (!_moves) _finish();
  }

  @override
  void didUpdateWidget(MarkTitleLatch oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.latched == oldWidget.latched) return;
    final target = widget.latched ? 1.0 : 0.0;
    if (!_moves) {
      _progress.value = target;
      return;
    }
    _progress.animateWith(
      _SettleAt(
        SpringSimulation(
          MotionPace.spring(_spring),
          _progress.value,
          target,
          _progress.velocity,
          tolerance: const Tolerance(distance: 0.004, velocity: 0.05),
        ),
        target,
      ),
    );
  }

  @override
  void dispose() {
    _tickers?.removeListener(_onTickers);
    _progress.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.builder(context, _progress);
}

/// [spring], ending exactly at [target], so the rest paints without layers.
class _SettleAt extends Simulation {
  _SettleAt(this._spring, this.target);

  final SpringSimulation _spring;
  final double target;

  @override
  double x(double time) => isDone(time) ? target : _spring.x(time);

  @override
  double dx(double time) => isDone(time) ? 0 : _spring.dx(time);

  @override
  bool isDone(double time) => _spring.isDone(time);
}

/// The app's mark, or the word in [child] (a one-line `Text`), by
/// [progress]: the mark fades, shrinks toward its start and blurs while
/// the word comes into focus in the same place. Paint only.
class MarkTitle extends SingleChildRenderObjectWidget {
  const MarkTitle({
    super.key,
    required this.progress,
    this.mark = true,
    required Text super.child,
  });

  final Animation<double> progress;

  /// Whether the mark stands before the word; without it the word alone
  /// comes into focus, on the same timing.
  final bool mark;

  @override
  RenderMarkTitle createRenderObject(BuildContext context) => RenderMarkTitle(
    progress,
    mark: mark,
    soften: MaterialMotionScope.allows(context, MaterialMotionTier.high),
  );

  @override
  void updateRenderObject(BuildContext context, RenderMarkTitle renderObject) {
    renderObject
      ..progress = progress
      ..soften = MaterialMotionScope.allows(context, MaterialMotionTier.high)
      ..mark = mark;
  }
}

class RenderMarkTitle extends RenderProxyBox {
  RenderMarkTitle(this._progress, {bool mark = true, bool soften = true})
    : _mark = mark,
      _soften = soften;

  bool _soften;
  set soften(bool value) {
    if (value == _soften) return;
    _soften = value;
    markNeedsPaint();
  }

  bool _mark;
  set mark(bool value) {
    if (value == _mark) return;
    _mark = value;
    markNeedsPaint();
  }

  /// The resting mark's height over the word's font size.
  static const markScale = 1.6;

  /// The blur at its strongest, over the word's font size.
  static const blurScale = 0.1;

  /// How small the mark gets as it leaves.
  static const leavingScale = 0.75;

  Animation<double> _progress;
  set progress(Animation<double> value) {
    if (identical(value, _progress)) return;
    if (attached) {
      _progress.removeListener(markNeedsPaint);
      value.addListener(markNeedsPaint);
    }
    _progress = value;
    markNeedsPaint();
  }

  /// Whether the word is painted through an opacity layer, mid-way.
  bool get blending => _opacity.layer != null;

  /// Where the mark stands and its colour, while it shows and nothing moves.
  ({Rect rect, Color color})? get restingMark {
    final child = this.child;
    if (!_mark || _progress.value > 0 || child is! RenderParagraph) return null;
    final style = child.text.style;
    final color = style?.color;
    if (color == null) return null;
    final height = child.textScaler.scale(style?.fontSize ?? 14) * markScale;
    final width = height * BrandMark.aspectRatio;
    final left = child.textDirection == TextDirection.rtl
        ? size.width - width
        : 0.0;
    return (
      rect: Rect.fromLTWH(left, (size.height - height) / 2, width, height),
      color: color,
    );
  }

  // Each fades over the middle of the turn and is whole or gone before the
  // spring's tail; the two overlap, so no frame is faint, and the turn back
  // mirrors the turn.
  static const _fadeStart = 0.1;
  static const _fadeLength = 0.55;

  final _opacity = LayerHandle<OpacityLayer>();
  final _blur = LayerHandle<ImageFilterLayer>();

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _progress.addListener(markNeedsPaint);
  }

  @override
  void detach() {
    _progress.removeListener(markNeedsPaint);
    super.detach();
  }

  @override
  void dispose() {
    _opacity.layer = null;
    _blur.layer = null;
    super.dispose();
  }

  // The word fades and blurs on layers of its own.
  @override
  bool get alwaysNeedsCompositing => child != null;

  @override
  void paint(PaintingContext context, Offset offset) {
    final child = this.child;
    if (child == null) return;
    final t = _progress.value.clamp(0.0, 1.0);
    final style = child is RenderParagraph ? child.text.style : null;
    final color = style?.color;
    if (child is! RenderParagraph || color == null || t >= 1) {
      _opacity.layer = null;
      _blur.layer = null;
      context.paintChild(child, offset);
      return;
    }
    final fontSize = child.textScaler.scale(style?.fontSize ?? 14);
    final sigma = _soften ? fontSize * blurScale : 0.0;
    final titleAlpha = ((t - _fadeStart) / _fadeLength).clamp(0.0, 1.0);
    final markAlpha = ((1 - _fadeStart - t) / _fadeLength).clamp(0.0, 1.0);

    // The mark: fades, shrinks toward its start, blurs, centred on the
    // word's line.
    final height = fontSize * markScale;
    final width = height * BrandMark.aspectRatio;
    final middle = size.height / 2;
    final rtl = child.textDirection == TextDirection.rtl;
    final startX = rtl ? size.width : 0.0;
    final scale = 1 - (1 - leavingScale) * t;
    final markLeft = rtl ? startX - width * scale : startX;
    final markTop = middle - height * scale / 2;
    if (_mark && markAlpha > 0) {
      BrandMark.paint(
        context.canvas,
        offset + Offset(markLeft, markTop),
        height * scale,
        color.withValues(alpha: color.a * markAlpha),
        blurSigma: sigma * 1.5 * t,
      );
    }

    // The word comes into focus in the same place.
    if (titleAlpha <= 0) {
      _opacity.layer = null;
      _blur.layer = null;
      return;
    }
    final blur = sigma * (1 - t) * (1 - t);
    if (titleAlpha == 1 && blur <= .05) {
      _opacity.layer = null;
      _blur.layer = null;
      context.paintChild(child, offset);
      return;
    }
    _opacity.layer = context.pushOpacity(offset, (titleAlpha * 255).round(), (
      context,
      offset,
    ) {
      // Sharp soon after the words are whole, not over the spring's tail.
      if (blur <= 0.05) {
        _blur.layer = null;
        context.paintChild(child, offset);
        return;
      }
      final layer = _blur.layer ??= ImageFilterLayer();
      layer.imageFilter = ui.ImageFilter.blur(
        sigmaX: blur,
        sigmaY: blur,
        tileMode: TileMode.decal,
      );
      context.pushLayer(
        layer,
        (context, offset) => context.paintChild(child, offset),
        offset,
      );
    }, oldLayer: _opacity.layer);
  }
}
