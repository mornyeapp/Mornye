import 'package:material_ui/material_ui.dart';
import 'package:mornye/screens/onboarding/onboarding_shapes.dart';
import 'package:mornye/theme/app_motion.dart';
import 'package:mornye/theme/material_motion.dart';
import 'package:mornye/widgets/app_icon.dart';
import 'package:mornye/widgets/decorative_phase.dart';
import 'package:mornye/widgets/expressive_pressable.dart';
import 'package:mornye/widgets/motion/glyph_swap.dart';
import 'package:mornye/widgets/on_screen_listener.dart';

/// The round button on a large song, in the shape of the stage's: a flower
/// that fills from below and turns while the song comes in.
class FeedFlowerButton extends StatefulWidget {
  const FeedFlowerButton({
    super.key,
    required this.icon,
    required this.label,
    required this.color,
    required this.ink,
    required this.onPressed,
    this.size = 52,
    this.progress,
  });

  final IconData icon;
  final String label;
  final Color color;
  final Color ink;
  final VoidCallback onPressed;
  final double size;
  final double? progress;

  @override
  State<FeedFlowerButton> createState() => _FeedFlowerButtonState();
}

class _FeedFlowerButtonState extends State<FeedFlowerButton> {
  final _turn = DecorativePhase(
    MotionPace.duration(const Duration(seconds: 9)),
  );
  bool _visible = true;
  bool _enabled = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _enabled =
        TickerMode.valuesOf(context).enabled &&
        MaterialMotionScope.allows(
          context,
          MaterialMotionTier.high,
          MotionArea.pictures,
        );
    _follow();
  }

  @override
  void didUpdateWidget(FeedFlowerButton oldWidget) {
    super.didUpdateWidget(oldWidget);
    _follow();
  }

  void _follow() {
    final progress = widget.progress;
    final turns = _enabled && _visible && progress != null && progress < 1;
    turns ? _turn.start() : _turn.stop();
  }

  @override
  void dispose() {
    _turn.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => OnScreenListener(
    onChanged: (visible) {
      _visible = visible;
      _follow();
    },
    child: _button(context),
  );

  Widget _button(BuildContext context) => Semantics(
    container: true,
    button: true,
    label: widget.label,
    onTap: widget.onPressed,
    excludeSemantics: true,
    child: Tooltip(
      message: widget.label,
      child: ExpressivePressable.tracking(
        pressedScale: 0.9,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: widget.onPressed,
          child: TweenAnimationBuilder<double>(
            tween: Tween(end: widget.progress ?? 0),
            duration:
                !_visible ||
                    widget.progress == null ||
                    MediaQuery.disableAnimationsOf(context)
                ? Duration.zero
                : MotionPace.duration(const Duration(milliseconds: 420)),
            builder: (context, level, child) => CustomPaint(
              painter: _FlowerPainter(
                turn: _turn,
                level: level,
                color: widget.color,
                ink: widget.ink,
              ),
              child: child,
            ),
            child: MouseRegion(
              cursor: SystemMouseCursors.click,
              child: SizedBox.square(
                dimension: widget.size,
                child: Center(
                  child: GlyphSwap(
                    value: widget.icon,
                    child: AppIcon(
                      widget.icon,
                      size: widget.size * 0.44,
                      color: widget.ink,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

class _FlowerPainter extends CustomPainter {
  _FlowerPainter({
    required this.turn,
    required this.level,
    required this.color,
    required this.ink,
  }) : super(repaint: turn);

  final DecorativePhase turn;
  final double level;
  final Color color;
  final Color ink;

  @override
  void paint(Canvas canvas, Size size) {
    final middle = size.width / 2;
    final path = placePath(
      SoftShape.cookie9.path,
      middle,
      middle,
      middle,
      turn.value * 6.283185307179586,
    );
    canvas.drawPath(path, Paint()..color = color);
    if (level <= 0) return;
    canvas
      ..save()
      ..clipPath(path)
      ..drawRect(
        Rect.fromLTRB(0, size.height * (1 - level), size.width, size.height),
        Paint()..color = ink.withValues(alpha: 0.28),
      )
      ..restore();
  }

  @override
  bool shouldRepaint(_FlowerPainter oldDelegate) =>
      level != oldDelegate.level ||
      color != oldDelegate.color ||
      ink != oldDelegate.ink;
}
