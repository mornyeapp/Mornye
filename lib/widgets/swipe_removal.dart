import 'package:material_ui/material_ui.dart';
import 'package:mornye/widgets/swipe_commit_haptic.dart';

/// An end-to-start removal shared by downloads and the play queue.
/// Only crossing the threshold changes the action. Its paint follows
/// [Dismissible] for the full drag, release and return.
class SwipeRemoval extends StatefulWidget {
  const SwipeRemoval({
    super.key,
    required this.child,
    required this.background,
    required this.threshold,
    this.enabled = true,
    this.confirmDismiss,
    this.onDismissed,
  });

  final Widget child;
  final Widget Function(Animation<double> progress, bool armed) background;
  final double threshold;
  final bool enabled;
  final ConfirmDismissCallback? confirmDismiss;
  final DismissDirectionCallback? onDismissed;

  @override
  State<SwipeRemoval> createState() => _SwipeRemovalState();
}

class _SwipeRemovalState extends State<SwipeRemoval> {
  final _progress = ValueNotifier(0.0);
  late final _travel = Animation<double>.fromValueListenable(_progress);
  final _armed = ValueNotifier(false);
  final _haptic = SwipeCommitHaptic();
  bool _cancelled = false;

  @override
  void didUpdateWidget(SwipeRemoval oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!widget.enabled) _cancel();
  }

  @override
  void dispose() {
    _armed.dispose();
    _progress.dispose();
    super.dispose();
  }

  // Dismissible can finish an accepted drag after a pointer cancellation.
  // Keep the veto through that animation, even if another tap lands.
  void _cancel() {
    if (_progress.value == 0) return;
    _cancelled = true;
    _armed.value = false;
    _haptic.update(false);
  }

  void _update(DismissUpdateDetails details) {
    _progress.value = details.progress;
    if (details.progress == 0) _cancelled = false;
    final armed = widget.enabled && !_cancelled && details.reached;
    _haptic.update(armed);
    _armed.value = armed;
  }

  Future<bool?> _confirm(DismissDirection direction) {
    if (_cancelled || !widget.enabled) return Future.value(false);
    return widget.confirmDismiss?.call(direction) ?? Future.value(true);
  }

  @override
  Widget build(BuildContext context) => Listener(
    onPointerCancel: (_) => _cancel(),
    child: Dismissible(
      key: const ValueKey('remove'),
      direction: widget.enabled
          ? DismissDirection.endToStart
          : DismissDirection.none,
      dismissThresholds: {DismissDirection.endToStart: widget.threshold},
      onUpdate: _update,
      confirmDismiss: _confirm,
      onDismissed: widget.onDismissed,
      background: ValueListenableBuilder(
        valueListenable: _armed,
        builder: (context, armed, _) => widget.background(_travel, armed),
      ),
      child: widget.child,
    ),
  );
}
