import 'dart:math' as math;

import 'package:mornye/screens/listening_statistics/mornye/listening_shares.dart';
import 'package:mornye/services/listening_chart.dart';

/// A number on its way to [target] on a spring that never passes it and
/// keeps its speed when the target changes.
class Glide {
  Glide(this.value, {this.rest = .05}) : target = value;

  double value;
  double target;
  double velocity = 0;

  /// The distance that no longer shows.
  final double rest;
  double _wait = 0;

  bool get resting => value == target && velocity == 0;

  void to(double next, {double wait = 0}) {
    if (next == target) return;
    target = next;
    _wait = wait;
  }

  void jump(double next) {
    value = target = next;
    velocity = _wait = 0;
  }

  /// [pace] is the spring's natural frequency.
  void step(double seconds, double pace) {
    if (resting) return;
    if (_wait > 0) {
      // A stagger can end between frames. Use the time left in this one.
      final waiting = math.min(_wait, seconds);
      _wait -= waiting;
      seconds -= waiting;
      if (seconds <= 0) return;
    }
    final away = value - target;
    final push = (velocity + pace * away) * seconds;
    final fade = math.exp(-pace * seconds);
    velocity = (velocity - pace * push) * fade;
    value = target + (away + push) * fade;
    if ((value - target).abs() < rest && velocity.abs() < rest * 20) {
      jump(target);
    }
  }
}

/// One bar: where it stands, how wide it is and the time of its shares.
class StageBar {
  StageBar(double middle, double width)
    : middle = Glide(middle),
      width = Glide(width);

  final Glide middle;
  final Glide width;
  final shares = List.generate(shareCount, (_) => Glide(0, rest: 500));

  /// 1 behind another bar that is chosen.
  final quiet = Glide(0, rest: .004);

  /// 1 under the mouse.
  final lit = Glide(0, rest: .004);

  late final _all = [middle, width, ...shares, quiet, lit];

  bool get resting => _all.every((glide) => glide.resting);

  bool get gone => shares.every((share) => share.target == 0 && share.resting);

  void fill(List<int> parts, int? only, {double wait = 0, bool now = false}) {
    for (final (index, share) in shares.indexed) {
      final time = only == null || only == index
          ? parts[index].toDouble()
          : 0.0;
      now ? share.jump(time) : share.to(time, wait: wait);
    }
  }

  void step(double seconds) {
    middle.step(seconds, ChartStage.slow);
    width.step(seconds, ChartStage.slow);
    for (final share in shares) {
      share.step(seconds, ChartStage.slow);
    }
    quiet.step(seconds, ChartStage.fast);
    lit.step(seconds, ChartStage.fast);
  }

  void finish() {
    for (final glide in _all) {
      glide.jump(glide.target);
    }
  }
}

/// The bars of one window. Beside it stand the windows before and after.
class StagePage {
  StagePage(this.at, this.shares);

  final int at;
  ListeningShares shares;
  final bars = <int, StageBar>{};

  /// Bars of the window that stood here before, on their way out.
  final leaving = <StageBar>[];

  /// The words under the bars come once the old ones have gone.
  final words = Glide(1, rest: .004);

  /// The page this one was made of, while its words still show.
  StagePage? before;
  final wordsBefore = Glide(0, rest: .004);

  ListeningWindow get window => shares.spans.chart.window;

  /// The same day has the same key in seven and in thirty days.
  static int keyOf(ListeningWindow window, int bar) {
    final date = window.bar(bar).start;
    return window.byMonth ? -(date.year * 12 + date.month) : calendarDay(date);
  }

  StageBar barAt(int index) => bars[keyOf(window, index)]!;
}

/// Everything of the chart that moves, apart from the widget that shows it.
class ChartStage {
  /// Springs that settle in about half and a quarter of a second.
  static const double slow = 4 * math.pi;
  static const double fast = 8 * math.pi;

  static const _minute = 60000;
  static const _steps = [
    15, 30, 60, 120, 180, 300, 600, 1200, 1800, 3000, 6000, 12000, //
  ];

  double _width = 0;
  double Function(ListeningSpan span) _barWidth = (_) => 10;

  /// The room the bars share.
  double get width => _width;

  final pages = <int, StagePage>{};

  /// The window the page speaks about, among [pages].
  int current = 0;

  /// What stands in the middle: a page's number, or between two of them.
  final view = Glide(0, rest: .0005);

  /// The time the full height stands for.
  final top = Glide(_minute * 180, rest: 500);

  /// The hour lines by their time, and how much each shows.
  final lines = <int, Glide>{};
  int step = 60 * _minute;

  final average = Glide(0, rest: 500);
  final averageShown = Glide(0, rest: .004);

  int? _share;
  int? _bar;
  int? _pointed;

  StagePage? get page => pages[current];

  bool get resting =>
      view.resting &&
      top.resting &&
      average.resting &&
      averageShown.resting &&
      lines.values.every((line) => line.resting) &&
      pages.values.every(
        (page) =>
            page.leaving.isEmpty &&
            page.words.resting &&
            page.before == null &&
            page.bars.values.every((bar) => bar.resting),
      );

  double slotOf(ListeningWindow window) => _width / window.bars;

  double _middle(ListeningWindow window, num bar) =>
      (bar + .5) * slotOf(window);

  double _wide(ListeningWindow window) =>
      math.min(_barWidth(window.span), slotOf(window) * .64);

  /// Gives the bars their room, at once or, with [glides], as they move.
  void measure(
    double width,
    double Function(ListeningSpan span) barWidth, {
    bool glides = false,
  }) {
    _width = width;
    _barWidth = barWidth;
    for (final page in pages.values) {
      if (!glides) page.leaving.clear();
      for (var index = 0; index < page.window.bars; index++) {
        final bar = page.barAt(index);
        final middle = _middle(page.window, index);
        final wide = _wide(page.window);
        glides ? bar.middle.to(middle) : bar.middle.jump(middle);
        glides ? bar.width.to(wide) : bar.width.jump(wide);
      }
    }
  }

  /// Shows [shares]: in place of the same window, coming in from the side
  /// when it is the one before or after, and else made of the old one's bars.
  void show(ListeningShares shares) {
    final window = shares.spans.chart.window;
    final page = this.page;
    if (page == null) {
      pages[current] = _settled(current, shares);
    } else if (page.window == window) {
      page.shares = shares;
      _fill(page);
    } else if (page.window.span == window.span) {
      final by = window.start.isBefore(page.window.start) ? -1 : 1;
      final beside = pages[current + by];
      current += by;
      if (beside?.window != window) pages[current] = _settled(current, shares);
      this.page!.shares = shares;
      _bar = null;
      view.to(current.toDouble());
      _fill(page);
      _fill(this.page!);
    } else {
      _turnInto(page, shares);
    }
    _scale();
  }

  StagePage _settled(int at, ListeningShares shares) {
    final page = StagePage(at, shares);
    final window = page.window;
    for (var index = 0; index < window.bars; index++) {
      page.bars[StagePage.keyOf(window, index)] = StageBar(
        _middle(window, index),
        _wide(window),
      )..fill(shares.bars[index], _share, now: true);
    }
    return page;
  }

  void _turnInto(StagePage old, ListeningShares shares) {
    final from = old.window;
    final next = StagePage(current, shares);
    final window = next.window;
    final months = from.byMonth || window.byMonth;
    // A window that is still sliding in goes on from where it is.
    final shift = (old.at - view.value) * _width;
    for (final bar in old.bars.values) {
      bar.middle.value += shift;
    }
    final before = Map.of(old.bars);
    _bar = null;
    for (var index = 0; index < window.bars; index++) {
      final key = StagePage.keyOf(window, index);
      final wait = math.min(index, 12) * (window.byMonth ? .014 : .005);
      final bar =
          before.remove(key) ??
          // Days grow where the old window would have had them.
          StageBar(
            months
                ? _middle(window, index)
                : _middle(from, from.barOf(window.bar(index).start)),
            _wide(months ? window : from),
          );
      next.bars[key] = bar
        ..middle.to(_middle(window, index), wait: wait)
        ..width.to(_wide(window), wait: wait)
        ..quiet.to(0)
        ..lit.to(0)
        ..fill(shares.bars[index], _share, wait: wait);
    }
    for (final MapEntry(:key, :value) in before.entries) {
      final date = key < 0
          ? DateTime(-key ~/ 12, -key % 12, 15)
          : calendarDate(key);
      final bar = window.barOf(date).clamp(-3, window.bars + 2);
      next.leaving.add(
        value
          ..middle.to(_middle(window, bar))
          ..width.to(_wide(window))
          ..fill(List.filled(shareCount, 0), null),
      );
    }
    next.leaving.addAll(old.leaving);
    next.words
      ..jump(0)
      ..to(1, wait: .1);
    old.before = null;
    next.before = old;
    next.wordsBefore
      ..jump(old.words.value)
      ..to(0);
    pages
      ..clear()
      ..[current] = next;
    view.jump(current.toDouble());
  }

  void _fill(StagePage page) {
    for (var index = 0; index < page.window.bars; index++) {
      page.barAt(index).fill(page.shares.bars[index], _share);
    }
  }

  void choose({int? bar, int? share, int? pointed}) {
    final page = this.page;
    if (page == null) return;
    if (share != _share) {
      _share = share;
      pages.values.forEach(_fill);
    }
    _bar = bar;
    _pointed = pointed;
    _scale();
  }

  /// Puts [shares] beside the current window as the finger pulls it in.
  void bring(int by, ListeningShares shares) {
    final at = current + by;
    if (pages[at]?.window != shares.spans.chart.window) {
      pages[at] = _settled(at, shares);
    }
    _scale(beside: pages[at]);
  }

  /// Forgets the neighbor again, once it is out of sight.
  void letGo() {
    view.to(current.toDouble());
    _scale();
  }

  /// The scale fits the current window, and [beside] too while both show.
  void _scale({StagePage? beside}) {
    final page = this.page!;
    for (var index = 0; index < page.window.bars; index++) {
      page.barAt(index)
        ..quiet.to(_bar == null || _bar == index ? 0 : 1)
        ..lit.to(_pointed == index ? 1 : 0);
    }
    final peak = math.max(
      page.shares.peak(share: _share),
      beside?.shares.peak(share: _share) ?? 0,
    );
    step =
        _minute *
        _steps.firstWhere(
          (minutes) => peak <= minutes * _minute * 3.9,
          orElse: () => _steps.last,
        );
    top.to(math.max(peak * 1.04, step.toDouble()));
    final shown = {
      for (var time = 0; time <= top.target + 1; time += step) time,
    };
    for (final time in shown) {
      (lines[time] ??= Glide(0, rest: .004)).to(1);
    }
    for (final MapEntry(:key, :value) in lines.entries) {
      if (!shown.contains(key)) value.to(0);
    }
    final mean = averageOf(page.shares, share: _share);
    if (mean > 0) {
      if (averageShown.value == 0) average.jump(mean);
      average.to(mean);
    }
    averageShown.to(mean == 0 ? 0 : (_bar == null ? 1 : .25));
  }

  /// The time of an average day since the record began, or 0 where it says
  /// nothing: in a year, for the others and in a window of one day.
  static double averageOf(ListeningShares shares, {int? share}) {
    final chart = shares.spans.chart;
    final window = chart.window;
    if (window.byMonth || share == othersShare || chart.firstDay == null) {
      return 0;
    }
    final days = window.bars - math.max(0, window.barOf(chart.firstDay!));
    return days < 2 ? 0 : shares.time(share: share) / days;
  }

  void advance(double seconds) {
    view.step(seconds, slow);
    top.step(seconds, slow);
    average.step(seconds, slow);
    averageShown.step(seconds, fast);
    for (final line in lines.values) {
      line.step(seconds, fast);
    }
    for (final page in pages.values) {
      page.words.step(seconds, fast);
      page.wordsBefore.step(seconds, fast);
      if (page.wordsBefore.resting) page.before = null;
      for (final bar in page.bars.values) {
        bar.step(seconds);
      }
      for (final bar in page.leaving) {
        bar.step(seconds);
      }
      page.leaving.removeWhere((bar) => bar.gone);
    }
    _tidy();
  }

  void finish() {
    view.jump(view.target);
    top.jump(top.target);
    average.jump(average.target);
    averageShown.jump(averageShown.target);
    for (final line in lines.values) {
      line.jump(line.target);
    }
    for (final page in pages.values) {
      page.leaving.clear();
      page.words.jump(1);
      page.before = null;
      for (final bar in page.bars.values) {
        bar.finish();
      }
    }
    _tidy();
  }

  void _tidy() {
    lines.removeWhere((_, line) => line.target == 0 && line.resting);
    if (view.resting && view.value == current) {
      pages.removeWhere((at, _) => at != current);
    }
  }
}
