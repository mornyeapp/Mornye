import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/providers/music_recognition_provider.dart';
import 'package:mornye/screens/recognition/mornye/identify_bars.dart';
import 'package:mornye/services/sound_bands.dart';

const _beat = (low: 1.0, middle: .5, high: 0.0);
const _quiet = (low: 0.0, middle: 0.0, high: 0.0);
const _frame = Duration(microseconds: 8333);

class _Input extends MusicRecognitionController {
  @override
  MusicRecognitionState build() =>
      const MusicRecognitionState(phase: RecognitionPhase.listening);

  void hear(List<SoundBand> bands) {
    state = MusicRecognitionState(
      phase: RecognitionPhase.listening,
      bands: bands,
    );
  }
}

class _Bars {
  _Bars(this.tester);

  final WidgetTester tester;
  final input = _Input();

  Future<void> show({
    bool visible = true,
    bool reduced = false,
    RecognitionPhase phase = RecognitionPhase.listening,
  }) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [musicRecognitionProvider.overrideWith(() => input)],
        child: MediaQuery(
          data: MediaQueryData(disableAnimations: reduced),
          child: TickerMode(
            enabled: visible,
            child: Center(
              child: IdentifyBars(size: 50, color: Colors.white, phase: phase),
            ),
          ),
        ),
      ),
    );
  }

  List<double> heights() {
    final canvas = TestRecordingCanvas();
    tester
        .widget<CustomPaint>(find.byType(CustomPaint))
        .painter!
        .paint(canvas, const Size.square(50));
    return [
      for (final call in canvas.invocations)
        if (call.invocation.memberName == #drawRRect)
          (call.invocation.positionalArguments.first as RRect).height,
    ];
  }
}

void main() {
  testWidgets('silent chunks leave the resting bars asleep', (tester) async {
    final bars = _Bars(tester);
    await bars.show();
    bars.input.hear(List.filled(36, _quiet));
    await tester.pump();
    expect(bars.heights(), [10, 10, 10]);
    expect(tester.binding.transientCallbackCount, 0);
  });

  testWidgets('a late frame includes the beats between two quiet samples', (
    tester,
  ) async {
    final bars = _Bars(tester);
    await bars.show();
    bars.input.hear([_quiet, _beat, _quiet]);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 80));
    final late = bars.heights();
    expect(late.first, greaterThan(10));
    await bars.show(visible: false);
    await bars.show();
    bars.input.hear([_quiet, _beat, _quiet]);
    await tester.pump();
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 8));
      if (i < 3) expect(bars.heights(), [10, 10, 10]);
    }
    final regular = bars.heights();
    for (final (index, height) in late.indexed) {
      expect(regular[index], closeTo(height, .001));
    }
  });

  testWidgets('a hidden app drops old levels and can still show a search', (
    tester,
  ) async {
    final bars = _Bars(tester);
    await bars.show();
    bars.input.hear([_beat]);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 48));
    expect(bars.heights().first, greaterThan(10));
    tester.binding
      ..handleAppLifecycleStateChanged(AppLifecycleState.inactive)
      ..handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    bars.input.hear(List.filled(12, _beat));
    await tester.pump(const Duration(seconds: 1));
    tester.binding
      ..handleAppLifecycleStateChanged(AppLifecycleState.inactive)
      ..handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 80));
    expect(bars.heights(), [10, 10, 10]);
    expect(tester.binding.transientCallbackCount, 0);
    await bars.show(phase: RecognitionPhase.processing);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 80));
    expect(bars.heights().first, greaterThan(10));
    await bars.show(reduced: true, phase: RecognitionPhase.processing);
    expect(bars.heights(), [10, 10, 10]);
    expect(tester.binding.transientCallbackCount, 0);
  });

  testWidgets('the first beat moves on the next frame and releases on a gap', (
    tester,
  ) async {
    final bars = _Bars(tester);
    await bars.show();
    bars.input.hear([_beat]);
    await tester.pump();
    await tester.pump(_frame);
    final first = bars.heights();
    expect(first[0], greaterThan(first[1]));
    expect(first[1], greaterThan(10));
    expect(first[2], 10);
    for (var i = 0; i < 24; i++) {
      await tester.pump(const Duration(milliseconds: 75));
    }
    expect(bars.heights(), [10, 10, 10]);
    expect(tester.binding.transientCallbackCount, 0);
  });

  for (final hidden in [true, false]) {
    final pause = hidden ? 'a covered page' : 'reduced motion';
    testWidgets('no samples replay after $pause', (tester) async {
      final bars = _Bars(tester);
      await bars.show();
      bars.input.hear(List.filled(12, _beat));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 48));
      expect(bars.heights().first, greaterThan(10));
      await bars.show(visible: !hidden, reduced: !hidden);
      final still = bars.heights();
      bars.input.hear(List.filled(12, _beat));
      await tester.pump(const Duration(seconds: 1));
      expect(bars.heights(), still);
      expect(tester.binding.transientCallbackCount, 0);
      await bars.show();
      for (var i = 0; i < 15; i++) {
        await tester.pump(const Duration(milliseconds: 80));
      }
      expect(bars.heights(), [10, 10, 10]);
      expect(tester.binding.transientCallbackCount, 0);
      bars.input.hear([_beat]);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 40));
      expect(bars.heights().first, greaterThan(10));
    });
  }
}
