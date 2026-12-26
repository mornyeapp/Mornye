import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:mornye/providers/profile_overview_provider.dart';
import 'package:mornye/screens/onboarding/onboarding_motion.dart';
import 'package:mornye/screens/settings/profile/profile_figures.dart';

const double _turn = math.pi * 2;

/// The beads of the ring. Every face puts the same ones somewhere else, so
/// one face turns into the next.
const profileBeads = 48;

/// How large the ring is: the distance of its beads from the middle, and the
/// length of the longest.
typedef RingSize = ({double inner, double reach});

/// One bead: its angle, clockwise from the top, its length as a share of the
/// ring's reach, its width, and the slice it belongs to, or -1.
class RingBead {
  RingBead(this.angle, this.length, this.width, this.color, this.slice);

  double angle;
  double length;
  double width;
  Color color;
  int slice;
}

/// The colours of the ring, from the theme.
class RingInk {
  RingInk(this.scheme);

  final ColorScheme scheme;

  late final bool _dark = scheme.brightness == Brightness.dark;
  late final Color row = Color.alphaBlend(
    scheme.onSurface.withValues(alpha: _dark ? .09 : .07),
    scheme.surface,
  );

  Color get lead => scheme.primary;

  /// The slices the headline is not about.
  late final Color soft = Color.lerp(row, scheme.primary, _dark ? .42 : .38)!;
  late final Color ball = Color.lerp(row, scheme.primary, _dark ? .36 : .32)!;
  late final Color era = Color.lerp(row, scheme.tertiary, _dark ? .5 : .45)!;
  late final Color quiet = Color.lerp(row, scheme.onSurface, .09)!;

  /// The genres, most heard first. The rest of them stays quiet.
  late final genres = [
    scheme.primary,
    scheme.tertiary,
    Color.lerp(scheme.primary, scheme.onSurface, .55)!,
    Color.lerp(scheme.tertiary, scheme.surface, .42)!,
    Color.lerp(scheme.primary, scheme.surface, .5)!,
    Color.lerp(scheme.tertiary, scheme.onSurface, .5)!,
  ];
}

/// The ring at rest on each face, worked out once for [figures].
class RingLayout {
  RingLayout(this.figures);

  final ProfileFigures figures;

  late final _groups = <ProfileFace, List<({double angle, int slice, int at})>>{
    for (final face in [ProfileFace.genres, ProfileFace.sound])
      if (figures.slices[face] case final slices?) face: _shareOut(slices),
  };

  late final _most = {
    for (final MapEntry(:key, :value) in figures.slices.entries)
      key: value.fold<int>(
        1,
        // The rest of the genres may add up to more than the first of them.
        (most, slice) => key == ProfileFace.genres && slice.name == null
            ? most
            : math.max(most, slice.amount),
      ),
  };

  /// Hands the beads out by share, each slice in a group with a little air
  /// around it.
  static List<({double angle, int slice, int at})> _shareOut(
    List<ProfileSlice> slices,
  ) {
    final total = slices.fold(0, (sum, slice) => sum + slice.amount);
    final counts = [
      for (final slice in slices)
        slice.amount == 0
            ? 0
            : math.max(1, (slice.amount / total * profileBeads).round()),
    ];
    var left = profileBeads - counts.fold<int>(0, (sum, count) => sum + count);
    // What rounding left over goes to the largest group.
    while (left != 0) {
      final largest = counts.indexOf(counts.reduce(math.max));
      counts[largest] += left.sign;
      left -= left.sign;
    }
    final groups = counts.where((count) => count > 0).length;
    final gap = groups > 1 ? .075 : 0.0;
    final step = (_turn - gap * groups) / profileBeads;
    final placed = <({double angle, int slice, int at})>[];
    var angle = gap / 2;
    for (final (slice, count) in counts.indexed) {
      for (var i = 0; i < count; i++) {
        placed.add((angle: angle + step / 2, slice: slice, at: i));
        angle += step;
      }
      if (count > 0) angle += gap;
    }
    return placed;
  }

  int _amount(ProfileFace face, int slice) =>
      figures.slices[face]![slice].amount;

  double _share(ProfileFace face, int slice) =>
      math.min(1, _amount(face, slice) / _most[face]!);

  late final _week = figures.slices[ProfileFace.week]!;
  late final _least = _week.fold(
    _most[ProfileFace.week]!,
    (least, slice) => math.min(least, slice.amount),
  );

  /// How wide the ball of a weekday is, as a share of the reach.
  double _ball(int day) {
    final spread = _most[ProfileFace.week]! - _least;
    return spread <= 0 ? .8 : .5 + .6 * (_week[day].amount - _least) / spread;
  }

  /// Bead [i] of [face] at [time], in a ring of [size]. Without a face the
  /// ring is a circle of quiet dots.
  RingBead bead(
    ProfileFace? face,
    int i,
    RingSize size,
    RingInk ink,
    double time,
  ) {
    final lap = _turn * size.inner;
    if (face == null || !figures.slices.containsKey(face)) {
      final wave = .03 * math.sin(time * 9 * _drift + i * .8);
      return RingBead(i / profileBeads * _turn, .1 + wave, 6, ink.quiet, -1);
    }
    final slices = figures.slices[face]!;
    switch (face) {
      case ProfileFace.day:
        final hour = i >> 1;
        return RingBead(
          hour / 24 * _turn,
          .16 + .84 * _share(face, hour),
          lap / 24 * .62,
          slices[hour].leads ? ink.lead : ink.soft,
          hour,
        );
      case ProfileFace.week:
        final day = i * 7 ~/ profileBeads;
        final ball = _ball(day);
        return RingBead(
          (day + .5) / 7 * _turn,
          ball,
          ball * size.reach,
          slices[day].leads ? ink.lead : ink.ball,
          day,
        );
      case ProfileFace.month:
        final count = slices.length;
        final day = i * count ~/ profileBeads;
        final silent = slices[day].amount == 0;
        return RingBead(
          (day + .5) / count * _turn,
          silent ? .1 : .2 + .8 * _share(face, day),
          lap / count * .62,
          slices[day].leads
              ? ink.lead
              : silent
              ? ink.quiet
              : ink.soft,
          day,
        );
      case ProfileFace.genres:
        final (:angle, :slice, :at) = _groups[face]![i];
        final wave = .12 * math.sin(time * 7 * _drift + slice * 2 + at * .55);
        return RingBead(
          angle,
          .24 + .6 * math.pow(_share(face, slice), .7) + wave,
          lap / profileBeads * .66,
          slices[slice].name == null ? ink.quiet : ink.genres[slice],
          slice,
        );
      case ProfileFace.decades:
        final count = slices.length;
        final decade = i * count ~/ profileBeads;
        final first = (decade * profileBeads / count).ceil();
        final beads = ((decade + 1) * profileBeads / count).ceil() - first;
        // A bell over each decade, as wide as its part of the ring.
        final aside = (i - first - (beads - 1) / 2) * 8 / beads;
        return RingBead(
          (decade + .5 + aside * .112) / count * _turn,
          .13 + .87 * _share(face, decade) * math.exp(-aside * aside / 7),
          lap / profileBeads * .62,
          slices[decade].leads ? ink.lead : ink.era,
          decade,
        );
      case ProfileFace.sound:
        final (:angle, :slice, :at) = _groups[face]![i];
        final tier = ProfileQuality.values[slice];
        // The better the sound, the taller its wave.
        final (level, swing, speed, width, color) = switch (tier) {
          ProfileQuality.hiRes => (.62, .38, 1.25, .62, ink.lead),
          ProfileQuality.lossless => (.44, .22, .8, .62, ink.scheme.tertiary),
          ProfileQuality.lossy => (.14, 0.0, 0.0, .5, ink.quiet),
        };
        return RingBead(
          angle,
          level + swing * math.sin(time * 14 * _drift + at * speed),
          lap / profileBeads * width,
          color,
          slice,
        );
    }
  }

  /// Where the slices of [face] are named around the ring: the angle, the
  /// distance as a share of the reach, and how far past it.
  List<({int slice, double angle, double out, double past})> labels(
    ProfileFace face,
  ) => switch (face) {
    ProfileFace.day => [
      for (final hour in const [0, 6, 12, 18])
        (
          slice: hour,
          angle: hour / 24 * _turn,
          out: .16 + .84 * _share(face, hour),
          past: hour % 12 == 0 ? 14 : 25,
        ),
    ],
    ProfileFace.week => [
      for (var day = 0; day < 7; day++)
        (
          slice: day,
          angle: (day + .5) / 7 * _turn,
          out: _ball(day) / 2,
          past: 0,
        ),
    ],
    ProfileFace.decades => [
      for (var i = 0; i < figures.decades.length; i++)
        (
          slice: i,
          angle: (i + .5) / figures.decades.length * _turn,
          out: .13 + .87 * _share(face, i),
          past: 14,
        ),
    ],
    _ => const [],
  };
}

/// One wave of the ring's drift takes a whole number of these a second, so
/// [ringLoop] ends where it began.
const double _drift = _turn / ringLoop;

/// The seconds after which the drift of the ring repeats.
const double ringLoop = 40;

double _nearest(double angle, double other) {
  final gap = (other - angle) % _turn;
  return angle + (gap > math.pi ? gap - _turn : gap);
}

/// The ring as it stands and moves: which face it shows, the slice somebody
/// points at, and how far it is open.
class ProfileRing extends ChangeNotifier {
  ProfileFigures _figures = ProfileFigures.empty;
  RingLayout _layout = RingLayout(ProfileFigures.empty);

  ProfileFace? _face;
  int _selected = -1;

  /// The dial and its touch target disappear together on the way to the bar.
  static double clarityAt(double dock) => (1 - dock * 1.7).clamp(0.0, 1.0);
  final visibility = ValueNotifier(true);
  bool get visible => visibility.value;

  @override
  void dispose() {
    visibility.dispose();
    super.dispose();
  }

  /// The turn a finger or a change of face gives it.
  final turn = StageSpring(0, stiffness: 120, damping: .7);

  /// How far the beads reach out from under the picture.
  StageSpring open = StageSpring(0, stiffness: 60, damping: .82);

  /// Lets the beads out or draws them in, as quickly as [stiffness] says.
  void openTo(double target, {required double stiffness}) {
    if (target == open.target) return;
    open = StageSpring(open.value, stiffness: stiffness, damping: .82)
      ..velocity = open.velocity
      ..target = target;
  }

  List<RingBead> _drawn = const [];
  List<RingBead>? _from;
  double _changed = 9;
  int _way = 1;
  final _shown = List.filled(profileBeads, 1.0);
  bool _lighting = false;
  RingSize? _laid;
  ColorScheme? _scheme;
  double _time = 0;

  /// The seconds a change of face takes.
  static const double _change = 1.3;

  ProfileFace? get face => _face;
  int get selected => _selected;
  // A press belongs to one set of slices, even when two quick changes
  // bring back the same face before the first finger lifts.
  int _revision = 0;
  int get revision => _revision;
  ProfileFigures get figures => _figures;
  RingLayout get layout => _layout;

  /// The beads as they were last drawn.
  List<RingBead> get beads => _drawn;

  /// How far the change to [face] is, for the names around the ring.
  double get settled => smooth(segment(_changed, .18, .5));

  /// The face it comes from, while its names go.
  ProfileFace? get leaving =>
      _changed < _leaving && _figures.slices.containsKey(_before)
      ? _before
      : null;
  double get left => 1 - segment(_changed, 0, _leaving);
  static const double _leaving = .14;
  ProfileFace? _before;

  /// Whether the face drifts at rest.
  bool get drifts =>
      _face == null ||
      _face == ProfileFace.genres ||
      _face == ProfileFace.sound;

  // While held, only another pointer event can change the angle. The
  // other springs still need frames if the face is opening or lighting up.
  bool isSettling({bool held = false}) =>
      (!held && !turn.isResting) ||
      !open.isResting ||
      _changed < _change ||
      _lighting;

  double _light(RingBead bead) =>
      _selected < 0 || bead.slice == _selected ? 1 : .3;

  /// Takes new numbers; the ring moves on from where it stands.
  set figures(ProfileFigures figures) {
    if (figures == _figures) return;
    _figures = figures;
    _layout = RingLayout(figures);
    _leave(1);
    if (!figures.slices.containsKey(_face)) {
      _face = figures.faces.firstOrNull;
    }
    _selected = -1;
  }

  void _leave(int way) {
    _revision++;
    _before = _face;
    _laid = null;
    _lighting = true;
    _from = _drawn.isEmpty ? null : _drawn;
    _changed = _from == null ? 9 : 0;
    _way = way;
  }

  void show(ProfileFace face) {
    if (face == _face || !_figures.slices.containsKey(face)) return;
    final faces = _figures.faces;
    _leave(faces.indexOf(face) < faces.indexOf(_face ?? face) ? -1 : 1);
    _face = face;
    _selected = -1;
    turn.velocity -= _way * .5;
  }

  /// The face [by] places on, around the end.
  void showNext(int by) {
    final faces = _figures.faces;
    if (faces.length < 2) return;
    final at = (faces.indexOf(_face!) + by) % faces.length;
    show(faces[at]);
    _way = by.sign;
  }

  /// Points at [slice], or at none with -1. Returns whether that changed.
  bool select(int slice) {
    if (slice == _selected) return false;
    _selected = slice;
    _lighting = true;
    return true;
  }

  void step(double seconds, {bool held = false, bool drifting = true}) {
    if (!held && !isSettling() && !(visible && drifting && drifts)) return;
    if (seconds.isInfinite) {
      _changed = 9;
    } else {
      _changed = math.min(9, _changed + seconds);
    }
    if (_lighting) {
      _lighting = false;
      final along = seconds.isInfinite ? 1.0 : 1 - math.exp(-seconds * 16);
      for (var i = 0; i < _drawn.length; i++) {
        final target = _light(_drawn[i]);
        final next = mix(_shown[i], target, along);
        if ((target - next).abs() > .01) {
          _shown[i] = next;
          _lighting = true;
        } else {
          _shown[i] = target;
        }
      }
    }
    if (!held) turn.step(seconds);
    open.step(seconds);
    if (visible) notifyListeners();
  }

  /// The slice under a finger [at] from the middle, or -1.
  int sliceAt(Offset at, RingSize size) {
    if (!visible || _laid == null || _face == null) return -1;
    final away = at.distance;
    if (away < size.inner - 10 || away > size.inner + size.reach + 22) {
      return -1;
    }
    final angle = math.atan2(at.dx, -at.dy) - turn.value;
    var nearest = double.infinity;
    var slice = -1;
    for (final bead in _drawn) {
      final gap = (_nearest(angle, bead.angle) - angle).abs();
      if (gap < nearest) {
        nearest = gap;
        slice = bead.slice;
      }
    }
    return slice;
  }

  /// Works out the beads of this moment.
  void lay(RingSize size, RingInk ink, double time) {
    final from = _from;
    // A rotation, a change of selection or motion in another part of the
    // page does not change the geometry of a settled face.
    if (from == null &&
        _laid == size &&
        _scheme == ink.scheme &&
        (!drifts || _time == time)) {
      return;
    }
    final changing = from != null && _changed < _change;
    if (!changing) _from = null;
    _laid = size;
    _scheme = ink.scheme;
    _time = time;
    _drawn = [
      for (var i = 0; i < profileBeads; i++)
        _moved(
          _layout.bead(_face, i, size, ink, time),
          changing ? from[i] : null,
          i,
        ),
    ];
  }

  RingBead _moved(RingBead bead, RingBead? from, int i) {
    if (from == null) return bead;
    final along = springAt(
      _changed - (_way > 0 ? i : profileBeads - 1 - i) * .0052,
      stiffness: 150,
      damping: .74,
    );
    final start = _nearest(bead.angle, from.angle);
    return bead
      ..angle = mix(start, bead.angle, along)
      ..length = math.max(.02, mix(from.length, bead.length, along))
      ..width = math.max(2, mix(from.width, bead.width, along))
      ..color = Color.lerp(from.color, bead.color, along.clamp(0, 1))!;
  }

  /// Paints the ring around [middle], [shown] of it, as faint as [clarity]
  /// says.
  void paint(
    Canvas canvas,
    Offset middle,
    RingSize size,
    RingInk ink, {
    double shown = 1,
    double clarity = 1,
  }) {
    if (shown <= 0 || open.value <= 0) return;
    canvas
      ..save()
      ..translate(middle.dx, middle.dy);
    final paint = Paint();
    for (final (i, bead) in _drawn.indexed) {
      // The beads on top come out first and those below last.
      final late = (i - profileBeads / 2).abs() / (profileBeads / 2) * .5;
      final out =
          math.max(0.0, (open.value * 1.5 - late) / (1.5 - late)) * shown;
      final chosen = _selected >= 0 && bead.slice == _selected;
      final length = bead.length * size.reach * out * (chosen ? 1.06 : 1);
      if (length < .6) continue;
      final width = bead.width * (out * 2).clamp(0, 1);
      final color = chosen
          ? Color.lerp(bead.color, ink.scheme.onSurface, .2)!
          : bead.color;
      paint.color = Color.lerp(ink.scheme.surface, color, _shown[i] * clarity)!;
      canvas
        ..save()
        ..rotate(bead.angle + turn.value)
        ..drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromLTWH(-width / 2, -size.inner - length, width, length),
            Radius.circular(math.min(width, length) / 2),
          ),
          paint,
        )
        ..restore();
    }
    canvas.restore();
  }
}
