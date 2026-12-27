import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/models/settings.dart' show StartupTab;
import 'package:mornye/screens/settings/places/pictures/app_pictures.dart';
import 'package:mornye/screens/settings/places/pictures/picture_canvas.dart';
import 'package:mornye/screens/settings/places/pictures/picture_facts.dart';
import 'package:mornye/screens/settings/places/pictures/picture_look.dart';

typedef _Frame = ({
  Rect bar,
  Rect pill,
  Map<IconData, double> icons,
  int labels,
});

// Fixed measurements keep the label boundary independent of installed fonts.
class _Preview extends PictureCanvas {
  _Preview({bool rtl = false, bool still = false}) {
    look = PictureLook(
      scheme: scheme,
      fontFamily: null,
      computer: false,
      tablet: false,
      still: still,
      textDirection: rtl ? TextDirection.rtl : TextDirection.ltr,
    );
    addTearDown(dispose);
  }

  late final _pictures = AppPictures(this);
  final _icons = <IconData, double>{};
  final labelOpacity = <String, double>{};
  double? labelRoom;

  @override
  double widthOf(String text, double size, int weight) =>
      text.length > 10 ? 160 : 48;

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
  }) {
    labelOpacity[text] = wordInk(color).a;
    labelRoom = maxWidth * 15 / size;
    return super.text(
      text,
      x,
      y,
      size,
      weight,
      color,
      centered: centered,
      maxWidth: maxWidth,
    );
  }

  @override
  void glyph(
    IconData icon,
    double x,
    double y,
    double size,
    Color color, {
    double turn = 0,
    bool mirrored = false,
  }) => _icons[icon] = x;

  _Frame draw(double width, {double height = 200, double open = 1}) {
    final recording = TestRecordingCanvas();
    labelRoom = null;
    labelOpacity.clear();
    canvas = recording;
    _icons.clear();
    _pictures.general(Rect.fromLTWH(14, 26, width, height), open);
    final calls = recording.invocations.map((entry) => entry.invocation);
    final boxes = [
      for (final call in calls)
        if (call.memberName == #drawRRect)
          (call.positionalArguments.first as RRect).outerRect,
    ];
    return (
      bar: boxes.first,
      pill: boxes.last,
      icons: Map.of(_icons),
      labels: calls.where((call) => call.memberName == #drawParagraph).length,
    );
  }

  void advance(double seconds) {
    step(seconds, 0);
    _pictures.step(seconds);
  }

  bool get moving => isSettling || _pictures.isSettling;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('the General bar grows continuously past 200 dp', () {
    final preview = _Preview();
    final before = preview.draw(199.9, open: .03);
    final after = preview.draw(200.1, open: .031);
    expect(after.bar.width - before.bar.width, inInclusiveRange(0, .21));
  });

  test('making room for the startup label never snaps the pill or icon', () {
    final preview = _Preview();
    // A 48 dp label first fits at a room width of 318.424... dp.
    final before = preview.draw(318.4, open: .75);
    final after = preview.draw(318.5, open: .751);
    expect(after.pill.width - before.pill.width, closeTo(0, .5));
    expect(after.icons[Icons.home], closeTo(before.icons[Icons.home]!, .5));
  });

  test('the startup label has room for the full word as it appears', () {
    final preview = _Preview();
    for (final width in [280.0, 290.0, 308.0, 318.4, 322.0]) {
      final frame = preview.draw(width, open: .6);
      expect(frame.labels, 1);
      expect(preview.labelRoom, greaterThanOrEqualTo(48));
    }
  });

  for (final rtl in [false, true]) {
    test('the General bar retraces a resized card without lag (rtl $rtl)', () {
      final preview = _Preview(rtl: rtl)
        ..facts = const PictureFacts(startTab: StartupTab.search);
      final tile = preview.draw(194.4, height: 126, open: 0);
      expect(tile.bar.width, closeTo(170.4, .001));
      expect(tile.labels, 0);
      preview.advance(1 / 120);
      final rising = preview.draw(290, height: 184, open: .58);
      preview.advance(1 / 30);
      final head = preview.draw(360, height: 226);
      expect(head.bar.width, 324);
      expect(head.pill.width, closeTo(106.92, .001));
      expect(head.labels, 1);
      preview.advance(1 / 60);
      final falling = preview.draw(290, height: 184, open: .58);
      expect(falling.pill, rising.pill);
      expect(falling.icons, rising.icons);
      expect(preview.moving, isFalse);
    });
  }

  test('a long startup label fits its pill on either side', () {
    const words = PictureWords(home: 'A very long localized tab');
    _Frame bar(bool rtl) => (_Preview(
      rtl: rtl,
    )..facts = const PictureFacts(words: words)).draw(496);
    final left = bar(false);
    final right = bar(true);
    expect(left.pill.width, 126);
    expect(left.labels, 1);
    expect(right.labels, 1);
    expect(right.pill.right, closeTo(right.bar.right - 10, .001));
    for (final icon in left.icons.keys) {
      expect(
        left.icons[icon]! + right.icons[icon]!,
        closeTo(2 * left.bar.center.dx, .001),
      );
    }
  });

  test('changing visible tabs still moves them unless motion is reduced', () {
    const tabs = PictureFacts(
      startTab: StartupTab.radio,
      radioTab: true,
      extensionTab: false,
    );
    final preview = _Preview();
    final before = preview.draw(360);
    preview.facts = tabs;
    final start = preview.draw(360);
    expect(start.pill, before.pill);
    expect(start.icons, before.icons);
    expect(preview.moving, isTrue);
    preview.advance(.05);
    final during = preview.draw(360);
    final still = _Preview(still: true)..draw(360);
    still.facts = tabs;
    final end = still.draw(360);
    expect(still.moving, isFalse);
    expect(
      end.icons.keys,
      unorderedEquals([
        Icons.home,
        Icons.library_music,
        Icons.radio,
        Icons.search,
      ]),
    );
    expect(during.pill.left, inExclusiveRange(start.pill.left, end.pill.left));
    preview.advance(double.infinity);
    final settled = preview.draw(360);
    expect(settled.pill, end.pill);
    expect(settled.icons, end.icons);
    expect(preview.moving, isFalse);
  });

  test('restoring the Radio tab brings its label in with its icon', () {
    // Turning off the Settings tab restores Radio as the startup tab.
    const radio = PictureFacts(startTab: StartupTab.radio, radioTab: true);
    final preview = _Preview()..draw(360);
    preview.facts = radio;
    preview.draw(360);
    var previous = 0.0;
    var largest = 0.0;
    for (var step = 0; step < 90; step++) {
      preview.advance(1 / 120);
      preview.draw(360);
      final opacity = preview.labelOpacity['Radio'] ?? 0;
      if (opacity - previous > largest) largest = opacity - previous;
      previous = opacity;
    }
    expect(previous, 1);
    expect(largest, lessThan(.15));
  });
}
