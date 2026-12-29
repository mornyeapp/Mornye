import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/screens/onboarding/onboarding_shapes.dart';
import 'package:mornye/screens/settings/places/pictures/library_pictures.dart';
import 'package:mornye/screens/settings/places/pictures/picture_canvas.dart';

typedef _Cover = ({int index, Offset center});

class _Preview extends PictureCanvas {
  final _covers = <_Cover>[];
  late final _pictures = LibraryPictures(this);

  @override
  void cover(
    int index,
    double x,
    double y,
    double half, {
    double corner = 0,
    double round = 0,
    SoftOutline outline = SoftShape.cookie9,
    double turn = 0,
    CoverBite? bite,
  }) => _covers.add((index: index, center: Offset(x, y)));

  List<_Cover> draw(double height) {
    _covers.clear();
    final open = (height - 126) / 100;
    final width = 360 * (.54 + open * .46);
    _pictures.folders(Rect.fromLTWH(0, 0, width, height), open);
    return List.of(_covers);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  for (final (height, age) in [(144.0, 0.0), (180.0, 600.0)]) {
    test('Library covers stay in place across $height dp after $age s', () {
      final preview = _Preview();
      addTearDown(preview.dispose);
      preview.step(age, 1);
      final before = preview.draw(height - .1);
      final after = preview.draw(height + .1);
      final visible = before.where(
        (c) =>
            c.center.dx > 0 &&
            c.center.dx < 180 &&
            c.center.dy > 0 &&
            c.center.dy < height,
      );
      expect(visible, isNotEmpty);
      for (final cover in visible) {
        final distance = after
            .where((c) => c.index == cover.index)
            .map((c) => (c.center - cover.center).distance)
            .reduce((a, b) => a < b ? a : b);
        expect(distance, lessThan(.8));
      }
      expect(preview.draw(height - .1), before);
    });
  }

  test('Library rows keep their drift while the picture stays open', () {
    final preview = _Preview();
    addTearDown(preview.dispose);
    final before = preview.draw(226);
    preview.step(.5, 1);
    final after = preview.draw(226);
    final directions = <double>{};
    for (final cover in before) {
      if (cover.center.dx < 0 || cover.center.dx > 340) continue;
      final moved = after.singleWhere(
        (c) => c.index == cover.index && c.center.dy == cover.center.dy,
      );
      final dx = moved.center.dx - cover.center.dx;
      expect(dx.abs(), closeTo(3.5, .001));
      directions.add(dx.sign);
    }
    expect(directions, {-1.0, 1.0});
    preview.step(2, 0);
    expect(preview.draw(226), after);
  });
}
