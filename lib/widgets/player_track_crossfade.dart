import 'package:audio_service/audio_service.dart';
import 'package:flutter/rendering.dart'
    show BoxHitTestResult, RenderAnimatedOpacity;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/providers/music_player_provider.dart';
import 'package:mornye/theme/app_motion.dart';
import 'package:mornye/theme/material_motion.dart';
import 'package:mornye/widgets/motion/step_swap.dart';
import 'package:mornye/widgets/settings_group.dart' show materialPhoneLayout;
import 'package:mornye/widgets/transition_tap_guard.dart';

/// Timing for a track change the app started (a skip button, a headset key,
/// autoplay): an opacity crossfade that never moves or overshoots. Each
/// style uses its effects spring, and reduced motion cuts.
AppMotionSpec playerTrackChangeMotion(BuildContext context) {
  if (MaterialMotionScope.reduced(context)) {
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

class _PlayerTrackCrossfadeState extends State<PlayerTrackCrossfade>
    with SingleTickerProviderStateMixin {
  /// Whether the lines showed when they last checked. Lines that change
  /// while hidden, as under the full player, or in the frame they show
  /// again, replace the old ones without a fade.
  bool _onScreen = false;
  int _swaps = 0;

  /// Which way the last change went, for [StepSwap].
  int _step = 0;
  bool get _steps => widget.place != null && materialPhoneLayout(context);

  AnimationController? _clock;
  PlayerTrackCrossfade? _previous;
  Animation<double> _incoming = kAlwaysCompleteAnimation;
  Animation<double> _outgoing = kAlwaysDismissedAnimation;

  void _settle() {
    _clock?.stop();
    _previous = null;
    _incoming = kAlwaysCompleteAnimation;
    _outgoing = kAlwaysDismissedAnimation;
  }

  void _status(AnimationStatus status) {
    if (status == AnimationStatus.completed) setState(_settle);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _onScreen = TickerMode.valuesOf(context).enabled;
    if (!_onScreen || _steps || MaterialMotionScope.reduced(context)) {
      _settle();
    }
  }

  @override
  void didUpdateWidget(PlayerTrackCrossfade oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.trackKey == oldWidget.trackKey) return;
    if (!_onScreen) _swaps++;
    _step = PlayerTrackPlace.stepBetween(oldWidget.place, widget.place);
    if (_steps ||
        !_onScreen ||
        !TickerMode.valuesOf(context).enabled ||
        MaterialMotionScope.reduced(context)) {
      _settle();
      return;
    }

    // Only one title is ever visible. Before the midpoint, replace the
    // waiting title without starting another fade or extending the wait.
    final previous = _previous;
    final returning = previous != null && previous.trackKey == widget.trackKey;
    if (!returning && previous != null && _incoming.value == 0) return;

    final start = returning ? _outgoing.value : 0.0;
    if (start == 1) {
      _settle();
      return;
    }
    final seen = _incoming.value;
    final motion = playerTrackChangeMotion(context);
    final clock = _clock ??= AnimationController(
      vsync: SteadyStartTicks(this, smoothGaps: true),
    )..addStatusListener(_status);
    clock.duration = motion.duration;
    _previous = seen > 0 ? oldWidget : null;
    _outgoing = Tween<double>(begin: 1, end: 0).animate(
      clock.drive(CurveTween(curve: Interval(0, .5, curve: motion.curve))),
    );
    _incoming = Tween<double>(begin: start, end: 1).animate(
      clock.drive(CurveTween(curve: Interval(.5, 1, curve: motion.curve))),
    );
    // A title partway in is already partway out. Pick up its opacity on
    // the leaving curve, so it doesn't spend a full half fading from dim.
    clock.forward(from: .5 * curveTimeFor(motion.curve, 1 - seen));
  }

  @override
  void dispose() {
    _clock?.dispose();
    super.dispose();
  }

  Widget _title(PlayerTrackCrossfade track, Animation<double> opacity) {
    final leaving = identical(track, _previous);
    return ExcludeFocus(
      key: ValueKey(track.trackKey),
      excluding: leaving,
      child: TransitionTapGuard(
        ignoring: leaving,
        child: _TitleFade(opacity: opacity, child: track.child),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_steps) {
      return StepSwap(
        key: ValueKey(_swaps),
        value: widget.trackKey,
        step: _step,
        axis: Axis.horizontal,
        alignment: widget.alignment,
        clip: widget.clip,
        child: widget.child,
      );
    }
    return Stack(
      alignment: widget.alignment,
      fit: StackFit.passthrough,
      children: [
        if (_previous case final previous?) _title(previous, _outgoing),
        _title(widget, _incoming),
      ],
    );
  }
}

// A transparent replacement should not take taps meant for the departing
// song. Check the painted opacity at contact without rebuilding every tick.
class _TitleFade extends FadeTransition {
  const _TitleFade({required super.opacity, required super.child})
    : super(alwaysIncludeSemantics: true);

  @override
  RenderAnimatedOpacity createRenderObject(BuildContext context) =>
      _TitleOpacity(opacity: opacity);
}

class _TitleOpacity extends RenderAnimatedOpacity {
  _TitleOpacity({required super.opacity}) : super(alwaysIncludeSemantics: true);

  @override
  bool hitTest(BoxHitTestResult result, {required Offset position}) =>
      (opacity.value * 255).round() > 0 &&
      super.hitTest(result, position: position);
}
