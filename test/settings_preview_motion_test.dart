import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/models/home_layout.dart';
import 'package:mornye/models/settings.dart';
import 'package:mornye/theme/app_motion.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/widgets/settings_previews.dart';
import 'package:mornye/widgets/settings_previews_appearance.dart';
import 'package:mornye/widgets/settings_previews_download.dart';
import 'package:mornye/widgets/settings_previews_library.dart';
import 'package:mornye/widgets/settings_previews_lyrics.dart';

void main() {
  testWidgets('reducing motion finishes a moving drawing immediately', (
    tester,
  ) async {
    final theme = AppTheme.light();
    double shown = -1;
    Future<void> draw(double value, {bool reduced = false}) =>
        tester.pumpWidget(
          MaterialApp(
            theme: theme,
            home: MediaQuery(
              data: MediaQueryData(disableAnimations: reduced),
              child: SettingsPreviewMotion<double>(
                value: value,
                lerp: (a, b, t) => a + (b - a) * t,
                builder: (context, level) {
                  shown = level;
                  return const SizedBox();
                },
              ),
            ),
          ),
        );
    await draw(0);
    await draw(1);
    await tester.pump(const Duration(milliseconds: 32));
    expect(shown, inExclusiveRange(0, 1));
    await draw(1, reduced: true);
    expect(shown, 1);
    expect(tester.binding.transientCallbackCount, 0);
    await draw(0, reduced: true);
    expect(shown, 0);
    await draw(0);
    expect(tester.binding.transientCallbackCount, 0);
  });

  testWidgets('only changed settings previews start a spring', (tester) async {
    final theme = AppTheme.light();
    Future<void> rebuild({int count = 1}) => tester.pumpWidget(
      MaterialApp(
        theme: theme,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: SingleChildScrollView(
            child: Column(
              children: [
                for (final drawing in [
                  PlayerCoverPreview(
                    fullScreen: true,
                    size: 1,
                    fade: 'short',
                    whole: false,
                  ),
                  HomePreview(
                    order: [HomeSection.quickPlay],
                    shows: (_) => true,
                  ),
                  StartupTabPreview(
                    tab: StartupTab.home,
                    radio: false,
                    repo: true,
                  ),
                  ConcurrentDownloadsPreview(count: count),
                  MetadataTagPreview(
                    embed: true,
                    coverDimension: 500,
                    coverLabel: '500',
                    tags: [(key: 'year', label: 'Year', on: true)],
                  ),
                ])
                  SettingsPreviewRow(height: 128, child: drawing),
                LockScreenLyricsPreview(
                  on: true,
                  preference: LockScreenLyricsPreference.original,
                  keepTitle: false,
                  notification: false,
                  widget: true,
                ),
                LyricsTranslationPreview(
                  translated: true,
                  romanized: false,
                  synced: false,
                ),
                StorageShareBar(shares: [0.2, 0.3]),
                StorageShareLine(share: 0.2, index: 0),
              ],
            ),
          ),
        ),
      ),
    );

    await rebuild();
    await tester.pumpAndSettle();
    await rebuild();
    expect(tester.binding.transientCallbackCount, 0);
    await rebuild(count: 2);
    expect(tester.binding.transientCallbackCount, 1);

    // A rebuild partway through the trip must not extend its duration.
    final duration = AppMotion.spatial(
      tester.element(find.byType(ConcurrentDownloadsPreview)),
      const AppMotionSpec(Duration.zero, Curves.linear),
    ).duration;
    await tester.pump(duration ~/ 2);
    await rebuild(count: 2);
    expect(tester.binding.transientCallbackCount, 1);
    await tester.pump(duration * 0.6);
    expect(tester.binding.transientCallbackCount, 0);
    await rebuild(count: 2);
    expect(tester.binding.transientCallbackCount, 0);
  });
}
