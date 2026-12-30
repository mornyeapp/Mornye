import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/utils/still_drawings.dart';

void main() {
  testWidgets('a still drawing is drawn once and looks the same', (
    tester,
  ) async {
    var drawn = 0;
    void ring(Canvas canvas) {
      drawn++;
      canvas.drawCircle(
        const Offset(50, 50),
        30,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 6
          ..color = const Color(0xff2060ff)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 4),
      );
    }

    Future<List<int>> pixels(void Function(Canvas canvas) paint) async {
      final recorder = ui.PictureRecorder();
      paint(Canvas(recorder));
      final picture = recorder.endRecording();
      final image = await picture.toImage(200, 200);
      final data = await image.toByteData();
      picture.dispose();
      image.dispose();
      return data!.buffer.asUint8List();
    }

    void still(Canvas canvas) => StillDrawings.draw(
      canvas,
      'ring',
      const Rect.fromLTWH(0, 0, 100, 100),
      ring,
      detail: 2,
      at: const Rect.fromLTWH(20, 10, 160, 160),
    );

    await tester.runAsync(() async {
      final live = await pixels(
        (canvas) => ring(
          canvas
            ..translate(20, 10)
            ..scale(1.6),
        ),
      );
      drawn = 0;
      final first = await pixels(still);
      final second = await pixels(still);
      expect(drawn, 1);
      expect(second, first);
      for (var i = 0; i < live.length; i++) {
        expect(first[i], closeTo(live[i], 6));
      }
    });
  });

  testWidgets('only the drawings used last are kept', (tester) async {
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    for (var i = 0; i < 200; i++) {
      StillDrawings.draw(
        canvas,
        i,
        const Rect.fromLTWH(0, 0, 4, 4),
        (canvas) => canvas.drawPaint(Paint()),
        detail: 1,
      );
    }
    recorder.endRecording().dispose();
    await tester.pump();
    expect(StillDrawings.length, lessThan(50));
  });
}
