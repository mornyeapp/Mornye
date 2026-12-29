import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/services/music_player_service.dart' show queueEndReached;
import 'package:mornye/theme/app_motion.dart' show MotionPace;
import 'package:mornye/widgets/settings_group.dart'
    show materialRefreshedLayout;

/// Pushes [child], the Next glyph, against an end it cannot pass and lets it
/// back, each time Next finds nothing to go to: the button took the tap, but
/// this is the last song.
///
/// Only the Material style, at every size but TV, following Animation speed;
/// reduced motion keeps the glyph still and leaves the tick. Nothing ticks
/// at rest.
class QueueEndNudge extends StatefulWidget {
  const QueueEndNudge({super.key, required this.child});

  /// How far the glyph gets, toward the end it points at.
  static const double reach = 7;

  final Widget child;

  @override
  State<QueueEndNudge> createState() => _QueueEndNudgeState();
}

class _QueueEndNudgeState extends State<QueueEndNudge>
    with SingleTickerProviderStateMixin {
  // Out at once, held up short, back past rest and still.
  static final _shift = TweenSequence<double>([
    TweenSequenceItem(
      tween: Tween(
        begin: 0.0,
        end: QueueEndNudge.reach,
      ).chain(CurveTween(curve: Curves.easeOutCubic)),
      weight: 26,
    ),
    TweenSequenceItem(
      tween: Tween(
        begin: QueueEndNudge.reach,
        end: -2.0,
      ).chain(CurveTween(curve: Curves.easeInOutCubic)),
      weight: 38,
    ),
    TweenSequenceItem(
      tween: Tween(
        begin: -2.0,
        end: 0.0,
      ).chain(CurveTween(curve: Curves.easeOutCubic)),
      weight: 36,
    ),
  ]);

  late final AnimationController _run;

  @override
  void initState() {
    super.initState();
    _run = AnimationController(vsync: this);
    queueEndReached.addListener(_reached);
  }

  void _reached() {
    if (!mounted ||
        !TickerMode.valuesOf(context).enabled ||
        !materialRefreshedLayout(context)) {
      return;
    }
    HapticFeedback.lightImpact();
    final length = MotionPace.duration(const Duration(milliseconds: 380));
    if (length == Duration.zero || MediaQuery.disableAnimationsOf(context)) {
      return;
    }
    _run
      ..duration = length
      ..forward(from: 0);
  }

  @override
  void dispose() {
    queueEndReached.removeListener(_reached);
    _run.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: _run,
    builder: (context, child) => Transform.translate(
      offset: Offset(_run.isAnimating ? _shift.transform(_run.value) : 0, 0),
      child: child,
    ),
    child: widget.child,
  );
}
