import 'dart:async';
import 'dart:math' as math;

import 'package:audio_service/audio_service.dart';
import 'package:flutter/physics.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/theme/app_motion.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/widgets/player_drag_region.dart';
import 'package:mornye/widgets/repainting_slide_transition.dart';
import 'package:mornye/widgets/settings_group.dart'
    show materialRefreshedLayout;
import 'package:mornye/widgets/swipe_commit_haptic.dart';

/// Shares one horizontal gesture between artwork and metadata. Only the
/// titles translate; artwork, menus and the rest of the player stay anchored.
class PlayerTrackSwipe extends StatefulWidget {
  const PlayerTrackSwipe({
    super.key,
    required this.queue,
    required this.currentIndex,
    required Future<void> Function(MediaItem) this.onSelected,
    required this.child,
  }) : onRelease = null,
       trackId = null;

  /// The titles follow the finger without showing a neighbor and return
  /// to rest on release; [onRelease] decides what the swipe does, from the
  /// drag's travel and its end details, and says whether it skipped. A
  /// skip then lands as an ordinary track change; in the Material style
  /// the old titles wait out where the finger left them and leave from
  /// there. Reduced motion keeps the titles still.
  const PlayerTrackSwipe.follow({
    super.key,
    this.trackId,
    required bool Function(DragEndDetails details, double travel)
    this.onRelease,
    required this.child,
  }) : queue = const [],
       currentIndex = -1,
       onSelected = null;

  /// Travel that commits a [PlayerTrackSwipe.follow] swipe. The titles
  /// follow one to one up to here and with resistance beyond.
  static const followCommitDistance = 48.0;

  final List<MediaItem> queue;
  final int currentIndex;
  final String? trackId;
  String? get _currentId =>
      currentIndex < 0 ? trackId : queue.elementAtOrNull(currentIndex)?.id;
  final Future<void> Function(MediaItem)? onSelected;
  final bool Function(DragEndDetails details, double travel)? onRelease;
  final Widget child;

  @override
  State<PlayerTrackSwipe> createState() => _PlayerTrackSwipeState();
}

class _Neighbor {
  const _Neighbor(this.item, this.side);

  final MediaItem item;
  final double side;
}

class _PlayerTrackSwipeState extends State<PlayerTrackSwipe>
    with SingleTickerProviderStateMixin {
  static const _titleGap = 32.0;

  late final _offset = AnimationController.unbounded(vsync: this)
    ..addListener(_syncNeighbor);
  final _visible = ValueNotifier<_Neighbor?>(null);
  double _width = 240;
  double get _pageExtent => _width + _titleGap;
  double _drag = 0;
  bool _settling = false;
  int _generation = 0;
  Object? _dragOwner;
  Object _trackTarget = Object();

  MediaItem? _neighbor(double direction) {
    if (widget.currentIndex < 0) return null;
    final at = widget.currentIndex + (direction < 0 ? 1 : -1);
    return at >= 0 && at < widget.queue.length ? widget.queue[at] : null;
  }

  // The transform follows every pointer and spring tick. Only the side
  // and the identity of the adjacent item affect which labels to build.
  void _syncNeighbor() {
    final side = _offset.value.sign;
    // The released title can be on its way back because it left the
    // queue. Keep it in place until it slides out of sight.
    if (side != 0 && _dragOwner == null) return;
    final item = side == 0 || _follows ? null : _neighbor(side);
    final shown = _visible.value;
    if (item == null) {
      _visible.value = null;
    } else if (shown?.side != side || !identical(shown?.item, item)) {
      _visible.value = _Neighbor(item, side);
    }
  }

  @override
  void didUpdateWidget(PlayerTrackSwipe oldWidget) {
    super.didUpdateWidget(oldWidget);
    // A replacement item cannot inherit a gesture. After release the old
    // title can still finish handing off to the new one.
    final moved = oldWidget.currentIndex != widget.currentIndex;
    final changed = moved || oldWidget._currentId != widget._currentId;
    if (changed) _trackTarget = Object();
    if (_dragOwner != null && changed) {
      _dragOwner = null;
      _travel = 0;
      _haptic.update(false);
      _reset();
    } else if (moved || (changed && !_follows)) {
      _reset();
    } else if (!_follows && _offset.value != 0) {
      final item = _neighbor(_offset.value);
      final before = _visible.value?.item;
      final removed = _dragOwner != null && before != null && item == null;
      if (removed || (_settling && !identical(before, item))) {
        // Revoke this gesture without snapping to the new queue or
        // committing a different occurrence after release.
        _generation++;
        _dragOwner = null;
        _settling = false;
        _haptic.update(false);
        unawaited(_settle(0, 0));
      } else if (_dragOwner != null) {
        _syncNeighbor();
        // The end of the queue resisted the drag until a neighbor arrived.
        if (before == null && item != null) _drag = _offset.value;
      }
    }
  }

  void _reset() {
    _generation++;
    _settling = false;
    _drag = 0;
    _offset.value = 0;
  }

  bool get _follows => widget.onRelease != null;
  double _travel = 0;

  /// Settled within half a pixel.
  static const _tolerance = Tolerance(distance: 0.5, velocity: 10);

  /// Material's default expressive spatial spring, critically damped so the
  /// titles never pass rest and show the neighbour on the other side.
  static final _materialSpring = SpringDescription.withDampingRatio(
    mass: 1,
    stiffness: Springs.expressiveDefaultSpatial.stiffness,
    ratio: 1,
  );

  /// Moves the titles to [target] on the style's spring (Mornye's standard
  /// one has no bounce either), starting from the [velocity] they had when
  /// the finger let go, in pixels a second. Reduced motion puts them there
  /// at once.
  TickerFuture _settle(double target, double velocity) {
    if (MediaQuery.disableAnimationsOf(context)) {
      _offset.value = target;
      return TickerFuture.complete();
    }
    final spring = context.isMornye
        ? MornyeMotion.standardSpring
        : MotionPace.spring(_materialSpring);
    final offset = _offset.value;
    var start = velocity;
    if (target == 0 && offset != 0 && velocity.sign != offset.sign) {
      // A flick back toward rest is capped where the spring would carry
      // the titles past it.
      final limit = math.sqrt(spring.stiffness / spring.mass) * offset.abs();
      start = velocity.clamp(-limit, limit);
    }
    return _offset.animateWith(
      SpringSimulation(
        spring,
        offset,
        target,
        start,
        tolerance: _tolerance,
        snapToEnd: true,
      ),
    );
  }

  double _followOffset(double drag) {
    if (MediaQuery.disableAnimationsOf(context)) return 0;
    const linear = PlayerTrackSwipe.followCommitDistance;
    final distance = drag.abs();
    final offset = distance <= linear
        ? distance
        : linear + (distance - linear) * 0.35;
    return drag.sign * offset.clamp(0.0, _width);
  }

  /// How fast the titles move for a finger moving at [velocity] at the
  /// current drag: one to one, slower where the drag meets resistance, and
  /// not at all against a stop.
  double _titleVelocity(double velocity) {
    if (velocity == 0 || MediaQuery.disableAnimationsOf(context)) return 0;
    final distance = _drag.abs();
    if (_follows) {
      const linear = PlayerTrackSwipe.followCommitDistance;
      if (distance <= linear) return velocity;
      return linear + (distance - linear) * 0.35 < _width ? velocity * 0.35 : 0;
    }
    if (_neighbor(_drag) != null) {
      return distance < _pageExtent ? velocity : 0;
    }
    final stretch = 1 + distance / _width;
    return velocity * 0.18 / (stretch * stretch);
  }

  void _start(Object owner) {
    // Cover and title are separate hit regions that share one offset.
    if (_settling || _dragOwner != null) return;
    _dragOwner = owner;
    if (_follows) {
      // A new swipe takes over a title that is still returning to rest.
      _travel = 0;
      _dropHold();
    }
    // A swipe that commits runs to its end; one returning to rest is taken
    // over where it is.
    _generation++;
    _offset.stop();
    _drag = _dragFor(_offset.value);
  }

  /// The drag that puts the titles at [offset], so a swipe that takes them
  /// over mid-flight starts where they are drawn.
  double _dragFor(double offset) {
    final distance = offset.abs();
    if (_follows) {
      const linear = PlayerTrackSwipe.followCommitDistance;
      if (distance <= linear) return offset;
      return offset.sign * (linear + (distance - linear) / 0.35);
    }
    if (_neighbor(offset) != null) return offset;
    // The inverse of the resistance in [_update].
    final room = 0.18 - distance / _width;
    return room > 0 ? offset / room : offset;
  }

  void _update(Object owner, DragUpdateDetails details) {
    if (!identical(_dragOwner, owner)) return;
    final delta = details.primaryDelta ?? 0;
    _drag += delta;
    if (_follows) {
      _travel += delta;
      _offset.value = _followOffset(_drag);
    } else {
      _offset.value = _neighbor(_drag) == null
          ? _drag * 0.18 / (1 + _drag.abs() / _width)
          : _drag.clamp(-_pageExtent, _pageExtent);
    }
    _updateHaptic();
  }

  Future<void> _finishFollow(DragEndDetails? details) async {
    final travel = _travel;
    _travel = 0;
    final skipped = details != null && widget.onRelease!(details, travel);
    if (!mounted) return;
    final velocity = _titleVelocity(details?.primaryVelocity ?? 0);
    // A flick back the other way returns the titles as before.
    if (skipped &&
        _shownId != null &&
        (velocity == 0 || velocity.sign == _offset.value.sign) &&
        materialRefreshedLayout(context) &&
        !MediaQuery.disableAnimationsOf(context)) {
      _hold(velocity);
      return;
    }
    final generation = ++_generation;
    try {
      await _settle(0, velocity).orCancel;
    } on TickerCanceled {
      // A new swipe took the titles over.
    } finally {
      if (mounted && generation == _generation) _reset();
    }
  }

  /// The song the titles last built for.
  String? _shownId;

  /// The song whose titles wait out where a skipping swipe left them, until
  /// the next song's titles take their place; null otherwise.
  String? _heldId;

  /// Whether the next song's titles came while [_heldId] waited.
  bool _handedOff = false;
  Timer? _holdTimer;

  /// How far past the finger a held title glides on, at most.
  static const _holdGlide = 32.0;

  /// No next song after this long: the titles return to rest.
  static const _holdWait = Duration(milliseconds: 700);

  /// Long enough for the old titles to have left after the hand-off.
  static const _holdLeave = Duration(milliseconds: 500);

  /// Keeps a skipping swipe's titles out, gliding on a little at the
  /// finger's speed, so the old titles leave from there.
  void _hold(double velocity) {
    _heldId = _shownId;
    _handedOff = false;
    _generation++;
    final offset = _offset.value;
    // As far on as the spring carries the finger's speed without passing
    // its stop, so the titles never turn back toward rest.
    final spring = MotionPace.spring(_materialSpring);
    final rate = math.sqrt(spring.stiffness / spring.mass);
    final room = math.max(0.0, _width - offset.abs());
    final glide = math.min(math.min(velocity.abs() / rate, _holdGlide), room);
    _offset.animateWith(
      SpringSimulation(
        spring,
        offset,
        offset + offset.sign * glide,
        offset.sign * glide * rate,
        tolerance: _tolerance,
        snapToEnd: true,
      ),
    );
    _holdTimer?.cancel();
    _holdTimer = Timer(MotionPace.duration(_holdWait), _returnHeld);
  }

  /// Called as the next song's titles build over held ones.
  void _arrived() {
    if (_heldId == null || _handedOff) return;
    _handedOff = true;
    _holdTimer?.cancel();
    _holdTimer = Timer(MotionPace.duration(_holdLeave), _endHold);
  }

  /// The skip did not land: the titles return to rest as after any swipe.
  Future<void> _returnHeld() async {
    if (!mounted) return;
    _heldId = null;
    final generation = ++_generation;
    try {
      await _settle(0, 0).orCancel;
    } on TickerCanceled {
      // A new swipe took the titles over.
    } finally {
      if (mounted && generation == _generation) _reset();
    }
  }

  /// The old titles have left; the new ones already stand at rest.
  void _endHold() {
    if (!mounted) return;
    _heldId = null;
    _handedOff = false;
    _generation++;
    _offset.stop();
    _reset();
  }

  /// Drops a hold for a new swipe: titles still waiting are taken over
  /// where they are, new ones from rest.
  void _dropHold() {
    if (_heldId == null) return;
    _holdTimer?.cancel();
    if (_handedOff) {
      _offset.stop();
      _offset.value = 0;
    }
    _heldId = null;
    _handedOff = false;
  }

  /// Where the titles of [id] are drawn: new titles over held ones stand at
  /// rest while the held ones wait out.
  double _offsetFor(String id) =>
      _heldId != null && id != _heldId ? 0 : _offset.value;

  Future<void> _finish(Object owner, [DragEndDetails? details]) async {
    if (!mounted || !identical(_dragOwner, owner)) return;
    _dragOwner = null;
    _haptic.update(false);
    if (_follows) return _finishFollow(details);
    if (_settling) return;
    final offset = _offset.value;
    final velocity = details?.primaryVelocity ?? 0;
    final target = _neighbor(offset);
    final commit =
        details != null &&
        target != null &&
        (offset.abs() > _width * 0.25 ||
            (velocity.abs() > 550 && velocity.sign == offset.sign));
    final generation = ++_generation;
    _settling = commit;
    try {
      await _settle(
        commit ? _pageExtent * offset.sign : 0,
        _titleVelocity(velocity),
      ).orCancel;
      if (!mounted || generation != _generation) return;
      if (commit) await widget.onSelected!(target);
    } on TickerCanceled {
      // A new song/queue or closing the player supersedes this gesture.
    } finally {
      if (mounted && generation == _generation) _reset();
    }
  }

  @override
  void dispose() {
    _generation++;
    _holdTimer?.cancel();
    _offset.dispose();
    _visible.dispose();
    super.dispose();
  }

  final _haptic = SwipeCommitHaptic();

  // Ticks each time the titles cross the distance where letting go skips.
  // A follow swipe has no neighbour; its commit point is the travel.
  void _updateHaptic() => _haptic.update(
    _follows
        ? _travel.abs() >= PlayerTrackSwipe.followCommitDistance
        : !_settling &&
              _neighbor(_offset.value) != null &&
              _offset.value.abs() > _width * 0.25,
  );

  @override
  Widget build(BuildContext context) =>
      _SwipeScope(state: this, child: widget.child);
}

class _SwipeScope extends InheritedWidget {
  const _SwipeScope({
    required this.state,
    this.region = false,
    required super.child,
  });

  final _PlayerTrackSwipeState state;
  final bool region;

  @override
  bool updateShouldNotify(_SwipeScope oldWidget) =>
      state != oldWidget.state || region != oldWidget.region;
}

/// Multiple hit regions can drive the same titles without moving their child.
class PlayerTrackSwipeRegion extends StatelessWidget {
  const PlayerTrackSwipeRegion({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final scope = context.dependOnInheritedWidgetOfExactType<_SwipeScope>();
    // The mini player already covers its titles. Competing recognizers here
    // can cancel a swipe that is still running on the very same titles.
    if (scope == null || scope.region) return child;
    final state = scope.state;
    return PlayerDragRegion(
      axis: Axis.horizontal,
      target: () => state._trackTarget,
      behavior: HitTestBehavior.translucent,
      onStart: (_) => state._start(context),
      onUpdate: (details) => state._update(context, details),
      onEnd: (details) => state._finish(context, details),
      onCancel: () => state._finish(context),
      child: _SwipeScope(state: state, region: true, child: child),
    );
  }
}

class PlayerTrackSwipeTitles extends StatelessWidget {
  const PlayerTrackSwipeTitles({
    super.key,
    required this.current,
    required this.builder,
  });

  final MediaItem current;
  final Widget Function(MediaItem item) builder;

  @override
  Widget build(BuildContext context) {
    final state = context
        .dependOnInheritedWidgetOfExactType<_SwipeScope>()
        ?.state;
    if (state == null) return builder(current);
    // The newest titles build last; ones taking over held titles hand off.
    final id = current.id;
    state._shownId = id;
    if (state._heldId != null && id != state._heldId) state._arrived();
    // Folding the navigation bar changes the available width on each frame.
    // The title and artist marquees already handle viewport changes in layout.
    final title = ClipRect(child: builder(current));
    return PlayerTrackSwipeRegion(
      child: LayoutBuilder(
        builder: (context, constraints) {
          final width = constraints.maxWidth;
          state._width = width > 0 ? width : 1;
          final distance = state._follows
              ? state._offset.drive(
                  Animatable<double>.fromCallback((_) => state._offsetFor(id)),
                )
              : state._offset;
          return ClipRect(
            child: RepaintingTranslation(
              direction: AxisDirection.right,
              distance: distance,
              child: ValueListenableBuilder(
                valueListenable: state._visible,
                child: title,
                builder: (context, next, child) => Stack(
                  clipBehavior: Clip.none,
                  children: [
                    child!,
                    if (next != null)
                      Positioned(
                        left: -state._pageExtent * next.side,
                        top: 0,
                        width: width,
                        child: ExcludeSemantics(
                          child: IgnorePointer(
                            child: ClipRect(child: builder(next.item)),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}
