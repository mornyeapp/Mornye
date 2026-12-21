import 'package:material_3_expressive/material_3_expressive.dart'
    show M3EMotion;
import 'package:material_ui/material_ui.dart';
import 'package:mornye/theme/app_motion.dart';
import 'package:mornye/widgets/settings_group.dart'
    show materialRefreshedLayout;

/// How a [GlyphSwap] brings its new glyph in.
enum GlyphSwapKind {
  /// Grows in from 60 percent with no overshoot: play and pause, which also
  /// change when a song ends by itself.
  pop,

  /// Grows in from 40 percent past its size and back: a heart that was
  /// just filled.
  love,

  /// Settles from a touch larger: a heart that was just emptied.
  settle,

  /// Grows in as [pop] does on slower springs, about 180 ms: a mark a mode
  /// brings to every cell at once, as a grid's selection checks.
  mark,
}

/// Swaps a glyph for another when [value] changes: the old one shrinks and
/// fades, the new one grows in on a spring, so a tap reads as taken.
///
/// Only the Material style plays it, at every size but TV, and not under
/// reduced motion; elsewhere, and at rest, it builds [child] alone. Paint
/// only, and nothing ticks at rest: the controller is made on the first swap.
class GlyphSwap extends StatefulWidget {
  const GlyphSwap({
    super.key,
    required this.value,
    required this.child,
    this.kind = GlyphSwapKind.pop,
  });

  /// Names the glyph [child] shows; a new value swaps.
  final Object? value;
  final Widget child;

  /// How the glyph comes in; read when [value] changes.
  final GlyphSwapKind kind;

  @override
  State<GlyphSwap> createState() => _GlyphSwapState();
}

class _GlyphSwapState extends State<GlyphSwap>
    with SingleTickerProviderStateMixin {
  static final _pop = SpringCurve(M3EMotion.spatialFast);
  static final _love = SpringCurve.of(
    SpringDescription.withDampingRatio(mass: 1, stiffness: 600, ratio: 0.5),
  );
  static final _fade = SpringCurve(M3EMotion.effectsFast);
  static final _markPop = SpringCurve(M3EMotion.spatialDefault);
  static final _markFade = SpringCurve(M3EMotion.effectsDefault);

  AnimationController? _controller;
  _Swap? _swap;

  bool _moves(BuildContext context) =>
      !MediaQuery.disableAnimationsOf(context) &&
      materialRefreshedLayout(context);

  @override
  void didUpdateWidget(GlyphSwap oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.value == widget.value) return;
    if (!_moves(context)) {
      _controller?.stop();
      _swap = null;
      return;
    }
    final controller = _controller ??= AnimationController(vsync: this)
      ..addStatusListener(_onStatus);
    final running = _swap != null && controller.isAnimating;
    final kind = widget.kind;
    final spring = switch (kind) {
      GlyphSwapKind.love => _love,
      GlyphSwapKind.mark => _markPop,
      _ => _pop,
    };
    final fade = kind == GlyphSwapKind.mark ? _markFade : _fade;
    final length = spring.duration > fade.duration
        ? spring.duration
        : fade.duration;
    double part(Duration duration) =>
        duration.inMicroseconds / length.inMicroseconds;
    // The glyph on screen leaves from where it is.
    _swap = _Swap(
      controller,
      outgoing: oldWidget.child,
      fromScale: switch (kind) {
        GlyphSwapKind.pop || GlyphSwapKind.mark => 0.6,
        GlyphSwapKind.love => 0.4,
        GlyphSwapKind.settle => 1.12,
      },
      outScale: running ? _swap!.scaleIn.value : 1,
      outOpacity: running ? _swap!.opacityIn.value : 1,
      outTo: kind == GlyphSwapKind.love ? 1 : 0.6,
      spring: Interval(0, part(spring.duration), curve: spring),
      fade: Interval(0, part(fade.duration), curve: fade),
    );
    controller
      ..duration = MotionPace.duration(length)
      ..forward(from: 0);
  }

  void _onStatus(AnimationStatus status) {
    if (status == AnimationStatus.completed && mounted) {
      setState(() => _swap = null);
    }
  }

  @override
  void dispose() {
    _controller?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final swap = _swap;
    if (swap == null) return widget.child;
    return Stack(
      alignment: Alignment.center,
      children: [
        FadeTransition(
          opacity: swap.opacityOut,
          child: ScaleTransition(
            scale: swap.scaleOut,
            child: ExcludeSemantics(child: swap.outgoing),
          ),
        ),
        FadeTransition(
          opacity: swap.opacityIn,
          child: ScaleTransition(scale: swap.scaleIn, child: widget.child),
        ),
      ],
    );
  }
}

/// One swap's values, all read from the same run.
class _Swap {
  _Swap(
    Animation<double> run, {
    required this.outgoing,
    required double fromScale,
    required double outScale,
    required double outOpacity,
    required double outTo,
    required Curve spring,
    required Curve fade,
  }) : scaleIn = run.drive(
         Tween<double>(
           begin: fromScale,
           end: 1,
         ).chain(CurveTween(curve: spring)),
       ),
       opacityIn = run.drive(CurveTween(curve: fade)),
       scaleOut = run.drive(
         Tween<double>(
           begin: outScale,
           end: outTo,
         ).chain(CurveTween(curve: fade)),
       ),
       opacityOut = run.drive(
         Tween<double>(
           begin: outOpacity,
           end: 0,
         ).chain(CurveTween(curve: fade)),
       );

  final Widget outgoing;
  final Animation<double> scaleIn;
  final Animation<double> opacityIn;
  final Animation<double> scaleOut;
  final Animation<double> opacityOut;
}
