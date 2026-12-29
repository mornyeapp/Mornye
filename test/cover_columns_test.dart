import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/widgets/cover_columns.dart';

void main() {
  test('a stored number of columns snaps to the nearest step', () {
    expect(coverColumnStep(1), 2);
    expect(coverColumnStep(3), 3);
    expect(coverColumnStep(5), 4);
    expect(coverColumnStep(9), 6);
  });

  test('a phone shows exactly the chosen number of columns', () {
    for (final columns in coverColumnSteps) {
      final look = coverColumnsLook(columns);
      final across = 412 - look.margin * 2;
      final grid = CoverColumnsDelegate(
        columns: columns,
        across: across,
        gap: look.gap,
      );
      final cells = grid.measure(across);
      expect(cells.count, columns);
      expect(
        cells.side * columns + look.gap * (columns - 1),
        closeTo(across, 0.01),
      );
    }
  });

  test('a phone on its side keeps the covers their size', () {
    const upright = CoverColumnsDelegate(columns: 2, across: 380, gap: 12);
    final cells = upright.measure(883);
    expect(cells.count, greaterThan(2));
    expect(cells.side, closeTo(upright.measure(380).side, 30));
  });

  test('a wide page keeps the size of a step, not its number', () {
    for (final columns in coverColumnSteps) {
      final look = coverColumnsLook(columns, wide: true);
      final side = look.side!;
      final grid = CoverColumnsDelegate.sized(side: side, gap: look.gap);
      for (final width in [700.0, 768.0, 1148.0, 1600.0]) {
        final cells = grid.measure(width);
        expect(
          cells.side,
          closeTo(side, side * 0.2),
          reason: '$columns $width',
        );
      }
      expect(
        grid.measure(1600).count,
        greaterThan(grid.measure(700).count),
        reason: '$columns',
      );
    }
  });

  test('smaller covers are never larger than the step before them', () {
    for (final wide in [false, true]) {
      final looks = [
        for (final step in coverColumnSteps) coverColumnsLook(step, wide: wide),
      ];
      for (var i = 1; i < looks.length; i++) {
        expect(looks[i].radius, lessThan(looks[i - 1].radius));
        expect(looks[i].gap, lessThan(looks[i - 1].gap));
      }
      expect(looks.first.named, isTrue);
      expect(looks.last.named, isFalse);
    }
  });
}
