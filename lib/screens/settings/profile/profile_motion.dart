import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';
import 'package:mornye/screens/onboarding/onboarding_motion.dart';
import 'package:mornye/screens/onboarding/onboarding_shapes.dart';
import 'package:mornye/screens/onboarding/stage_clock.dart';
import 'package:mornye/screens/settings/profile/profile_figures.dart';
import 'package:mornye/screens/settings/profile/profile_ring.dart';
import 'package:mornye/theme/app_motion.dart';
import 'package:mornye/theme/material_motion.dart';
import 'package:mornye/widgets/transition_tap_guard.dart';

/// The shapes the photo can have, in the order they stand around it.
const profilePhotoShapes = [
  SoftShape.circle,
  SoftShape.cookie9,
  SoftShape.clover,
  SoftShape.sun,
  SoftShape.cookie4,
  SoftShape.flower,
  SoftShape.hexagon,
  SoftShape.arch,
];

/// What the ring shows: its face, and the slice somebody points at, or -1.
typedef RingSight = ({ProfileFace? face, int slice});

/// What follows the ring. Each comes up when it is first on the screen, and
/// the first two drift while they are.
enum ProfilePart { goals, artists, songs, ways }

/// The editor and the fading parts need the exact value for paint, but
/// their controls only change as the spring crosses these points.
class ProfileEditProgress extends ValueNotifier<double> {
  ProfileEditProgress() : super(0);

  final dimmed = ValueNotifier(false);
  final controls = ValueNotifier((shown: false, enabled: false));

  @override
  set value(double value) {
    if (value == super.value) return;
    super.value = value;
    dimmed.value = value > .1;
    controls.value = (shown: value > .01, enabled: value >= .4);
  }

  @override
  void dispose() {
    controls.dispose();
    dimmed.dispose();
    super.dispose();
  }
}

/// Fades [child] in where it stands once it is known, and out again. What is
/// there from the start comes with the page.
class ProfileArrival extends StatefulWidget {
  const ProfileArrival({super.key, required this.child});

  final Widget? child;

  @override
  State<ProfileArrival> createState() => _ProfileArrivalState();
}

class _ProfileArrivalState extends State<ProfileArrival>
    with SingleTickerProviderStateMixin {
  // Data can return during the fade. Keep one copy and reverse in place.
  Widget? _last;
  AnimationController? _fade;

  @override
  void didUpdateWidget(ProfileArrival oldWidget) {
    super.didUpdateWidget(oldWidget);
    final show = widget.child != null;
    if (show == (oldWidget.child != null)) return;
    final fade = _fade ??= AnimationController(vsync: this, value: show ? 0 : 1)
      ..addStatusListener((status) {
        if (status.isDismissed) setState(() => _last = null);
      });
    fade.duration = ProfileMotion.fade(context).duration;
    show ? fade.forward() : fade.reverse();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final fade = _fade;
    if (fade != null &&
        fade.isAnimating &&
        ProfileMotion.fade(context).duration == Duration.zero) {
      fade.value = widget.child == null ? 0 : 1;
    }
  }

  @override
  void dispose() {
    _fade?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final leaving = widget.child == null;
    if (!leaving) _last = widget.child;
    if (_last == null) return const SizedBox.shrink();
    return TransitionTapGuard(
      ignoring: leaving,
      child: ExcludeFocus(
        excluding: leaving,
        child: FadeTransition(
          opacity: _fade ?? kAlwaysCompleteAnimation,
          child: _last,
        ),
      ),
    );
  }
}

/// The one clock of the profile: it draws every frame while something moves,
/// calmly while the ring, the water and the covers only drift, and not at all
/// once nobody has touched the page for a while.
class ProfileMotion extends ChangeNotifier {
  ProfileMotion(TickerProvider vsync, {SoftShape shape = SoftShape.circle})
    : shape = ShapeMorph(shape, stiffness: 190, damping: .55) {
    _clock = StageClock(vsync, _tick, settleSeconds: 0);
  }

  late final StageClock _clock;

  static const _none = AppMotionSpec(Duration.zero, Curves.linear);

  static AppMotionSpec shift(BuildContext context) =>
      MaterialMotionScope.of(
        context,
        MotionArea.pages,
      ).atLeast(MaterialMotionTier.mid)
      ? AppMotion.spatial(context, _none)
      : _none;

  static AppMotionSpec fade(BuildContext context) =>
      MaterialMotionScope.of(
        context,
        MotionArea.pages,
      ).atLeast(MaterialMotionTier.mid)
      ? AppMotion.effects(context, _none)
      : _none;

  final ring = ProfileRing();
  final goals = [for (final goal in ProfileGoal.values) GoalMotion(goal)];
  final crowd = ProfileCrowd();

  /// The outline of the photo.
  final ShapeMorph shape;
  late final outline = ValueNotifier(shape.path);

  /// How far the page is changed over to editing.
  final editing = StageSpring(0, stiffness: 170, damping: .86);

  /// A press can end after Edit starts, even before the controls rebuild.
  bool get browsing => editing.target == 0;

  /// [editing] for the widgets that only follow it, from 0 to 1.
  final edited = ProfileEditProgress();

  /// What the words under the ring are about.
  final sight = ValueNotifier<RingSight>((face: null, slice: -1));

  /// Moving between slices changes the words, but not the row of buttons.
  final face = ValueNotifier<ProfileFace?>(null);

  /// The seconds of drift so far.
  double time = 0;

  final _shapesOut = ValueNotifier(9.0);
  final _starts = List.filled(profilePhotoShapes.length, 0.0);
  double _closingFrom = 1;

  /// Each shape comes up in turn. Cancel can arrive before some have even
  /// started, and Edit can bring them back before they have finished leaving.
  void edit(bool show) {
    for (var i = 0; i < _starts.length; i++) {
      _starts[i] = _scale(i);
    }
    editing.target = show ? 1 : 0;
    if (show) {
      _shapesOut.value = 0;
    } else {
      _closingFrom = edited.value;
    }
  }

  double _scale(int index) {
    if (browsing) {
      if (_closingFrom == 0) return 0;
      return _starts[index] * math.min(1, edited.value / _closingFrom);
    }
    final out = springAt(_shapesOut.value - .08 - index * .028, stiffness: 230);
    return math.max(0, mix(_starts[index], 1, out));
  }

  Animation<double> shapeScale(int index) => Animation.fromValueListenable(
    browsing ? edited : _shapesOut,
    transformer: (_) => _scale(index),
  );

  /// Whether a finger turns the ring.
  bool held = false;

  final _seen = <ProfilePart>{};
  final _arrived = <ProfilePart, double>{};
  final _frames = <ProfilePart, ValueNotifier<int>>{};

  /// The parts share one simulation. Only a visible part should ask its
  /// repaint boundaries to draw, even in a long, non-lazy scroll view.
  Listenable framesFor(ProfilePart part) =>
      _frames[part] ??= ValueNotifier<int>(0);

  /// The month bars finish rising once. The covers beside them keep moving.
  final barsIn = ValueNotifier<double>(-1);

  /// The seconds since [part] was first on the screen, or -1 before.
  double since(ProfilePart part) => _arrived[part] ?? -1;

  bool hasArrived(ProfilePart part) => _arrived.containsKey(part);

  /// Whether [part] is on the screen. The first time it comes up.
  void see(ProfilePart part, {required bool seen}) {
    if (seen == _seen.contains(part)) return;
    if (!seen) {
      _seen.remove(part);
      return;
    }
    _seen.add(part);
    _arrived.putIfAbsent(part, () => 0);
    if (part == ProfilePart.goals) _fill();
    wake();
  }

  bool _still = false;
  bool _drift = false;

  void dockRing(double dock) {
    final visible = ProfileRing.clarityAt(dock) > 0;
    if (visible == ring.visible) return;
    ring.visibility.value = visible;
    // A short window can hide the ring before a chart comes into view.
    // Resume any remaining drift without starting another twenty seconds.
    if (visible && ring.drifts && _drift && _awake > 0 && !_clock.isActive) {
      _clock.wake();
    }
  }

  /// A covered page rests. A page on its way back to Settings still needs
  /// to close its ring while its photo travels back.
  void sync(BuildContext context) {
    final still = !MaterialMotionScope.allows(
      context,
      MaterialMotionTier.mid,
      MotionArea.pictures,
    );
    _drift =
        !still &&
        MaterialMotionScope.of(
          context,
          MotionArea.pictures,
        ).atLeast(MaterialMotionTier.high);
    _clock.sync(
      context,
      enabled: !still,
      leaving: ModalRoute.isActiveOf(context) == false,
    );
    if (_still == still) return;
    _still = still;
    wake();
  }

  /// How long the page drifts after the last touch, and how long the drift
  /// takes to come to rest.
  static const double _awakeSeconds = 20;
  static const double _easeSeconds = 2;

  double _awake = 0;
  bool _disposed = false;

  @visibleForTesting
  bool get isMoving => _clock.isActive;

  bool get _settling =>
      ring.isSettling(held: held) ||
      !shape.isResting ||
      !editing.isResting ||
      (!browsing && _shapesOut.value < 1.4) ||
      _arrived.values.any((seconds) => seconds < 1.4) ||
      crowd.isSettling ||
      goals.any((goal) => goal.isSettling);

  List<ProfileGoalFact> _facts = const [];

  /// Progress can change without any of the ring's slices changing. Only
  /// ask for a frame if the new levels are on screen and need to move.
  bool updateFacts(List<ProfileGoalFact> facts) {
    _facts = facts;
    return _seen.contains(ProfilePart.goals) && _fill();
  }

  bool _fill() {
    var changed = false;
    for (final (i, fact) in _facts.indexed) {
      final level = goals[i].level;
      if (level.target == fact.share) continue;
      level.target = fact.share;
      changed = true;
    }
    return changed;
  }

  /// Changes what the ring shows.
  void look(void Function(ProfileRing ring) change) {
    final before = ring.revision;
    change(ring);
    if (ring.revision != before) held = false;
    face.value = ring.face;
    sight.value = (face: ring.face, slice: ring.selected);
    wake();
  }

  /// Lets the page move, after a touch or a change.
  void wake() {
    if (_disposed) return;
    _awake = _drift ? _awakeSeconds : 0;
    if (_still) {
      _step(double.infinity, drift: 0);
      if (SchedulerBinding.instance.schedulerPhase ==
          SchedulerPhase.persistentCallbacks) {
        SchedulerBinding.instance.addPostFrameCallback((_) {
          if (!_disposed) _paint();
        });
      } else {
        _paint();
      }
      return;
    }
    _clock.wake();
  }

  StagePace _tick(double seconds) {
    _awake = _drift ? math.max(0, _awake - seconds * MotionPace.timeScale) : 0;
    _step(seconds, drift: math.min(1, _awake / _easeSeconds));
    _paint();
    if (_settling) return StagePace.moving;
    if (_awake == 0 || !browsing) return StagePace.still;
    final drifting =
        ring.visible && ring.drifts ||
        _seen.any((part) => part != ProfilePart.songs);
    return drifting ? StagePace.waiting : StagePace.still;
  }

  void _paint() {
    for (final part in _seen) {
      final frame = _frames[part];
      if (frame != null) frame.value++;
      if (part == ProfilePart.ways) {
        barsIn.value = math.min(1.4, since(part));
      }
    }
    notifyListeners();
  }

  void _step(double seconds, {required double drift}) {
    if (seconds.isFinite) {
      time += seconds * drift;
      _shapesOut.value = math.min(9, _shapesOut.value + seconds);
      for (final part in _arrived.keys) {
        _arrived[part] = math.min(9, _arrived[part]! + seconds);
      }
    } else {
      _shapesOut.value = 9;
      for (final part in _arrived.keys) {
        _arrived[part] = 9;
      }
    }
    ring.step(seconds, held: held, drifting: drift > 0);
    if (!shape.isResting) {
      shape.step(seconds);
      outline.value = shape.path;
    }
    editing.step(seconds);
    edited.value = editing.value.clamp(0, 1);
    crowd.step(seconds);
    for (final goal in goals) {
      goal.step(seconds);
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _clock.dispose();
    for (final frame in _frames.values) {
      frame.dispose();
    }
    barsIn.dispose();
    ring.dispose();
    outline.dispose();
    edited.dispose();
    _shapesOut.dispose();
    sight.dispose();
    face.dispose();
    super.dispose();
  }
}

/// One shape under "All time": its water and the side it shows.
class GoalMotion {
  GoalMotion(this.goal);

  final ProfileGoal goal;

  /// How full it is.
  final level = StageSpring(0, stiffness: 34, damping: .9);

  /// 0 shows how much there is, 1 how much is left.
  final flip = StageSpring(0, stiffness: 90, damping: .62);

  bool get isSettling => !level.isResting || !flip.isResting;

  void turn() => flip.target = flip.target == 0 ? 1 : 0;

  void step(double seconds) {
    level.step(seconds);
    flip.step(seconds);
  }
}

/// Artists as shapes that stand as close together as they can, around the
/// one somebody points at.
class ProfileCrowd {
  List<String> _names = const [];

  /// Their radii at rest, as shares of the largest, most heard first.
  List<double> _shares = const [];
  List<StageSpring> _grown = const [];
  List<Offset> places = const [];
  Size _room = Size.zero;
  int _selected = 0;
  double _moved = 0;

  int get selected => _selected;

  /// How much the one that is pointed at grows.
  static const double _large = 1.17;
  static const double _small = .97;

  set selected(int selected) {
    if (selected == _selected || selected >= _grown.length) return;
    _selected = selected;
    for (final (i, grown) in _grown.indexed) {
      grown.target = i == selected ? _large : _small;
    }
    _moved = 1;
  }

  bool get isSettling =>
      _moved > .03 || _grown.any((grown) => !grown.isResting);

  /// The largest radius a shape takes in [room].
  static double largest(Size room) =>
      math.min(room.width * .2, room.height * .315);

  double radius(int i) => largest(_room) * _shares[i] * _grown[i].value;

  /// Sets who stands here, by how much they were heard, and in what room.
  /// They are in their places from the start.
  void gather(List<int> amounts, Size room, {List<String> names = const []}) {
    assert(names.isEmpty || names.length == amounts.length);
    // The same artist can move to another place in the listening order
    // even when all the shares stay the same.
    final artist = _names.elementAtOrNull(_selected);
    final next = artist == null
        ? (_selected < amounts.length ? _selected : 0)
        : math.max(0, names.indexOf(artist));
    _names = names;
    final most = amounts.fold(1, math.max);
    final shares = [
      for (final amount in amounts) math.max(.42, math.sqrt(amount / most)),
    ];
    if (next == _selected && listEquals(shares, _shares) && room == _room) {
      return;
    }
    final fresh = shares.length != _shares.length;
    _shares = shares;
    _room = room;
    if (fresh) {
      _selected = next;
      _grown = [
        for (var i = 0; i < shares.length; i++)
          StageSpring(i == next ? _large : _small, stiffness: 150, damping: .7),
      ];
      places = [
        for (var i = 0; i < shares.length; i++)
          Offset(math.cos(i * 2.4) * (10 + i * 22), math.sin(i * 2.4) * i * 12),
      ];
    } else {
      selected = next;
    }
    _settle();
  }

  void _settle() {
    for (final grown in _grown) {
      grown.jump(grown.target);
    }
    _press(300);
    _moved = 0;
  }

  void step(double seconds) {
    if (!isSettling) return;
    if (seconds.isInfinite) {
      _settle();
      return;
    }
    for (final grown in _grown) {
      grown.step(seconds);
    }
    final before = places;
    // Three rounds at 60 frames a second, as many as the time asks for.
    final rounds = (seconds * 180).round().clamp(1, 9);
    _press(rounds);
    _moved = 0;
    for (final (i, place) in places.indexed) {
      _moved = math.max(_moved, (place - before[i]).distance / rounds);
    }
  }

  /// Draws them all to the middle and apart where they touch, and the crowd
  /// as a whole into the middle of its room.
  void _press(int rounds) {
    // Radii only change between frames. Keep the intermediate coordinates
    // in place through all the rounds that settle a new layout.
    final count = places.length;
    if (count == 0) return;
    final x = Float64List(count);
    final y = Float64List(count);
    final radii = Float64List(count);
    for (var i = 0; i < count; i++) {
      x[i] = places[i].dx;
      y[i] = places[i].dy;
      radii[i] = radius(i);
    }
    for (var round = 0; round < rounds; round++) {
      for (var i = 0; i < count; i++) {
        x[i] *= .976;
        y[i] *= .95;
      }
      for (var a = 0; a < count; a++) {
        for (var b = a + 1; b < count; b++) {
          final dx = x[b] - x[a];
          final dy = y[b] - y[a];
          final away = math.max(math.sqrt(dx * dx + dy * dy), .01);
          final over = (radii[a] + radii[b]) * .95 + 3 - away;
          if (over <= 0) continue;
          final push = over / away * .34;
          x[a] -= dx * push;
          y[a] -= dy * push;
          x[b] += dx * push;
          y[b] += dy * push;
        }
      }
      var left = double.infinity;
      var right = double.negativeInfinity;
      var top = double.infinity;
      var bottom = double.negativeInfinity;
      for (var i = 0; i < count; i++) {
        left = math.min(left, x[i] - radii[i]);
        right = math.max(right, x[i] + radii[i]);
        top = math.min(top, y[i] - radii[i]);
        bottom = math.max(bottom, y[i] + radii[i]);
      }
      final aside = Rect.fromLTRB(left, top, right, bottom).center * .2;
      for (var i = 0; i < count; i++) {
        final limitX = math.max(0.0, _room.width / 2 - radii[i]);
        final limitY = math.max(0.0, _room.height / 2 - radii[i]);
        x[i] = (x[i] - aside.dx).clamp(-limitX, limitX);
        y[i] = (y[i] - aside.dy).clamp(-limitY, limitY);
      }
    }
    places = [for (var i = 0; i < count; i++) Offset(x[i], y[i])];
  }
}
