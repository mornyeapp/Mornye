import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/theme/app_motion.dart';
import 'package:mornye/widgets/player_kinds/player_kind_state.dart';
import 'package:mornye/widgets/sleep_timer/sleep_flower.dart';

/// Darkens the player over the sleep timer's last minute and after it paused
/// the music, until a touch: whoever touches it is awake.
class SleepTimerDim extends ConsumerStatefulWidget {
  const SleepTimerDim({super.key, required this.child});

  final Widget child;

  /// The most black laid over the player.
  static const deepest = .6;

  @override
  ConsumerState<SleepTimerDim> createState() => _SleepTimerDimState();
}

class _SleepTimerDimState extends ConsumerState<SleepTimerDim> {
  /// Whether this page saw the timer pause the music. One opened later, as
  /// in the morning, stays bright.
  bool _asleep = false;
  bool _touched = false;
  late final AppLifecycleListener _lifecycle;

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(onShow: _wake);
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    super.dispose();
  }

  void _wake() {
    if (_touched || _dark() == 0) return;
    setState(() => _touched = true);
  }

  double _dark() {
    if (_asleep) return SleepTimerDim.deepest;
    final left = ref.read(playerSleepLeftProvider);
    if (left == null || left >= const Duration(minutes: 1)) return 0;
    return SleepTimerDim.deepest * (1 - left.inSeconds / 60);
  }

  @override
  Widget build(BuildContext context) {
    if (!sleepFlowerLayout(context)) return widget.child;
    ref
      ..listen(playerPausedBySleepProvider, (before, paused) {
        setState(() {
          _asleep = paused && before == false;
          _touched = false;
        });
      })
      // More time, or another timer: its own last minute dims again.
      ..listen(playerSleepEndProvider, (_, end) {
        if (end != null && _touched) setState(() => _touched = false);
      });
    // Rebuilds only while the last minute runs.
    ref.watch(
      playerSleepLeftProvider.select(
        (left) => left != null && left < const Duration(minutes: 1)
            ? left.inSeconds
            : -1,
      ),
    );
    final motion = AppMotion.effects(
      context,
      const AppMotionSpec(Duration.zero, Curves.linear),
    );
    return Stack(
      fit: StackFit.passthrough,
      children: [
        Listener(
          behavior: HitTestBehavior.translucent,
          onPointerDown: (_) => _wake(),
          child: widget.child,
        ),
        Positioned.fill(
          child: IgnorePointer(
            child: TweenAnimationBuilder<double>(
              tween: Tween(end: _touched ? 0 : _dark()),
              // The end of a song has no last minute before it, so the dark
              // comes slowly.
              duration: _asleep && !_touched && motion.duration > Duration.zero
                  ? MotionPace.duration(const Duration(milliseconds: 1600))
                  : motion.duration,
              curve: motion.curve,
              builder: (context, dark, _) => dark < .002
                  ? const SizedBox.shrink()
                  : ColoredBox(
                      key: const ValueKey('sleep-timer-dim'),
                      color: Colors.black.withValues(alpha: dark.clamp(0, 1)),
                    ),
            ),
          ),
        ),
      ],
    );
  }
}
