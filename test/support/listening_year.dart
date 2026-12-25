import 'package:mornye/services/listening_chart.dart';
import 'package:mornye/services/listening_rewind.dart';
import 'package:mornye/services/listening_statistics.dart';

/// The day the records below end on.
final listeningToday = DateTime(2026, 12, 25, 15);

const _artists = [
  'Aurora Lane',
  'Copper Fields',
  'Halcyon Grid',
  'Juniper Hollow',
  'Mira Solen',
  'Northern Parade',
  'Sunday Atlas',
  'The Lantern Club',
  'Vela Marin',
];

/// A row of the listening table.
Map<String, Object?> listeningRow(
  DateTime day,
  int song,
  int minutes, {
  int plays = 1,
  String? artwork,
}) => {
  'day': listeningDay(day),
  'track_key': '/music/$song.flac',
  'title': 'Song $song',
  'artist': _artists[song % _artists.length],
  'album': 'Album ${song % 5}',
  'artwork': artwork,
  'milliseconds': minutes * 60000,
  'plays': plays,
};

/// A year of music up to [listeningToday], a few songs on most days.
List<Map<String, Object?>> listeningYear({List<String> covers = const []}) {
  var seed = 9;
  int next(int below) => (seed = seed * 48271 % 2147483647) % below;
  return [
    for (
      var day = DateTime(2026);
      !day.isAfter(listeningToday);
      day = DateTime(day.year, day.month, day.day + 1)
    )
      if (next(100) < 86)
        for (final song in {for (var i = 0; i < 5; i++) next(18)})
          listeningRow(
            day,
            song,
            4 + next(18) + (day.month == 7 ? 14 : day.month),
            plays: 1 + next(4),
            artwork: covers.isEmpty ? null : covers[song % covers.length],
          ),
  ];
}

/// The Rewind the app's reader makes of [rows], without a database.
ListeningRewind rewindOf(
  List<Map<String, Object?>> rows,
  ListeningRewindPeriod period,
) {
  final range = ListeningRewindRange.of(period, listeningToday);
  final heard = [
    for (final row in rows)
      if (DateTime.parse(row['day']! as String) case final day
          when !day.isBefore(range.start) && day.isBefore(range.end))
        row,
  ];
  final summary = ListeningSummary.fromRows(heard);
  final months = <int, Map<String, int>>{};
  final dates = <String, Set<DateTime>>{};
  Map<String, Object?>? most;
  for (final row in heard) {
    final day = DateTime.parse(row['day']! as String);
    final artist = row['artist']! as String;
    final month = months[day.month] ??= {};
    month[artist] = (month[artist] ?? 0) + (row['milliseconds']! as int);
    (dates[artist] ??= {}).add(day);
    if (most == null || (row['plays']! as int) > (most['plays']! as int)) {
      most = row;
    }
  }
  String top(Map<String, int> times) =>
      times.entries.reduce((a, b) => b.value > a.value ? b : a).key;
  final loyal = dates.isEmpty
      ? null
      : dates.entries
            .reduce((a, b) => b.value.length > a.value.length ? b : a)
            .key;
  return ListeningRewind.compute(
    range: range,
    summary: summary,
    previousMilliseconds: (summary.milliseconds * .86).round(),
    newArtistNames: {
      'Copper Fields',
      'Mira Solen',
      'Vela Marin',
      'Halcyon Grid',
    },
    replay: most == null
        ? null
        : ListeningReplay(
            ListeningTrack.fromRow(most),
            DateTime.parse(most['day']! as String),
            most['plays']! as int,
          ),
    year: period != ListeningRewindPeriod.year || heard.isEmpty
        ? null
        : ListeningYearDetails(
            monthlyTopArtists: {
              for (final entry in months.entries) entry.key: top(entry.value),
            },
            loyalArtist: loyal,
            loyalArtistDates: dates[loyal] ?? const {},
            firstPlay: ListeningFirstPlay(
              ListeningTrack.fromRow(heard.first),
              DateTime.parse(heard.first['day']! as String),
            ),
          ),
  );
}

/// What the app's reader makes of [rows], without a database.
ListeningChart listeningChartOf(
  List<Map<String, Object?>> rows,
  ListeningWindow window, {
  bool hasRewind = true,
}) {
  List<Map<String, Object?>> within(DateTime start, DateTime end) => [
    for (final row in rows)
      if (DateTime.parse(row['day']! as String) case final day
          when !day.isBefore(start) && day.isBefore(end))
        row,
  ];
  final days = [for (final row in rows) row['day']! as String]..sort();
  final first = days.isEmpty ? null : DateTime.parse(days.first);
  final before = window.before(listeningToday);
  return ListeningChart(
    window: window,
    summary: ListeningSummary.fromRows(within(window.start, window.end)),
    mostPlayed: {
      for (var bar = 0; bar < window.bars; bar++)
        bar: ?ListeningSummary.fromRows(
          within(window.bar(bar).start, window.bar(bar).end),
        ).tracks.firstOrNull?.track,
    },
    beforeMilliseconds: first == null || first.isAfter(before.start)
        ? null
        : ListeningSummary.fromRows(
            within(before.start, before.end),
          ).milliseconds,
    firstDay: first,
    hasRewind: hasRewind && rows.isNotEmpty,
  );
}

/// The songs and artists of one bar.
ListeningSummary listeningBarOf(
  List<Map<String, Object?>> rows,
  ({DateTime start, DateTime end}) bar,
) => ListeningSummary.fromRows([
  for (final row in rows)
    if (DateTime.parse(row['day']! as String) case final day
        when !day.isBefore(bar.start) && day.isBefore(bar.end))
      row,
]);
