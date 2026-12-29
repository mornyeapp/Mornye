import 'dart:ui' show ImageFilter;

import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/providers/runtime_profile_provider.dart';
import 'package:mornye/widgets/desktop/desktop_window.dart'
    show desktopOwnTitleBarFor, desktopTitleBarHeightFor;
import 'package:mornye/widgets/expressive_navigation_bar.dart';

/// The top counterpart of [FloatingChrome] behind a Material phone's pinned
/// bar: the page passes under the bar's title and buttons instead of being
/// cut by a solid band. With blur the bar is a light frost of the page;
/// without, the page fades into its colour under the title.
///
/// Place it in the bar's flexible space, from the top of the screen down to
/// the bar's bottom edge, over the header's own backdrop and under the bar's
/// buttons. It comes in as the page arrives under the bar, tied to the
/// scroll. Paint only; at rest nothing is painted and no filter runs.
class TopBarFrost extends StatelessWidget {
  const TopBarFrost({
    super.key,
    this.lead = 0,
    this.color,
    this.sigma = blurSigma,
    this.feather = featherBelow,
    this.page = kAlwaysCompleteAnimation,
  });

  /// How long before the header's end of collapse the page reaches the bar:
  /// a large title that leaves with the page reaches it that much earlier.
  final double lead;

  /// The page's colour; the colour scheme's surface by default.
  final Color? color;

  /// The blur when the frost is whole.
  final double sigma;

  /// How far below the bar the frost thins out.
  final double feather;

  /// How visible the page under the bar is: at 0 there is nothing to frost.
  final Animation<double> page;

  /// How far the page passes under the bar before the frost is whole.
  static const double ramp = 32;

  /// How much of the page's colour covers the softened page: enough to
  /// carry the title, well short of a band.
  static const double frostedOpacity = 0.3;

  /// The blur when the frost is whole: lighter than the bottom chrome's, so
  /// the page still shows through as shapes.
  static const double blurSigma = 10;

  /// How far below the bar the page fades into its colour without blur.
  static const double fadeBelow = FloatingChrome.gap;

  /// How far below the bar the frost thins out, so it ends in no line.
  static const double featherBelow = 24;

  @override
  Widget build(BuildContext context) {
    Widget paint(bool blur) => _TopBarFrostPaint(
      color: color ?? Theme.of(context).colorScheme.surface,
      blur: blur,
      lead: lead,
      sigma: sigma,
      feather: feather,
      page: page,
      position: Scrollable.maybeOf(context)?.position,
    );
    // A header pumped on its own, outside the app's scope, stays clear.
    try {
      ProviderScope.containerOf(context, listen: false);
    } on StateError {
      return paint(false);
    }
    return Consumer(
      builder: (context, ref, _) =>
          paint(ref.watch(backdropBlurEnabledProvider)),
    );
  }
}

/// A pinned bar's flexible space, [child], with a [TopBarFrost] from the top
/// of the screen down to the bar's bottom edge: over the header's own
/// backdrop and large title, or [behind] a title that docks in the bar.
class FrostedBarSpace extends StatelessWidget {
  const FrostedBarSpace({
    super.key,
    required this.child,
    this.lead = 0,
    this.color,
    this.behind = false,
    this.page = kAlwaysCompleteAnimation,
  });

  final Widget child;
  final double lead;
  final Color? color;
  final bool behind;
  final Animation<double> page;

  @override
  Widget build(BuildContext context) {
    final frost = Positioned(
      top: 0,
      left: 0,
      right: 0,
      height: MediaQuery.paddingOf(context).top + kToolbarHeight,
      child: TopBarFrost(lead: lead, color: color, page: page),
    );
    return Stack(
      // Without blur the page's fade reaches a little under the bar.
      clipBehavior: Clip.none,
      fit: StackFit.expand,
      children: behind ? [frost, child] : [child, frost],
    );
  }
}

/// The flexible space of a clear Mornye toolbar on a computer: frosted where
/// the row also holds the window buttons, which float on no glass of their
/// own; null with a native title bar.
Widget? desktopRowFrost(BuildContext context, {Color? color}) {
  if (!desktopOwnTitleBarFor(context)) return null;
  return Stack(
    clipBehavior: Clip.none,
    children: [
      Positioned(
        top: 0,
        left: 0,
        right: 0,
        height: desktopTitleBarHeightFor(context),
        child: TopBarFrost(color: color),
      ),
    ],
  );
}

class _TopBarFrostPaint extends LeafRenderObjectWidget {
  const _TopBarFrostPaint({
    required this.color,
    required this.blur,
    required this.lead,
    required this.sigma,
    required this.feather,
    required this.page,
    required this.position,
  });

  final Color color;
  final bool blur;
  final double lead;
  final double sigma;
  final double feather;
  final Animation<double> page;
  final ScrollPosition? position;

  @override
  RenderTopBarFrost createRenderObject(BuildContext context) =>
      RenderTopBarFrost(
          color: color,
          blur: blur,
          lead: lead,
          sigma: sigma,
          feather: feather,
        )
        ..page = page
        ..position = position;

  @override
  void updateRenderObject(
    BuildContext context,
    RenderTopBarFrost renderObject,
  ) => renderObject
    ..color = color
    ..blur = blur
    ..lead = lead
    ..sigma = sigma
    ..feather = feather
    ..page = page
    ..position = position;
}

@visibleForTesting
class RenderTopBarFrost extends RenderBox {
  RenderTopBarFrost({
    required Color color,
    required bool blur,
    required double lead,
    double sigma = TopBarFrost.blurSigma,
    double feather = TopBarFrost.featherBelow,
  }) : _color = color,
       _blur = blur,
       _lead = lead,
       _sigma = sigma,
       _feather = feather;

  Color _color;
  set color(Color value) {
    if (value == _color) return;
    _color = value;
    markNeedsPaint();
  }

  bool _blur;
  set blur(bool value) {
    if (value == _blur) return;
    _blur = value;
    markNeedsCompositingBitsUpdate();
    markNeedsPaint();
  }

  double _lead;
  set lead(double value) {
    if (value == _lead) return;
    _lead = value;
    markNeedsPaint();
  }

  double _sigma;
  set sigma(double value) {
    if (value == _sigma) return;
    _sigma = value;
    markNeedsPaint();
  }

  double _feather;
  set feather(double value) {
    if (value == _feather) return;
    _feather = value;
    markNeedsPaint();
  }

  Animation<double> _page = kAlwaysCompleteAnimation;
  bool _gone = false;
  set page(Animation<double> value) {
    if (value == _page) return;
    if (attached) {
      _page.removeListener(_follow);
      value.addListener(_follow);
    }
    _page = value;
    _follow();
  }

  void _follow() {
    final gone = _page.value == 0;
    if (gone == _gone) return;
    _gone = gone;
    markNeedsPaint();
  }

  // The header repaints as it scrolls; this also covers a pinned header
  // whose own layout does not change once collapsed.
  ScrollPosition? _position;
  set position(ScrollPosition? value) {
    if (identical(value, _position)) return;
    if (attached) {
      _position?.removeListener(markNeedsPaint);
      value?.addListener(markNeedsPaint);
    }
    _position = value;
  }

  final _clip = LayerHandle<ClipRectLayer>();
  final _backdrop = LayerHandle<BackdropFilterLayer>();

  /// Whether the frost blurs the page now.
  bool get filtering => _backdrop.layer != null;

  /// How far the frost has come in, by how far the page is under the bar.
  double get progress {
    RenderObject? node = parent;
    while (node != null && node is! RenderSliverPersistentHeader) {
      node = node.parent;
    }
    if (node is! RenderSliverPersistentHeader) return 1;
    final start = node.maxExtent - node.minExtent - _lead;
    return ((node.lastShrinkOffset - start) / TopBarFrost.ramp).clamp(0.0, 1.0);
  }

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _page.addListener(_follow);
    _follow();
    _position?.addListener(markNeedsPaint);
  }

  @override
  void detach() {
    _page.removeListener(_follow);
    _position?.removeListener(markNeedsPaint);
    super.detach();
  }

  @override
  void dispose() {
    _clip.layer = null;
    _backdrop.layer = null;
    super.dispose();
  }

  @override
  bool get sizedByParent => true;

  @override
  Size computeDryLayout(BoxConstraints constraints) => constraints.biggest;

  @override
  bool get alwaysNeedsCompositing => _blur;

  @override
  bool hitTestSelf(Offset position) => false;

  @override
  void paint(PaintingContext context, Offset offset) {
    final t = size.isEmpty || _gone ? 0.0 : progress;
    if (t <= 0 || !_blur) {
      _clip.layer = null;
      _backdrop.layer = null;
    }
    if (t <= 0) return;
    final rect = offset & size;
    if (!_blur) {
      final faded = Rect.fromLTWH(
        rect.left,
        rect.top,
        rect.width,
        rect.height + TopBarFrost.fadeBelow,
      );
      context.canvas.drawRect(
        faded,
        Paint()
          ..shader = _fade(
            rect.height,
            TopBarFrost.fadeBelow,
            _color.a * t,
          ).createShader(faded),
      );
      return;
    }
    // Blur and fill grow together, so the frost never pops in.
    final sigma = _sigma * t;
    final fill = _color.withValues(
      alpha: _color.a * TopBarFrost.frostedOpacity * t,
    );
    final feathered = Size(size.width, size.height + _feather);
    final thinning = _fade(size.height, _feather, 1);
    _clip.layer = context.pushClipRect(
      needsCompositing,
      offset,
      Offset.zero & feathered,
      (context, offset) {
        final backdrop = _backdrop.layer ??= BackdropFilterLayer();
        backdrop.filter = ImageFilter.blur(sigmaX: sigma, sigmaY: sigma);
        context.pushLayer(backdrop, (context, offset) {
          final rect = offset & feathered;
          // The frosted copy thins out downwards, so the page under it
          // comes back sharp by degrees instead of at a line.
          context.canvas
            ..drawRect(rect, Paint()..color = fill)
            ..drawRect(
              rect,
              Paint()
                ..blendMode = BlendMode.dstIn
                ..shader = thinning.createShader(rect),
            );
        }, offset);
      },
      oldLayer: _clip.layer,
    );
  }

  static const _stops = [0.0, 0.25, 0.5, 0.75, 1.0];

  /// Solid from the top to past the title's line, then easing out down to
  /// [below] under the bar, as under the bottom chrome; as strong as [alpha].
  LinearGradient _fade(double bar, double below, double alpha) {
    final height = bar + below;
    final solid = ((bar - kToolbarHeight / 4) / height).clamp(0.0, 1.0);
    return LinearGradient(
      begin: Alignment.topCenter,
      end: Alignment.bottomCenter,
      colors: [
        _color.withValues(alpha: alpha),
        for (final stop in _stops)
          _color.withValues(
            alpha: alpha * (1 - Curves.easeInOut.transform(stop)),
          ),
      ],
      stops: [0, for (final stop in _stops) solid + (1 - solid) * stop],
    );
  }
}
