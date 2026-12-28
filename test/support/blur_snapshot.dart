import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

const blurCapture = ValueKey('capture');

bool hasLiveBlur(RenderObject boundary) => boundary.debugLayer!
    .depthFirstIterateChildren()
    .any((layer) => layer is ImageFilterLayer);

Future<Uint8List> blurPixels(WidgetTester tester, double pixelRatio) async =>
    (await tester.runAsync(() async {
      final boundary = tester.renderObject<RenderRepaintBoundary>(
        find.byKey(blurCapture),
      );
      final image = await boundary.toImage(pixelRatio: pixelRatio);
      try {
        return (await image.toByteData(
          format: ui.ImageByteFormat.rawRgba,
        ))!.buffer.asUint8List();
      } finally {
        image.dispose();
      }
    }))!;

/// Both renderers release their image while away. Each verifies its own
/// live frames before and after the surface change.
void testBlurLifecycle({
  required Widget Function() scene,
  required ui.Image? Function(WidgetTester) image,
  required Future<ui.Image> Function(WidgetTester) settleFrames,
}) {
  final binding = TestWidgetsFlutterBinding.ensureInitialized();
  void resume() =>
      binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
  setUp(resume);
  tearDown(resume);

  Future<void> expectIdle(WidgetTester tester) async {
    for (var frame = 0; frame < 3; frame++) {
      binding.scheduleForcedFrame();
      await tester.pump();
      expect(image(tester), isNull);
    }
    expect(binding.hasScheduledFrame, isFalse);
  }

  testWidgets('visible Linux windows reuse the blur across focus changes', (
    tester,
  ) async {
    await tester.pumpWidget(scene());
    final before = await settleFrames(tester);
    binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await tester.pump();
    expect(before.debugDisposed, isFalse);
    expect(image(tester), same(before));
    resume();
    await tester.pump();
    expect(image(tester), same(before));

    binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    expect(before.debugDisposed, isTrue);
    await expectIdle(tester);
    binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await tester.pump();
    final visible = await settleFrames(tester);
    expect(visible, isNot(same(before)));
    expect(visible.debugDisposed, isFalse);
  }, variant: TargetPlatformVariant.only(TargetPlatform.linux));

  for (final state in AppLifecycleState.values) {
    if (state == AppLifecycleState.resumed) continue;
    testWidgets('releases the snapshot while $state and rebuilds on resume', (
      tester,
    ) async {
      await tester.pumpWidget(scene());
      final before = await settleFrames(tester);
      binding.handleAppLifecycleStateChanged(state);
      expect(before.debugDisposed, isTrue);
      await expectIdle(tester);
      resume();
      await tester.pump();
      final after = await settleFrames(tester);
      expect(after, isNot(same(before)));
      expect(after.debugDisposed, isFalse);
    });
  }

  testWidgets('a pending snapshot stops when focus is lost mid-frame', (
    tester,
  ) async {
    binding.addPostFrameCallback((_) {
      binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    });
    await tester.pumpWidget(scene());
    await expectIdle(tester);
    resume();
    await tester.pump();
    await settleFrames(tester);
    await tester.pumpWidget(const SizedBox());
    binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    expect(tester.takeException(), isNull);
  });
}
