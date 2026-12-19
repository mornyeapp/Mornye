import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/models/settings.dart';
import 'package:mornye/models/theme_settings.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/screens/settings/playback_settings_page.dart';
import 'package:mornye/utils/settings_search_catalog.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/widgets/settings_group.dart';

void main() {
  for (final mornye in [false, true]) {
    testWidgets('automatic controls persist in both themes ($mornye)', (
      tester,
    ) async {
      SharedPreferences.setMockInitialValues({});
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final container = ProviderContainer(
        overrides: [
          initialSettingsProvider.overrideWithValue(
            const AppSettings(pauseOnMute: false),
          ),
        ],
      );
      addTearDown(container.dispose);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            theme: mornye
                ? MornyeTheme.build(Brightness.dark, accent: MornyeAccent.blue)
                : AppTheme.light(),
            locale: const Locale('en'),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: const PlaybackSettingsPage(
              section: PlaybackSettingsSection.controls,
            ),
          ),
        ),
      );
      final muted = find.text('Pause when muted');
      final connected = find.text('Play when headphones or a car connect');
      // The connected button group lays a label out more than once.
      final always = find.text('Always').first;
      await tester.scrollUntilVisible(
        muted,
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      await tester.tap(muted);
      await tester.pumpAndSettle();
      await tester.ensureVisible(always);
      await tester.pumpAndSettle();
      await tester.tap(always);
      await tester.pumpAndSettle();
      final shuffle = find.text('Shuffle Library when nothing is queued');
      await tester.ensureVisible(shuffle);
      await tester.pumpAndSettle();
      await tester.tap(shuffle);
      await tester.pumpAndSettle();
      final cleared = find.text('Stop when cleared from recent apps');
      await tester.ensureVisible(cleared);
      await tester.pumpAndSettle();
      await tester.tap(cleared);
      await tester.pumpAndSettle();
      expect(container.read(settingsProvider).pauseOnMute, isTrue);
      expect(container.read(settingsProvider).headphoneResume, 'always');
      expect(container.read(settingsProvider).shuffleLibraryWhenEmpty, isFalse);
      expect(
        container.read(settingsProvider).stopWhenClearedFromRecents,
        isTrue,
      );
      final prefs = await SharedPreferences.getInstance();
      final saved = AppSettings.fromJson(
        jsonDecode(prefs.getString('app_settings')!) as Map<String, dynamic>,
      );
      expect(saved.pauseOnMute, isTrue);
      expect(saved.headphoneResume, 'always');
      expect(saved.shuffleLibraryWhenEmpty, isFalse);
      expect(saved.stopWhenClearedFromRecents, isTrue);

      container.read(settingsProvider.notifier).setPlayerMode('external');
      await tester.pumpAndSettle();
      // Another app plays: the controls are hidden and keep their values.
      expect(
        find.byWidgetPredicate(
          (widget) =>
              widget is SettingsSwitchItem &&
              widget.title == 'Pause when muted',
        ),
        findsNothing,
      );
      expect(connected, findsNothing);
      expect(shuffle, findsNothing);
      expect(cleared, findsNothing);
      expect(container.read(settingsProvider).pauseOnMute, isTrue);
      expect(container.read(settingsProvider).headphoneResume, 'always');
      expect(tester.takeException(), isNull);

      final l10n = AppLocalizations.of(
        tester.element(find.byType(PlaybackSettingsPage)),
      );
      final catalog = SettingsSearchCatalog(l10n);
      expect(
        catalog.playback.any(
          (entry) => entry.matches(SettingsSearchQuery('mute')),
        ),
        isTrue,
      );
      expect(
        catalog.playback.any(
          (entry) => entry.matches(SettingsSearchQuery('earphone')),
        ),
        isTrue,
      );
      expect(
        catalog.playback.any(
          (entry) => entry.matches(SettingsSearchQuery('car')),
        ),
        isTrue,
      );
      expect(
        catalog.playback
            .where((entry) => entry.matches(SettingsSearchQuery('shuffle car')))
            .map((entry) => entry.title),
        ['Shuffle Library when nothing is queued'],
      );
      expect(
        catalog.playback
            .where((entry) => entry.matches(SettingsSearchQuery('recents')))
            .map((entry) => entry.title),
        ['Stop when cleared from recent apps'],
      );
    });

    testWidgets('only Android offers to stop when cleared from recent apps '
        '($mornye)', (tester) async {
      SharedPreferences.setMockInitialValues({});
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            theme: mornye
                ? MornyeTheme.build(Brightness.dark, accent: MornyeAccent.blue)
                : AppTheme.light(),
            locale: const Locale('en'),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: const PlaybackSettingsPage(
              section: PlaybackSettingsSection.controls,
            ),
          ),
        ),
      );
      final shuffle = find.text('Shuffle Library when nothing is queued');
      await tester.scrollUntilVisible(
        shuffle,
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      expect(shuffle, findsOneWidget);
      expect(find.text('Stop when cleared from recent apps'), findsNothing);
      final l10n = AppLocalizations.of(
        tester.element(find.byType(PlaybackSettingsPage)),
      );
      expect(
        SettingsSearchCatalog(l10n).playback.any(
          (entry) => entry.matches(SettingsSearchQuery('recents')),
        ),
        isFalse,
      );
      expect(tester.takeException(), isNull);
    }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));

    testWidgets('Gapless playback yields to AutoMix ($mornye)', (tester) async {
      SharedPreferences.setMockInitialValues({});
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final container = ProviderContainer(
        overrides: [
          initialSettingsProvider.overrideWithValue(const AppSettings()),
        ],
      );
      addTearDown(container.dispose);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            theme: mornye
                ? MornyeTheme.build(Brightness.dark, accent: MornyeAccent.blue)
                : AppTheme.light(),
            locale: const Locale('en'),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: const PlaybackSettingsPage(
              section: PlaybackSettingsSection.songChanges,
            ),
          ),
        ),
      );
      final gapless = find.text('Gapless playback');
      await tester.scrollUntilVisible(
        gapless,
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      SettingsSwitchItem item() => tester.widget<SettingsSwitchItem>(
        find.byWidgetPredicate(
          (widget) =>
              widget is SettingsSwitchItem &&
              widget.title == 'Gapless playback',
        ),
      );
      expect(item().value, isTrue);
      await tester.tap(gapless);
      await tester.pumpAndSettle();
      expect(container.read(settingsProvider).gaplessPlayback, isFalse);

      container.read(settingsProvider.notifier).setGaplessPlayback(true);
      container.read(settingsProvider.notifier).setAutoMix(true);
      await tester.pumpAndSettle();
      // Albums played straight through still join gapless.
      expect(item().enabled, isTrue);
      expect(item().value, isTrue);
      expect(item().subtitle, contains('an album that plays straight through'));

      container.read(settingsProvider.notifier).setAutoMixAlbumsStraight(false);
      await tester.pumpAndSettle();
      expect(item().enabled, isFalse);
      expect(item().value, isFalse);
      expect(tester.takeException(), isNull);

      final catalog = SettingsSearchCatalog(
        AppLocalizations.of(tester.element(gapless)),
      );
      expect(
        catalog.playback.any(
          (entry) => entry.matches(SettingsSearchQuery('gapless')),
        ),
        isTrue,
      );
    });

    testWidgets('Compact player is a Material option ($mornye)', (
      tester,
    ) async {
      SharedPreferences.setMockInitialValues({});
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final container = ProviderContainer(
        overrides: [
          initialSettingsProvider.overrideWithValue(const AppSettings()),
        ],
      );
      addTearDown(container.dispose);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            theme: mornye
                ? MornyeTheme.build(Brightness.dark, accent: MornyeAccent.blue)
                : AppTheme.light(),
            locale: const Locale('en'),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: const PlaybackSettingsPage(
              section: PlaybackSettingsSection.playerScreen,
            ),
          ),
        ),
      );
      final compact = find.text('Compact player');
      await tester.scrollUntilVisible(
        compact,
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      final item = tester.widget<SettingsSwitchItem>(
        find.byWidgetPredicate(
          (widget) =>
              widget is SettingsSwitchItem && widget.title == 'Compact player',
        ),
      );
      expect(item.value, isFalse);
      expect(item.enabled, !mornye);
      if (!mornye) {
        await tester.tap(compact);
        await tester.pumpAndSettle();
        expect(container.read(settingsProvider).compactPlayer, isTrue);
        expect(
          AppSettings.fromJson(
            container.read(settingsProvider).toJson(),
          ).compactPlayer,
          isTrue,
        );
      }
      expect(tester.takeException(), isNull);
    });
  }
}
