import 'package:audio_service/audio_service.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/providers/music_player_provider.dart';
import 'package:mornye/theme/app_motion.dart';
import 'package:mornye/widgets/motion/step_swap.dart';
import 'package:mornye/widgets/settings_group.dart' show materialPhoneLayout;

/// Timing for a track change the app started (a skip button, a headset key,
/// autoplay): an opacity crossfade that never moves or overshoots. Each
/// style uses its effects spring, and reduced motion cuts.
AppMotionSpec playerTrackChangeMotion(BuildContext context) {
  if (MediaQuery.disableAnimationsOf(context)) {
    return const AppMotionSpec(Duration.zero, Curves.linear);
  }
  return AppMotion.effects(
    context,
    const AppMotionSpec(Duration(milliseconds: 200), Curves.easeInOut),
  );
}

/// Where the playing track stands in its queue, for a title change to
/// step toward.
@immutable
class PlayerTrackPlace {
  const PlayerTrackPlace(this.queue, this.index);

  final List<MediaItem> queue;
  final int index;

  String? _idAt(int index) =>
      index >= 0 && index < queue.length ? queue[index].id : null;

  /// 1 when [to] is the song after [from], -1 the song before, 0 when it
  /// cannot tell, as for a new queue.
  static int stepBetween(PlayerTrackPlace? from, PlayerTrackPlace? to) {
    if (from == null || to == null || from.index < 0 || to.index < 0) {
      return 0;
    }
    final fromId = from._idAt(from.index);
    final toId = to._idAt(to.index);
    if (fromId == null || toId == null || fromId == toId) return 0;
    // The same queue: its order says, and repeat all wraps to the start.
    final length = to.queue.length;
    if (identical(from.queue, to.queue) ||
        (from.queue.length == length && to._idAt(from.index) == fromId)) {
      if (length > 2 && from.index == length - 1 && to.index == 0) return 1;
      if (length > 2 && from.index == 0 && to.index == length - 1) return -1;
      // Of two songs, back to the first is Previous or a wrap: no telling.
      if (length == 2 && to.index < from.index) return 0;
      return (to.index - from.index).sign;
    }
    // A changed queue, as Autoplay adding songs: only a neighbour tells.
    if (to._idAt(to.index - 1) == fromId) return 1;
    if (to._idAt(to.index + 1) == fromId) return -1;
    return 0;
  }
}

/// [PlayerTrackCrossfade] that knows the queue: on a Material phone a new
/// title comes from where its song stands, after or before the last one.
class QueuedTrackCrossfade extends ConsumerWidget {
  const QueuedTrackCrossfade({
    super.key,
    required this.trackKey,
    required this.child,
    this.alignment = AlignmentDirectional.centerStart,
    this.clip = false,
  });

  final Object? trackKey;
  final AlignmentGeometry alignment;
  final Widget child;

  /// See [PlayerTrackCrossfade.clip].
  final bool clip;

  @override
  Widget build(BuildContext context, WidgetRef ref) => PlayerTrackCrossfade(
    trackKey: trackKey,
    alignment: alignment,
    clip: clip,
    place: PlayerTrackPlace(
      ref.watch(playQueueProvider).value ?? const [],
      ref.watch(currentQueueIndexProvider),
    ),
    child: child,
  );
}

/// Fades the title and artist lines through when [trackKey] changes: the old
/// lines fade out before the new ones fade in, so rapid skips never stack
/// two readable titles. The lines stay stacked at [alignment] and keep the
/// parent's constraints, so the layout around them does not move.
///
/// With a [place] on a Material phone the lines step instead: a song after
/// the last comes in from the end of the line as the old title leaves
/// toward its start, a song before from the start.
class PlayerTrackCrossfade extends StatefulWidget {
  const PlayerTrackCrossfade({
    super.key,
    required this.trackKey,
    required this.child,
    this.alignment = AlignmentDirectional.centerStart,
    this.place,
    this.clip = false,
  });

  final Object? trackKey;
  final AlignmentGeometry alignment;
  final Widget child;

  /// Where the track stands in its queue; see [QueuedTrackCrossfade].
  final PlayerTrackPlace? place;

  /// Cuts a step at the box's sides, for lines between a cover and buttons.
  final bool clip;

  @override
  State<PlayerTrackCrossfade> createState() => _PlayerTrackCrossfadeState();
}

class _PlayerTrackCrossfadeState extends State<PlayerTrackCrossfade> {
  /// Whether the lines showed when they last checked. Lines that change
  /// while hidden, as under the full player, or in the frame they show
  /// again, replace the old ones without a fade.
  bool _onScreen = false;
  int _swaps = 0;

  /// Which way the last change went, for [StepSwap].
  int _step = 0;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _onScreen = TickerMode.valuesOf(context).enabled;
  }

  @override
  void didUpdateWidget(PlayerTrackCrossfade oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.trackKey == oldWidget.trackKey) return;
    if (!_onScreen) _swaps++;
    _step = PlayerTrackPlace.stepBetween(oldWidget.place, widget.place);
  }

  @override
  Widget build(BuildContext context) {
    if (widget.place != null && materialPhoneLayout(context)) {
      return StepSwap(
        value: widget.trackKey,
        step: _step,
        axis: Axis.horizontal,
        alignment: widget.alignment,
        clip: widget.clip,
        child: widget.child,
      );
    }
    final motion = playerTrackChangeMotion(context);
    final alignment = widget.alignment;
    // Each half runs its curve: the outgoing lines fade out on the leaving
    // curve over the first half, and the incoming ones fade in over the second.
    return AnimatedSwitcher(
      // A new switcher starts on the new lines, with nothing to fade from.
      key: ValueKey(_swaps),
      duration: motion.duration,
      switchInCurve: Interval(0.5, 1, curve: motion.curve),
      switchOutCurve: Interval(0.5, 1, curve: motion.leaving),
      transitionBuilder: (child, animation) =>
          FadeTransition(opacity: animation, child: child),
      layoutBuilder: (current, previous) => Stack(
        alignment: alignment,
        fit: StackFit.passthrough,
        children: [...previous, ?current],
      ),
      child: KeyedSubtree(key: ValueKey(widget.trackKey), child: widget.child),
    );
  }
}
