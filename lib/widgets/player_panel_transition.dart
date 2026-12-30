import 'package:material_ui/material_ui.dart';
import 'package:mornye/theme/app_motion.dart';
import 'package:mornye/theme/material_motion.dart';

/// A player panel moves from its visible position, even on a quick reversal.
/// Disabling motion during a trip lands it immediately, without replacing
/// the subtree that owns the picture, playback controls or lyrics.
class PlayerPanelTransition extends StatefulWidget {
  const PlayerPanelTransition({
    super.key,
    required this.open,
    required this.motion,
    required this.builder,
  });

  /// For a changing layout or mask. Keep the content below it mounted.
  factory PlayerPanelTransition.sampled({
    Key? key,
    required bool open,
    required AppMotionSpec motion,
    required ValueWidgetBuilder<double> builder,
    Widget? child,
  }) => PlayerPanelTransition(
    key: key,
    open: open,
    motion: motion,
    builder: (context, progress) => AnimatedBuilder(
      animation: progress,
      builder: (context, child) => builder(context, progress.value, child),
      child: child,
    ),
  );

  final bool open;
  final AppMotionSpec motion;

  /// Listen in layout or paint when only the position or opacity changes.
  final Widget Function(BuildContext, Animation<double>) builder;

  @override
  State<PlayerPanelTransition> createState() => _PlayerPanelTransitionState();
}

class _PlayerPanelTransitionState extends State<PlayerPanelTransition>
    with SingleTickerProviderStateMixin {
  double get _target => widget.open ? 1 : 0;
  late final _progress = AnimationController(
    value: _target,
    vsync: SteadyStartTicks(
      this,
      smoothGaps: true,
      catchUpAfter: SteadyStartTicks.holdLimit,
    ),
  );

  bool get _moves =>
      widget.motion.duration != Duration.zero &&
      !MaterialMotionScope.reduced(context) &&
      TickerMode.valuesOf(context).enabled;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_moves && _progress.isAnimating) _progress.value = _target;
  }

  @override
  void didUpdateWidget(PlayerPanelTransition oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!_moves) {
      if (_progress.isAnimating || _progress.value != _target) {
        _progress.value = _target;
      }
    } else if (oldWidget.open != widget.open) {
      _progress.animateTo(
        _target,
        duration: widget.motion.duration,
        curve: widget.motion.curve,
      );
    }
  }

  @override
  void dispose() {
    _progress.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.builder(context, _progress.view);
}
