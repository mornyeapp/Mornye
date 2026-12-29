import 'package:material_ui/material_ui.dart';
import 'package:mornye/screens/listening_statistics/desk/desk_bar_stage.dart';
import 'package:mornye/screens/listening_statistics/listening_words.dart';
import 'package:mornye/services/listening_chart.dart';

/// How a label under the bars is written.
enum DeskLabelTone {
  quiet,

  /// A day still to come.
  faint,

  /// Among what is chosen.
  chosen,

  /// The one bar that is kept, on its pill.
  kept,
}

/// The words of the wide chart. Each is laid out once, the first time it is
/// painted.
class DeskBarLabels {
  DeskBarLabels({
    required BuildContext context,
    required this.words,
    required this.slots,
  }) : _style = Theme.of(context).textTheme.labelLarge!,
       _colors = Theme.of(context).colorScheme,
       _scaler = scalerOf(context);

  static TextScaler scalerOf(BuildContext context) =>
      MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 1.5);

  final ListeningWords words;
  final DeskSlots slots;
  final TextStyle _style;
  final ColorScheme _colors;
  final TextScaler _scaler;
  final _names = <(int, DeskLabelTone), TextPainter>{};
  final _times = <int, TextPainter>{};

  ListeningWindow get window => slots.window;

  void dispose() {
    for (final painter in _names.values) {
      painter.dispose();
    }
    for (final painter in _times.values) {
      painter.dispose();
    }
  }

  TextPainter _write(String text, TextStyle style) => TextPainter(
    text: TextSpan(text: text, style: style),
    textDirection: TextDirection.ltr,
    textScaler: _scaler,
    maxLines: 1,
  )..layout();

  bool get _byWeekOrYear => window.byMonth || window.span == ListeningSpan.week;

  /// Whether the name of [bar] always stands under it. Between them, days of
  /// a month are named only while they are chosen.
  bool isFixed(int bar) => switch (window.span) {
    ListeningSpan.month => bar % 7 == 0,
    ListeningSpan.thirtyDays => (window.bars - 1 - bar) % 7 == 0,
    _ => true,
  };

  /// The least distance between two names, or 0 where all of them fit.
  double get room =>
      _byWeekOrYear ? 0 : (slots.wide ? 58 : 26) * _scaler.scale(14) / 14;

  String _text(int bar) {
    final date = window.bar(bar).start;
    final width = slots.bar * 14 / _scaler.scale(14);
    if (window.byMonth) {
      return width > 78
          ? words.format('LLLL', date)
          : width > 28
          ? words.format('LLL', date)
          : _letter(date);
    }
    if (calendarDay(date) == calendarDay(words.today)) {
      return words.l10n.dateToday;
    }
    if (window.span == ListeningSpan.week) {
      return words.format(width > 60 ? 'E d' : 'E', date);
    }
    return slots.wide ? words.format('MMMd', date) : '${date.day}';
  }

  String _letter(DateTime date) {
    final letter = words.format('LLLLL', date);
    // Some languages write a month in one letter as "12月".
    return letter.length > 2 ? '${date.month}' : letter;
  }

  TextPainter name(int bar, DeskLabelTone tone) =>
      _names[(bar, tone)] ??= _write(
        _text(bar),
        _style.copyWith(
          fontSize: 13.5,
          height: 1.2,
          letterSpacing: 0,
          fontWeight: tone == DeskLabelTone.quiet || tone == DeskLabelTone.faint
              ? FontWeight.w500
              : FontWeight.w700,
          color: switch (tone) {
            DeskLabelTone.quiet => _colors.onSurfaceVariant,
            DeskLabelTone.faint => _colors.onSurfaceVariant.withValues(
              alpha: .5,
            ),
            DeskLabelTone.chosen => _colors.onSurface,
            DeskLabelTone.kept => _colors.onSecondaryContainer,
          },
        ),
      );

  TextPainter time(int bar, int milliseconds) => _times[bar] ??= _write(
    words.time(milliseconds),
    _style.copyWith(
      fontSize: 14,
      height: 1.2,
      letterSpacing: 0,
      fontWeight: FontWeight.w600,
      color: _colors.onSurface,
    ),
  );
}
