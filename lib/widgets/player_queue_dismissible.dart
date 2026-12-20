import 'package:cupertino_ui/cupertino_ui.dart'
    show CupertinoColors, CupertinoIcons;
import 'package:material_ui/material_ui.dart';
import 'package:flutter/scheduler.dart' show SchedulerBinding;
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/theme/app_motion.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/widgets/app_icon.dart';
import 'package:mornye/widgets/queue_swipe.dart';
import 'package:mornye/widgets/settings_group.dart'
    show materialRefreshedLayout;
import 'package:mornye/widgets/swipe_commit_haptic.dart';
import 'package:mornye/widgets/swipe_glyph.dart';

/// Removing a row affects the queue only, never the song on disk.
///
/// The row swipes toward its start to remove the song. With [playNext] it
/// also swipes toward its end to play a copy of the song next, as song rows
/// swipe to play next ([QueueSwipe]), mirrored right to left.
class PlayerQueueDismissible extends StatefulWidget {
  const PlayerQueueDismissible({
    super.key,
    required this.onRemove,
    required this.child,
    this.enabled = true,
    this.playNext,
    this.materialRadius = const BorderRadius.all(Radius.circular(16)),
  });

  final VoidCallback onRemove;
  final Widget child;

  /// Corners of the row in the Material style, which the strips under a
  /// swipe follow.
  final BorderRadius materialRadius;

  /// False (the current song, a locked queue) turns both swipes off.
  final bool enabled;

  /// The swipe toward the row's end, from [queueEntrySwipe]; null offers
  /// none.
  final QueueSwipeActions? playNext;

  @override
  State<PlayerQueueDismissible> createState() => _PlayerQueueDismissibleState();
}

class _PlayerQueueDismissibleState extends State<PlayerQueueDismissible>
    with SingleTickerProviderStateMixin {
  final _progress = ValueNotifier<double>(0);
  final _swipe = ValueNotifier<DismissUpdateDetails?>(null);
  final _haptic = SwipeCommitHaptic();

  /// Where a Material removal swipe commits: Dismissible's default.
  static const _materialThreshold = 0.4;

  // Closes the row's gap before the song leaves, so the rows below follow
  // instead of jumping. Configured per style and pace when removal runs.
  late final _collapse = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 200),
  );
  late final _heightCurve = CurvedAnimation(
    parent: _collapse,
    curve: Easing.standardAccelerate,
  );
  late final _height = Tween<double>(begin: 1, end: 0).animate(_heightCurve);

  @override
  void dispose() {
    _heightCurve.dispose();
    _collapse.dispose();
    _progress.dispose();
    _swipe.dispose();
    super.dispose();
  }

  // The row never stays dismissed in the tree: Dismissible only ever hears
  // false, so a row the queue keeps (it became the playing song, or a
  // remote queue answers late) slides back. The service resolves the entry
  // by identity, and a row whose song left the queue during the collapse is
  // disposed before it can remove anything.
  Future<bool> _confirmRemove() async {
    if (!MediaQuery.disableAnimationsOf(context)) {
      if (context.isMornye) {
        final motion = MornyeMotion.fast;
        _collapse.duration = motion.duration;
        _heightCurve.curve = motion.curve;
      } else {
        _collapse.duration = MotionPace.duration(
          const Duration(milliseconds: 200),
        );
        _heightCurve.curve = Easing.standardAccelerate;
      }
      try {
        await _collapse.forward().orCancel;
      } on TickerCanceled {
        return false;
      }
      if (!mounted) return false;
      if (!widget.enabled) {
        _collapse.reverse();
        return false;
      }
    }
    widget.onRemove();
    // A removed row leaves the list on the queue's next rebuild.
    await SchedulerBinding.instance.endOfFrame;
    if (mounted) await SchedulerBinding.instance.endOfFrame;
    if (mounted) _collapse.reverse();
    return false;
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: _height,
    builder: (context, child) => ClipRect(
      clipBehavior: _collapse.isDismissed ? Clip.none : Clip.hardEdge,
      child: Align(heightFactor: _height.value, widthFactor: 1, child: child),
    ),
    child: _buildDismissible(context),
  );

  Widget _buildDismissible(BuildContext context) => Dismissible(
    key: const ValueKey('queue-dismiss'),
    direction: widget.enabled
        ? DismissDirection.endToStart
        : DismissDirection.none,
    dismissThresholds: context.isMornye
        ? const {DismissDirection.endToStart: 0.5}
        : const {},
    onUpdate: (details) {
      _haptic.update(details.reached);
      if (context.isMornye) {
        _progress.value = details.progress;
      } else if (materialRefreshedLayout(context)) {
        _swipe.value = details;
      }
    },
    confirmDismiss: (_) => _confirmRemove(),
    background: context.isMornye
        ? _buildMornyeBackground(context)
        : materialRefreshedLayout(context)
        ? ValueListenableBuilder(
            valueListenable: _swipe,
            builder: (context, swipe, _) => _buildMaterialBackground(
              context,
              reached: swipe?.reached ?? false,
              progress: swipe?.progress ?? 0,
            ),
          )
        : Container(
            alignment: AlignmentDirectional.centerEnd,
            padding: const EdgeInsets.symmetric(horizontal: 20),
            decoration: BoxDecoration(
              color: Theme.of(context).colorScheme.error,
              borderRadius: widget.materialRadius,
            ),
            child: AppIcon(
              Icons.delete_outline,
              color: Theme.of(context).colorScheme.onError,
              semanticLabel: MaterialLocalizations.of(
                context,
              ).deleteButtonTooltip,
            ),
          ),
    child: _withPlayNext(context, widget.child),
  );

  /// Inside the row, so its recognizer sees a drag first: it takes the
  /// swipe toward the end and leaves the one toward the start to removal.
  Widget _withPlayNext(BuildContext context, Widget row) {
    final actions = widget.playNext;
    if (actions == null) return row;
    return QueueSwipe(
      actions: actions,
      enabled: widget.enabled,
      // Matches the row's corners, as the removal strip does.
      borderRadius: context.isMornye
          ? BorderRadius.circular(12)
          : widget.materialRadius,
      // One node, so screen readers find Play next on the row itself.
      child: MergeSemantics(
        child: Stack(
          children: [
            const Positioned.fill(child: QueueSwipeSemantics()),
            row,
          ],
        ),
      ),
    );
  }

  /// The removal strip of the refreshed Material look: tonal while the swipe
  /// is short of removing, deep once letting go would remove, the glyph
  /// growing with the swipe, as a Library row's removal.
  Widget _buildMaterialBackground(
    BuildContext context, {
    required bool reached,
    required double progress,
  }) {
    final colorScheme = Theme.of(context).colorScheme;
    final tint = AppMotion.effectsFast(
      context,
      const AppMotionSpec(Duration(milliseconds: 150), Curves.linear),
    );
    final scale = MediaQuery.disableAnimationsOf(context)
        ? 1.0
        : 0.7 + 0.45 * (progress / _materialThreshold).clamp(0.0, 1.0);
    return AnimatedContainer(
      duration: tint.duration,
      curve: tint.curve,
      alignment: AlignmentDirectional.centerEnd,
      padding: const EdgeInsets.symmetric(horizontal: 20),
      decoration: BoxDecoration(
        color: reached ? colorScheme.error : colorScheme.errorContainer,
        borderRadius: widget.materialRadius,
      ),
      child: SwipeGlyph(
        scale: scale,
        armed: reached,
        child: AppIcon(
          Icons.delete_outline,
          color: reached ? colorScheme.onError : colorScheme.onErrorContainer,
          semanticLabel: MaterialLocalizations.of(context).deleteButtonTooltip,
        ),
      ),
    );
  }

  Widget _buildMornyeBackground(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      color: CupertinoColors.systemRed.resolveFrom(context),
      borderRadius: BorderRadius.circular(12),
    ),
    child: LayoutBuilder(
      builder: (context, constraints) => ValueListenableBuilder<double>(
        valueListenable: _progress,
        child: Icon(
          CupertinoIcons.trash,
          color: Colors.white,
          size: 24,
          semanticLabel: context.l10n.dialogRemove,
        ),
        builder: (context, progress, icon) {
          final revealedWidth = constraints.maxWidth * progress;
          // Center in the revealed area first, then follow the song's edge.
          // Dismissible drives this during dragging, completion and reversal.
          final follow = Curves.easeOut.transform(
            ((progress - 0.5) / 0.25).clamp(0.0, 1.0),
          );
          final center = revealedWidth / 2;
          final inset = center + (center - 36).clamp(0.0, center) * follow;
          return Stack(
            children: [
              PositionedDirectional(
                end: inset - 12,
                top: 0,
                bottom: 0,
                child: icon!,
              ),
            ],
          );
        },
      ),
    ),
  );
}
