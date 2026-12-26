import 'dart:math' as math;

import 'package:flutter/physics.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/theme/app_motion.dart';
import 'package:mornye/theme/material_motion.dart';
import 'package:mornye/widgets/repainting_slide_transition.dart';
import 'package:mornye/widgets/settings_group.dart'
    show materialRefreshedLayout;

/// A pager whose pages a control such as a row of pills also picks.
///
/// In the Material style a picked page does not scroll past its neighbours:
/// the page shown fades out sliding a little the way the pager would move,
/// then the picked one fades in sliding in from the other side (M3 shared
/// axis). A swipe still drags the pages. Elsewhere the pager scrolls to the
/// page as before.
class SharedAxisPageSwitch extends StatefulWidget {
  const SharedAxisPageSwitch({
    super.key,
    required this.controller,
    required this.child,
  });

  /// The controller of the pager in [child].
  final PageController controller;
  final Widget child;

  /// How far a page slides on its way out and in.
  static const distance = 30.0;

  /// The page shown fades out in this, as a destination's does.
  static const exitDuration = Duration(milliseconds: 90);

  /// Shows [page] of [controller]'s pager, by the switch around it when
  /// there is one in the Material style, else by scrolling there on [motion].
  static void animateToPage(
    PageController controller,
    int page, {
    required AppMotionSpec motion,
  }) {
    final state = _switches[controller];
    if (state != null &&
        state.mounted &&
        materialRefreshedLayout(state.context)) {
      state._switchTo(page);
      return;
    }
    if (!controller.hasClients) return;
    controller.animateToPage(
      page,
      duration: motion.duration,
      curve: motion.curve,
    );
  }

  @override
  State<SharedAxisPageSwitch> createState() => _SharedAxisPageSwitchState();
}

final _switches = Expando<_SharedAxisPageSwitchState>();

/// [simulation] one display frame into its run.
class _Along extends Simulation {
  _Along(this.simulation, this.seconds)
    : super(tolerance: simulation.tolerance);

  final Simulation simulation;
  final double seconds;

  @override
  double x(double time) => simulation.x(time + seconds);

  @override
  double dx(double time) => simulation.dx(time + seconds);

  @override
  bool isDone(double time) => simulation.isDone(time + seconds);
}

/// [curve] from [from] to [to] over [seconds], on a clock that moves at
/// most 50 ms a frame: the slow frame a pick rebuilds the pages in cannot
/// swallow the whole exit.
class _Unskipped extends Simulation {
  _Unskipped(this.from, this.to, this.seconds, this.curve);

  static const _longestStep = 0.05;

  final double from;
  final double to;
  final double seconds;
  final Curve curve;
  double _seen = 0;
  double _clock = 0;

  double _at(double time) {
    if (time > _seen) {
      _clock += math.min(time - _seen, _longestStep);
      _seen = time;
    }
    return _clock;
  }

  @override
  double x(double time) {
    final t = seconds <= 0 ? 1.0 : (_at(time) / seconds).clamp(0.0, 1.0);
    return from + (to - from) * curve.transform(t);
  }

  @override
  double dx(double time) => 0;

  @override
  bool isDone(double time) => _at(time) >= seconds;
}

class _SharedAxisPageSwitchState extends State<SharedAxisPageSwitch>
    with TickerProviderStateMixin {
  static const _fadeSpring = Springs.expressiveDefaultEffects;
  static const _slideSpring = Springs.expressiveDefaultSpatial;
  static const _fadeTolerance = Tolerance(distance: 0.01, velocity: 0.1);
  static const _slideTolerance = Tolerance(distance: 0.3, velocity: 3);

  // Made on the first switch, so a pager only swiped has no tickers.
  // The short exit already limits its own steps. Give just the incoming
  // page the same protection from a slow first build as a pushed page.
  late final _ticks = SteadyStartTicks(this, enabled: () => !_leaving);
  AnimationController? _fade;
  AnimationController? _slide;
  final _opacity = ProxyAnimation(kAlwaysCompleteAnimation);
  final _offset = ProxyAnimation(kAlwaysDismissedAnimation);

  /// The page a switch is on its way to.
  int? _target;

  /// Whether the page shown is fading out; it takes no touches meanwhile.
  bool _leaving = false;

  // A pick on a hidden pager must already be in place when it reappears.
  // Gestures on the PageView always follow the finger.
  bool get _animate =>
      MaterialMotionScope.allows(context, MaterialMotionTier.mid) &&
      TickerMode.valuesOf(context).enabled;

  @override
  void initState() {
    super.initState();
    _switches[widget.controller] = this;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_target == null || _animate) return;
    // Jumping reports the page to the surrounding tab. Let its build finish.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _animate) return;
      final page = _target;
      if (page == null) return;
      final leaving = _leaving;
      _settle();
      if (leaving && widget.controller.hasClients) {
        widget.controller.jumpToPage(page);
      }
    });
  }

  @override
  void didUpdateWidget(SharedAxisPageSwitch oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller == widget.controller) return;
    if (_switches[oldWidget.controller] == this) {
      _switches[oldWidget.controller] = null;
    }
    _switches[widget.controller] = this;
    _settle();
  }

  @override
  void dispose() {
    if (_switches[widget.controller] == this) {
      _switches[widget.controller] = null;
    }
    _fade?.dispose();
    _slide?.dispose();
    super.dispose();
  }

  /// Which way the content moves for a page after the one shown: left to
  /// right reading moves it left.
  double get _forward =>
      Directionality.of(context) == TextDirection.rtl ? 1 : -1;

  double _shownPage() {
    final controller = widget.controller;
    final laidOut =
        controller.hasClients && controller.position.hasContentDimensions;
    return (laidOut ? controller.page : null) ??
        controller.initialPage.toDouble();
  }

  void _switchTo(int page) {
    if (!widget.controller.hasClients) return;
    if (!_animate) {
      _settle();
      widget.controller.jumpToPage(page);
      return;
    }
    final shown = _target ?? _shownPage().round();
    if (page == shown) return;
    _target = page;
    // A switch picked while one fades out only renames where it lands.
    if (_leaving) return;
    final fade = _fade ??= (AnimationController(vsync: _ticks, value: 1)
      ..addListener(_onFade));
    final slide = _slide ??= AnimationController.unbounded(vsync: _ticks);
    _opacity.parent = fade;
    _offset.parent = slide;
    setState(() => _leaving = true);
    final toward = (page > _shownPage() ? 1 : -1) * _forward;
    // From what is on screen, so a quick second pick never flashes.
    final shownOpacity = fade.value;
    final out =
        MotionPace.duration(SharedAxisPageSwitch.exitDuration) * shownOpacity;
    final seconds = out.inMicroseconds / Duration.microsecondsPerSecond;
    slide.animateWith(
      _Unskipped(
        slide.value,
        toward * SharedAxisPageSwitch.distance,
        seconds,
        Easing.standardAccelerate,
      ),
    );
    fade.animateWith(
      _Unskipped(fade.value, 0, seconds, Easing.standardAccelerate),
    );
  }

  void _onFade() {
    // Hand off when the outgoing page rounds to zero alpha, before a
    // near-zero frame can paint as a blank between the two pages.
    if (_leaving && _fade!.value < 0.5 / 255) _arrive();
  }

  void _arrive() {
    final page = _target;
    final fade = _fade!;
    final slide = _slide!;
    setState(() => _leaving = false);
    if (page == null || !widget.controller.hasClients) {
      _settle();
      return;
    }
    final from = _shownPage();
    final toward = (page > from ? 1 : -1) * _forward;
    widget.controller.jumpToPage(page);
    // Both start a frame along, so the frame of the jump already shows the
    // picked page.
    final frame =
        SteadyStartTicks.frameFor(context).inMicroseconds /
        Duration.microsecondsPerSecond;
    fade
        .animateWith(
          _Along(
            SpringSimulation(
              MotionPace.spring(_fadeSpring),
              0,
              1,
              0,
              tolerance: _fadeTolerance,
            ),
            frame,
          ),
        )
        .then((_) {
          if (mounted && !_leaving) fade.value = 1;
        });
    // The slide outlasts the fade; once still it rests exactly in place.
    slide
        .animateWith(
          _Along(
            SpringSimulation(
              MotionPace.spring(_slideSpring),
              -toward * SharedAxisPageSwitch.distance,
              0,
              0,
              tolerance: _slideTolerance,
            ),
            frame,
          ),
        )
        .then((_) {
          if (mounted && !_leaving) {
            slide.value = 0;
            _target = null;
          }
        });
  }

  /// Ends any switch where it is headed, at once.
  void _settle() {
    _fade?.value = 1;
    _slide?.value = 0;
    _target = null;
    if (_leaving) setState(() => _leaving = false);
  }

  bool _onScrollStart(ScrollStartNotification notification) {
    // A finger on the pages takes them as they are.
    if (notification.depth == 0 &&
        notification.dragDetails != null &&
        !_leaving &&
        _target != null) {
      _settle();
    }
    return false;
  }

  @override
  Widget build(BuildContext context) =>
      NotificationListener<ScrollStartNotification>(
        onNotification: _onScrollStart,
        child: IgnorePointer(
          ignoring: _leaving,
          child: FadeTransition(
            opacity: _opacity,
            child: LayoutBuilder(
              builder: (context, constraints) {
                // A pager fills its viewport. Convert the spring's logical
                // pixels to a fraction once per width, then move at paint.
                final width = constraints.maxWidth;
                final unit = width > 0 ? 1 / width : 0.0;
                return RepaintingSlideTransition(
                  position: _offset.drive(
                    Tween<Offset>(begin: Offset.zero, end: Offset(unit, 0)),
                  ),
                  child: widget.child,
                );
              },
            ),
          ),
        ),
      );
}
