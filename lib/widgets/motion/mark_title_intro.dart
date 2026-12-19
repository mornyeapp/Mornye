import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/physics.dart';
import 'package:flutter/rendering.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/theme/app_motion.dart';
import 'package:mornye/widgets/motion/brand_mark.dart';
import 'package:mornye/widgets/settings_group.dart' show materialPhoneLayout;

/// The app's mark standing where Home's greeting starts, turning into the
/// greeting the first time Home shows after a launch.
///
/// Wrap Home's header in it; the header passes its title through
/// [decoratorOf] at every size it draws it. The mark fades, shrinks toward
/// its start and blurs while the greeting comes into focus in its place.
/// Paint only: the title's layout,
/// its semantics and the header's collapse do not change. A Material phone
/// plays it once per launch ([armForLaunch]); reduced motion, Mornye,
/// tablets and computers show the greeting at once.
class MarkTitleIntro extends StatefulWidget {
  const MarkTitleIntro({super.key, required this.child});

  final Widget child;

  /// How long the mark stands before it turns, at the designed pace.
  static const hold = Duration(milliseconds: 400);

  /// The mark's height over the title's font size.
  static const markScale = 0.9;

  /// The blur at its strongest, over the title's font size.
  static const blurScale = 0.1;

  static bool _armed = false;

  /// Lets the next Home that shows play the intro: called once at launch.
  /// A Home first opened later, as when the app starts on another tab,
  /// shows its greeting at once.
  static void armForLaunch() {
    _armed = true;
    WidgetsBinding.instance.waitUntilFirstFrameRasterized.then(
      (_) => Timer(const Duration(seconds: 2), () => _armed = false),
    );
  }

  /// Whether a Home yet to show will play the intro.
  @visibleForTesting
  static bool get armed => _armed;

  @visibleForTesting
  static set armed(bool value) => _armed = value;

  /// Puts the mark over a title `Text` while an intro above [context]
  /// plays; otherwise hands the title back as it is.
  static Widget Function(Widget title) decoratorOf(BuildContext context) {
    final progress = context
        .dependOnInheritedWidgetOfExactType<_MarkTitleIntroScope>()
        ?.progress;
    if (progress == null) return _plain;
    return (title) => _MarkTitle(progress: progress, child: title);
  }

  static Widget _plain(Widget title) => title;

  @override
  State<MarkTitleIntro> createState() => _MarkTitleIntroState();
}

class _MarkTitleIntroState extends State<MarkTitleIntro>
    with SingleTickerProviderStateMixin {
  // Softer than the M3E springs, which turn in 150 ms and read as a swap;
  // critically damped, so the opacities never overshoot.
  static final _spring = SpringDescription.withDampingRatio(
    mass: 1,
    stiffness: 140,
  );

  AnimationController? _controller;
  bool _left = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final shown = TickerMode.valuesOf(context).enabled;
    final controller = _controller;
    if (controller != null) {
      // Left mid-way, it holds still as Home fades out; back, it is done.
      if (!shown) {
        _left = true;
      } else if (_left) {
        _controller = null;
        controller.dispose();
      }
      return;
    }
    // Waits for Home to show: a hidden tab keeps the arm for later.
    if (!MarkTitleIntro._armed || !shown) return;
    MarkTitleIntro._armed = false;
    if (MediaQuery.disableAnimationsOf(context) ||
        !materialPhoneLayout(context)) {
      return;
    }
    final run = _controller = AnimationController.unbounded(
      // A launch's first frames are slow; the hold counts from a steady one.
      vsync: SteadyStartTicks(this),
    );
    run
        .animateWith(
          _HoldThenSettle(
            hold:
                MarkTitleIntro.hold.inMicroseconds /
                Duration.microsecondsPerSecond *
                MotionPace.timeScale,
            spring: MotionPace.spring(_spring),
          ),
        )
        .whenComplete(() {
          if (!mounted || _controller != run) return;
          setState(() => _controller = null);
          run.dispose();
        });
  }

  @override
  void dispose() {
    _controller?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      _MarkTitleIntroScope(progress: _controller, child: widget.child);
}

class _MarkTitleIntroScope extends InheritedWidget {
  const _MarkTitleIntroScope({required this.progress, required super.child});

  /// The intro's run, 0 for the mark and 1 for the title; null when none
  /// plays.
  final Animation<double>? progress;

  @override
  bool updateShouldNotify(_MarkTitleIntroScope oldWidget) =>
      progress != oldWidget.progress;
}

/// Stands still for [hold] seconds, then settles from 0 to 1 on [spring].
/// It ends once the rest no longer shows: the title's blur under 0.05 px.
class _HoldThenSettle extends Simulation {
  _HoldThenSettle({required this.hold, required SpringDescription spring})
    : _spring = SpringSimulation(spring, 0, 1, 0);

  static const _settled = 0.9;

  final double hold;
  final SpringSimulation _spring;

  double _x(double time) => time < hold ? 0 : _spring.x(time - hold);

  @override
  double x(double time) => isDone(time) ? 1 : _x(time);

  @override
  double dx(double time) => time < hold ? 0 : _spring.dx(time - hold);

  @override
  bool isDone(double time) => _x(time) >= _settled;
}

class _MarkTitle extends SingleChildRenderObjectWidget {
  const _MarkTitle({required this.progress, super.child});

  final Animation<double> progress;

  @override
  _RenderMarkTitle createRenderObject(BuildContext context) =>
      _RenderMarkTitle(progress);

  @override
  void updateRenderObject(BuildContext context, _RenderMarkTitle renderObject) {
    renderObject.progress = progress;
  }
}

class _RenderMarkTitle extends RenderProxyBox {
  _RenderMarkTitle(this._progress);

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

  // Where in the turn the words are whole and the mark gone.
  static const _handOver = 0.55;

  double? _baseline;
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

  // The title fades and blurs on layers of its own.
  @override
  bool get alwaysNeedsCompositing => child != null;

  @override
  void performLayout() {
    super.performLayout();
    _baseline = child?.getDistanceToBaseline(TextBaseline.alphabetic);
  }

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
    final sigma = fontSize * MarkTitleIntro.blurScale;
    // One fade hands over to the other early, so the two barely overlap
    // and no frame between them is faint.
    final titleAlpha = (t / _handOver).clamp(0.0, 1.0);
    final markAlpha = 1 - titleAlpha;

    // The mark: fades, shrinks toward its start, blurs.
    final height = fontSize * MarkTitleIntro.markScale;
    final width = height * BrandMark.aspectRatio;
    final baseline = _baseline ?? size.height * 0.8;
    // Its foot sits on the baseline, its top a little above the capitals.
    final top = baseline - height * 0.97;
    final rtl = child.textDirection == TextDirection.rtl;
    final startX = rtl ? size.width : 0.0;
    final scale = 1 - 0.3 * t;
    final markLeft = rtl ? startX - width * scale : startX;
    final markTop = top + height * (1 - scale) / 2;
    if (markAlpha > 0) {
      BrandMark.paint(
        context.canvas,
        offset + Offset(markLeft, markTop),
        height * scale,
        color.withValues(alpha: color.a * markAlpha),
        blurSigma: sigma * 1.5 * t,
      );
    }

    // The title comes into focus in the same place.
    if (titleAlpha <= 0) {
      _opacity.layer = null;
      _blur.layer = null;
      return;
    }
    _opacity.layer = context.pushOpacity(offset, (titleAlpha * 255).round(), (
      context,
      offset,
    ) {
      // Sharp soon after the words are whole, not over the spring's tail.
      final blur = sigma * (1 - t) * (1 - t);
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
