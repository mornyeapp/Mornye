import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/screens/onboarding/onboarding_motion.dart';
import 'package:mornye/screens/settings/places/pictures/download_pictures.dart';
import 'package:mornye/screens/settings/places/pictures/picture_canvas.dart';
import 'package:mornye/screens/settings/places/pictures/picture_facts.dart';
import 'package:mornye/screens/settings/places/pictures/picture_look.dart';

const _tile = Size(300, 100);

class _Preview extends PictureCanvas {
  _Preview({this.head = const Size(460, 340)}) {
    facts = const PictureFacts(
      downloadsAtOnce: 2,
      files: PictureFiles(
        folders: ['A', 'B', 'C'],
        name: 'D',
        folderCover: true,
      ),
    );
    addTearDown(dispose);
  }

  final Size head;
  late final _pictures = DownloadPictures(this);
  late Rect coverBox;
  double? waveY;
  double alpha = 0;

  @override
  void coverIn(int index, Rect box, {double alpha = 1}) {
    if (index == 0) coverBox = box;
  }

  @override
  void stroke(Path path, double width, Color color) {
    waveY = path.getBounds().center.dy;
    alpha = linePaint(color, width).color.a;
  }

  double _open(double height) =>
      (height - _tile.height) / (head.height - _tile.height);

  void quality(double height) {
    canvas = TestRecordingCanvas();
    waveY = null;
    alpha = 0;
    final open = _open(height);
    final room = Offset.zero & Size.lerp(_tile, head, open)!;
    _pictures.quality(room, open, tile: _tile, head: head);
  }

  Rect firstFile(double height) {
    final recording = TestRecordingCanvas();
    canvas = recording;
    final open = _open(height);
    final room = Offset.zero & Size.lerp(_tile, head, open)!;
    _pictures.files(room, open, tile: _tile, head: head);
    final box = recording.invocations.firstWhere(
      (call) => call.invocation.memberName == #drawRRect,
    );
    final pos = recording.invocations
        .firstWhere((call) => call.invocation.memberName == #translate)
        .invocation
        .positionalArguments;
    return (box.invocation.positionalArguments.first as RRect).outerRect.shift(
      Offset(pos[0] as double, pos[1] as double),
    );
  }
}

class _Tags extends PictureCanvas {
  _Tags() {
    canvas = Canvas(_recorder);
    addTearDown(dispose);
  }

  final _recorder = ui.PictureRecorder();
  final _boxes = <Rect>[];
  late final _pictures = DownloadPictures(this);

  @override
  void box(
    double x,
    double y,
    double width,
    double height,
    double corner,
    Color color,
  ) {
    _boxes.add(
      MatrixUtils.transformRect(
        Matrix4.fromList(canvas.getTransform()),
        Rect.fromLTWH(x, y, width, height),
      ),
    );
  }

  List<Rect> draw(Size size, {double open = 1, Size? head}) {
    _boxes.clear();
    _pictures.tags(Offset.zero & size, open, head: head ?? size);
    return _boxes.toList();
  }

  @override
  void dispose() {
    _recorder.endRecording().dispose();
    super.dispose();
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('the lead download cover grows continuously through 120 dp', () {
    final preview = _Preview()..quality(119.99);
    final before = preview.coverBox;
    preview.quality(120.01);
    expect(preview.coverBox.height, closeTo(before.height, .05));
    expect(preview.coverBox.center.dx, closeTo(before.center.dx, .05));
  });

  test('the download wave fades in through 150 dp', () {
    final preview = _Preview()..quality(149.99);
    final before = preview.alpha;
    preview.quality(150.01);
    expect(preview.alpha, closeTo(before, .01));
    preview.quality(200);
    expect(preview.alpha, greaterThan(.3));
  });

  test('the download covers move continuously through 260 dp', () {
    final preview = _Preview()..quality(259.99);
    final cover = preview.coverBox.center.dy;
    preview.quality(260.01);
    expect(preview.coverBox.center.dy, closeTo(cover, .05));
  });

  test('the download wave moves continuously through 260 dp', () {
    final preview = _Preview()..quality(259.99);
    final wave = preview.waveY!;
    preview.quality(260.01);
    expect(preview.waveY, closeTo(wave, .05));
  });

  test('collapsing the open header fades the wave at its lower edge', () {
    double alphaAt(double height) =>
        (_Preview(head: Size(380, height))..quality(height)).alpha;
    expect(alphaAt(150.01), closeTo(alphaAt(149.99), .01));
    expect(alphaAt(190), 1);
  });

  test('the open header moves smoothly as a tablet scrolls', () {
    final before = _Preview(head: const Size(600, 259.99))..quality(259.99);
    final after = _Preview(head: const Size(600, 260.01))..quality(260.01);
    expect(after.coverBox.center.dy, closeTo(before.coverBox.center.dy, .05));
    expect(after.waveY, closeTo(before.waveY!, .05));
    final row = before.firstFile(259.99);
    expect(after.firstFile(260.01).height, closeTo(row.height, .05));
  });

  for (final height in [120, 260]) {
    test('file rows resize continuously through $height dp', () {
      final preview = _Preview();
      final before = preview.firstFile(height - .01);
      final after = preview.firstFile(height + .01);
      expect(after.height, closeTo(before.height, .05));
    });
  }

  test('the download cover retraces the opening when it reverses', () {
    final preview = _Preview()..quality(180);
    final before = preview.coverBox;
    preview
      ..quality(340)
      ..step(.12, 0)
      ..quality(180);
    expect(preview.coverBox.width, closeTo(before.width, .05));
  });

  test('the file row retraces the opening when it reverses', () {
    final preview = _Preview();
    final before = preview.firstFile(180);
    preview
      ..firstFile(340)
      ..step(.12, 0);
    final after = preview.firstFile(180);
    expect(after.width, closeTo(before.width, .05));
    expect(after.left, closeTo(before.left, .05));
    expect(preview.isSettling, isFalse);
  });

  test('the tile and page retain their resting sizes', () {
    final tile = _Preview()..quality(100);
    expect(tile.coverBox.height, closeTo(82, .01));
    expect(tile.coverBox.center.dy, closeTo(54, .01));
    expect(tile.waveY, isNull);
    expect(tile.firstFile(100).height, closeTo(11, .01));

    final head = _Preview()..quality(340);
    expect(head.coverBox.height, closeTo(112, .01));
    expect(head.coverBox.center.dy, closeTo(115.6, .01));
    expect(head.alpha, 1);
    expect(head.firstFile(340).height, closeTo(46, .01));
  });

  test('changing download count keeps its spring until motion is reduced', () {
    final preview = _Preview(head: const Size(260, 226))
      ..facts = const PictureFacts(downloadsAtOnce: 1)
      ..quality(226);
    expect(preview.coverBox.width, closeTo(101.7, .01));
    expect(preview.coverBox.center.dy, closeTo(226 * .31, .01));
    const end = (260 - 44 - 20) / 3;
    final spring = StageSpring(101.7, stiffness: 200, damping: .85)
      ..target = end;
    preview
      ..facts = const PictureFacts(downloadsAtOnce: 3)
      ..quality(226)
      ..step(.08, 0)
      ..quality(226);
    expect(preview.coverBox.width, closeTo(spring.step(.08), .01));
    preview.look = PictureLook(
      scheme: preview.scheme,
      fontFamily: null,
      computer: false,
      tablet: false,
      still: true,
      textDirection: TextDirection.ltr,
    );
    preview.quality(226);
    expect(preview.coverBox.width, closeTo(end, .01));
  });

  test('a renamed file still grows with its own spring', () {
    const old = PictureFiles(folders: [], name: 'A');
    const renamed = PictureFiles(folders: [], name: 'AAAA');
    final preview = _Preview()..facts = const PictureFacts(files: old);
    final before = preview.firstFile(340);
    preview.facts = const PictureFacts(files: renamed);
    expect(preview.firstFile(340).width, closeTo(before.width, .01));
    preview.step(.08, 0);
    final during = preview.firstFile(340);
    preview.step(1.5, 0);
    final after = preview.firstFile(340);
    final spring = StageSpring(before.width, stiffness: 240, damping: .85)
      ..target = after.width;
    expect(after.width, greaterThan(before.width));
    expect(during.width, closeTo(spring.step(.08), .01));
  });

  for (final (tile, head, edge, at) in const [
    (
      Size(171, 102),
      Size(720, 340),
      'tablet width 560',
      (560 - 171) / (720 - 171),
    ),
    (
      Size(171, 102),
      Size(720, 340),
      'tablet height 260',
      (260 - 102) / (340 - 102),
    ),
    (
      Size(299, 102),
      Size(440, 457.6),
      'landscape height 260',
      (260 - 102) / (457.6 - 102),
    ),
  ]) {
    test('Back from Tags keeps the cover and labels together at $edge', () {
      final preview = _Tags();
      List<Rect> frame(double open) =>
          preview.draw(Size.lerp(tile, head, open)!, open: open, head: head);
      final page = frame(1);
      expect(page.length, greaterThan(1));
      final before = frame(at + .0001);
      final after = frame(at - .0001);
      expect(before.length, page.length);
      expect(after.length, page.length);
      for (final (i, box) in before.indexed) {
        expect((after[i].center - box.center).distance, lessThan(.25));
        expect(after[i].width, closeTo(box.width, .25));
      }
      expect(preview.isSettling, isFalse);
      expect(frame(1), page);
    });
  }

  test('the narrow tablet header carries Tags across 260 dp on scroll', () {
    final preview = _Tags();
    final before = preview.draw(const Size(552, 260.01));
    final after = preview.draw(const Size(552, 259.99));
    for (final i in [0, 1]) {
      expect((after[i].center - before[i].center).distance, lessThan(.25));
      expect(after[i].width, closeTo(before[i].width, .25));
    }
    expect(after[0].overlaps(after[1]), isFalse);
  });

  test('Tags retains the side and stacked covers with motion reduced', () {
    final preview = _Tags();
    preview.look = PictureLook(
      scheme: preview.scheme,
      fontFamily: null,
      computer: false,
      tablet: true,
      still: true,
      textDirection: TextDirection.ltr,
    );
    final side = preview.draw(const Size(720, 340));
    expect(side.first, const Rect.fromLTWH(80, 70, 200, 200));
    expect(side[1].left, greaterThan(side.first.right));
    const size = Size(440, 457.6);
    final stack = preview.draw(size);
    expect(stack.first.center.dx, 220);
    expect(stack.first.center.dy, closeTo(size.height * .33, .01));
    expect(stack[1].top, greaterThan(stack.first.bottom));
    preview.facts = const PictureFacts(writesTags: false);
    expect(preview.draw(size), [stack.first]);
  });
}
