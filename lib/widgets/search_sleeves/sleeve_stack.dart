import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/screens/onboarding/onboarding_motion.dart'
    show StageSpring;
import 'package:mornye/theme/app_motion.dart';
import 'package:mornye/theme/material_motion.dart';
import 'package:mornye/widgets/motion/rolling_count_text.dart';

/// The round corners of a sleeve's leading edge.
const double sleeveCorner = 32;

/// How far a sleeve runs on under the next one, whose corners show it.
const double _tail = sleeveCorner + 4;

/// The same while sleeves move, when more of one can show for a moment.
const double _looseTail = 240;

/// The last sleeve has nothing over it and runs on to the end of the pane.
const double _lastTail = 1200;

/// How far a stroke pulls a sleeve to the side.
const double _nudged = 26;

/// How one sleeve stands now: how far it is open, and how far it is from its
/// place. Its face only listens for changes in how much is open.
class SleevePose extends ChangeNotifier {
  final open = StageSpring(0, stiffness: 170, damping: .82);

  /// Towards the side, while the sleeve is among those a stroke has taken.
  final nudge = StageSpring(0, stiffness: 260, damping: .7);

  /// Along the stack, from its place.
  final shift = StageSpring(0, stiffness: 150, damping: .86);

  /// Seconds before [shift] starts.
  double _wait = 0;
  final _picked = ValueNotifier(false);

  /// Whether the running stroke has taken it.
  bool get picked => _picked.value;
  ValueListenable<bool> get selection => _picked;

  bool get _resting => _wait <= 0 && nudge.isResting && shift.isResting;

  // The clipper of every attached box listens, including the boxes the
  // viewport has laid out ahead of the visible rows.
  bool get _unused => !hasListeners && open.value == 0;

  void _step(double seconds) {
    nudge.step(seconds);
    if (_wait > 0) {
      _wait -= seconds;
    } else {
      shift.step(seconds);
    }
    _snap(nudge);
    _snap(shift);
  }

  static void _snap(StageSpring spring) {
    if ((spring.value - spring.target).abs() < .1 &&
        spring.velocity.abs() < 2) {
      spring.jump(spring.target);
    }
  }

  void _settle() {
    _wait = 0;
    nudge.jump(nudge.target);
    shift.jump(shift.target);
  }

  void _changed() => notifyListeners();

  @override
  void dispose() {
    _picked.dispose();
    super.dispose();
  }
}

/// Most sleeves have exactly the closed extent. Keep just the exceptions,
/// including any sleeve still closing after a quick change of selection.
/// The sliver, the stroke and the entrance all use the same offsets.
class _SleeveLayout extends ChangeNotifier {
  _SleeveLayout(this.ids, this.closed, this.opened);

  List<Object> ids;
  double closed;
  final StageSpring opened;
  final poses = <Object, SleevePose>{};
  final _varying = <int, SleevePose>{};
  final shifts = ValueNotifier(0);
  Map<Object, int>? _indices;

  int? indexOf(Object id) =>
      (_indices ??= {for (var i = 0; i < ids.length; i++) ids[i]: i})[id];

  SleevePose pose(Object id) => poses.putIfAbsent(id, SleevePose.new);

  SleevePose? at(int index) => index < ids.length ? poses[ids[index]] : null;

  void resize(double extent) {
    closed = extent;
    notifyListeners();
  }

  void shifted({required bool settled}) {
    // Paint the entrance without laying the list out on every tick. Once
    // settled, measure the scroll edges of any download waves in place.
    if (settled) {
      notifyListeners();
    } else {
      shifts.value++;
    }
  }

  void replace(List<Object> next, double extent) {
    final before = ids;
    ids = next;
    _indices = null;
    final kept = {
      for (final entry in _varying.entries)
        ?indexOf(before[entry.key]): entry.value,
    };
    _varying
      ..clear()
      ..addAll(kept);
    resize(extent);
  }

  void aim(int? open, {bool jump = false}) {
    if (open != null && open >= 0 && open < ids.length) {
      _varying[open] = pose(ids[open]);
    }
    for (final entry in _varying.entries) {
      final spring = entry.value.open;
      spring.target = entry.key == open ? 1 : 0;
      if (jump && !spring.isResting) {
        spring.jump(spring.target);
        entry.value._changed();
      }
    }
    // An open request reversed before its first tick is already at zero.
    _dropClosed();
  }

  void _dropClosed() => _varying.removeWhere(
    (_, pose) => pose.open.value == 0 && pose.open.isResting,
  );

  bool get moving =>
      !opened.isResting || _varying.values.any((pose) => !pose.open.isResting);

  void step(double seconds) {
    if (!moving) return;
    final resizing = !opened.isResting;
    opened.step(seconds);
    for (final pose in _varying.values) {
      if (!resizing && pose.open.isResting) continue;
      pose.open.step(seconds);
      pose._changed();
    }
    _dropClosed();
    notifyListeners();
  }

  double _extent(SleevePose pose) =>
      math.max(1, closed + (opened.value - closed) * pose.open.value);

  double? extentOf(int index, SliverLayoutDimensions _) {
    if (index >= ids.length) return null;
    final pose = _varying[index];
    return pose == null ? closed : _extent(pose);
  }

  double start(int index) {
    var at = closed * index;
    for (final entry in _varying.entries) {
      if (entry.key < index) at += _extent(entry.value) - closed;
    }
    return at;
  }

  /// At a boundary the sliver keeps the preceding sleeve for its shadow.
  /// A stroke instead takes the sleeve that starts under the finger.
  int indexAt(double offset, {bool preceding = false}) {
    var low = 0;
    var high = ids.length - 1;
    while (low < high) {
      final mid = (low + high) ~/ 2;
      final end = start(mid + 1);
      if (preceding ? end < offset : end <= offset) {
        low = mid + 1;
      } else {
        high = mid;
      }
    }
    return low;
  }

  @override
  void dispose() {
    for (final pose in poses.values) {
      pose.dispose();
    }
    shifts.dispose();
    super.dispose();
  }
}

/// What a sleeve's face needs to know of the stack it stands in.
class SleeveView {
  const SleeveView._({
    required this.pose,
    required this.axis,
    required this.closed,
    required this.face,
    required this.last,
    required this.end,
    required StageSpring opened,
  }) : _opened = opened;

  final SleevePose pose;

  /// The way the stack runs: down a phone, across a wide pane.
  final Axis axis;

  /// How much of a closed sleeve shows.
  final double closed;

  /// How long the face is laid out along [axis], most of it under the next
  /// sleeve.
  final double face;
  final bool last;

  /// How far the last one shows past its extent.
  final double end;
  final StageSpring _opened;

  /// 0 closed, 1 open.
  double get open => pose.open.value.clamp(0, 1).toDouble();

  /// How much of an open sleeve shows now.
  double get opened => _opened.value;

  /// How much of the sleeve shows now.
  double get extent =>
      math.max(1, closed + (_opened.value - closed) * pose.open.value);
}

/// Sleeves that stand behind each other, each showing the edge that names it.
/// One can be open, and shows its whole face.
///
/// The one at the leading edge waits there while the others slide over it.
/// A finger that holds a sleeve and slides on takes several in one stroke; a
/// mouse takes them by dragging.
class SleeveStack extends StatefulWidget {
  const SleeveStack({
    super.key,
    required this.ids,
    required this.itemBuilder,
    required this.closed,
    this.opened,
    this.fullOpened,
    this.open,
    this.batch,
    this.axis = Axis.vertical,
    this.canPick,
    this.onPicked,
    this.onHeld,
    this.controller,
    this.physics,
    this.endInset = 0,
    this.lastTail,
  });

  /// One for each sleeve, in order.
  final List<Object> ids;

  final Widget Function(BuildContext context, int index, SleeveView view)
  itemBuilder;

  final double closed;

  /// How much of the open sleeve shows, or [closed] when none opens.
  final double? opened;

  /// The most [opened] grows to when the pane has its full room.
  final double? fullOpened;

  /// The index of the open sleeve.
  final int? open;

  /// Names the answer the sleeves belong to. A new one starts at the first
  /// sleeve again.
  final Object? batch;
  final Axis axis;

  /// Whether a stroke can take the sleeve at an index.
  final bool Function(int index)? canPick;

  /// The sleeves a stroke took. Null turns strokes off.
  final ValueChanged<List<int>>? onPicked;

  /// A sleeve that was held and let go without a stroke.
  final void Function(int index, Offset globalPosition)? onHeld;

  final ScrollController? controller;
  final ScrollPhysics? physics;

  /// What covers the end of the pane, such as the navigation bar.
  final double endInset;

  /// How far the last sleeve of a column runs on before it ends in round
  /// corners. Null fills the pane with it.
  final double? lastTail;

  @override
  State<SleeveStack> createState() => _SleeveStackState();
}

class _Stroke {
  _Stroke(this.from, this.at) : start = at, to = from;

  final int from;
  final Offset start;
  int to;
  Offset at;
  bool slid = false;
  final taken = <int, SleevePose>{};
}

class _SleeveStackState extends State<SleeveStack>
    with SingleTickerProviderStateMixin {
  static const _rise = .028;
  static const _edge = 76.0;

  ScrollController? _ownController;
  ScrollController get _controller =>
      widget.controller ?? (_ownController ??= ScrollController());

  late final Ticker _ticker = createTicker(_tick);
  Duration _last = Duration.zero;

  final _moving = <SleevePose>{};
  late final _opened = StageSpring(
    widget.opened ?? widget.closed,
    stiffness: 170,
    damping: .9,
  );

  late final _layout = _SleeveLayout(widget.ids, widget.closed, _opened);

  // A long browse should not keep three springs and two notifiers for
  // every result ever seen. Trim in batches outside layout, once the old
  // children have detached and no selection or entrance needs them.
  static const _spare = 48;
  int _trimAt = _spare;
  bool _trimming = false;

  void _trimLater() {
    final poses = _layout.poses;
    if (_trimming || poses.length < _trimAt) return;
    _trimming = true;
    SchedulerBinding.instance.addPostFrameCallback((_) {
      _trimming = false;
      if (!mounted ||
          _stroke.value != null ||
          _moving.isNotEmpty ||
          _layout.moving) {
        return;
      }
      poses.removeWhere((_, pose) {
        if (!pose._unused) return false;
        pose.dispose();
        return true;
      });
      _trimAt = poses.length + _spare;
    });
  }

  /// While sleeves are away from their places each runs on far under the
  /// next, so no gap opens between two of them.
  final _loose = ValueNotifier<bool>(false);

  final _stroke = ValueNotifier<_Stroke?>(null);
  int _pointers = 0;
  bool _ignoreUntilUp = false;
  ({Future<void> done, ScrollPosition position, double length})? _revealing;
  bool _entered = false;
  bool _still = false;
  bool _arrivals = true;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final enabled = TickerMode.valuesOf(context).enabled;
    if (!enabled) _endStroke();
    final wasStill = _still;
    _still = MediaQuery.disableAnimationsOf(context);
    final arriving = _arrivals && _loose.value && _stroke.value == null;
    _arrivals = MaterialMotionScope.allows(context, MaterialMotionTier.mid);
    if (!_entered) {
      _entered = true;
      _layout.aim(widget.open, jump: true);
      final size = MediaQuery.sizeOf(context);
      final length = widget.axis == Axis.vertical ? size.height : size.width;
      _arrive((i, place) => math.max(60, length - _painted(i)) + place * 30.0);
    }
    if (_still || arriving && !_arrivals) _settle();
    if (!enabled || _still && !wasStill) _refreshReveal();
  }

  @override
  void didUpdateWidget(SleeveStack oldWidget) {
    super.didUpdateWidget(oldWidget);
    final sameIds = listEquals(oldWidget.ids, widget.ids);
    final newBatch = oldWidget.batch != widget.batch;
    if (!sameIds || newBatch) _revealing = null;
    if (!sameIds) {
      final before = <Object, double>{};
      if (_arrivals) {
        for (var i = _first; i < oldWidget.ids.length; i++) {
          final at = _painted(i);
          if (at > _length + 200) break;
          final id = oldWidget.ids[i];
          before[id] = at + (_layout.poses[id]?.shift.value ?? 0);
        }
      }
      _endStroke();
      _layout.replace(widget.ids, widget.closed);
      _layout.poses.removeWhere((id, gone) {
        if (_layout.indexOf(id) != null) return false;
        _moving.remove(gone);
        // Its box still listens until this build has taken it away.
        SchedulerBinding.instance.addPostFrameCallback((_) => gone.dispose());
        return true;
      });
      if (newBatch) _startBatch();
      _layout.aim(widget.open, jump: newBatch);
      final fresh = before.isEmpty;
      _arrive((i, place) {
        final was = before[widget.ids[i]];
        if (was != null) return was - _painted(i);
        return fresh
            ? math.max(60, _length - _painted(i)) + place * 30
            : 60 + place * 12;
      });
    } else if (newBatch) {
      // Two queries can return the same IDs in the same order.
      _endStroke();
      _startBatch();
      _layout
        ..aim(widget.open, jump: true)
        ..resize(widget.closed);
    } else if (oldWidget.closed != widget.closed ||
        oldWidget.axis != widget.axis) {
      _layout.resize(widget.closed);
    }
    final opened = widget.opened ?? widget.closed;
    if (_opened.target != opened) _opened.target = opened;
    if (_stroke.value != null && oldWidget.canPick != widget.canPick) _take();
    if (sameIds && !newBatch && oldWidget.open != widget.open) {
      _layout.aim(widget.open);
      final open = widget.open;
      if (open != null) {
        SchedulerBinding.instance.addPostFrameCallback((_) {
          if (mounted && widget.open == open) _reveal(open);
        });
      }
    } else if (oldWidget.closed != widget.closed ||
        oldWidget.opened != widget.opened ||
        oldWidget.endInset != widget.endInset) {
      // A taller window can widen the open sleeve without changing the
      // horizontal viewport. Only retarget a reveal still in progress.
      _refreshReveal(resizing: true);
    }
    _still ? _settle() : _wake();
  }

  void _startBatch() {
    if (!_controller.hasClients) return;
    final position = _controller.position;
    position.correctPixels(0);
    if (!position.isScrollingNotifier.value) return;
    // An old fling or reveal must not carry a fresh answer away again.
    SchedulerBinding.instance.addPostFrameCallback((_) {
      if (mounted &&
          _controller.hasClients &&
          _controller.position == position) {
        position.jumpTo(0);
      }
    });
  }

  @override
  void dispose() {
    _ticker.dispose();
    _ownController?.dispose();
    _layout.dispose();
    _loose.dispose();
    _stroke.dispose();
    _bubble.dispose();
    super.dispose();
  }

  /// Starts every sleeve in sight as far from its place as [from] says.
  void _arrive(double Function(int index, int place) from) {
    if (!_arrivals) return;
    final first = _first;
    for (var i = first; i < widget.ids.length; i++) {
      if (_painted(i) > _length + 60 && i > first) break;
      final pose = _layout.pose(widget.ids[i]);
      final away = from(i, i - first);
      if (away.abs() < .5) continue;
      pose
        ..shift.value = away
        ..shift.velocity = 0
        .._wait = away > 0 ? (i - first) * _rise : 0;
      _moving.add(pose);
    }
    if (_moving.isEmpty) return;
    _loose.value = true;
    _wake();
  }

  /// How far the last sleeve shows past its own extent.
  double get _end =>
      widget.axis == Axis.horizontal ? 0 : widget.lastTail ?? _lastTail;

  double get _length {
    if (_controller.hasClients &&
        _controller.position.hasViewportDimension &&
        _controller.position.viewportDimension > 0) {
      return _controller.position.viewportDimension;
    }
    final size = MediaQuery.sizeOf(context);
    return widget.axis == Axis.vertical ? size.height : size.width;
  }

  double get _pixels => _controller.hasClients && _controller.position.hasPixels
      ? _controller.position.pixels
      : 0;

  int get _first => _layout.indexAt(_pixels);

  /// Where it begins in the pane, where the leading one waits at the edge.
  double _painted(int index) =>
      math.max(0, _layout.start(index) - math.max(0, _pixels));

  int _indexAt(double along) => _layout.indexAt(along + math.max(0, _pixels));

  double _along(Offset position) => widget.axis == Axis.vertical
      ? position.dy
      : Directionality.of(context) == TextDirection.ltr
      ? position.dx
      : _length - position.dx;

  void _refreshReveal({bool resizing = false}) {
    final reveal = _revealing;
    final open = widget.open;
    if (reveal == null || open == null) return;
    void refresh() {
      final position = reveal.position;
      if (!mounted ||
          _revealing != reveal ||
          widget.open != open ||
          !_controller.hasClients ||
          _controller.position != position ||
          !position.isScrollingNotifier.value) {
        return;
      }
      if (!TickerMode.getValuesNotifier(context).value.enabled) {
        _revealing = null;
        position.jumpTo(position.pixels);
      } else if (_still || resizing) {
        _reveal(open);
      }
    }

    if (resizing) {
      // Let the old animation advance before retargeting it. A keyboard can
      // resize every frame and otherwise keep the new animation at time zero.
      SchedulerBinding.instance.scheduleFrameCallback((_) => refresh());
    } else {
      // Let layout finish and an interrupted animateTo release its claim.
      scheduleMicrotask(refresh);
    }
  }

  /// Scrolls so the sleeve at [index] shows whole once it has opened, with
  /// the next one's edge under it.
  void _reveal(int index) {
    if (!_controller.hasClients ||
        !TickerMode.getValuesNotifier(context).value.enabled ||
        widget.physics is NeverScrollableScrollPhysics) {
      return;
    }
    final position = _controller.position;
    final opened = widget.opened ?? widget.closed;
    final start = index * widget.closed;
    final next = index < widget.ids.length - 1 ? widget.closed * .8 : 0.0;
    final room = position.viewportDimension - widget.endInset;
    final whole =
        widget.ids.length * widget.closed +
        opened -
        widget.closed +
        widget.endInset;
    var to = math.max(position.pixels, start + opened + next - room);
    to = math
        .min(to, start)
        .clamp(0.0, math.max(0.0, whole - position.viewportDimension));
    if (_still || (to - position.pixels).abs() < 1) {
      // A second sleeve may already fit here while the first reveal is
      // still taking it away. Leave an unrelated scroll alone.
      if (_revealing != null || _still && to != position.pixels) {
        _revealing = null;
        position.jumpTo(to);
      }
      return;
    }
    final done = position.animateTo(
      to,
      duration: MotionPace.duration(const Duration(milliseconds: 460)),
      curve: Curves.easeOutCubic,
    );
    _revealing = (
      done: done,
      position: position,
      length: position.viewportDimension,
    );
    unawaited(
      done.whenComplete(() {
        if (_revealing?.done == done) _revealing = null;
      }),
    );
  }

  void _wake() {
    if (_ticker.isActive) return;
    if (_moving.isEmpty && !_layout.moving && _stroke.value == null) return;
    _last = Duration.zero;
    unawaited(_ticker.start());
  }

  void _settle() {
    if (_moving.isNotEmpty) {
      for (final pose in _moving) {
        pose._settle();
      }
      _moving.clear();
      _layout.shifted(settled: true);
    }
    _layout.step(double.infinity);
    _loose.value = false;
    if (_stroke.value == null) {
      _ticker.stop();
      _trimLater();
    }
  }

  void _tick(Duration now) {
    // A late frame moves the sleeves no further than two would.
    final seconds =
        math.min(.034, (now - _last).inMicroseconds / 1e6) /
        MotionPace.timeScale;
    _last = now;
    _layout.step(seconds);
    if (_moving.isNotEmpty) {
      for (final pose in _moving) {
        pose._step(seconds);
      }
      _moving.removeWhere((pose) => pose._resting);
      _layout.shifted(settled: _moving.isEmpty);
    }
    final scrolling = _scrollStroke(seconds);
    if (_moving.isEmpty) {
      if (_stroke.value == null) _loose.value = false;
      if (!scrolling && !_layout.moving) {
        _ticker.stop();
        _trimLater();
      }
    }
  }

  // Strokes.

  void _pointerDown(PointerDownEvent _) {
    _pointers++;
    if (!TickerMode.getValuesNotifier(context).value.enabled) {
      _ignoreUntilUp = true;
    }
  }

  void _pointerEnd(PointerEvent event) {
    _pointers--;
    if (_pointers == 0) _ignoreUntilUp = false;
    // An accepted mouse pan reports an end even on pointer cancellation.
    if (event is PointerCancelEvent && mounted) _endStroke();
  }

  void _beginStroke(Offset position) {
    if (_ignoreUntilUp ||
        widget.ids.isEmpty ||
        !TickerMode.getValuesNotifier(context).value.enabled) {
      return;
    }
    final index = _indexAt(_along(position));
    _stroke.value = _Stroke(index, position);
    unawaited(HapticFeedback.mediumImpact());
    _loose.value = true;
    _take();
    _wake();
  }

  void _moveStroke(Offset position) {
    final stroke = _stroke.value;
    if (stroke == null) return;
    final to = _indexAt(_along(position));
    if (stroke.at == position && stroke.to == to) return;
    stroke.at = position;
    if (to != stroke.to) {
      final before = stroke.to;
      stroke
        ..to = to
        ..slid = true;
      unawaited(HapticFeedback.selectionClick());
      _take(before);
    }
    _bubble.value++;
    _wake();
  }

  /// Counts what moves the number beside the finger.
  final _bubble = ValueNotifier<int>(0);
  var _bubbleAt = (Offset.zero, 0);

  void _pick(SleevePose pose, bool picked) {
    pose
      .._picked.value = picked
      ..nudge.target = picked ? 1 : 0;
    if (_still) pose.nudge.jump(pose.nudge.target);
    _moving.add(pose);
  }

  void _take([int? previous]) {
    final stroke = _stroke.value!;
    final first = math.min(stroke.from, stroke.to);
    final last = math.max(stroke.from, stroke.to);
    // Only the interval between the previous and current end can change,
    // even when the finger crosses the sleeve where it started.
    final start = math.min(stroke.to, previous ?? stroke.from);
    final end = math.max(stroke.to, previous ?? stroke.from);
    for (var i = start; i <= end; i++) {
      final inside = i >= first && i <= last;
      if (previous != null && inside && stroke.taken.containsKey(i)) continue;
      final picked = inside && (widget.canPick?.call(i) ?? true);
      if (picked == stroke.taken.containsKey(i)) continue;
      if (picked) {
        final pose = _layout.pose(widget.ids[i]);
        stroke.taken[i] = pose;
        _pick(pose, true);
      } else {
        _pick(stroke.taken.remove(i)!, false);
      }
    }
  }

  /// Slides the stack on while the finger that takes sleeves is at an edge
  /// it moved towards.
  bool _scrollStroke(double seconds) {
    final stroke = _stroke.value;
    if (stroke == null || !_controller.hasClients) return false;
    final at = _along(stroke.at);
    final moved = at - _along(stroke.start);
    final end = _length - widget.endInset;
    final pull = at < _edge && moved < -20
        ? (at - _edge) / _edge
        : at > end - _edge && moved > 20
        ? (at - end + _edge) / _edge
        : 0.0;
    if (pull == 0) return false;
    if (seconds == 0) return true;
    final position = _controller.position;
    final to = (position.pixels + pull.clamp(-1.6, 1.6) * 560 * seconds).clamp(
      position.minScrollExtent,
      position.maxScrollExtent,
    );
    if (to == position.pixels) return false;
    position.jumpTo(to);
    _moveStroke(stroke.at);
    return true;
  }

  void _endStroke() {
    // A hold may still be waiting for its deadline or a mouse for its first
    // movement. A second pointer must not rearm it on the new results.
    _ignoreUntilUp = _pointers != 0;
    final stroke = _stroke.value;
    if (stroke == null) return;
    for (final pose in stroke.taken.values) {
      _pick(pose, false);
    }
    _stroke.value = null;
    if (_moving.isEmpty) _loose.value = false;
    _wake();
  }

  void _dropStroke(Offset globalPosition) {
    final stroke = _stroke.value;
    if (stroke == null) return;
    _endStroke();
    if (!stroke.slid) {
      widget.onHeld?.call(stroke.from, globalPosition);
    } else if (widget.onPicked case final pick?) {
      // A download could have started while the finger was down.
      final first = math.min(stroke.from, stroke.to);
      final last = math.max(stroke.from, stroke.to);
      final taken = [
        for (var i = first; i <= last; i++)
          if (stroke.taken.containsKey(i) && (widget.canPick?.call(i) ?? true))
            i,
      ];
      if (taken.isNotEmpty) pick(taken);
    }
  }

  /// A mouse wheel turns one way only; across, it moves along the shelf.
  void _onWheel(PointerSignalEvent event) {
    if (event is! PointerScrollEvent || !_controller.hasClients) return;
    final delta = event.scrollDelta;
    if (delta.dx.abs() >= delta.dy.abs()) return;
    GestureBinding.instance.pointerSignalResolver.register(event, (_) {
      if (_controller.hasClients) _controller.position.pointerScroll(delta.dy);
    });
  }

  Map<Type, GestureRecognizerFactory> get _gestures => {
    LongPressGestureRecognizer:
        GestureRecognizerFactoryWithHandlers<LongPressGestureRecognizer>(
          () => LongPressGestureRecognizer(
            duration: const Duration(milliseconds: 380),
            supportedDevices: {
              PointerDeviceKind.touch,
              PointerDeviceKind.stylus,
              PointerDeviceKind.invertedStylus,
            },
          ),
          (recognizer) => recognizer
            ..onLongPressStart = ((details) =>
                _beginStroke(details.localPosition))
            ..onLongPressMoveUpdate = ((details) =>
                _moveStroke(details.localPosition))
            ..onLongPressEnd = ((details) =>
                _dropStroke(details.globalPosition))
            ..onLongPressCancel = _endStroke,
        ),
    PanGestureRecognizer:
        GestureRecognizerFactoryWithHandlers<PanGestureRecognizer>(
          () =>
              PanGestureRecognizer(supportedDevices: {PointerDeviceKind.mouse}),
          (recognizer) => recognizer
            ..dragStartBehavior = DragStartBehavior.down
            ..onStart = ((details) => _beginStroke(details.localPosition))
            ..onUpdate = ((details) => _moveStroke(details.localPosition))
            ..onEnd = ((details) => _dropStroke(details.globalPosition))
            ..onCancel = _endStroke,
        ),
  };

  Widget _item(BuildContext context, int index) {
    final pose = _layout.pose(widget.ids[index]);
    _trimLater();
    final last = index == widget.ids.length - 1;
    final opened = math.max(
      widget.closed,
      widget.fullOpened ?? widget.opened ?? widget.closed,
    );
    final view = SleeveView._(
      pose: pose,
      axis: widget.axis,
      closed: widget.closed,
      // Across, the last one ends like a record does.
      face: opened + (last ? _end : _looseTail),
      last: last,
      end: _end,
      opened: _opened,
    );
    return _SleeveBox(
      key: ValueKey<Object>(widget.ids[index]),
      view: view,
      loose: _loose,
      child: widget.itemBuilder(context, index, view),
    );
  }

  @override
  Widget build(BuildContext context) {
    final vertical = widget.axis == Axis.vertical;
    Widget stack = CustomScrollView(
      controller: _controller,
      physics: widget.physics,
      scrollDirection: widget.axis,
      primary: false,
      clipBehavior: Clip.none,
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      slivers: [
        _SliverSleeves(
          layout: _layout,
          loose: _loose,
          end: _end,
          delegate: SliverChildBuilderDelegate(
            _item,
            childCount: widget.ids.length,
            addRepaintBoundaries: false,
            addAutomaticKeepAlives: false,
            findChildIndexCallback: (key) =>
                _layout.indexOf((key as ValueKey<Object>).value),
          ),
        ),
        SliverToBoxAdapter(
          child: SizedBox(
            width: vertical ? null : widget.endInset,
            height: vertical ? widget.endInset : null,
          ),
        ),
      ],
    );
    stack = NotificationListener<ScrollMetricsNotification>(
      onNotification: (notification) {
        final reveal = _revealing;
        if (reveal != null &&
            notification.depth == 0 &&
            notification.metrics.viewportDimension != reveal.length) {
          _refreshReveal(resizing: true);
        }
        return false;
      },
      child: stack,
    );
    if (widget.onPicked != null || widget.onHeld != null) {
      // Pull to refresh lets a mouse drag its lists; here a drag takes sleeves.
      final behavior = ScrollConfiguration.of(context);
      stack = ScrollConfiguration(
        behavior: behavior.copyWith(
          dragDevices: behavior.dragDevices.difference({
            PointerDeviceKind.mouse,
          }),
        ),
        child: stack,
      );
      stack = Listener(
        onPointerDown: _pointerDown,
        onPointerUp: _pointerEnd,
        onPointerCancel: _pointerEnd,
        child: RawGestureDetector(gestures: _gestures, child: stack),
      );
    }
    if (!vertical) {
      stack = Listener(onPointerSignal: _onWheel, child: stack);
    }
    return ClipRect(
      clipper: _RoomForShadow(widget.axis, Directionality.of(context)),
      child: Stack(
        clipBehavior: Clip.none,
        fit: StackFit.expand,
        children: [
          stack,
          ListenableBuilder(
            listenable: Listenable.merge([_stroke, _bubble]),
            builder: (context, _) => _bubbleOf(context, _stroke.value),
          ),
        ],
      ),
    );
  }

  Widget _bubbleOf(BuildContext context, _Stroke? stroke) {
    final theme = Theme.of(context);
    final shown = stroke != null && stroke.slid;
    // It shrinks where the stroke ended, with the number it had.
    if (stroke != null) _bubbleAt = (stroke.at, stroke.taken.length);
    final (at, count) = _bubbleAt;
    return Positioned(
      left: at.dx - 28,
      top: math.max(8, at.dy - 104),
      child: IgnorePointer(
        child: AnimatedScale(
          scale: shown ? 1 : 0,
          duration: _still
              ? Duration.zero
              : MotionPace.duration(const Duration(milliseconds: 180)),
          curve: Curves.easeOutBack,
          child: Container(
            height: 56,
            constraints: const BoxConstraints(minWidth: 56),
            alignment: Alignment.center,
            decoration: ShapeDecoration(
              color: theme.colorScheme.inverseSurface,
              shape: const StadiumBorder(),
            ),
            child: RollingCountText(
              '$count',
              style: theme.textTheme.titleLarge?.copyWith(
                fontWeight: FontWeight.w700,
                color: theme.colorScheme.onInverseSurface,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Cuts the stack off where the pane ends, and leaves room for the shadow of
/// the first sleeve.
class _RoomForShadow extends CustomClipper<Rect> {
  const _RoomForShadow(this.axis, this.direction);

  static const _room = 26.0;

  final Axis axis;
  final TextDirection direction;

  @override
  Rect getClip(Size size) {
    if (axis == Axis.vertical) {
      return Rect.fromLTRB(0, -_room, size.width, size.height);
    }
    final ltr = direction == TextDirection.ltr;
    return Rect.fromLTRB(
      ltr ? -_room : 0,
      -_room,
      size.width + (ltr ? 0 : _room),
      size.height + _room,
    );
  }

  @override
  bool shouldReclip(_RoomForShadow oldClipper) =>
      axis != oldClipper.axis || direction != oldClipper.direction;
}

/// Lays a sleeve's face out over its full length, shows as much of it as the
/// next sleeve leaves. The sliver moves the painted box as a whole.
class _SleeveBox extends StatelessWidget {
  const _SleeveBox({
    super.key,
    required this.view,
    required this.loose,
    required this.child,
  });

  final SleeveView view;
  final ValueListenable<bool> loose;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final vertical = view.axis == Axis.vertical;
    final ltr = Directionality.of(context) == TextDirection.ltr;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final shape = _SleeveShape(view: view, loose: loose, ltr: ltr);
    return OverflowBox(
      alignment: AlignmentDirectional.topStart,
      minWidth: vertical ? null : view.face,
      maxWidth: vertical ? null : view.face,
      minHeight: vertical ? view.face : null,
      maxHeight: vertical ? view.face : null,
      child: RepaintBoundary(
        child: CustomPaint(
          painter: _SleeveShadow(vertical: vertical, ltr: ltr, dark: dark),
          child: ClipRRect(clipper: shape, child: child),
        ),
      ),
    );
  }
}

/// The part of a face that shows, with round corners where it begins.
class _SleeveShape extends CustomClipper<RRect> {
  _SleeveShape({required this.view, required this.loose, required this.ltr})
    : super(reclip: Listenable.merge([view.pose, loose]));

  final SleeveView view;
  final ValueListenable<bool> loose;
  final bool ltr;

  @override
  RRect getClip(Size size) {
    const corner = Radius.circular(sleeveCorner);
    final down = view.axis == Axis.vertical;
    final length = math.min(
      view.face,
      view.extent +
          (view.last
              ? view.end
              : loose.value
              ? _lastTail
              : _tail),
    );
    final face = down
        ? Rect.fromLTWH(0, 0, size.width, length)
        : Rect.fromLTWH(ltr ? 0 : size.width - length, 0, length, size.height);
    if (view.last && view.end < _lastTail) {
      return RRect.fromRectAndRadius(face, corner);
    }
    return RRect.fromRectAndCorners(
      face,
      topLeft: down || ltr ? corner : Radius.zero,
      topRight: down || !ltr ? corner : Radius.zero,
      bottomLeft: !down && ltr ? corner : Radius.zero,
      bottomRight: !down && !ltr ? corner : Radius.zero,
    );
  }

  @override
  bool shouldReclip(_SleeveShape oldClipper) =>
      view.pose != oldClipper.view.pose ||
      view.closed != oldClipper.view.closed ||
      view.face != oldClipper.view.face ||
      view.last != oldClipper.view.last ||
      view.end != oldClipper.view.end ||
      view.axis != oldClipper.view.axis ||
      ltr != oldClipper.ltr;
}

class _SleeveShadow extends CustomPainter {
  const _SleeveShadow({
    required this.vertical,
    required this.ltr,
    required this.dark,
  });

  final bool vertical;
  final bool ltr;
  final bool dark;

  @override
  void paint(Canvas canvas, Size size) {
    // Only the leading edge casts on anything. Its position is independent
    // of how much of the opposite edge is clipped.
    const strip = 3 * sleeveCorner;
    final edge = vertical
        ? Rect.fromLTWH(0, -5, size.width, strip)
        : Rect.fromLTWH(
            ltr ? -6 : size.width + 6 - strip,
            0,
            strip,
            size.height,
          );
    canvas.drawRRect(
      RRect.fromRectAndRadius(edge, const Radius.circular(sleeveCorner)),
      Paint()
        ..color = Colors.black.withValues(alpha: dark ? .42 : .13)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 9),
    );
  }

  @override
  bool shouldRepaint(_SleeveShadow oldDelegate) =>
      vertical != oldDelegate.vertical ||
      ltr != oldDelegate.ltr ||
      dark != oldDelegate.dark;
}

/// A lazy list whose rows change size while they are on screen, and whose
/// leading row waits at the edge until the next one has covered it.
class _SliverSleeves extends SliverMultiBoxAdaptorWidget {
  const _SliverSleeves({
    required super.delegate,
    required this.layout,
    required this.loose,
    required this.end,
  });

  final _SleeveLayout layout;
  final ValueListenable<bool> loose;

  /// How far the last sleeve shows past its extent.
  final double end;

  @override
  _RenderSliverSleeves createRenderObject(BuildContext context) =>
      _RenderSliverSleeves(
        childManager: context as SliverMultiBoxAdaptorElement,
        itemExtentBuilder: layout.extentOf,
        changes: layout,
        loose: loose,
        end: end,
      );

  @override
  void updateRenderObject(
    BuildContext context,
    _RenderSliverSleeves renderObject,
  ) => renderObject
    ..changes = layout
    ..end = end;
}

class _RenderSliverSleeves extends RenderSliverVariedExtentList {
  _RenderSliverSleeves({
    required super.childManager,
    required super.itemExtentBuilder,
    required _SleeveLayout changes,
    required this.loose,
    required double end,
  }) : _changes = changes,
       _end = end;

  final ValueListenable<bool> loose;
  final _clip = LayerHandle<ClipPathLayer>();

  double _end;
  set end(double value) {
    if (value == _end) return;
    _end = value;
    markNeedsPaint();
  }

  _SleeveLayout _changes;
  set changes(_SleeveLayout value) {
    if (value == _changes) return;
    if (attached) _unfollow();
    _changes = value;
    itemExtentBuilder = value.extentOf;
    if (attached) _follow();
  }

  void _follow() {
    _changes.addListener(markNeedsLayout);
    _changes.shifts.addListener(_moved);
    loose.addListener(markNeedsPaint);
  }

  void _unfollow() {
    _changes.removeListener(markNeedsLayout);
    _changes.shifts.removeListener(_moved);
    loose.removeListener(markNeedsPaint);
  }

  void _moved() {
    markNeedsPaint();
    markNeedsSemanticsUpdate();
  }

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _follow();
  }

  @override
  void detach() {
    _unfollow();
    super.detach();
  }

  @override
  void dispose() {
    _clip.layer = null;
    super.dispose();
  }

  /// A sleeve that runs on while the stack moves stops where the last one
  /// ends. Cut here, as a clip in its box would paint its face each frame.
  @override
  void paint(PaintingContext context, Offset offset) {
    final last = lastChild;
    if (!loose.value ||
        _end >= _lastTail ||
        last == null ||
        indexOf(last) != _changes.ids.length - 1) {
      _clip.layer = null;
      super.paint(context, offset);
      return;
    }
    final start = childMainAxisPosition(last);
    final end = start + paintExtentOf(last) + _end;
    final aside = childCrossAxisPosition(last);
    final across = constraints.crossAxisExtent;
    Rect along(double from, double to, double near, double far) =>
        switch (constraints.axisDirection) {
          AxisDirection.down ||
          AxisDirection.up => Rect.fromLTRB(near, from, far, to),
          AxisDirection.right => Rect.fromLTRB(from, near, to, far),
          AxisDirection.left => Rect.fromLTRB(
            geometry!.paintExtent - to,
            near,
            geometry!.paintExtent - from,
            far,
          ),
        };
    // Past the panel's sides and before it nothing is cut, for the shadows.
    final before = along(
      -_lastTail,
      end - sleeveCorner,
      -_lastTail,
      across + _lastTail,
    );
    final cap = along(start, end, aside, aside + across);
    // The last one is painted after the cut, with its whole shadow.
    void draw(PaintingContext context, Offset offset, RenderBox child) {
      final at = childMainAxisPosition(child);
      final extent = paintExtentOf(child);
      if (at >= constraints.remainingPaintExtent || at + extent <= 0) return;
      final aside = childCrossAxisPosition(child);
      final place = along(at, at + extent, aside, aside + across);
      context.paintChild(child, offset + place.topLeft);
    }

    _clip.layer = context.pushClipPath(
      needsCompositing,
      offset,
      before.expandToInclude(cap),
      Path()
        ..addRect(before)
        ..addRRect(
          RRect.fromRectAndRadius(cap, const Radius.circular(sleeveCorner)),
        ),
      (context, offset) {
        var child = firstChild;
        while (child != null && child != last) {
          draw(context, offset, child);
          child = childAfter(child);
        }
      },
      oldLayer: _clip.layer,
    );
    draw(context, offset, last);
  }

  @override
  double indexToLayoutOffset(double itemExtent, int index) =>
      _changes.start(index);

  @override
  int getMinChildIndexForScrollOffset(double scrollOffset, double itemExtent) =>
      _changes.indexAt(scrollOffset, preceding: true);

  @override
  int getMaxChildIndexForScrollOffset(double scrollOffset, double itemExtent) =>
      _changes.indexAt(scrollOffset, preceding: true);

  @override
  double computeMaxScrollOffset(
    SliverConstraints constraints,
    double itemExtent,
  ) => _changes.start(_changes.ids.length);

  @override
  double estimateMaxScrollOffset(
    SliverConstraints constraints, {
    int? firstIndex,
    int? lastIndex,
    double? leadingScrollOffset,
    double? trailingScrollOffset,
  }) => _changes.start(_changes.ids.length);

  @override
  double childMainAxisPosition(RenderBox child) {
    final at = super.childMainAxisPosition(child);
    final edge = math.max(0.0, constraints.overlap);
    final shift = _changes.at(indexOf(child))?.shift.value ?? 0;
    if (at >= edge) return at + shift;
    final extent = constraints.axis == Axis.vertical
        ? child.size.height
        : child.size.width;
    return (at + extent > edge ? edge : at) + shift;
  }

  @override
  double childCrossAxisPosition(RenderBox child) {
    final nudge = _changes.at(indexOf(child))?.nudge.value ?? 0;
    final rtl = constraints.crossAxisDirection == AxisDirection.left;
    return (rtl ? _nudged : -_nudged) * nudge;
  }
}
