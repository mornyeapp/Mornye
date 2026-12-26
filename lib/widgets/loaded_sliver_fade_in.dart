import 'dart:async';

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:mornye/theme/app_motion.dart';
import 'package:mornye/theme/material_motion.dart';
import 'package:mornye/widgets/settings_group.dart'
    show materialRefreshedLayout;

/// Retain two full layouts only while the dissolve can be seen.
bool loadedFadeEnabled(BuildContext context) =>
    TickerMode.valuesOf(context).enabled &&
    !MediaQuery.disableAnimationsOf(context) &&
    (!materialRefreshedLayout(context) ||
        MaterialMotionScope.of(context).atLeast(MaterialMotionTier.mid));

/// Use the first visible frame when content arrives, keeping the original
/// 16 ms lead on slower displays.
Duration loadedFadeFirstFrame(BuildContext context) {
  const limit = Duration(milliseconds: 16);
  final frame = SteadyStartTicks.frameFor(context);
  return frame < limit ? frame : limit;
}

/// A page's loading, failed, empty or loaded [slivers], which a Material
/// page fades in as one when [loading] ends, as the pages around it do;
/// elsewhere [slivers] as they are. [key] keeps the fade's place.
/// [delayLoading] holds back a loading mark that a fast load would flash.
List<Widget> fadeLoadedState(
  BuildContext context,
  List<Widget> slivers, {
  required bool loading,
  required Key key,
  bool delayLoading = false,
}) => materialRefreshedLayout(context)
    ? [
        LoadedSliverFadeIn(
          key: key,
          loading: loading,
          loadingDelay: delayLoading ? loadingMarkDelay : Duration.zero,
          sliver: SliverMainAxisGroup(slivers: slivers),
        ),
      ]
    : slivers;

/// How long a page waits before it shows a loading mark, so a
/// load faster than this never shows one.
const loadingMarkDelay = Duration(milliseconds: 150);

/// Fades loaded content in once, when it replaces its skeleton.
///
/// Keep one instance, under a stable key, where the skeleton and the loaded
/// sliver take turns: while [loading] it shows [sliver] (the skeleton) as it
/// is, and the build that turns [loading] off fades the loaded [sliver] in,
/// on the effects spring of the app's style.
/// Content already there on the first build, later rebuilds and scrolling
/// never fade, and nothing staggers. Reduced motion and a false [enabled]
/// cut. Hit testing does not wait for the fade. In the Material style the
/// skeleton stays painted under the content until the fade ends.
///
/// With a [stage], every change of it dissolves the old sliver into the new
/// one in the Material style, on the way back to a skeleton too.
class LoadedSliverFadeIn extends StatefulWidget {
  const LoadedSliverFadeIn({
    super.key,
    required this.loading,
    required this.sliver,
    this.enabled = true,
    this.loadingDelay = Duration.zero,
    this.form,
    this.stage,
  });

  final bool loading;
  final Widget sliver;
  final bool enabled;

  /// How the loaded content is laid out, such as rows or a grid. Another
  /// form fades in as content that just loaded does.
  final Object? form;

  /// How long the skeleton stays unpainted before it fades in. Content that
  /// comes sooner fades in over nothing.
  final Duration loadingDelay;

  /// Names what [sliver] shows. Only for the last content of a page: a
  /// longer sliver leaving is painted past the end of the new one.
  final Object? stage;

  static const _fallback = AppMotionSpec(
    Duration(milliseconds: 150),
    Curves.easeOut,
  );

  @override
  State<LoadedSliverFadeIn> createState() => _LoadedSliverFadeInState();
}

class _LoadedSliverFadeInState extends State<LoadedSliverFadeIn>
    with SingleTickerProviderStateMixin {
  // The first real rows can be expensive to lay out. Give them the same
  // protection from a late first frame as the page they are arriving on.
  late final _controller = AnimationController(
    vsync: SteadyStartTicks(this),
    value: 1,
  )..addStatusListener(_settled);
  late Animation<double> _opacity = _controller;

  /// A Material skeleton, kept under the content while it fades in.
  Widget? _skeleton;
  late Animation<double> _skeletonOpacity = _controller;
  static const _skeletonKey = ValueKey('skeleton');
  static const _contentKey = ValueKey('content');

  /// Counts the stages shown, as a key for each one's sliver.
  int _stages = 0;

  /// Counts down to showing a held back skeleton; null once it shows.
  Timer? _reveal;
  bool _checked = false;

  void _settled(AnimationStatus status) {
    if (status.isCompleted && _skeleton != null && mounted) {
      setState(() => _skeleton = null);
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final animate = loadedFadeEnabled(context);
    if (!_checked) {
      _checked = true;
      if (widget.loading) _holdSkeleton();
    } else if (!animate && _controller.isAnimating) {
      _controller.value = 1;
    }
  }

  void _holdSkeleton() {
    if (widget.loadingDelay == Duration.zero || !widget.enabled) return;
    _controller.value = 0;
    _reveal = Timer(widget.loadingDelay, () {
      _reveal = null;
      if (!mounted) return;
      if (!loadedFadeEnabled(context)) {
        _controller.value = 1;
        setState(() {});
        return;
      }
      final motion = AppMotion.effects(context, LoadedSliverFadeIn._fallback);
      _controller.duration = motion.duration;
      setState(
        () => _opacity = _controller.drive(CurveTween(curve: motion.curve)),
      );
      _controller.forward(from: 0);
    });
  }

  @override
  void didUpdateWidget(LoadedSliverFadeIn oldWidget) {
    super.didUpdateWidget(oldWidget);
    final disabled = oldWidget.enabled && !widget.enabled;
    final reformed = !widget.loading && oldWidget.form != widget.form;
    final staged = oldWidget.stage != widget.stage;
    if (oldWidget.loading == widget.loading &&
        !disabled &&
        !reformed &&
        !staged) {
      return;
    }
    _skeleton = null;
    // The result may arrive while the mark itself is still fading in.
    // Let it leave from its visible opacity, including zero.
    final visible = _opacity.value;
    _reveal?.cancel();
    _reveal = null;
    if (staged) _stages++;
    final dissolves =
        staged &&
        oldWidget.stage != null &&
        widget.stage != null &&
        materialRefreshedLayout(context);
    if ((widget.loading && !dissolves) ||
        !widget.enabled ||
        !loadedFadeEnabled(context)) {
      _controller.value = 1;
      if (widget.loading) _holdSkeleton();
      return;
    }
    final motion = AppMotion.effects(context, LoadedSliverFadeIn._fallback);
    _controller.duration = motion.duration;
    _opacity = _controller.drive(CurveTween(curve: motion.curve));
    if ((oldWidget.loading || staged) &&
        materialRefreshedLayout(context) &&
        visible > 0) {
      // The rows fade in over their skeleton, which leaves as 1 - c * c, so
      // the run fills both draw dim by at most 15% instead of blinking out.
      _skeleton = _loadingSliver(oldWidget, leaving: true);
      _skeletonOpacity = _opacity.drive(_Leaving(visible));
    }
    // Without an underlay, starting at zero would draw an empty frame.
    _controller.forward(
      from:
          loadedFadeFirstFrame(context).inMicroseconds /
          motion.duration.inMicroseconds,
    );
  }

  @override
  void dispose() {
    _reveal?.cancel();
    _controller.dispose();
    super.dispose();
  }

  // Keep the indicator's layout and state, but stop its clock while it
  // is transparent or covered by the incoming content.
  Widget _loadingSliver(LoadedSliverFadeIn page, {bool leaving = false}) =>
      TickerMode(enabled: !leaving && _reveal == null, child: page.sliver);

  @override
  Widget build(BuildContext context) {
    if (!materialRefreshedLayout(context)) {
      return SliverFadeTransition(opacity: _opacity, sliver: widget.sliver);
    }
    // Keyed, so the skeleton keeps its shimmer when it moves under the
    // content and the content keeps its state when the skeleton leaves.
    final skeleton = _skeleton;
    final staged = widget.stage != null;
    return _SliverUnderlay(
      clips: !staged,
      children: [
        if (skeleton != null)
          SliverFadeTransition(
            key: staged ? ValueKey(_stages - 1) : _skeletonKey,
            opacity: _skeletonOpacity,
            sliver: skeleton,
          ),
        SliverFadeTransition(
          key: staged
              ? ValueKey(_stages)
              : (widget.loading ? _skeletonKey : _contentKey),
          opacity: _opacity,
          sliver: staged || widget.loading
              ? _loadingSliver(widget)
              : widget.sliver,
        ),
      ],
    );
  }
}

class _Leaving extends Animatable<double> {
  _Leaving(this.start);

  final double start;

  @override
  double transform(double t) => start * (1 - t * t);
}

/// Lays out its last sliver child and takes its size, scrolling and hits
/// from it alone. A first child, when there are two, is painted beneath it
/// with the same constraints; [clips] cuts it to what the last one paints.
class _SliverUnderlay extends MultiChildRenderObjectWidget {
  const _SliverUnderlay({required this.clips, required super.children});

  final bool clips;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderSliverUnderlay(clips);

  @override
  void updateRenderObject(
    BuildContext context,
    _RenderSliverUnderlay renderObject,
  ) => renderObject.clips = clips;
}

class _RenderSliverUnderlay extends RenderSliver
    with
        ContainerRenderObjectMixin<
          RenderSliver,
          SliverPhysicalContainerParentData
        > {
  _RenderSliverUnderlay(this._clips);

  bool _clips;
  set clips(bool value) {
    if (value == _clips) return;
    _clips = value;
    markNeedsPaint();
  }

  final _clip = LayerHandle<ClipRectLayer>();

  RenderSliver? get _under => childCount > 1 ? firstChild : null;

  @override
  void setupParentData(RenderObject child) {
    if (child.parentData is! SliverPhysicalContainerParentData) {
      child.parentData = SliverPhysicalContainerParentData();
    }
  }

  @override
  void performLayout() {
    final over = lastChild;
    if (over == null) {
      geometry = SliverGeometry.zero;
      return;
    }
    over.layout(constraints, parentUsesSize: true);
    geometry = over.geometry;
    if (geometry!.scrollOffsetCorrection != null) return;
    _under?.layout(constraints, parentUsesSize: true);
  }

  bool get _paintsUnder {
    final under = _under;
    return under != null &&
        (under.geometry?.visible ?? false) &&
        applyGrowthDirectionToAxisDirection(
              constraints.axisDirection,
              constraints.growthDirection,
            ) ==
            AxisDirection.down;
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    final over = lastChild;
    if (over == null || !over.geometry!.visible) {
      _clip.layer = null;
      return;
    }
    if (_paintsUnder && !_clips) {
      _clip.layer = null;
      context.paintChild(_under!, offset);
    } else if (_paintsUnder) {
      final extent = over.geometry!.paintExtent;
      _clip.layer = context.pushClipRect(
        needsCompositing,
        offset,
        Rect.fromLTWH(0, 0, constraints.crossAxisExtent, extent),
        (context, offset) => context.paintChild(_under!, offset),
        oldLayer: _clip.layer,
      );
    } else {
      _clip.layer = null;
    }
    context.paintChild(over, offset);
  }

  @override
  bool hitTestChildren(
    SliverHitTestResult result, {
    required double mainAxisPosition,
    required double crossAxisPosition,
  }) {
    final over = lastChild;
    return over != null &&
        over.geometry!.hitTestExtent > 0 &&
        over.hitTest(
          result,
          mainAxisPosition: mainAxisPosition,
          crossAxisPosition: crossAxisPosition,
        );
  }

  @override
  double childMainAxisPosition(RenderSliver child) => 0;

  @override
  double childScrollOffset(RenderObject child) => 0;

  @override
  void applyPaintTransform(RenderObject child, Matrix4 transform) {}

  @override
  void visitChildrenForSemantics(RenderObjectVisitor visitor) {
    final over = lastChild;
    if (over != null) visitor(over);
  }

  @override
  void dispose() {
    _clip.layer = null;
    super.dispose();
  }
}
