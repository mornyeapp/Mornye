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
import 'package:mornye/widgets/settings_previews.dart' show PlayerCoverPreview;
import 'package:mornye/widgets/settings_previews_playback.dart';

import 'support/page_back.dart';

const _phone = Size(390, 844);

Future<void> _pump(
  WidgetTester tester,
  Widget page, {
  bool mornye = false,
  AppSettings settings = const AppSettings(),
  Size size = _phone,
}) async {
  SharedPreferences.setMockInitialValues({});
  tester.view.physicalSize = size;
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
    expect(find.text(l10n.playbackSound), findsNothing);
    for (final (title, section) in [
      (l10n.nowPlayingVolume, PlaybackSettingsSection.volume),
      (l10n.sectionAudioOutput, PlaybackSettingsSection.output),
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

    await show(PlaybackSettingsSection.volume);
    expect(headings(), [l10n.playbackLoudness, l10n.playbackVolumeBar]);
    await show(PlaybackSettingsSection.output);
    expect(headings(), [
      l10n.spatialAudio,
      l10n.playbackEngine,
      l10n.playbackUsbDacs,
    ]);
    // Rare and diagnostic groups come last.
    await show(PlaybackSettingsSection.upNext);
    expect(headings(), [
      l10n.playbackSongChanges,
      l10n.queueAutoplay,
      l10n.sectionPlaybackQueue,
      l10n.songAnalysis,
    ]);
    await show(PlaybackSettingsSection.playerScreen);
    expect(headings().last, l10n.playbackOwnArtwork);
  });

  testWidgets('every option of a part shows by scrolling alone', (
    tester,
  ) async {
    // Each switch on, so the rows that hang on it show too.
    const on = AppSettings(
      playbackNormalization: true,
      confirmLoudVolume: true,
      autoplay: true,
      autoplayPersonalization: true,
      songAnalysis: true,
      usbBitPerfect: true,
      usbDirect: true,
    );
    for (final (section, titles) in [
      (
        PlaybackSettingsSection.volume,
        [
          l10n.libraryPlaybackNormalization,
          l10n.playbackNormalizationBoost,
          l10n.confirmLoudVolume,
          l10n.confirmLoudVolumeLevel,
          l10n.precisePlayerVolume,
        ],
      ),
      (
        PlaybackSettingsSection.output,
        [
          l10n.spatialAudio,
          l10n.newPlaybackEngine,
          l10n.skipSilence,
          l10n.usbBitPerfect,
          l10n.usbDirect,
        ],
      ),
      (
        PlaybackSettingsSection.upNext,
        [
          l10n.autoplayRandomness,
          l10n.autoplayPersonalization,
          l10n.queueLock,
          l10n.songAnalysis,
        ],
      ),
      (
        PlaybackSettingsSection.playerScreen,
        [l10n.motionArtwork, l10n.trackArtworkFolder],
      ),
    ]) {
      await _pump(
        tester,
        PlaybackSettingsPage(key: UniqueKey(), section: section),
        settings: on,
        // Wide enough for the pre-amp value beside its label in the test font.
        size: const Size(412, 915),
      );
      for (final title in titles) {
        // The row itself, not a group heading of the same name.
        final row = find.byElementPredicate(
          (element) =>
              element.widget is Text &&
              (element.widget as Text).data == title &&
              element.findAncestorWidgetOfExactType<SettingsSectionHeader>() ==
                  null,
        );
        final page = find.byType(Scrollable).first;
        for (var step = 0; step < 40 && row.evaluate().isEmpty; step++) {
          await tester.drag(page, const Offset(0, -200));
          await tester.pump();
        }
        expect(row, findsWidgets, reason: '$section $title');
      }
    }
  });

  testWidgets('without Android output rows Sound stays one part', (
    tester,
  ) async {
    debugAndroidAudioSettingsOverride = false;
    debugDesktopPlatformOverride = false;
    addTearDown(() => debugDesktopPlatformOverride = null);
    await _pump(tester, const PlaybackSettingsPage());
    expect(find.text(l10n.playbackSound), findsOneWidget);
    expect(find.text(l10n.sectionAudioOutput), findsNothing);
    for (final label in [l10n.precisePlayerVolume, l10n.spatialAudio]) {
      expect(
        playbackSectionFor(l10n, label),
        PlaybackSettingsSection.sound,
        reason: label,
      );
    }
  });

  testWidgets('the accounts sit on the landing under the parts', (
    tester,
  ) async {
    await _pump(tester, const PlaybackSettingsPage());
    tester.view.physicalSize = const Size(390, 4000);
    await tester.pumpAndSettle();
    expect(find.byType(SettingsCategoryRow), findsNWidgets(8));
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
  });

  // A tablet used to keep one long page; it now lists the phone's parts.
  testWidgets('a tablet lists the same parts as a phone', (tester) async {
    await _pump(tester, const PlaybackSettingsPage());
    tester.view.physicalSize = const Size(1200, 1600);
    await tester.pumpAndSettle();
    expect(find.byType(SettingsCategoryRow), findsNWidgets(8));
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

    testWidgets('a search for exclusive output opens Sound', (tester) async {
      final label = exclusiveOutputLabels(l10n).title;
      expect(playbackSectionFor(l10n, label), PlaybackSettingsSection.sound);
      expect(
        playbackSectionFor(l10n, l10n.windowsDolbyEngine),
        PlaybackSettingsSection.sound,
      );
      await _pump(
        tester,
        SettingsSearchHighlightScope(
          targetLabel: label,
          child: const PlaybackSettingsPage(),
        ),
      );
      expect(find.text(l10n.libraryPlayback), findsNothing);
      expect(find.text(label), findsOneWidget);
    });

    // The computer's Now Playing has one cover and lyrics layout.
    List<String> phonePlayerRows() => [
      l10n.playerCoverStyleCard,
      l10n.playerCoverStyleFullScreen,
      l10n.playerCoverSize,
      l10n.playerCoverFade,
      l10n.playerCoverWhole,
      l10n.landscapeLyricsArtwork,
      l10n.autoHideLyricsControls,
      l10n.compactPlayer,
    ];

    testWidgets('the player screen leaves out the phone player options', (
      tester,
    ) async {
      await show(tester);
      expect(find.text(l10n.playbackPlayerScreenComputerHint), findsOneWidget);
      expect(find.text(l10n.playbackPlayerScreenHint), findsNothing);

      await show(tester, PlaybackSettingsSection.playerScreen);
      for (final title in phonePlayerRows()) {
        expect(find.text(title, skipOffstage: false), findsNothing);
      }
      expect(find.text(l10n.playerCoverStyle), findsNothing);
      expect(find.text(l10n.sectionLyrics), findsNothing);
      expect(find.byType(PlayerCoverPreview), findsNothing);
      expect(find.byType(LyricsViewPreview), findsNothing);
      // What moves and the listener's own artwork still apply.
      expect(find.text(l10n.motionArtwork), findsWidgets);
      expect(find.text(l10n.playerMovingBackground), findsOneWidget);
      expect(find.text(l10n.playerMovingBackgroundHint), findsOneWidget);
      expect(find.text(l10n.trackArtworkFolder), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('Mornye keeps only the moving background', (tester) async {
      await _pump(tester, const PlaybackSettingsPage(), mornye: true);
      tester.view.physicalSize = const Size(1000, 12000);
      await tester.pumpAndSettle();
      for (final title in phonePlayerRows()) {
        expect(find.text(title, skipOffstage: false), findsNothing);
      }
      expect(find.text(l10n.playerMovingBackground), findsOneWidget);
      expect(find.text(l10n.motionArtwork), findsWidgets);
      expect(tester.takeException(), isNull);
    });

    testWidgets('search lists none of them', (tester) async {
      final titles = SettingsSearchCatalog(
        l10n,
      ).playback.map((entry) => entry.title).toSet();
      for (final title in [l10n.playerCoverStyle, ...phonePlayerRows()]) {
        expect(titles, isNot(contains(title)), reason: title);
      }
      expect(titles, contains(l10n.motionArtwork));
      expect(titles, contains(l10n.playerMovingBackground));
    });
  });
}
