import 'dart:math' as math;

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:mornye/theme/app_motion.dart';
import 'package:mornye/theme/material_motion.dart';

/// A part of a page that may come after the page itself, as a picture that
/// is still looked up. A [child] there on the first build shows at once; one
/// that comes later opens in its own place, and one that goes closes it.
class LatePart extends StatelessWidget {
  const LatePart({super.key, required this.child});

  final Widget? child;

  @override
  Widget build(BuildContext context) => _Arrival(
    part: child,
    none: const SizedBox.shrink(),
    builder: (shown, part) => _GrownBox(
      shown: shown,
      child: FadeTransition(opacity: shown, child: part),
    ),
  );
}

/// [LatePart] for a sliver, whose room moves what follows it.
class LateSliver extends StatelessWidget {
  const LateSliver({super.key, required this.sliver});

  final Widget? sliver;

  @override
  Widget build(BuildContext context) => _Arrival(
    part: sliver,
    none: const SliverToBoxAdapter(),
    builder: (shown, part) => _GrownSliver(
      shown: shown,
      child: SliverFadeTransition(opacity: shown, sliver: part),
    ),
  );
}

class _Arrival extends StatefulWidget {
  const _Arrival({
    required this.part,
    required this.none,
    required this.builder,
  });

  final Widget? part;
  final Widget none;
  final Widget Function(Animation<double> shown, Widget part) builder;

  @override
  State<_Arrival> createState() => _ArrivalState();
}

class _ArrivalState extends State<_Arrival>
    with SingleTickerProviderStateMixin {
  static const _fallback = AppMotionSpec(
    Duration(milliseconds: 200),
    Curves.easeOut,
  );

  late final AnimationController _controller;
  Widget? _part;

  @override
  void initState() {
    super.initState();
    _part = widget.part;
    _controller = AnimationController(vsync: this, value: _part == null ? 0 : 1)
      ..addStatusListener(_settled);
  }

  void _settled(AnimationStatus status) {
    if (status.isDismissed && widget.part == null) {
      setState(() => _part = null);
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MaterialMotionScope.reduced(context) && _controller.isAnimating) {
      _controller.value = widget.part == null ? 0 : 1;
    }
  }

  @override
  void didUpdateWidget(_Arrival oldWidget) {
    super.didUpdateWidget(oldWidget);
    final part = widget.part;
    if (part != null) _part = part;
    if ((part == null) == (oldWidget.part == null)) return;
    if (MaterialMotionScope.reduced(context)) {
      _controller.value = part == null ? 0 : 1;
      if (part == null) _part = null;
      return;
    }
    final motion = AppMotion.effects(context, _fallback);
    // animateTo(0) completes as a forward run. Closing must dismiss so
    // _settled releases the subtree, including any listeners and tickers.
    if (part == null) {
      _controller.animateBack(
        0,
        duration: motion.duration,
        curve: motion.curve,
      );
    } else {
      _controller.animateTo(1, duration: motion.duration, curve: motion.curve);
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final part = _part;
    return part == null ? widget.none : widget.builder(_controller, part);
  }
}

class _GrownBox extends SingleChildRenderObjectWidget {
  const _GrownBox({required this.shown, required super.child});

  final Animation<double> shown;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderGrownBox(shown, Directionality.of(context));

  @override
  void updateRenderObject(BuildContext context, _RenderGrownBox renderObject) {
    renderObject.textDirection = Directionality.of(context);
  }
}

/// Lays its child out in full and takes the grown share of its size.
class _RenderGrownBox extends RenderProxyBox {
  _RenderGrownBox(this._shown, this._textDirection);

  final Animation<double> _shown;

  TextDirection _textDirection;
  set textDirection(TextDirection value) {
    if (value == _textDirection) return;
    _textDirection = value;
    markNeedsPaint();
  }

  final _clip = LayerHandle<ClipRectLayer>();

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _shown.addListener(markNeedsLayout);
  }

  @override
  void detach() {
    _shown.removeListener(markNeedsLayout);
    super.detach();
  }

  @override
  void dispose() {
    _clip.layer = null;
    super.dispose();
  }

  @override
  void performLayout() {
    child!.layout(constraints, parentUsesSize: true);
    size = constraints.constrain(child!.size * _shown.value);
  }

  @override
  Size computeDryLayout(BoxConstraints constraints) =>
      constraints.constrain(child!.getDryLayout(constraints) * _shown.value);

  Offset get _start => _textDirection == TextDirection.ltr
      ? Offset.zero
      : Offset(size.width - child!.size.width, 0);

  @override
  void applyPaintTransform(RenderBox child, Matrix4 transform) =>
      transform.translateByDouble(_start.dx, _start.dy, 0, 1);

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) =>
      result.addWithPaintOffset(
        offset: _start,
        position: position,
        hitTest: (result, position) =>
            child!.hitTest(result, position: position),
      );

  @override
  void paint(PaintingContext context, Offset offset) {
    if (_shown.value >= 1) {
      _clip.layer = null;
      return super.paint(context, offset + _start);
    }
    _clip.layer = context.pushClipRect(
      needsCompositing,
      offset,
      Offset.zero & size,
      (context, offset) => context.paintChild(child!, offset + _start),
      oldLayer: _clip.layer,
    );
  }
}

class _GrownSliver extends SingleChildRenderObjectWidget {
  const _GrownSliver({required this.shown, required super.child});

  final Animation<double> shown;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderGrownSliver(shown);
}

class _RenderGrownSliver extends RenderProxySliver {
  _RenderGrownSliver(this._shown);

  final Animation<double> _shown;
  final _clip = LayerHandle<ClipRectLayer>();

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _shown.addListener(markNeedsLayout);
  }

  @override
  void detach() {
    _shown.removeListener(markNeedsLayout);
    super.detach();
  }

  @override
  void dispose() {
    _clip.layer = null;
    super.dispose();
  }

  @override
  void performLayout() {
    super.performLayout();
    final full = geometry!;
    final shown = _shown.value;
    if (shown >= 1 || full.scrollOffsetCorrection != null) return;
    final extent = full.scrollExtent * shown;
    final left = math.max(0.0, extent - constraints.scrollOffset);
    final painted = math.min(left, full.paintExtent);
    geometry = SliverGeometry(
      scrollExtent: extent,
      paintExtent: painted,
      maxPaintExtent: math.max(painted, full.maxPaintExtent * shown),
      cacheExtent: math.min(
        full.cacheExtent,
        calculateCacheOffset(constraints, from: 0, to: extent),
      ),
      hasVisualOverflow: true,
    );
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    if (_shown.value >= 1) {
      _clip.layer = null;
      return super.paint(context, offset);
    }
    if (geometry!.paintExtent <= 0) return;
    _clip.layer = context.pushClipRect(
      needsCompositing,
      offset,
      Offset.zero & getAbsoluteSize(),
      super.paint,
      oldLayer: _clip.layer,
    );
  }
}
