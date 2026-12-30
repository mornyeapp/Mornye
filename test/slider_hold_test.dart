import 'package:audio_service/audio_service.dart';
import 'package:flutter/rendering.dart' show RenderRepaintBoundary;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_3_expressive/material_3_expressive.dart'
    show M3ESlider;
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/models/settings.dart';
import 'package:mornye/providers/music_player_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/android_tv.dart';
import 'package:mornye/utils/playback_seek_preview.dart';
import 'package:mornye/widgets/app_slider.dart';
import 'package:mornye/widgets/playback_seek_slider.dart';
import 'package:mornye/widgets/player_compact_bar.dart';
import 'package:mornye/widgets/settings_percent_slider.dart';
import 'package:mornye/widgets/slider_hold.dart';
import 'package:mornye/widgets/slider_value_header.dart';

const _scale = 3.0;
const _app = Key('app');

/// The composited frame, read back as RGBA pixels in logical coordinates.
class _Frame {
  _Frame(this.bytes, this.width);

  final ByteData bytes;
  final int width;

  Color at(double x, double y) {
    final i = ((y * _scale).round() * width + (x * _scale).round()) * 4;
    return Color.fromARGB(
      bytes.getUint8(i + 3),
      bytes.getUint8(i),
      bytes.getUint8(i + 1),
      bytes.getUint8(i + 2),
    );
  }

  static bool near(Color a, Color b, [int tolerance = 10]) =>
      ((a.r - b.r) * 255).abs() <= tolerance &&
      ((a.g - b.g) * 255).abs() <= tolerance &&
      ((a.b - b.b) * 255).abs() <= tolerance;

  /// The painted height at [x] of the pixels [ink] picks around [centre],
  /// in logical pixels.
  double run(
    double x,
    double centre,
    bool Function(Color) ink, {
    double reach = 22,
  }) {
    double? top;
    double? bottom;
    for (var y = centre - reach; y <= centre + reach; y += 1 / _scale) {
      if (!ink(at(x, y))) continue;
      top ??= y;
      bottom = y + 1 / _scale;
    }
    return top == null ? 0 : bottom! - top;
  }

  /// The painted width of whatever differs from [ground] along row [y]
  /// between [from] and [to].
  double span(double y, double from, double to, Color ground) {
    double? left;
    double? right;
    for (var x = from; x <= to; x += 1 / _scale) {
      if (near(at(x, y), ground, 40)) continue;
      left ??= x;
      right = x + 1 / _scale;
    }
    return left == null ? 0 : right! - left;
  }
}

Future<_Frame> _frame(WidgetTester tester) async {
  final boundary = tester.renderObject<RenderRepaintBoundary>(find.byKey(_app));
  return (await tester.runAsync(() async {
    final image = await boundary.toImage(pixelRatio: _scale);
    final data = await image.toByteData();
    final frame = _Frame(data!, image.width);
    image.dispose();
    return frame;
  }))!;
}

Future<void> _frames(WidgetTester tester, int count) async {
  for (var i = 0; i < count; i++) {
    await tester.pump(const Duration(milliseconds: 16));
  }
}

Future<void> _moveBy(
  WidgetTester tester,
  TestGesture gesture,
  Offset by,
) async {
  for (var i = 0; i < 6; i++) {
    await gesture.moveBy(by / 6);
    await tester.pump(const Duration(milliseconds: 16));
  }
}

List<String> _haptics(WidgetTester tester) {
  final played = <String>[];
  tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
    SystemChannels.platform,
    (call) async {
      if (call.method == 'HapticFeedback.vibrate') {
        played.add(call.arguments as String);
      }
      return null;
    },
  );
  addTearDown(
    () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      null,
    ),
  );
  return played;
}

Future<void> _host(
  WidgetTester tester,
  Widget child, {
  bool mornye = false,
  bool reducedMotion = false,
}) async {
  tester.view.physicalSize = const Size(1080, 2340);
  tester.view.devicePixelRatio = 2.75;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        initialSettingsProvider.overrideWithValue(const AppSettings()),
      ],
      child: RepaintBoundary(
        key: _app,
        child: MaterialApp(
          theme: mornye
              ? MornyeTheme.build(Brightness.light)
              : AppTheme.light(),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(disableAnimations: reducedMotion),
            child: child!,
          ),
          home: Scaffold(body: child),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

/// A real settings row: its value pill above a percent slider.
Widget _percentRow({
  double saved = 0.3,
  bool enabled = true,
  ValueChanged<double>? save,
}) => ListView(
  children: [
    const SizedBox(height: 200),
    SettingsPercentSlider(
      sliderKey: const ValueKey('row-slider'),
      title: 'Level',
      description: 'How much.',
      lowLabel: 'Less',
      highLabel: 'More',
      min: 0,
      max: 1,
      divisions: 100,
      saved: saved,
      enabled: enabled,
      onCommitted: save ?? (_) {},
    ),
    const SizedBox(height: 1200),
  ],
);

/// An inactive part of the track, right of the handle, away from its end dot.
Offset _trackAt(WidgetTester tester, Finder slider, double fraction) {
  final box = tester.getRect(slider);
  return Offset(box.left + box.width * fraction, box.center.dy);
}

void main() {
  tearDown(() => debugAndroidTvOverride = null);

  group('settings sliders', () {
    Finder slider() => find.byKey(const ValueKey('row-slider'));
    Finder value() => find.descendant(
      of: find.byType(SliderValueHeader),
      matching: find.textContaining('%'),
    );

    Future<(double, Color)> look(WidgetTester tester) async {
      final frame = await _frame(tester);
      final track = _trackAt(tester, slider(), 0.85);
      // Inside the slider's band, above the thickest track.
      final ground = frame.at(track.dx, track.dy - 20);
      final pill = tester.getRect(value());
      return (
        frame.run(track.dx, track.dy, (c) => !_Frame.near(c, ground, 6)),
        frame.at(pill.left - 4, pill.center.dy),
      );
    }

    testWidgets('a held slider thickens its track and lights its value '
        'until the finger lifts', (tester) async {
      await _host(tester, _percentRow());
      final colors = Theme.of(tester.element(slider())).colorScheme;
      final (restTrack, restPill) = await look(tester);
      expect(restTrack, closeTo(16, 0.7));
      expect(_Frame.near(restPill, colors.secondaryContainer), isTrue);

      // Down on the handle, a small drag, then the finger rests.
      final gesture = await tester.startGesture(
        _trackAt(tester, slider(), 0.3),
      );
      await _moveBy(tester, gesture, const Offset(30, 0));
      await _moveBy(tester, gesture, const Offset(-30, 0));
      await _frames(tester, 20);
      var (track, pill) = await look(tester);
      expect(track, closeTo(24, 0.7));
      expect(_Frame.near(pill, colors.primary), isTrue);

      // It keeps that look for as long as the finger stays down.
      await _frames(tester, 40);
      (track, pill) = await look(tester);
      expect(track, closeTo(24, 0.7));
      expect(_Frame.near(pill, colors.primary), isTrue);

      await gesture.up();
      await tester.pump(const Duration(milliseconds: 16));
      await tester.pump(const Duration(milliseconds: 64));
      (track, _) = await look(tester);
      expect(track, inExclusiveRange(16.5, 23.5));

      await tester.pumpAndSettle();
      (track, pill) = await look(tester);
      expect(track, restTrack);
      expect(pill, restPill);
    });

    testWidgets('a quick tap saves the touched value once before a frame', (
      tester,
    ) async {
      final saved = <double>[];
      await _host(tester, _percentRow(save: saved.add));
      await tester.tapAt(_trackAt(tester, slider(), 0.8));
      await tester.pumpAndSettle();
      expect(saved, [closeTo(0.8, 0.04)]);
    });

    testWidgets('a quick lift saves the last drag sample once', (tester) async {
      final saved = <double>[];
      await _host(tester, _percentRow(save: saved.add));
      final finger = await tester.startGesture(_trackAt(tester, slider(), 0.3));
      await _moveBy(tester, finger, const Offset(40, 0));
      await _moveBy(tester, finger, const Offset(32, 0));
      await finger.moveTo(_trackAt(tester, slider(), 0.8));
      await finger.up();
      await tester.pumpAndSettle();
      expect(saved, [closeTo(0.8, 0.04)]);
    });

    testWidgets('a hold taken over by dragging stays one change', (
      tester,
    ) async {
      final saved = <double>[];
      await _host(tester, _percentRow(save: saved.add));
      final finger = await tester.startGesture(
        _trackAt(tester, slider(), 0.55),
      );
      await _frames(tester, 12);
      final held = SliderHoldScope.of(tester.element(slider()))!;
      expect(held.value, isTrue);
      await finger.moveBy(const Offset(32, 0));
      await tester.pump();
      expect(held.value, isTrue);
      await _moveBy(tester, finger, const Offset(18, 0));
      expect(saved, isEmpty);
      await finger.moveTo(_trackAt(tester, slider(), 0.8));
      await finger.up();
      await tester.pumpAndSettle();
      expect(saved, [closeTo(0.8, 0.04)]);
    });

    testWidgets('replacing a held slider leaves its header at rest', (
      tester,
    ) async {
      final version = ValueNotifier(1);
      addTearDown(version.dispose);
      await _host(
        tester,
        Center(
          child: SliderHoldScope(
            child: Column(
              children: [
                const SliderValueHeader(title: 'Gain', value: '30%'),
                ValueListenableBuilder(
                  valueListenable: version,
                  builder: (_, key, _) => AppSlider(
                    key: ValueKey(key),
                    value: 0.3,
                    onChanged: (_) {},
                  ),
                ),
              ],
            ),
          ),
        ),
      );
      final track = find.byType(AppSlider);
      final held = SliderHoldScope.of(tester.element(track))!;
      final finger = await tester.startGesture(_trackAt(tester, track, 0.3));
      await _frames(tester, 14);
      expect(held.value, isTrue);
      version.value++;
      await tester.pumpAndSettle();
      expect(held.value, isFalse);
      await finger.up();
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });

    testWidgets('a drag does not rebuild the percentage row hints', (
      tester,
    ) async {
      await _host(tester, _percentRow());
      final label = tester.widget<Text>(find.text('How much.'));
      final low = tester.widget<Text>(find.text('Less'));
      final high = tester.widget<Text>(find.text('More'));
      final format = tester
          .widget<AppSlider>(slider())
          .semanticFormatterCallback!;
      final finger = await tester.startGesture(_trackAt(tester, slider(), 0.3));
      await _moveBy(tester, finger, const Offset(120, 0));
      expect(tester.widget<AppSlider>(slider()).value, greaterThan(0.5));
      expect(tester.widget<Text>(find.text('How much.')), same(label));
      expect(tester.widget<Text>(find.text('Less')), same(low));
      expect(tester.widget<Text>(find.text('More')), same(high));
      expect(
        tester.widget<AppSlider>(slider()).semanticFormatterCallback,
        format,
      );
      await finger.up();
      await tester.pumpAndSettle();
    });

    testWidgets('a key release saves its latest sample without a rebuild', (
      tester,
    ) async {
      final saved = <double>[];
      await _host(tester, _percentRow(save: saved.add));
      await tester.tapAt(_trackAt(tester, slider(), 0.4));
      await tester.pumpAndSettle();
      saved.clear();
      await tester.sendKeyEvent(LogicalKeyboardKey.end);
      await tester.pumpAndSettle();
      expect(saved, [1.0]);
    });

    testWidgets('changing motion during a press does not leave a stuck hold', (
      tester,
    ) async {
      final reduced = ValueNotifier(false);
      addTearDown(reduced.dispose);
      final saved = <double>[];
      await _host(
        tester,
        ValueListenableBuilder(
          valueListenable: reduced,
          builder: (context, still, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(disableAnimations: still),
            child: child!,
          ),
          child: _percentRow(save: saved.add),
        ),
      );
      final held = SliderHoldScope.of(tester.element(slider()))!;
      final finger = await tester.startGesture(_trackAt(tester, slider(), 0.6));
      await _frames(tester, 14);
      expect(held.value, isTrue);
      reduced.value = true;
      await tester.pump();
      expect(saved, isEmpty);
      await finger.up();
      await tester.pumpAndSettle();
      expect(held.value, isFalse);
      expect(saved, [closeTo(0.6, 0.04)]);
      expect(tester.takeException(), isNull);
    });

    for (final wait in [false, true]) {
      testWidgets(
        'disabling a slider clears its hold and draft, waited $wait',
        (tester) async {
          final enabled = ValueNotifier(true);
          addTearDown(enabled.dispose);
          final saved = <double>[];
          await _host(
            tester,
            ValueListenableBuilder(
              valueListenable: enabled,
              builder: (_, on, _) => _percentRow(enabled: on, save: saved.add),
            ),
          );
          final held = SliderHoldScope.of(tester.element(slider()))!;
          final finger = await tester.startGesture(
            _trackAt(tester, slider(), 0.7),
          );
          if (wait) {
            await _frames(tester, 20);
            expect(held.value, isTrue);
            expect(tester.widget<AppSlider>(slider()).value, greaterThan(0.5));
          }
          enabled.value = false;
          await tester.pump();
          await _frames(tester, 24);
          expect(held.value, isFalse);
          expect(tester.widget<AppSlider>(slider()).value, 0.3);
          await finger.up();
          enabled.value = true;
          await tester.pumpAndSettle();
          expect(held.value, isFalse);
          expect(tester.widget<AppSlider>(slider()).value, 0.3);
          expect(saved, isEmpty);
          expect(tester.takeException(), isNull);
        },
      );
    }

    testWidgets('a scroll that takes the finger lets the track go', (
      tester,
    ) async {
      await _host(tester, _percentRow());
      final list = tester.state<ScrollableState>(find.byType(Scrollable));
      final gesture = await tester.startGesture(
        _trackAt(tester, slider(), 0.6),
      );
      // Resting past the press timeout, the slider takes the press.
      await _frames(tester, 20);
      var (track, _) = await look(tester);
      expect(track, closeTo(24, 0.7));

      await _moveBy(tester, gesture, const Offset(0, -120));
      expect(list.position.pixels, greaterThan(40));
      await _frames(tester, 30);
      (track, _) = await look(tester);
      expect(track, closeTo(16, 0.7));
      await gesture.up();
    });

    testWidgets('reduced motion shows the hold on the value at once', (
      tester,
    ) async {
      await _host(tester, _percentRow(), reducedMotion: true);
      expect(find.byType(M3ESlider), findsNothing);
      final colors = Theme.of(tester.element(slider())).colorScheme;
      Future<Color> pill() async {
        final rect = tester.getRect(value());
        return (await _frame(tester)).at(rect.left - 4, rect.center.dy);
      }

      final gesture = await tester.startGesture(
        _trackAt(tester, slider(), 0.3),
      );
      await gesture.moveBy(const Offset(24, 0));
      await tester.pump(const Duration(milliseconds: 16));
      await gesture.moveBy(const Offset(-24, 0));
      await tester.pump(const Duration(milliseconds: 16));
      expect(_Frame.near(await pill(), colors.primary, 2), isTrue);
      await gesture.up();
      await tester.pump(const Duration(milliseconds: 16));
      expect(_Frame.near(await pill(), colors.secondaryContainer, 2), isTrue);
    });

    for (final mornye in [false, true]) {
      testWidgets(
        mornye
            ? 'Mornye keeps its value label still while held'
            : 'the value label changes while held',
        (tester) async {
          var level = 0.2;
          await _host(
            tester,
            StatefulBuilder(
              builder: (context, setState) => Center(
                child: SliderHoldScope(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const SliderValueHeader(title: 'Level', value: 'Fixed'),
                      AppSlider(
                        key: const ValueKey('row-slider'),
                        value: level,
                        onChanged: (v) => setState(() => level = v),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            mornye: mornye,
          );
          final label = tester.getRect(find.text('Fixed')).inflate(8);
          Future<List<Color>> painted() async {
            final frame = await _frame(tester);
            return [
              for (var y = label.top; y < label.bottom; y += 1)
                for (var x = label.left; x < label.right; x += 1)
                  frame.at(x, y),
            ];
          }

          final rest = await painted();
          final gesture = await tester.startGesture(
            _trackAt(tester, slider(), 0.2),
          );
          await _moveBy(tester, gesture, const Offset(30, 0));
          await _frames(tester, 20);
          if (mornye) {
            expect(await painted(), rest);
          } else {
            expect(await painted(), isNot(rest));
          }
          await gesture.up();
          await tester.pumpAndSettle();
          expect(await painted(), rest);
        },
      );
    }
  });

  group('detents', () {
    Widget centered(ValueChanged<double> changed, double value) => Center(
      child: SizedBox(
        width: 300,
        child: AppSlider(
          key: const ValueKey('centered'),
          value: value,
          min: -1,
          max: 1,
          centered: true,
          onChanged: changed,
        ),
      ),
    );

    testWidgets('a drag across the middle ticks once each way; a tap '
        'across it does not', (tester) async {
      final played = _haptics(tester);
      var value = -0.5;
      await _host(
        tester,
        StatefulBuilder(
          builder: (context, setState) =>
              centered((v) => setState(() => value = v), value),
        ),
      );
      final slider = find.byKey(const ValueKey('centered'));
      final box = tester.getRect(slider);
      final gesture = await tester.startGesture(_trackAt(tester, slider, 0.25));
      await _moveBy(tester, gesture, Offset(box.width * 0.4, 0));
      expect(value, greaterThan(0));
      expect(played, ['HapticFeedbackType.selectionClick']);
      await _moveBy(tester, gesture, Offset(-box.width * 0.4, 0));
      expect(value, lessThan(0));
      expect(played, hasLength(2));
      await gesture.up();
      await tester.pumpAndSettle();

      await tester.tapAt(_trackAt(tester, slider, 0.9));
      await tester.pumpAndSettle();
      expect(value, greaterThan(0));
      expect(played, hasLength(2));
    });

    testWidgets('a speed slider ticks as a drag lands on normal speed', (
      tester,
    ) async {
      final played = _haptics(tester);
      var value = 0.75;
      await _host(
        tester,
        StatefulBuilder(
          builder: (context, setState) => Center(
            child: SizedBox(
              width: 300,
              child: AppSlider(
                key: const ValueKey('speed'),
                value: value,
                min: 0.5,
                max: 2,
                divisions: 30,
                detent: 1,
                onChanged: (v) => setState(() => value = v),
              ),
            ),
          ),
        ),
      );
      final slider = find.byKey(const ValueKey('speed'));
      final box = tester.getRect(slider);
      final gesture = await tester.startGesture(
        _trackAt(tester, slider, 0.25 / 1.5),
      );
      // From 0.75x to 1.0x, a sixth of the track.
      await _moveBy(tester, gesture, Offset(box.width / 6, 0));
      expect(value, closeTo(1, 0.051));
      expect(played, ['HapticFeedbackType.selectionClick']);
      await gesture.up();
      await tester.pumpAndSettle();
    });
  });

  group('seek bar', () {
    Future<void> seekHost(WidgetTester tester, {bool reducedMotion = false}) =>
        _host(
          tester,
          Center(
            child: PlaybackSeekSlider(
              key: const ValueKey('seek'),
              position: const Duration(seconds: 30),
              duration: const Duration(seconds: 100),
              onSeek: (_) async {},
            ),
          ),
          reducedMotion: reducedMotion,
        );

    Finder seek() => find.byKey(const ValueKey('seek'));

    /// The track's height right of the handle and the handle's height.
    Future<(double, double)> look(WidgetTester tester, double handleAt) async {
      final frame = await _frame(tester);
      final primary = Theme.of(tester.element(seek())).colorScheme.primary;
      final track = _trackAt(tester, seek(), 0.8);
      final ground = frame.at(track.dx, track.dy - 20);
      final box = tester.getRect(seek());
      // The tallest primary column near where the handle should be.
      var handle = 0.0;
      final guess = box.left + box.width * handleAt;
      for (var x = guess - 30; x <= guess + 30; x += 1 / _scale) {
        final height = frame.run(
          x,
          track.dy,
          (c) => _Frame.near(c, primary, 40),
        );
        if (height > handle) handle = height;
      }
      return (
        frame.run(track.dx, track.dy, (c) => !_Frame.near(c, ground, 6)),
        handle,
      );
    }

    testWidgets('scrubbing doubles the track and grows the handle until the '
        'finger lifts', (tester) async {
      await seekHost(tester);
      final (restTrack, restHandle) = await look(tester, 0.3);
      expect(restTrack, closeTo(4, 0.7));
      expect(restHandle, closeTo(24, 0.7));

      final box = tester.getRect(seek());
      final gesture = await tester.startGesture(_trackAt(tester, seek(), 0.3));
      await _moveBy(tester, gesture, Offset(box.width * 0.2, 0));
      await _moveBy(tester, gesture, Offset(-box.width * 0.2, 0));
      await _frames(tester, 20);
      var (track, handle) = await look(tester, 0.3);
      expect(track, closeTo(8, 0.7));
      expect(handle, closeTo(32, 0.7));

      await _frames(tester, 40);
      (track, handle) = await look(tester, 0.3);
      expect(track, closeTo(8, 0.7));
      expect(handle, closeTo(32, 0.7));

      await gesture.up();
      await tester.pumpAndSettle();
      (track, handle) = await look(tester, 0.3);
      expect(track, restTrack);
      expect(handle, restHandle);
    });

    testWidgets('reduced motion thickens the track at once', (tester) async {
      await seekHost(tester, reducedMotion: true);
      final box = tester.getRect(seek());
      final gesture = await tester.startGesture(_trackAt(tester, seek(), 0.3));
      await gesture.moveBy(Offset(box.width * 0.1, 0));
      await tester.pump(const Duration(milliseconds: 16));
      await gesture.moveBy(Offset(-box.width * 0.1, 0));
      await tester.pump(const Duration(milliseconds: 16));
      final (track, _) = await look(tester, 0.3);
      expect(track, closeTo(8, 0.4));
      await gesture.up();
      await tester.pump(const Duration(milliseconds: 16));
      final (after, _) = await look(tester, 0.3);
      expect(after, closeTo(4, 0.4));
    });

    testWidgets('a television keeps the track still', (tester) async {
      debugAndroidTvOverride = true;
      await seekHost(tester);
      final box = tester.getRect(seek());
      final gesture = await tester.startGesture(_trackAt(tester, seek(), 0.3));
      await _moveBy(tester, gesture, Offset(box.width * 0.2, 0));
      await _moveBy(tester, gesture, Offset(-box.width * 0.2, 0));
      await _frames(tester, 20);
      final (track, handle) = await look(tester, 0.3);
      expect(track, closeTo(4, 0.7));
      expect(handle, closeTo(24, 0.7));
      await gesture.up();
      await tester.pumpAndSettle();
    });

    testWidgets('the compact player\'s times grow in the primary colour '
        'while scrubbing', (tester) async {
      final preview = PlaybackSeekPreview();
      addTearDown(preview.dispose);
      final theme = AppTheme.light();
      tester.view.physicalSize = const Size(1080, 2340);
      tester.view.devicePixelRatio = 2.75;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            initialSettingsProvider.overrideWithValue(const AppSettings()),
            playbackPlayingProvider.overrideWith((ref) => false),
            playbackLoadingProvider.overrideWith((ref) => false),
            playbackPositionProvider.overrideWith(
              (ref) => const Duration(seconds: 30),
            ),
            musicPlayerControllerProvider.overrideWithValue(_Player()),
          ],
          child: RepaintBoundary(
            key: _app,
            child: MaterialApp(
              theme: theme,
              locale: const Locale('en'),
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              home: Scaffold(
                body: Align(
                  alignment: Alignment.bottomCenter,
                  child: PlayerCompactBar(
                    mediaItem: const MediaItem(
                      id: 'song',
                      title: 'Song',
                      artist: 'Artist',
                      duration: Duration(minutes: 2),
                    ),
                    seekPreview: preview,
                    colorScheme: theme.colorScheme,
                    onOpenQueue: () {},
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final colors = theme.colorScheme;
      final total = find.text('2:00');

      Future<(double, bool)> look() async {
        final frame = await _frame(tester);
        final rect = tester.getRect(total);
        final ground = frame.at(rect.left - 16, rect.top - 6);
        final y = rect.center.dy;
        final width = frame.span(y, rect.left - 12, rect.right + 2, ground);
        var primary = false;
        for (var x = rect.left - 12; x < rect.right && !primary; x += 0.34) {
          for (var dy = -3.0; dy <= 3 && !primary; dy += 0.34) {
            primary = _Frame.near(frame.at(x, y + dy), colors.primary, 30);
          }
        }
        return (width, primary);
      }

      final (restWidth, restPrimary) = await look();
      expect(restPrimary, isFalse);

      final slider = find.byType(PlaybackSeekSlider);
      final box = tester.getRect(slider);
      final gesture = await tester.startGesture(_trackAt(tester, slider, 0.25));
      await _moveBy(tester, gesture, Offset(box.width * 0.2, 0));
      await _frames(tester, 20);
      final (width, primary) = await look();
      expect(width, closeTo(restWidth * 1.2, restWidth * 0.08));
      expect(primary, isTrue);

      await gesture.up();
      await tester.pumpAndSettle();
      final (after, afterPrimary) = await look();
      expect(after, restWidth);
      expect(afterPrimary, isFalse);
    });
  });
}

class _Player extends MusicPlayerController {
  @override
  Future<void> seek(Duration position) async {}
}
