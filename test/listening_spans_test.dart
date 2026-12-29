import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/screens/listening_statistics/desk/desk_bar_stage.dart';
import 'package:mornye/screens/listening_statistics/desk/desk_choice.dart';
import 'package:mornye/services/listening_chart.dart';
import 'package:mornye/services/listening_spans.dart';

import 'support/listening_desk.dart';
import 'support/listening_year.dart';
import 'support/sqlite_process_database.dart';

void main() {
  test('the reader adds up any run of bars as the database would', () async {
    final database = await SqliteProcessDatabase.open();
    addTearDown(database.close);
    await database.execute('''
      CREATE TABLE listening (
        day TEXT, track_key TEXT, title TEXT, artist TEXT, album TEXT,
        artwork TEXT, milliseconds INTEGER, plays INTEGER
      )
    ''');
    final today = DateTime(2026, 12, 25);
    final rows = [
      listeningRow(DateTime(2026, 11, 30), 9, 40),
      listeningRow(DateTime(2026, 12, 14), 1, 10),
      listeningRow(DateTime(2026, 12, 19), 3, 2),
      listeningRow(DateTime(2026, 12, 20), 1, 5),
      listeningRow(DateTime(2026, 12, 20), 2, 8, plays: 3),
      listeningRow(DateTime(2026, 12, 21), 1, 6, plays: 2),
      listeningRow(DateTime(2026, 12, 25), 2, 7),
    ];
    for (final row in rows) {
      await database.insert('listening', row);
    }
    Future<ListeningSpans> read(ListeningWindow window) async =>
        readListeningSpans(
          database,
          await readListeningChart(database, window, today),
          today,
        );

    final week = await read(ListeningWindow.week(today));
    // Two days in the middle: song 1 leads over both, on neither alone.
    final span = week.of(1, 2);
    expect(span.milliseconds, 19 * 60000);
    expect(span.plays, 6);
    expect(
      [for (final total in span.tracks) (total.track.title, total.plays)],
      [('Song 1', 3), ('Song 2', 3)],
    );
    expect(span.artists, {
      'Copper Fields': 11 * 60000,
      'Halcyon Grid': 8 * 60000,
    });
    expect(span.days.keys, ['2026-12-20', '2026-12-21']);
    expect(week.of(1, 2), same(span));
    expect(week.of(3, 3).tracks, isEmpty);
    expect(week.of(0, 6), same(week.chart.summary));
    // Monday the 14th is the third day of the week before.
    expect(week.before, [0, 0, 10 * 60000, 0, 0, 0, 0]);

    final year = await read(ListeningWindow.year(2026));
    expect(year.of(10, 10).milliseconds, 40 * 60000);
    expect(year.of(11, 11).days, hasLength(5));
    expect(year.before, isNull);
  });

  test('every span agrees with one read on its own', () {
    final rows = listeningDeskYear();
    for (final window in [
      ListeningWindow.week(listeningToday),
      ListeningWindow.year(2026),
      ListeningWindow.month(2026, 7),
    ]) {
      final spans = listeningSpansOf(rows, window);
      for (final (from, to) in [(0, 0), (2, 5), (1, window.bars - 1)]) {
        final expected = listeningBarOf(rows, (
          start: window.bar(from).start,
          end: window.bar(to).end,
        ));
        final span = spans.of(from, to);
        expect(span.milliseconds, expected.milliseconds);
        expect(span.plays, expected.plays);
        expect(span.artists, expected.artists);
        expect(span.days.length, expected.days.length);
        expect(
          {for (final t in span.tracks) t.track.key: t.milliseconds},
          {for (final t in expected.tracks) t.track.key: t.milliseconds},
        );
      }
    }
  });

  group('the choice', () {
    test('shows what is held, kept or pointed at, in that order', () {
      final choice = DeskChoice()..reset(6);
      expect(choice.shown, isNull);
      choice.point(2);
      expect(choice.shown, (from: 2, to: 2));
      choice.keep(5, 3);
      expect(choice.shown, (from: 3, to: 5));
      choice.hold((from: 0, to: 0));
      expect(choice.shown, (from: 0, to: 0));
      choice
        ..hold(null)
        ..letGo();
      expect(choice.shown, (from: 2, to: 2));
    });

    test('moves with the keys, and never past the last day', () {
      final choice = DeskChoice()..reset(4);
      choice.step(-1);
      expect(choice.single, 4);
      choice.step(1);
      expect(choice.single, 4);
      choice
        ..step(-1, widen: true)
        ..step(-1, widen: true);
      expect(choice.kept, (from: 2, to: 4));
      choice
        ..step(1, widen: true)
        ..step(1, widen: true)
        ..step(1, widen: true);
      expect(choice.kept, (from: 4, to: 4));
      choice.point(6);
      expect(choice.pointed, isNull);
    });

    test('tells its listeners only of changes', () {
      var told = 0;
      final choice = DeskChoice()
        ..reset(6)
        ..addListener(() => told++);
      choice
        ..point(3)
        ..point(3)
        ..point(3);
      expect(told, 1);
    });
  });

  group('the bars', () {
    final rows = listeningYear();
    ListeningChart chart(ListeningWindow window) =>
        listeningChartOf(rows, window);
    DeskBarStage stage() => DeskBarStage(width: 1044, edge: 24, plot: 226);

    test('of 30 days pile up on their months and melt into one bar', () {
      final bars = stage()
        ..show(chart(ListeningWindow.thirtyDays(listeningToday)))
        ..finish()
        ..show(chart(ListeningWindow.year(2026)));
      final december = [
        for (final MapEntry(key: day, value: piece) in bars.days.entries)
          if (calendarDate(day).month == 12 && piece.to.height > 0) piece.to,
      ]..sort((a, b) => a.lift.compareTo(b.lift));
      expect(december.length, greaterThan(10));
      for (var i = 1; i < december.length; i++) {
        expect(
          december[i].lift,
          closeTo(december[i - 1].lift + december[i - 1].height, .01),
        );
      }
      expect(
        december.last.lift + december.last.height,
        closeTo(bars.heightOf(11), .01),
      );
      // Without a seam or a corner between them before they become one.
      while (bars.seconds < DeskBarStage.mergeAt - .05) {
        bars.advance(.02);
      }
      expect(bars.seam, 0);
      expect(bars.foot, 0);
      // And exactly over each other.
      for (final day in bars.days.values.where((day) => day.to.height > 0)) {
        expect(bars.at(day).x, closeTo(day.to.x, .01));
      }
      bars.advance(.1);
      expect(bars.days, isEmpty);
      expect(bars.months, hasLength(12));
    });

    test('turn round from where they are in the middle of a motion', () {
      final bars = stage()
        ..show(chart(ListeningWindow.week(listeningToday)))
        ..finish()
        ..show(chart(ListeningWindow.year(2026)))
        ..advance(.3);
      final before = {
        for (final MapEntry(key: day, value: piece) in bars.days.entries)
          day: bars.at(piece),
      };
      bars.show(chart(ListeningWindow.week(listeningToday)));
      for (final MapEntry(key: day, value: piece) in bars.days.entries) {
        if (before[day] case final place?) {
          expect(bars.at(piece).x, closeTo(place.x, .5));
          expect(bars.at(piece).lift, closeTo(place.lift, .5));
        }
      }
      bars.finish();
      expect(bars.days, hasLength(7));
      expect(bars.isResting, isTrue);
    });
  });
}
