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
import 'package:mornye/widgets/motion/rolling_count_text.dart';

/// The round corners of a sleeve's leading edge.
const double sleeveCorner = 32;

/// How far a sleeve runs on under the next one, whose corners show it.
const double _tail = sleeveCorner + 4;

/// The same while sleeves move, when more of one can show for a moment.
const double _looseTail = 240;

/// The last sleeve has nothing over it and runs on to the end of the pane.
const double _lastTail = 1200;

/// How one sleeve stands now: how far it is open, and how far it is from its
/// place. Its box and its face listen to it.
class SleevePose extends ChangeNotifier {
  final open = StageSpring(0, stiffness: 170, damping: .82);

  /// Towards the side, while the sleeve is among those a stroke has taken.
  final nudge = StageSpring(0, stiffness: 260, damping: .7);

  /// Along the stack, from its place.
  final shift = StageSpring(0, stiffness: 150, damping: .86);

  /// Seconds before [shift] starts.
  double _wait = 0;
  bool _picked = false;

  /// Whether the running stroke has taken it.
  bool get picked => _picked;

  bool get _resting =>
      _wait <= 0 && open.isResting && nudge.isResting && shift.isResting;

  void _step(double seconds) {
    open.step(seconds);
    nudge.step(seconds);
    if (_wait > 0) {
      _wait -= seconds;
    } else {
      shift.step(seconds);
    }
    for (final spring in [nudge, shift]) {
      if ((spring.value - spring.target).abs() < .1 &&
          spring.velocity.abs() < 2) {
        spring.jump(spring.target);
      }
    }
  }

  void _settle() {
    _wait = 0;
    for (final spring in [open, nudge, shift]) {
      spring.jump(spring.target);
    }
  }

  void _changed() => notifyListeners();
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
  int count = 0;
}

class _SleeveStackState extends State<SleeveStack>
    with SingleTickerProviderStateMixin {
  static const _rise = .028;
  static const _nudged = 26.0;
  static const _edge = 76.0;

  ScrollController? _ownController;
  ScrollController get _controller =>
      widget.controller ?? (_ownController ??= ScrollController());

  late final Ticker _ticker = createTicker(_tick);
  Duration _last = Duration.zero;

  final _poses = <Object, SleevePose>{};
  final _moving = <SleevePose>{};
  late final _opened = StageSpring(
    widget.opened ?? widget.closed,
    stiffness: 170,
    damping: .9,
  );

  /// Asks the sliver for a new layout.
  final _layout = ValueNotifier<int>(0);

  /// While sleeves are away from their places each runs on far under the
  /// next, so no gap opens between two of them.
  final _loose = ValueNotifier<bool>(false);

  final _stroke = ValueNotifier<_Stroke?>(null);
  bool _entered = false;
  bool _still = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _still = MediaQuery.disableAnimationsOf(context);
    if (!_entered) {
      _entered = true;
      final open = widget.open;
      if (open != null && open < widget.ids.length) {
        _pose(widget.ids[open]).open.jump(1);
      }
      final size = MediaQuery.sizeOf(context);
      final length = widget.axis == Axis.vertical ? size.height : size.width;
      _arrive((i) => math.max(60, length - _start(i)) + i * 30.0);
    }
    if (_still) _settle();
  }

  @override
  void didUpdateWidget(SleeveStack oldWidget) {
    super.didUpdateWidget(oldWidget);
    final sameIds = listEquals(oldWidget.ids, widget.ids);
    if (!sameIds) {
      final before = <Object, double>{};
      for (var i = 0; i < oldWidget.ids.length; i++) {
        final at = _painted(i, oldWidget);
        if (at > _length + 200) break;
        final id = oldWidget.ids[i];
        before[id] = at + (_poses[id]?.shift.value ?? 0);
      }
      final kept = widget.ids.toSet();
      for (final id in oldWidget.ids) {
        if (kept.contains(id)) continue;
        final gone = _poses.remove(id);
        if (gone != null) _moving.remove(gone);
        // Its box still listens until this build has taken it away.
        if (gone != null) {
          SchedulerBinding.instance.addPostFrameCallback((_) => gone.dispose());
        }
      }
      _endStroke();
      if (oldWidget.batch != widget.batch && _controller.hasClients) {
        _controller.position.correctPixels(0);
      }
      _aim(jump: oldWidget.batch != widget.batch);
      final fresh = before.isEmpty;
      _arrive((i) {
        final was = before[widget.ids[i]];
        if (was != null) return was - _painted(i);
        return fresh ? math.max(60, _length - _start(i)) + i * 30 : 60 + i * 12;
      });
    }
    final opened = widget.opened ?? widget.closed;
    if (_opened.target != opened) _opened.target = opened;
    if (sameIds && oldWidget.open != widget.open) {
      _aim();
      final open = widget.open;
      if (open != null) {
        SchedulerBinding.instance.addPostFrameCallback((_) {
          if (mounted && widget.open == open) _reveal(open);
        });
      }
    }
    if (oldWidget.closed != widget.closed || oldWidget.axis != widget.axis) {
      _layout.value++;
    }
    _still ? _settle() : _wake();
  }

  @override
  void dispose() {
    _ticker.dispose();
    _ownController?.dispose();
    for (final pose in _poses.values) {
      pose.dispose();
    }
    _layout.dispose();
    _loose.dispose();
    _stroke.dispose();
    _bubble.dispose();
    super.dispose();
  }

  SleevePose _pose(Object id) => _poses.putIfAbsent(id, SleevePose.new);

  /// Sends the open sleeve open and every other one shut.
  void _aim({bool jump = false}) {
    final open = widget.open;
    final id = open == null || open >= widget.ids.length
        ? null
        : widget.ids[open];
    if (id != null) _pose(id);
    for (final MapEntry(:key, value: pose) in _poses.entries) {
      final target = key == id ? 1.0 : 0.0;
      if (pose.open.target == target && !jump) continue;
      jump ? pose.open.jump(target) : pose.open.target = target;
      _moving.add(pose);
    }
  }

  /// Starts every sleeve in sight as far from its place as [from] says.
  void _arrive(double Function(int index) from) {
    if (_still) return;
    for (var i = 0; i < widget.ids.length; i++) {
      if (_painted(i) > _length + 60 && i > 0) break;
      final pose = _pose(widget.ids[i]);
      final away = from(i).toDouble();
      if (away.abs() < .5) continue;
      pose
        ..shift.value = away
        ..shift.velocity = 0
        .._wait = away > 0 ? i * _rise : 0;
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

  double _extentOf(int index, [SleeveStack? of]) {
    final stack = of ?? widget;
    final open = _poses[stack.ids[index]]?.open.value ?? 0;
    return math.max(1, stack.closed + (_opened.value - stack.closed) * open);
  }

  /// Where the sleeve at [index] begins in the whole stack.
  double _start(int index, [SleeveStack? of]) {
    var at = 0.0;
    for (var i = 0; i < index; i++) {
      at += _extentOf(i, of);
    }
    return at;
  }

  /// Where it begins in the pane, where the leading one waits at the edge.
  double _painted(int index, [SleeveStack? of]) =>
      math.max(0, _start(index, of) - math.max(0, _pixels));

  int _indexAt(double along) {
    var at = -math.max(0.0, _pixels);
    var found = 0;
    for (var i = 0; i < widget.ids.length; i++) {
      if (at > along) break;
      found = i;
      at += _extentOf(i);
    }
    return found;
  }

  double _along(Offset position) => widget.axis == Axis.vertical
      ? position.dy
      : Directionality.of(context) == TextDirection.ltr
      ? position.dx
      : _length - position.dx;

  /// Scrolls so the sleeve at [index] shows whole once it has opened, with
  /// the next one's edge under it.
  void _reveal(int index) {
    if (!_controller.hasClients ||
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
    if ((to - position.pixels).abs() < 1) return;
    if (_still) {
      position.jumpTo(to);
      return;
    }
    unawaited(
      position.animateTo(
        to,
        duration: MotionPace.duration(const Duration(milliseconds: 460)),
        curve: Curves.easeOutCubic,
      ),
    );
  }

  void _wake() {
    if (_ticker.isActive) return;
    if (_moving.isEmpty && _opened.isResting && _stroke.value == null) return;
    _last = Duration.zero;
    unawaited(_ticker.start());
  }

  void _settle() {
    for (final pose in _moving) {
      pose._settle();
    }
    _moving.clear();
    _opened.jump(_opened.target);
    _loose.value = false;
    // Layout may be running; the sliver reads the values it finds there.
    if (SchedulerBinding.instance.schedulerPhase !=
        SchedulerPhase.persistentCallbacks) {
      _layout.value++;
    }
  }

  void _tick(Duration now) {
    // A late frame moves the sleeves no further than two would.
    final seconds =
        math.min(.034, (now - _last).inMicroseconds / 1e6) /
        MotionPace.timeScale;
    _last = now;
    var layout = !_opened.isResting;
    _opened.step(seconds);
    for (final pose in _moving.toList()) {
      final open = pose.open.value;
      pose._step(seconds);
      layout |= open != pose.open.value;
      pose._changed();
      if (pose._resting) _moving.remove(pose);
    }
    if (layout) {
      _layout.value++;
      for (final pose in _poses.values) {
        if (pose.open.value > 0) pose._changed();
      }
    }
    _scrollStroke(seconds);
    if (_moving.isEmpty && _stroke.value == null) {
      _loose.value = false;
      if (_opened.isResting) _ticker.stop();
    }
  }

  // Strokes.

  void _beginStroke(Offset position) {
    if (widget.ids.isEmpty) return;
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
    stroke.at = position;
    final to = _indexAt(_along(position));
    if (to != stroke.to) {
      stroke
        ..to = to
        ..slid = true;
      unawaited(HapticFeedback.selectionClick());
      _take();
    }
    _bubble.value++;
  }

  /// Counts what moves the number beside the finger.
  final _bubble = ValueNotifier<int>(0);
  var _bubbleAt = (Offset.zero, 0);

  void _take() {
    final stroke = _stroke.value!;
    final first = math.min(stroke.from, stroke.to);
    final last = math.max(stroke.from, stroke.to);
    var count = 0;
    for (var i = 0; i < widget.ids.length; i++) {
      final inside = i >= first && i <= last;
      final id = widget.ids[i];
      if (!inside && !(_poses[id]?._picked ?? false)) continue;
      final pose = _pose(id);
      final picked = inside && (widget.canPick?.call(i) ?? true);
      if (picked) count++;
      if (picked == pose._picked) continue;
      pose
        .._picked = picked
        ..nudge.target = picked ? 1 : 0;
      if (_still) pose.nudge.jump(pose.nudge.target);
      _moving.add(pose);
      pose._changed();
    }
    stroke.count = count;
    _bubble.value++;
  }

  /// Slides the stack on while the finger that takes sleeves is at an edge
  /// it moved towards.
  void _scrollStroke(double seconds) {
    final stroke = _stroke.value;
    if (stroke == null || !_controller.hasClients) return;
    final at = _along(stroke.at);
    final moved = at - _along(stroke.start);
    final end = _length - widget.endInset;
    final pull = at < _edge && moved < -20
        ? (at - _edge) / _edge
        : at > end - _edge && moved > 20
        ? (at - end + _edge) / _edge
        : 0.0;
    if (pull == 0) return;
    final position = _controller.position;
    final to = (position.pixels + pull.clamp(-1.6, 1.6) * 560 * seconds).clamp(
      position.minScrollExtent,
      position.maxScrollExtent,
    );
    if (to == position.pixels) return;
    position.jumpTo(to);
    _moveStroke(stroke.at);
  }

  List<int> _endStroke() {
    final stroke = _stroke.value;
    if (stroke == null) return const [];
    final taken = [
      for (var i = 0; i < widget.ids.length; i++)
        if (_poses[widget.ids[i]]?._picked ?? false) i,
    ];
    for (final pose in _poses.values) {
      if (!pose._picked) continue;
      pose
        .._picked = false
        ..nudge.target = 0;
      if (_still) pose.nudge.jump(0);
      _moving.add(pose);
    }
    _stroke.value = null;
    _wake();
    return taken;
  }

  void _dropStroke(Offset globalPosition) {
    final stroke = _stroke.value;
    if (stroke == null) return;
    final taken = _endStroke();
    for (final index in taken) {
      _pose(widget.ids[index])._changed();
    }
    if (!stroke.slid) {
      widget.onHeld?.call(stroke.from, globalPosition);
    } else if (taken.isNotEmpty) {
      widget.onPicked?.call(taken);
    }
  }

  void _cancelStroke() {
    for (final index in _endStroke()) {
      _pose(widget.ids[index])._changed();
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
            ..onLongPressCancel = _cancelStroke,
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
            ..onCancel = _cancelStroke,
        ),
  };

  Widget _item(BuildContext context, int index) {
    final pose = _pose(widget.ids[index]);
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
      nudge: _nudged,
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
          itemExtentBuilder: (index, _) =>
              index < widget.ids.length ? _extentOf(index) : null,
          delegate: SliverChildBuilderDelegate(
            _item,
            childCount: widget.ids.length,
            addRepaintBoundaries: false,
            addAutomaticKeepAlives: false,
            findChildIndexCallback: (key) {
              final index = widget.ids.indexOf((key as ValueKey<Object>).value);
              return index < 0 ? null : index;
            },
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
      stack = RawGestureDetector(gestures: _gestures, child: stack);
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
    if (stroke != null) _bubbleAt = (stroke.at, stroke.count);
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
/// next sleeve leaves, and moves it by its pose.
class _SleeveBox extends StatelessWidget {
  const _SleeveBox({
    super.key,
    required this.view,
    required this.loose,
    required this.nudge,
    required this.child,
  });

  final SleeveView view;
  final ValueListenable<bool> loose;
  final double nudge;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final vertical = view.axis == Axis.vertical;
    final ltr = Directionality.of(context) == TextDirection.ltr;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final shape = _SleeveShape(view: view, loose: loose, ltr: ltr);
    final pose = view.pose;
    return AnimatedBuilder(
      animation: pose,
      builder: (context, child) {
        final along = pose.shift.value;
        final aside = pose.nudge.value * nudge;
        return Transform.translate(
          offset: vertical
              ? Offset(ltr ? -aside : aside, along)
              : Offset(ltr ? along : -along, -aside),
          child: child,
        );
      },
      child: OverflowBox(
        alignment: AlignmentDirectional.topStart,
        minWidth: vertical ? null : view.face,
        maxWidth: vertical ? null : view.face,
        minHeight: vertical ? view.face : null,
        maxHeight: vertical ? view.face : null,
        child: RepaintBoundary(
          child: CustomPaint(
            painter: _SleeveShadow(shape, dark: dark),
            child: ClipRRect(clipper: shape, child: child),
          ),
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

  Listenable get changes => Listenable.merge([view.pose, loose]);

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
  _SleeveShadow(this.shape, {required this.dark})
    : super(repaint: shape.changes);

  final _SleeveShape shape;
  final bool dark;

  @override
  void paint(Canvas canvas, Size size) {
    final vertical = shape.view.axis == Axis.vertical;
    final face = shape.getClip(size).outerRect;
    // Only the leading edge casts on anything; the sleeve hides the rest.
    const strip = 3 * sleeveCorner;
    final edge = vertical
        ? Rect.fromLTWH(face.left, face.top - 5, face.width, strip)
        : shape.ltr
        ? Rect.fromLTWH(face.left - 6, face.top, strip, face.height)
        : Rect.fromLTWH(face.right + 6 - strip, face.top, strip, face.height);
    canvas.drawRRect(
      RRect.fromRectAndRadius(edge, const Radius.circular(sleeveCorner)),
      Paint()
        ..color = Colors.black.withValues(alpha: dark ? .42 : .13)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 9),
    );
  }

  @override
  bool shouldRepaint(_SleeveShadow oldDelegate) =>
      dark != oldDelegate.dark || shape.shouldReclip(oldDelegate.shape);
}

/// A lazy list whose rows change size while they are on screen, and whose
/// leading row waits at the edge until the next one has covered it.
class _SliverSleeves extends SliverMultiBoxAdaptorWidget {
  const _SliverSleeves({
    required super.delegate,
    required this.itemExtentBuilder,
    required this.layout,
  });

  final ItemExtentBuilder itemExtentBuilder;
  final Listenable layout;

  @override
  _RenderSliverSleeves createRenderObject(BuildContext context) =>
      _RenderSliverSleeves(
        childManager: context as SliverMultiBoxAdaptorElement,
        itemExtentBuilder: itemExtentBuilder,
        changes: layout,
      );

  @override
  void updateRenderObject(
    BuildContext context,
    _RenderSliverSleeves renderObject,
  ) => renderObject
    ..itemExtentBuilder = itemExtentBuilder
    ..changes = layout;
}

class _RenderSliverSleeves extends RenderSliverVariedExtentList {
  _RenderSliverSleeves({
    required super.childManager,
    required super.itemExtentBuilder,
    required Listenable changes,
  }) : _changes = changes;

  Listenable _changes;
  set changes(Listenable value) {
    if (value == _changes) return;
    if (attached) _changes.removeListener(markNeedsLayout);
    _changes = value;
    if (attached) _changes.addListener(markNeedsLayout);
  }

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _changes.addListener(markNeedsLayout);
  }

  @override
  void detach() {
    _changes.removeListener(markNeedsLayout);
    super.detach();
  }

  @override
  double childMainAxisPosition(RenderBox child) {
    final at = super.childMainAxisPosition(child);
    final edge = math.max(0.0, constraints.overlap);
    if (at >= edge) return at;
    final extent = constraints.axis == Axis.vertical
        ? child.size.height
        : child.size.width;
    return at + extent > edge ? edge : at;
  }
}
