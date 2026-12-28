import 'package:mornye/services/listening_spans.dart';
import 'package:mornye/services/listening_statistics.dart';
import 'package:mornye/utils/artist_utils.dart';

/// Everyone who is not among a window's three most heard artists.
const int othersShare = 3;

/// The parts of a bar: three artists and the others.
const int shareCount = 4;

/// Who filled the bars of a window. All listening is given out once, so the
/// parts of a bar, the legend and the figure always add up: a song of several
/// artists goes to the one of the three who was heard most, though the list
/// of artists counts it for each of them.
class ListeningShares {
  ListeningShares._(this.spans, this.names, this._slots);

  /// Splits [spans], and lets an artist who stays among the three keep the
  /// place, and with it the color, they have in [kept].
  factory ListeningShares.of(
    ListeningSpans spans, {
    List<String?> kept = const [null, null, null],
  }) {
    final credits = <String, List<String>>{};
    final times = <String, int>{};
    for (final cells in spans.cells) {
      for (final cell in cells) {
        credits[cell.artist] ??= splitArtistTagValues(cell.artist);
        times[cell.artist] = (times[cell.artist] ?? 0) + cell.milliseconds;
      }
    }
    // Each next one is who fills most of what is left. Someone only heard
    // together with the first would get a color and no bar.
    final ranked = <String>[];
    final owners = <String, String>{};
    while (ranked.length < othersShare) {
      final left = <String, int>{};
      for (final MapEntry(key: credit, value: time) in times.entries) {
        if (owners.containsKey(credit) || time <= 0) continue;
        for (final name in credits[credit]!) {
          left[name] = (left[name] ?? 0) + time;
        }
      }
      if (left.isEmpty) break;
      final next = left.entries.reduce(
        (a, b) =>
            b.value > a.value ||
                b.value == a.value && b.key.compareTo(a.key) < 0
            ? b
            : a,
      );
      ranked.add(next.key);
      for (final MapEntry(key: credit, value: names) in credits.entries) {
        if (names.contains(next.key)) {
          owners.putIfAbsent(credit, () => next.key);
        }
      }
    }
    final names = List<String?>.generate(
      othersShare,
      (slot) => ranked.contains(kept[slot]) ? kept[slot] : null,
    );
    for (final name in ranked) {
      if (!names.contains(name)) names[names.indexOf(null)] = name;
    }
    return ListeningShares._(spans, names, {
      for (final credit in credits.keys)
        credit: switch (owners[credit]) {
          null => othersShare,
          final owner => names.indexOf(owner),
        },
    });
  }

  final ListeningSpans spans;

  /// The three artists by their place; null where fewer were heard.
  final List<String?> names;

  /// The share each credit belongs to.
  final Map<String, int> _slots;

  /// Milliseconds of each share in each bar.
  late final List<List<int>> bars = [
    for (final cells in spans.cells)
      () {
        final parts = List.filled(shareCount, 0);
        for (final cell in cells) {
          parts[_slots[cell.artist]!] += cell.milliseconds;
        }
        return parts;
      }(),
  ];

  late final List<int> _whole = [
    for (var share = 0; share < shareCount; share++)
      bars.fold(0, (sum, bar) => sum + bar[share]),
  ];

  /// The shares of [bar], or of the whole window.
  List<int> of(int? bar) => bar == null ? _whole : bars[bar];

  /// The time of [bar], or of all, that [share] took, or everyone.
  int time({int? bar, int? share}) {
    final parts = of(bar);
    return share == null
        ? parts.fold(0, (sum, part) => sum + part)
        : parts[share];
  }

  /// The longest bar, as far as it is filled by [share].
  int peak({int? share}) => bars.fold(0, (most, parts) {
    final time = share == null
        ? parts.fold(0, (sum, part) => sum + part)
        : parts[share];
    return time > most ? time : most;
  });

  bool isHeard(int share) =>
      _whole[share] > 0 && (share == othersShare || names[share] != null);

  final _songs = <(int?, int), List<ListeningTotal>>{};

  /// The songs of [bar], or of all, heard longest first.
  List<ListeningTotal> songs({int? bar, int? share}) {
    if (share == null) {
      return bar == null
          ? spans.chart.summary.tracks
          : spans.of(bar, bar).tracks;
    }
    return _songs[(bar, share)] ??= () {
      final times = <String, int>{};
      final plays = <String, int>{};
      for (final cells in bar == null ? spans.cells : [spans.cells[bar]]) {
        for (final cell in cells) {
          if (_slots[cell.artist] != share) continue;
          times[cell.key] = (times[cell.key] ?? 0) + cell.milliseconds;
          plays[cell.key] = (plays[cell.key] ?? 0) + cell.plays;
        }
      }
      return [
        for (final total in spans.chart.summary.tracks)
          if (times[total.track.key] case final time?)
            ListeningTotal(total.track, time, plays[total.track.key]!),
      ]..sort((a, b) => b.milliseconds.compareTo(a.milliseconds));
    }();
  }

  /// The artists of [bar], or of all, heard longest first.
  List<MapEntry<String, int>> artists({int? bar}) =>
      _artists[bar] ??= summary(bar).artists.entries.toList()
        ..sort((a, b) => b.value.compareTo(a.value));
  final _artists = <int?, List<MapEntry<String, int>>>{};

  ListeningSummary summary(int? bar) =>
      bar == null ? spans.chart.summary : spans.of(bar, bar);
}
