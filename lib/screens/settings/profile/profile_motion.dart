import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';
import 'package:mornye/screens/onboarding/onboarding_motion.dart';
import 'package:mornye/screens/onboarding/onboarding_shapes.dart';
import 'package:mornye/screens/settings/profile/profile_figures.dart';
import 'package:mornye/screens/settings/profile/profile_ring.dart';
import 'package:mornye/theme/app_motion.dart';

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

/// The one clock of the profile: it draws every frame while something moves,
/// calmly while the ring, the water and the covers only drift, and not at all
/// once nobody has touched the page for a while.
class ProfileMotion extends ChangeNotifier {
  ProfileMotion(TickerProvider vsync, {SoftShape shape = SoftShape.circle})
    : shape = ShapeMorph(shape, stiffness: 190, damping: .55) {
    _ticker = vsync.createTicker(_tick);
  }

  late final Ticker _ticker;

  final ring = ProfileRing();
  final goals = [for (final goal in ProfileGoal.values) GoalMotion(goal)];
  final crowd = ProfileCrowd();

  /// The outline of the photo.
  final ShapeMorph shape;

  /// How far the page is changed over to editing.
  final editing = StageSpring(0, stiffness: 170, damping: .86);

  /// [editing] for the widgets that only follow it, from 0 to 1.
  final edited = ValueNotifier<double>(0);

  /// What the words under the ring are about.
  final sight = ValueNotifier<RingSight>((face: null, slice: -1));

  /// The seconds of drift so far.
  double time = 0;

  /// The seconds since the shapes around the photo came out.
  double shapesOut = 9;

  /// Whether a finger turns the ring.
  bool held = false;

  final _seen = <ProfilePart>{};
  final _arrived = <ProfilePart, double>{};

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

  /// Reduced motion: every change is there at once and nothing drifts.
  set still(bool still) {
    if (still == _still) return;
    _still = still;
    if (still) wake();
  }

  /// How long the page drifts after the last touch, and how long the drift
  /// takes to come to rest.
  static const double _awakeSeconds = 20;
  static const double _easeSeconds = 2;
  static const double _calmInterval = 1 / 31;

  double _awake = 0;
  double _due = 0;
  Duration _last = Duration.zero;
  bool _disposed = false;

  @visibleForTesting
  bool get isMoving => _ticker.isActive;

  bool get _settling =>
      held ||
      ring.isSettling ||
      !shape.isResting ||
      !editing.isResting ||
      shapesOut < 1.4 ||
      _arrived.values.any((seconds) => seconds < 1.4) ||
      crowd.isSettling ||
      goals.any((goal) => goal.isSettling);

  List<ProfileGoalFact> _facts = const [];

  /// Sets how full the goals are, which shows once they are seen.
  set facts(List<ProfileGoalFact> facts) {
    _facts = facts;
    if (hasArrived(ProfilePart.goals)) _fill();
  }

  void _fill() {
    for (final (i, fact) in _facts.indexed) {
      goals[i].level.target = fact.share;
    }
  }

  /// Changes what the ring shows.
  void look(void Function(ProfileRing ring) change) {
    change(ring);
    sight.value = (face: ring.face, slice: ring.selected);
    wake();
  }

  /// Lets the page move, after a touch or a change.
  void wake() {
    if (_disposed) return;
    if (_still) {
      _step(double.infinity, drift: 0);
      SchedulerBinding.instance.addPostFrameCallback((_) {
        if (!_disposed) notifyListeners();
      });
      return;
    }
    _awake = _awakeSeconds;
    if (_ticker.isActive) return;
    _last = Duration.zero;
    _due = 0;
    _ticker.start();
  }

  void _tick(Duration elapsed) {
    _due += math.min((elapsed - _last).inMicroseconds / 1e6, .1);
    _last = elapsed;
    final settling = _settling;
    if (!settling && _due < _calmInterval) return;
    final seconds = math.min(_due, .05);
    _awake = math.max(0, _awake - _due);
    _due = 0;
    _step(
      seconds / MotionPace.timeScale,
      drift: math.min(1, _awake / _easeSeconds),
    );
    notifyListeners();
    if (settling) return;
    if (_awake == 0 || !ring.drifts && _seen.isEmpty) _ticker.stop();
  }

  void _step(double seconds, {required double drift}) {
    if (seconds.isFinite) {
      time += seconds * drift;
      shapesOut = math.min(9, shapesOut + seconds);
      for (final part in _arrived.keys) {
        _arrived[part] = math.min(9, _arrived[part]! + seconds);
      }
    } else {
      shapesOut = 9;
      for (final part in _arrived.keys) {
        _arrived[part] = 9;
      }
    }
    ring.step(seconds, held: held);
    shape.step(seconds);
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
    _ticker.dispose();
    edited.dispose();
    sight.dispose();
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
  void gather(List<int> amounts, Size room) {
    final most = amounts.fold(1, math.max);
    final shares = [
      for (final amount in amounts) math.max(.42, math.sqrt(amount / most)),
    ];
    if (listEquals(shares, _shares) && room == _room) return;
    final fresh = shares.length != _shares.length;
    _shares = shares;
    _room = room;
    if (fresh) {
      _selected = 0;
      _grown = [
        for (var i = 0; i < shares.length; i++)
          StageSpring(i == 0 ? _large : _small, stiffness: 150, damping: .7),
      ];
      places = [
        for (var i = 0; i < shares.length; i++)
          Offset(math.cos(i * 2.4) * (10 + i * 22), math.sin(i * 2.4) * i * 12),
      ];
    }
    _settle();
  }

  void _settle() {
    for (final grown in _grown) {
      grown.jump(grown.target);
    }
    for (var i = 0; i < 300; i++) {
      _press();
    }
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
    for (var i = 0; i < rounds; i++) {
      _press();
    }
    _moved = 0;
    for (final (i, place) in places.indexed) {
      _moved = math.max(_moved, (place - before[i]).distance / rounds);
    }
  }

  /// Draws them all to the middle and apart where they touch, and the crowd
  /// as a whole into the middle of its room.
  void _press() {
    final at = [
      for (final place in places) Offset(place.dx * .976, place.dy * .95),
    ];
    for (var a = 0; a < at.length; a++) {
      for (var b = a + 1; b < at.length; b++) {
        final gap = at[b] - at[a];
        final away = math.max(gap.distance, .01);
        final over = (radius(a) + radius(b)) * .95 + 3 - away;
        if (over <= 0) continue;
        final push = gap * (over / away * .34);
        at[a] -= push;
        at[b] += push;
      }
    }
    var bounds = Rect.zero;
    for (final (i, place) in at.indexed) {
      final shape = Rect.fromCircle(center: place, radius: radius(i));
      bounds = i == 0 ? shape : bounds.expandToInclude(shape);
    }
    final aside = bounds.center * .2;
    for (final (i, place) in at.indexed) {
      final x = math.max(0.0, _room.width / 2 - radius(i));
      final y = math.max(0.0, _room.height / 2 - radius(i));
      at[i] = Offset(
        (place.dx - aside.dx).clamp(-x, x),
        (place.dy - aside.dy).clamp(-y, y),
      );
    }
    places = at;
  }
}
