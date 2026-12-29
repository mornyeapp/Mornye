import 'dart:math' as math;

import 'package:flutter/foundation.dart' show immutable;
import 'package:mornye/services/listening_rewind.dart';
import 'package:mornye/services/listening_statistics.dart';
import 'package:sqflite/sqflite.dart';

/// A calendar day as a number, so days can be counted without time zones or
/// daylight saving time in the way.
int calendarDay(DateTime date) =>
    DateTime.utc(date.year, date.month, date.day).millisecondsSinceEpoch ~/
    Duration.millisecondsPerDay;

DateTime calendarDate(int day) {
  final date = DateTime.fromMillisecondsSinceEpoch(
    day * Duration.millisecondsPerDay,
    isUtc: true,
  );
  return DateTime(date.year, date.month, date.day);
}

/// What a [ListeningWindow] covers.
enum ListeningSpan { week, thirtyDays, month, year }

/// The stretch of days a listening chart shows, cut into one bar per day, or
/// per month for a year.
@immutable
class ListeningWindow {
  const ListeningWindow._(this.span, this.start, this.end);

  /// The seven days up to [last].
  ListeningWindow.week(DateTime last) : this._days(ListeningSpan.week, 7, last);

  /// The thirty days up to [last].
  ListeningWindow.thirtyDays(DateTime last)
    : this._days(ListeningSpan.thirtyDays, 30, last);

  ListeningWindow._days(ListeningSpan span, int days, DateTime last)
    : this._(
        span,
        DateTime(last.year, last.month, last.day - days + 1),
        DateTime(last.year, last.month, last.day + 1),
      );

  ListeningWindow.month(int year, int month)
    : this._(
        ListeningSpan.month,
        DateTime(year, month),
        DateTime(year, month + 1),
      );

  ListeningWindow.year(int year)
    : this._(ListeningSpan.year, DateTime(year), DateTime(year + 1));

  final ListeningSpan span;

  /// The first day.
  final DateTime start;

  /// The day after the last one.
  final DateTime end;

  bool get byMonth => span == ListeningSpan.year;

  int get days => calendarDay(end) - calendarDay(start);

  int get bars => byMonth ? 12 : days;

  /// The days of one bar.
  ({DateTime start, DateTime end}) bar(int index) => byMonth
      ? (
          start: DateTime(start.year, index + 1),
          end: DateTime(start.year, index + 2),
        )
      : (
          start: DateTime(start.year, start.month, start.day + index),
          end: DateTime(start.year, start.month, start.day + index + 1),
        );

  /// The bar [date] falls in. It is outside the window below 0 and from
  /// [bars] on.
  int barOf(DateTime date) => byMonth
      ? (date.year - start.year) * 12 + date.month - 1
      : calendarDay(date) - calendarDay(start);

  bool contains(DateTime date) => !date.isBefore(start) && date.isBefore(end);

  /// The window [by] of its own lengths later, or earlier below 0.
  ListeningWindow step(int by) => switch (span) {
    ListeningSpan.month => ListeningWindow.month(start.year, start.month + by),
    ListeningSpan.year => ListeningWindow.year(start.year + by),
    _ => ListeningWindow._(
      span,
      DateTime(start.year, start.month, start.day + days * by),
      DateTime(end.year, end.month, end.day + days * by),
    ),
  };

  /// The next window. Seven or thirty days never run past [today].
  ListeningWindow later(DateTime today) {
    final next = step(1);
    final endsToday =
        (span == ListeningSpan.week || span == ListeningSpan.thirtyDays) &&
        next.contains(today);
    return endsToday ? ListeningWindow._days(span, days, today) : next;
  }

  /// What the total is compared with: the window before this one. A month or
  /// a year that is still going on [today] is compared with as many days of
  /// the one before, so its first days do not read as a drop.
  ({DateTime start, DateTime end}) before(DateTime today) {
    final previous = step(-1);
    if (!goesOn(today)) return (start: previous.start, end: previous.end);
    final end = byMonth
        ? DateTime(previous.start.year, today.month, today.day + 1)
        : DateTime(previous.start.year, previous.start.month, today.day + 1);
    return (
      start: previous.start,
      end: end.isAfter(previous.end) ? previous.end : end,
    );
  }

  /// Whether this is a month or a year with days still to come [today].
  bool goesOn(DateTime today) =>
      (span == ListeningSpan.month || byMonth) &&
      contains(today) &&
      calendarDay(today) + 1 < calendarDay(end);

  @override
  bool operator ==(Object other) =>
      other is ListeningWindow &&
      other.span == span &&
      other.start == start &&
      other.end == end;

  @override
  int get hashCode => Object.hash(span, start, end);
}

/// One [window] of the listening record, with what its chart needs.
class ListeningChart {
  ListeningChart({
    required this.window,
    required this.summary,
    this.mostPlayed = const {},
    this.beforeMilliseconds,
    this.firstDay,
    this.hasRewind = false,
  });

  final ListeningWindow window;
  final ListeningSummary summary;

  /// The song heard longest in each bar that has one.
  final Map<int, ListeningTrack> mostPlayed;

  /// The time listened in [ListeningWindow.before], or null when the record
  /// does not reach back that far and a comparison would be unfair.
  final int? beforeMilliseconds;

  /// The first day with music of the whole record, or null when it is empty.
  final DateTime? firstDay;

  /// Whether a recent period has enough music for a Rewind.
  final bool hasRewind;

  /// Time listened by [calendarDay].
  late final Map<int, int> days = {
    for (final MapEntry(:key, :value) in summary.days.entries)
      calendarDay(DateTime.parse(key)): value,
  };

  /// Time listened by bar.
  late final List<int> bars = () {
    final bars = List.filled(window.bars, 0);
    for (final MapEntry(:key, :value) in days.entries) {
      final bar = window.barOf(calendarDate(key));
      if (bar >= 0 && bar < bars.length) bars[bar] += value;
    }
    return bars;
  }();

  late final int longestBar = bars.fold(0, math.max);
}

/// Reads [window] in a few aggregates, as [readListeningSummary] does.
Future<ListeningChart> readListeningChart(
  DatabaseExecutor db,
  ListeningWindow window,
  DateTime today,
) async {
  final summary = await readListeningSummary(db, window.start, window.end);
  final tracks = {
    for (final total in summary.tracks) total.track.key: total.track,
  };
  // A bare column beside MAX() is the one of the row that holds the maximum.
  final topRows = await db.rawQuery(
    '''
    SELECT bar, track_key, MAX(milliseconds) AS milliseconds FROM (
      SELECT ${window.byMonth ? 'substr(day, 1, 7)' : 'day'} AS bar,
        track_key, SUM(milliseconds) AS milliseconds
      FROM listening WHERE day >= ? AND day < ? GROUP BY bar, track_key
    ) GROUP BY bar
  ''',
    [listeningDay(window.start), listeningDay(window.end)],
  );
  final firstRows = await db.rawQuery(
    'SELECT MIN(day) AS day FROM listening WHERE milliseconds > 0',
  );
  final first = firstRows.first['day'] as String?;
  final firstDay = first == null ? null : DateTime.parse(first);
  final before = window.before(today);
  int? beforeMilliseconds;
  if (firstDay != null && !firstDay.isAfter(before.start)) {
    final rows = await db.rawQuery(
      'SELECT COALESCE(SUM(milliseconds), 0) AS milliseconds '
      'FROM listening WHERE day >= ? AND day < ?',
      [listeningDay(before.start), listeningDay(before.end)],
    );
    beforeMilliseconds = rows.first['milliseconds'] as int;
  }
  return ListeningChart(
    window: window,
    summary: summary,
    mostPlayed: {
      for (final row in topRows)
        if (row['milliseconds'] as int > 0)
          window.barOf(
            DateTime.parse(
              window.byMonth ? '${row['bar']}-01' : row['bar'] as String,
            ),
          ): ?tracks[row['track_key']],
    },
    beforeMilliseconds: beforeMilliseconds,
    firstDay: firstDay,
    hasRewind: await listeningRewindHasStory(
      db,
      ListeningRewindRange.of(ListeningRewindPeriod.halfYear, today),
    ),
  );
}
