import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/gestures.dart';
import 'package:flutter/scheduler.dart' show Ticker;
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/models/equalizer_settings.dart';
import 'package:mornye/screens/equalizer/equalizer_line.dart';
import 'package:mornye/screens/onboarding/onboarding_motion.dart';
import 'package:mornye/screens/onboarding/onboarding_shapes.dart';
import 'package:mornye/theme/app_motion.dart';
import 'package:mornye/theme/material_motion.dart';

/// `63 Hz`, `1.25 kHz` or `16 kHz`.
String soundFrequencyLabel(double hz) {
  String number(double value, int digits) {
    final text = value.toStringAsFixed(digits);
    return text.contains('.') ? text.replaceFirst(RegExp(r'\.?0+$'), '') : text;
  }

  return hz < 1000 ? '${number(hz, 1)} Hz' : '${number(hz / 1000, 2)} kHz';
}

/// A gain with its sign and a true minus: `+3.5 dB`, `0.0 dB`, `−2.0 dB`.
String soundGainLabel(double gain) {
  final text = gain.abs().toStringAsFixed(1);
  if (text == '0.0') return '$text dB';
  return '${gain > 0 ? '+' : '−'}$text dB';
}

/// Repaints without a rebuild.
class _Frame extends ChangeNotifier {
  void next() => notifyListeners();
}

/// Takes a touch at once, unless it [waits]: it is then taken when it goes
/// across, and left to the scrolling page when it goes up or down.
class _ShapeTouch extends OneSequenceGestureRecognizer {
  _ShapeTouch({required this.waits, required this.taken, required this.left});

  final bool Function(int pointer) waits;
  final ValueChanged<int> taken, left;

  static const _slop = 8.0;
  final _from = <int, Offset>{};

  @override
  void addAllowedPointer(PointerDownEvent event) {
    super.addAllowedPointer(event);
    if (waits(event.pointer)) {
      _from[event.pointer] = event.position;
    } else {
      resolve(GestureDisposition.accepted);
    }
  }

  @override
  void handleEvent(PointerEvent event) {
    if (_from[event.pointer] case final from?) {
      final moved = event.position - from;
      if (event is PointerUpEvent ||
          moved.dx.abs() > _slop && moved.dx.abs() > moved.dy.abs()) {
        resolvePointer(event.pointer, GestureDisposition.accepted);
      } else if (moved.dy.abs() > _slop) {
        resolvePointer(event.pointer, GestureDisposition.rejected);
      }
    }
    stopTrackingIfPointerNoLongerDown(event);
  }

  @override
  void acceptGesture(int pointer) {
    if (_from.remove(pointer) != null) taken(pointer);
  }

  @override
  void rejectGesture(int pointer) {
    if (_from.remove(pointer) != null) left(pointer);
    stopTrackingPointer(pointer);
  }

  @override
  void didStopTrackingLastPointer(int pointer) {}

  @override
  String get debugDescription => 'sound shape';
}

/// What a finger or the mouse button holds.
class _Hold {
  _Hold(this.index, this.from, {this.grab = Offset.zero, this.side = 0});

  int index;
  final Offset from;

  /// From the finger to the middle of what it holds.
  final Offset grab;

  /// The width handle it holds: -1, 1, or 0 for the point itself.
  final int side;

  bool moved = false;

  /// Draws across the bands rather than pulling one.
  bool free = false;

  /// Nothing more follows until the finger lifts.
  bool done = false;
}

/// The equalizer as one shape that is pulled by hand: a band or a filter
/// follows the finger, and everything else follows it on springs.
class SoundShape extends StatefulWidget {
  const SoundShape({
    super.key,
    required this.settings,
    required this.onChanged,
    required this.held,
    required this.selected,
    required this.onSelected,
    required this.outline,
    this.correction = const [],
    this.flat = false,
    this.showsWithout = true,
    this.blocked = false,
    this.onBlocked,
    this.onFull,
    this.edge = 24,
    this.rounded = false,
  });

  /// The listener's own sound.
  final EqualizerSettings settings;
  final ValueChanged<EqualizerSettings> onChanged;

  /// The frequency under the finger, null when nothing is held.
  final ValueNotifier<double?> held;

  /// The parametric filter the page shows.
  final int selected;
  final ValueChanged<int> onSelected;

  /// The outline of the handle, which is that of the song's cover.
  final SoftShape outline;

  /// The headphones' correction under the sound, if it plays.
  final List<EqualizerFilter> correction;

  /// Shows the headphones as they are, without the listener's sound.
  final bool flat;

  /// Whether the sound without the equalizer stands behind the other.
  final bool showsWithout;

  /// The music plays past the equalizer, so the shape only looks.
  final bool blocked;
  final VoidCallback? onBlocked;

  /// Another filter was asked for while there are as many as there can be.
  final VoidCallback? onFull;

  final double edge;

  /// Rounds the shape's corners, where it does not reach the screen's edges.
  final bool rounded;

  @override
  State<SoundShape> createState() => _SoundShapeState();
}

class _SoundShapeState extends State<SoundShape>
    with SingleTickerProviderStateMixin {
  static const _bandLimit = 15.0;

  late final Ticker _ticker = createTicker(_tick);
  final _frame = _Frame();
  Duration _last = Duration.zero;

  /// The curve shown, and the one the headphones have by themselves.
  final _curve = SoundLine();
  final _own = SoundLine(stiffness: 150, damping: .66);

  /// 1 while the equalizer plays, 0 while it rests.
  late final _awake = StageSpring(
    widget.settings.enabled && !widget.blocked ? 1 : 0,
    stiffness: 120,
    damping: .9,
  );
  final _range = StageSpring(_bandLimit, stiffness: 160, damping: .9);
  final _bubble = StageSpring(0, stiffness: 420, damping: .72);
  final _grip = StageSpring(0, stiffness: 420, damping: .5);
  final _dots = StageSpring(1, stiffness: 160, damping: .8);
  final _turn = StageSpring(0, stiffness: 160, damping: .6);
  late final _behind = StageSpring(
    widget.showsWithout ? 1 : 0,
    stiffness: 120,
    damping: .9,
  );
  late final _outline = ShapeMorph(widget.outline);

  late final _springs = [_awake, _range, _bubble, _grip, _dots, _turn, _behind];

  /// The settings and the filter as they are now, also between two builds.
  late EqualizerSettings _settings = widget.settings;
  late int _selected = widget.selected;

  Size _size = Size.zero;

  /// The band or filter in hand, or the last one that was.
  int _active = -1;

  /// How far the finger is past the end of a band.
  double _over = 0;
  _Hold? _hold;
  bool _hovering = false;
  bool _keys = false;
  MouseCursor _cursor = MouseCursor.defer;

  final _fingers = <int, Offset>{};

  /// A finger beside everything it could hold, which may yet scroll the page.
  PointerDownEvent? _waiting;
  ({double distance, double q})? _pinch;
  Duration _tapAt = Duration.zero;
  int _tapped = -1;
  int _release = 0;

  List<EqualizerFilter>? _correctionOf;
  late Float64List _correction;
  final _samples = <({EqualizerFilter filter, Float64List gains})?>[];
  List<double> _bandPlaces = const [];

  final _words = <Object, TextPainter>{};
  final _sliders = <({Object inputs, Widget child})?>[];

  // A moving grip can leave both areas and the selected filter unchanged.
  (Size, double, double, bool)? _geometry;
  final _areas = <SoundLine, Path>{};
  (Float64List, Path)? _single;
  Float32List? _marks;

  bool _still = false;
  bool _waves = true;
  bool get _parametric => _settings.parametric;
  int get _count =>
      _parametric ? _settings.filters.length : _settings.gains.length;
  bool get _hasActive => _active >= 0 && _active < _count;

  @override
  void initState() {
    super.initState();
    _aim(jump: true);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _still =
        MediaQuery.disableAnimationsOf(context) ||
        !TickerMode.valuesOf(context).enabled;
    _waves = MaterialMotionScope.of(context).atLeast(MaterialMotionTier.mid);
    _clearWords();
    if (_still && _ticker.isActive) {
      _run();
    } else {
      _frame.next();
    }
  }

  @override
  void didUpdateWidget(SoundShape old) {
    super.didUpdateWidget(old);
    _selected = widget.selected;
    _outline.to(widget.outline);
    if (old.showsWithout != widget.showsWithout) {
      _behind.target = widget.showsWithout ? 1 : 0;
      _run();
    }
    final before = _settings;
    final now = widget.settings;
    final flat = old.flat != widget.flat;
    final corrected = !identical(old.correction, widget.correction);
    final blocked = old.blocked != widget.blocked;
    if (identical(before, now) && !flat && !corrected && !blocked) {
      if (old.outline != widget.outline) {
        _run();
      } else if (old.selected != widget.selected ||
          old.edge != widget.edge ||
          old.rounded != widget.rounded) {
        _frame.next();
      }
      return;
    }
    _settings = now;
    if (before.parametric != now.parametric ||
        before.gains.length != now.gains.length ||
        !_hasActive) {
      _letGo();
      if (before.parametric != now.parametric ||
          before.gains.length != now.gains.length) {
        _active = -1;
        _dots
          ..value = 0
          ..target = 1;
      }
    }
    final switched = before.enabled != now.enabled || blocked;
    final slid = !flat && !corrected && !switched && _isSlide(before, now);
    _aim(
      from: slid
          ? null
          : switched
          ? 1
          : flat || corrected
          ? .1
          : 0,
    );
  }

  /// Whether [now] is [before] with one value moved, as a slider does, so the
  /// curve follows at once and not as a wave.
  static bool _isSlide(EqualizerSettings before, EqualizerSettings now) {
    if (before.parametric != now.parametric) return false;
    if (!now.parametric) return identical(before.gains, now.gains);
    if (before.filters.length != now.filters.length) return false;
    var moved = 0;
    for (final (i, filter) in now.filters.indexed) {
      final old = before.filters[i];
      if (old == filter) continue;
      if (old.type != filter.type || old.enabled != filter.enabled) {
        return false;
      }
      moved++;
    }
    return moved <= 1;
  }

  @override
  void dispose() {
    _ticker.dispose();
    _frame.dispose();
    _clearWords();
    super.dispose();
  }

  // Motion

  void _run() {
    if (!mounted) return;
    if (_still) {
      _ticker.stop();
      for (final spring in _springs) {
        spring.step(double.infinity);
      }
      _curve.step(double.infinity);
      _own.step(double.infinity);
      _outline.step(double.infinity);
      _frame.next();
    } else if (!_ticker.isActive) {
      _last = Duration.zero;
      _ticker.start();
    }
  }

  void _tick(Duration elapsed) {
    final seconds =
        math.min((elapsed - _last).inMicroseconds / 1e6, .05) /
        MotionPace.timeScale;
    _last = elapsed;
    for (final spring in _springs) {
      spring.step(seconds);
    }
    _curve.step(seconds);
    _own.step(seconds);
    _outline.step(seconds);
    _frame.next();
    if (_curve.isResting &&
        _own.isResting &&
        _outline.isResting &&
        _springs.every((spring) => spring.isResting)) {
      _ticker.stop();
    }
  }

  /// The same samples draw the selected filter and contribute to the full
  /// curve. Pulling one filter leaves the other responses intact.
  Float64List _sample(int index) {
    final filters = _settings.filters;
    if (_samples.length != filters.length) _samples.length = filters.length;
    final filter = filters[index];
    final cached = _samples[index];
    if (cached != null &&
        (identical(cached.filter, filter) || cached.filter == filter)) {
      return cached.gains;
    }
    final gains = EqualizerSettings.sampleFilters([
      filter,
    ], SoundAxis.frequencies);
    _samples[index] = (filter: filter, gains: gains);
    return gains;
  }

  Float64List _filterCurve() {
    final curve = Float64List(SoundAxis.points);
    for (final (index, filter) in _settings.filters.indexed) {
      if (!filter.enabled || filter.gain == 0) continue;
      final gains = _sample(index);
      for (var i = 0; i < curve.length; i++) {
        curve[i] += gains[i];
      }
    }
    return curve;
  }

  /// Sends the shape to what is set now: at once under a finger, else as a
  /// wave that starts at the place [from].
  void _aim({double? from, bool jump = false}) {
    final origin = _waves ? from : null;
    if (!identical(_correctionOf, widget.correction)) {
      _correctionOf = widget.correction;
      _correction = EqualizerSettings.sampleFilters(
        widget.correction,
        SoundAxis.frequencies,
      );
      for (var i = 0; i < _correction.length; i++) {
        _correction[i] = -_correction[i].clamp(-20.0, 20.0);
      }
      _areas.remove(_own);
      _own.aim(_correction, from: origin);
    }
    final awake = _settings.enabled && !widget.blocked;
    _awake.target = awake ? 1 : 0;
    _range.target =
        _parametric && _settings.filters.any((filter) => filter.gain.abs() > 14)
        ? 24
        : _bandLimit;
    final Float64List goal;
    if (widget.flat || !awake) {
      goal = _correction;
    } else {
      goal = _parametric ? _filterCurve() : soundCurve(_settings);
      final at = _hasActive ? _placeOf(_active) : 0.0;
      for (var i = 0; i < goal.length; i++) {
        goal[i] = goal[i].clamp(-24.0, 24.0);
        if (_over != 0) {
          final away = (i / (goal.length - 1) - at) / .05;
          goal[i] += _over * math.exp(-away * away);
        }
      }
    }
    _areas.remove(_curve);
    _curve
      ..stiffness = origin == null ? 1100 : 170
      ..damping = origin == null ? .82 : .56
      ..aim(goal, from: origin);
    if (jump) {
      _curve.jump();
      _own.jump();
      _awake.jump(_awake.target);
      _range.jump(_range.target);
    } else {
      _run();
    }
  }

  // Places on the shape

  double _x(double place) =>
      widget.edge + place * (_size.width - 2 * widget.edge);
  double _place(double x) =>
      (x - widget.edge) / (_size.width - 2 * widget.edge);
  double get _middle => _size.height * .46;
  double get _reach => _size.height * .34;
  double _y(double gain) => _middle - gain / _range.value * _reach;
  double _gain(double y) => (_middle - y) / _reach * _range.target;

  double _hzOf(int index) => _parametric
      ? _settings.filters[index].frequency
      : _settings.frequencies[index];
  double _gainOf(int index) =>
      _parametric ? _settings.filters[index].gain : _settings.gains[index];
  double _placeOf(int index) {
    if (_parametric) return SoundAxis.placeOf(_hzOf(index));
    if (_bandPlaces.length != _count) {
      _bandPlaces = _settings.frequencies
          .map(SoundAxis.placeOf)
          .toList(growable: false);
    }
    return _bandPlaces[index];
  }

  Offset _pointOf(int index) => Offset(
    _x(_placeOf(index)),
    _y(_parametric ? _gainOf(index) : _curve.at(_placeOf(index))),
  );

  /// How far the width handles stay from the point, so a narrow peak's can
  /// still be held.
  static const _wingGap = 30.0;

  /// Where the two width handles of a peak stand.
  (double, double) _wings(EqualizerFilter filter) {
    final half = octavesOf(filter.q) / 2 / SoundAxis.octaves;
    final away = _wingGap + _x(half) - _x(0);
    final at = _x(SoundAxis.placeOf(filter.frequency));
    final end = math.max(12.0, _size.width - 12);
    return (
      (at - away).clamp(12.0, end).toDouble(),
      (at + away).clamp(12.0, end).toDouble(),
    );
  }

  int _nearestBand(double x) {
    var best = 0;
    for (var i = 1; i < _count; i++) {
      if ((_x(_placeOf(i)) - x).abs() < (_x(_placeOf(best)) - x).abs()) {
        best = i;
      }
    }
    return best;
  }

  /// The filter within [reach] of [at], the selected one first, or -1.
  int _filterAt(Offset at, {double reach = 32}) {
    var best = -1;
    var nearest = reach;
    for (var i = 0; i < _count; i++) {
      final away = (_pointOf(i) - at).distance;
      if (away < nearest || (away == nearest && i == _selected)) {
        nearest = away;
        best = i;
      }
    }
    return best;
  }

  // Changes

  void _change(EqualizerSettings next) {
    // What is pulled should be heard, so a resting equalizer wakes up.
    _settings = next.enabled ? next : next.copyWith(enabled: true);
    widget.onChanged(_settings);
  }

  void _setBand(int index, double gain) {
    final next = (gain * 2).round().clamp(-30, 30) / 2;
    _over = gain > _bandLimit
        ? math.min(2, (gain - _bandLimit) * .25)
        : gain < -_bandLimit
        ? math.max(-2, (gain + _bandLimit) * .25)
        : 0;
    final before = _settings.gains[index];
    if (next == before) return;
    if (next == 0 || next.abs() == _bandLimit) HapticFeedback.selectionClick();
    _turn.target += (next - before) * .09;
    _change(
      _settings.copyWith(
        gains: [
          for (final (i, gain) in _settings.gains.indexed)
            i == index ? next : gain,
        ],
      ),
    );
  }

  void _setFilter(int index, EqualizerFilter filter) => _change(
    _settings.copyWith(
      filters: [
        for (final (i, old) in _settings.filters.indexed)
          i == index ? filter : old,
      ],
    ),
  );

  bool _add(Offset at) {
    if (_count >= EqualizerSettings.maxFilters) {
      widget.onFull?.call();
      return false;
    }
    final filter = EqualizerFilter(
      frequency: roundedFrequency(
        SoundAxis.frequencyAt(_place(at.dx).clamp(0.0, 1.0)),
      ),
      gain: _roundedGain(_gain(at.dy)),
    );
    _change(_settings.copyWith(filters: [..._settings.filters, filter]));
    _select(_count - 1);
    HapticFeedback.selectionClick();
    return true;
  }

  static double _roundedGain(double gain) =>
      (gain * 10).round().clamp(-240, 240) / 10;

  void _select(int index) {
    if (index == _selected) return;
    _selected = index;
    widget.onSelected(index);
  }

  void _reset(int index) {
    if (_parametric) {
      _setFilter(index, _settings.filters[index].copyWith(gain: 0));
    } else {
      _over = 0;
      _setBand(index, 0);
    }
    HapticFeedback.selectionClick();
    _aim(from: _placeOf(index));
  }

  void _remove(int index) {
    final at = _placeOf(index);
    _letGo();
    _active = -1;
    _change(
      _settings.copyWith(filters: [..._settings.filters]..removeAt(index)),
    );
    _selected = index;
    _select(math.max(0, math.min(index, _count - 1)));
    _aim(from: at);
  }

  // The finger, the mouse and the keys

  void _take(int index, {bool byWidth = false}) {
    if (_active != index) _turn.target += .35;
    _active = index;
    _release++;
    _grip.target = byWidth ? 0 : 1;
    _bubble.target = 1;
    widget.held.value = _hzOf(index);
    _run();
  }

  void _letGo() {
    _grip.target = 0;
    _bubble.target = 0;
    _hovering = false;
    // The page may be building, so the words below wait for its next frame.
    if (widget.held.value != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _bubble.target == 0) widget.held.value = null;
      });
      WidgetsBinding.instance.ensureVisualUpdate();
    }
    _run();
  }

  /// Lets go of what a tap or a key took, unless something else follows.
  void _letGoSoon(Duration wait) {
    final release = ++_release;
    Future<void>.delayed(wait, () {
      if (mounted && release == _release && _hold == null) _letGo();
    });
  }

  void _down(PointerDownEvent event) {
    if (event.kind == PointerDeviceKind.mouse &&
        event.buttons != kPrimaryButton) {
      return;
    }
    final at = event.localPosition;
    _fingers[event.pointer] = at;
    _keys = false;
    if (!widget.blocked &&
        _parametric &&
        _fingers.length == 2 &&
        _selected < _count &&
        _settings.filters[_selected].type == EqualizerFilterType.peak) {
      final [a, b] = _fingers.values.toList();
      _pinch = (
        distance: math.max(20, (a - b).distance),
        q: _settings.filters[_selected].q,
      );
      _waiting = null;
      return;
    }
    if (_fingers.length > 1) return;
    if (event.kind != PointerDeviceKind.mouse &&
        (widget.blocked || !_reaches(at))) {
      _waiting = event;
      return;
    }
    _grab(event);
  }

  /// Whether a finger at [at] is on something to pull. Elsewhere it may be
  /// about to scroll the page.
  bool _reaches(Offset at) {
    if (_parametric) return _wingAt(at) != 0 || _filterAt(at) >= 0;
    final band = _y(_gainOf(_nearestBand(at.dx))), zero = _y(0);
    return at.dy > math.min(band, zero) - 40 &&
        at.dy < math.max(band, zero) + 56;
  }

  /// The [_waiting] finger went across: it draws from where it came down.
  void _taken(int pointer) {
    final down = _waiting;
    if (down?.pointer != pointer) return;
    _waiting = null;
    if (widget.blocked) return;
    _grab(down!);
    _follow(_fingers[pointer]!);
  }

  /// The [_waiting] finger scrolls the page.
  void _leave(int pointer) {
    if (_waiting?.pointer != pointer) return;
    _waiting = null;
    _fingers.remove(pointer);
  }

  void _grab(PointerDownEvent event) {
    if (widget.blocked) return widget.onBlocked?.call();
    final at = event.localPosition;
    final _Hold hold;
    if (_parametric) {
      if (_wingAt(at) case final side when side != 0) {
        _hold = _Hold(_selected, at, side: side)..moved = true;
        return _take(_selected, byWidth: true);
      }
      final index = _filterAt(at);
      if (index < 0) {
        _hold = _Hold(-1, at);
        return;
      }
      _select(index);
      hold = _Hold(index, at, grab: _pointOf(index) - at);
    } else {
      final index = _nearestBand(at.dx);
      hold = _Hold(index, at, grab: Offset(0, _y(_gainOf(index)) - at.dy));
    }
    _hold = hold;
    _take(hold.index);
    final again =
        _tapped == hold.index &&
        event.timeStamp - _tapAt < const Duration(milliseconds: 340);
    _tapAt = event.timeStamp;
    _tapped = hold.index;
    if (again) {
      hold.done = true;
      _tapped = -1;
      _reset(hold.index);
    }
  }

  int _wingAt(Offset at) {
    if (_selected >= _count) return 0;
    final filter = _settings.filters[_selected];
    if (filter.type != EqualizerFilterType.peak) return 0;
    final (left, right) = _wings(filter);
    final point = _pointOf(_selected);
    for (final (x, side) in [(left, -1), (right, 1)]) {
      final away = (Offset(x, point.dy) - at).distance;
      if (away < 24 && away < (point - at).distance) return side;
    }
    return 0;
  }

  void _move(PointerMoveEvent event) {
    if (!_fingers.containsKey(event.pointer)) return;
    final at = event.localPosition;
    _fingers[event.pointer] = at;
    if (_pinch case final pinch? when _fingers.length == 2) {
      final [a, b] = _fingers.values.toList();
      final apart = math.max(20, (a - b).distance);
      _hold = null;
      _setWidth(_selected, pinch.q * pinch.distance / apart);
      return;
    }
    _follow(at);
  }

  /// Moves what is held to a finger [at].
  void _follow(Offset at) {
    final hold = _hold;
    if (hold == null || hold.done) return;
    if (hold.side != 0) {
      final filter = _settings.filters[hold.index];
      final from = _x(SoundAxis.placeOf(filter.frequency));
      final away = math.max(0.0, (at.dx - from) * hold.side - _wingGap);
      final octaves = _place(_x(0) + away) * SoundAxis.octaves * 2;
      return _setWidth(hold.index, qOfOctaves(octaves.clamp(.07, 9.0)));
    }
    final moved = at - hold.from;
    if (!hold.moved) {
      if (moved.distance < 5) return;
      hold.moved = true;
      hold.free = moved.dx.abs() > moved.dy.abs() * 1.3;
      if (hold.index < 0) {
        if (!_add(at)) {
          hold.done = true;
          return;
        }
        hold.index = _count - 1;
        _take(hold.index);
      }
    }
    if (_parametric) {
      final filter = _settings.filters[hold.index];
      final point = at + hold.grab;
      final pulled = _roundedGain(_gain(point.dy));
      final gain = pulled.abs() < .35 ? 0.0 : pulled;
      if (gain == 0 && filter.gain != 0) HapticFeedback.selectionClick();
      _turn.target += (gain - filter.gain) * .07;
      _setFilter(
        hold.index,
        filter.copyWith(
          gain: gain,
          frequency: roundedFrequency(
            SoundAxis.frequencyAt(_place(point.dx).clamp(0.0, 1.0)),
          ),
        ),
      );
    } else {
      _pull(hold, at);
    }
    _take(hold.index);
    _aim();
  }

  void _pull(_Hold hold, Offset at) {
    final step = (_x(_placeOf(1)) - _x(_placeOf(0))).abs();
    if (!hold.free &&
        (at.dx - _x(_placeOf(hold.index))).abs() > math.max(46, step * .95)) {
      hold.free = true;
    }
    final to = hold.free ? _nearestBand(at.dx) : hold.index;
    final gain = _gain(at.dy + hold.grab.dy);
    if (to != hold.index) {
      // A quick finger may skip bands, which take the line between.
      final from = hold.index;
      final by = (to - from).sign;
      final start = _settings.gains[from];
      for (var i = from + by; i != to; i += by) {
        _setBand(i, start + (gain - start) * (i - from) / (to - from));
      }
      hold.index = to;
      HapticFeedback.selectionClick();
    }
    _setBand(to, gain);
  }

  void _setWidth(int index, double q) {
    _setFilter(
      index,
      _settings.filters[index].copyWith(
        q: roundedQ(q).clamp(EqualizerFilter.minQ, EqualizerFilter.maxQ),
      ),
    );
    _take(index, byWidth: true);
    _aim();
  }

  void _up(PointerEvent event) {
    if (_fingers.remove(event.pointer) == null) return;
    if (_waiting case final down? when down.pointer == event.pointer) {
      _waiting = null;
      // It never moved, so it was a tap.
      if (event is! PointerUpEvent) return;
      _grab(down);
    }
    if (_pinch != null) {
      if (_fingers.isEmpty) {
        _pinch = null;
        _hold = null;
        _letGo();
      }
      return;
    }
    if (_fingers.isNotEmpty) return;
    final hold = _hold;
    if (hold == null) return;
    _hold = null;
    if (hold.index < 0) {
      if (event is PointerUpEvent && !hold.done && _add(hold.from)) {
        _take(_count - 1);
        _aim(from: _placeOf(_active));
        _letGoSoon(const Duration(milliseconds: 900));
      }
      return;
    }
    final from = hold.index < _count ? _placeOf(hold.index) : .5;
    _over = 0;
    if (event.kind != PointerDeviceKind.mouse) _letGo();
    if (!hold.done) _aim(from: from);
  }

  void _hover(PointerHoverEvent event) {
    if (event.kind != PointerDeviceKind.mouse || _hold != null) return;
    if (widget.blocked || _count == 0) return _point(SystemMouseCursors.basic);
    final at = event.localPosition;
    if (!_parametric) {
      _point(SystemMouseCursors.resizeUpDown);
      final band = _nearestBand(at.dx);
      _hovering = true;
      if (band != _active || _bubble.target == 0) _take(band);
      return;
    }
    if (_wingAt(at) != 0) return _point(SystemMouseCursors.resizeLeftRight);
    final index = _filterAt(at, reach: 40);
    _point(index < 0 ? SystemMouseCursors.precise : SystemMouseCursors.grab);
    if (index != _selected) {
      if (_hovering) _letGo();
      return;
    }
    _hovering = true;
    if (index != _active || _bubble.target == 0) _take(index);
  }

  void _point(MouseCursor cursor) {
    if (_cursor != cursor) setState(() => _cursor = cursor);
  }

  /// The wheel changes what the pointer is on, and scrolls the page
  /// everywhere else.
  void _signal(PointerSignalEvent event) {
    if (event is! PointerScrollEvent ||
        event.scrollDelta.dy == 0 ||
        widget.blocked ||
        !_hovering ||
        !_hasActive ||
        (_pointOf(_active) - event.localPosition).distance > 34) {
      return;
    }
    GestureBinding.instance.pointerSignalResolver.register(event, (_) {
      final up = event.scrollDelta.dy < 0;
      if (_parametric) {
        final q = _settings.filters[_active].q;
        _setWidth(_active, up ? math.max(q * 1.12, q + .01) : q / 1.12);
      } else {
        _setBand(_active, _gainOf(_active) + (up ? .5 : -.5));
        _over = 0;
        _aim();
      }
    });
  }

  KeyEventResult _key(FocusNode _, KeyEvent event) {
    if (event is KeyUpEvent || widget.blocked || _count == 0) {
      return KeyEventResult.ignored;
    }
    if (!_hasActive) _active = _parametric ? _selected.clamp(0, _count - 1) : 0;
    final shift = HardwareKeyboard.instance.isShiftPressed;
    switch (event.logicalKey) {
      case LogicalKeyboardKey.arrowLeft || LogicalKeyboardKey.arrowRight:
        final by = event.logicalKey == LogicalKeyboardKey.arrowRight ? 1 : -1;
        if (_parametric && shift) {
          final filter = _settings.filters[_active];
          _setFilter(
            _active,
            filter.copyWith(
              frequency:
                  roundedFrequency(
                    filter.frequency * math.pow(2, by / 12),
                  ).clamp(
                    EqualizerFilter.minFrequency,
                    EqualizerFilter.maxFrequency,
                  ),
            ),
          );
          _aim();
        } else {
          _active = (_active + by).clamp(0, _count - 1);
        }
      case LogicalKeyboardKey.arrowUp:
        _nudge(_active, .5);
      case LogicalKeyboardKey.arrowDown:
        _nudge(_active, -.5);
      case LogicalKeyboardKey.home:
        _active = 0;
      case LogicalKeyboardKey.end:
        _active = _count - 1;
      case LogicalKeyboardKey.digit0 || LogicalKeyboardKey.numpad0:
        _reset(_active);
      case LogicalKeyboardKey.delete || LogicalKeyboardKey.backspace:
        if (_parametric) {
          _remove(_active);
          return KeyEventResult.handled;
        }
        _reset(_active);
      case LogicalKeyboardKey.escape when _bubble.target == 1:
        _letGo();
        return KeyEventResult.handled;
      default:
        return KeyEventResult.ignored;
    }
    if (_parametric) _select(_active);
    _keys = true;
    _take(_active);
    _letGoSoon(const Duration(milliseconds: 2200));
    return KeyEventResult.handled;
  }

  void _nudge(int index, double by) {
    if (_parametric) {
      final filter = _settings.filters[index];
      _setFilter(index, filter.copyWith(gain: _roundedGain(filter.gain + by)));
    } else {
      _setBand(index, _settings.gains[index] + by);
      _over = 0;
    }
    _aim();
  }

  // The picture

  void _clearWords() {
    for (final painter in _words.values) {
      painter.dispose();
    }
    _words.clear();
  }

  TextPainter _word(String text, TextStyle style) {
    final key = (text, style);
    // Keep the two labels in use until they have both been painted.
    if (_words.remove(key) case final known?) return _words[key] = known;
    if (_words.length >= 40) _words.remove(_words.keys.first)?.dispose();
    return _words[key] = TextPainter(
      text: TextSpan(text: text, style: style),
      textDirection: TextDirection.ltr,
      textScaler: MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 1.3),
      maxLines: 1,
    )..layout();
  }

  /// One slider for every band or filter, for a screen reader.
  List<Widget> _spoken(BuildContext context) {
    final width = (_size.width - 2 * widget.edge) / math.max(1, _count);
    final l10n = _parametric ? context.l10n : null;
    if (_sliders.length != _count) _sliders.length = _count;
    return List.generate(_count, (i) {
      final hz = _hzOf(i);
      final gain = _gainOf(i);
      final inputs = (
        _size.width,
        width,
        widget.edge,
        widget.blocked,
        hz,
        gain,
        l10n,
      );
      final cached = _sliders[i];
      if (cached != null && cached.inputs == inputs) return cached.child;
      final child = Positioned(
        left: (_x(_placeOf(i)) - width / 2).clamp(0.0, _size.width - width),
        width: width,
        top: 0,
        bottom: 0,
        child: Semantics(
          slider: true,
          enabled: !widget.blocked,
          label: l10n == null
              ? soundFrequencyLabel(hz)
              : '${l10n.equalizerFilterNumber(i + 1)}, ${soundFrequencyLabel(hz)}',
          value: soundGainLabel(gain),
          increasedValue: soundGainLabel(gain + .5),
          decreasedValue: soundGainLabel(gain - .5),
          onIncrease: widget.blocked ? null : () => _nudge(i, .5),
          onDecrease: widget.blocked ? null : () => _nudge(i, -.5),
        ),
      );
      _sliders[i] = (inputs: inputs, child: child);
      return child;
    }, growable: false);
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      _size = constraints.biggest;
      return Focus(
        onKeyEvent: _key,
        onFocusChange: (focused) {
          setState(() => _keys = focused);
          if (!focused && _hold == null && _bubble.target == 1) _letGo();
        },
        child: MouseRegion(
          cursor: _cursor,
          onExit: (_) {
            if (_hold == null && _hovering) _letGo();
          },
          child: Builder(
            builder: (context) => RawGestureDetector(
              behavior: HitTestBehavior.opaque,
              gestures: {
                // The page must not scroll while a band is pulled.
                _ShapeTouch: GestureRecognizerFactoryWithHandlers<_ShapeTouch>(
                  () => _ShapeTouch(
                    waits: (pointer) => _waiting?.pointer == pointer,
                    taken: _taken,
                    left: _leave,
                  ),
                  (_) {},
                ),
              },
              child: Listener(
                behavior: HitTestBehavior.opaque,
                onPointerDown: (event) {
                  Focus.of(context).requestFocus();
                  _down(event);
                },
                onPointerMove: _move,
                onPointerUp: _up,
                onPointerCancel: _up,
                onPointerHover: _hover,
                onPointerSignal: _signal,
                child: Stack(
                  children: [
                    Positioned.fill(
                      child: RepaintBoundary(
                        child: CustomPaint(
                          painter: _ShapePainter(
                            this,
                            repaint: _frame,
                            colors: SoundShapeColors.of(context),
                            style: Theme.of(context).textTheme.titleLarge!,
                            focus:
                                _keys &&
                                Focus.of(context).hasFocus &&
                                FocusManager.instance.highlightMode ==
                                    FocusHighlightMode.traditional,
                          ),
                        ),
                      ),
                    ),
                    ..._spoken(context),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
    },
  );
}

/// The colours of a sound and of the parts that lie on it.
@immutable
class SoundShapeColors {
  const SoundShapeColors({
    required this.page,
    required this.shape,
    required this.taken,
    required this.added,
    required this.mark,
    required this.resting,
    required this.restingTaken,
    required this.restingMark,
    required this.grip,
    required this.onGrip,
    required this.ink,
    required this.onInk,
  });

  factory SoundShapeColors.of(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final dark = theme.brightness == Brightness.dark;
    final page = theme.scaffoldBackgroundColor;
    final shape = dark
        ? colors.primary
        : Color.lerp(colors.primary, Colors.white, .22)!;
    // In a theme of grays the container is as light or dark as the shape.
    final apart = _contrast(colors.primaryContainer, shape) >= 2;
    return SoundShapeColors(
      page: page,
      shape: shape,
      taken: apart ? colors.primaryContainer : Color.lerp(page, shape, .4)!,
      added: dark
          ? Color.lerp(colors.primary, Colors.white, .42)!
          : colors.primary,
      mark: dark ? colors.onPrimary : colors.primaryContainer,
      resting: colors.surfaceContainerHighest,
      restingTaken: colors.surfaceContainer,
      restingMark: colors.outline,
      grip: dark ? colors.tertiaryFixed : colors.tertiary,
      onGrip: dark ? colors.onTertiaryFixed : colors.onTertiary,
      ink: colors.inverseSurface,
      onInk: colors.onInverseSurface,
    );
  }

  static double _contrast(Color a, Color b) {
    final (x, y) = (a.computeLuminance() + .05, b.computeLuminance() + .05);
    return math.max(x, y) / math.min(x, y);
  }

  final Color page;

  /// The sound, what was taken away from it and what was added to it.
  final Color shape, taken, added;

  /// The dots and the line at 0 dB.
  final Color mark;

  /// The same while the equalizer rests.
  final Color resting, restingTaken, restingMark;
  final Color grip, onGrip;
  final Color ink, onInk;

  @override
  bool operator ==(Object other) =>
      other is SoundShapeColors &&
      page == other.page &&
      shape == other.shape &&
      taken == other.taken &&
      added == other.added &&
      mark == other.mark &&
      resting == other.resting &&
      restingTaken == other.restingTaken &&
      restingMark == other.restingMark &&
      grip == other.grip &&
      onGrip == other.onGrip &&
      ink == other.ink &&
      onInk == other.onInk;

  @override
  int get hashCode => Object.hash(
    page,
    shape,
    taken,
    added,
    mark,
    resting,
    restingTaken,
    restingMark,
    grip,
    onGrip,
    ink,
    onInk,
  );
}

class _ShapePainter extends CustomPainter {
  _ShapePainter(
    this.state, {
    required super.repaint,
    required this.colors,
    required this.style,
    required this.focus,
  });

  final _SoundShapeState state;
  final SoundShapeColors colors;
  final TextStyle style;
  final bool focus;

  /// The area under [line], through the middles of its points.
  Path _area(SoundLine line, Size size) {
    if (!line.isResting) return _trace(line, size);
    return state._areas[line] ??= _trace(line, size);
  }

  Path _trace(SoundLine line, Size size) {
    const last = SoundAxis.points - 1;
    final corner = state.widget.rounded ? 30.0 : 0.0;
    final first = state._y(line.value[0]);
    final end = state._y(line.value[last]);
    final path = Path()
      ..moveTo(corner, size.height)
      ..quadraticBezierTo(0, size.height, 0, size.height - corner)
      ..lineTo(0, first + corner)
      ..quadraticBezierTo(0, first, corner, first)
      ..lineTo(math.max(corner, state._x(0)), first);
    var x = state._x(0), y = first;
    for (var i = 1; i <= last; i++) {
      final nextX = state._x(i / last), nextY = state._y(line.value[i]);
      path.quadraticBezierTo(x, y, (x + nextX) / 2, (y + nextY) / 2);
      x = nextX;
      y = nextY;
    }
    return path
      ..lineTo(x, y)
      ..lineTo(math.max(x, size.width - corner), end)
      ..quadraticBezierTo(size.width, end, size.width, end + corner)
      ..lineTo(size.width, size.height - corner)
      ..quadraticBezierTo(
        size.width,
        size.height,
        size.width - corner,
        size.height,
      )
      ..close();
  }

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final geometry = (
      size,
      state.widget.edge,
      state._range.value,
      state.widget.rounded,
    );
    if (state._geometry != geometry) {
      state._geometry = geometry;
      state._areas.clear();
      state._single = null;
      state._marks = null;
    }
    final awake = state._awake.value.clamp(0.0, 1.0);
    final shape = Color.lerp(colors.resting, colors.shape, awake)!;
    final behind = state._behind.value.clamp(0.0, 1.0);
    final taken = Color.lerp(
      colors.page,
      Color.lerp(colors.restingTaken, colors.taken, awake),
      behind,
    )!;
    final added = Color.lerp(
      shape,
      Color.lerp(colors.resting, colors.added, awake),
      behind,
    )!;
    final mark = Color.lerp(colors.restingMark, colors.mark, awake)!;
    final fill = Paint()..isAntiAlias = true;

    final now = _area(state._curve, size);
    final own = _area(state._own, size);
    canvas.drawPath(own, fill..color = taken);
    canvas.drawPath(now, fill..color = shape);
    canvas.save();
    canvas.clipPath(now);
    if (state._own.value.any((gain) => gain.abs() > .05)) {
      canvas.drawPaint(Paint()..color = added);
      canvas.drawPath(own, fill..color = shape);
    }
    final zero = state._y(0);
    canvas.drawRawPoints(
      ui.PointMode.points,
      state._marks ??= Float32List.fromList([
        for (var x = state._x(0); x <= state._x(1); x += 9) ...[x, zero],
      ]),
      Paint()
        ..color = mark
        ..strokeWidth = 2
        ..strokeCap = StrokeCap.round,
    );
    canvas.restore();

    final dots = state._dots.value.clamp(0.0, 1.2);
    if (state._parametric) {
      _filters(canvas, dots);
    } else {
      _bands(canvas, size, mark, dots * (state.widget.blocked ? .35 : 1));
    }
    _grip(canvas, size, dots);
    if (focus && !state._hasActive) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          (Offset.zero & size).deflate(3),
          const Radius.circular(28),
        ),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 3
          ..color = colors.ink,
      );
    }
  }

  void _bands(Canvas canvas, Size size, Color mark, double shown) {
    final count = state._count;
    final radius = count <= 10
        ? 5.5
        : count == 15
        ? 4.5
        : size.width < 480
        ? 2.6
        : 3.6;
    final paint = Paint()..color = mark;
    for (var i = 0; i < count; i++) {
      final held = i == state._active
          ? 1 - state._grip.value.clamp(0.0, 1.0)
          : 1.0;
      final r = radius * shown * held;
      if (r < .3) continue;
      final at = state._placeOf(i);
      canvas.drawCircle(
        Offset(state._x(at), state._y(state._curve.at(at)) + 17),
        r,
        paint,
      );
    }
  }

  void _filters(Canvas canvas, double shown) {
    final filters = state._settings.filters;
    if (state._selected < filters.length) {
      final filter = filters[state._selected];
      if (filter.enabled &&
          !state.widget.flat &&
          state._awake.target == 1 &&
          filter.gain != 0) {
        _alone(canvas, shown);
      }
      if (filter.type == EqualizerFilterType.peak) {
        _handles(canvas, filter, shown);
      }
    }
    for (final (i, filter) in filters.indexed) {
      if (i == state._selected) continue;
      final radius = 13 * shown;
      if (radius < 1) continue;
      final at = state._pointOf(i);
      final ink = filter.enabled ? 1.0 : .5;
      canvas.drawCircle(at, radius + 2.5, Paint()..color = colors.page);
      canvas.drawCircle(
        at,
        radius,
        Paint()..color = Color.lerp(colors.page, colors.ink, ink)!,
      );
      _number(canvas, i, at, colors.onInk);
    }
  }

  /// The part of the sound that the selected filter makes by itself.
  Path _filterPath() {
    final gains = state._sample(state._selected);
    final saved = state._single;
    if (saved != null && identical(saved.$1, gains)) return saved.$2;
    final path = Path();
    var drawing = false;
    for (var i = 0; i < gains.length; i++) {
      final gain = gains[i].clamp(-26.0, 26.0);
      if (gain.abs() < .12) {
        drawing = false;
        continue;
      }
      final x = state._x(i / (gains.length - 1)), y = state._y(gain);
      drawing ? path.lineTo(x, y) : path.moveTo(x, y);
      drawing = true;
    }
    state._single = (gains, path);
    return path;
  }

  void _alone(Canvas canvas, double shown) {
    canvas.drawPath(
      _filterPath(),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.5
        ..strokeJoin = StrokeJoin.round
        ..strokeCap = StrokeCap.round
        ..color = colors.grip.withValues(alpha: .85 * shown.clamp(0.0, 1.0)),
    );
  }

  /// The line through a peak with a handle for its width at each end.
  void _handles(Canvas canvas, EqualizerFilter filter, double shown) {
    final holding = state._hold?.side != null && state._hold!.side != 0;
    final wide = holding || state._pinch != null;
    final alpha = (shown * (wide ? 1 : 1 - state._grip.value.clamp(0.0, 1.0)))
        .clamp(0.0, 1.0);
    if (alpha == 0) return;
    final (left, right) = state._wings(filter);
    final y = state._y(filter.gain);
    final color = colors.grip.withValues(alpha: alpha);
    canvas.drawLine(
      Offset(left, y),
      Offset(right, y),
      Paint()
        ..strokeWidth = 3
        ..color = color,
    );
    final radius = wide ? 9.0 : 7.5;
    for (final x in [left, right]) {
      canvas.drawCircle(
        Offset(x, y),
        radius + 2,
        Paint()..color = colors.page.withValues(alpha: alpha),
      );
      canvas.drawCircle(Offset(x, y), radius, Paint()..color = color);
    }
  }

  void _number(Canvas canvas, int index, Offset at, Color color) {
    final word = state._word(
      '${index + 1}',
      style.copyWith(
        fontSize: 13,
        height: 1,
        fontWeight: FontWeight.w700,
        color: color,
      ),
    );
    word.paint(canvas, at - Offset(word.width / 2, word.height / 2));
  }

  /// What is held, in the outline of the song's cover, and its value above.
  void _grip(Canvas canvas, Size size, double shown) {
    final parametric = state._parametric;
    final index = parametric ? state._selected : state._active;
    if (index < 0 || index >= state._count) return;
    final grown = state._grip.value.clamp(0.0, 1.3);
    final scale = parametric ? math.max(.62, grown) * shown : grown;
    final at = state._pointOf(index);
    final radius = 25 * scale;
    if (radius > .5) {
      final outline = state._outline.path;
      final turn = state._turn.value;
      final muted = parametric && !state._settings.filters[index].enabled;
      canvas
        ..save()
        ..translate(at.dx, at.dy)
        ..rotate(turn)
        ..scale(radius + 4.5)
        ..drawPath(outline, Paint()..color = colors.page)
        ..scale(radius / (radius + 4.5))
        ..drawPath(
          outline,
          Paint()
            ..color = muted
                ? Color.lerp(colors.page, colors.grip, .55)!
                : colors.grip,
        )
        ..restore();
      if (parametric) _number(canvas, index, at, colors.onGrip);
    }
    if (state._bubble.value > .02 && index == state._active) {
      _value(canvas, size, index, at);
    }
  }

  /// The value of what is held, always clear of the finger.
  void _value(Canvas canvas, Size size, int index, Offset at) {
    final shown = state._bubble.value.clamp(0.0, 1.15);
    final byWidth =
        state._pinch != null || (state._hold != null && state._hold!.side != 0);
    final ink = Color.lerp(
      colors.ink,
      colors.ink.withValues(alpha: 0),
      1 - (shown * 1.4).clamp(0.0, 1.0),
    )!;
    final alpha = ink.a;
    final value = state._word(
      byWidth
          ? 'Q ${state._settings.filters[index].q.toStringAsFixed(2)}'
          : soundGainLabel(state._gainOf(index)),
      style.copyWith(
        fontSize: 20,
        height: 1.15,
        fontWeight: FontWeight.w700,
        fontFeatures: const [FontFeature.tabularFigures()],
        color: colors.onInk,
      ),
    );
    final place = state._word(
      soundFrequencyLabel(state._hzOf(index)),
      style.copyWith(
        fontSize: 13.5,
        height: 1.2,
        fontWeight: FontWeight.w500,
        color: Color.lerp(colors.ink, colors.onInk, .76),
      ),
    );
    final width = math.max(math.max(value.width, place.width), 66.0) + 30;
    final height = value.height + place.height + 18;
    var x = at.dx, y = at.dy - 45 - height / 2;
    // Without room above, it steps aside.
    final lack = math.max(0.0, height / 2 + 7 - y);
    if (lack > 0) {
      y += lack;
      x +=
          (at.dx > size.width / 2 ? -1 : 1) *
          math.min(1, lack / 34) *
          (width / 2 + 38);
    }
    x = x.clamp(
      width / 2 + 8,
      math.max(width / 2 + 8, size.width - width / 2 - 8),
    );
    canvas
      ..save()
      ..translate(x, y + (1 - shown) * 26)
      ..scale(shown);
    final box = Rect.fromCenter(
      center: Offset.zero,
      width: width,
      height: height,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(box, const Radius.circular(20)),
      Paint()..color = ink,
    );
    if (alpha > .5) {
      value.paint(canvas, Offset(-value.width / 2, box.top + 9));
      place.paint(canvas, Offset(-place.width / 2, box.top + 9 + value.height));
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_ShapePainter old) =>
      colors != old.colors || style != old.style || focus != old.focus;
}

/// A sound as a small still picture.
class SoundPicture extends StatelessWidget {
  const SoundPicture({
    super.key,
    required this.curve,
    required this.color,
    this.level = .66,
    this.reach = .36,
  });

  /// The gains on the [SoundAxis].
  final Float64List curve;
  final Color color;

  /// Where 0 dB lies in the height, and how far a loud band reaches from it.
  final double level, reach;

  @override
  Widget build(BuildContext context) => CustomPaint(
    painter: _PicturePainter(curve, color, level, reach),
    size: Size.infinite,
  );
}

class _PicturePainter extends CustomPainter {
  const _PicturePainter(this.curve, this.color, this.level, this.reach);

  final Float64List curve;
  final Color color;
  final double level, reach;

  @override
  void paint(Canvas canvas, Size size) {
    const steps = 24;
    double y(int step) {
      final gain = curve[step * (curve.length - 1) ~/ steps];
      final exp = math.exp(2 * gain / 9);
      final tanh = (exp - 1) / (exp + 1);
      return size.height * (level - reach * tanh);
    }

    var previous = y(0);
    final path = Path()
      ..moveTo(0, size.height)
      ..lineTo(0, previous);
    for (var i = 1; i <= steps; i++) {
      final x = i / steps * size.width, before = (i - 1) / steps * size.width;
      final next = y(i);
      path.quadraticBezierTo(
        before,
        previous,
        (before + x) / 2,
        (previous + next) / 2,
      );
      previous = next;
    }
    path
      ..lineTo(size.width, previous)
      ..lineTo(size.width, size.height)
      ..close();
    canvas.drawPath(path, Paint()..color = color);
  }

  @override
  bool shouldRepaint(_PicturePainter old) =>
      !identical(curve, old.curve) ||
      color != old.color ||
      level != old.level ||
      reach != old.reach;
}
