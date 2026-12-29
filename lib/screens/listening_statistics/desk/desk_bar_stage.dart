import 'dart:math' as math;
import 'dart:ui' show lerpDouble;

import 'package:mornye/screens/listening_statistics/bar_stage.dart'
    show BarPlace;
import 'package:mornye/screens/onboarding/onboarding_motion.dart';
import 'package:mornye/services/listening_chart.dart';

/// Where the bars of a [window] stand in a chart [width] wide, which keeps
/// [edge] free on both sides. The first and last bar end at those edges.
class DeskSlots {
  DeskSlots(this.window, this.width, this.edge)
    : gap = _gap(window, width - edge * 2) {
    slot = math.max(1, (width - edge * 2 + gap) / window.bars);
    bar = math.max(1, slot - gap);
  }

  static double _gap(ListeningWindow window, double content) {
    final wide = content > 640;
    return switch (window.span) {
      ListeningSpan.week => wide ? (content * .054).clamp(28, 84) : 8,
      ListeningSpan.year => wide ? 14 : 7,
      _ => wide ? 5 : 3,
    };
  }

  final ListeningWindow window;
  final double width;
  final double edge;
  final double gap;

  /// From one bar to the next.
  late final double slot;

  /// The width of a bar.
  late final double bar;

  bool get wide => width - edge * 2 > 640;

  /// How far the band around a span stands out from its bars.
  double get bandPad => math.min(gap / 2 + 1, 13);

  double middle(int index) => edge + bar / 2 + index * slot;

  /// The bar nearest to [x].
  int at(double x) =>
      ((x - edge + gap / 2) / slot).floor().clamp(0, window.bars - 1);
}

/// A day or a month on its way to its next place.
class DeskPiece {
  DeskPiece(this.from, this.to, [this.delay = 0]);

  final BarPlace from;
  final BarPlace to;
  final double delay;
}

/// The bars of the chart and how they regroup. Every day keeps its bar: it
/// moves with its window, thins out in a longer one, and closes up onto its
/// month like a fan while the other months come in from the sides. A change
/// on the way starts from wherever the bars are.
class DeskBarStage {
  DeskBarStage({required this.width, required this.edge, required this.plot});

  final double width;
  final double edge;

  /// The height of the longest bar.
  final double plot;

  /// When the days that closed up are one bar with their month.
  static const mergeAt = .76;
  static const _rest = 1.7;
  static const _settled = 99.0;

  ListeningChart? _chart;
  late DeskSlots slots;
  double _seconds = _settled;
  bool _merged = true;
  bool _fromYear = false;
  bool _reread = false;

  /// Days by [calendarDay], and months counted from the year 0.
  Map<int, DeskPiece> _days = const {};
  Map<int, DeskPiece> _months = const {};

  /// The topmost day on each month.
  Map<int, int> _tops = const {};

  /// The months that days just closed up onto.
  Set<int> _joined = const {};

  ListeningChart? get chart => _chart;

  Map<int, DeskPiece> get days => _days;

  Map<int, DeskPiece> get months => _months;

  double get seconds => _seconds;

  /// Seconds since the window came in. One that was only read again keeps its
  /// labels.
  double get secondsInWindow => _reread ? _settled : _seconds;

  bool get isResting => _seconds > _rest;

  bool get byMonth => _chart?.window.byMonth ?? false;

  /// Whether days are closing up onto their months or opening from them.
  bool get isFanning => byMonth ? !_merged : _fromYear && !isResting;

  static int monthOf(int day) {
    final date = calendarDate(day);
    return date.year * 12 + date.month - 1;
  }

  /// The bar of the window shown that stands for [month], or below 0.
  int barOfMonth(int month) {
    final bar = month - _chart!.window.start.year * 12;
    return bar < 12 ? bar : -1;
  }

  double heightOf(int bar) => _height(_chart!, _chart!.bars[bar]);

  double _height(ListeningChart chart, int milliseconds) =>
      chart.longestBar == 0 ? 0 : milliseconds / chart.longestBar * plot;

  /// The faint line that keeps flying days apart, and is gone at both ends.
  double get seam => !isFanning
      ? 0
      : byMonth
      ? smooth(_seconds / .12) * (1 - _melted)
      : smooth(_seconds / .1) * (1 - smooth((_seconds - .45) / .25));

  /// How far days closing up have melted into one bar, 0 to 1.
  double get _melted => smooth((_seconds - .5) / .21);

  /// How round the top of the melted bar is until its days are gone.
  static const _meltedCap = .1;

  /// How round the top of [month] is, 0 to 1: days stand on some.
  double monthCap(int month) {
    if (_tops.containsKey(month)) {
      return byMonth ? .3 * (1 - _melted) : smooth(_seconds / .16) * .6;
    }
    return _joined.contains(month)
        ? _meltedCap + (1 - _meltedCap) * smooth((_seconds - mergeAt) / .2)
        : 1;
  }

  /// How round the top of [day] is, 0 to 1.
  double dayCap(int day) {
    if (!isFanning) return 1;
    final top = _tops[monthOf(day)] == day;
    if (!byMonth) return top ? 1 : smooth(_seconds / .5);
    final flying = .3 + .7 * (1 - smooth(_seconds / .5));
    return lerpDouble(flying, top ? _meltedCap : 0, _melted)!;
  }

  /// How round the foot of a day off the ground is, 0 to 1.
  double get foot => !isFanning
      ? 1
      : byMonth
      ? 1 - _melted
      : smooth(_seconds / .16);

  /// How far the stubs of days without music are there.
  double get stubs =>
      _fromYear && _seconds < _rest ? smooth((_seconds - .3) / .2) : 1;

  BarPlace at(DeskPiece piece) {
    if (_seconds >= _settled) return piece.to;
    final fan = isFanning;
    final spring = springAt(
      _seconds - piece.delay,
      stiffness: fan ? 68 : 88,
      damping: .88,
    );
    // Days that close up stop right on their month: any further and the stack
    // would shear.
    final along = fan && byMonth ? math.min(spring, 1.0) : spring;
    final (from, to) = (piece.from, piece.to);
    final near = along.clamp(0.0, 1.0);
    final double width;
    if (!fan) {
      width = along;
    } else if (byMonth) {
      width = math.pow(near, 4).toDouble();
    } else {
      width = 1 - math.pow(1 - near, 4).toDouble();
    }
    return (
      x: lerpDouble(from.x, to.x, along)!,
      width: math.max(0, lerpDouble(from.width, to.width, width)!),
      lift: math.max(0, lerpDouble(from.lift, to.lift, along)!),
      height: math.max(0, lerpDouble(from.height, to.height, along)!),
      shown: lerpDouble(from.shown, to.shown, near)!,
    );
  }

  void advance(double seconds) {
    if (_seconds >= _settled) return;
    _seconds += seconds;
    if (_seconds > _rest) {
      finish();
    } else if (byMonth && !_merged && _seconds >= mergeAt) {
      _merge();
    }
  }

  void _merge() {
    _merged = true;
    _joined = _tops.keys.toSet();
    _tops = const {};
    _days = const {};
    final chart = _chart!;
    final first = chart.window.start.year * 12;
    _months = {
      for (var bar = 0; bar < 12; bar++) first + bar: _still(_inYear(bar)),
    };
  }

  /// Puts everything where it is going.
  void finish() {
    _seconds = _settled;
    _tops = const {};
    _fromYear = false;
    final chart = _chart!;
    if (chart.window.byMonth) {
      _merge();
      return;
    }
    _merged = true;
    _months = const {};
    final first = calendarDay(chart.window.start);
    _days = {
      for (var bar = 0; bar < chart.window.bars; bar++)
        first + bar: _still(_inDays(slots, chart, first + bar)),
    };
  }

  static DeskPiece _still(BarPlace place) => DeskPiece(place, place);

  static BarPlace _place(double x, double width, double height) =>
      (x: x, width: width, lift: 0, height: height, shown: 1);

  static BarPlace _gone(BarPlace place) =>
      (x: place.x, width: place.width, lift: 0, height: 0, shown: 0);

  BarPlace _inYear(int bar) =>
      _place(slots.middle(bar), slots.bar, heightOf(bar));

  /// [day] in a window of days, also when it lies outside of it.
  BarPlace _inDays(DeskSlots slots, ListeningChart chart, int day, [int? ms]) {
    final height = _height(chart, ms ?? chart.days[day] ?? 0);
    return _place(
      slots.middle(day - calendarDay(slots.window.start)),
      slots.bar,
      math.min(height, plot * 1.15),
    );
  }

  /// The days from [first] to before [end] on top of their months of [year],
  /// and the height of the rest of every month.
  ({Map<int, BarPlace> days, List<double> ground}) _stack(
    DeskSlots slots,
    ListeningChart year,
    int first,
    int end,
  ) {
    final ground = [
      for (final milliseconds in year.bars) _height(year, milliseconds),
    ];
    final heights = <int, double>{};
    for (var day = first; day < end; day++) {
      final bar = monthOf(day) - year.window.start.year * 12;
      if (bar < 0 || bar > 11) continue;
      final height = _height(year, year.days[day] ?? 0);
      heights[day] = height;
      ground[bar] = math.max(0, ground[bar] - height);
    }
    final stacked = List.filled(12, 0.0);
    final days = <int, BarPlace>{};
    for (final MapEntry(key: day, value: height) in heights.entries) {
      final bar = monthOf(day) - year.window.start.year * 12;
      days[day] = (
        x: slots.middle(bar),
        width: slots.bar,
        lift: ground[bar] + stacked[bar],
        height: height,
        shown: 1,
      );
      stacked[bar] += height;
    }
    return (days: days, ground: ground);
  }

  /// Where the months of a year are while the days of [window] fill the
  /// chart: past the side their days lie on, like a train that keeps its
  /// distances.
  List<BarPlace> _aside(
    DeskSlots year,
    ListeningWindow window,
    List<double> ground,
  ) {
    final first = calendarDay(window.start);
    final end = calendarDay(window.end);
    final middle = (first + end) / 2;
    final sides = [
      for (var bar = 0; bar < 12; bar++)
        () {
          final month = year.window.bar(bar);
          final start = calendarDay(month.start);
          final stop = calendarDay(month.end);
          final center = (start + stop) / 2;
          final here = start < end && stop > first;
          if (here && (center - middle).abs() < 9) return 0;
          return center < middle ? -1 : 1;
        }(),
    ];
    final last = sides.lastIndexOf(-1);
    final next = sides.indexOf(1);
    return [
      for (var bar = 0; bar < 12; bar++)
        switch (sides[bar]) {
          < 0 => _place(
            -year.bar / 2 - 20 - (last - bar) * year.slot,
            year.bar,
            ground[bar],
          ),
          > 0 => _place(
            width + year.bar / 2 + 20 + (bar - next) * year.slot,
            year.bar,
            ground[bar],
          ),
          _ => _gone(_place(year.middle(bar), year.bar, 0)),
        },
    ];
  }

  /// Takes [next] in place of the chart shown, or grows it from the ground
  /// when it is the first.
  void show(ListeningChart next) {
    final old = _chart;
    final oldSlots = old == null ? null : slots;
    final dayPlaces = {
      for (final MapEntry(:key, :value) in _days.entries) key: at(value),
    };
    final monthPlaces = {
      for (final MapEntry(:key, :value) in _months.entries) key: at(value),
    };
    final flying = !_merged;
    final window = next.window;
    _chart = next;
    slots = DeskSlots(window, width, edge);
    _reread = window == old?.window;
    if (_reread && isResting && _same(old!, next)) return;
    _fromYear = false;
    _tops = const {};
    _joined = const {};
    if (old == null) {
      _grow(next);
    } else if (window.byMonth && old.window.byMonth) {
      _yearToYear(next, old, oldSlots!, monthPlaces, dayPlaces);
    } else if (window.byMonth) {
      _close(next, old, dayPlaces, monthPlaces);
    } else if (old.window.byMonth) {
      _open(next, old, oldSlots!, dayPlaces, monthPlaces, flying: flying);
    } else {
      _move(next, old, oldSlots!, dayPlaces, monthPlaces);
    }
    _merged = window.byMonth && _days.isEmpty;
    _seconds = 0;
  }

  static bool _same(ListeningChart a, ListeningChart b) {
    for (var bar = 0; bar < a.bars.length; bar++) {
      if (a.bars[bar] != b.bars[bar]) return false;
    }
    return true;
  }

  void _grow(ListeningChart next) {
    BarPlace flat(BarPlace place) => _place(place.x, place.width, 0);
    if (next.window.byMonth) {
      final first = next.window.start.year * 12;
      _months = {
        for (var bar = 0; bar < 12; bar++)
          first + bar: DeskPiece(
            flat(_inYear(bar)),
            _inYear(bar),
            .1 + bar / 12 * .3,
          ),
      };
      return;
    }
    final first = calendarDay(next.window.start);
    final count = next.window.bars;
    _days = {
      for (var bar = 0; bar < count; bar++)
        first + bar: () {
          final to = _inDays(slots, next, first + bar);
          return DeskPiece(flat(to), to, .1 + bar / count * .3);
        }(),
    };
  }

  void _yearToYear(
    ListeningChart next,
    ListeningChart old,
    DeskSlots oldSlots,
    Map<int, BarPlace> months,
    Map<int, BarPlace> days,
  ) {
    final from = old.window.start.year * 12;
    final to = next.window.start.year * 12;
    // Twelve months further along, with a little room between the years.
    double x(DeskSlots slots, int month, int first) =>
        slots.middle(0) +
        (month - first) * slots.slot +
        (month ~/ 12 - first ~/ 12) * 60;
    _days = {
      for (final MapEntry(:key, :value) in days.entries)
        key: DeskPiece(value, _gone(value)),
    };
    _months = {
      if (from != to)
        for (var bar = 0; bar < 12; bar++)
          from + bar: () {
            final height = _height(old, old.bars[bar]);
            return DeskPiece(
              months[from + bar] ??
                  _place(x(oldSlots, from + bar, from), oldSlots.bar, height),
              _place(x(slots, from + bar, to), slots.bar, height),
            );
          }(),
      for (var bar = 0; bar < 12; bar++)
        to + bar: DeskPiece(
          months[to + bar] ??
              _place(x(oldSlots, to + bar, from), slots.bar, heightOf(bar)),
          _inYear(bar),
        ),
    };
  }

  void _close(
    ListeningChart next,
    ListeningChart old,
    Map<int, BarPlace> days,
    Map<int, BarPlace> months,
  ) {
    final stack = _stack(
      slots,
      next,
      calendarDay(old.window.start),
      calendarDay(old.window.end),
    );
    // A day of another year has no month here and sinks.
    _days = {
      for (final MapEntry(key: day, value: place) in days.entries)
        day: DeskPiece(place, stack.days[day] ?? _gone(place)),
    };
    _tops = _topsOf(stack.days);
    final aside = _aside(slots, old.window, stack.ground);
    final first = next.window.start.year * 12;
    _months = {
      for (var bar = 0; bar < 12; bar++)
        first + bar: DeskPiece(
          months[first + bar] ?? aside[bar],
          _place(slots.middle(bar), slots.bar, stack.ground[bar]),
        ),
    };
  }

  void _open(
    ListeningChart next,
    ListeningChart old,
    DeskSlots year,
    Map<int, BarPlace> days,
    Map<int, BarPlace> months, {
    required bool flying,
  }) {
    final first = calendarDay(next.window.start);
    final end = calendarDay(next.window.end);
    final stack = _stack(year, old, first, end);
    _tops = _topsOf(stack.days);
    _days = {
      for (final MapEntry(key: day, value: place) in days.entries)
        if (day < first || day >= end) day: DeskPiece(place, _gone(place)),
      for (var day = first; day < end; day++)
        day: () {
          final to = _inDays(slots, next, day);
          return DeskPiece(days[day] ?? stack.days[day] ?? _gone(to), to);
        }(),
    };
    final aside = _aside(year, next.window, stack.ground);
    final firstMonth = old.window.start.year * 12;
    _months = {
      for (var bar = 0; bar < 12; bar++)
        firstMonth + bar: () {
          final now = months[firstMonth + bar];
          return DeskPiece(
            flying && now != null
                ? now
                : _place(
                    now?.x ?? year.middle(bar),
                    year.bar,
                    stack.ground[bar],
                  ),
            aside[bar],
          );
        }(),
    };
    _fromYear = true;
  }

  static Map<int, int> _topsOf(Map<int, BarPlace> stacked) => {
    // Days are stacked in order, so a later one takes its month over.
    for (final MapEntry(key: day, value: place) in stacked.entries)
      if (place.height > .5) monthOf(day): day,
  };

  void _move(
    ListeningChart next,
    ListeningChart old,
    DeskSlots oldSlots,
    Map<int, BarPlace> now,
    Map<int, BarPlace> months,
  ) {
    final (a, aEnd) = (
      calendarDay(old.window.start),
      calendarDay(old.window.end),
    );
    final (b, bEnd) = (
      calendarDay(next.window.start),
      calendarDay(next.window.end),
    );
    final far = (b - a).abs() > 1.6 * math.max(bEnd - b, aEnd - a);
    final side = (b > a ? 1 : -1) * (width - edge * 2 + 80);
    final pieces = <int, DeskPiece>{};
    for (final day in {
      ...now.keys,
      for (var day = a; day < aEnd; day++) day,
      for (var day = b; day < bEnd; day++) day,
    }) {
      final here = day >= b && day < bEnd;
      final milliseconds = next.days[day] ?? old.days[day] ?? 0;
      var from = now[day] ?? _inDays(oldSlots, old, day, milliseconds);
      var to = _inDays(slots, next, day, milliseconds);
      if (far) {
        if (!now.containsKey(day)) {
          from = _place(to.x + side, to.width, to.height);
        }
        if (!here) to = _place(from.x - side, from.width, from.height);
      } else {
        if (!here) to = _shifted(to, day < b ? -30 : 30);
        if (!now.containsKey(day)) from = _shifted(from, day < a ? -30 : 30);
      }
      pieces[day] = DeskPiece(from, to);
    }
    _days = pieces;
    // Months still on their way out go on.
    _months = {
      for (final MapEntry(:key, :value) in months.entries)
        key: DeskPiece(value, _months[key]!.to),
    };
  }

  static BarPlace _shifted(BarPlace place, double by) =>
      _place(place.x + by, place.width, place.height);
}
