import 'dart:convert';

import 'package:flutter/foundation.dart'
    show SynchronousFuture, debugDefaultTargetPlatformOverride;
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:mornye/l10n/app_localizations.dart';
import 'package:mornye/l10n/app_localizations_en.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/screens/settings/about_page.dart';
import 'package:mornye/screens/settings/playback_settings_page.dart';
import 'package:mornye/screens/settings/settings_tab.dart';
import 'package:mornye/services/app_remote_config_service.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/utils/settings_search_catalog.dart';
import 'package:mornye/widgets/app_progress_indicator.dart';
import 'package:mornye/widgets/app_sliver_header.dart';
import 'package:mornye/widgets/profile_avatar.dart';
import 'package:mornye/widgets/settings_group.dart';

import 'support/page_back.dart';

class _SearchStrings extends AppLocalizationsEn {
  int reads = 0;

  @override
  String get gaplessPlaybackDescription {
    reads++;
    return super.gaplessPlaybackDescription;
  }
}

class _SearchDelegate extends LocalizationsDelegate<AppLocalizations> {
  final strings = _SearchStrings();

  @override
  bool isSupported(Locale locale) => locale.languageCode == 'en';

  @override
  Future<AppLocalizations> load(Locale locale) =>
      SynchronousFuture<AppLocalizations>(strings);

  @override
  bool shouldReload(_SearchDelegate old) => false;
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  Future<void> pumpSettings(
    WidgetTester tester, {
    AppRemoteConfigService? service,
    _SearchDelegate? delegate,
  }) async {
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          theme: MornyeTheme.build(Brightness.dark),
          localizationsDelegates: [
            ?delegate,
            ...AppLocalizations.localizationsDelegates,
          ],
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: SettingsTab(
              remoteConfigService:
                  service ??
                  AppRemoteConfigService(
                    client: MockClient((_) async => http.Response('{}', 200)),
                  ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  const goalConfig = {
    'donate': {
      'monthly_goal': {
        'enabled': true,
        'active': true,
        'progress_ratio': 0.09,
        'progress_percent': 9,
        'display': {'percentage': true},
      },
    },
  };

  testWidgets('Settings scrolls to the last group and back', (tester) async {
    tester.view.physicalSize = const Size(393, 620);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await pumpSettings(tester);
    final l10n = lookupAppLocalizations(const Locale('en'));
    final about = find.text(l10n.settingsAbout);
    expect(find.text(l10n.settingsAppearance), findsOneWidget);
    final scroll = find
        .descendant(
          of: find.byType(CustomScrollView),
          matching: find.byType(Scrollable),
        )
        .first;
    await tester.scrollUntilVisible(about, 240, scrollable: scroll);
    await tester.pumpAndSettle();
    expect(about.hitTestable(), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text(l10n.settingsAppearance),
      -240,
      scrollable: scroll,
    );
    await tester.pumpAndSettle();
    expect(find.text(l10n.settingsAppearance).hitTestable(), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('support row sits beside About without goal progress', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({
      'app_remote_config_cached_json': jsonEncode(goalConfig),
    });
    var requests = 0;
    final service = AppRemoteConfigService(
      client: MockClient((_) async {
        requests++;
        return http.Response(jsonEncode(goalConfig), 200);
      }),
    );
    // Tall enough to build every row.
    tester.view.physicalSize = const Size(800, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await pumpSettings(tester, service: service);
    final l10n = lookupAppLocalizations(const Locale('en'));
    double top(String title) => tester
        .getTopLeft(
          find.byWidgetPredicate(
            (widget) => widget is SettingsItem && widget.title == title,
          ),
        )
        .dy;

    final support = top(l10n.settingsDonate);
    expect(support, greaterThan(top(l10n.logTitle)));
    expect(support, lessThan(top(l10n.settingsAbout)));
    // The goal and its percentage belong to the page the row opens.
    expect(find.byType(AppProgressIndicator), findsNothing);
    expect(find.text('9%'), findsNothing);
    expect(requests, 0);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Settings reads the search catalog only on first use', (
    tester,
  ) async {
    final delegate = _SearchDelegate();
    await pumpSettings(tester, delegate: delegate);
    expect(delegate.strings.reads, 0);
    for (final text in ['gap', 'gapless', '', 'gapless']) {
      await tester.enterText(find.byType(TextField), text);
      await tester.pump();
      expect(delegate.strings.reads, 1);
    }
    expect(find.text(delegate.strings.gaplessPlayback), findsOneWidget);
  });

  testWidgets('typing in Settings keeps the header and profile in place', (
    tester,
  ) async {
    await pumpSettings(tester);
    final header = tester.widget(find.byType(AppSliverHeader));
    final avatar = tester.widget(find.byType(ProfileAvatar));
    for (final text in ['gap', 'gapless', 'no such setting', '']) {
      await tester.enterText(find.byType(TextField), text);
      await tester.pump();
      expect(tester.widget(find.byType(AppSliverHeader)), same(header));
      expect(tester.widget(find.byType(ProfileAvatar)), same(avatar));
    }
    expect(find.byType(SettingsItem), findsWidgets);
  });

  testWidgets('comment finds the download tag settings', (tester) async {
    await pumpSettings(tester);
    await tester.enterText(find.byType(TextField), 'comment');
    await tester.pump();
    expect(find.text('Tags to include in new downloads'), findsOneWidget);
  });

  testWidgets('finds controls nested inside a settings page', (tester) async {
    await pumpSettings(tester);

    await tester.enterText(find.byType(TextField), 'parallel downloads');
    await tester.pump();

    expect(find.text('Concurrent downloads'), findsOneWidget);
    expect(find.text('Download'), findsOneWidget);
    expect(
      find.text('No settings found for "parallel downloads"'),
      findsNothing,
    );
  });

  testWidgets('broad search builds only visible grouped results', (
    tester,
  ) async {
    await pumpSettings(tester);
    await tester.enterText(find.byType(TextField), 'a');
    await tester.pump();
    final group = tester.widget<SliverSettingsGroup>(
      find.byType(SliverSettingsGroup),
    );
    expect(group.itemCount, greaterThan(30));
    final rows = find.descendant(
      of: find.byType(SliverSettingsGroup),
      matching: find.byType(SettingsItem),
    );
    expect(rows.evaluate().length, lessThan(group.itemCount ~/ 2));
    await tester.drag(
      find.byType(CustomScrollView).first,
      const Offset(0, -600),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('podcast and audiobook rows are found by search', (tester) async {
    await pumpSettings(tester);
    for (final (query, row, page) in [
      ('new episodes', 'Check for new episodes', 'Podcasts and audiobooks'),
      ('audiobook folders', 'Audiobook folders', 'Podcasts and audiobooks'),
      ('skip forward', 'Skip forward', 'Playback'),
    ]) {
      await tester.enterText(find.byType(TextField), query);
      await tester.pump();
      expect(find.text(row), findsWidgets, reason: query);
      expect(find.text(page), findsWidgets, reason: query);
    }
  });

  testWidgets('startup tab search follows Radio visibility', (tester) async {
    await pumpSettings(tester);
    final container = ProviderScope.containerOf(
      tester.element(find.byType(SettingsTab)),
    );
    // Radio shows by default.
    container.read(settingsProvider.notifier).setShowRadioTab(false);
    await tester.enterText(find.byType(TextField), 'radio default tab');
    await tester.pumpAndSettle();
    final startup = find.text('Startup tab');
    expect(startup, findsNothing);
    container.read(settingsProvider.notifier).setShowRadioTab(true);
    await tester.pumpAndSettle();
    expect(startup, findsOneWidget);
    container.read(settingsProvider.notifier).setPlayerMode('external');
    await tester.pumpAndSettle();
    expect(startup, findsNothing);
  });

  testWidgets('network protocols are discoverable from Settings', (
    tester,
  ) async {
    await pumpSettings(tester);
    for (final query in ['SMB', 'WebDAV', 'NAS']) {
      await tester.enterText(find.byType(TextField), query);
      await tester.pump();
      expect(find.text('Network storage'), findsOneWidget);
    }
  });

  testWidgets('preferred lyrics are searchable with the mobile player', (
    tester,
  ) async {
    await pumpSettings(tester);
    final l10n = AppLocalizations.of(tester.element(find.byType(SettingsTab)));
    final title = l10n.lyricsLockScreenPreference;
    final entry = SettingsSearchCatalog(
      l10n,
    ).lyrics.singleWhere((entry) => entry.title == title);
    expect(entry.targetLabel, title);
    for (final term in [
      'romanization',
      'translation',
      'pronunciation',
      'transliteration',
    ]) {
      expect(entry.matches(SettingsSearchQuery('lock screen $term')), isTrue);
    }
    expect(
      SettingsSearchCatalog(
        l10n,
        builtInPlayer: false,
      ).lyrics.any((entry) => entry.title == title),
      isFalse,
    );
    debugDesktopPlatformOverride = true;
    addTearDown(() => debugDesktopPlatformOverride = null);
    expect(
      SettingsSearchCatalog(l10n).lyrics.any((entry) => entry.title == title),
      isFalse,
    );
  });

  testWidgets('results point at rows their page builds', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: const Scaffold(),
      ),
    );
    final l10n = AppLocalizations.of(tester.element(find.byType(Scaffold)));
    final catalog = SettingsSearchCatalog(l10n);
    Set<String> titles(List<SettingsSearchEntry> entries) => {
      for (final entry in entries) entry.title,
    };

    expect(titles(catalog.library), contains(l10n.libraryAddFolder));
    final startup = catalog.app.singleWhere(
      (entry) => entry.title == l10n.optionsStartupTab,
    );
    expect(startup.matches(SettingsSearchQuery('default tab')), isTrue);
    expect(titles(catalog.library), isNot(contains(l10n.libraryFolder)));
    expect(titles(catalog.download), isNot(contains(l10n.downloadLossyFormat)));
    final clearAll = catalog.cache.singleWhere(
      (entry) => entry.title == l10n.cacheClearAll,
    );
    expect(clearAll.targetLabel, l10n.cacheClearAll);
  });

  testWidgets('search leaves out rows the page does not show', (tester) async {
    await pumpSettings(tester);
    final l10n = AppLocalizations.of(tester.element(find.byType(SettingsTab)));
    Set<String> titles(List<SettingsSearchEntry> entries) => {
      for (final entry in entries) entry.title,
    };
    addTearDown(() => debugDesktopPlatformOverride = null);

    final material = titles(
      SettingsSearchCatalog(l10n, mornye: false).appearance,
    );
    expect(material, isNot(contains(l10n.appearanceGlassOutlines)));
    expect(material, contains(l10n.appearanceDynamicColor));
    final mornye = titles(SettingsSearchCatalog(l10n, mornye: true).appearance);
    expect(mornye, contains(l10n.appearanceGlassOutlines));
    expect(mornye, isNot(contains(l10n.appearanceDynamicColor)));
    expect(mornye, isNot(contains(l10n.appearanceAmoledDark)));

    final phone = titles(SettingsSearchCatalog(l10n).playback);
    expect(phone, containsAll([l10n.musicHaptics, l10n.playbackPauseOnMute]));
    expect(phone, isNot(contains(l10n.playbackPauseOnSleep)));
    debugDesktopPlatformOverride = true;
    final desktop = SettingsSearchCatalog(l10n, mornye: true);
    expect(titles(desktop.playback), isNot(contains(l10n.musicHaptics)));
    expect(titles(desktop.playback), isNot(contains(l10n.playbackPauseOnMute)));
    expect(titles(desktop.playback), contains(l10n.playbackPauseOnSleep));
    expect(titles(desktop.appearance), contains(l10n.appearanceAmoledDark));

    expect(titles(desktop.files), contains(l10n.allFilesAccess));
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    final ios = titles(SettingsSearchCatalog(l10n).files);
    debugDefaultTargetPlatformOverride = null;
    expect(ios, isNot(contains(l10n.allFilesAccess)));
  });

  test('the cover of a player people put together is found in its design', () {
    final l10n = AppLocalizationsEn();
    final covers = {
      l10n.playerCoverStyle,
      l10n.playerCoverFade,
      l10n.playerCoverSize,
      l10n.playerCoverWhole,
    };
    Set<String> targets({required bool classic}) => {
      for (final entry in SettingsSearchCatalog(
        l10n,
        classicPlayer: classic,
        mornye: false,
      ).playback)
        if (covers.contains(entry.title)) entry.targetLabel,
    };
    expect(targets(classic: true), covers);
    expect(targets(classic: false), {l10n.playerLookDesign});
  });

  test('the mixer is found by the row that opens its page', () {
    final l10n = AppLocalizationsEn();
    final entry = SettingsSearchCatalog(
      l10n,
      songMixer: true,
    ).playback.singleWhere((entry) => entry.title == l10n.songMixerSetting);
    expect(entry.targetLabel, l10n.songMixerTitle);
    expect(entry.matches(SettingsSearchQuery('horizontal sliders')), isTrue);
    expect(
      playbackSectionFor(l10n, entry.targetLabel),
      PlaybackSettingsSection.playerScreen,
    );
  });

  testWidgets(
    'returning from a search result does not restore keyboard focus',
    (tester) async {
      await pumpSettings(tester);

      final searchField = find.byType(TextField);
      await tester.tap(searchField);
      await tester.enterText(searchField, 'build number');
      await tester.pump();

      final focusedField = tester.widget<TextField>(searchField);
      expect(focusedField.focusNode?.hasFocus, isTrue);
      expect(find.text('Version'), findsOneWidget);

      await tester.tap(find.text('Version'));
      await tester.pumpAndSettle();
      expect(find.byType(AboutPage), findsOneWidget);

      await pageBack(tester);
      await tester.pumpAndSettle();

      final restoredField = tester.widget<TextField>(find.byType(TextField));
      expect(restoredField.focusNode?.hasFocus, isFalse);
      expect(tester.testTextInput.isVisible, isFalse);
      expect(find.text('Version'), findsOneWidget);
    },
  );

  testWidgets('search target scrolls into view with standard selected color', (
    tester,
  ) async {
    final scrollController = ScrollController();
    addTearDown(scrollController.dispose);

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: SettingsSearchHighlightScope(
          targetLabel: 'Target setting',
          child: Scaffold(
            body: CustomScrollView(
              controller: scrollController,
              slivers: const [
                SliverToBoxAdapter(child: SizedBox(height: 1200)),
                SliverToBoxAdapter(
                  child: SettingsItem(title: 'Target setting'),
                ),
                SliverToBoxAdapter(child: SizedBox(height: 600)),
              ],
            ),
          ),
        ),
      ),
    );

    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));

    expect(scrollController.offset, greaterThan(0));
    final highlightFinder = find.byKey(
      const ValueKey('settings-highlight:Target setting'),
    );
    final highlighted = tester.widget<AnimatedContainer>(highlightFinder);
    final highlightedDecoration = highlighted.decoration! as BoxDecoration;
    final colorScheme = Theme.of(tester.element(highlightFinder)).colorScheme;
    expect(
      highlightedDecoration.color,
      colorScheme.primaryContainer.withValues(alpha: 0.3),
    );
    expect(highlightedDecoration.border, isNull);
    expect(highlightedDecoration.boxShadow, isNull);

    await tester.pump(const Duration(milliseconds: 1900));
    await tester.pump(const Duration(milliseconds: 400));
    final faded = tester.widget<AnimatedContainer>(highlightFinder);
    final fadedDecoration = faded.decoration! as BoxDecoration;
    expect(fadedDecoration.color, Colors.transparent);
  });
}
