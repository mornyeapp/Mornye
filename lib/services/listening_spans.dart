import 'dart:math' as math;

import 'package:mornye/services/listening_chart.dart';
import 'package:mornye/services/listening_statistics.dart';
import 'package:mornye/utils/artist_utils.dart';
import 'package:sqflite/sqflite.dart';

/// The time one song took in one bar of a chart.
typedef ListeningCell = ({
  String key,
  String artist,
  int milliseconds,
  int plays,
});

/// A [chart] that can also answer for any run of its bars, without asking the
/// database again.
class ListeningSpans {
  ListeningSpans({required this.chart, required this.cells, this.before})
    : assert(cells.length == chart.window.bars);

  final ListeningChart chart;

  /// What was heard in each bar.
  final List<List<ListeningCell>> cells;

  /// The time of the same bar of the window before, or null where the record
  /// does not reach back that far.
  final List<int>? before;

  final _summaries = <(int, int), ListeningSummary>{};
  late final _tracks = {
    for (final total in chart.summary.tracks) total.track.key: total.track,
  };
  late final Map<int, String> _dayKeys = {
    for (final key in chart.summary.days.keys)
      calendarDay(DateTime.parse(key)): key,
  };
  final _credits = <String, List<String>>{};

  /// The longest bar of the window before.
  late final int longestBefore = (before ?? const []).fold(0, math.max);

  /// The songs, artists and days of the bars [from] to [to]. Each span is
  /// added up once.
  ListeningSummary of(int from, int to) =>
      _summaries[(from, to)] ??= _add(from, to);

  ListeningSummary _add(int from, int to) {
    if (from == 0 && to == cells.length - 1) return chart.summary;
    final times = <String, int>{};
    final plays = <String, int>{};
    final artists = <String, int>{};
    for (var bar = from; bar <= to; bar++) {
      for (final cell in cells[bar]) {
        final time = cell.milliseconds;
        times[cell.key] = (times[cell.key] ?? 0) + time;
        plays[cell.key] = (plays[cell.key] ?? 0) + cell.plays;
        for (final name in _credits[cell.artist] ??= splitArtistTagValues(
          cell.artist,
        )) {
          artists[name] = (artists[name] ?? 0) + time;
        }
      }
    }
    // The window's own summary knows every song in its bars.
    final tracks = [
      for (final MapEntry(:key, :value) in times.entries)
        ListeningTotal(_tracks[key]!, value, plays[key]!),
    ]..sort((a, b) => b.milliseconds.compareTo(a.milliseconds));
    final window = chart.window;
    final first = calendarDay(window.bar(from).start);
    final end = calendarDay(window.bar(to).end);
    return ListeningSummary(
      milliseconds: times.values.fold(0, (sum, time) => sum + time),
      plays: plays.values.fold(0, (sum, count) => sum + count),
      tracks: tracks,
      artists: artists,
      days: {
        for (var day = first; day < end; day++)
          ?_dayKeys[day]: chart.summary.days[_dayKeys[day]] ?? 0,
      },
    );
  }
}

/// Reads what [chart]'s bars are made of: one row per bar, song and credit,
/// so a year brings its months, not each of its days.
Future<ListeningSpans> readListeningSpans(
  DatabaseExecutor db,
  ListeningChart chart,
  DateTime today,
) async {
  final window = chart.window;
  final bar = window.byMonth ? 'substr(day, 1, 7)' : 'day';
  int barOf(Object? value, ListeningWindow window) =>
      window.barOf(DateTime.parse(window.byMonth ? '$value-01' : '$value'));
  final cells = List.generate(window.bars, (_) => <ListeningCell>[]);
  final rows = await db.rawQuery(
    '''
    SELECT $bar AS bar, track_key, artist, SUM(milliseconds) AS milliseconds,
      SUM(plays) AS plays
    FROM listening WHERE day >= ? AND day < ? GROUP BY bar, track_key, artist
  ''',
    [listeningDay(window.start), listeningDay(window.end)],
  );
  for (final row in rows) {
    cells[barOf(row['bar'], window)].add((
      key: row['track_key'] as String,
      artist: row['artist'] as String,
      milliseconds: row['milliseconds'] as int,
      plays: row['plays'] as int,
    ));
  }
  List<int>? before;
  if (chart.beforeMilliseconds != null) {
    final range = window.before(today);
    final previous = window.step(-1);
    before = List.filled(window.bars, 0);
    for (final row in await db.rawQuery(
      '''
      SELECT $bar AS bar, SUM(milliseconds) AS milliseconds
      FROM listening WHERE day >= ? AND day < ? GROUP BY bar
    ''',
      [listeningDay(range.start), listeningDay(range.end)],
    )) {
      // A month can be shorter than the one before it.
      final at = barOf(row['bar'], previous);
      if (at < before.length) before[at] = row['milliseconds'] as int;
    }
  }
  return ListeningSpans(chart: chart, cells: cells, before: before);
}
