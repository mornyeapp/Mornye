import 'dart:math' as math;
import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';
import 'package:mornye/models/song_shape.dart';
import 'package:mornye/screens/home_first/home_places.dart' show HomePlaceArt;
import 'package:mornye/screens/onboarding/onboarding_motion.dart';
import 'package:mornye/screens/onboarding/onboarding_shapes.dart';
import 'package:mornye/screens/onboarding/stage_glyphs.dart';
import 'package:mornye/theme/cover_palette.dart';
import 'package:mornye/theme/material_motion.dart';

const double _turn = math.pi * 2;

/// A round place on the screen.
typedef RecognitionPlace = ({Offset middle, double radius});

/// What the large shape does.
enum RecognitionLook {
  /// Waits for a tap, in the middle of the page or small below the songs.
  ready,
  parked,

  /// Draws what the microphone hears, then waits for the answer.
  listening,
  searching,

  /// Nothing was found, or nobody answered.
  missed,
  failed,
}

/// The colours of the page of a song, from its cover.
@immutable
class SongColors {
  const SongColors._({
    required this.page,
    required this.first,
    required this.second,
    required this.ink,
    required this.quiet,
    required this.button,
    required this.onButton,
    required this.tonal,
  });

  /// [scheme] is the cover's dark scheme: the page is deep in both themes.
  factory SongColors(ColorScheme scheme) {
    final page = scheme.onPrimary;
    final turned = scheme.turnsContainer;
    final ink = turned ? scheme.onSurface : scheme.onPrimaryContainer;
    final tonal = turned
        ? Color.lerp(page, scheme.primary, .22)!
        : scheme.primaryContainer;
    return SongColors._(
      page: page,
      first: Color.lerp(tonal, scheme.primary, .5)!,
      second: scheme.tertiary,
      ink: ink,
      quiet: Color.lerp(ink, page, .16)!,
      button: scheme.primary,
      onButton: page,
      tonal: tonal,
    );
  }

  final Color page;

  /// The two bands that run ahead of the page.
  final Color first;
  final Color second;
  final Color ink;
  final Color quiet;
  final Color button;
  final Color onButton;
  final Color tonal;

  static SongColors lerp(SongColors a, SongColors b, double t) => SongColors._(
    page: Color.lerp(a.page, b.page, t)!,
    first: Color.lerp(a.first, b.first, t)!,
    second: Color.lerp(a.second, b.second, t)!,
    ink: Color.lerp(a.ink, b.ink, t)!,
    quiet: Color.lerp(a.quiet, b.quiet, t)!,
    button: Color.lerp(a.button, b.button, t)!,
    onButton: Color.lerp(a.onButton, b.onButton, t)!,
    tonal: Color.lerp(a.tonal, b.tonal, t)!,
  );
}

/// Draws the cover of a song in the song's own shape.
void paintSongCover(
  Canvas canvas, {
  required Path outline,
  required Offset middle,
  required double radius,
  required HomePlaceArt art,
  required StageGlyphs glyphs,
  required Color tone,
  required Color mark,
  double turn = 0,
  double full = 1,
  double alpha = 1,
  Color? edge,
}) {
  if (radius < .6 || full <= 0 || alpha <= 0) return;
  final shape = placePath(
    outline,
    middle.dx,
    middle.dy,
    radius * math.min(1.004, full),
    turn,
  );
  final picture = art.picture;
  Color seen(Color color) => color.withValues(alpha: color.a * alpha);
  if (picture == null) {
    canvas.drawPath(shape, Paint()..color = seen(tone));
    if (art.ready) {
      glyphs.paint(canvas, art.icon, seen(mark), middle, radius * .7);
    }
    return;
  }
  final crop = math.min(picture.width, picture.height).toDouble();
  canvas
    ..save()
    ..clipPath(shape)
    ..drawImageRect(
      picture,
      Rect.fromCenter(
        center: Offset(picture.width / 2, picture.height / 2),
        width: crop,
        height: crop,
      ),
      Rect.fromCircle(
        center: middle,
        // The cover comes to rest as it fills the shape.
        radius: radius * 1.02 * mix(1.7, 1, math.min(1, full)),
      ),
      Paint()
        ..color = Color.fromRGBO(0, 0, 0, alpha)
        ..filterQuality = FilterQuality.medium,
    )
    ..restore();
  if (edge != null && full > .99) {
    // Keeps the outline of a cover as dark or as light as the page.
    canvas.drawPath(
      shape,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.2
        ..color = seen(edge),
    );
  }
}

/// A song on its way between two places, or the one the page is about.
class SongPiece {
  SongPiece({
    required this.id,
    required SongShape shape,
    required this.art,
    required RecognitionPlace from,
    this.turn = 0,
    double full = 1,
  }) : side = shape.side,
       _from = from,
       _at = from,
       _full = StageSpring(full, stiffness: 62, damping: .86)..target = 1;

  final String id;
  final List<double> side;

  /// Drawn while [art] has no picture yet.
  HomePlaceArt art;

  RecognitionPlace _from;
  RecognitionPlace _at;
  Object? _seat;
  double _wait = 0;
  StageSpring _way = StageSpring(1);
  final StageSpring _full;

  /// How much of it shows where it lands.
  double _lands = 1;
  double _dance = 0;
  double turn;

  RecognitionPlace get at => _at;

  bool get _landed => _wait <= 0 && _way.isResting && _way.value == 1;

  late final Path _rest = softPath(SongShape.outline(side));
  late final _radii = Float64List(SongShape.points);

  Path _outline(double clock) {
    if (_dance < .01) return _rest;
    // Its own beats run around the edge.
    const count = SongShape.sidePoints;
    for (var i = 0; i < SongShape.points; i++) {
      final at =
          (clock * 1.15 + i / SongShape.points * 2.4) / SongShape.round * count;
      final low = at.floor();
      final beat = mix(side[low % count], side[(low + 1) % count], at - low);
      _radii[i] =
          SongShape.base +
          (1 - SongShape.base) *
              side[i % count] *
              (1 + _dance * .42 * (beat - 1));
    }
    return softPath(_radii);
  }
}

/// A page of colour that grows out of a shape until it covers the screen.
class _Curtain {
  double along = 0;
  bool opens = false;
  Offset middle = Offset.zero;

  /// The radius it leaves from.
  double start = 0;
  SoftOutline outline = SoftShape.circle;
  double turn = 0;

  double _radius(Size size, double along) {
    final x = math.max(middle.dx.abs(), (size.width - middle.dx).abs());
    final y = math.max(middle.dy.abs(), (size.height - middle.dy).abs());
    final farthest = math.sqrt(x * x + y * y);
    final rest = opens ? 1.0 : (along * 3).clamp(0.0, 1.0);
    return start * rest +
        farthest / SongShape.base * along * along * (1.7 - .7 * along) +
        4 * (opens ? 1 : rest);
  }

  double get _turned => along * .9 + turn;

  bool covers(Offset point, Size size) {
    if (along <= 0) return false;
    if (along >= 1) return true;
    final way = point - middle;
    final angle = math.atan2(way.dx, -way.dy) - _turned;
    final radii = outline.radii;
    final index = (angle / _turn * radii.length).round() % radii.length;
    return way.distance < _radius(size, along) * radii[index];
  }

  void paint(Canvas canvas, Size size, Color page, Color first, Color second) {
    if (along <= 0) return;
    if (along >= 1) {
      canvas.drawRect(Offset.zero & size, Paint()..color = page);
      return;
    }
    final path = outline.path;
    void band(Color color, double ahead) => canvas.drawPath(
      placePath(
        path,
        middle.dx,
        middle.dy,
        _radius(size, math.min(1, along + ahead)),
        _turned,
      ),
      Paint()..color = color,
    );
    if (opens) {
      final ahead = math.sin(along * math.pi);
      band(second, .1 * ahead);
      band(first, .05 * ahead);
    }
    band(page, 0);
  }
}

/// Everything on the page that moves: the shape that listens, the songs and
/// the colours behind them. It keeps its own time, in seconds.
class RecognitionStage {
  static const points = SongShape.points;
  static const _sidePoints = SongShape.sidePoints;

  static final List<double> _cookie = [
    for (var i = 0; i < points; i++)
      .9 + .055 * math.cos(i / points * _turn * 9),
  ];
  static final _cookiePath = softPath(_cookie);
  static final _entrance = SoftRadii([
    for (final value in _cookie) .6 + (value - .845) / .11 * .4,
  ]);

  /// Seconds a page of colour takes to open and to close.
  static const _songOpens = 1.08;
  static const _songCloses = .8;

  final glyphs = StageGlyphs();

  /// Reduced motion: every change is there at once.
  bool still = false;
  MaterialMotionTier tier = MaterialMotionTier.flagship;
  bool get _smooth => !still && tier.atLeast(MaterialMotionTier.mid);
  bool get _decorates => !still && tier.atLeast(MaterialMotionTier.high);
  bool get _turnsShape =>
      (_seat != null || !_dr.isResting) &&
      (_decorates || _look == RecognitionLook.searching && _smooth);
  double clock = 0;
  Size size = Size.zero;

  final _events = <(double, VoidCallback)>[];

  /// Runs [event] in [delay] seconds, which reduced motion does not wait.
  void after(double delay, VoidCallback event) =>
      _events.add((clock + (still ? 0 : delay), event));

  void forgetEvents() => _events.clear();

  // ---- places

  final _places = <Object, RecognitionPlace? Function()>{};

  /// The latest holder of a place counts, as a page may come while an older
  /// one of the same kind still leaves.
  void hold(Object id, RecognitionPlace? Function() place) =>
      _places[id] = place;

  void release(Object id, RecognitionPlace? Function() place) {
    if (_places[id] == place) _places.remove(id);
  }

  RecognitionPlace? placeOf(Object id) => _places[id]?.call();

  /// The box this is drawn in, which a window may not start with.
  RenderBox? Function()? box;

  // ---- the shape

  final _dx = StageSpring(0, stiffness: 74, damping: .82);
  final _dy = StageSpring(0, stiffness: 74, damping: .82);
  final _dr = StageSpring(0, stiffness: 82, damping: .72);
  final _drawn = StageSpring(0, stiffness: 120);
  final _on = StageSpring(0, stiffness: 150, damping: 1);
  final _off = StageSpring(0, stiffness: 120, damping: 1);
  final _level = StageSpring(0, stiffness: 420);
  final _press = StageSpring(0, stiffness: 320, damping: .42);
  final _spin = StageSpring(0, stiffness: 30, damping: 1);
  final _glyphIn = StageSpring(1, stiffness: 260, damping: .62);

  late final _springs = [
    _dx,
    _dy,
    _dr,
    _drawn,
    _on,
    _off,
    _level,
    _press,
    _spin,
    _glyphIn,
  ];

  Object? _seat;
  Object? _seated;
  RecognitionPlace? _at;
  double _angle = 0;
  double _spunFor = 0;
  RecognitionLook _look = RecognitionLook.ready;
  IconData? _glyph;
  IconData? _glyphBefore;

  final _side = Float64List(_sidePoints);
  final _speed = Float64List(_sidePoints);
  final _late = Float64List(_sidePoints);
  final _lateSpeed = Float64List(_sidePoints);
  static final _empty = Float64List(_sidePoints);
  List<double> _aim = _empty;
  Object? _heard;

  void _setPetals(List<double> side) {
    if (identical(_aim, side)) return;
    _aim = side;
    _petalsMove = true;
  }

  RecognitionLook get look => _look;

  /// Where the shape is, as last drawn.
  RecognitionPlace? get shapeAt => _at;

  double get shapeTurn => _angle;

  /// How large the glyph in the shape is for its radius.
  double Function(double radius) glyphSize = (radius) => radius * .42;

  /// The line around a cover, null for none.
  Color? coverEdge;

  /// Sends the shape to another place; null closes it where it is.
  void sit(Object? seat, {RecognitionPlace? from}) {
    if (from != null) _at = from;
    if (seat == _seat && from == null) return;
    _seat = seat;
    _seated = null;
  }

  /// The song has taken over from the shape.
  void vanish() {
    if (_at case final at?) _at = (middle: at.middle, radius: 0);
    _seat = null;
    _seated = this;
    for (final spring in [_dx, _dy, _dr]) {
      spring.jump(0);
    }
  }

  RecognitionPlace? _place() {
    final last = _at;
    if (_seat == null &&
        _seated == this &&
        _dr.isResting &&
        (last == null || last.radius == 0)) {
      return last;
    }
    final seat = _seat == null
        ? (last == null ? null : (middle: last.middle, radius: 0.0))
        : placeOf(_seat!);
    if (seat == null) return last;
    final id = _seat ?? this;
    if (_seated != id) {
      // It leaves from where it was seen last.
      final from = last ?? (middle: seat.middle, radius: seat.radius * .7);
      _seated = id;
      _dx.value = from.middle.dx - seat.middle.dx;
      _dy.value = from.middle.dy - seat.middle.dy;
      _dr.value = from.radius - seat.radius;
      if (still) {
        for (final spring in [_dx, _dy, _dr]) {
          spring.jump(0);
        }
      }
    }
    return _at = (
      middle: seat.middle + Offset(_dx.value, _dy.value),
      radius: math.max(0, seat.radius + _dr.value),
    );
  }

  /// [draws] is false for a failure before anything was heard, which leaves
  /// the shape as it was.
  void show(RecognitionLook look, IconData glyph, {bool draws = true}) {
    _look = look;
    final hears =
        look == RecognitionLook.listening || look == RecognitionLook.searching;
    _drawn.target = switch (look) {
      RecognitionLook.ready || RecognitionLook.parked => 0,
      _ => draws ? 1 : 0,
    };
    _on.target = hears || look == RecognitionLook.parked ? 1 : 0;
    _off.target =
        look == RecognitionLook.missed || look == RecognitionLook.failed
        ? 1
        : 0;
    _spin.target = switch (look) {
      RecognitionLook.ready => .09,
      RecognitionLook.parked => .12,
      RecognitionLook.searching => .5,
      _ => 0,
    };
    _spunFor = 0;
    if (look != RecognitionLook.listening) _level.target = 0;
    if (look == RecognitionLook.missed) _setPetals(_empty);
    if (_glyph == glyph) return;
    _glyphBefore = _glyph;
    _glyph = glyph;
    _glyphIn
      ..value = 0
      ..target = 1;
  }

  /// Starts a new drawing.
  void clearDrawing() {
    _heard = null;
    _setPetals(_empty);
  }

  /// Whether the microphone changed the drawing or its size. Music far
  /// away draws small petals.
  bool hear(double level, SongShape? shape, {required bool faint}) {
    final value = still ? 0.0 : level;
    final resized = _level.target != value;
    _level.target = value;
    final heard = (shape, faint);
    if (heard == _heard) return resized;
    _heard = heard;
    final side = shape?.side;
    if (side == null) {
      if (identical(_aim, _empty)) return resized;
      _setPetals(_empty);
    } else {
      _setPetals(faint ? [for (final point in side) point * .3] : side);
    }
    return true;
  }

  void press() => _press.velocity -= still ? 0 : 4;

  /// The shape swells a little under a pointer.
  void hover(bool over) => _press.target = over ? .25 : 0;

  /// The drawing closes into the shape of the song that was found.
  void fold(SongShape shape) {
    _setPetals(shape.side);
    _look = RecognitionLook.searching;
    _level.target = 0;
    // It turns until the cover is here.
    _spin.target = still ? 0 : .35;
    _glyphBefore = _glyph;
    _glyph = null;
    _glyphIn
      ..value = 0
      ..target = 1;
    press();
  }

  // ---- the songs

  /// The song the page is about.
  SongPiece? song;
  bool songPlays = false;
  final flights = <SongPiece>[];

  /// Changes with the songs that are in the air.
  final flying = ValueNotifier<Set<String>>(const {});

  void _tellFlying() =>
      flying.value = {for (final piece in flights) piece.id, ?song?.id};

  void _send(SongPiece piece, Object? seat, double wait, double damping) {
    piece
      .._from = piece._at
      .._seat = seat
      .._wait = wait
      .._way = (StageSpring(0, stiffness: 78, damping: damping)..target = 1);
    if (still) {
      piece
        .._wait = 0
        .._way.jump(1)
        .._full.jump(1);
    }
  }

  /// [piece] becomes the song of the page and takes [seat].
  void take(SongPiece piece, Object seat) {
    song = piece;
    _spunFor = 0;
    _send(piece, seat, 0, .72);
    _tellFlying();
  }

  /// The song of the page goes back to [seat], or closes where it is.
  void letGo(Object? seat, {double lands = 1}) {
    final piece = song;
    if (piece == null) return;
    song = null;
    songPlays = false;
    fly(piece, seat, lands: lands);
  }

  /// [lands] is how much of it shows in a list that is dimmed.
  void fly(SongPiece piece, Object? seat, {double wait = 0, double lands = 1}) {
    piece._lands = lands;
    flights.add(piece);
    _send(piece, seat, still ? 0 : wait, .84);
    _tellFlying();
  }

  void _land(SongPiece piece) {
    flights.remove(piece);
    piece.art.dispose();
    _tellFlying();
  }

  // ---- the colours behind

  /// The page itself, opened by its route.
  final page = _Curtain()
    ..outline = _entrance
    ..along = 1
    ..opens = true;
  final _songPage = _Curtain();
  SongColors? _songColors;
  SongColors? _colorsBefore;
  bool _colourChanged = false;
  final _tint = StageSpring(1, stiffness: 90, damping: 1);

  set pageOrigin(Offset origin) => page.middle = origin;

  SongColors? get songColors {
    final (now, before) = (_songColors, _colorsBefore);
    if (now == null || before == null || _tint.value >= 1) return now;
    return SongColors.lerp(before, now, _tint.value.clamp(0.0, 1.0));
  }

  void colourSong(SongColors colors) {
    if (identical(_songColors, colors)) return;
    _colourChanged = true;
    if (_songPage.opens && _songColors != null) {
      _colorsBefore = songColors;
      _tint
        ..value = 0
        ..target = 1;
    } else {
      _colorsBefore = null;
    }
    _songColors = colors;
  }

  void openSong() {
    final piece = song;
    if (piece == null || _songPage.opens) return;
    _songPage
      ..opens = true
      ..middle = piece._at.middle
      ..start = piece._at.radius * .8
      ..outline = SoftRadii(SongShape.outline(piece.side))
      ..turn = piece.turn;
  }

  void closeSong() => _songPage.opens = false;

  /// The page leaves in the colours it has.
  void leaveWithSong() {
    if (_songPage.along < .5) return;
    _colourChanged = true;
    _leavingColor = songColors?.page;
    _songPage
      ..opens = false
      ..along = 0;
  }

  Color? _leavingColor;

  bool isOverSong(Offset point) => _songPage.covers(point, size);

  // ---- time

  bool get _colourMoves =>
      _songPage.along != (_songPage.opens ? 1 : 0) || !_tint.isResting;

  /// Input, flights and changes of colour follow the display. Once those
  /// settle, only a turn or a playing cover may need another frame.
  bool get changing =>
      _events.isNotEmpty ||
      _seated != (_seat ?? this) ||
      flights.isNotEmpty ||
      _colourMoves ||
      _springs.any((spring) => !spring.isResting) ||
      _petalsMove ||
      switch (song) {
        final song? =>
          !song._landed ||
              !song._full.isResting ||
              !songPlays && song._dance > 0,
        null => false,
      };

  bool get isMoving =>
      _turnsShape && _spin.value != 0 ||
      song != null && _decorates && (songPlays || _spunFor < _spins) ||
      changing;

  bool _petalsMove = false;

  /// Nothing turns forever by itself.
  static const _spins = 12.0;

  /// Returns whether the colours behind the shapes need another frame.
  bool step(double seconds) {
    clock += seconds;
    if (_events.isNotEmpty) {
      final due = [
        for (final event in _events)
          if (still || event.$1 <= clock) event,
      ];
      _events.removeWhere(due.contains);
      for (final (_, event) in due) {
        event();
      }
    }
    final changed = _colourChanged || _colourMoves;
    _colourChanged = false;
    final spring = still ? double.infinity : seconds;
    _spunFor = _decorates ? _spunFor + seconds : _spins;
    if (_spunFor >= _spins && _look != RecognitionLook.searching) {
      _spin.target = 0;
      if (_spin.value.abs() < .004) _spin.jump(0);
    }
    if (!_turnsShape) _spin.jump(_spin.target);
    if (!_smooth) _level.jump(still ? 0 : _level.target);
    for (final value in _springs) {
      value.step(spring);
    }
    _tint.step(spring);
    if (_turnsShape) _angle += _spin.value * seconds;
    if (_drawn.target == 1 && _look != RecognitionLook.searching) {
      // Upright again; the nine waves look the same every ninth of a turn.
      const same = _turn / 9;
      _angle -= (_angle / same).round() * same;
      _angle *= still ? 0 : math.max(0, 1 - seconds * 6);
      if (_angle.abs() < .001) _angle = 0;
    }
    if (_petalsMove) _stepPetals(_smooth ? seconds : double.infinity);
    _songPage.along = still
        ? (_songPage.opens ? 1 : 0)
        : (_songPage.along +
                  (_songPage.opens
                      ? seconds / _songOpens
                      : -seconds / _songCloses))
              .clamp(0.0, 1.0);
    if (song case final song?) _stepSong(song, seconds, spring, turns: true);
    for (var i = flights.length - 1; i >= 0; i--) {
      final piece = flights[i];
      _stepSong(piece, seconds, spring, turns: false);
      if (piece._landed) _land(piece);
    }
    return changed;
  }

  void _stepSong(
    SongPiece piece,
    double seconds,
    double spring, {
    required bool turns,
  }) {
    if (piece._wait > 0) {
      piece._wait -= seconds;
    } else {
      piece._way.step(spring);
    }
    piece._full.step(spring);
    final dances = turns && songPlays && _decorates;
    piece._dance = _decorates
        ? mix(piece._dance, dances ? 1 : 0, math.min(1, seconds * 5))
        : 0;
    if (!dances && piece._dance < .005) piece._dance = 0;
    if (still) {
      piece.turn = 0;
    } else if (turns) {
      if (_decorates && (songPlays || _spunFor < _spins)) {
        piece.turn += seconds * .13;
      }
    } else {
      final upright = (piece.turn / _turn).round() * _turn;
      piece.turn += (upright - piece.turn) * math.min(1, seconds * 6);
    }
  }

  void _stepPetals(double seconds) {
    _outline = _echo = null;
    if (seconds.isInfinite) {
      for (var i = 0; i < _sidePoints; i++) {
        _side[i] = _late[i] = _aim[i];
        _speed[i] = _lateSpeed[i] = 0;
      }
      _petalsMove = false;
      return;
    }
    const front = 200.0;
    const back = 90.0;
    final frontDamp = 2 * .5 * math.sqrt(front);
    final backDamp = 2 * .75 * math.sqrt(back);
    final count = math.max(1, (seconds / .006).ceil());
    final h = seconds / count;
    _petalsMove = false;
    for (var i = 0; i < _sidePoints; i++) {
      for (var n = 0; n < count; n++) {
        _speed[i] += (front * (_aim[i] - _side[i]) - frontDamp * _speed[i]) * h;
        _side[i] += _speed[i] * h;
        _lateSpeed[i] +=
            (back * (_side[i] - _late[i]) - backDamp * _lateSpeed[i]) * h;
        _late[i] += _lateSpeed[i] * h;
      }
      if ((_late[i] - _aim[i]).abs() > .001 || _lateSpeed[i].abs() > .01) {
        _petalsMove = true;
      }
    }
  }

  // ---- drawing

  // The two outlines can turn, grow and move without changing their radii.
  // Only a beat, a change in level or the shape opening needs a new path.
  final _radii = Float64List(points);
  Path? _outline;
  Path? _echo;
  double _echoLevel = 0;

  Path _shapePath(double drawn) {
    if (drawn == 0) return _cookiePath;
    if (drawn == 1 && _outline != null) return _outline!;
    for (var i = 0; i < points; i++) {
      _radii[i] = mix(
        _cookie[i],
        SongShape.base + (1 - SongShape.base) * _side[i % _sidePoints],
        drawn,
      );
    }
    final path = softPath(_radii);
    if (drawn == 1) _outline = path;
    return path;
  }

  Path _echoPath() {
    if (_echo != null && _echoLevel == _level.value) return _echo!;
    _echoLevel = _level.value;
    for (var i = 0; i < points; i++) {
      _radii[i] =
          (SongShape.base + (1 - SongShape.base) * _late[i % _sidePoints]) *
              1.16 +
          .05 * _echoLevel;
    }
    return _echo = softPath(_radii);
  }

  void paintBehind(Canvas canvas, Size size, ColorScheme scheme) {
    this.size = size;
    final dark = scheme.brightness == Brightness.dark;
    if (_songPage.along < 1) {
      page.paint(
        canvas,
        size,
        _leavingColor ?? scheme.surface,
        scheme.primary,
        dark ? scheme.tertiaryContainer : scheme.tertiaryFixedDim,
      );
    }
    if (songColors case final colors?) {
      if (!_songPage.opens) {
        final piece = flights.lastOrNull;
        if (piece != null) {
          _songPage
            ..middle = piece._at.middle
            ..start = piece._at.radius * .7;
        }
      }
      _songPage.paint(canvas, size, colors.page, colors.first, colors.second);
    }
  }

  void paintAhead(Canvas canvas, ColorScheme scheme) {
    for (final piece in flights) {
      _paintSong(canvas, piece, scheme);
    }
    if (song case final song?) _paintSong(canvas, song, scheme);
    _paintShape(canvas, scheme);
  }

  void _paintSong(Canvas canvas, SongPiece piece, ColorScheme scheme) {
    final goal = piece._seat == null ? null : placeOf(piece._seat!);
    final from = piece._from;
    final way = piece._way.value;
    final at = piece._at = (
      middle: Offset.lerp(from.middle, goal?.middle ?? from.middle, way)!,
      radius: math.max(0, mix(from.radius, goal?.radius ?? 0, way)),
    );
    if (at.radius < .6) return;
    final outline = piece._outline(clock);
    final radius = at.radius * (1 + piece._dance * .02 * math.sin(clock * 6.6));
    final full = piece._full.value;
    if (full < 1) {
      canvas.drawPath(
        placePath(outline, at.middle.dx, at.middle.dy, radius, piece.turn),
        Paint()..color = scheme.primary,
      );
    }
    paintSongCover(
      canvas,
      outline: outline,
      middle: at.middle,
      radius: radius,
      turn: piece.turn,
      full: full,
      art: piece.art,
      glyphs: glyphs,
      tone: scheme.primaryContainer,
      mark: scheme.onPrimaryContainer,
      alpha: mix(1, piece._lands, way.clamp(0.0, 1.0)),
      edge: coverEdge,
    );
  }

  void _paintShape(Canvas canvas, ColorScheme scheme) {
    final at = _place();
    if (at == null || at.radius < .5) return;
    final (:middle, radius: size) = at;
    final radius =
        size * (1 + .035 * _level.value + .16 * _press.value.clamp(-1.0, 1.0));
    final drawn = _drawn.value;
    final on = _on.value.clamp(0.0, 1.0);
    final off = _off.value.clamp(0.0, 1.0);
    void draw(Path path, Color color) => canvas.drawPath(
      placePath(path, middle.dx, middle.dy, radius, _angle),
      Paint()..color = color,
    );
    final behind = drawn.clamp(0.0, 1.0) * (1 - off) * on;
    if (behind > .02 && _late.any((value) => value > .01)) {
      draw(_echoPath(), scheme.primaryContainer.withValues(alpha: behind));
    }
    Color tone(Color rest, Color lit, Color out) =>
        Color.lerp(Color.lerp(rest, lit, on), out, off)!;
    draw(
      _shapePath(drawn),
      tone(
        scheme.primaryContainer,
        scheme.primary,
        scheme.surfaceContainerHighest,
      ),
    );
    final ink = tone(
      scheme.onPrimaryContainer,
      scheme.onPrimary,
      scheme.onSurfaceVariant,
    );
    final shown = _glyphIn.value;
    final glyphRoom = glyphSize(radius);
    if (_glyphBefore case final before? when shown < .5) {
      glyphs.paint(
        canvas,
        before,
        ink.withValues(alpha: (1 - shown * 2.4).clamp(0.0, 1.0)),
        middle,
        glyphRoom * (1 - shown * 1.6),
      );
    }
    if (_glyph case final glyph?) {
      glyphs.paint(
        canvas,
        glyph,
        ink.withValues(alpha: (shown * 2).clamp(0.0, 1.0)),
        middle,
        glyphRoom * mix(.3, 1, shown),
      );
    }
  }

  void dispose() {
    song?.art.dispose();
    for (final piece in flights) {
      piece.art.dispose();
    }
    flying.dispose();
    glyphs.dispose();
  }
}

/// Paints one side of the stage: the colours behind the page's widgets, or
/// the shapes in front of them.
class RecognitionPainter extends CustomPainter {
  RecognitionPainter({
    required this.stage,
    required this.scheme,
    required this.ahead,
    required super.repaint,
  });

  final RecognitionStage stage;
  final ColorScheme scheme;
  final bool ahead;

  @override
  void paint(Canvas canvas, Size size) => ahead
      ? stage.paintAhead(canvas, scheme)
      : stage.paintBehind(canvas, size, scheme);

  @override
  bool shouldRepaint(RecognitionPainter oldDelegate) =>
      oldDelegate.scheme != scheme;

  @override
  bool hitTest(Offset position) => false;
}
