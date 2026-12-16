import 'dart:ui' as ui;

import 'package:flutter/rendering.dart' show RenderRepaintBoundary;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/widgets/mornye_mix_banner.dart';

Widget _banner({ValueNotifier<double>? drift}) => MaterialApp(
  home: Align(
    alignment: Alignment.topLeft,
    child: MornyeMixBanner(
      seed: mornyeBannerSeed('genre/rock'),
      title: 'Rock Mix',
      eyebrow: 'Made for You',
      subtitle: 'Two artists',
      width: 240,
      drift: drift,
    ),
  ),
);

/// The banner's own layer, which holds its text, and the layer of its color
/// field.
(RenderObject, RenderObject) _layers(WidgetTester tester) {
  final boundaries = find.descendant(
    of: find.byType(MornyeMixBanner),
    matching: find.byType(RepaintBoundary),
  );
  return (
    tester.renderObject(boundaries.at(0)),
    tester.renderObject(boundaries.at(1)),
  );
}

/// The color field's pixels.
Future<List<int>> _field(WidgetTester tester, {Finder? boundaryFinder}) async {
  final boundary = boundaryFinder == null
      ? _layers(tester).$2 as RenderRepaintBoundary
      : tester.renderObject<RenderRepaintBoundary>(boundaryFinder);
  return (await tester.runAsync(() async {
    final image = await boundary.toImage();
    try {
      return (await image.toByteData(
        format: ui.ImageByteFormat.rawRgba,
      ))!.buffer.asUint8List().toList(growable: false);
    } finally {
      image.dispose();
    }
  }))!;
}

void main() {
  testWidgets('a drift repaints the color field, not the text over it', (
    tester,
  ) async {
    final drift = ValueNotifier<double>(0);
    addTearDown(drift.dispose);
    await tester.pumpWidget(_banner(drift: drift));
    // The lockup's picture arrives a frame late.
    await tester.pump(const Duration(seconds: 1));
    final (text, field) = _layers(tester);
    expect(tester.binding.hasScheduledFrame, isFalse);

    drift.value = 0.25;
    expect(tester.binding.hasScheduledFrame, isTrue);
    expect(field.debugNeedsPaint, isTrue);
    expect(text.debugNeedsPaint, isFalse);
    await tester.pump();
    expect(tester.takeException(), isNull);
  });

  testWidgets('a field at rest is the banner as drawn without a drift', (
    tester,
  ) async {
    await tester.pumpWidget(_banner());
    await tester.pump(const Duration(seconds: 1));
    final still = await _field(tester);

    final drift = ValueNotifier<double>(0);
    addTearDown(drift.dispose);
    await tester.pumpWidget(_banner(drift: drift));
    await tester.pump();
    expect(await _field(tester), still);

    drift.value = 0.5;
    await tester.pump();
    expect(await _field(tester), isNot(still));
  });

  testWidgets('the field ends its loop where it began', (tester) async {
    final drift = ValueNotifier<double>(0);
    addTearDown(drift.dispose);
    await tester.pumpWidget(_banner(drift: drift));
    await tester.pump(const Duration(seconds: 1));
    final start = await _field(tester);

    // Folds of two tones, not one flat color.
    final reds = {for (var i = 0; i < start.length; i += 4) start[i]};
    expect(reds.length, greaterThan(40));

    drift.value = 1;
    await tester.pump();
    final end = await _field(tester);
    var furthest = 0;
    for (var i = 0; i < start.length; i++) {
      final gap = (start[i] - end[i]).abs();
      if (gap > furthest) furthest = gap;
    }
    expect(furthest, lessThanOrEqualTo(2));
  });

  testWidgets('without a drift the field is still', (tester) async {
    await tester.pumpWidget(_banner());
    await tester.pump(const Duration(seconds: 1));
    expect(tester.binding.hasScheduledFrame, isFalse);
    expect(find.text('Rock Mix'), findsOneWidget);
    expect(tester.getSize(find.byType(MornyeMixBanner)), const Size(240, 320));
  });

  testWidgets('a resized field matches one painted at its new size', (
    tester,
  ) async {
    const capture = ValueKey('field');
    Widget field(Size size, Key key) => Center(
      child: SizedBox.fromSize(
        key: key,
        size: size,
        child: const RepaintBoundary(
          key: capture,
          child: MornyeBannerField(seed: 7),
        ),
      ),
    );

    const original = ValueKey('original');
    const resized = Size(180, 240);
    await tester.pumpWidget(field(const Size(120, 160), original));
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpWidget(field(resized, original));
    final pixels = await _field(tester, boundaryFinder: find.byKey(capture));
    await tester.pumpWidget(field(resized, const ValueKey('fresh')));
    expect(await _field(tester, boundaryFinder: find.byKey(capture)), pixels);
  });
}
