import 'dart:math' as math;
import 'dart:ui' show lerpDouble;

import 'package:mornye/screens/onboarding/onboarding_motion.dart';
import 'package:mornye/services/listening_chart.dart';

/// Where a bar stands: its middle, its width, how far it is off the ground,
/// its height, and how far it is faded in.
typedef BarPlace = ({
  double x,
  double width,
  double lift,
  double height,
  double shown,
});

BarPlace _between(BarPlace a, BarPlace b, double t) => (
  x: lerpDouble(a.x, b.x, t)!,
  width: math.max(0, lerpDouble(a.width, b.width, t)!),
  lift: lerpDouble(a.lift, b.lift, t)!,
  height: math.max(0, lerpDouble(a.height, b.height, t)!),
  shown: lerpDouble(a.shown, b.shown, t.clamp(0, 1))!,
);

/// One day on its way from one window's place to the next one's.
class DayBar {
  DayBar(this.day, this.from, this.to, [this.delay = 0]);

  final int day;
  final BarPlace from;
  final BarPlace to;
  final double delay;

  BarPlace at(double seconds) {
    if (seconds >= BarStage._settled) return to;
    if (seconds <= delay) return from;
    return _between(
      from,
      to,
      springAt(seconds - delay, stiffness: 95, damping: .86),
    );
  }
}

/// The bars of a [ListeningChart] and how they regroup when another one
/// takes its place. A day keeps its bar: it moves over when the window does,
/// thins out in a longer one, and drops onto its month in a year. Only days
/// on the screen move; the rest of a month grows from the ground under them.
class BarStage {
  BarStage({required this.width, required this.edge, required this.plot});

  /// The whole width, with [edge] free on both sides of the bars.
  double width;
  double edge;

  /// The height of the longest bar.
  double plot;

  static const monthsSettle = .95;

  ListeningChart? _chart;
  double _seconds = _settled;
  Map<int, DayBar> _bars = {};
  List<double> _groundFrom = List.filled(12, 0);
  List<double> _groundTo = List.filled(12, 0);
  bool _cameFromYear = false;
  bool _reread = false;

  /// The last day of each month that has days landing on it.
  Map<int, int> _tops = const {};

  /// Long after every spring has come to rest.
  static const _settled = 99.0;

  ListeningChart? get chart => _chart;

  bool get byMonth => _chart?.window.byMonth ?? false;

  /// Seconds since the bars started to regroup.
  double get seconds => _seconds;

  /// Seconds since the window shown came in. One that was only read again
  /// keeps its labels.
  double get secondsInWindow => _reread ? _settled : _seconds;

  bool get isResting => _seconds > 1.8;

  Iterable<DayBar> get days => _bars.values;

  bool landsOn(int month) => _bars.isNotEmpty && _tops.containsKey(month);

  bool isTop(int day) => _tops.containsValue(day);

  double slotOf(ListeningWindow window) => (width - edge * 2) / window.bars;

  double middleOf(int bar) => edge + (bar + .5) * slotOf(_chart!.window);

  double heightOf(int bar) => _height(_chart!, _chart!.bars[bar]);

  double barWidthOf(ListeningWindow window) {
    final slot = slotOf(window);
    return switch (window.span) {
      ListeningSpan.week => math.min(slot * .73, 72),
      ListeningSpan.year => math.min(slot * .7, 48),
      _ => math.min(slot - 3.4, 26),
    };
  }

  double _height(ListeningChart chart, int milliseconds) =>
      chart.longestBar == 0 ? 0 : milliseconds / chart.longestBar * plot;

  void advance(double seconds) {
    if (isResting) return;
    _seconds += seconds;
    if (isResting) {
      finish();
      return;
    }
    // Once they have landed, a month's days are one bar.
    if (byMonth && _seconds >= monthsSettle && _bars.isNotEmpty) {
      _bars = {};
      _groundTo = _months(_chart!);
      _groundFrom = _groundTo;
    }
  }

  /// Puts everything where it is going.
  void finish() {
    _seconds = _settled;
    _tops = const {};
    if (!byMonth) {
      // A selected bar can still move its cover long after the window
      // settles. Leave only the days of this window to paint.
      _cameFromYear = false;
      _bars.removeWhere((_, day) => day.to.shown == 0);
      return;
    }
    _bars = {};
    _groundTo = _months(_chart!);
    _groundFrom = _groundTo;
  }

  List<double> _months(ListeningChart chart) => [
    for (final milliseconds in chart.bars) _height(chart, milliseconds),
  ];

  /// How far the ground of [month] is up: all of the month but the days that
  /// have a bar of their own right now.
  double groundOf(int month) {
    final from = _groundFrom[month];
    final to = _groundTo[month];
    if (from == to || _seconds == _settled) return to;
    final t = byMonth
        ? springAt(
            _seconds - .1 - (11 - month) * .028,
            stiffness: 120,
            damping: .82,
          )
        : springAt(_seconds, stiffness: 190, damping: .98);
    return math.max(0, from + (to - from) * t);
  }

  /// How visible the months are while their days leave them.
  double get groundShown => byMonth
      ? 1
      : _cameFromYear
      ? (1.3 - 1.3 * springAt(_seconds, stiffness: 190, damping: .98)).clamp(
          0,
          1,
        )
      : 0;

  /// 0 to 1 as stacked days melt into one bar.
  double get melted => byMonth ? smooth((_seconds - .3) / .25) : 0;

  /// The month of a year's chart that [day] is stacked on, or null.
  static int? _monthOf(ListeningChart year, int day) {
    final month = year.window.barOf(calendarDate(day));
    return month < 0 || month > 11 ? null : month;
  }

  /// The days of [window] with music stacked on their months of [year], and
  /// the ground that leaves under them.
  ({Map<int, BarPlace> places, List<double> ground}) _stack(
    ListeningChart year,
    ListeningWindow window,
  ) {
    final ground = _months(year);
    final stacked = <int, List<(int, double)>>{};
    for (
      var day = calendarDay(window.start);
      day < calendarDay(window.end);
      day++
    ) {
      final month = _monthOf(year, day);
      final height = _height(year, year.days[day] ?? 0);
      if (month == null || height == 0) continue;
      ground[month] = math.max(0, ground[month] - height);
      (stacked[month] ??= []).add((day, height));
    }
    final slot = slotOf(year.window);
    final width = barWidthOf(year.window);
    final places = <int, BarPlace>{};
    for (final MapEntry(key: month, value: days) in stacked.entries) {
      var lift = ground[month];
      for (final (day, height) in days) {
        places[day] = (
          x: edge + (month + .5) * slot,
          width: width,
          lift: lift,
          height: height,
          shown: 1,
        );
        lift += height;
      }
    }
    return (places: places, ground: ground);
  }

  /// [day] in a window of days. Days outside of it stand off the screen, on
  /// the side they would come from.
  BarPlace _inDays(ListeningChart chart, int day, int milliseconds) {
    final window = chart.window;
    final bar = day - calendarDay(window.start);
    final inside = bar >= 0 && bar < window.bars;
    var x = edge + (bar + .5) * slotOf(window);
    if (x < -width * 1.7) x = -60;
    if (x > width * 2.7) x = width + 60;
    return (
      x: x,
      width: barWidthOf(window),
      lift: 0,
      height: math.min(_height(chart, milliseconds), plot * 1.2),
      shown: inside ? 1 : 0,
    );
  }

  static BarPlace _flat(BarPlace place) =>
      (x: place.x, width: place.width, lift: 0, height: 0, shown: place.shown);

  /// Takes [next] in place of the chart shown.
  void show(ListeningChart next) {
    final old = _chart;
    final now = {
      for (final MapEntry(:key, :value) in _bars.entries)
        key: value.at(_seconds),
    };
    _tops = const {};
    final ground = [for (var m = 0; m < 12; m++) groundOf(m)];
    final bars = <int, DayBar>{};
    final window = next.window;
    final first = calendarDay(window.start);
    final end = calendarDay(window.end);
    if (window.byMonth) {
      _groundFrom = List.filled(12, 0);
      _groundTo = _months(next);
      if (old != null && old.window.byMonth) {
        _groundFrom = ground;
      } else if (old != null) {
        final stack = _stack(next, old.window);
        _groundTo = stack.ground;
        // Days are stacked in order, so a later one takes its month over.
        _tops = {
          for (final day in stack.places.keys)
            window.barOf(calendarDate(day)): day,
        };
        final last = calendarDay(old.window.end) - 1;
        for (final MapEntry(key: day, value: place) in now.entries) {
          // A day of another year has no month here and sinks.
          final to = stack.places[day];
          bars[day] = DayBar(
            day,
            place,
            to ??
                (x: place.x, width: place.width, lift: 0, height: 0, shown: 0),
            to == null ? 0 : (last - day).clamp(0, 30) / 30 * .14,
          );
        }
      }
    } else if (old == null) {
      for (var day = first; day < end; day++) {
        final to = _inDays(next, day, next.days[day] ?? 0);
        final along = (to.x - edge) / (width - edge * 2);
        bars[day] = DayBar(day, _flat(to), to, .12 + along.clamp(0, 1) * .32);
      }
    } else if (old.window.byMonth) {
      final stack = _stack(old, window);
      _groundFrom = _bars.isEmpty ? stack.ground : ground;
      _groundTo = List.filled(12, 0);
      for (var day = first; day < end; day++) {
        final to = _inDays(next, day, next.days[day] ?? 0);
        final from = now[day] ?? stack.places[day];
        bars[day] = DayBar(
          day,
          from ?? (x: to.x, width: to.width, lift: 0, height: 0, shown: 0),
          to,
          from == null ? 0 : (day - first).clamp(0, 30) / 30 * .1,
        );
      }
    } else {
      _groundTo = List.filled(12, 0);
      _groundFrom = _groundTo;
      final days = {
        for (var day = first; day < end; day++) day,
        for (
          var day = calendarDay(old.window.start);
          day < calendarDay(old.window.end);
          day++
        )
          day,
      };
      for (final day in days) {
        final milliseconds = next.days[day] ?? old.days[day] ?? 0;
        bars[day] = DayBar(
          day,
          now[day] ?? _inDays(old, day, milliseconds),
          _inDays(next, day, milliseconds),
        );
      }
    }
    _cameFromYear = !window.byMonth && (old?.window.byMonth ?? false);
    _reread = window == old?.window;
    _bars = bars;
    _chart = next;
    _seconds = 0;
  }
}
