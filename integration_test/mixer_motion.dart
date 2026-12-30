import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/providers/music_player_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/providers/song_mixer_provider.dart';
import 'package:mornye/providers/song_parts_model_provider.dart';
import 'package:mornye/services/song_parts.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/widgets/song_mixer/mixer_pane.dart';
import 'package:mornye/widgets/song_mixer/mixer_scope.dart';

import '../test/support/fixed_settings.dart';
import 'performance_probe.dart';

class _Installed extends SongPartsModel {
  @override
  SongPartsModelState build() =>
      const SongPartsModelState(fits: true, path: '/fixture');
}

void measureMixerMotion() {
  final binding = PerformanceTestBinding.ensureInitialized();
  for (final mornye in [false, true]) {
    final name = mornye ? 'cupertino' : 'material';
    testWidgets('Four mixer parts in motion ($name)', (tester) async {
      final probe = PerformanceProbe(binding, tester, suite: 'mixer_$name');
      final controller = SongMixerController();
      final theme = mornye
          ? MornyeTheme.build(Brightness.dark)
          : AppTheme.dark();
      var tick = 0;
      final meter = SongPartsMeter(() async {
        tick++;
        return SongPartsReading(
          SongPartsState.ready,
          vocals: .13 + .09 * math.sin(tick / 3),
          drums: tick.isEven ? .16 : .03,
          bass: .15,
          other: .12,
        );
      });
      playbackSongPartsModel.value = '/fixture';
      addTearDown(() {
        controller.dispose();
        meter.dispose();
        playbackSongPartsModel.value = null;
        playbackSongLevels.value = SongLevels.whole;
      });
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            settingsProvider.overrideWith(FixedSettingsNotifier.new),
            playbackPlayingProvider.overrideWithValue(true),
            songPartsModelProvider.overrideWith(_Installed.new),
            songPartsMeterProvider.overrideWithValue(meter),
            songMixerSplitProvider.overrideWithValue(true),
          ],
          child: MaterialApp(
            theme: theme,
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Scaffold(
              body: SongMixerScope(
                controller: controller,
                child: SongMixerShelf(
                  colorScheme: theme.colorScheme,
                  child: const SizedBox.expand(),
                ),
              ),
            ),
          ),
        ),
      );
      await probe.wait(const Duration(milliseconds: 500));
      await probe.measure(
        'unfold',
        () async {
          controller.toggle();
          await probe.wait(const Duration(milliseconds: 1150));
        },
        afterRun: () async {
          controller.close();
          await probe.wait(const Duration(milliseconds: 900));
        },
        continuous: true,
      );

      controller.toggle();
      await probe.wait(const Duration(milliseconds: 1800));
      await probe.measure(
        'meter',
        () => probe.wait(const Duration(milliseconds: 1500)),
        continuous: true,
      );
      final rect = tester
          .getRect(find.byKey(const ValueKey('song-mixer-vocals')))
          .deflate(4);
      await probe.measure('drag', () async {
        Offset at(double level) =>
            Offset(rect.left + level * rect.width, rect.center.dy);
        final finger = await tester.startGesture(at(.85));
        for (var step = 1; step <= 90; step++) {
          await finger.moveTo(at(.55 + .3 * math.cos(step * math.pi / 45)));
          await probe.wait(const Duration(milliseconds: 12));
        }
        await finger.up();
      }, continuous: true);
      expect(playbackSongLevels.value.vocals, closeTo(.85, .03));
      controller.close();
      await probe.wait(const Duration(milliseconds: 1100));
      expect(meter.holds, 0);
      await tester.pumpWidget(const SizedBox.shrink());
      await probe.wait(const Duration(milliseconds: 100));
      await probe.finish(
        metadata: {
          'scope':
              'Four horizontal faders with synthetic meter readings. '
              'No audio decoding or model inference.',
        },
      );
    });
  }
}
