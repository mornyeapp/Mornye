import 'dart:typed_data';

import 'package:flutter/rendering.dart' show debugOnProfilePaint;
import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/controllers/song_sound_check.dart';
import 'package:mornye/theme/material_motion.dart';
import 'package:mornye/widgets/decorative_phase.dart';
import 'package:mornye/widgets/song_details/fact_tile.dart';
import 'package:mornye/widgets/song_details/sound_picture.dart';

const _wave = SoundPicture(kiloHertz: 44.1, map: null, moves: true);
const _check = SoundPicture(kiloHertz: 44.1, map: null, working: true);
const _beat = TempoDot(bpm: 120, beats: true);
final _result = SoundPicture(
  kiloHertz: 96,
  map: SoundMap(2, 2, Float32List.fromList([1, .3, .5, 1])),
  moves: true,
  watched: true,
  reachLabel: '20 kHz',
);

Widget _page(
  Widget child, {
  bool still = false,
  bool active = true,
  MaterialMotionTier tier = MaterialMotionTier.mid,
}) => MaterialApp(
  home: Builder(
    builder: (context) => MediaQuery(
      data: MediaQuery.of(context).copyWith(disableAnimations: still),
      child: MaterialMotionScope(
        tier: tier,
        child: TickerMode(
          enabled: active,
          child: SingleChildScrollView(
            child: Column(children: [child, const SizedBox(height: 1200)]),
          ),
        ),
      ),
    ),
  ),
);

Finder _painting(Type type) =>
    find.descendant(of: find.byType(type), matching: find.byType(CustomPaint));

void _expectSpectrum(WidgetTester tester) {
  expect(DecorativePhase.debugClockRunning, isFalse);
  expect(tester.binding.transientCallbackCount, 0);
  final paint = _painting(SoundPicture);
  final size = tester.getSize(paint);
  expect(size.height, SoundPicture.drawnHeight);
  final canvas = TestRecordingCanvas();
  tester.widget<CustomPaint>(paint).painter!.paint(canvas, size);
  final calls = canvas.invocations.map((call) => call.invocation.memberName);
  expect(calls, contains(#drawRawPoints));
  expect(calls, isNot(contains(#drawCircle)));
}

void main() {
  tearDown(DecorativePhase.debugResetClock);

  for (final (name, child) in const [
    ('wave', _wave),
    ('running check', _check),
    ('tempo dot', _beat),
  ]) {
    testWidgets('the $name on a song rests while out of sight', (tester) async {
      await tester.pumpWidget(_page(child));
      expect(DecorativePhase.debugClockRunning, isTrue);
      final scroll = tester
          .state<ScrollableState>(find.byType(Scrollable))
          .position;
      scroll.jumpTo(scroll.maxScrollExtent);
      await tester.pump();
      expect(DecorativePhase.debugClockRunning, isFalse);
      scroll.jumpTo(0);
      await tester.pump();
      expect(DecorativePhase.debugClockRunning, isTrue);
      await tester.pumpWidget(_page(child, active: false));
      expect(DecorativePhase.debugClockRunning, isFalse);
      await tester.pumpWidget(_page(child, still: true));
      expect(DecorativePhase.debugClockRunning, isFalse);
      await tester.pumpWidget(_page(child));
      expect(DecorativePhase.debugClockRunning, isTrue);
      await tester.pumpWidget(const SizedBox());
      expect(DecorativePhase.debugClockRunning, isFalse);
    });
  }

  testWidgets('a low tier keeps the sound check and the final spectrum', (
    tester,
  ) async {
    Future<void> show(Widget child) =>
        tester.pumpWidget(_page(child, tier: MaterialMotionTier.low));
    await show(_beat);
    expect(DecorativePhase.debugClockRunning, isFalse);
    await show(_wave);
    expect(DecorativePhase.debugClockRunning, isFalse);
    expect(
      tester.getSize(_painting(SoundPicture)).height,
      SoundPicture.waveHeight,
    );
    await show(_check);
    expect(
      tester.getSize(_painting(SoundPicture)).height,
      SoundPicture.drawnHeight,
    );
    expect(DecorativePhase.debugClockRunning, isFalse);
    await show(_result);
    _expectSpectrum(tester);
  });

  testWidgets('the tempo dot pulses without repainting the facts', (
    tester,
  ) async {
    await tester.pumpWidget(_page(_beat));
    await tester.pump();
    final column = tester.renderObject(find.byType(Column));
    final dot = tester.renderObject(_painting(TempoDot));
    var facts = 0;
    var beats = 0;
    final previous = debugOnProfilePaint;
    debugOnProfilePaint = (object) {
      if (identical(object, column)) facts++;
      if (identical(object, dot)) beats++;
    };
    try {
      for (var i = 0; i < 5; i++) {
        await tester.pump(DecorativePhase.interval);
      }
      expect(beats, 5);
      expect(facts, 0);
      await tester.pumpWidget(_page(const TempoDot(bpm: 120, beats: false)));
      expect(DecorativePhase.debugClockRunning, isFalse);
      expect(beats, 6, reason: 'pause draws the resting dot');
    } finally {
      debugOnProfilePaint = previous;
    }
  });

  testWidgets('the tempo mark stays part of the tappable fact', (tester) async {
    var taps = 0;
    var holds = 0;
    await tester.pumpWidget(
      _page(
        FactTile(
          label: 'Tempo',
          value: '120 BPM',
          trailing: _beat,
          onTap: () => taps++,
          onMenu: (_) => holds++,
        ),
      ),
    );
    final dot = find.byType(TempoDot);
    expect(tester.getSize(dot), const Size.square(24));
    final data = tester.getSemantics(find.byType(FactTile)).getSemanticsData();
    expect(data.hasAction(SemanticsAction.tap), isTrue);
    expect(data.hasAction(SemanticsAction.longPress), isTrue);
    await tester.tap(dot);
    await tester.pump();
    await tester.longPress(dot);
    expect((taps, holds), (1, 1));
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('a check can finish behind another page', (tester) async {
    await tester.pumpWidget(_page(_check));
    expect(DecorativePhase.debugClockRunning, isTrue);
    await tester.pumpWidget(_page(_check, active: false));
    await tester.pumpWidget(_page(_result, active: false));
    await tester.pumpWidget(_page(_result));
    _expectSpectrum(tester);
    await tester.pumpWidget(_page(_check));
    expect(DecorativePhase.debugClockRunning, isTrue);
    await tester.pumpWidget(const SizedBox());
  });

  for (final finish in ['normally', 'with reduced motion', 'off screen']) {
    testWidgets('the checked song finishes its sweep $finish', (tester) async {
      await tester.pumpWidget(_page(_wave));
      await tester.pumpWidget(_page(_result));
      await tester.pump(const Duration(milliseconds: 80));
      expect(DecorativePhase.debugClockRunning, isTrue);
      switch (finish) {
        case 'normally':
          await tester.pump(const Duration(seconds: 2));
        case 'with reduced motion':
          await tester.pumpWidget(_page(_result, still: true));
        case 'off screen':
          final scroll = tester
              .state<ScrollableState>(find.byType(Scrollable))
              .position;
          scroll.jumpTo(scroll.maxScrollExtent);
          await tester.pump();
          expect(DecorativePhase.debugClockRunning, isFalse);
          scroll.jumpTo(0);
      }
      await tester.pump();
      _expectSpectrum(tester);
      await tester.pumpWidget(_page(_result));
      _expectSpectrum(tester);
    });
  }
}
