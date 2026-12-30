import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/models/theme_settings.dart';
import 'package:mornye/providers/theme_provider.dart';
import 'package:mornye/screens/settings/accent_color_setting.dart';
import 'package:mornye/theme/dynamic_color_wrapper.dart';
import 'package:mornye/widgets/color_track_slider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'performance_probe.dart';

void main() {
  final binding = PerformanceTestBinding.ensureInitialized();
  testWidgets('Open a custom accent and scrub its live palette', (
    tester,
  ) async {
    final probe = PerformanceProbe(binding, tester, suite: 'accent');
    SharedPreferences.setMockInitialValues({
      kUseDynamicColorKey: false,
      kAccentPaletteKey: AccentPalette.faithful.name,
    });
    final prefs = await SharedPreferences.getInstance();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          initialThemeSettingsProvider.overrideWithValue(
            loadBootstrapThemeSettings(prefs),
          ),
        ],
        child: DynamicColorWrapper(
          builder: (light, dark, mode) => MaterialApp(
            theme: light,
            darkTheme: dark,
            themeMode: mode,
            themeAnimationDuration: const Duration(milliseconds: 250),
            themeAnimationCurve: Easing.standard,
            localizationsDelegates: appLocalizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: const Scaffold(
              body: SafeArea(
                child: SingleChildScrollView(child: AccentColorSetting()),
              ),
            ),
          ),
        ),
      ),
    );
    await probe.wait(const Duration(milliseconds: 500));
    final own = find.byKey(const ValueKey('accent-own'));
    await tester.ensureVisible(own);
    final sliders = find.byType(ColorTrackSlider);
    final reveal = <List<num>>[];
    await probe.measure(
      'first_open',
      () async {
        final finger = await tester.startGesture(tester.getCenter(own));
        await probe.wait(const Duration(milliseconds: 50));
        final clock = Stopwatch()..start();
        Animation<double>? opacity;
        void sample(Duration _) {
          if (!clock.isRunning) return;
          final elapsed = clock.elapsedMicroseconds;
          // Capture the real reveal once. Avoid walking the tree as it moves.
          opacity ??= sliders
              .evaluate()
              .firstOrNull
              ?.findAncestorWidgetOfExactType<FadeTransition>()
              ?.opacity;
          final value = opacity?.value ?? 0.0;
          reveal.add([
            elapsed,
            binding.currentSystemFrameTimeStamp.inMicroseconds,
            value,
          ]);
          if (value < 1) binding.addPostFrameCallback(sample);
        }

        binding.addPostFrameCallback(sample);
        await finger.up();
        await probe.wait(const Duration(milliseconds: 800));
        clock.stop();
      },
      repetitions: 1,
      warmup: () async {},
    );
    expect(sliders, findsNWidgets(3));
    expect(reveal.last.last, 1);
    final timing = {
      'reveal_columns': ['elapsed_us', 'vsync_us', 'opacity'],
      'reveal': reveal,
      'first_motion_us': reveal.firstWhere((row) => row.last > 0).first,
      'half_motion_us': reveal.firstWhere((row) => row.last >= .5).first,
    };
    if (const bool.fromEnvironment('MORNYE_MOTION_OPEN_ONLY')) {
      await tester.pumpWidget(const SizedBox.shrink());
      await probe.finish(metadata: timing);
      return;
    }
    for (final (index, name) in ['hue', 'strength', 'lightness'].indexed) {
      final slider = sliders.at(index);
      await tester.ensureVisible(slider);
      await probe.wait(const Duration(milliseconds: 400));
      final rect = tester.getRect(slider).deflate(8);
      await probe.measure('drag_$name', () async {
        // Exercise many live schemes, including a reversal and the return.
        Offset at(int step) => Offset(
          rect.center.dx + .38 * rect.width * math.cos(step * math.pi / 80),
          rect.center.dy,
        );
        final finger = await tester.startGesture(at(0));
        for (var step = 1; step <= 160; step++) {
          await finger.moveTo(at(step));
          await probe.wait(const Duration(milliseconds: 12));
        }
        await finger.up();
      }, continuous: true);
      expect(tester.widget<ColorTrackSlider>(slider).value, closeTo(.88, .02));
    }
    final saved = prefs.getInt(kSeedColorKey);
    expect(saved, isNotNull);
    expect(saved, isNot(kDefaultSeedColor));
    expect(prefs.getInt(kCustomSeedColorKey), saved);
    await tester.pumpWidget(const SizedBox.shrink());
    await probe.finish(metadata: timing);
  });
}
