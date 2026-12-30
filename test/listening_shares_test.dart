import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/screens/listening_statistics/mornye/chart_stage.dart';
import 'package:mornye/screens/listening_statistics/mornye/listening_shares.dart';
import 'package:mornye/services/listening_chart.dart';

import 'support/listening_desk.dart';
import 'support/listening_year.dart';

const _minute = 60000;

Map<String, Object?> _heard(int day, String song, String artist, int minutes) =>
    {
      'day': '2026-12-$day',
      'track_key': song,
      'title': song,
      'artist': artist,
      'album': 'Album',
      'artwork': null,
      'milliseconds': minutes * _minute,
      'plays': 1,
    };

ListeningShares _week(List<Map<String, Object?>> rows, {List<String?>? kept}) {
  final spans = listeningSpansOf(rows, ListeningWindow.week(listeningToday));
  return kept == null
      ? ListeningShares.of(spans)
      : ListeningShares.of(spans, kept: kept);
}

void main() {
  test('the parts of every bar, the legend and the figure add up', () {
    for (final window in [
      ListeningWindow.week(listeningToday),
      ListeningWindow.thirtyDays(listeningToday),
      ListeningWindow.year(2026),
    ]) {
      final spans = listeningSpansOf(listeningDeskYear(), window);
      final shares = ListeningShares.of(spans);
      expect(shares.time(), spans.chart.summary.milliseconds);
      expect(
        [
          for (var share = 0; share < shareCount; share++)
            shares.of(null)[share],
        ].fold(0, (sum, time) => sum + time),
        shares.time(),
      );
      for (var bar = 0; bar < window.bars; bar++) {
        expect(shares.time(bar: bar), spans.of(bar, bar).milliseconds);
      }
      for (var share = 0; share < shareCount; share++) {
        // The songs under the figure are the ones it was added up from.
        expect(
          shares
              .songs(share: share)
              .fold(0, (sum, song) => sum + song.milliseconds),
          shares.time(share: share),
        );
      }
    }
  });

  test('a song of two artists counts once, for the one heard more', () {
    final shares = _week([
      _heard(21, 'alone', 'Aurora Lane', 30),
      _heard(21, 'together', 'Mira Solen, Aurora Lane', 20),
      _heard(22, 'other', 'Vela Marin', 10),
    ]);
    // Nobody is named for time that is already someone's.
    expect(shares.names, ['Aurora Lane', 'Vela Marin', null]);
    expect(shares.of(null), [50 * _minute, 10 * _minute, 0, 0]);
    expect(shares.isHeard(2), isFalse);
    expect(shares.isHeard(othersShare), isFalse);
    expect(
      [for (final song in shares.songs(share: 0)) song.track.title],
      ['alone', 'together'],
    );
  });

  test('the fourth artist joins the others', () {
    final shares = _week([
      for (final (index, name) in ['A', 'B', 'C', 'D', 'E'].indexed)
        _heard(21, name, name, 50 - index * 5),
    ]);
    expect(shares.names, ['A', 'B', 'C']);
    expect(shares.time(share: othersShare), 65 * _minute);
    expect(
      [for (final song in shares.songs(share: othersShare)) song.track.title],
      ['D', 'E'],
    );
  });

  test('an artist who stays among the three keeps the color', () {
    final rows = [
      _heard(21, 'a', 'A', 30),
      _heard(21, 'b', 'B', 20),
      _heard(21, 'c', 'C', 10),
    ];
    expect(_week(rows).names, ['A', 'B', 'C']);
    expect(_week(rows, kept: ['C', 'X', 'A']).names, ['C', 'B', 'A']);
  });

  group('the chart', () {
    ChartStage stageOf(ListeningWindow window) => ChartStage()
      ..show(ListeningShares.of(listeningSpansOf(listeningDeskYear(), window)))
      ..measure(300, (_) => 20)
      ..finish();

    test('keeps the bars of seven days when it turns into thirty', () {
      final stage = stageOf(ListeningWindow.week(listeningToday));
      final week = [for (var day = 0; day < 7; day++) stage.page!.barAt(day)];
      stage.show(
        ListeningShares.of(
          listeningSpansOf(
            listeningDeskYear(),
            ListeningWindow.thirtyDays(listeningToday),
          ),
        ),
      );
      final month = stage.page!;
      for (final (index, bar) in week.indexed) {
        expect(month.barAt(23 + index), same(bar));
        expect(bar.middle.target, closeTo((23 + index + .5) * 10, .001));
      }
      // The first ones start from no height, where they would have been.
      expect(month.barAt(0).shares.every((share) => share.value == 0), isTrue);
      expect(month.barAt(0).middle.value, lessThan(0));

      final from = week.first.middle.value;
      for (var i = 0; i < 4; i++) {
        stage.advance(.05);
      }
      final moving = week.first.middle.value;
      expect(moving, greaterThan(from));
      expect(moving, lessThan(week.first.middle.target));
      for (var i = 0; i < 100; i++) {
        stage.advance(.05);
      }
      expect(stage.resting, isTrue);
      expect(week.first.middle.value, week.first.middle.target);
    });

    test('fits two windows in one scale while both are seen', () {
      final window = ListeningWindow.week(listeningToday);
      final rows = [_heard(12, 'long', 'A', 300), _heard(21, 'short', 'A', 60)];
      ListeningShares read(ListeningWindow window) =>
          ListeningShares.of(listeningSpansOf(rows, window));
      final stage = ChartStage()
        ..show(read(window))
        ..measure(300, (_) => 20)
        ..finish();
      final alone = stage.top.target;
      stage.bring(-1, read(window.step(-1)));
      expect(stage.top.target, greaterThan(300 * _minute));
      stage.letGo();
      expect(stage.top.target, alone);
    });

    test('a delayed bar starts in the frame that crosses its delay', () {
      final whole = Glide(0)..to(100, wait: .010);
      final split = Glide(0)..to(100, wait: .010);
      whole.step(1 / 60, ChartStage.slow);
      split.step(1 / 120, ChartStage.slow);
      expect(split.value, 0);
      split.step(1 / 120, ChartStage.slow);
      expect(whole.value, greaterThan(0));
      expect(split.value, closeTo(whole.value, .000001));
      expect(split.velocity, closeTo(whole.velocity, .000001));
    });

    test('never passes a bar over its place', () {
      final glide = Glide(0)..to(100);
      var last = 0.0;
      while (!glide.resting) {
        glide.step(1 / 120, ChartStage.slow);
        expect(glide.value, inInclusiveRange(last, 100));
        last = glide.value;
      }
    });
  });
}
