import 'dart:ui' show ImageFilter;

import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/providers/runtime_profile_provider.dart';
import 'package:mornye/widgets/expressive_navigation_bar.dart';

/// The top counterpart of [FloatingChrome] behind a Material phone's pinned
/// bar: the page passes under the bar's title and buttons instead of being
/// cut by a solid band. With blur the bar is clear and only softens the
/// page a little; without, the page fades into its colour under the title.
///
/// Place it in the bar's flexible space, from the top of the screen down to
/// the bar's bottom edge, over the header's own backdrop and under the bar's
/// buttons. It comes in as the page arrives under the bar, tied to the
/// scroll. Paint only; at rest nothing is painted and no filter runs.
class TopBarFrost extends StatelessWidget {
  const TopBarFrost({super.key, this.lead = 0, this.color});

  /// How long before the header's end of collapse the page reaches the bar:
  /// a large title that leaves with the page reaches it that much earlier.
  final double lead;

  /// The page's colour; the colour scheme's surface by default.
  final Color? color;

  /// How far the page passes under the bar before the frost is whole.
  static const double ramp = 32;

  /// How much of the page's colour covers the softened page: none, so the
  /// bar is clear and never reads as a band.
  static const double frostedOpacity = 0;

  /// The blur when the frost is whole: far lighter than the bottom chrome's,
  /// enough to keep the page's text from clashing with the title.
  static const double blurSigma = 3;

  /// How far below the bar the page fades into its colour without blur.
  static const double fadeBelow = FloatingChrome.gap;

  @override
  Widget build(BuildContext context) {
    Widget paint(bool blur) => _TopBarFrostPaint(
      color: color ?? Theme.of(context).colorScheme.surface,
      blur: blur,
      lead: lead,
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
  });

  final Widget child;
  final double lead;
  final Color? color;
  final bool behind;

  @override
  Widget build(BuildContext context) {
    final frost = Positioned(
      top: 0,
      left: 0,
      right: 0,
      height: MediaQuery.paddingOf(context).top + kToolbarHeight,
      child: TopBarFrost(lead: lead, color: color),
    );
    return Stack(
      // Without blur the page's fade reaches a little under the bar.
      clipBehavior: Clip.none,
      fit: StackFit.expand,
      children: behind ? [frost, child] : [child, frost],
    );
  }
}

class _TopBarFrostPaint extends LeafRenderObjectWidget {
  const _TopBarFrostPaint({
    required this.color,
    required this.blur,
    required this.lead,
    required this.position,
  });

  final Color color;
  final bool blur;
  final double lead;
  final ScrollPosition? position;

  @override
  RenderTopBarFrost createRenderObject(BuildContext context) =>
      RenderTopBarFrost(color: color, blur: blur, lead: lead)
        ..position = position;

  @override
  void updateRenderObject(
    BuildContext context,
    RenderTopBarFrost renderObject,
  ) => renderObject
    ..color = color
    ..blur = blur
    ..lead = lead
    ..position = position;
}

@visibleForTesting
class RenderTopBarFrost extends RenderBox {
  RenderTopBarFrost({
    required Color color,
    required bool blur,
    required double lead,
  }) : _color = color,
       _blur = blur,
       _lead = lead;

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
    _position?.addListener(markNeedsPaint);
  }

  @override
  void detach() {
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
    final t = size.isEmpty ? 0.0 : progress;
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
        Paint()..shader = _fade(rect.height, t).createShader(faded),
      );
      return;
    }
    // Blur and fill grow together, so the frost never pops in.
    final sigma = TopBarFrost.blurSigma * t;
    final fill = _color.withValues(
      alpha: _color.a * TopBarFrost.frostedOpacity * t,
    );
    _clip.layer = context.pushClipRect(
      needsCompositing,
      offset,
      Offset.zero & size,
      (context, offset) {
        final backdrop = _backdrop.layer ??= BackdropFilterLayer();
        backdrop.filter = ImageFilter.blur(sigmaX: sigma, sigmaY: sigma);
        context.pushLayer(
          backdrop,
          (context, offset) =>
              context.canvas.drawRect(offset & size, Paint()..color = fill),
          offset,
        );
      },
      oldLayer: _clip.layer,
    );
  }

  static const _stops = [0.0, 0.25, 0.5, 0.75, 1.0];

  /// Solid from the top to past the title's line, then the page fades in
  /// down to [TopBarFrost.fadeBelow] under the bar, as under the bottom
  /// chrome; all of it as strong as [t].
  LinearGradient _fade(double bar, double t) {
    final height = bar + TopBarFrost.fadeBelow;
    final solid = ((bar - kToolbarHeight / 4) / height).clamp(0.0, 1.0);
    final alpha = _color.a * t;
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
