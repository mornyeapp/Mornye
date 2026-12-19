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
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/utils/exclusive_output_labels.dart';
import 'package:mornye/utils/settings_search_catalog.dart';
import 'package:mornye/widgets/discord_presence_settings.dart';
import 'package:mornye/widgets/settings_category_row.dart';
import 'package:mornye/widgets/settings_group.dart';
import 'package:mornye/widgets/settings_previews_playback.dart';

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
  // A moved row opens its own part; the rest stay on the landing.
  expect(
    find.text(l10n.libraryPlayback, skipOffstage: false),
    section == null ? findsWidgets : findsNothing,
  );
  // An account card has no row of the service's bare name; its glow shows.
  final found = find.text(label).evaluate().isNotEmpty
      ? find.text(label)
      : find.byKey(ValueKey('settings-highlight:$label'));
  expect(found, findsWidgets);
  final rect = tester.getRect(found.first);
  expect(rect.top, greaterThanOrEqualTo(0));
  expect(rect.bottom, lessThanOrEqualTo(_phone.height));
}

void main() {
  final l10n = lookupAppLocalizations(const Locale('en'));
  // The catalog a Material phone searches.
  final labels = {
    for (final entry in SettingsSearchCatalog(
      l10n,
      androidAudio: true,
      mornye: false,
    ).playback)
      entry.targetLabel,
  };

  setUp(() => debugAndroidAudioSettingsOverride = true);
  tearDown(() => debugAndroidAudioSettingsOverride = null);

  for (final label in labels) {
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
    for (final (title, section) in [
      (l10n.playbackSound, PlaybackSettingsSection.sound),
      (l10n.nowPlayingUpNext, PlaybackSettingsSection.upNext),
      (l10n.playbackControls, PlaybackSettingsSection.controls),
      (l10n.playbackPlayerScreen, PlaybackSettingsSection.playerScreen),
    ]) {
      final row = find.widgetWithText(SettingsCategoryRow, title);
      final page = find.byWidgetPredicate(
        (widget) => widget is PlaybackSettingsPage && widget.section == section,
        skipOffstage: false,
      );
      await tester.scrollUntilVisible(
        row,
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(row);
      await tester.pumpAndSettle();
      expect(page, findsOneWidget, reason: title);
      await pageBack(tester);
      await tester.pumpAndSettle();
      expect(page, findsNothing, reason: title);
      expect(row, findsOneWidget, reason: title);
    }
  });

  testWidgets('a merged part reads as one page of labelled groups', (
    tester,
  ) async {
    List<String> headings() => [
      for (final header in tester.widgetList<SettingsSectionHeader>(
        find.byType(SettingsSectionHeader),
      ))
        header.title,
    ];
    // Tall enough to build every group of the part at once.
    Future<void> show(PlaybackSettingsSection section) async {
      await _pump(tester, PlaybackSettingsPage(section: section));
      tester.view.physicalSize = const Size(390, 4000);
      await tester.pumpAndSettle();
    }

    await show(PlaybackSettingsSection.sound);
    expect(headings(), [l10n.nowPlayingVolume, l10n.sectionAudioOutput]);
    await show(PlaybackSettingsSection.upNext);
    expect(headings(), [
      l10n.playbackSongChanges,
      l10n.queueAutoplay,
      l10n.sectionPlaybackQueue,
    ]);
  });

  testWidgets('the accounts sit on the landing under the parts', (
    tester,
  ) async {
    await _pump(tester, const PlaybackSettingsPage());
    tester.view.physicalSize = const Size(390, 4000);
    await tester.pumpAndSettle();
    expect(find.byType(SettingsCategoryRow), findsNWidgets(7));
    final accounts = tester.getRect(find.text(l10n.playbackAccounts));
    final lastPart = tester.getRect(find.text(l10n.listeningStats));
    expect(accounts.top, greaterThan(lastPart.bottom));
    for (final service in ['Last.fm', 'Libre.fm', 'ListenBrainz']) {
      expect(find.textContaining(service), findsWidgets, reason: service);
    }
    // The accounts read as one connected group: 2dp between every row.
    final rows = [
      for (final row in find.byType(ConnectedGroupRow).evaluate())
        tester.getRect(
          find
              .descendant(
                of: find.byWidget(row.widget),
                matching: find.byType(Material),
              )
              .first,
        ),
    ]..sort((a, b) => a.top.compareTo(b.top));
    expect(rows.length, greaterThanOrEqualTo(3));
    for (var i = 1; i < rows.length; i++) {
      expect(rows[i].top - rows[i - 1].bottom, 2, reason: 'row $i');
    }
  });

  testWidgets('Discord in the run of accounts has the short description', (
    tester,
  ) async {
    await _pump(
      tester,
      const Scaffold(
        body: DiscordPresenceSettings(
          run: (first: true, last: false),
          brief: true,
        ),
      ),
    );
    expect(find.text(l10n.discordPresenceBrief), findsOneWidget);
    expect(find.text(l10n.discordPresenceDescription), findsNothing);
    expect(find.byType(ConnectedGroupRow), findsOneWidget);
    expect(find.byType(SettingsGroup), findsNothing);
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

  // A tablet used to keep one long page; it now lists the phone's parts.
  testWidgets('a tablet lists the same parts as a phone', (tester) async {
    await _pump(tester, const PlaybackSettingsPage());
    tester.view.physicalSize = const Size(1200, 1600);
    await tester.pumpAndSettle();
    expect(find.byType(SettingsCategoryRow), findsNWidgets(7));
    expect(find.text(l10n.playbackControls), findsOneWidget);
    expect(find.text(l10n.libraryPlaybackNormalization), findsNothing);
  });

  group('on a computer', () {
    setUp(() {
      debugAndroidAudioSettingsOverride = false;
      debugDesktopPlatformOverride = true;
    });
    tearDown(() => debugDesktopPlatformOverride = null);

    Future<void> show(
      WidgetTester tester, [
      PlaybackSettingsSection? section,
    ]) async {
      await _pump(tester, PlaybackSettingsPage(section: section));
      tester.view.physicalSize = const Size(1000, 4000);
      await tester.pumpAndSettle();
    }

    testWidgets('Controls names only what a computer has', (tester) async {
      await show(tester);
      expect(find.text(l10n.playbackControlsComputer), findsOneWidget);
      expect(find.text(l10n.playbackControlsComputerHint), findsOneWidget);
      expect(find.text(l10n.playbackControls), findsNothing);

      await show(tester, PlaybackSettingsSection.controls);
      expect(find.text(l10n.playbackShuffleWhenEmpty), findsOneWidget);
      expect(find.text(l10n.playbackPauseOnMute), findsNothing);
      expect(find.text(l10n.playbackVibration), findsNothing);
      expect(find.byType(HeadphonesPreview), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('Sound keeps the output device rows', (tester) async {
      await show(tester, PlaybackSettingsSection.sound);
      expect(find.text(l10n.sectionAudioOutput), findsOneWidget);
      expect(find.text(exclusiveOutputLabels(l10n).title), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('the player screen leaves out the touch-only lyrics row', (
      tester,
    ) async {
      await show(tester, PlaybackSettingsSection.playerScreen);
      expect(find.text(l10n.compactPlayer), findsOneWidget);
      expect(find.text(l10n.autoHideLyricsControls), findsNothing);
    });
  });
}
