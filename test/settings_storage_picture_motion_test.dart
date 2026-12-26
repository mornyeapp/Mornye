import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/screens/onboarding/onboarding_shapes.dart';
import 'package:mornye/screens/settings/places/pictures/app_pictures.dart';
import 'package:mornye/screens/settings/places/pictures/picture_canvas.dart';
import 'package:mornye/screens/settings/places/pictures/picture_facts.dart';
import 'package:mornye/screens/settings/places/pictures/picture_look.dart';

class _Storage extends PictureCanvas {
  _Storage({bool still = false}) {
    look = PictureLook(
      scheme: scheme,
      fontFamily: null,
      computer: false,
      tablet: false,
      still: still,
      textDirection: TextDirection.ltr,
    );
    onGround = scheme.onPrimary;
    addTearDown(dispose);
  }

  late final AppPictures pictures = AppPictures(this);
  final _centers = <Offset>[];
  final words = <String, double>{};
  int sparks = 0;
  double note = 0;

  @override
  void shape(
    SoftOutline outline,
    double x,
    double y,
    double radius,
    Color color, [
    double turn = 0,
  ]) {
    if (outline != SoftShape.cookie9) _centers.add(Offset(x, y));
  }

  @override
  void dot(double x, double y, double radius, Color color) => sparks++;

  @override
  void glyph(
    IconData icon,
    double x,
    double y,
    double size,
    Color color, {
    double turn = 0,
    bool mirrored = false,
  }) => note = y;

  @override
  double text(
    String text,
    double x,
    double y,
    double size,
    int weight,
    Color color, {
    bool centered = false,
    double maxWidth = double.infinity,
  }) => words[text] = y;

  List<Offset> draw(Size size, double open, {Size? tile, Size? head}) {
    _centers.clear();
    words.clear();
    sparks = 0;
    pictures.storage(
      Rect.fromCenter(
        center: Offset.zero,
        width: size.width,
        height: size.height,
      ),
      open,
      tile: tile,
      head: head,
    );
    return List.of(_centers);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  for (final (name, from, to, start, end) in [
    ('height 150', const Size(260, 149.99), const Size(260, 150.01), .7, .7),
    ('half open', const Size(290, 180), const Size(290, 180), .49999, .50001),
    ('aspect 1.3', const Size(259.99, 200), const Size(260.01, 200), .8, .8),
  ]) {
    test('Storage bubbles move continuously at $name', () {
      final preview = _Storage(still: true);
      final before = preview.draw(from, start);
      final after = preview.draw(to, end);
      expect(before, hasLength(4));
      expect(after, hasLength(4));
      final shifts = [
        for (var i = 0; i < before.length; i++) (after[i] - before[i]).distance,
      ];
      expect(shifts, everyElement(lessThan(.2)));
    });
  }

  test('Storage can return along the same path without a settling frame', () {
    final preview = _Storage();
    const tile = Size(176, 106);
    const head = Size(360, 226);
    List<Offset> draw(double open) => preview.draw(
      Size.lerp(tile, head, open)!,
      open,
      tile: tile,
      head: head,
    );
    final start = draw(0);
    // The third bubble sits to the left on the tile, to the right on the page.
    expect(start[2].dx, closeTo(-58, .1));
    final rising = draw(.4);
    final end = draw(1);
    expect(end[2].dx, closeTo(101.84, .1));
    preview.step(.034, 0);
    final falling = draw(.4);
    expect(falling, rising);
    expect(draw(0), start);
    expect(preview.isSettling, isFalse);
  });

  test('resizing a measured Storage picture does not retarget its springs', () {
    final preview = _Storage()
      ..facts = const PictureFacts(
        storage: PictureStorage(
          songs: 8700000000,
          temporary: 570000000,
          analysis: 140000000,
        ),
      );
    const tile = Size(176, 106);
    const head = Size(360, 226);
    for (final open in [0.0, .11, .56, .91, 1.0, .49, .22, 0.0]) {
      final centers = preview.draw(
        Size.lerp(tile, head, open)!,
        open,
        tile: tile,
        head: head,
      );
      expect(centers, hasLength(2));
      expect(preview.isSettling, isFalse);
      expect(preview.sparks, 0);
    }
  });

  test('Storage makes room for the song count and size without a jump', () {
    final preview = _Storage()..facts = const PictureFacts(songCount: 20);
    const small = Size(360, 170.58);
    const large = Size(360, 170.60);
    preview.draw(small, 1);
    final note = preview.note;
    preview.draw(large, 1);
    expect(preview.note, closeTo(note, .05));
    preview.facts = const PictureFacts(storage: PictureStorage(songs: 320));
    preview.draw(small, 1);
    final baseline = preview.words['320 B']!;
    preview.draw(large, 1);
    expect(preview.words['320 B'], closeTo(baseline, .05));
  });

  test('clearing storage still moves the remaining bubbles unless reduced', () {
    const size = Size(360, 226);
    for (final still in [false, true]) {
      final preview = _Storage(still: still)
        ..facts = const PictureFacts(
          storage: PictureStorage(temporary: 12000000, covers: 34000000),
        );
      expect(preview.draw(size, 1), hasLength(2));
      preview.facts = const PictureFacts(
        storage: PictureStorage(covers: 34000000),
      );
      final cleared = preview.draw(size, 1);
      expect(cleared, hasLength(still ? 1 : 2));
      expect(preview.sparks, still ? 0 : 9);
      expect(preview.isSettling, !still);
      preview.pictures.step(.5);
      preview.step(double.infinity, 0);
      expect(preview.draw(size, 1), hasLength(1));
      expect(preview.sparks, 0);
      expect(preview.isSettling, isFalse);
    }
  });
}
