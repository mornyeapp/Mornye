import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/models/theme_settings.dart';
import 'package:mornye/providers/runtime_profile_provider.dart';
import 'package:mornye/providers/song_lyrics_offset_provider.dart';
import 'package:mornye/providers/theme_provider.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/lyrics_parser.dart';
import 'package:mornye/widgets/app_slider.dart';
import 'package:mornye/widgets/lyric_blur.dart';
import 'package:mornye/widgets/lyrics_size_setting.dart';
import 'package:mornye/widgets/lyrics_text_scale.dart';
import 'package:mornye/widgets/player_lyrics.dart';

import 'support/tooltip_finder.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('lyric scaling respects accessibility and validates stored bounds', () {
    const scale = LyricsTextScaler(TextScaler.linear(1.5), 1.2);
    expect(scale.scale(20), 36);
    expect(normalizeLyricsTextScale(double.nan), 1);
    expect(normalizeLyricsTextScale(20), 1.4);
    expect(normalizeLyricsTextScale(0), 0.8);
    final settings = const ThemeSettings().copyWith(lyricsTextScale: 1.3);
    expect(ThemeSettings.fromJson(settings.toJson()), settings);
  });

  testWidgets('lyrics on the screen follow a change of the system text size', (
    tester,
  ) async {
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await tester.pumpWidget(
      const ProviderScope(
        child: MaterialApp(
          home: LyricsTextScale(
            child: Center(child: Text('A line', key: ValueKey('line'))),
          ),
        ),
      ),
    );
    double tall() => tester.getSize(find.byKey(const ValueKey('line'))).height;
    final before = tall();
    tester.platformDispatcher.textScaleFactorTestValue = 1.5;
    await tester.pump();
    expect(tall(), moreOrLessEquals(before * 1.5, epsilon: 1));
  });

  testWidgets('size slider previews, persists on release and resets', (
    tester,
  ) async {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: const Scaffold(body: LyricsSizeSetting()),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final slider = tester.widget<AppSlider>(find.byType(AppSlider));
    slider.onChanged!(1.3);
    await tester.pump();
    expect(find.text('130%'), findsOneWidget);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getDouble(kLyricsTextScaleKey), isNull);
    slider.onChangeEnd!(1.3);
    await tester.pumpAndSettle();
    expect(loadBootstrapThemeSettings(prefs).lyricsTextScale, 1.3);
    await tester.tap(findByTooltip('Reset'));
    await tester.pumpAndSettle();
    expect(loadBootstrapThemeSettings(prefs).lyricsTextScale, 1);
  });

  testWidgets('a phone lines the lyrics sliders up with the rows\' edge', (
    tester,
  ) async {
    addTearDown(tester.view.reset);
    tester.view.devicePixelRatio = 1;
    for (final (size, edge) in [
      (const Size(400, 2000), 20.0),
      (const Size(900, 2000), 16.0),
    ]) {
      tester.view.physicalSize = size;
      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: const Scaffold(
              body: Column(
                children: [
                  LyricsSizeSetting(),
                  LyricsBlurSetting(),
                  LyricsOffsetSetting(),
                ],
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final l10n = AppLocalizations.of(tester.element(find.byType(Scaffold)));
      for (final title in [
        l10n.lyricsTextSize,
        l10n.lyricsBlur,
        l10n.lyricsOffset,
      ]) {
        expect(
          tester.getTopLeft(find.text(title)).dx,
          edge,
          reason: '$size $title',
        );
      }
    }
  });

  test('lyric blur strength validates stored bounds', () {
    expect(normalizeLyricsBlur(null), 1);
    expect(normalizeLyricsBlur(double.nan), 1);
    expect(normalizeLyricsBlur(-1), 0);
    expect(normalizeLyricsBlur(9), 1.5);
    final settings = const ThemeSettings().copyWith(lyricsBlur: 0.5);
    expect(ThemeSettings.fromJson(settings.toJson()), settings);
  });

  testWidgets('blur slider previews, persists on release and resets', (
    tester,
  ) async {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          theme: MornyeTheme.build(Brightness.dark),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: const Scaffold(body: LyricsBlurSetting()),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final slider = tester.widget<AppSlider>(find.byType(AppSlider));
    slider.onChanged!(0);
    await tester.pump();
    expect(find.text('Off'), findsOneWidget);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getDouble(kLyricsBlurKey), isNull);
    slider.onChangeEnd!(1.25);
    await tester.pumpAndSettle();
    expect(find.text('125%'), findsOneWidget);
    expect(loadBootstrapThemeSettings(prefs).lyricsBlur, 1.25);
    await tester.tap(findByTooltip('Reset'));
    await tester.pumpAndSettle();
    expect(loadBootstrapThemeSettings(prefs).lyricsBlur, 1);
  });

  test('lyrics timing validates stored bounds', () {
    expect(normalizeLyricsOffsetMs(null), 0);
    expect(normalizeLyricsOffsetMs(double.nan), 0);
    expect(normalizeLyricsOffsetMs(250.4), 250);
    expect(normalizeLyricsOffsetMs(9000), kMaxLyricsOffsetMs);
    expect(normalizeLyricsOffsetMs(-9000), -kMaxLyricsOffsetMs);
    final settings = const ThemeSettings().copyWith(lyricsOffsetMs: -300);
    expect(ThemeSettings.fromJson(settings.toJson()), settings);
  });

  testWidgets('timing slider previews, persists on release and resets', (
    tester,
  ) async {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: const Scaffold(body: LyricsOffsetSetting()),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('In sync'), findsOneWidget);
    final slider = tester.widget<AppSlider>(find.byType(AppSlider));
    slider.onChanged!(300);
    await tester.pump();
    expect(find.text('0.3 s later'), findsOneWidget);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getInt(kLyricsOffsetKey), isNull);
    slider.onChangeEnd!(-500);
    await tester.pumpAndSettle();
    expect(find.text('0.5 s earlier'), findsOneWidget);
    expect(loadBootstrapThemeSettings(prefs).lyricsOffsetMs, -500);
    await tester.tap(findByTooltip('Reset'));
    await tester.pumpAndSettle();
    expect(loadBootstrapThemeSettings(prefs).lyricsOffsetMs, 0);
  });

  for (final brightness in Brightness.values) {
    testWidgets('Mornye lyrics take the ink of a ${brightness.name} surface', (
      tester,
    ) async {
      final preview = ValueNotifier<Duration?>(const Duration(seconds: 3));
      addTearDown(preview.dispose);
      final theme = MornyeTheme.build(brightness);
      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            theme: theme,
            home: Scaffold(
              body: SyncedLyricsView(
                lyrics: const ParsedLyrics(
                  synced: true,
                  wordSynced: false,
                  plainText: '',
                  lines: [
                    LyricLine(time: Duration.zero, text: 'First line'),
                    LyricLine(time: Duration(seconds: 2), text: 'Second line'),
                  ],
                ),
                seekPreview: preview,
                colorScheme: theme.colorScheme,
                isActive: true,
                showPronunciation: false,
                showTranslation: false,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      // A line that is not being sung must still show on a light panel.
      expect(
        tester.widget<Text>(find.text('First line')).style?.color,
        brightness == Brightness.light
            ? theme.colorScheme.onSurface
            : Colors.white,
      );
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    });
  }

  testWidgets('lyrics timing decides which line is current', (tester) async {
    final preview = ValueNotifier<Duration?>(const Duration(seconds: 3));
    addTearDown(preview.dispose);
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final theme = MornyeTheme.build(Brightness.dark);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          theme: theme,
          home: Scaffold(
            body: SyncedLyricsView(
              lyrics: const ParsedLyrics(
                synced: true,
                wordSynced: false,
                plainText: '',
                lines: [
                  LyricLine(time: Duration.zero, text: 'First line'),
                  LyricLine(time: Duration(seconds: 2), text: 'Second line'),
                ],
              ),
              seekPreview: preview,
              colorScheme: theme.colorScheme,
              isActive: true,
              showPronunciation: false,
              showTranslation: false,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    double scaleOf(String text) => tester
        .widget<AnimatedScale>(
          find
              .ancestor(
                of: find.text(text),
                matching: find.byType(AnimatedScale),
              )
              .first,
        )
        .scale;
    expect(scaleOf('Second line'), 1.0);

    // Two seconds later: at 3 s the second line, now at 4 s, has not begun.
    await container.read(themeProvider.notifier).setLyricsOffsetMs(2000);
    await tester.pumpAndSettle();
    expect(scaleOf('First line'), 1.0);
    expect(scaleOf('Second line'), 0.96);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('a song\'s own timing adds to the app-wide one at once', (
    tester,
  ) async {
    final preview = ValueNotifier<Duration?>(const Duration(seconds: 3));
    addTearDown(preview.dispose);
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final theme = MornyeTheme.build(Brightness.dark);
    final song = songLyricsOffsetKey('Example Song', 'Example Artist');
    final other = songLyricsOffsetKey('Other Song', 'Example Artist');
    Widget view(String songKey) => UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        theme: theme,
        home: Scaffold(
          body: SyncedLyricsView(
            lyrics: const ParsedLyrics(
              synced: true,
              wordSynced: false,
              plainText: '',
              lines: [
                LyricLine(time: Duration.zero, text: 'First line'),
                LyricLine(time: Duration(seconds: 2), text: 'Second line'),
              ],
            ),
            seekPreview: preview,
            colorScheme: theme.colorScheme,
            isActive: true,
            showPronunciation: false,
            showTranslation: false,
            songKey: songKey,
          ),
        ),
      ),
    );
    await tester.pumpWidget(view(song));
    await tester.pumpAndSettle();
    double scaleOf(String text) => tester
        .widget<AnimatedScale>(
          find
              .ancestor(
                of: find.text(text),
                matching: find.byType(AnimatedScale),
              )
              .first,
        )
        .scale;
    expect(scaleOf('Second line'), 1.0);

    // 1 s app-wide and 1 s for the song: at 3 s the second line, now at
    // 4 s, has not begun.
    await container.read(themeProvider.notifier).setLyricsOffsetMs(1000);
    await container
        .read(songLyricsOffsetsProvider.notifier)
        .setOffsetMs(song, 1000, persist: false);
    await tester.pumpAndSettle();
    expect(scaleOf('First line'), 1.0);
    expect(scaleOf('Second line'), 0.96);

    // Another song without its own offset keeps only the app-wide one.
    await tester.pumpWidget(view(other));
    await tester.pumpAndSettle();
    expect(scaleOf('Second line'), 1.0);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });

  for (final strength in [0.0, 0.5, 1.5]) {
    testWidgets('Mornye lyrics blur nearby lines at strength $strength', (
      tester,
    ) async {
      SharedPreferences.setMockInitialValues({kLyricsBlurKey: strength});
      final preview = ValueNotifier<Duration?>(const Duration(seconds: 1));
      addTearDown(preview.dispose);
      final theme = MornyeTheme.build(Brightness.dark);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [mornyeLiquidGlassProvider.overrideWithValue(true)],
          child: MaterialApp(
            theme: theme,
            home: Scaffold(
              body: SyncedLyricsView(
                lyrics: const ParsedLyrics(
                  synced: true,
                  wordSynced: false,
                  plainText: '',
                  lines: [
                    LyricLine(time: Duration.zero, text: 'First line'),
                    LyricLine(time: Duration(seconds: 10), text: 'Second line'),
                  ],
                ),
                seekPreview: preview,
                colorScheme: theme.colorScheme,
                isActive: true,
                showPronunciation: false,
                showTranslation: false,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final sigmas = tester
          .widgetList<LyricBlur>(find.byType(LyricBlur))
          .map((blur) => blur.sigma)
          .toList();
      // The current line stays sharp, the next one blurs by the strength.
      expect(sigmas, [0, closeTo(2.4 * strength, 1e-9)]);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    });
  }

  for (final reduced in [false, true]) {
    testWidgets(
      'Mornye subtly scales active lyrics without changing layout (reduced=$reduced)',
      (tester) async {
        final preview = ValueNotifier<Duration?>(const Duration(seconds: 1));
        addTearDown(preview.dispose);
        final theme = MornyeTheme.build(Brightness.dark);
        await tester.pumpWidget(
          ProviderScope(
            child: MaterialApp(
              theme: theme,
              builder: (context, child) => MediaQuery(
                data: MediaQuery.of(
                  context,
                ).copyWith(disableAnimations: reduced),
                child: child!,
              ),
              home: Scaffold(
                body: SyncedLyricsView(
                  lyrics: const ParsedLyrics(
                    synced: true,
                    wordSynced: false,
                    plainText: '',
                    lines: [
                      LyricLine(time: Duration.zero, text: 'First line'),
                      LyricLine(
                        time: Duration(seconds: 10),
                        text: 'Second line',
                      ),
                    ],
                  ),
                  seekPreview: preview,
                  colorScheme: theme.colorScheme,
                  isActive: true,
                  showPronunciation: false,
                  showTranslation: false,
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        final scales = tester
            .widgetList<AnimatedScale>(find.byType(AnimatedScale))
            .toList();
        expect(scales.map((widget) => widget.scale), containsAll([1.0, 0.96]));
        expect(
          scales.first.duration,
          reduced ? Duration.zero : const Duration(milliseconds: 420),
        );
        final sizes = find
            .byType(AnimatedScale)
            .evaluate()
            .map((e) => (e.renderObject! as RenderBox).size)
            .toList();
        preview.value = const Duration(seconds: 11);
        await tester.pumpAndSettle();
        expect(
          tester
              .widgetList<AnimatedScale>(find.byType(AnimatedScale))
              .map((w) => w.scale)
              .toList(),
          scales.map((w) => w.scale).toList().reversed.toList(),
        );
        expect(
          find
              .byType(AnimatedScale)
              .evaluate()
              .map((e) => (e.renderObject! as RenderBox).size)
              .toList(),
          sizes,
        );
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox());
      },
    );
  }
}
