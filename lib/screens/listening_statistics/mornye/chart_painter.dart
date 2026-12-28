import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:mornye/screens/listening_statistics/listening_words.dart';
import 'package:mornye/screens/listening_statistics/mornye/chart_stage.dart';
import 'package:mornye/screens/listening_statistics/mornye/listening_look.dart';
import 'package:mornye/services/listening_chart.dart';

/// Asks for the next picture of the chart, and for nothing else.
class ChartFrame extends ChangeNotifier {
  void next() => notifyListeners();
}

/// A word under a bar, plain and as it stands under the chosen one.
class _BarWord {
  _BarWord(this.bar, this.plain, this.strong, this.align);

  final int bar;
  final TextPainter plain;
  final TextPainter strong;

  /// How much of it stands before the middle of its bar.
  final double align;

  void dispose() {
    plain.dispose();
    strong.dispose();
  }
}

/// The laid out words of the chart, kept for as long as they are the same.
class ChartWords {
  ChartWords({
    required this.words,
    required this.style,
    required Color strong,
    required this.scaler,
    required this.wide,
  }) : _strong = style.copyWith(color: strong, fontWeight: FontWeight.w600);

  final ListeningWords words;
  final TextStyle style;
  final TextStyle _strong;
  final TextScaler scaler;

  /// Whether there is room for the date beside the weekday.
  final bool wide;

  final _hours = <int, TextPainter>{};
  final _bars = <ListeningWindow, (double, List<_BarWord>)>{};

  TextPainter _write(String text, TextStyle style) => TextPainter(
    text: TextSpan(text: text, style: style),
    textDirection: TextDirection.ltr,
    textScaler: scaler,
    maxLines: 1,
  )..layout();

  late final TextPainter average = _write(
    words.l10n.listeningStatsAverage,
    _strong,
  );

  TextPainter time(int milliseconds) => _hours[milliseconds] ??= () {
    final minutes = milliseconds ~/ 60000;
    return _write(
      // An hour and a half is 90 minutes here, which stays short.
      minutes % 60 == 0
          ? words.l10n.listeningStatsHours(minutes ~/ 60)
          : words.l10n.listeningStatsMinutes(minutes),
      style,
    );
  }();

  /// The width of the widest word beside the lines of [step] up to [top].
  double widest(int step, int top) {
    var widest = average.width;
    for (var time = step; time <= top; time += step) {
      widest = math.max(widest, this.time(time).width);
    }
    return widest;
  }

  List<_BarWord> _under(ListeningWindow window, double slot) {
    final known = _bars[window];
    if (known != null && known.$1 == slot) return known.$2;
    known?.$2.forEach((word) => word.dispose());
    final written = _writeBars(window, slot);
    _bars[window] = (slot, written);
    return written;
  }

  List<_BarWord> _writeBars(ListeningWindow window, double slot) {
    _BarWord word(int bar, String text, [double align = .5]) =>
        _BarWord(bar, _write(text, style), _write(text, _strong), align);
    DateTime day(int bar) => window.bar(bar).start;
    switch (window.span) {
      case ListeningSpan.week:
        return [
          for (var bar = 0; bar < window.bars; bar++)
            word(
              bar,
              [
                words.format('EEE', day(bar)),
                if (wide) '${day(bar).day}',
              ].join(' '),
            ),
        ];
      case ListeningSpan.year:
        final months = [
          for (var bar = 0; bar < window.bars; bar++)
            word(bar, words.format(wide ? 'LLL' : 'LLLLL', day(bar))),
        ];
        if (months.every((word) => word.strong.width <= slot - 2)) {
          return months;
        }
        for (final word in months) {
          word.dispose();
        }
        return [
          for (var bar = 0; bar < window.bars; bar++) word(bar, '${bar + 1}'),
        ];
      case ListeningSpan.thirtyDays || ListeningSpan.month:
        return [
          for (var bar = window.bars - 1; bar >= 0; bar -= 7)
            word(
              bar,
              words.format('MMMd', day(bar)),
              // The last one would reach under the hours.
              bar == window.bars - 1 ? .86 : .5,
            ),
        ];
    }
  }

  void dispose() {
    average.dispose();
    for (final time in _hours.values) {
      time.dispose();
    }
    for (final (_, bars) in _bars.values) {
      for (final word in bars) {
        word.dispose();
      }
    }
  }
}

/// Draws a [ChartStage] as it is at this moment.
class ChartPainter extends CustomPainter {
  ChartPainter({
    required this.stage,
    required this.words,
    required this.choice,
    required super.repaint,
    required this.plot,
    required this.room,
    required this.bleed,
    required this.rtl,
    required this.tones,
    required this.surface,
    required this.ink,
    required this.line,
    required this.focus,
  });

  /// Between the bars' room and the words beside it.
  static const double beside = 7;

  static const double _radius = 5;

  /// Between two shares of a bar.
  static const double _gap = 1.6;

  /// What passes above the plot while the scale changes.
  static const double _above = 24;

  final ChartStage stage;
  final ChartWords words;
  final ListeningChoice choice;
  final double plot;
  final double room;

  /// Bars that slide out go under the side of the page.
  final double bleed;
  final bool rtl;
  final List<Color> tones;
  final Color surface;
  final Color ink;
  final Color line;
  final Color? focus;

  @override
  void paint(Canvas canvas, Size size) {
    final end = size.width - room;
    double y(double time) => plot - time / stage.top.value * plot;
    // From the side the days begin at, which is the right in some languages.
    double across(double x) => rtl ? size.width - x : x;
    Rect span(double from, double to, double top, double bottom) => rtl
        ? Rect.fromLTRB(across(to), top, across(from), bottom)
        : Rect.fromLTRB(from, top, to, bottom);
    final fill = Paint();
    final mean = y(stage.average.value);

    for (final MapEntry(key: time, value: shown) in stage.lines.entries) {
      final at = y(time.toDouble());
      if (at < -_above) continue;
      final opacity = shown.value.clamp(0.0, 1.0);
      canvas.drawRect(
        span(0, time == 0 ? size.width : end, at - .5, at + .5),
        fill..color = line.withValues(alpha: line.a * opacity),
      );
      if (time == 0) continue;
      final word = words.time(time);
      final clear = 1 - (1 - (at - mean).abs() / 16).clamp(0.0, 1.0) * 3;
      _say(
        canvas,
        word,
        Offset(
          rtl ? room - beside - word.width : end + beside,
          at - word.height / 2,
        ),
        opacity * (stage.averageShown.target == 0 ? 1 : clear.clamp(0.0, 1.0)),
      );
    }

    canvas.save();
    canvas.clipRect(span(-bleed, end, -_above, size.height));
    for (final page in stage.pages.values) {
      final offset = (page.at - stage.view.value) * end;
      if (offset.abs() >= end + bleed) continue;
      for (final bar in page.leaving) {
        _bar(canvas, bar, offset, across, fill);
      }
      for (final bar in page.bars.values) {
        _bar(canvas, bar, offset, across, fill);
      }
      if (page.before case final before?) {
        _under(canvas, size, before, offset, page.wordsBefore.value, null);
      }
      _under(
        canvas,
        size,
        page,
        offset,
        page.words.value,
        page.at == stage.current ? choice.bar.value : null,
      );
    }
    canvas.restore();

    final shown = stage.averageShown.value.clamp(0.0, 1.0);
    if (shown > 0) {
      fill.color = ink.withValues(alpha: ink.a * .62 * shown);
      for (var x = 0.0; x < end; x += 9) {
        canvas.drawRect(
          span(x, math.min(x + 5, end), mean - .75, mean + .75),
          fill,
        );
      }
      final word = words.average;
      _say(
        canvas,
        word,
        Offset(
          rtl ? room - beside - word.width : end + beside,
          mean - word.height / 2,
        ),
        shown,
      );
    }

    if (focus case final focus?) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          (Offset.zero & size).inflate(6),
          const Radius.circular(10),
        ),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2
          ..color = focus,
      );
    }
  }

  void _bar(
    Canvas canvas,
    StageBar bar,
    double offset,
    double Function(double x) across,
    Paint fill,
  ) {
    var whole = 0.0;
    var last = -1;
    for (final (index, share) in bar.shares.indexed) {
      if (share.value <= 0) continue;
      whole += share.value;
      last = index;
    }
    if (last < 0) return;
    final scale = plot / stage.top.value;
    // A day with a little music still has a bar.
    final height = math.max(whole * scale, math.min(3.0, whole / 1000));
    final width = bar.width.value;
    final middle = across(bar.middle.value + offset);
    final box = Rect.fromLTWH(middle - width / 2, plot - height, width, height);
    final corner = Radius.circular(math.min(_radius, width / 2));
    final shape = RRect.fromRectAndCorners(
      box,
      topLeft: corner,
      topRight: corner,
    );
    final quiet = bar.quiet.value * .7;
    final lit = 1 + bar.lit.value * .18;
    Color tone(int index) {
      final color = tones[index];
      return Color.lerp(
        Color.from(
          alpha: 1,
          red: math.min(1, color.r * lit),
          green: math.min(1, color.g * lit),
          blue: math.min(1, color.b * lit),
        ),
        surface,
        quiet,
      )!;
    }

    final highest = last == 0 ? height : bar.shares[last].value * scale;
    // A thin top does not hold the corners, which then cut what is below.
    final cut = highest < corner.x;
    if (cut) {
      canvas.save();
      canvas.clipRRect(shape);
    }
    var bottom = plot;
    for (final (index, share) in bar.shares.indexed) {
      if (share.value <= 0) continue;
      final top = index == last ? box.top : bottom - share.value * scale;
      final from = index == last ? top : top + _gap;
      if (from < bottom) {
        fill.color = tone(index);
        final part = Rect.fromLTRB(box.left, from, box.right, bottom);
        if (index == last && !cut) {
          canvas.drawRRect(
            RRect.fromRectAndCorners(part, topLeft: corner, topRight: corner),
            fill,
          );
        } else {
          canvas.drawRect(part, fill);
        }
      }
      bottom = top;
    }
    if (cut) canvas.restore();
  }

  void _under(
    Canvas canvas,
    Size size,
    StagePage page,
    double offset,
    double shown,
    int? chosen,
  ) {
    final window = page.window;
    final slot = stage.slotOf(window);
    for (final word in words._under(window, slot)) {
      final text = word.bar == chosen ? word.strong : word.plain;
      final x = (word.bar + .5) * slot + offset;
      final before = text.width * word.align;
      _say(
        canvas,
        text,
        Offset(
          rtl ? size.width - x - text.width + before : x - before,
          size.height - 4 - text.height,
        ),
        shown.clamp(0.0, 1.0),
      );
    }
  }

  void _say(Canvas canvas, TextPainter text, Offset at, double opacity) {
    if (opacity <= .004) return;
    if (opacity >= .996) return text.paint(canvas, at);
    canvas.saveLayer(
      at & text.size,
      Paint()..color = Color.fromRGBO(0, 0, 0, opacity),
    );
    text.paint(canvas, at);
    canvas.restore();
  }

  @override
  bool shouldRepaint(ChartPainter old) =>
      stage != old.stage ||
      words != old.words ||
      choice != old.choice ||
      plot != old.plot ||
      room != old.room ||
      bleed != old.bleed ||
      rtl != old.rtl ||
      tones != old.tones ||
      surface != old.surface ||
      ink != old.ink ||
      line != old.line ||
      focus != old.focus;
}
