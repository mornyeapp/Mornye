import 'dart:async';
import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/providers/music_player_provider.dart';
import 'package:mornye/routes/now_playing_route.dart';
import 'package:mornye/screens/onboarding/onboarding_motion.dart';
import 'package:mornye/widgets/app_snack_bar.dart';
import 'package:mornye/widgets/player_gesture_regions.dart';
import 'package:mornye/widgets/up_next/up_next_scene.dart';
import 'package:mornye/widgets/up_next/up_next_stage.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Shows a listener who has just opened the player that it folds into its
/// queue: a drawn finger pulls it up a little and lets it go. It shows on
/// the first [most] openings, until the listener has swiped once.
class UpNextHint extends ConsumerStatefulWidget {
  const UpNextHint({super.key, required this.stage, required this.enabled});

  final UpNextStage stage;

  /// False where the page in view has no use for it, as the lyrics.
  final bool enabled;

  @visibleForTesting
  static const memory = 'up_next_hint_shown';
  static const most = 3;

  @override
  ConsumerState<UpNextHint> createState() => _UpNextHintState();
}

class _UpNextHintState extends ConsumerState<UpNextHint>
    with TickerProviderStateMixin {
  /// How far the finger folds the player: the next song's row shows whole.
  static const _reach = .27;

  // In seconds of [_plays].
  static const _length = 4.0;
  static const _touch = .9;
  static const _pull = 1.15;
  static const _held = 1.95;
  static const _letGo = 3.6;

  late final _plays = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 4000),
  )..addListener(_follow);

  /// The finger and the words leave together, whoever ends the hint.
  late final _leaves = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 180),
    value: 1,
  )..addListener(_fade);

  /// Whether the hint holds the player away from its place, where a tap
  /// would land on something else than it seems to.
  final _lifted = ValueNotifier(false);
  double _fold = 0;
  bool _started = false;
  bool _counted = false;
  bool _over = false;
  Animation<double>? _opening;

  double get _time => _plays.value * _length;

  static double _foldAt(double time) =>
      _reach * smooth(segment(time, _pull, _held));

  @override
  void initState() {
    super.initState();
    widget.stage.onSwipedOpen = _learned;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Only an opening shows it, not a player that is simply there.
    final route = NowPlayingRoute.routeOf(context);
    final opening = route is NowPlayingRoute ? route.animation : null;
    if (opening == _opening) return;
    _opening?.removeStatusListener(_opened);
    _opening = opening?..addStatusListener(_opened);
    if (opening != null) _opened(opening.status);
  }

  @override
  void didUpdateWidget(UpNextHint oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.enabled || !_plays.isAnimating) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _end();
    });
  }

  @override
  void dispose() {
    _opening?.removeStatusListener(_opened);
    if (widget.stage.onSwipedOpen == _learned) widget.stage.onSwipedOpen = null;
    _plays.dispose();
    _leaves.dispose();
    _lifted.dispose();
    super.dispose();
  }

  /// A route is laid out once offstage before it opens, and reads as
  /// completed there.
  bool get _isOpen {
    final route = NowPlayingRoute.routeOf(context);
    return route != null &&
        route.isCurrent &&
        !route.offstage &&
        _opening?.status == AnimationStatus.completed;
  }

  void _opened(AnimationStatus status) {
    if (status == AnimationStatus.completed) {
      if (_isOpen) unawaited(_begin());
    } else if (_plays.isAnimating) {
      // The player closes from its own place.
      _end();
      widget.stage.reset();
    }
  }

  Future<void> _begin() async {
    if (_over || !widget.enabled || _plays.isAnimating) return;
    final memory = await SharedPreferences.getInstance();
    if (!mounted || _over || !_free) return;
    if ((memory.getInt(UpNextHint.memory) ?? 0) >= UpNextHint.most) {
      _over = true;
      return;
    }
    setState(() => _started = true);
    unawaited(_plays.forward(from: 0));
  }

  /// Whether the player lies still with a song to show under it. A screen
  /// reader's user finds the queue in More.
  bool get _free {
    final queue = ref.read(playQueueProvider).value;
    final current = ref.read(currentQueueIndexProvider);
    return widget.enabled &&
        !widget.stage.awake.value &&
        _isOpen &&
        !MediaQuery.accessibleNavigationOf(context) &&
        current >= 0 &&
        queue != null &&
        current + 1 < queue.length;
  }

  void _follow() {
    final time = _time;
    if (_over || time < _touch) return;
    final stage = widget.stage;
    if (!_counted) {
      // The song may have changed, or a sheet opened, since the player did.
      if (!_free) return _end();
      _counted = true;
      unawaited(_remember((shown) => shown + 1));
      if (stage.still) {
        // Without motion the words say it alone.
        _over = true;
        _leaves.value = 0;
        _plays.stop();
        showAppSnackBar(context, content: Text(context.l10n.upNextSwipeHint));
        return;
      }
    }
    if (time >= _letGo) return _end();
    final fold = _foldAt(time);
    if (fold > 0) {
      _lifted.value = true;
      stage.pull((_fold - fold) * stage.travel);
      _fold = fold;
    }
    stage.hint = smooth(segment(time, _held - .35, _held));
  }

  /// Lets the player go; a finger on it takes over from here.
  void _end() {
    // After a long frame the clock may have stopped before its last
    // notification. The hint still holds the player and intercepts taps.
    if (_over || !_started) return;
    _over = true;
    _plays.stop();
    if (_lifted.value) widget.stage.release(0);
    _lifted.value = false;
    _words = widget.stage.hint;
    unawaited(_leaves.reverse());
  }

  double _words = 0;

  void _fade() => widget.stage.hint = _words * _leaves.value;

  void _learned() {
    _over = true;
    unawaited(_remember((_) => UpNextHint.most));
  }

  static Future<void> _remember(int Function(int shown) next) async {
    final memory = await SharedPreferences.getInstance();
    final shown = memory.getInt(UpNextHint.memory) ?? 0;
    final value = math.max(shown, next(shown));
    if (value != shown) await memory.setInt(UpNextHint.memory, value);
  }

  @override
  Widget build(BuildContext context) {
    if (!_started) return const SizedBox.shrink();
    final metrics = UpNextMetrics.of(context);
    final scheme = Theme.of(context).colorScheme;
    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: (_) => _end(),
      child: Stack(
        fit: StackFit.expand,
        children: [
          ValueListenableBuilder(
            valueListenable: _lifted,
            // It stays under a finger that came down on it, so the swipe
            // the hint shows also works right on it.
            child: PlayerQueueSwipeRegion(
              onOpenQueue: () {},
              child: const ColoredBox(color: Colors.transparent),
            ),
            builder: (context, lifted, child) =>
                IgnorePointer(ignoring: !lifted, child: child),
          ),
          IgnorePointer(
            child: ExcludeSemantics(
              child: RepaintBoundary(
                child: CustomPaint(
                  painter: _FingerPainter(this, metrics, scheme.onSurface),
                  child: Flow(
                    delegate: _WordsDelegate(widget.stage, metrics),
                    children: [
                      Text(
                        context.l10n.upNextSwipeHint,
                        textAlign: TextAlign.center,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        textScaler: TextScaler.linear(metrics.scale),
                        style: Theme.of(context).textTheme.titleMedium
                            ?.copyWith(color: scheme.onSurface),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// The words between the lifted player and the next song.
class _WordsDelegate extends FlowDelegate {
  _WordsDelegate(this.stage, this.metrics) : super(repaint: stage);

  final UpNextStage stage;
  final UpNextMetrics metrics;

  @override
  BoxConstraints getConstraintsForChild(int i, BoxConstraints constraints) =>
      BoxConstraints(maxWidth: constraints.maxWidth - 2 * 24);

  @override
  void paintChildren(FlowPaintingContext context) {
    if (stage.hint <= 0) return;
    final size = context.getChildSize(0)!;
    final fold = stage.fold;
    final middle = (metrics.footAt(fold) + metrics.listAt(fold)) / 2;
    context.paintChild(
      0,
      opacity: stage.hint,
      transform: Matrix4.translationValues(
        (context.size.width - size.width) / 2,
        middle - size.height / 2,
        0,
      ),
    );
  }

  @override
  bool shouldRepaint(_WordsDelegate old) =>
      stage != old.stage || metrics != old.metrics;

  @override
  bool shouldRelayout(_WordsDelegate old) => metrics != old.metrics;
}

/// A finger that comes down, pulls the player up and lets go, with the way
/// it went behind it.
class _FingerPainter extends CustomPainter {
  _FingerPainter(this.hint, this.metrics, this.color)
    : super(repaint: Listenable.merge([hint._plays, hint._leaves]));

  final _UpNextHintState hint;
  final UpNextMetrics metrics;
  final Color color;

  static const _radius = 22.0;

  @override
  void paint(Canvas canvas, Size size) {
    const touch = _UpNextHintState._touch;
    final down = smooth(segment(hint._time, touch, _UpNextHintState._pull));
    final seen = down * hint._leaves.value;
    if (seen <= 0 || !hint._counted) return;
    final reach = _UpNextHintState._reach;
    final travel = hint.widget.stage.travel;
    // It ends just above the lower edge it holds the player by.
    final y =
        metrics.footAt(reach) - 12 - _radius + (reach - hint._fold) * travel;
    final at = Offset(size.width / 2, y);
    final radius = _radius * (1.3 - .3 * down);
    // The way behind it closes up once it holds still.
    final tail =
        (hint._fold - _UpNextHintState._foldAt(hint._time - .3)) * travel;
    if (tail > 0) {
      final trail = Rect.fromLTRB(
        at.dx - radius,
        y - radius,
        at.dx + radius,
        y + radius + tail,
      );
      canvas.drawRRect(
        RRect.fromRectAndRadius(trail, Radius.circular(radius)),
        Paint()
          ..shader = LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [
              color.withValues(alpha: .2 * seen),
              color.withValues(alpha: 0),
            ],
          ).createShader(trail),
      );
    }
    canvas
      ..drawCircle(
        at,
        radius,
        Paint()..color = color.withValues(alpha: .16 * seen),
      )
      ..drawCircle(
        at,
        radius * .62,
        Paint()..color = color.withValues(alpha: .72 * seen),
      );
  }

  @override
  bool shouldRepaint(_FingerPainter old) =>
      hint != old.hint || metrics != old.metrics || color != old.color;
}
