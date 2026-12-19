import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:mornye/l10n/app_localizations.dart';
import 'package:mornye/models/settings.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/screens/settings/playback_settings_page.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/settings_search_catalog.dart';
import 'package:mornye/widgets/settings_category_row.dart';
import 'package:mornye/widgets/settings_group.dart';
import 'package:mornye/widgets/settings_page_intro.dart';

import 'support/page_back.dart';

const _phone = Size(390, 844);

Future<void> _pump(
  WidgetTester tester,
  Widget page, {
  bool mornye = false,
  AppSettings settings = const AppSettings(),
}) async {
  SharedPreferences.setMockInitialValues({});
  tester.view.physicalSize = _phone;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [initialSettingsProvider.overrideWithValue(settings)],
      child: MaterialApp(
        theme: mornye ? MornyeTheme.build(Brightness.dark) : AppTheme.light(),
        locale: const Locale('en'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: page,
      ),
    ),
  );
  await tester.pumpAndSettle();
}

/// The page a search opened shows [label] on screen.
Future<void> _expectLanded(WidgetTester tester, String label) async {
  final l10n = lookupAppLocalizations(const Locale('en'));
  final section = playbackSectionFor(l10n, label);
  expect(
    find.byType(SettingsPageIntro, skipOffstage: false),
    findsOneWidget,
    reason: 'every phone page starts with its intro',
  );
  // A moved row opens its own part; the rest stay on the landing.
  expect(
    find.text(l10n.libraryPlayback, skipOffstage: false),
    section == null ? findsWidgets : findsNothing,
  );
  final found = find.text(label);
  expect(found, findsWidgets);
  final rect = tester.getRect(found.first);
  expect(rect.top, greaterThanOrEqualTo(0));
  expect(rect.bottom, lessThanOrEqualTo(_phone.height));
}

void main() {
  final l10n = lookupAppLocalizations(const Locale('en'));
  final labels = {
    for (final entry in SettingsSearchCatalog(
      l10n,
      androidAudio: true,
    ).playback)
      entry.targetLabel,
  };

  setUp(() => debugAndroidAudioSettingsOverride = true);
  tearDown(() => debugAndroidAudioSettingsOverride = null);

  // Mornye rows: a Material page has never shown them.
  final mornyeOnly = {
    l10n.playerMovingBackground,
    l10n.motionArtworkFullScreen,
  };

  for (final label in labels.difference(mornyeOnly)) {
    for (final cover in ['default', 'fullscreen']) {
      testWidgets('a search for "$label" lands on it on a phone ($cover)', (
        tester,
      ) async {
        // Each cover style hides rows the other uses; search still shows them.
        await _pump(
          tester,
          SettingsSearchHighlightScope(
            targetLabel: label,
            child: const PlaybackSettingsPage(),
          ),
          settings: AppSettings(playerCoverStyle: cover),
        );
        await _expectLanded(tester, label);
      });
    }
  }
  testWidgets('every part of the landing opens its page and comes back', (
    tester,
  ) async {
    await _pump(tester, const PlaybackSettingsPage());
    expect(find.text(l10n.playbackIntro), findsOneWidget);
    for (final (title, intro) in [
      (l10n.nowPlayingVolume, l10n.playbackVolumeIntro),
      (l10n.sectionAudioOutput, l10n.playbackOutputIntro),
      (l10n.playbackSongChanges, l10n.playbackSongChangesIntro),
      (l10n.nowPlayingUpNext, l10n.playbackUpNextIntro),
      (l10n.playbackControls, l10n.playbackControlsIntro),
      (l10n.playbackPlayerScreen, l10n.playbackPlayerScreenIntro),
      (l10n.playbackAccounts, l10n.playbackAccountsIntro),
    ]) {
      final row = find.widgetWithText(SettingsCategoryRow, title);
      await tester.scrollUntilVisible(
        row,
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(row);
      await tester.pumpAndSettle();
      expect(find.text(intro), findsOneWidget, reason: title);
      await pageBack(tester);
      await tester.pumpAndSettle();
      expect(find.text(intro, skipOffstage: false), findsNothing);
      expect(row, findsOneWidget, reason: title);
    }
  });

  testWidgets('another app playing leaves the landing with the player choice', (
    tester,
  ) async {
    await _pump(
      tester,
      const PlaybackSettingsPage(),
      settings: const AppSettings(playerMode: 'external'),
    );
    expect(find.byType(SettingsCategoryRow), findsNothing);
    expect(find.text(l10n.libraryExternalPlayer), findsOneWidget);
    expect(find.text(l10n.libraryBuiltInPreviewPlayer), findsOneWidget);
  });

  testWidgets('Mornye keeps the single Playback page on a phone', (
    tester,
  ) async {
    await _pump(tester, const PlaybackSettingsPage(), mornye: true);
    expect(find.byType(SettingsCategoryRow), findsNothing);
    expect(find.byType(SettingsPageIntro), findsNothing);
    expect(find.text(l10n.settingsAdvanced), findsNothing);
    // Rows from what a Material phone splits into separate pages.
    for (final title in [
      l10n.libraryPlaybackNormalization,
      l10n.gaplessPlayback,
      l10n.playbackPauseOnMute,
      l10n.compactPlayer,
      l10n.usbBitPerfect,
    ]) {
      await tester.scrollUntilVisible(
        find.text(title),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text(title), findsOneWidget, reason: title);
    }
    expect(find.text(l10n.settingsAdvanced), findsNothing);
  });

  testWidgets('a tablet keeps the single Playback page', (tester) async {
    await _pump(tester, const PlaybackSettingsPage());
    tester.view.physicalSize = const Size(1200, 1600);
    await tester.pumpAndSettle();
    expect(find.byType(SettingsCategoryRow), findsNothing);
    expect(find.text(l10n.libraryPlaybackNormalization), findsOneWidget);
  });
}
