import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/semantics.dart' show SemanticsProperties;
import 'package:material_ui/material_ui.dart';
import 'package:mornye/screens/onboarding/onboarding_motion.dart';
import 'package:mornye/screens/onboarding/onboarding_shapes.dart';
import 'package:mornye/screens/onboarding/stage_glyphs.dart';
import 'package:mornye/widgets/cover_poster.dart';

part 'home_places_painter.dart';

/// What fills a place: a song's cover, or a mark for something without one.
class HomePlaceArt {
  HomePlaceArt({
    required this.id,
    required this.label,
    required ImageProvider? image,
    required this.icon,
  }) : _provider = image {
    // Nothing to wait for: the mark stands in.
    if (image == null) ready = true;
  }

  final String id;

  /// The name a screen reader says.
  final String label;
  final IconData icon;

  final ImageProvider? _provider;
  CoverPoster? _poster;
  ImageInfo? _info;

  /// Whether the cover can be drawn, or is known not to load.
  bool ready = false;

  ui.Image? get picture => _info?.image;

  void load(ImageConfiguration configuration, VoidCallback onReady) {
    if (_poster != null || _provider == null) return;
    void settle() {
      ready = true;
      onReady();
    }

    final poster = _poster = CoverPoster(
      _provider,
      configuration: configuration,
      onImage: (info, _) {
        _info?.dispose();
        _info = info;
        settle();
      },
      onError: settle,
    );
    poster.listen();
  }

  void dispose() {
    _poster?.dispose();
    _poster = null;
    _info?.dispose();
    _info = null;
  }
}

/// The cover of a shelf that a place turns into.
abstract interface class HomePlaceSlot {
  /// Where the cover is on the screen, null while it is not laid out.
  Rect? get rect;
  BorderRadius get radius;

  /// The cover's outline where that is no rectangle, as in a mix's picture.
  SoftShape? get shape;
  HomePlaceArt? get art;

  /// Whether the section around the cover has come in, so that it can take
  /// over without a dip.
  bool get arrived;

  /// Whether what lies there looks different, so the place fades over it.
  bool get dissolves;
}

/// What sets the places of one kind of screen apart.
class HomePlacesForm {
  const HomePlacesForm._({
    required this.shapes,
    required this.slotOf,
    required this.leaving,
    required this.share,
    required this.flight,
  });

  /// A phone's and a tablet's, whose places become six covers of Quick play
  /// and three of Recently added.
  static const touch = HomePlacesForm._(
    shapes: [
      SoftShape.cookie9,
      SoftShape.arch,
      SoftShape.circle,
      SoftShape.heart,
      SoftShape.clover,
      SoftShape.hexagon,
      SoftShape.diamond,
      SoftShape.sun,
      SoftShape.flower,
    ],
    slotOf: [0, 1, 3, 2, 4, 5, 6, 7, 8],
    leaving: [
      (6, 0),
      (7, .035),
      (8, .07),
      (3, .105),
      (5, .14),
      (4, .175),
      (0, .21),
      (2, .245),
      (1, .28),
    ],
    share: .445,
    flight: (stiffness: 58, damping: .84),
  );

  /// A computer's, whose places become the large picture, its four strips,
  /// two songs of Quick play and two covers of Recently added.
  static const computer = HomePlacesForm._(
    shapes: [
      SoftShape.cookie9,
      SoftShape.arch,
      SoftShape.circle,
      SoftShape.heart,
      SoftShape.cookie12,
      SoftShape.pentagon,
      SoftShape.diamond,
      SoftShape.sun,
      SoftShape.flower,
    ],
    slotOf: [1, 2, 3, 5, 0, 4, 7, 8, 6],
    leaving: [
      (6, .02),
      (3, .05),
      (7, .08),
      (8, .12),
      (4, .24),
      (0, .3),
      (1, .35),
      (2, .4),
      (5, .52),
    ],
    share: .452,
    flight: (stiffness: 46, damping: .9),
  );

  final List<SoftShape> shapes;

  /// The shelf cover each place becomes.
  final List<int> slotOf;

  /// The places in the order they leave, and how many seconds after the
  /// first.
  final List<(int, double)> leaving;

  /// A place's radius as a part of the grid's step.
  final double share;
  final ({double stiffness, double damping}) flight;
}

/// One of the nine places of the first Home: a shape on the grid that can
/// light up, take a cover and fly to a shelf.
class HomePlace {
  HomePlace._(this.index, HomePlacesForm form)
    : morph = ShapeMorph(form.shapes[index], stiffness: 170, damping: .62),
      fly = StageSpring(
        0,
        stiffness: form.flight.stiffness,
        damping: form.flight.damping,
      );

  final int index;
  final ShapeMorph morph;
  final pop = StageSpring(0, stiffness: 190, damping: .58);
  final full = StageSpring(0, stiffness: 90, damping: .78);
  final lit = StageSpring(0, stiffness: 150, damping: .95);
  final StageSpring fly;
  final turn = StageSpring(0, stiffness: 90, damping: .6);
  final kick = StageSpring(0, stiffness: 260, damping: .45);
  final dx = StageSpring(0, stiffness: 200, damping: .5);
  final dy = StageSpring(0, stiffness: 200, damping: .5);

  /// How far its cover has come from where the folder was dropped.
  final come = StageSpring(1, stiffness: 48, damping: .86);

  /// How far it has faded over the picture it landed on.
  final faded = StageSpring(0, stiffness: 160, damping: 1);

  /// Where its cover starts, while that is on its way.
  Offset? _from;

  HomePlaceArt? art;

  /// The glyph of what the place offers, shown while it is lit.
  IconData? glyph;

  /// Whether the glyph shows without the light: where nothing changes by
  /// itself, every offer is there at once.
  bool showsGlyph = false;

  /// Whether the place is where its shelf has the cover.
  bool get landed => fly.value > .997;

  late final _springs = [pop, full, lit, fly, turn, kick, dx, dy, come, faded];
}

/// The nine places as one thing that moves: when they appear, light up, fill
/// with covers and leave for the shelves. It keeps its own time, in seconds.
class HomePlaces {
  HomePlaces([this.form = HomePlacesForm.touch]);

  static const count = 9;

  /// The middle first, then around it.
  static const order = [4, 1, 2, 5, 8, 7, 6, 3, 0];

  /// Any shape turns into the fifth after it, so neighbours stay different.
  static const _next = 5;

  final HomePlacesForm form;

  /// The shelf cover each place becomes, -1 for one that closes where it is.
  late final slotOf = [...form.slotOf];

  late final places = [
    for (var index = 0; index < count; index++) HomePlace._(index, form),
  ];

  /// How far every place shows its glyph, quieter than the lit one, as while
  /// the pointer is among them.
  final quiet = StageSpring(0, stiffness: 120, damping: 1);

  /// How far the places lean toward a folder held over the window, and where
  /// that is.
  final _held = StageSpring(0, stiffness: 120, damping: .9);
  final _heldX = StageSpring(0, stiffness: 190, damping: .95);
  final _heldY = StageSpring(0, stiffness: 190, damping: .95);

  /// The place the keyboard has chosen.
  HomePlace? ringed;

  /// Changes land in place when motion is reduced or the budget is low.
  bool still = false;

  double clock = 0;
  double? _settledAt;
  final _events = <(double, VoidCallback)>[];
  double _nextEvent = double.infinity;

  Rect _grid = Rect.zero;
  double _pitch = 0;
  int _rows = 3;

  /// A cover on its way from the small player to [_landing].
  final _flight = StageSpring(0, stiffness: 62, damping: .86);
  HomePlace? _landing;
  HomePlaceArt? _landingArt;
  VoidCallback? _onLanded;

  bool isShown(HomePlace place) => place.index ~/ 3 < _rows;

  Iterable<HomePlace> get shown => places.where(isShown);

  /// The free places in the order they fill.
  Iterable<HomePlace> get free =>
      order.map((index) => places[index]).where((place) {
        return isShown(place) && place.art == null && place != _landing;
      });

  Iterable<HomePlace> get filled => shown.where((place) => place.art != null);

  /// Seconds since the places left for the shelves, null before.
  double? get sinceSettled =>
      _settledAt == null ? null : math.max(0, clock - _settledAt!);

  /// Fits the grid in [area], in as many rows as have room.
  void layOut(Rect area) {
    if (area == _grid) return;
    _grid = area;
    final height = area.height;
    if (form == HomePlacesForm.computer) {
      // A computer's page measures the grid itself.
      final pitch = math.min(area.width, height) / 3;
      // Places too small to point at leave the page to its words.
      _pitch = pitch < 24 ? 0 : pitch;
      return;
    }
    _rows = height >= 276
        ? 3
        : height >= 144
        ? 2
        : height >= 60
        ? 1
        : 0;
    _pitch = _rows == 0
        ? 0
        : math.min(
            math.min(area.width / 3.25, height / _rows),
            area.shortestSide >= 480 ? 168 : 128,
          );
  }

  double get _radius => _pitch * form.share;

  Offset middleOf(HomePlace place) => _grid.isEmpty
      ? _grid.center
      : _grid.center +
            Offset(
              (place.index % 3 - 1) * _pitch,
              (place.index ~/ 3 - (_rows - 1) / 2) * _pitch,
            );

  HomePlace? placeAt(Offset point) {
    for (final place in shown) {
      if ((middleOf(place) - point).distance < _pitch * .5) return place;
    }
    return null;
  }

  Rect rectOf(HomePlace place) =>
      Rect.fromCircle(center: middleOf(place), radius: _pitch / 2);

  // ---- what happens

  /// Runs [event] in [delay] seconds. Reduced motion skips the wait, except
  /// a [timed] one, which leaves time to read.
  void after(double delay, VoidCallback event, {bool timed = false}) {
    final at = clock + (still && !timed ? 0 : delay);
    _events.add((at, event));
    _nextEvent = math.min(_nextEvent, at);
  }

  void appear(double wait) {
    for (final (turn, index) in order.indexed) {
      after(wait + .22 + turn * .035, () => places[index].pop.target = 1);
    }
  }

  void _change(HomePlace place, [double way = 1]) {
    final shapes = form.shapes;
    var at = (shapes.indexOf(place.morph.shape) + _next) % shapes.length;
    if (form == HomePlacesForm.computer) {
      // A folder changes places one by one, so neighbours can meet.
      final near = {
        for (final other in places)
          if (other != place &&
              (other.index % 3 - place.index % 3).abs() +
                      (other.index ~/ 3 - place.index ~/ 3).abs() ==
                  1)
            other.morph.shape,
      };
      while (near.contains(shapes[at])) {
        at = (at + _next) % shapes.length;
      }
    }
    place.morph.to(shapes[at]);
    place.turn.velocity += way * 5;
  }

  /// A touch or a landing cover runs through the places around it.
  void ripple(HomePlace from, [double force = 1]) {
    // Without room they all lie in one point.
    if (still || _pitch == 0) return;
    for (final place in shown) {
      final way = middleOf(place) - middleOf(from);
      final distance = way.distance;
      final strength = force * math.exp(-distance / 190);
      after(distance / 900, () {
        if (place == from) {
          place.kick.velocity -= 4 * strength;
          return;
        }
        place.kick.velocity += 3 * strength;
        place.dx.velocity += way.dx / distance * 420 * strength;
        place.dy.velocity += way.dy / distance * 420 * strength;
        if (strength > .3) _change(place, way.dx < 0 ? -1 : 1);
      });
    }
  }

  void light(HomePlace? lit, [IconData? glyph]) {
    for (final place in places) {
      place.lit.target = place == lit ? 1 : 0;
    }
    if (lit == null) return;
    lit.glyph = glyph;
    if (!still) _change(lit);
  }

  /// Leans toward a folder held over the window at [point], null once it left.
  void hold(Offset? point) {
    _held.target = point == null ? 0 : 1;
    if (point == null) return;
    if (_held.value < .02) {
      _heldX.jump(point.dx);
      _heldY.jump(point.dy);
    }
    _heldX.target = point.dx;
    _heldY.target = point.dy;
  }

  /// The place nearest to [point], wherever that is.
  HomePlace nearest(Offset point) => shown.reduce(
    (a, b) => (middleOf(a) - point).distance <= (middleOf(b) - point).distance
        ? a
        : b,
  );

  /// Puts [art] in [place], out of the place itself or [from] a point.
  void fill(HomePlace place, HomePlaceArt art, {Offset? from}) {
    if (place.art != null) return;
    place
      ..art = art
      ..full.target = 1
      ..lit.target = 0;
    if (still) return;
    _change(place);
    if (from == null) {
      place.kick.velocity += 3.2;
      return;
    }
    place
      .._from = from
      ..full.jump(1)
      ..come.jump(0)
      ..come.target = 1;
  }

  /// Sends [art] from the small player to the next free place.
  void land(HomePlaceArt art, VoidCallback onLanded) {
    final place = free.firstOrNull;
    if (place == null || _landing != null) return;
    light(null);
    if (still) {
      place
        ..art = art
        ..full.jump(1);
      onLanded();
      return;
    }
    place.lit.target = 1;
    _landing = place;
    _landingArt = art;
    _onLanded = onLanded;
    _flight
      ..jump(0)
      ..target = 1;
  }

  bool get isLanding => _landing != null;

  void _landed() {
    final place = _landing!;
    place
      ..art = _landingArt
      ..full.jump(1)
      ..lit.jump(0)
      ..kick.velocity += 4.4;
    _landing = _landingArt = null;
    ripple(place, 1.1);
    _onLanded?.call();
  }

  /// The places leave for the shelves.
  void settle() {
    if (_settledAt != null) return;
    _settledAt = clock;
    light(null);
    quiet.target = 0;
    ringed = null;
    hold(null);
    for (final (index, wait) in form.leaving) {
      // One without a shelf is gone before the others pass over it.
      if (slotOf[index] < 0) places[index].pop.target = 0;
      after(wait, () {
        places[index].fly.target = 1;
        places[index].turn.target = 0;
      });
    }
  }

  bool get isSettled =>
      _settledAt != null &&
      places.every(
        (place) =>
            place.landed &&
            (place.faded.target == 0 || place.faded.value > .98),
      );

  // ---- time

  void step(double seconds) {
    final spring = still ? double.infinity : seconds;
    clock += seconds;
    if (clock >= _nextEvent) {
      // A callback can schedule the next one, so take this frame's events
      // out before running any of them.
      _nextEvent = double.infinity;
      final due = <VoidCallback>[];
      _events.removeWhere((event) {
        if (event.$1 <= clock) {
          due.add(event.$2);
          return true;
        }
        _nextEvent = math.min(_nextEvent, event.$1);
        return false;
      });
      for (final event in due) {
        event();
      }
    }
    for (final value in _shared) {
      value.step(spring);
    }
    for (final place in places) {
      place.morph.step(spring);
      for (final value in place._springs) {
        value.step(spring);
      }
      if (place._from != null && place.come.value > .985) {
        place
          .._from = null
          ..come.jump(1)
          ..kick.velocity += 3.2;
      }
    }
    if (_landing != null) {
      _flight.step(spring);
      if (_flight.value > .985) _landed();
    }
  }

  late final _shared = [quiet, _held, _heldX, _heldY];

  bool get isMoving =>
      _landing != null ||
      _shared.any((spring) => !spring.isResting) ||
      places.any(
        (place) =>
            !place.morph.isResting ||
            place._springs.any((spring) => !spring.isResting),
      );

  /// Seconds until something is due, null when nothing is.
  double? get untilNext =>
      _events.isEmpty ? null : math.max(0, _nextEvent - clock);

  final _glyphs = StageGlyphs();

  void dispose() => _glyphs.dispose();
}

/// The colours of the places.
class HomePlaceColors {
  HomePlaceColors(ColorScheme scheme)
    : tones = [
        scheme.primaryContainer,
        Color.lerp(
          scheme.primaryContainer,
          scheme.brightness == Brightness.dark
              ? scheme.surface
              : scheme.primary,
          scheme.brightness == Brightness.dark ? .34 : .14,
        )!,
        Color.lerp(scheme.primaryContainer, scheme.tertiaryContainer, .55)!,
      ],
      lit = scheme.primary,
      onLit = scheme.onPrimary,
      mark = scheme.onPrimaryContainer,
      ring = scheme.secondary;

  final List<Color> tones;
  final Color lit;
  final Color onLit;
  final Color mark;

  /// Around the place the keyboard is on.
  final Color ring;
}
