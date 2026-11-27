import 'package:audio_service/audio_service.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/controllers/player_metadata_controller.dart';
import 'package:mornye/l10n/app_localizations.dart';
import 'package:mornye/models/settings.dart';
import 'package:mornye/providers/music_player_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/lyrics_parser.dart';
import 'package:mornye/utils/playback_seek_preview.dart';
import 'package:mornye/widgets/lossless_wave_glyph.dart';
import 'package:mornye/widgets/player_playback_controls.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/empty_lyrics_sidecar.dart';
import 'support/fixed_settings.dart';

void main() {
  Future<void> pumpControls(
    WidgetTester tester, {
    required Map<String, dynamic> file,
    required String mode,
    required bool mornye,
  }) async {
    SharedPreferences.setMockInitialValues({});
    final metadata = PlayerMetadataController(
      sidecar: const EmptyLyricsSidecar(),
      lrcFile: const EmptyLyricsSidecar(),
      readMetadata: (_) async => file,
      parseLyrics: (raw) async => LyricsParser.parse(raw ?? ''),
    );
    addTearDown(metadata.dispose);
    await metadata.load(
      const MediaItem(
        id: 'song',
        title: 'Song',
        extras: {'source': '/music/song'},
      ),
    );
    final preview = PlaybackSeekPreview();
    addTearDown(preview.dispose);
    final theme = mornye ? MornyeTheme.build(Brightness.dark) : AppTheme.dark();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          settingsProvider.overrideWith(
            () => FixedSettingsNotifier(
              AppSettings(libraryQualityLabelMode: mode),
            ),
          ),
          playbackStateProvider.overrideWith((ref) => const Stream.empty()),
        ],
        child: MaterialApp(
          theme: theme,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: PlayerPlaybackControls(
              mediaId: 'song',
              duration: const Duration(minutes: 3),
              seekPreview: preview,
              colorScheme: theme.colorScheme,
              metadata: metadata,
            ),
          ),
        ),
      ),
    );
    await tester.pump();
  }

  const opus = {'format': 'opus', 'sample_rate': 48000, 'bitrate': 375};
  const cd = {'format': 'flac', 'bit_depth': 16, 'sample_rate': 44100};
  const hiRes = {'format': 'flac', 'bit_depth': 24, 'sample_rate': 96000};

  testWidgets('Mornye names a lossless tier in a plate, whatever the label '
      'mode', (tester) async {
    for (final (file, label) in const [
      (cd, 'Lossless'),
      (hiRes, 'Hi-Res Lossless'),
    ]) {
      await pumpControls(
        tester,
        file: file,
        mode: AppSettings.libraryQualityLabelBitDepthOnly,
        mornye: true,
      );
      expect(find.text(label), findsOneWidget, reason: '$file');
      expect(find.textContaining('kHz'), findsNothing);
      final plate = tester.widget<Container>(
        find.ancestor(of: find.text(label), matching: find.byType(Container)),
      );
      final decoration = plate.decoration! as BoxDecoration;
      expect(decoration.color!.a, closeTo(0.10, 0.01));
      expect(decoration.borderRadius, BorderRadius.circular(6));
      // The tier carries the app's own wave, half as wide again as tall.
      expect(
        tester.getSize(find.byType(LosslessWaveGlyph)),
        const Size(16.5, 11),
      );
      await tester.pumpWidget(const SizedBox());
    }
  });

  testWidgets('only a lossless tier in Mornye carries the wave', (
    tester,
  ) async {
    for (final (file, mornye) in const [(opus, true), (hiRes, false)]) {
      await pumpControls(
        tester,
        file: file,
        mode: AppSettings.libraryQualityLabelBitDepthOnly,
        mornye: mornye,
      );
      expect(find.byType(LosslessWaveGlyph), findsNothing, reason: '$file');
      await tester.pumpWidget(const SizedBox());
    }
  });

  test('the wave is one line that starts and ends at rest', () {
    const size = Size(16.5, 11);
    final metric = LosslessWaveGlyph.wave(size, 1.2).computeMetrics().single;
    final start = metric.getTangentForOffset(0)!.position;
    final end = metric.getTangentForOffset(metric.length)!.position;
    expect(start.dy, closeTo(size.height / 2, 0.01));
    expect(end.dy, closeTo(size.height / 2, 0.01));
    // It stays inside its box, round ends included.
    final bounds = LosslessWaveGlyph.wave(size, 1.2).getBounds().inflate(0.6);
    expect(bounds.top, greaterThanOrEqualTo(0));
    expect(bounds.bottom, lessThanOrEqualTo(size.height));
    expect(bounds.left, greaterThanOrEqualTo(0));
    expect(bounds.right, lessThanOrEqualTo(size.width));
  });

  testWidgets('Material keeps a lossless song\'s figures', (tester) async {
    await pumpControls(
      tester,
      file: hiRes,
      mode: AppSettings.libraryQualityLabelBitDepthOnly,
      mornye: false,
    );
    expect(find.text('FLAC  ·  24-bit  ·  96 kHz'), findsOneWidget);
  });

  for (final mornye in [false, true]) {
    testWidgets('the format line keeps its figures (Mornye: $mornye)', (
      tester,
    ) async {
      await pumpControls(
        tester,
        file: opus,
        mode: AppSettings.libraryQualityLabelBitDepthOnly,
        mornye: mornye,
      );
      expect(find.text('OPUS  ·  48 kHz  ·  375 kbps'), findsOneWidget);
    });

    testWidgets('the Simple label mode shortens it (Mornye: $mornye)', (
      tester,
    ) async {
      for (final (file, label) in [
        (opus, 'OPUS'),
        (cd, 'Lossless'),
        (hiRes, mornye ? 'Hi-Res Lossless' : 'Hi-Res'),
        ({'format': 'm4a', 'audio_codec': 'eac3', 'bitrate': 768}, 'Dolby'),
      ]) {
        await pumpControls(
          tester,
          file: file,
          mode: AppSettings.libraryQualityLabelSimple,
          mornye: mornye,
        );
        expect(find.text(label), findsOneWidget, reason: '$file');
        expect(find.textContaining('kHz'), findsNothing);
        expect(find.textContaining('kbps'), findsNothing);
        await tester.pumpWidget(const SizedBox());
      }
    });
  }
}
