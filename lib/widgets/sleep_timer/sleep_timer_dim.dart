import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/theme/app_motion.dart';
import 'package:mornye/widgets/player_kinds/player_kind_state.dart';
import 'package:mornye/widgets/sleep_timer/sleep_flower.dart';

/// Darkens the player over the sleep timer's last minute and after it paused
/// the music, until a touch: whoever touches it is awake.
class SleepTimerDim extends ConsumerStatefulWidget {
  const SleepTimerDim({super.key, required this.child}) : bar = false;

  /// Over a computer's player bar alone. The rest of the window stays
  /// bright, so it goes less dark, and a pointer over it wakes it too.
  const SleepTimerDim.bar({super.key, required this.child}) : bar = true;

  final Widget child;
  final bool bar;

  /// The most black laid over the player.
  static const deepest = .6;

  /// The bar's, and what stays of it once the music has paused.
  static const barDeepest = .56;
  static const barAsleep = .3;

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
    if (_asleep) {
      return widget.bar ? SleepTimerDim.barAsleep : SleepTimerDim.deepest;
    }
    final left = ref.read(playerSleepLeftProvider);
    if (left == null || left >= const Duration(minutes: 1)) return 0;
    final deepest = widget.bar
        ? SleepTimerDim.barDeepest
        : SleepTimerDim.deepest;
    return deepest * (1 - left.inSeconds / 60);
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
          onPointerHover: widget.bar ? (_) => _wake() : null,
          child: widget.child,
        ),
        Positioned.fill(
          child: IgnorePointer(
            child: AnimatedOpacity(
              key: const ValueKey('sleep-timer-dim'),
              opacity: _touched ? 0 : _dark(),
              // The end of a song has no last minute before it, so the dark
              // comes slowly.
              duration: _asleep && !_touched && motion.duration > Duration.zero
                  ? MotionPace.duration(const Duration(milliseconds: 1600))
                  : motion.duration,
              curve: motion.curve,
              child: const ColoredBox(color: Colors.black),
            ),
          ),
        ),
      ],
    );
  }
}
