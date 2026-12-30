import 'dart:async';
import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:cupertino_ui/cupertino_ui.dart' show CupertinoIcons;
import 'package:flutter/widgets.dart';
import 'package:mornye/models/lock_player_look.dart';
import 'package:mornye/models/lock_player_state.dart';
import 'package:mornye/utils/raster_snapshots.dart';
import 'package:mornye/widgets/lock_player/lock_glass.dart';
import 'package:mornye/widgets/lock_player/lock_player_cover.dart';
import 'package:mornye/widgets/lock_player/lock_player_layout.dart';
import 'package:mornye_symbols/symbols.dart';

part 'lock_player_scene_mornye.dart';

double _mix(double a, double b, double t) => a + (b - a) * t;
double _part(double t, double from, double to) =>
    ((t - from) / (to - from)).clamp(0.0, 1.0);
double _smooth(double t) {
  final x = t.clamp(0.0, 1.0);
  return x * x * (3 - 2 * x);
}

/// A value on a spring.
class LockSpring {
  LockSpring(this.value, this.stiffness, this.damping) : target = value;

  double value;
  double target;
  double speed = 0;
  double stiffness;
  final double damping;

  bool get rests => value == target && speed == 0;

  void jump(double to) {
    value = target = to;
    speed = 0;
  }

  void step(double seconds) {
    if (rests) return;
    final steps = math.max(1, (seconds / .004).ceil());
    final h = seconds / steps;
    for (var i = 0; i < steps; i++) {
      speed +=
          (-stiffness * (value - target) -
              2 * damping * math.sqrt(stiffness) * speed) *
          h;
      value += speed * h;
    }
    if ((value - target).abs() < 5e-4 && speed.abs() < 5e-3) jump(target);
  }
}

/// A layer of the page that is drawn again only when something on it moved.
class LockLayer extends ChangeNotifier {
  void mark() => notifyListeners();
}

/// A layer and what it draws on a page of a size.
typedef LockPainting = (LockLayer, void Function(Canvas canvas, Size size));

/// What a finger can touch.
enum LockTarget { previous, play, next, lyrics, favorite, line }

/// A song in the row of songs a swipe goes along, with its cover.
class _Stop {
  _Stop(this.song, this.before);

  LockPlayerSong song;
  LockCover? cover;

  /// The colour of the page until the cover is there.
  final LockTint before;
  final shown = LockSpring(0, 90, 1);

  LockTint get tint {
    final cover = this.cover;
    if (cover == null) return before;
    final t = shown.value.clamp(0.0, 1.0);
    if (t == 1) return cover.tint;
    final x = _mix(
      before.chroma * math.cos(before.hue),
      cover.tint.chroma * math.cos(cover.tint.hue),
      t,
    );
    final y = _mix(
      before.chroma * math.sin(before.hue),
      cover.tint.chroma * math.sin(cover.tint.hue),
      t,
    );
    return (hue: math.atan2(y, x), chroma: math.sqrt(x * x + y * y));
  }
}

class _Digit {
  _Digit(this.now) : before = now;

  String now;
  String before;
  final turn = LockSpring(1, 90, 1);
}

class _SungLine {
  _SungLine(this.index, this.line);

  final int index;
  final LockPlayerLine line;
  double top = 0;
  double height = 0;
  double? balanced;
  late final shown = LockSpring(0, 110, 1);
  TextPainter? painter;
  Object? look;

  void dispose() {
    painter?.dispose();
    painter = null;
    height = 0;
    balanced = null;
    look = null;
  }
}

/// Everything on the lock screen player and how it moves. The view steps it
/// and draws its layers; nothing here knows of widgets.
class LockPlayerScene {
  LockPlayerScene({bool reduced = false, this.calm = false})
    : _reduced = reduced;

  /// The page in the Mornye style: glass over the cover itself.
  factory LockPlayerScene.mornye({bool reduced, bool calm}) = _MornyeScene;

  /// Without motion, as the system asks for.
  bool get reduced => _reduced;
  bool _reduced;

  set reduced(bool value) {
    if (_reduced == value) return;
    _reduced = value;
    if (value) _finishMotion();
  }

  /// Without the motion that never ends: the wave and the drifting cover.
  bool calm;

  final back = LockLayer();
  final cover = LockLayer();
  final edge = LockLayer();
  final line = LockLayer();
  final digits = LockLayer();
  final words = LockLayer();
  final buttons = LockLayer();
  final lyrics = LockLayer();

  /// The layers from the back to the front, up to the cover, whose video
  /// goes between these and [over].
  late final under = _paintsUnder;
  late final over = _paintsOver;

  List<LockPainting> get _paintsUnder => [
    (back, paintBack),
    (cover, (canvas, _) => paintCover(canvas)),
  ];
  List<LockPainting> get _paintsOver => [
    (edge, (canvas, _) => paintEdge(canvas)),
    (line, (canvas, _) => paintLine(canvas)),
    (digits, (canvas, _) => paintDigits(canvas)),
    (words, (canvas, _) => paintWords(canvas)),
    (buttons, (canvas, _) => paintButtons(canvas)),
    (lyrics, (canvas, _) => paintLyrics(canvas)),
  ];

  /// Called when something starts to move that was not asked to.
  VoidCallback? onChange;

  /// The pixels of the display to a logical one, for what is drawn ahead.
  double pixelRatio = 2;

  /// What the page says under its buttons.
  String hint = '';

  /// How far the page is pushed up to unlock, or down out of the way.
  final rise = LockSpring(0, 190, 1);
  final fall = LockSpring(0, 190, 1);
  final shift = ValueNotifier<double>(0);

  LockPlayerLayout? _from;
  LockPlayerLayout? _to;
  LockPlayerLayout? _now;
  final _turn = LockSpring(1, 180, .9);
  final _digitTurns = [
    for (var i = 0; i < 4; i++) LockSpring(1, 170 - 16.0 * i, .8),
  ];

  LockPlayerState _state = const LockPlayerState();
  final _stops = <int, _Stop>{};
  int _place = 0;
  final _slide = LockSpring(0, 130, .92);
  // A cancelled swipe can be caught immediately. A committed skip keeps
  // moving under a second tap until the finger actually starts a swipe.
  bool _manualSlide = false;
  double? _caught;
  double _pulled = 0;

  @visibleForTesting
  double get debugSlide => _slide.value - _place;

  final _run = LockSpring(0, 70, 1);
  final _wake = LockSpring(1, 17, 1);
  final _grab = LockSpring(0, 300, .8);
  final _presses = {
    for (final target in LockTarget.values) target: LockSpring(0, 420, .6),
  };

  List<_SungLine> _lines = const [];
  final _rows = <_SungLine>[];
  Object? _linesLook;
  int _sung = 0;
  int _end = 0;
  final _scroll = LockSpring(0, 90, 1);
  bool _lyricsOn = false;

  final _time = [for (var i = 0; i < 4; i++) _Digit('0')];
  String _date = '';
  bool _light = false;
  double _seconds = 0;
  double? _scrub;
  double _phase = 0;
  double _drift = 0;

  /// For a picture of the page, which holds still in the middle of a song.
  bool get holdsStill => _holdsStill;
  bool _holdsStill = false;
  set holdsStill(bool value) {
    if (_holdsStill == value) return;
    _holdsStill = value;
    if (value) _finishMotion();
  }

  LockPlayerState get state => _state;
  LockPlayerLayout? get layout => _to;
  double? get scrub => _scrub;
  bool get lyricsOn => _lyricsOn;
  bool get hasLyrics => _lines.isNotEmpty;

  /// Position of each laid out line relative to the singing position.
  @visibleForTesting
  Map<int, double> get debugLyricOffsets => {
    for (final line in _lines)
      if (line.height > 0) line.index: line.top - _scroll.value,
  };

  LockColours get colours => _colours ??= _mixColours();
  LockColours? _colours;

  /// Where the parts stand on a page of [page] logical pixels.
  LockPlayerLayout layoutOf({
    required Size page,
    required LockPlayerStyle style,
    required EdgeInsets padding,
    required double text,
    required bool leftAlone,
  }) => LockPlayerLayout.of(
    page: page,
    style: style,
    padding: padding,
    text: text,
    leftAlone: leftAlone,
  );

  /// The longest side a cover is drawn at, in units.
  double coverLength(LockPlayerLayout layout) => layout.cover.longestSide;

  /// Where the cover's video goes, in units, and how round its corners are.
  (Rect, double) filmPlace(LockPlayerLayout layout) {
    final over = layout.waveHeight + 2;
    final cover = layout.cover;
    return (
      layout.upright
          ? Rect.fromLTRB(
              cover.left,
              cover.top,
              cover.right + over,
              cover.bottom,
            )
          : Rect.fromLTRB(
              cover.left,
              cover.top,
              cover.right,
              cover.bottom + over,
            ),
      0,
    );
  }

  /// Whether the icons of the status bar and of the bar at the end are dark.
  bool get darkIcons =>
      ((_to?.edge ?? 0) == 1 ? _stops[_place]?.cover : null)?.brightTop ??
      _light;
  bool get darkEnd => _light;

  /// Whether the whole cover is there and nothing moves over it, so its video
  /// can play in its place.
  bool get pictureRests =>
      (_to?.edge ?? 0) == 1 &&
      _turn.rests &&
      _slide.rests &&
      _wake.value > .98 &&
      (_stops[_place]?.shown.value ?? 0) > .98;

  /// Whether a spring still moves, and every frame of the display counts.
  bool get moves =>
      !_turn.rests ||
      _digitTurns.any((spring) => !spring.rests) ||
      !_slide.rests ||
      !_run.rests ||
      !_wake.rests ||
      !_grab.rests ||
      !rise.rests ||
      !fall.rests ||
      _presses.values.any((spring) => !spring.rests) ||
      _time.any((digit) => !digit.turn.rests) ||
      _stops.values.any((stop) => !stop.shown.rests) ||
      (_shownLyrics > 0 && (!_scroll.rests || _rows.any(_lineMoves)));

  double get _shownLyrics => _now?.linesShown ?? 0;

  // ---- what is shown

  void setLayout(LockPlayerLayout layout, {bool jump = false}) {
    if (_to == null || jump || reduced) {
      _from = _to = _now = layout;
      _turn.jump(1);
      for (final turn in _digitTurns) {
        turn.jump(1);
      }
    } else {
      _from = _now;
      _to = layout;
      _turn
        ..jump(0)
        ..target = 1;
      for (final turn in _digitTurns) {
        turn
          ..jump(0)
          ..target = 1;
      }
    }
    _layLines();
    markAll();
  }

  void setLight(bool light) {
    if (_light == light) return;
    _light = light;
    _colours = null;
    markAll();
  }

  /// [hours] may be one digit, [minutes] are two.
  void setTime(String hours, String minutes, String date) {
    final now = hours.padLeft(2, '0') + minutes;
    for (var i = 0; i < 4; i++) {
      final digit = _time[i];
      if (digit.now == now[i]) continue;
      digit
        ..before = digit.now
        ..now = now[i];
      if (reduced || _date.isEmpty) {
        digit.turn.jump(1);
      } else {
        digit.turn
          ..jump(0)
          ..target = 1;
      }
    }
    if (_date != date) words.mark();
    _date = date;
    digits.mark();
  }

  /// Takes what plays. A song that is not the one shown slides in from the
  /// side it is on. Set the clock before the first layout and on external
  /// seeks. A paused player may not get another frame. Returns whether
  /// the covers need checking.
  bool setState(LockPlayerState state, {double? seconds}) {
    final first = _stops.isEmpty;
    final before = _state;
    final moved = seconds != null && seconds != _seconds;
    _state = state;
    if (seconds != null) {
      _seconds = seconds;
      if (_shownLyrics > 0) _followLyrics();
    }
    final song = state.song;
    if (song == null) return false;
    if (!first &&
        before.index == state.index &&
        before.song == song &&
        before.previous == state.previous &&
        before.next == state.next &&
        before.playing == state.playing &&
        before.loved == state.loved &&
        before.canLove == state.canLove) {
      if (moved) {
        line.mark();
        if ((_now?.edge ?? 0) > 0) edge.mark();
        if (_shownLyrics > 0) lyrics.mark();
      }
      return false;
    }
    final tint = _stops[_place]?.tint ?? lockTintWithoutCover;
    if (first) {
      _stops[_place] = _Stop(song, tint);
    } else if (_stops[_place]!.song.id != song.id) {
      final back = _stops[_place - 1]?.song.id == song.id;
      _go(_place + (back ? -1 : 1));
      _put(_place, song, tint);
    } else {
      _put(_place, song, tint);
    }
    _put(_place - 1, state.previous, tint);
    _put(_place + 1, state.next, tint);
    _trimStops();
    _run.target = state.playing ? 1 : 0;
    if (first || reduced || holdsStill) _run.jump(_run.target);
    _colours = null;
    markAll();
    return true;
  }

  // A quick second tap can put the outgoing page two places behind. Keep
  // the stops the spring still has to cross, including their covers.
  void _trimStops() {
    final first = math.min(_slide.value.floor(), _place - 1);
    final last = math.max(_slide.value.ceil(), _place + 1);
    _stops.removeWhere((place, _) => place < first || place > last);
  }

  void _put(int place, LockPlayerSong? song, LockTint tint) {
    if (song == null) {
      _stops.remove(place);
      return;
    }
    final stop = _stops[place];
    if (stop == null || stop.song.id != song.id) {
      _stops[place] = _Stop(song, tint);
    } else {
      stop.song = song;
    }
  }

  void _go(int place) {
    _manualSlide = false;
    _caught = null;
    _pulled = 0;
    _place = place;
    _slide.target = place.toDouble();
    if (reduced || holdsStill) _slide.jump(_slide.target);
    _scrub = null;
  }

  /// The covers wanted, the one shown first.
  Iterable<String> get coverFiles => {
    for (final place in [_place, _place + 1, _place - 1])
      if (_stops[place]?.song.cover case final String file when file.isNotEmpty)
        file,
    for (final stop in _stops.values)
      if (stop.cover != null && stop.song.cover.isNotEmpty) stop.song.cover,
  };

  /// Gives the page the covers there are, by file, and null for the files
  /// that hold no picture.
  void setCovers(Map<String, LockCover?> covers) {
    var changed = false;
    for (final stop in _stops.values) {
      final cover = covers[stop.song.cover];
      if (identical(cover, stop.cover)) continue;
      changed = true;
      final first = stop.cover == null;
      stop.cover = cover;
      if (cover == null) {
        stop.shown.jump(0);
      } else if (first) {
        // Before the page wakes nobody sees it arrive.
        if (reduced || holdsStill || _wake.value < .05) {
          stop.shown.jump(1);
        } else {
          stop.shown.target = 1;
        }
      }
    }
    if (!changed) return;
    _colours = null;
    markAll();
  }

  /// Gives the song that is shown this [cover], for a picture of the page.
  void setOnlyCover(LockCover cover) {
    _stops[_place]
      ?..cover = cover
      ..shown.jump(1);
    _colours = null;
    markAll();
  }

  void setLyrics(LockPlayerLyrics lyrics, {required bool on, double? seconds}) {
    _clearRows();
    if (seconds != null) _seconds = seconds;
    _lines = [];
    for (final line in lyrics.lines) {
      if (line.text.isNotEmpty) _lines.add(_SungLine(_lines.length, line));
    }
    _lyricsOn = on;
    _layLines();
    buttons.mark();
    if (_shownLyrics > 0) this.lyrics.mark();
  }

  set lyricsOn(bool on) {
    _lyricsOn = on;
    buttons.mark();
  }

  // ---- motion

  // A change in accessibility settings applies to the springs that were
  // already moving as well as the next interaction.
  void _finishMotion() {
    for (final spring in [
      _turn,
      ..._digitTurns,
      _slide,
      _run,
      _wake,
      _grab,
      rise,
      fall,
      ..._presses.values,
      for (final digit in _time) digit.turn,
      for (final stop in _stops.values) stop.shown,
    ]) {
      spring.jump(spring.target);
    }
    _trimStops();
    _from = _now = _to;
    _colours = null;
    shift.value = fall.value - rise.value;
    if (_shownLyrics == 0) {
      _clearRows();
    } else {
      _followLyrics(jump: true);
    }
    markAll();
  }

  /// A second press holds a returning page even before the axis is known.
  void holdPage() {
    rise.jump(rise.value);
    fall.jump(fall.value);
    if (_manualSlide) _slide.jump(_slide.value);
    _caught = null;
    _pulled = 0;
  }

  double _resistance(double amount) =>
      amount != 0 && _stops[_place + amount.sign.toInt()] == null ? .16 : 1;

  void releasePull() {
    rise.target = 0;
    fall.target = 0;
    if (reduced || holdsStill) finishPull();
  }

  void finishPull() {
    rise.jump(rise.target);
    fall.jump(fall.target);
    shift.value = fall.value - rise.value;
    buttons.mark();
  }

  /// The page before the display is on.
  void sleep() {
    _wake.jump(0);
    rise.jump(0);
    fall.jump(0);
    shift.value = 0;
    _colours = null;
    markAll();
  }

  void wake() {
    rise.jump(0);
    fall.jump(0);
    shift.value = 0;
    if (reduced) {
      _wake.jump(1);
    } else {
      _wake.target = 1;
    }
    markAll();
  }

  void press(LockTarget? target) {
    for (final MapEntry(:key, :value) in _presses.entries) {
      value.target = key == target ? 1 : 0;
      if (reduced) value.jump(value.target);
    }
    buttons.mark();
  }

  /// Holds the line at [part] of the song, or lets it go.
  void scrubTo(double? part) {
    final length = _length;
    _scrub = part == null ? null : part.clamp(0.0, 1.0) * length;
    _grab.target = part == null ? 0 : 1;
    if (reduced) _grab.jump(_grab.target);
    line.mark();
    edge.mark();
  }

  /// Follows a finger that moved [songs] of a page to the side.
  void drag(double songs) {
    // Undo the resistance at the ends exactly once per pull.
    final at = _slide.value - _place;
    final start = _caught ??= at / _resistance(at);
    _manualSlide = true;
    _pulled = songs;
    final way = start + songs;
    // Rapid skips can still have more than one page to travel.
    final origin = start * _resistance(start);
    final min = math.min(-1.0, origin);
    final max = math.max(1.0, origin);
    _slide.jump(_place + (way * _resistance(way)).clamp(min, max));
    _colours = null;
    markAll();
  }

  /// Lets go of the page, [speed] songs a second. Answers -1 or 1 when it
  /// goes on to that song.
  int release(double speed, {required int at}) {
    final moved = _slide.value - _place;
    final way = moved.sign.toInt();
    final goes =
        way != 0 &&
        _pulled.sign == way &&
        _stops[_place + way] != null &&
        (_pulled.abs() > .28 || speed.abs() > .9 && speed.sign == moved.sign) &&
        skip(way, at: at);
    if (!goes) cancelDrag();
    if (!reduced && !holdsStill) _slide.speed = speed.clamp(-6.0, 6.0);
    return goes ? way : 0;
  }

  /// A system cancellation never commits a skip, even past the threshold.
  void cancelDrag() {
    if (!_manualSlide || _slide.rests && _slide.value == _place) return;
    _slide
      ..target = _place.toDouble()
      ..speed = 0;
    if (reduced || holdsStill) {
      _slide.jump(_slide.target);
      _colours = null;
      markAll();
    }
  }

  /// Shows the song [way] of this one at once; the player follows.
  bool skip(int way, {required int at}) {
    final next = _state.skipped(way, at: at);
    if (next == null || _stops[_place + way] == null) return false;
    _go(_place + way);
    _seconds = 0;
    setState(next);
    return true;
  }

  double get _length => (_state.song?.length.inMilliseconds ?? 0) / 1000;

  /// Moves on by [elapsed] seconds; the song stands at [seconds].
  void step(double elapsed, double seconds) {
    if (_to == null) return;
    final travels = !_turn.rests || _digitTurns.any((turn) => !turn.rests);
    final sliding = !_slide.rests;
    final slides = sliding || _stops.values.any((stop) => !stop.shown.rests);
    final wakes = !_wake.rests;
    final runs = !_run.rests;
    final presses = _presses.values.any((spring) => !spring.rests);
    final ticks = _time.any((digit) => !digit.turn.rests);
    final grabs = !_grab.rests;

    _turn.step(elapsed);
    for (final turn in _digitTurns) {
      turn.step(elapsed);
    }
    if (travels) {
      _now = _turn.rests && _digitTurns.every((turn) => turn.rests)
          ? _to
          : _between(_from!, _to!);
    }
    _slide.step(elapsed);
    if (sliding && _slide.rests) _trimStops();
    for (final stop in _stops.values) {
      stop.shown.step(elapsed);
    }
    _run.step(elapsed);
    _wake.step(elapsed);
    _grab.step(elapsed);
    rise.step(elapsed);
    fall.step(elapsed);
    for (final press in _presses.values) {
      press.step(elapsed);
    }
    for (final digit in _time) {
      digit.turn.step(elapsed);
    }
    if (slides || wakes) _colours = null;

    final moved = (seconds - _seconds).abs() > .001;
    _seconds = seconds;
    final flows = !calm && !reduced && !holdsStill && _run.value > .001;
    if (flows) {
      _phase += elapsed * 3.4 * _run.value;
      _drift += elapsed;
    }

    final all = travels || slides || wakes;
    if (all) {
      back.mark();
      words.mark();
    }
    if (all || runs || flows || moved || grabs) line.mark();
    _markPictures(
      elapsed,
      all: all,
      runs: runs,
      flows: flows,
      moved: moved,
      ticks: ticks,
    );
    if (all || presses || runs || !rise.rests || rise.value > 0) buttons.mark();
    final push = fall.value - rise.value;
    if (shift.value != push) shift.value = push;
    if (_shownLyrics > 0) {
      final before = _sung;
      _followLyrics();
      final sliding = !_scroll.rests;
      final scrolls = sliding || _rows.any(_lineMoves);
      _scroll.step(elapsed);
      if (sliding && _scroll.rests) _trimRows();
      for (final row in _rows) {
        _stepLine(row, elapsed);
      }
      if (all || moved || scrolls || before != _sung) lyrics.mark();
    } else if (travels) {
      if (_to!.linesShown == 0 && _rows.isNotEmpty) _clearRows();
      lyrics.mark();
    }
  }

  /// The page on its way from one look to the other.
  LockPlayerLayout _between(LockPlayerLayout from, LockPlayerLayout to) =>
      LockPlayerLayout.lerp(from, to, _turn.value, [
        for (final turn in _digitTurns) turn.value,
      ]);

  /// Marks the cover and what its picture shows in.
  void _markPictures(
    double elapsed, {
    required bool all,
    required bool runs,
    required bool flows,
    required bool moved,
    required bool ticks,
  }) {
    final picture = _now!.edge > 0;
    if (all || flows && picture) cover.mark();
    if (all || picture && (flows || runs || moved)) edge.mark();
    if (all || runs || ticks || flows && _now!.windowShown > 0) digits.mark();
  }

  void markAll() {
    for (final (layer, _) in under.followedBy(over)) {
      layer.mark();
    }
  }

  void dispose() {
    onChange = null;
    _clearRows();
    _texts.clear();
    _glyphs.clear();
    shift.dispose();
    for (final (layer, _) in under.followedBy(over)) {
      layer.dispose();
    }
  }

  // ---- touch

  /// What lies at [point], in the layout's own units.
  LockTarget? targetAt(Offset point) {
    final now = _now;
    if (now == null || now.controls == 0) return null;
    for (final (target, rect) in [
      (LockTarget.previous, now.previous),
      (LockTarget.play, now.play),
      (LockTarget.next, now.next),
      (LockTarget.favorite, now.favorite),
      (LockTarget.lyrics, now.lyrics),
    ]) {
      if (target == LockTarget.lyrics && !hasLyrics) continue;
      if (target == LockTarget.favorite && !_state.canLove) continue;
      if (touchArea(now, rect).contains(point)) return target;
    }
    if (_length > 0 && lineArea(now).contains(point)) {
      // On a wide page the line turns through the middle of its bounding
      // box. Keep the touch area close to it as it turns.
      final along = now.lineEnd - now.lineStart;
      final delta = point - now.lineStart;
      final across = delta.dx * along.dy - delta.dy * along.dx;
      if (across.abs() <= 24 * along.distance) return LockTarget.line;
    }
    return null;
  }

  /// Where a finger reaches the button at [rect]: 48 pixels or more, however
  /// small the page is.
  static Rect touchArea(LockPlayerLayout layout, Rect rect) =>
      rect.inflate(math.max(4, (48 / layout.scale - rect.shortestSide) / 2));

  static Rect lineArea(LockPlayerLayout layout) =>
      Rect.fromPoints(layout.lineStart, layout.lineEnd).inflate(24);

  double partAt(Offset point) {
    final now = _now!;
    final along = now.lineEnd - now.lineStart;
    final delta = point - now.lineStart;
    if (along.distanceSquared == 0) return 0;
    return (delta.dx * along.dx + delta.dy * along.dy) / along.distanceSquared;
  }

  // ---- drawing

  LockColours _mixColours() {
    final at = _slide.value;
    final a = at.floor();
    final t = _smooth(at - a);
    final here = _stops[_place]?.tint ?? lockTintWithoutCover;
    return LockColours.between(
      _stops[a]?.tint ?? here,
      _stops[a + 1]?.tint ?? here,
      t,
      light: _light,
    );
  }

  double get _wakeFirst => _smooth(_part(_wake.value, 0, .55));
  double get _wakeSecond => _smooth(_part(_wake.value, .25, .8));
  double get _wakeLast => _smooth(_part(_wake.value, .45, 1));

  void _scaled(Canvas canvas, void Function(LockPlayerLayout now) draw) {
    final now = _now;
    if (now == null) return;
    canvas
      ..save()
      ..scale(now.scale);
    draw(now);
    canvas.restore();
  }

  /// Draws the whole page at once, for a picture of it.
  void paint(Canvas canvas, Size size) {
    for (final (_, draw) in under.followedBy(over)) {
      draw(canvas, size);
    }
  }

  void paintBack(Canvas canvas, Size size) {
    canvas.drawRect(
      Offset.zero & size,
      Paint()
        ..color = Color.lerp(
          const Color(0xff000000),
          colours.page,
          _smooth(_part(_wake.value, 0, .3)),
        )!,
    );
  }

  double _amplitude(LockPlayerLayout now) =>
      now.waveHeight * _run.value.clamp(0.0, 1.0);

  /// How far the cover reaches past its edge, for the wave to cut into.
  double _overlap(LockPlayerLayout now) => (_to!.waveHeight + 2) * now.edge;

  void paintCover(Canvas canvas) => _scaled(canvas, (now) {
    final alpha = _wakeSecond;
    if (alpha <= 0) return;
    final over = _overlap(now);
    final rect = now.cover.translate(0, (1 - alpha) * 14 * (1 - now.edge));
    final area = _to!.upright
        ? Rect.fromLTRB(rect.left, rect.top, rect.right + over, rect.bottom)
        : Rect.fromLTRB(rect.left, rect.top, rect.right, rect.bottom + over);
    canvas.save();
    if (now.coverRadius > .1) {
      canvas.clipRRect(
        RRect.fromRectAndRadius(area, Radius.circular(now.coverRadius)),
      );
    } else {
      canvas.clipRect(area);
    }
    canvas.drawRect(
      area,
      Paint()..color = colours.container.withValues(alpha: alpha),
    );
    final side = math.max(area.width, area.height);
    final zoom = 1 + .03 * now.edge * (1 + math.sin(_drift * .2));
    final drawn = side * zoom;
    final at = _slide.value;
    final first = at.floor();
    for (final place in [first, first + 1]) {
      final stop = _stops[place];
      final x = (place - at) * (math.max(drawn, area.width) + 10);
      if (stop == null || x.abs() >= area.width + (drawn - area.width) / 2) {
        continue;
      }
      final to = Rect.fromCenter(
        center: area.center.translate(x, 0),
        width: drawn,
        height: drawn,
      );
      final cover = stop.cover;
      final shown = stop.shown.value.clamp(0.0, 1.0);
      if (shown < 1) _paintNoCover(canvas, to, alpha * (1 - shown));
      if (cover != null && shown > 0) {
        canvas.drawImageRect(
          cover.picture,
          lockCoverSquare(cover.picture),
          to,
          Paint()
            ..filterQuality = FilterQuality.medium
            ..color = Color.fromRGBO(0, 0, 0, alpha * shown),
        );
      }
    }
    canvas.restore();
  });

  void _paintNoCover(Canvas canvas, Rect rect, double alpha) {
    canvas.drawRect(
      rect,
      Paint()..color = colours.container.withValues(alpha: alpha),
    );
    _paintSymbol(
      canvas,
      Symbols.music_note_rounded,
      rect.center,
      rect.width * .44,
      colours.primary.withValues(alpha: alpha * .8),
    );
  }

  /// The wave of the song [along] its line of [length], [played] so far.
  double _wave(
    double along,
    double length,
    double played,
    double height,
    double wave,
  ) => along >= played
      ? 0
      : height *
            math.min(1, math.min((played - along) / 26, along / 18 + .15)) *
            math.sin(along / wave * 2 * math.pi - _phase);

  double get _playedPart {
    final length = _length;
    if (length <= 0) return 0;
    return ((_scrub ?? _seconds) / length).clamp(0.0, 1.0);
  }

  /// The page over the cover's edge, in the shape of the wave.
  void paintEdge(Canvas canvas) => _scaled(canvas, (now) {
    if (now.edge < .02) return;
    final over = _overlap(now) + 1;
    final rect = now.cover;
    final upright = _to!.upright;
    final length = upright ? rect.height : rect.width;
    final played = _playedPart * length;
    final height = _amplitude(now) * now.edge;
    final path = Path();
    Offset at(double along, double off) => upright
        ? Offset(rect.right + off, rect.top + along)
        : Offset(rect.left + along, rect.bottom + off);
    void to(Offset point) => path.lineTo(point.dx, point.dy);
    final start = at(0, _wave(0, length, played, height, now.waveLength));
    path.moveTo(start.dx, start.dy);
    if (height > .05) {
      for (var along = 3.0; along < played; along += 3) {
        to(at(along, _wave(along, length, played, height, now.waveLength)));
      }
    }
    to(at(played, 0));
    to(at(length, 0));
    to(at(length, over));
    to(at(0, over));
    path.close();
    canvas.drawPath(path, Paint()..color = colours.page);
  });

  void paintLine(Canvas canvas) => _scaled(canvas, (now) {
    final alpha = _wakeLast;
    if (alpha <= 0) return;
    final from = now.lineStart;
    final whole = now.lineEnd - from;
    final length = whole.distance;
    final along = whole / length;
    // The side the wave swells to first: down, or out of an upright cover.
    final aside = Offset(along.dy.abs(), along.dx.abs());
    final weight = now.lineWeight;
    final edge = now.edge;
    final hasLength = _length > 0;
    final played = _playedPart * length;
    final gap = 8 * weight * (1 - edge);
    final thick = (4.6 + .8 * edge) * weight;
    final height = _amplitude(now);
    Offset at(double s, [double off = 0]) => from + along * s + aside * off;
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..strokeWidth = thick;
    Color seen(Color color) => color.withValues(alpha: alpha);

    if (!hasLength) {
      // A station has no end: the whole line is what plays.
      _strokeWave(
        canvas,
        paint..color = seen(colours.primary),
        at,
        length,
        (s) => _wave(s, length, length, height, now.waveLength),
      );
      return;
    }
    if (played + gap < length) {
      canvas.drawLine(
        at(math.min(length, played + gap + 1)),
        at(length),
        paint..color = seen(colours.rest),
      );
    }
    final end = (played - gap) * alpha;
    paint.color = seen(colours.primary);
    if (end > 1) {
      final limit = _mix(end, played, edge);
      _strokeWave(
        canvas,
        paint,
        at,
        end,
        (s) => _wave(s, length, limit, height, now.waveLength),
      );
    }
    final hold = _grab.value;
    final reach = (13 + 2 * edge + 5 * hold) * weight;
    canvas.drawLine(
      at(played, -reach),
      at(played, reach),
      paint..strokeWidth = (4.6 + .8 * edge) * weight * (1 - .2 * hold),
    );

    final shown = _scrub ?? _seconds;
    final time = _text(
      _clockOf(shown),
      size: now.played.size,
      weight: 580,
      color: seen(colours.faint),
      figures: true,
    );
    final total = _text(
      _clockOf(_length),
      size: now.length.size,
      weight: 580,
      color: seen(colours.faint),
      figures: true,
    );
    final beside = now.timesBeside;
    final down = _to!.upright
        ? (played - time.height / 2).clamp(
                26.0,
                math.max(26.0, length - time.height * 3.4),
              ) *
              beside
        : 0.0;
    time.paint(canvas, Offset(now.played.x, now.played.y + down));
    total.paint(
      canvas,
      Offset(now.length.x - total.width * (1 - beside), now.length.y),
    );
  });

  static void _strokeWave(
    Canvas canvas,
    Paint paint,
    Offset Function(double s, [double off]) at,
    double end,
    double Function(double s) wave,
  ) {
    final path = Path();
    final start = at(0, wave(0));
    path.moveTo(start.dx, start.dy);
    for (var s = 2.0; s < end; s += 2) {
      final point = at(s, wave(s));
      path.lineTo(point.dx, point.dy);
    }
    final last = at(end, wave(end));
    path.lineTo(last.dx, last.dy);
    canvas.drawPath(path, paint);
  }

  static String _clockOf(double seconds) {
    final whole = seconds.floor();
    final hours = whole ~/ 3600;
    final minutes = whole ~/ 60 % 60;
    final rest = (whole % 60).toString().padLeft(2, '0');
    return hours > 0
        ? '$hours:${minutes.toString().padLeft(2, '0')}:$rest'
        : '$minutes:$rest';
  }

  void paintDigits(Canvas canvas) => _scaled(canvas, (now) {
    final run = _run.value.clamp(0.0, 1.0);
    final stop = _stops[_place];
    final hasCover =
        stop?.cover != null || _stops[_slide.value.floor()]?.cover != null;
    final seen = hasCover ? now.windowShown * _smooth(_part(run, .1, .9)) : 0.0;
    void draw(Color color) {
      for (var i = 0; i < 4; i++) {
        final digit = _time[i];
        final place = now.digits[i];
        final arrives = _smooth(
          _part(_wake.value, .02 + i * .07, .5 + i * .07),
        );
        if (arrives <= 0) continue;
        final full = _mix(
          _mix(430, 720, run),
          _mix(400, 900, run),
          now.windowShown,
        );
        final weight = _mix(400, full, arrives);
        final turn = digit.turn.value.clamp(0.0, 1.0);
        _paintGlyph(
          canvas,
          digit.now,
          place,
          _mix(400, weight, turn),
          color,
          arrives * _smooth(turn * 1.5),
        );
        if (turn < 1) {
          _paintGlyph(
            canvas,
            digit.before,
            place,
            _mix(weight, 400, turn),
            color,
            arrives * (1 - _smooth(turn * 1.8)),
          );
        }
      }
      if (now.colonShown > 0) {
        final colon = now.colon;
        _paintGlyph(
          canvas,
          ':',
          (x: colon.x, y: colon.y - colon.size * .055, size: colon.size),
          _mix(430, 720, run),
          color,
          now.colonShown * _wakeFirst,
        );
      }
    }

    if (seen > .004) {
      final bounds = Rect.fromLTRB(
        now.digits.map((d) => d.x - d.size * .4).reduce(math.min),
        now.digits.map((d) => d.y - d.size * .03).reduce(math.min),
        now.digits.map((d) => d.x + d.size * .4).reduce(math.max),
        now.digits.map((d) => d.y + d.size * .77).reduce(math.max),
      );
      canvas.saveLayer(bounds, Paint());
      draw(const Color(0xffffffff));
      canvas
        ..saveLayer(bounds, Paint()..blendMode = BlendMode.srcIn)
        ..drawRect(bounds, Paint()..color = colours.digits);
      _paintWindow(canvas, now.window, seen);
      canvas
        ..restore()
        ..restore();
    } else {
      draw(colours.digits);
    }
  });

  /// The covers behind the time, drifting a little.
  void _paintWindow(Canvas canvas, Rect window, double alpha) {
    // Large enough at its smallest that the drift never shows its edge.
    final zoom = 1.1 + .045 * math.sin(_drift * .22);
    final side = math.max(window.width, window.height) * zoom;
    final center = window.center.translate(
      math.sin(_drift * .17) * window.width * .012,
      (math.cos(_drift * .13) - 1) * window.height * .012,
    );
    final at = _slide.value;
    final first = at.floor();
    for (final place in [first, first + 1]) {
      final cover = _stops[place]?.cover?.window;
      final x = (place - at) * window.width * 1.12;
      if (cover == null || x.abs() > window.width * 1.1) continue;
      canvas
        ..save()
        ..clipRect(
          Rect.fromCenter(
            center: window.center.translate(x, 0),
            width: window.width * 1.1,
            height: window.height * 1.1,
          ),
        )
        ..drawImageRect(
          cover,
          lockCoverSquare(cover),
          Rect.fromCenter(
            center: center.translate(x, 0),
            width: side,
            height: side,
          ),
          Paint()
            ..filterQuality = FilterQuality.medium
            ..color = Color.fromRGBO(
              0,
              0,
              0,
              alpha * _stops[place]!.shown.value.clamp(0.0, 1.0),
            ),
        )
        ..restore();
    }
  }

  void paintWords(Canvas canvas) => _scaled(canvas, (now) {
    final first = _wakeFirst;
    if (first <= 0) return;
    if (_date.isNotEmpty) {
      _paintLineOf(
        canvas,
        _date,
        now.date,
        _to!.date,
        weight: 640,
        spacing: -.006,
        color: colours.date.withValues(alpha: first),
      );
    }
    final second = _wakeSecond;
    if (second <= 0) return;
    final at = _slide.value;
    final place = at.floor();
    final t = at - place;
    for (var i = 0; i < 2; i++) {
      final song = _stops[place + i]?.song;
      if (song == null) continue;
      final alpha =
          _smooth(i == 0 ? 1 - _part(t, 0, .5) : _part(t, .5, 1)) * second;
      if (alpha <= .004) continue;
      final offset = Offset((i == 0 ? -t : 1 - t) * 46, (1 - second) * 14);
      LockWords moved(LockWords words) => (
        x: words.x + offset.dx,
        y: words.y + offset.dy,
        width: words.width,
        size: words.size,
      );
      _paintLineOf(
        canvas,
        song.title,
        moved(now.title),
        _to!.title,
        weight: 720,
        spacing: -.02,
        color: colours.ink.withValues(alpha: alpha),
      );
      _paintLineOf(
        canvas,
        song.artist,
        moved(now.artist),
        _to!.artist,
        weight: 520,
        spacing: 0,
        color: colours.faint.withValues(alpha: alpha),
      );
    }
  });

  /// One line of text at [now], set for where it goes ([to]) so that it is
  /// not laid out again on its way.
  void _paintLineOf(
    Canvas canvas,
    String text,
    LockWords now,
    LockWords to, {
    required double weight,
    required double spacing,
    required Color color,
  }) {
    final painter = _text(
      text,
      size: to.size,
      weight: weight,
      spacing: spacing,
      color: color,
      width: to.width,
    );
    canvas
      ..save()
      ..translate(now.x, now.y)
      ..scale(now.size / to.size);
    painter.paint(canvas, Offset.zero);
    canvas.restore();
  }

  void paintButtons(Canvas canvas) => _scaled(canvas, (now) {
    final alpha = now.controls * _wakeLast;
    if (alpha <= 0) return;
    final down = (1 - _wakeLast) * 22;
    final run = _run.value.clamp(0.0, 1.0);
    final previous = _presses[LockTarget.previous]!.value;
    final play = _presses[LockTarget.play]!.value;
    final next = _presses[LockTarget.next]!.value;

    // A pressed button grows and its neighbours give way.
    void button(
      LockTarget target,
      Rect rect,
      double radius,
      IconData symbol,
      double size, {
      bool filled = true,
      bool full = false,
      double shown = 1,
    }) {
      final press = _presses[target]!.value.clamp(0.0, 1.0);
      final box = RRect.fromRectAndRadius(
        rect.translate(0, down),
        Radius.circular(_mix(radius, 18, press)),
      );
      final opacity = alpha * shown;
      canvas.drawRRect(
        box,
        Paint()
          ..color = (full ? colours.primary : colours.container).withValues(
            alpha: opacity,
          ),
      );
      final ink = full ? colours.onPrimary : colours.ink;
      if (press > 0) {
        canvas.drawRRect(
          box,
          Paint()..color = colours.ink.withValues(alpha: .12 * press * opacity),
        );
      }
      _paintSymbol(
        canvas,
        symbol,
        box.center,
        size,
        ink.withValues(alpha: opacity),
        filled: filled,
      );
    }

    Rect grown(Rect rect, double left, double right) => Rect.fromLTRB(
      rect.left - left,
      rect.top,
      rect.right + right,
      rect.bottom,
    );
    button(
      LockTarget.previous,
      grown(now.previous, 0, previous * 12 - play * 6),
      30,
      Symbols.skip_previous_rounded,
      32,
    );
    button(
      LockTarget.play,
      grown(now.play, play * 6 - previous * 12, play * 6 - next * 12),
      _mix(26, now.play.height / 2, run),
      _state.playing ? Symbols.pause_rounded : Symbols.play_arrow_rounded,
      36,
      full: true,
    );
    button(
      LockTarget.next,
      grown(now.next, next * 12 - play * 6, 0),
      30,
      Symbols.skip_next_rounded,
      32,
    );
    button(
      LockTarget.lyrics,
      now.lyrics,
      now.lyrics.height / 2,
      Symbols.lyrics_rounded,
      24,
      filled: _lyricsOn && hasLyrics,
      full: _lyricsOn && hasLyrics,
      shown: hasLyrics ? 1 : .4,
    );
    if (_state.canLove) {
      button(
        LockTarget.favorite,
        now.favorite,
        now.favorite.height / 2,
        Symbols.favorite_rounded,
        24,
        filled: _state.loved,
        full: _state.loved,
      );
    }
    _paintLock(canvas, now.lock, alpha);
  });

  /// The lock opens as the page goes up.
  void _paintLock(Canvas canvas, Offset center, double alpha) {
    final up = rise.value.clamp(0.0, 1.0);
    final open = (up * 5).clamp(0.0, 1.0);
    final color = colours.faint.withValues(alpha: alpha);
    canvas
      ..save()
      ..translate(center.dx - 12, center.dy - 14 - up * 40)
      ..drawRRect(
        RRect.fromRectAndRadius(
          const Rect.fromLTWH(4, 12, 16, 12.5),
          const Radius.circular(3.6),
        ),
        Paint()..color = color,
      )
      ..translate(0, -3.4 * open)
      ..translate(7, 13)
      ..rotate(-16 * open * math.pi / 180)
      ..translate(-7, -13)
      ..drawPath(
        Path()
          ..moveTo(7, 13)
          ..lineTo(7, 8.4)
          ..arcToPoint(const Offset(17, 8.4), radius: const Radius.circular(5))
          ..lineTo(17, 13),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.3
          ..strokeCap = StrokeCap.round
          ..color = color,
      )
      ..restore();
  }

  // ---- lyrics

  /// The room between two lines and the height of a row, over the type size,
  /// and how far the letters stand apart.
  double get _lineGap => .42;
  double get _rowHeight => 1.13;
  double get _lineSpacing => -.022;
  static const _balanceSteps = 6;

  TextPainter _linePainter(
    _SungLine line,
    double size,
    double width,
    List<(int, int, double)> parts,
  ) {
    final style = _style(size, 740, spacing: _lineSpacing, height: _rowHeight);
    final text = line.line.text;
    return TextPainter(
      textDirection: _directionOf(text),
      text: TextSpan(
        style: style,
        children: [
          for (final (from, to, alpha) in parts)
            TextSpan(
              text: text.substring(from, to),
              style: TextStyle(color: colours.ink.withValues(alpha: alpha)),
            ),
        ],
      ),
    )..layout(maxWidth: width);
  }

  void _layLines() {
    final to = _to;
    if (to == null || _lines.isEmpty) return;
    if (to.linesShown == 0 && _shownLyrics == 0) {
      _clearRows();
      return;
    }
    final look = (to.lines.size, to.lineSize);
    if (_linesLook == look) return;
    _clearRows();
    _linesLook = look;
    _followLyrics(jump: true);
  }

  void _clearRows() {
    for (final line in _rows) {
      _releaseLine(line);
    }
    _rows.clear();
    _linesLook = null;
    _sung = _end = 0;
    _scroll.jump(0);
  }

  void _releaseLine(_SungLine line) => line.dispose();

  bool _lineMoves(_SungLine line) => !line.shown.rests;

  void _stepLine(_SungLine line, double elapsed) => line.shown.step(elapsed);

  void _aimLine(_SungLine line, {required bool jump}) {
    line.shown.target = _shownAhead(line.index - _sung);
    if (jump) line.shown.jump(line.shown.target);
  }

  void _trimRows() {
    _rows.removeWhere((line) {
      if (line.index >= _sung && line.index < _end) return false;
      _releaseLine(line);
      return true;
    });
  }

  /// The narrowest width that keeps the number of rows, so that no row ends
  /// in a single short word.
  double _balancedWidth(_SungLine line, double size, double width) {
    final rows = line.height;
    if (rows < size * _rowHeight * 1.5) return width;
    var narrow = width * .5;
    var wide = width;
    // Shape the text only once. All six trials differ in width alone.
    final painter = _linePainter(line, size, (narrow + wide) / 2, [
      (0, line.line.text.length, 1),
    ]);
    try {
      for (var i = 0; i < _balanceSteps; i++) {
        final middle = (narrow + wide) / 2;
        if (i > 0) painter.layout(maxWidth: middle);
        final fits =
            painter.height <= rows + 1 && painter.minIntrinsicWidth <= middle;
        fits ? wide = middle : narrow = middle;
      }
      return wide;
    } finally {
      painter.dispose();
    }
  }

  void _followLyrics({bool jump = false}) {
    if (_linesLook == null) return;
    var now = _sung;
    if (_seconds < _lines[now].line.start - .25) now = 0;
    while (now + 1 < _lines.length &&
        _seconds >= _lines[now + 1].line.start - .25) {
      now++;
    }
    if (!jump && now == _sung) return;
    _sung = now;
    final to = _to!;
    final size = to.lineSize;
    final gap = size * _lineGap;
    final height = to.lines.height;
    final instant = jump || reduced;
    // Only lay out the destination, even on a seek across a whole song.
    final added = <_SungLine>[];
    _end = now;
    var top = 0.0;
    do {
      final line = _lines[_end++];
      if (line.height == 0) {
        final painter = _linePainter(line, size, to.lines.width, [
          (0, line.line.text.length, 1),
        ]);
        line.height = painter.height;
        painter.dispose();
        _aimLine(line, jump: true);
        added.add(line);
      }
      top += line.height + gap;
    } while (_end < _lines.length && top < height + size);

    // Keep the lines still on screen. During a reversal they can belong
    // to either page. Anchor the new layout to the nearest of them so a
    // wrapped line changes neither its position nor its velocity.
    _SungLine? anchor;
    _rows.removeWhere((line) {
      final y = line.top - _scroll.value;
      final visible = !instant && y + line.height + size * 2 >= 0 && y < height;
      if (!visible && (line.index < now || line.index >= _end)) {
        _releaseLine(line);
        return true;
      }
      if (visible &&
          (anchor == null || y.abs() < (anchor!.top - _scroll.value).abs())) {
        anchor = line;
      }
      _aimLine(line, jump: instant);
      return false;
    });
    final before = anchor?.top;
    _rows
      ..addAll(added)
      ..sort((a, b) => a.index.compareTo(b.index));
    top = 0;
    for (final line in _rows) {
      line.top = top;
      top += line.height + gap;
    }
    _scroll.target = _lines[now].top;
    if (before == null) {
      _scroll.jump(_scroll.target);
    } else {
      _scroll.value += anchor!.top - before;
    }
    if (_scroll.rests) _trimRows();
  }

  /// How much of a line is seen that comes [ahead] lines after the one sung.
  double _shownAhead(int ahead) => switch (ahead) {
    < 0 => 0,
    0 => 1,
    1 => .42,
    2 => .3,
    3 => .2,
    4 => .14,
    _ => .1,
  };

  /// How much of a word that starts at [start] is sung, until [end].
  double _sungPart(double start, double end) => _mix(
    .42,
    1,
    _smooth(_part(_seconds, start - .08, math.max(start + .16, end - .02))),
  );

  void paintLyrics(Canvas canvas) => _scaled(canvas, (now) {
    final alpha = now.linesShown * _wakeSecond;
    if (alpha <= .004 || _lines.isEmpty) return;
    final zone = now.lines;
    final size = now.lineSize;
    // On their way the time and the cover lie behind the lines, so there the
    // lines themselves fade. At rest the page over them costs less.
    final travels = !identical(now, _to) || alpha < 1;
    final area = Rect.fromLTRB(
      zone.left - 6,
      zone.top,
      zone.right + 6,
      zone.bottom,
    );
    canvas
      ..save()
      ..clipRect(area);
    if (travels) canvas.saveLayer(area, Paint());
    for (final line in _rows) {
      final y = zone.top + line.top - _scroll.value + size * 1.05;
      if (y > zone.bottom) break;
      final shown = line.shown.value.clamp(0.0, 1.0) * alpha;
      if (y + line.height < zone.top || shown < .01) continue;
      // Steps too small to see do not set the text again.
      double stepped(double value) => (value * 40).round() / 40;
      final text = line.line.text;
      final words = line.line.words;
      final parts = <(int, int, double)>[];
      if (line.index != _sung) {
        parts.add((0, text.length, stepped(shown)));
      } else if (words.isEmpty) {
        final start = line.line.start;
        parts.add((
          0,
          text.length,
          stepped(shown * _sungPart(start, start + .3)),
        ));
      } else {
        if (words.first.$2 > 0) {
          parts.add((0, words.first.$2, stepped(shown)));
        }
        for (var w = 0; w < words.length; w++) {
          final (start, from) = words[w];
          final last = w + 1 == words.length;
          final to = last ? text.length : words[w + 1].$2;
          final end = last ? start + .5 : words[w + 1].$1;
          parts.add((from, to, stepped(shown * _sungPart(start, end))));
        }
      }
      final look = Object.hashAll([colours.ink, ...parts]);
      if (line.painter == null || line.look != look) {
        line.painter?.dispose();
        line
          ..look = look
          ..painter = _linePainter(
            line,
            size,
            line.balanced ??= _balancedWidth(line, size, zone.width),
            parts,
          );
      }
      line.painter!.paint(canvas, Offset(zone.left, y));
    }
    // Both ends fade.
    final page = colours.page;
    void fade(double from, double to) => canvas.drawRect(
      Rect.fromLTRB(
        zone.left - 12,
        from < to ? from - 6 : to,
        zone.right + 12,
        from < to ? to : from + 6,
      ),
      Paint()
        ..blendMode = travels ? BlendMode.dstOut : BlendMode.srcOver
        ..shader = ui.Gradient.linear(Offset(0, from), Offset(0, to), [
          page,
          page.withValues(alpha: 0),
        ]),
    );
    fade(zone.top, zone.top + 34);
    fade(zone.bottom, zone.bottom - 90);
    if (travels) canvas.restore();
    canvas.restore();
  });

  // ---- text

  static const _family = 'Google Sans Flex';

  TextStyle _style(
    double size,
    double weight, {
    double spacing = 0,
    double? height,
    Color? color,
    bool figures = false,
  }) => TextStyle(
    fontFamily: _family,
    fontSize: size,
    height: height,
    leadingDistribution: TextLeadingDistribution.even,
    letterSpacing: size * spacing,
    // The nearest named weight is for the letters another font has to draw.
    fontWeight: FontWeight.values[(weight / 100).round().clamp(1, 9) - 1],
    fontVariations: [
      ui.FontVariation('wght', weight),
      const ui.FontVariation('ROND', 100),
    ],
    fontFeatures: figures ? const [ui.FontFeature.tabularFigures()] : null,
    color: color,
  );

  static TextDirection _directionOf(String text) {
    // By the first letter that has a direction, as a browser does.
    for (final rune in text.runes) {
      if (rune >= 0x590 && rune <= 0x8ff || rune >= 0xfb1d && rune <= 0xfefc) {
        return TextDirection.rtl;
      }
      if (rune >= 0x41 && rune <= 0x5a ||
          rune >= 0x61 && rune <= 0x7a ||
          rune >= 0xc0) {
        return TextDirection.ltr;
      }
    }
    return TextDirection.ltr;
  }

  final _texts = _Kept<TextPainter>(56, (painter) => painter.dispose());

  TextPainter _text(
    String text, {
    required double size,
    required double weight,
    required Color color,
    double spacing = 0,
    double width = double.infinity,
    bool figures = false,
  }) => _texts.of(
    (text, size, weight, color.toARGB32(), width),
    // Every line starts at the left, also one that reads from the right.
    () => TextPainter(
      text: TextSpan(
        text: text,
        style: _style(
          size,
          weight,
          spacing: spacing,
          height: 1.2,
          color: color,
          figures: figures,
        ),
      ),
      textDirection: _directionOf(text),
      textAlign: TextAlign.left,
      maxLines: 1,
      ellipsis: '…',
    )..layout(maxWidth: width),
  );

  /// Draws [icon] of the app's symbols around [center], [size] wide.
  void _paintSymbol(
    Canvas canvas,
    IconData icon,
    Offset center,
    double size,
    Color color, {
    bool filled = true,
  }) {
    final painter = _texts.of(
      (icon, size, color.toARGB32(), filled),
      () => TextPainter(
        text: TextSpan(
          text: String.fromCharCode(icon.codePoint),
          style: TextStyle(
            fontFamily: icon.fontFamily,
            package: icon.fontPackage,
            fontSize: size,
            height: 1,
            fontVariations: [ui.FontVariation('FILL', filled ? 1 : 0)],
            color: color,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout(),
    );
    painter.paint(
      canvas,
      center - Offset(painter.width / 2, painter.height / 2),
    );
  }

  // A digit set once at this size and drawn at any.
  static const _glyphSize = 200.0;
  final _glyphs = _Kept<ui.Paragraph>(72, (paragraph) => paragraph.dispose());

  void _paintGlyph(
    Canvas canvas,
    String glyph,
    LockDigit place,
    double weight,
    Color color,
    double alpha,
  ) {
    if (alpha <= .004) return;
    final heavy = (weight / 5).round() * 5;
    final seen = color.withValues(alpha: (alpha * 64).round() / 64);
    final paragraph = _glyphs.of((glyph, heavy, seen.toARGB32()), () {
      final style = _style(_glyphSize, heavy.toDouble(), color: seen);
      final builder = ui.ParagraphBuilder(style.getParagraphStyle())
        ..pushStyle(style.getTextStyle())
        ..addText(glyph);
      return builder.build()
        ..layout(const ui.ParagraphConstraints(width: double.infinity));
    });
    canvas
      ..save()
      ..translate(place.x, place.y + lockDigitHeight * place.size)
      ..scale(place.size / _glyphSize)
      ..drawParagraph(
        paragraph,
        Offset(-paragraph.maxIntrinsicWidth / 2, -paragraph.alphabeticBaseline),
      )
      ..restore();
  }
}

/// Text that is set, the [limit] pieces used last. One at a time goes, never
/// one that this frame still draws.
class _Kept<V extends Object> {
  _Kept(this.limit, this.dispose);

  final int limit;
  final void Function(V value) dispose;
  final _values = <Object, V>{};

  V of(Object key, V Function() make) {
    final value = _values.remove(key) ?? make();
    _values[key] = value;
    if (_values.length > limit) dispose(_values.remove(_values.keys.first)!);
    return value;
  }

  void clear() {
    _values.values.forEach(dispose);
    _values.clear();
  }
}
