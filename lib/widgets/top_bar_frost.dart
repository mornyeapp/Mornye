import 'dart:ui' show ImageFilter;

import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/providers/runtime_profile_provider.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/android_tv.dart';
import 'package:mornye/widgets/desktop/desktop_window.dart'
    show desktopOwnTitleBarFor, desktopTitleBarHeightFor;
import 'package:mornye/widgets/expressive_navigation_bar.dart';

/// A bar whose frost follows a separate list or a moving header at paint time.
typedef FrostProgress = ({Listenable changes, ValueGetter<double> read});

/// The top counterpart of [FloatingChrome] behind a pinned bar: the page
/// passes under the bar's title and buttons instead of being cut by a solid
/// band. With blur the bar is a light frost of the page; without, the page
/// fades into its colour under the title.
///
/// Mornye's frost holds more of the page's colour toward the top, as the
/// system's soft scroll edge does, so the clock reads over any cover.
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
    this.presence = kAlwaysCompleteAnimation,
    this.amount,
    this.follow,
    this.yields = false,
    this.band,
    this.toFoot = false,
  }) : assert(amount == null || follow == null);

  /// How long before the header's end of collapse the page reaches the bar:
  /// a large title that leaves with the page reaches it that much earlier.
  final double lead;

  /// The fill of a bar that keeps its edge, as a Mac's toolbar does: solid at
  /// rest and without blur, it lets the page through as soft shapes. It takes
  /// the place of [color], [sigma] and [feather].
  final Color? band;

  /// The page's colour; the colour scheme's surface by default.
  final Color? color;

  /// The blur when the frost is whole.
  final double sigma;

  /// How far below the bar the frost thins out.
  final double feather;

  /// How visible the page under the bar is: at 0 there is nothing to frost.
  final Animation<double> page;

  /// How much of the bar's own page is there while it comes and goes over
  /// another one. The frost weakens with it, or it would blur the page that
  /// shows through until the last frame.
  final Animation<double> presence;

  /// How far the frost has come in, from 0 to 1, where no pinned header
  /// around it tells: a head that stands over its list, or shrinks by itself.
  final double? amount;

  /// Like [amount], but without rebuilding the bar as the page moves.
  final FrostProgress? follow;

  /// Whether a head pinned under the bar frosts the bar together with itself
  /// once the header has collapsed: two frosts would meet in a line.
  final bool yields;

  /// Whether the frost stays whole down to its foot, for a head whose words
  /// or tabs stand there. Under a bar's title it thins out sooner.
  final bool toFoot;

  /// How far the page passes under the bar before the frost is whole.
  static const double ramp = 32;

  /// How much of the page's colour covers the softened page: enough to
  /// carry the title, well short of a band.
  static const double frostedOpacity = 0.3;

  /// How much of it covers the page at the top of Mornye's frost, which
  /// melts away to nothing at its foot.
  static const double softCrown = 0.85;

  /// The same for a [band], which keeps its tone and its edge.
  static const double bandOpacity = 0.72;
  static const double bandSigma = 20;

  /// The blur when the frost is whole: lighter than the bottom chrome's, so
  /// the page still shows through as shapes.
  static const double blurSigma = 10;

  /// How far below the bar the page fades into its colour without blur.
  static const double fadeBelow = FloatingChrome.gap;

  /// How far below the bar the frost thins out, so it ends in no line.
  static const double featherBelow = 24;

  @override
  Widget build(BuildContext context) => BarBlurBuilder(
    builder: (context, blur) => _TopBarFrostPaint(
      color: band ?? color ?? Theme.of(context).colorScheme.surface,
      crown: context.isMornye && band == null ? softCrown : null,
      blur: blur,
      lead: lead,
      sigma: band == null ? sigma : bandSigma,
      feather: band == null ? feather : 0,
      page: page,
      presence: presence,
      amount: amount,
      follow: follow,
      yields: yields,
      band: band != null,
      toFoot: toFoot,
      position: amount == null && follow == null
          ? Scrollable.maybeOf(context)?.position
          : null,
    ),
  );
}

/// A [TopBarFrost] over the top of a list that [controller] scrolls, for a
/// bar that stands over the list instead of in it.
class ListTopFrost extends StatelessWidget {
  const ListTopFrost({
    super.key,
    required this.controller,
    this.color,
    this.presence = kAlwaysCompleteAnimation,
    this.start = 0,
    this.toFoot = false,
  });

  final ScrollController controller;
  final Color? color;

  /// As in [TopBarFrost.presence].
  final Animation<double> presence;

  /// How far the list scrolls before it reaches the bar.
  final double start;

  /// As in [TopBarFrost.toFoot].
  final bool toFoot;

  double _progress() {
    // Two lists hold it while one gives way to the other.
    final position = controller.positions.lastOrNull;
    final passed = position != null && position.hasPixels
        ? position.pixels - start
        : 0.0;
    return (passed / TopBarFrost.ramp).clamp(0.0, 1.0);
  }

  @override
  Widget build(BuildContext context) => TopBarFrost(
    color: color,
    presence: presence,
    follow: (changes: controller, read: _progress),
    toFoot: toFoot,
  );
}

/// Whether pages pass under their pinned bars, which frost them: in either
/// style, but not on a television.
bool get pagesPassUnderBars => !isAndroidTv;

/// Tells [builder] whether bars blur what passes under them here: by the
/// blur switch in Material, by how much glass the device draws in Mornye.
class BarBlurBuilder extends StatelessWidget {
  const BarBlurBuilder({super.key, required this.builder});

  final Widget Function(BuildContext context, bool blur) builder;

  @override
  Widget build(BuildContext context) {
    final mornye = context.isMornye;
    // Mornye's bars stay as they are on a television.
    if (mornye && !pagesPassUnderBars) return builder(context, false);
    // A header pumped on its own, outside the app's scope, stays clear.
    try {
      ProviderScope.containerOf(context, listen: false);
    } on StateError {
      return builder(context, false);
    }
    final contrast = mornye && MediaQuery.highContrastOf(context);
    return Consumer(
      builder: (context, ref, _) => builder(
        context,
        ref.watch(
              mornye ? mornyeBlurEnabledProvider : backdropBlurEnabledProvider,
            ) &&
            !(mornye &&
                ref.watch(mornyeGlassContrastBlockedProvider(contrast))),
      ),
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
    this.yields = false,
  });

  final Widget child;
  final double lead;
  final Color? color;
  final bool behind;
  final Animation<double> page;
  final bool yields;

  @override
  Widget build(BuildContext context) {
    final frost = Positioned(
      top: 0,
      left: 0,
      right: 0,
      height: MediaQuery.paddingOf(context).top + kToolbarHeight,
      child: TopBarFrost(lead: lead, color: color, page: page, yields: yields),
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
    required this.crown,
    required this.blur,
    required this.lead,
    required this.sigma,
    required this.feather,
    required this.page,
    required this.presence,
    required this.amount,
    required this.follow,
    required this.yields,
    required this.band,
    required this.toFoot,
    required this.position,
  });

  final Color color;
  final double? crown;
  final bool blur;
  final double lead;
  final double sigma;
  final double feather;
  final Animation<double> page;
  final Animation<double> presence;
  final double? amount;
  final FrostProgress? follow;
  final bool yields;
  final bool band;
  final bool toFoot;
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
        ..crown = crown
        ..page = page
        ..presence = presence
        ..amount = amount
        ..follow = follow
        ..yields = yields
        ..band = band
        ..toFoot = toFoot
        ..position = position;

  @override
  void updateRenderObject(
    BuildContext context,
    RenderTopBarFrost renderObject,
  ) => renderObject
    ..color = color
    ..crown = crown
    ..blur = blur
    ..lead = lead
    ..sigma = sigma
    ..feather = feather
    ..page = page
    ..presence = presence
    ..amount = amount
    ..follow = follow
    ..yields = yields
    ..band = band
    ..toFoot = toFoot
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

  double? _crown;
  set crown(double? value) {
    if (value == _crown) return;
    _crown = value;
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

  Animation<double> _presence = kAlwaysCompleteAnimation;
  set presence(Animation<double> value) {
    if (value == _presence) return;
    if (attached) {
      _presence.removeListener(_faded);
      value.addListener(_faded);
    }
    _presence = value;
    markNeedsPaint();
  }

  // A frost that has not come in has nothing to give way.
  void _faded() {
    if (_painted == null || _painted != _shown) markNeedsPaint();
  }

  double get _shown => _gone ? 0 : progress * _presence.value.clamp(0.0, 1.0);

  double? _amount;
  set amount(double? value) {
    if (value == _amount) return;
    _amount = value;
    markNeedsPaint();
  }

  FrostProgress? _progress;
  set follow(FrostProgress? value) {
    if (_progress == value) return;
    if (attached && _progress?.changes != value?.changes) {
      _progress?.changes.removeListener(_moved);
      value?.changes.addListener(_moved);
    }
    _progress = value;
    markNeedsPaint();
  }

  // Once fully frosted the same filter already samples each new frame of
  // the list below. Only its entrance and exit change what the bar paints.
  double? _painted;
  void _moved() {
    if (!_gone && _shown != _painted) markNeedsPaint();
  }

  bool _yields = false;
  set yields(bool value) {
    if (value == _yields) return;
    _yields = value;
    markNeedsPaint();
  }

  bool _band = false;
  set band(bool value) {
    if (value == _band) return;
    _band = value;
    markNeedsPaint();
  }

  bool _toFoot = false;
  set toFoot(bool value) {
    if (value == _toFoot) return;
    _toFoot = value;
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

  final _layers = BarFrostLayers();

  /// Whether the frost blurs the page now.
  bool get filtering => _layers.filtering;

  /// How far the frost has come in, by how far the page is under the bar.
  double get progress {
    if (_amount case final amount?) return amount;
    if (_progress case final source?) return source.read();
    RenderObject? node = parent;
    while (node != null && node is! RenderSliver) {
      node = node.parent;
    }
    final passed = switch (node) {
      final RenderSliverPersistentHeader header
          when _yields &&
              header.lastShrinkOffset >= header.maxExtent - header.minExtent =>
        0.0,
      final RenderSliverPersistentHeader header =>
        header.lastShrinkOffset - (header.maxExtent - header.minExtent - _lead),
      // A pinned head that keeps its size.
      final RenderSliver head => head.constraints.scrollOffset,
      _ => TopBarFrost.ramp,
    };
    return (passed / TopBarFrost.ramp).clamp(0.0, 1.0);
  }

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _page.addListener(_follow);
    _follow();
    _presence.addListener(_faded);
    _progress?.changes.addListener(_moved);
    _position?.addListener(markNeedsPaint);
  }

  @override
  void detach() {
    _page.removeListener(_follow);
    _presence.removeListener(_faded);
    _progress?.changes.removeListener(_moved);
    _position?.removeListener(markNeedsPaint);
    super.detach();
  }

  @override
  void dispose() {
    _layers.clear();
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
    final t = size.isEmpty ? 0.0 : _shown;
    _painted = t;
    if (t <= 0 || !_blur) _layers.clear();
    if (_band) {
      // The band gives way to its frost, or stays solid without blur.
      final solid = _blur ? 1 - t : 1.0;
      if (solid > 0) {
        context.canvas.drawRect(
          offset & size,
          Paint()..color = _color.withValues(alpha: _color.a * solid),
        );
      }
    }
    if (t <= 0) return;
    if (!_blur) {
      if (_band) return;
      BarFrostLayers.paintFade(
        context.canvas,
        offset & size,
        _color.withValues(alpha: _color.a * t),
        toFoot: _toFoot,
      );
      return;
    }
    _layers.paint(
      context,
      offset,
      Offset.zero & size,
      color: _color,
      crown: _crown,
      opacity: _band ? TopBarFrost.bandOpacity : TopBarFrost.frostedOpacity,
      amount: t,
      sigma: _sigma,
      feather: _feather,
      toFoot: _toFoot,
      needsCompositing: needsCompositing,
    );
  }
}

/// Paints the frost of a [TopBarFrost] for a render object that draws its own
/// bar. Such an object needs compositing while its frost may blur.
class BarFrostLayers {
  final _clip = LayerHandle<ClipRectLayer>();
  final _backdrop = LayerHandle<BackdropFilterLayer>();

  /// Whether the frost blurs the page now.
  bool get filtering => _backdrop.layer != null;

  void clear() {
    _clip.layer = null;
    _backdrop.layer = null;
  }

  /// The frost without blur: the page fades into [color] under [bar].
  static void paintFade(
    Canvas canvas,
    Rect bar,
    Color color, {
    bool toFoot = false,
  }) {
    final faded = Rect.fromLTWH(
      bar.left,
      bar.top,
      bar.width,
      bar.height + TopBarFrost.fadeBelow,
    );
    canvas.drawRect(
      faded,
      Paint()
        ..shader = _fade(
          bar.height,
          TopBarFrost.fadeBelow,
          color,
          toFoot: toFoot,
        ).createShader(faded),
    );
  }

  /// Frosts what is painted under [bar], which starts at [offset], and lets
  /// the frost thin out over [feather] below it. It is whole at an [amount]
  /// of 1. [color] covers the page evenly by [opacity], or from [crown] at
  /// the top down to nothing.
  void paint(
    PaintingContext context,
    Offset offset,
    Rect bar, {
    required Color color,
    double? crown,
    double opacity = TopBarFrost.frostedOpacity,
    required double amount,
    double sigma = TopBarFrost.blurSigma,
    double feather = TopBarFrost.featherBelow,
    bool toFoot = false,
    required bool needsCompositing,
  }) {
    // Blur and fill grow together, so the frost never pops in.
    final blur = sigma * amount;
    Color tint(double opacity) =>
        color.withValues(alpha: color.a * opacity * amount);
    final feathered = Size(bar.width, bar.height + feather);
    _clip.layer = context.pushClipRect(
      needsCompositing,
      offset + bar.topLeft,
      Offset.zero & feathered,
      (context, offset) {
        final backdrop = _backdrop.layer ??= BackdropFilterLayer();
        backdrop.filter = ImageFilter.blur(sigmaX: blur, sigmaY: blur);
        context.pushLayer(backdrop, (context, offset) {
          final rect = offset & feathered;
          final fill = Paint();
          if (crown == null) {
            fill.color = tint(opacity);
          } else {
            fill.shader = LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [tint(crown), tint(0)],
            ).createShader(rect);
          }
          context.canvas.drawRect(rect, fill);
          if (feather == 0) return;
          // The frosted copy thins out downwards, so the page under it
          // comes back sharp by degrees instead of at a line.
          final thinning = _fade(
            bar.height,
            feather,
            Colors.black,
            toFoot: toFoot,
          );
          context.canvas.drawRect(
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
  /// [below] under the bar, as under the bottom chrome. [toFoot] keeps it
  /// solid for the whole bar.
  static LinearGradient _fade(
    double bar,
    double below,
    Color color, {
    bool toFoot = false,
  }) {
    final height = bar + below;
    final solid = ((toFoot ? bar : bar - kToolbarHeight / 4) / height).clamp(
      0.0,
      1.0,
    );
    return LinearGradient(
      begin: Alignment.topCenter,
      end: Alignment.bottomCenter,
      colors: [
        color,
        for (final stop in _stops)
          color.withValues(
            alpha: color.a * (1 - Curves.easeInOut.transform(stop)),
          ),
      ],
      stops: [0, for (final stop in _stops) solid + (1 - solid) * stop],
    );
  }
}
