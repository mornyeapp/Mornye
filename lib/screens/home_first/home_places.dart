import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/semantics.dart' show SemanticsProperties;
import 'package:material_ui/material_ui.dart';
import 'package:mornye/screens/onboarding/onboarding_motion.dart';
import 'package:mornye/screens/onboarding/onboarding_shapes.dart';
import 'package:mornye/screens/onboarding/stage_glyphs.dart';
import 'package:mornye/widgets/cover_poster.dart';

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
  HomePlaceArt? get art;

  /// Whether the section around the cover has come in, so that it can take
  /// over without a dip.
  bool get arrived;
}

/// One of the nine places of the first Home: a shape on the grid that can
/// light up, take a cover and fly to a shelf.
class HomePlace {
  HomePlace._(this.index, SoftShape shape)
    : morph = ShapeMorph(shape, stiffness: 170, damping: .62);

  final int index;
  final ShapeMorph morph;
  final pop = StageSpring(0, stiffness: 190, damping: .58);
  final full = StageSpring(0, stiffness: 90, damping: .78);
  final lit = StageSpring(0, stiffness: 150, damping: .95);
  final fly = StageSpring(0, stiffness: 58, damping: .84);
  final turn = StageSpring(0, stiffness: 90, damping: .6);
  final kick = StageSpring(0, stiffness: 260, damping: .45);
  final dx = StageSpring(0, stiffness: 200, damping: .5);
  final dy = StageSpring(0, stiffness: 200, damping: .5);

  HomePlaceArt? art;

  /// The glyph of what the place offers, shown while it is lit.
  IconData? glyph;

  /// Whether the glyph shows without the light: where nothing changes by
  /// itself, every offer is there at once.
  bool showsGlyph = false;

  /// Whether the place is where its shelf has the cover.
  bool get landed => fly.value > .997;

  late final _springs = [pop, full, lit, fly, turn, kick, dx, dy];
}

/// The nine places as one thing that moves: when they appear, light up, fill
/// with covers and leave for the shelves. It keeps its own time, in seconds.
class HomePlaces {
  static const count = 9;

  /// The middle first, then around it.
  static const order = [4, 1, 2, 5, 8, 7, 6, 3, 0];

  /// The shelf cover each place becomes: six of Quick play, three of
  /// Recently added.
  static const slotOf = [0, 1, 3, 2, 4, 5, 6, 7, 8];
  static const _leaving = [6, 7, 8, 3, 5, 4, 0, 2, 1];

  static const _shapes = [
    SoftShape.cookie9,
    SoftShape.arch,
    SoftShape.circle,
    SoftShape.heart,
    SoftShape.clover,
    SoftShape.hexagon,
    SoftShape.diamond,
    SoftShape.sun,
    SoftShape.flower,
  ];

  /// Any shape turns into the fifth after it, so neighbours stay different.
  static const _next = 5;

  final places = [
    for (final (index, shape) in _shapes.indexed) HomePlace._(index, shape),
  ];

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

  double get _radius => _pitch * .445;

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
    final at = _shapes.indexOf(place.morph.shape);
    place.morph.to(_shapes[(at + _next) % _shapes.length]);
    place.turn.velocity += way * 5;
  }

  /// A touch or a landing cover runs through the places around it.
  void ripple(HomePlace from, [double force = 1]) {
    if (still) return;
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

  void fill(HomePlace place, HomePlaceArt art) {
    if (place.art != null) return;
    place
      ..art = art
      ..full.target = 1
      ..lit.target = 0;
    if (still) return;
    place.kick.velocity += 3.2;
    _change(place);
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
    for (final (turn, index) in _leaving.indexed) {
      after(turn * .035, () {
        places[index].fly.target = 1;
        places[index].turn.target = 0;
      });
    }
  }

  bool get isSettled =>
      _settledAt != null && places.every((place) => place.landed);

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
    for (final place in places) {
      place.morph.step(spring);
      for (final value in place._springs) {
        value.step(spring);
      }
    }
    if (_landing != null) {
      _flight.step(spring);
      if (_flight.value > .985) _landed();
    }
  }

  bool get isMoving =>
      _landing != null ||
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
      mark = scheme.onPrimaryContainer;

  final List<Color> tones;
  final Color lit;
  final Color onLit;
  final Color mark;
}

/// Draws the places, their covers and the way to the shelves.
class HomePlacesPainter extends CustomPainter {
  HomePlacesPainter({
    required this.places,
    required this.area,
    required this.slot,
    required this.toLocal,
    required this.miniPlayer,
    required this.colors,
    required this.describe,
    required this.onTap,
    required super.repaint,
  });

  final HomePlaces places;

  /// Where the grid may be, in the painter's own coordinates.
  final Rect Function() area;
  final HomePlaceSlot? Function(int index) slot;

  /// A rect of the screen in the painter's own coordinates.
  final Rect Function(Rect rect) toLocal;

  /// The middle of the small player's cover.
  final Offset Function(Size size) miniPlayer;
  final HomePlaceColors colors;

  /// What a place offers or holds, null for one that does nothing yet.
  final String? Function(HomePlace place) describe;
  final ValueChanged<HomePlace> onTap;

  // The endpoints keep their outlines throughout a flight. A resize can
  // change a shelf's size or corners, so retain just its latest outline.
  final _ends = <int, (BorderRadius, double, List<double>)>{};
  static final _mini = _corners(BorderRadius.circular(11), 23);

  List<double> _end(int index, BorderRadius radius, double half) {
    final old = _ends[index];
    if (old != null && old.$1 == radius && old.$2 == half) return old.$3;
    final values = _corners(radius, half);
    _ends[index] = (radius, half, values);
    return values;
  }

  @override
  void paint(Canvas canvas, Size size) {
    places.layOut(area());
    for (final place in places.places) {
      _paintPlace(canvas, place);
    }
    if (places._landing != null) _paintFlight(canvas, size);
  }

  void _paintPlace(Canvas canvas, HomePlace place) {
    final flown = place.fly.value;
    if (!places.isShown(place) && flown < .001) return;
    final along = flown.clamp(0.0, 1.06);
    final slot = this.slot(HomePlaces.slotOf[place.index]);
    if (place.landed && (slot?.arrived ?? true)) return;
    final target = switch (flown > 0 ? slot?.rect : null) {
      final rect? => toLocal(rect),
      null => null,
    };
    var middle = places.middleOf(place);
    var radius = places._radius;
    if (target != null) {
      middle = Offset.lerp(middle, target.center, along)!;
      radius = mix(radius, target.shortestSide / 2, along);
    }
    middle += Offset(
      place.dx.value,
      place.dy.value - math.sin(flown.clamp(0.0, 1.0) * math.pi) * 16,
    );
    radius *=
        math.max(0.0, place.pop.value) *
        (1 + place.kick.value * .2) *
        (1 + .1 * place.lit.value);
    // Without a cover to become, the place closes where it is.
    if (target == null) radius *= 1 - flown.clamp(0.0, 1.0);
    if (!places.isShown(place)) radius *= (flown * 1.4).clamp(0.0, 1.0);
    if (radius < .5) return;

    final toward = target == null ? 0.0 : along.clamp(0.0, 1.0);
    final SoftOutline outline = toward == 0
        ? place.morph
        : SoftRadii(
            _mixed(
              place.morph.radii,
              _end(place.index, slot!.radius, target!.shortestSide / 2),
              toward,
            ),
          );
    final turn = mix(place.turn.value, 0, toward);
    final art = place.art;
    final full = place.full.value.clamp(0.0, 1.2);
    if (art?.picture == null || full < 1) {
      final tone = colors.tones[(place.index * 2 + place.index ~/ 5) % 3];
      final lit = place.lit.value.clamp(0.0, 1.0);
      canvas.drawPath(
        placePath(outline.path, middle.dx, middle.dy, radius, turn),
        Paint()..color = Color.lerp(tone, colors.lit, lit)!,
      );
      final (glyph, color, shown) = art != null && art.picture == null
          ? (art.icon, colors.mark, math.min(1.0, full))
          : place.showsGlyph && art == null
          ? (place.glyph, Color.lerp(colors.mark, colors.onLit, lit)!, 1.0)
          : (place.glyph, colors.onLit, lit);
      if (glyph != null && shown > .02) {
        _paintGlyph(canvas, glyph, color, middle, radius, shown);
      }
    }
    if (art?.picture case final picture? when full > .01) {
      _paintCover(canvas, picture, outline, middle, radius, turn, full, toward);
    }
    // The shelf may show another song by now: it takes over on the way.
    if (flown <= .2) return;
    final next = slot?.art;
    if (next != null && next.id != art?.id && next.picture != null) {
      final over = smooth(segment(flown, .2, .75));
      if (over > 0) {
        _paintCover(
          canvas,
          next.picture!,
          outline,
          middle,
          radius,
          turn,
          1,
          toward,
          over,
        );
      }
    }
  }

  /// A cover grows inside its place, in the shape of the place.
  void _paintCover(
    Canvas canvas,
    ui.Image picture,
    SoftOutline outline,
    Offset middle,
    double radius,
    double turn,
    double full,
    double toward, [
    double opacity = 1,
  ]) {
    final grown = math.min(1.02, full);
    final side =
        radius * 2 * mix(1.12, 1, toward) * mix(1.5, 1, math.min(1, full));
    final crop = math.min(picture.width, picture.height).toDouble();
    canvas
      ..save()
      ..clipPath(
        placePath(outline.path, middle.dx, middle.dy, radius * grown, turn),
      )
      ..translate(middle.dx, middle.dy)
      ..rotate(turn * .1 * (1 - toward))
      ..drawImageRect(
        picture,
        Rect.fromCenter(
          center: Offset(picture.width / 2, picture.height / 2),
          width: crop,
          height: crop,
        ),
        Rect.fromCenter(center: Offset.zero, width: side, height: side),
        Paint()
          ..filterQuality = FilterQuality.medium
          ..color = Color.fromRGBO(0, 0, 0, opacity),
      )
      ..restore();
  }

  /// The cover that was just found comes out of the small player.
  void _paintFlight(Canvas canvas, Size size) {
    final art = places._landingArt!;
    final place = places._landing!;
    final along = places._flight.value.clamp(0.0, 1.03);
    final eased = smooth(along);
    final from = miniPlayer(size);
    final to = places.middleOf(place);
    final arc = math.sin(along.clamp(0.0, 1.0) * math.pi);
    final middle = Offset(
      mix(from.dx, to.dx, eased) - arc * 30,
      mix(from.dy, to.dy, easeOut(along) * .35 + eased * .65),
    );
    final radius = mix(23, places._radius, eased) * (1 + .22 * arc);
    final outline = SoftRadii(
      _mixed(_mini, place.morph.radii, smooth(segment(along, .3, 1))),
    );
    final turn = mix(-.7, 0, eased) + place.turn.value * eased;
    if (art.picture case final picture?) {
      _paintCover(canvas, picture, outline, middle, radius, turn, 1, 0);
      return;
    }
    canvas.drawPath(
      placePath(outline.path, middle.dx, middle.dy, radius, turn),
      Paint()..color = colors.tones.first,
    );
    _paintGlyph(canvas, art.icon, colors.mark, middle, radius, 1);
  }

  void _paintGlyph(
    Canvas canvas,
    IconData glyph,
    Color color,
    Offset middle,
    double radius,
    double shown,
  ) => places._glyphs.paint(
    canvas,
    glyph,
    color.withValues(alpha: color.a * shown.clamp(0.0, 1.0)),
    middle,
    radius * .86 * mix(.5, 1, shown),
  );

  static List<double> _mixed(List<double> a, List<double> b, double t) {
    if (t == 0) return a;
    if (t == 1) return b;
    final radii = Float64List(a.length);
    for (var i = 0; i < radii.length; i++) {
      radii[i] = mix(a[i], b[i], t);
    }
    return radii;
  }

  /// A square with rounded corners as distances from its middle, one unit to
  /// each side.
  static List<double> _corners(BorderRadius radius, double half) {
    final points = SoftShape.circle.radii.length;
    double part(Radius corner) => (corner.x / half).clamp(0.0, 1.0);
    final (topRight, bottomRight, bottomLeft, topLeft) = (
      part(radius.topRight),
      part(radius.bottomRight),
      part(radius.bottomLeft),
      part(radius.topLeft),
    );
    return [
      for (var i = 0; i < points; i++)
        () {
          final angle = i / points * math.pi * 2;
          final x = math.sin(angle);
          final y = -math.cos(angle);
          final corner = x >= 0
              ? (y < 0 ? topRight : bottomRight)
              : (y < 0 ? topLeft : bottomLeft);
          final side = 1 / math.max(x.abs(), y.abs());
          final flat = 1 - corner;
          if (corner == 0 || x.abs() * side <= flat || y.abs() * side <= flat) {
            return side;
          }
          final toward = (x.abs() + y.abs()) * flat;
          return toward +
              math.sqrt(
                math.max(
                  0,
                  toward * toward - 2 * flat * flat + corner * corner,
                ),
              );
        }(),
    ];
  }

  @override
  SemanticsBuilderCallback get semanticsBuilder =>
      (_) => [
        if (places.sinceSettled == null)
          for (final place in places.shown)
            if (describe(place) case final label?)
              CustomPainterSemantics(
                key: ValueKey(place.index),
                rect: places.rectOf(place),
                properties: SemanticsProperties(
                  button: true,
                  label: label,
                  textDirection: TextDirection.ltr,
                  onTap: () => onTap(place),
                ),
              ),
      ];

  @override
  bool shouldRepaint(HomePlacesPainter oldDelegate) => true;
}
