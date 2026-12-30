import 'package:material_ui/material_ui.dart';
import 'package:mornye/theme/app_motion.dart';
import 'package:mornye/widgets/repainting_scale_transition.dart';
import 'package:mornye/widgets/settings_group.dart'
    show materialRefreshedLayout;

/// A swipe action's glyph at [scale], which the swipe grows. In the
/// refreshed Material look it pops once when the swipe arms (letting go
/// would commit) and settles back, so the glyph tells the moment the
/// commit tick plays. Other looks and reduced motion draw it at [scale].
class SwipeGlyph extends StatefulWidget {
  const SwipeGlyph({
    super.key,
    required this.scale,
    required this.armed,
    required this.child,
  });

  final Animation<double> scale;

  static Animation<double> growth(
    Animation<double> distance,
    double threshold,
  ) => Animation<double>.fromValueListenable(
    distance,
    transformer: (d) => 0.7 + 0.45 * (d.abs() / threshold).clamp(0.0, 1.0),
  );

  /// Whether letting go now would commit the swipe.
  final bool armed;
  final Widget child;

  /// How much larger the glyph is at the height of its pop.
  static const double pop = 0.3;

  @override
  State<SwipeGlyph> createState() => _SwipeGlyphState();
}

class _SwipeGlyphState extends State<SwipeGlyph>
    with SingleTickerProviderStateMixin {
  late final _pop = AnimationController(vsync: this);
  late final _height = TweenSequence<double>([
    TweenSequenceItem(
      tween: Tween<double>(
        begin: 0,
        end: 1,
      ).chain(CurveTween(curve: Easing.emphasizedDecelerate)),
      weight: 1,
    ),
    TweenSequenceItem(
      tween: Tween<double>(
        begin: 1,
        end: 0,
      ).chain(CurveTween(curve: Easing.standard)),
      weight: 2,
    ),
  ]).animate(_pop);

  @override
  void didUpdateWidget(SwipeGlyph oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.armed && !oldWidget.armed && _pops(context)) {
      _pop.duration = MotionPace.duration(const Duration(milliseconds: 300));
      _pop.forward(from: 0);
    }
  }

  bool _pops(BuildContext context) =>
      materialRefreshedLayout(context) &&
      !MediaQuery.disableAnimationsOf(context);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_pops(context) && _pop.isAnimating) _pop.reset();
  }

  @override
  void dispose() {
    _pop.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => RepaintingScaleTransition(
    scale: _pops(context)
        ? _GlyphScale(first: widget.scale, next: _height)
        : widget.scale,
    child: widget.child,
  );
}

class _GlyphScale extends CompoundAnimation<double> {
  _GlyphScale({required super.first, required super.next});

  @override
  double get value => first.value * (1 + SwipeGlyph.pop * next.value);
}
