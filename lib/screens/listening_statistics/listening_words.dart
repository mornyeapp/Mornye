import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:intl/intl.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/services/listening_chart.dart';
import 'package:mornye/services/listening_statistics.dart';

/// Listening time as "38 min", "2 h 46 min" or, under a minute, its seconds.
String listeningTime(AppLocalizations l10n, int milliseconds) {
  if (milliseconds >= 1000 && milliseconds < 60000) {
    return l10n.spokenSeconds(milliseconds ~/ 1000);
  }
  final minutes = (milliseconds / 60000).round();
  return minutes < 60
      ? l10n.listeningStatsMinutes(minutes)
      : l10n.listeningStatsHoursMinutes(minutes ~/ 60, minutes % 60);
}

/// What the listening statistics say about their days, in the language of
/// the page and as seen from [today].
class ListeningWords {
  ListeningWords.of(BuildContext context, this.today)
    : l10n = context.l10n,
      _locale = Localizations.localeOf(context).toLanguageTag();

  final AppLocalizations l10n;
  final DateTime today;
  final String _locale;

  static final _formats = <(String, String), DateFormat>{};

  String format(String skeleton, DateTime date) =>
      (_formats[(_locale, skeleton)] ??= DateFormat(
        skeleton,
        _locale,
      )).format(date);

  String time(int milliseconds) => listeningTime(l10n, milliseconds);

  String artist(ListeningTrack track) =>
      track.artist.trim().isEmpty ? l10n.unknownArtist : track.artist;

  /// A bar in words: "Thursday, 24 December", "Today" or "July".
  String bar(ListeningWindow window, int bar, {bool short = false}) {
    final date = window.bar(bar).start;
    if (window.byMonth) return format('LLLL', date);
    if (calendarDay(date) == calendarDay(today)) return l10n.dateToday;
    final year = date.year == today.year ? '' : 'y';
    return format('${year}MMMM${short ? '' : 'EEEE'}d', date);
  }

  /// The bars [from] to [to] in words: a bar's own name, "Tuesday to today",
  /// "9 Dec to 18 Dec" or "March to July".
  String span(ListeningWindow window, int from, int to, {bool short = false}) {
    if (from == to) return bar(window, from, short: short);
    final first = window.bar(from).start;
    final last = window.bar(to).start;
    if (window.byMonth) {
      return l10n.listeningStatsRange(
        format('LLLL', first),
        format('LLLL', last),
      );
    }
    if (window.span == ListeningSpan.week && !short) {
      final weekday = format('EEEE', first);
      return calendarDay(last) == calendarDay(today)
          ? l10n.listeningStatsRangeToday(weekday)
          : l10n.listeningStatsRange(weekday, format('EEEE', last));
    }
    return l10n.listeningStatsRange(
      format('MMMd', first),
      format(last.year == today.year ? 'MMMd' : 'yMMMd', last),
    );
  }

  String window(ListeningWindow window) {
    switch (window.span) {
      case ListeningSpan.month:
        return format('yMMMM', window.start);
      case ListeningSpan.year:
        return window.start.year == today.year
            ? l10n.listeningStatsThisYear
            : '${window.start.year}';
      case ListeningSpan.week || ListeningSpan.thirtyDays:
        if (window.contains(DateTime(today.year, today.month, today.day))) {
          return l10n.listeningStatsLastDays(window.days);
        }
        final last = window.bar(window.bars - 1).start;
        final form = last.year == today.year ? 'MMMd' : 'yMMMd';
        return '${format(form, window.start)} – ${format(form, last)}';
    }
  }

  /// How the window compares with the one before, or null without one.
  String? comparison(ListeningChart chart) {
    final before = chart.beforeMilliseconds;
    if (before == null || before == 0) return null;
    final window = chart.window;
    final change = chart.summary.milliseconds - before;
    if (change.abs() < math.max(60000, before * .02)) {
      return l10n.listeningStatsSame;
    }
    final more = change > 0;
    final time = listeningTime(l10n, change.abs());
    final goesOn = window.goesOn(today);
    return switch (window.span) {
      ListeningSpan.month when goesOn =>
        more
            ? l10n.listeningStatsMoreMonthSoFar(time)
            : l10n.listeningStatsLessMonthSoFar(time),
      ListeningSpan.month =>
        more
            ? l10n.listeningStatsMoreMonth(time)
            : l10n.listeningStatsLessMonth(time),
      ListeningSpan.year when goesOn =>
        more
            ? l10n.listeningStatsMoreYearSoFar(time)
            : l10n.listeningStatsLessYearSoFar(time),
      ListeningSpan.year =>
        more
            ? l10n.listeningStatsMoreYear(time)
            : l10n.listeningStatsLessYear(time),
      _ =>
        more
            ? l10n.listeningStatsMoreDays(time, window.days)
            : l10n.listeningStatsLessDays(time, window.days),
    };
  }

  String totals(ListeningSummary summary) => l10n.listeningStatsTotals(
    summary.plays,
    summary.tracks.length,
    summary.days.length,
  );

  /// The line under the time of a whole window: the comparison, else what
  /// else there is to say about it.
  String details(ListeningChart chart) => chart.summary.milliseconds == 0
      ? l10n.listeningStatsNoMusic
      : comparison(chart) ??
            (chart.firstDay!.isAfter(
                  DateTime(today.year, today.month, today.day - 1),
                )
                ? l10n.listeningStatsFirstDay
                : totals(chart.summary));

  /// The line under the time of a chosen bar or span, led by [song].
  String mostly(ListeningTrack? song) => song == null
      ? l10n.listeningStatsNoMusic
      : l10n.listeningStatsMostly(song.title, artist(song));
}
