import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/models/settings.dart';
import 'package:mornye/providers/extension_provider.dart';
import 'package:mornye/providers/lyrics_translation_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/providers/theme_provider.dart';
import 'package:mornye/screens/settings/lyrics_ai_translation_page.dart';
import 'package:mornye/screens/settings/lyrics_settings_page.dart';
import 'package:mornye/services/lyrics_translation.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/utils/settings_search_catalog.dart';
import 'package:mornye/widgets/settings_category_row.dart';
import 'package:mornye/widgets/settings_group.dart';
import 'package:mornye/widgets/settings_previews.dart';
import 'package:mornye/widgets/settings_previews_lyrics.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'lyrics_translation_provider_test.dart' show MemoryLyricsAiKeyStore;
import 'support/page_back.dart';
import 'support/tooltip_finder.dart';

class _Extensions extends ExtensionNotifier {
  @override
  ExtensionState build() => const ExtensionState();
}

class _Cache extends LyricsTranslationCache {
  @override
  Future<LyricsTranslationResult?> read(String key) async => null;
  @override
  Future<void> write(String key, LyricsTranslationResult result) async {}
  @override
  Future<int> count() async => 2;
  @override
  Future<void> clear() async {}
}

/// Pumps [home] on a 400 dp phone, or a 900 dp tablet with [tablet].
Future<ProviderContainer> _pump(
  WidgetTester tester,
  Widget home, {
  AppSettings settings = const AppSettings(),
  bool mornye = false,
  bool dark = false,
  bool tablet = false,
}) async {
  SharedPreferences.setMockInitialValues({});
  tester.view.physicalSize = tablet
      ? const Size(900, 1300)
      : const Size(400, 2600);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final container = ProviderContainer(
    overrides: [
      initialSettingsProvider.overrideWithValue(settings),
      extensionProvider.overrideWith(_Extensions.new),
      lyricsAiKeyStoreProvider.overrideWithValue(MemoryLyricsAiKeyStore()),
      lyricsTranslationCacheProvider.overrideWithValue(_Cache()),
    ],
  );
  addTearDown(container.dispose);
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        theme: mornye
            ? MornyeTheme.build(dark ? Brightness.dark : Brightness.light)
            : dark
            ? AppTheme.dark()
            : AppTheme.light(),
        locale: const Locale('en'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: mornye ? MornyeSettingsTheme(child: home) : home,
      ),
    ),
  );
  await tester.pumpAndSettle();
  return container;
}

AppLocalizations _l10n(WidgetTester tester) =>
    AppLocalizations.of(tester.element(find.byType(Scaffold).first));

Finder _switch(String title) => find.byWidgetPredicate(
  (widget) => widget is SettingsSwitchItem && widget.title == title,
);

// A drawing draws its own box.
T _preview<T extends Widget>(WidgetTester tester) => tester.widget<T>(
  find.ancestor(of: find.byType(SettingsPreviewRow), matching: find.byType(T)),
);

void main() {
  testWidgets('a phone lists the parts and opens each', (tester) async {
    await _pump(tester, const LyricsSettingsPage());
    final l10n = _l10n(tester);
    final titles = [
      for (final row in tester.widgetList<SettingsCategoryRow>(
        find.byType(SettingsCategoryRow),
      ))
        row.title,
    ];
    expect(titles, [
      l10n.lyricsSettingsView,
      l10n.lyricsSettingsLine,
      l10n.lyricsAiTranslation,
      l10n.lyricsSettingsDownloads,
    ]);
    // No AI provider is set up yet.
    expect(find.text(l10n.lyricsAiTranslationOff), findsOneWidget);
    expect(find.byType(SettingsPreviewRow), findsNothing);

    for (final title in [
      l10n.lyricsSettingsView,
      l10n.lyricsSettingsLine,
      l10n.lyricsSettingsDownloads,
    ]) {
      await tester.tap(find.text(title));
      await tester.pumpAndSettle();
      expect(find.byType(SettingsPreviewRow), findsWidgets);
      expect(find.text(title), findsOneWidget);
      await pageBack(tester);
      await tester.pumpAndSettle();
    }
    await tester.tap(find.text(l10n.lyricsAiTranslation));
    await tester.pumpAndSettle();
    expect(find.byType(LyricsAiTranslationPage), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('every Lyrics search result lands on its row', (tester) async {
    await _pump(tester, const Scaffold());
    final l10n = _l10n(tester);
    final entries = SettingsSearchCatalog(l10n).lyrics;
    // Lock screen rows are hidden and the lyric line is off, so the
    // results also open reveals.
    for (final entry in entries) {
      // A fresh page, which reads its search target once.
      await tester.pumpWidget(const SizedBox.shrink());
      await _pump(
        tester,
        SettingsSearchHighlightScope(
          targetLabel: entry.targetLabel,
          child: const LyricsSettingsPage(),
        ),
      );
      await tester.pump(const Duration(seconds: 1));
      expect(
        find.byKey(ValueKey('settings-highlight:${entry.targetLabel}')),
        findsOneWidget,
        reason: entry.title,
      );
      await tester.pumpAndSettle(const Duration(seconds: 2));
    }
    expect(tester.takeException(), isNull);
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));

  testWidgets('the view part draws text size, romanization and timing', (
    tester,
  ) async {
    final container = await _pump(
      tester,
      const LyricsSettingsPage(section: LyricsSettingsSection.view),
    );
    final l10n = _l10n(tester);
    expect(_preview<LyricsViewPreview>(tester).scale, 1);
    container
        .read(themeProvider.notifier)
        .setLyricsTextScale(1.2, persist: false);
    await tester.pumpAndSettle();
    expect(_preview<LyricsViewPreview>(tester).scale, 1.2);
    expect(find.text('120%'), findsOneWidget);
    // The slider row carries its own reset.
    await tester.tap(findByTooltip(l10n.libraryFilterReset).first);
    await tester.pumpAndSettle();
    expect(container.read(themeProvider).lyricsTextScale, 1);

    RomanizationPreview romanization() =>
        tester.widget(find.byType(RomanizationPreview));
    expect(romanization().romanize, isTrue);
    expect(romanization().mainLine, isFalse);
    await tester.tap(_switch(l10n.lyricsRomanizedMainLine));
    await tester.pumpAndSettle();
    expect(romanization().mainLine, isTrue);
    await tester.tap(_switch(l10n.lyricsRomanize));
    await tester.pumpAndSettle();
    expect(romanization().romanize, isFalse);
    // The main line works without the switch above it, from files or AI.
    expect(
      tester
          .widget<SettingsSwitchItem>(_switch(l10n.lyricsRomanizedMainLine))
          .enabled,
      isTrue,
    );

    expect(
      tester
          .widget<LyricsTimingPreview>(find.byType(LyricsTimingPreview))
          .offsetMs,
      0,
    );
    expect(find.byKey(const ValueKey('lyrics-offset-all-songs')), findsOne);
    expect(tester.takeException(), isNull);
  });

  for (final platform in [TargetPlatform.android, TargetPlatform.iOS]) {
    testWidgets('the lyric line and lock screen show their rows when on '
        '(${platform.name})', (tester) async {
      await _pump(
        tester,
        const LyricsSettingsPage(section: LyricsSettingsSection.line),
      );
      final l10n = _l10n(tester);
      final android = platform == TargetPlatform.android;
      final translation = find.byKey(
        const ValueKey('lyric-snippet-translation'),
      );
      expect(translation, findsNothing);
      expect(_preview<PlayerLyricLinePreview>(tester).line, isFalse);
      await tester.tap(_switch(l10n.lyricsPlayerPreview));
      await tester.pumpAndSettle();
      expect(translation, findsOneWidget);
      expect(_preview<PlayerLyricLinePreview>(tester).line, isTrue);
      await tester.tap(translation);
      await tester.pumpAndSettle();
      expect(_preview<PlayerLyricLinePreview>(tester).translation, isTrue);

      LockScreenLyricsPreview lock() =>
          tester.widget(find.byType(LockScreenLyricsPreview));
      final options = [
        l10n.lyricsLockScreenPreference,
        l10n.lyricsLockScreenKeepTitle,
        l10n.lyricsLockScreenNotification,
        l10n.lyricsLockScreenWidget,
      ];
      for (final option in options) {
        expect(find.text(option), findsNothing);
      }
      expect(lock().on, isFalse);
      // iOS shows the line wherever the app is in the background.
      expect(lock().notification, android ? isFalse : isNull);
      await tester.tap(_switch(l10n.lyricsLockScreen));
      await tester.pumpAndSettle();
      expect(lock().on, isTrue);
      for (final option in options) {
        expect(
          find.text(option),
          option == l10n.lyricsLockScreenNotification && !android
              ? findsNothing
              : findsOneWidget,
        );
      }
      await tester.tap(find.text(l10n.lyricsLockScreenKeepTitle));
      await tester.pumpAndSettle();
      expect(lock().keepTitle, isTrue);
      await tester.tap(find.text(l10n.lyricsLockScreenWidget));
      await tester.pumpAndSettle();
      expect(lock().widget, isTrue);
      await tester.tap(find.text(l10n.lyricsLockScreenPreference));
      await tester.pumpAndSettle();
      await tester.tap(find.text(l10n.lyricsRomanization).last);
      await tester.pumpAndSettle();
      expect(lock().preference, LockScreenLyricsPreference.romanization);
      expect(tester.takeException(), isNull);
    }, variant: TargetPlatformVariant.only(platform));
  }

  testWidgets('downloads draw the saved files and say what holds them back', (
    tester,
  ) async {
    final container = await _pump(
      tester,
      const LyricsSettingsPage(section: LyricsSettingsSection.downloads),
    );
    final l10n = _l10n(tester);
    LyricsFilesPreview files() => _preview<LyricsFilesPreview>(tester);
    expect(files().embedded, isTrue);
    expect(files().separate, isFalse);
    expect(find.text(l10n.lyricsProvidersTitle), findsOneWidget);
    // Each provider's options are ordinary rows in a group of their own.
    expect(
      find.widgetWithText(
        SettingsSectionHeader,
        l10n.lyricsSectionFromProviders,
      ),
      findsOneWidget,
    );
    for (final option in [
      l10n.downloadNeteaseIncludeTranslation,
      l10n.downloadNeteaseIncludeRomanization,
      l10n.downloadAppleQqMultiPerson,
      l10n.downloadAppleElrcWordSync,
      l10n.downloadMusixmatchLanguage,
    ]) {
      expect(find.text(option).hitTestable(), findsOneWidget, reason: option);
    }

    container.read(settingsProvider.notifier).setLyricsMode('both');
    await tester.pumpAndSettle();
    expect(files().embedded, isTrue);
    expect(files().separate, isTrue);

    // The switch on the Metadata page gates every row here.
    container.read(settingsProvider.notifier).setEmbedMetadata(false);
    await tester.pumpAndSettle();
    expect(files().embedded, isFalse);
    expect(files().separate, isFalse);
    expect(
      tester
          .widget<SettingsSwitchItem>(_switch(l10n.optionsEmbedLyrics))
          .enabled,
      isFalse,
    );
    expect(
      find.text(
        l10n.lyricsEmbedNeedsMetadata(
          l10n.optionsEmbedMetadata,
          l10n.settingsMetadata,
        ),
      ),
      findsOneWidget,
    );
    expect(find.text(l10n.lyricsProvidersTitle), findsNothing);
    expect(find.text(l10n.lyricsSectionFromProviders), findsNothing);
    expect(find.text(l10n.downloadMusixmatchLanguage), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a search shows a provider option while downloads save none', (
    tester,
  ) async {
    await _pump(tester, const Scaffold());
    final l10n = _l10n(tester);
    await tester.pumpWidget(const SizedBox.shrink());
    await _pump(
      tester,
      SettingsSearchHighlightScope(
        targetLabel: l10n.downloadMusixmatchLanguage,
        child: const LyricsSettingsPage(),
      ),
      settings: const AppSettings(embedMetadata: false),
    );
    await tester.pump(const Duration(seconds: 1));
    expect(find.byType(LyricsFilesPreview), findsOneWidget);
    expect(
      find.byKey(
        ValueKey('settings-highlight:${l10n.downloadMusixmatchLanguage}'),
      ),
      findsOneWidget,
    );
    expect(find.text(l10n.lyricsSectionFromProviders), findsOneWidget);
    await tester.pumpAndSettle(const Duration(seconds: 2));
    expect(tester.takeException(), isNull);
  });

  testWidgets('AI translation draws its line and keeps rare rows last', (
    tester,
  ) async {
    final container = await _pump(tester, const LyricsAiTranslationPage());
    final l10n = _l10n(tester);
    expect(find.byType(SettingsInfoCard), findsNothing);
    expect(find.text(l10n.lyricsAiTranslationNoticeShort), findsOneWidget);
    expect(find.text(l10n.lyricsAiBaseUrl), findsNothing);
    LyricsTranslationPreview preview() =>
        _preview<LyricsTranslationPreview>(tester);
    expect(preview().translated, isFalse);
    await tester.tap(_switch(l10n.lyricsAiAutoTranslate));
    await tester.pumpAndSettle();
    expect(preview().translated, isTrue);
    expect(preview().romanized, isTrue);
    expect(preview().synced, isFalse);

    // Every row shows without an expander; clearing comes last, with the
    // files.
    final rows = [
      l10n.lyricsAiInstruction,
      l10n.lyricsAiSectionFiles,
      l10n.lyricsAiSaveTo,
      l10n.lyricsAiAutoSave,
      l10n.lyricsAiTranslateDownloads,
      l10n.lyricsAiClearCache,
    ];
    for (final row in rows) {
      expect(find.text(row).hitTestable(), findsOneWidget, reason: row);
    }
    double top(String row) => tester.getTopLeft(find.text(row)).dy;
    for (final (index, row) in rows.indexed.skip(1)) {
      expect(top(row), greaterThan(top(rows[index - 1])), reason: row);
    }

    // A server address matters only for a custom server.
    container.read(settingsProvider.notifier).setLyricsAiProvider('custom');
    await tester.pumpAndSettle();
    expect(find.text(l10n.lyricsAiBaseUrl), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Mornye keeps one page', (tester) async {
    await _pump(
      tester,
      const LyricsSettingsPage(section: LyricsSettingsSection.view),
      mornye: true,
      tablet: true,
    );
    final l10n = _l10n(tester);
    expect(find.byType(SettingsPreviewRow), findsNothing);
    expect(find.byType(SettingsCategoryRow), findsNothing);
    expect(
      find.widgetWithText(SettingsSectionHeader, l10n.sectionLyrics),
      findsOneWidget,
    );
    expect(find.text(l10n.optionsEmbedLyrics), findsOneWidget);
    expect(find.text(l10n.downloadEmbedLyricsDisabled), findsNothing);

    await _pump(
      tester,
      const LyricsAiTranslationPage(),
      mornye: true,
      tablet: true,
    );
    expect(find.byType(SettingsInfoCard), findsOneWidget);
    expect(find.byType(SettingsPreviewRow), findsNothing);
    expect(find.text(l10n.lyricsAiClearCache), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a Material tablet lists the parts, drawings above their rows', (
    tester,
  ) async {
    await _pump(tester, const LyricsSettingsPage(), tablet: true);
    final l10n = _l10n(tester);
    expect(
      [
        for (final row in tester.widgetList<SettingsCategoryRow>(
          find.byType(SettingsCategoryRow),
        ))
          row.title,
      ],
      [
        l10n.lyricsSettingsView,
        l10n.lyricsSettingsLine,
        l10n.lyricsAiTranslation,
        l10n.lyricsSettingsDownloads,
      ],
    );

    await _pump(
      tester,
      const LyricsSettingsPage(section: LyricsSettingsSection.view),
      tablet: true,
    );
    // The drawing heads the rows it explains, in their group.
    final romanize = _switch(l10n.lyricsRomanize);
    final group = find
        .ancestor(of: romanize, matching: find.byType(SettingsGroup))
        .first;
    expect(
      find.descendant(of: group, matching: find.byType(RomanizationPreview)),
      findsOneWidget,
    );
    final drawing = tester.getRect(find.byType(RomanizationPreview));
    expect(drawing.bottom, lessThanOrEqualTo(tester.getRect(romanize).top));
    expect(
      drawing.center.dx,
      moreOrLessEquals(tester.getRect(romanize).center.dx, epsilon: 1),
    );
    // The lock screen keeps its part on a tablet.
    expect(find.byType(PlayerLyricLinePreview), findsNothing);

    await _pump(tester, const LyricsAiTranslationPage(), tablet: true);
    expect(find.byType(SettingsInfoCard), findsNothing);
    final translation = find.byType(LyricsTranslationPreview);
    expect(translation, findsOneWidget);
    final first = find
        .descendant(
          of: find
              .ancestor(of: translation, matching: find.byType(SettingsGroup))
              .first,
          matching: find.byType(SettingsSwitchItem),
        )
        .first;
    expect(
      tester.getRect(translation).bottom,
      lessThanOrEqualTo(tester.getRect(first).top),
    );
    expect(tester.takeException(), isNull);
  });

  for (final mornye in [false, true]) {
    final style = mornye ? 'Mornye' : 'Material';
    testWidgets('a $style computer leaves out the phone player line', (
      tester,
    ) async {
      debugDesktopPlatformOverride = true;
      addTearDown(() => debugDesktopPlatformOverride = null);
      final pages = mornye
          ? [const LyricsSettingsPage()]
          : [
              const LyricsSettingsPage(),
              const LyricsSettingsPage(section: LyricsSettingsSection.view),
            ];
      for (final page in pages) {
        await _pump(tester, page, tablet: true, mornye: mornye);
        // Tall enough to build every row.
        tester.view.physicalSize = const Size(900, 8000);
        await tester.pumpAndSettle();
        final l10n = _l10n(tester);
        expect(find.text(l10n.lyricsSettingsLine), findsNothing);
        if (page.section != null || mornye) {
          expect(find.text(l10n.lyricsRomanize), findsOneWidget);
        }
        for (final label in [
          l10n.lyricsPlayerPreview,
          l10n.lyricsPlayerPreviewTranslation,
        ]) {
          expect(find.text(label, skipOffstage: false), findsNothing);
        }
        expect(
          find.byType(PlayerLyricLinePreview, skipOffstage: false),
          findsNothing,
        );
        expect(
          find.byType(LockScreenLyricsPreview, skipOffstage: false),
          findsNothing,
        );
        expect(tester.takeException(), isNull);
      }
      // Search has nothing to land on.
      final titles = SettingsSearchCatalog(
        _l10n(tester),
      ).lyrics.map((entry) => entry.title);
      expect(titles, isNot(contains(_l10n(tester).lyricsPlayerPreview)));
    });
  }

  for (final dark in [false, true]) {
    testWidgets('phone parts meet tap target, label and contrast guidelines '
        '(${dark ? 'dark' : 'light'})', (tester) async {
      final handle = tester.ensureSemantics();
      for (final page in <Widget>[
        const LyricsSettingsPage(),
        for (final section in LyricsSettingsSection.values)
          LyricsSettingsPage(section: section),
        const LyricsAiTranslationPage(),
      ]) {
        await _pump(
          tester,
          page,
          dark: dark,
          settings: const AppSettings(lockScreenLyrics: true),
        );
        await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
        await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
        await expectLater(tester, meetsGuideline(textContrastGuideline));
      }
      handle.dispose();
    });
  }
}
