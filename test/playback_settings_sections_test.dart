import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:mornye/l10n/app_localizations.dart';
import 'package:mornye/models/settings.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/screens/settings/places/place_parts.dart';
import 'package:mornye/screens/settings/places/settings_place.dart';
import 'package:mornye/screens/settings/playback_settings_page.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/utils/settings_search_catalog.dart';
import 'package:mornye/widgets/discord_presence_settings.dart';
import 'package:mornye/widgets/settings_group.dart';

import 'support/settings_part_page.dart';

const _phone = Size(390, 844);

/// The parts whose rows the playback settings give.
const _parts = {
  SettingsPart.player,
  SettingsPart.sound,
  SettingsPart.upNext,
  SettingsPart.controls,
  SettingsPart.output,
  SettingsPart.accounts,
};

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

/// [part] on a page tall enough to build every row at once.
Future<void> _pumpWhole(
  WidgetTester tester,
  SettingsPart part, {
  AppSettings settings = const AppSettings(),
  double width = 390,
}) => _pump(
  tester,
  SettingsPartPage(part, key: UniqueKey()),
  settings: settings,
  size: Size(width, 4000),
);

/// The page a search opened shows [label] on screen.
void _expectLanded(WidgetTester tester, String label) {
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
  // The catalog a Material phone searches, by the part that has each row.
  final rows = {
    for (final MapEntry(key: part, value: entries) in settingsPartEntries(
      l10n,
      SettingsSearchCatalog(l10n, androidAudio: true, mornye: false),
    ).entries)
      if (_parts.contains(part))
        for (final entry in entries) entry.targetLabel: part,
  };

  setUp(() => debugAndroidAudioSettingsOverride = true);
  tearDown(() => debugAndroidAudioSettingsOverride = null);

  for (final MapEntry(key: label, value: part) in rows.entries) {
    for (final cover in ['default', 'fullscreen']) {
      testWidgets(
        'a search for "$label" lands on it in ${part.name} ($cover)',
        (tester) async {
          // Each cover style hides rows the other uses; search still shows
          // them.
          await _pump(
            tester,
            SettingsPartPage(part, target: label),
            settings: AppSettings(playerCoverStyle: cover),
          );
          _expectLanded(tester, label);
        },
      );
    }
  }

  testWidgets('a part reads as one page of labelled groups', (tester) async {
    List<String> headings() => [
      for (final header in tester.widgetList<SettingsSectionHeader>(
        find.byType(SettingsSectionHeader),
      ))
        header.title,
    ];

    await _pumpWhole(tester, SettingsPart.sound);
    expect(headings(), [l10n.playbackLoudness, l10n.playbackVolumeBar]);
    await _pumpWhole(tester, SettingsPart.output);
    expect(headings(), [l10n.outputPlayThrough, l10n.outputHeadphones]);
    // Rare and diagnostic groups come last.
    await _pumpWhole(tester, SettingsPart.upNext);
    expect(headings(), [
      l10n.playbackSongChanges,
      l10n.queueAutoplay,
      l10n.sectionPlaybackQueue,
      l10n.songAnalysis,
    ]);
    await _pumpWhole(tester, SettingsPart.controls);
    expect(headings(), [
      l10n.playbackAutomation,
      l10n.settingsSpokenSection,
      l10n.playbackVibration,
      l10n.listeningStats,
      l10n.sectionPlayer,
    ]);
    await _pumpWhole(tester, SettingsPart.player);
    expect(headings().last, l10n.playbackOwnArtwork);
  });

  for (final (name, size) in [
    // Wide enough for the pre-amp value beside its label in the test font.
    ('phone', const Size(412, 915)),
    ('tablet', const Size(1200, 1600)),
  ]) {
    testWidgets('every option of a part shows by scrolling alone on a $name', (
      tester,
    ) async {
      // Each switch on, so the rows that hang on it show too.
      const on = AppSettings(
        playbackNormalization: true,
        confirmLoudVolume: true,
        autoMix: true,
        autoplay: true,
        autoplayPersonalization: true,
        songAnalysis: true,
        musicHaptics: true,
        usbBitPerfect: true,
        usbDirect: true,
        playerCoverStyle: 'default',
      );
      for (final (part, titles) in [
        (
          SettingsPart.sound,
          [
            l10n.equalizerTitle,
            l10n.playbackTempoTitle,
            l10n.libraryPlaybackNormalization,
            l10n.playbackNormalizationBoost,
            l10n.confirmLoudVolume,
            l10n.confirmLoudVolumeLevel,
            l10n.precisePlayerVolume,
          ],
        ),
        (
          SettingsPart.output,
          [
            l10n.outputAutomatic,
            l10n.outputUsbDac,
            l10n.outputUsbDirect,
            l10n.outputHiResPlayer,
            l10n.usbMaxSampleRate,
            l10n.audioInfoBitDepth,
            l10n.usbDsdOverPcm,
            l10n.outputFilter,
            l10n.outputBuffer,
            l10n.outputUsbTransfers,
            l10n.usbFixedVolume,
            l10n.spatialAudio,
            l10n.newPlaybackEngine,
            l10n.skipSilence,
          ],
        ),
        (
          SettingsPart.upNext,
          [
            l10n.gaplessPlayback,
            'AutoMix',
            l10n.autoplayFromLibrary,
            l10n.autoplayRandomness,
            l10n.autoplayPersonalization,
            l10n.autoplayResetLearning,
            l10n.queuePlaysFirst,
            l10n.queueNoDuplicates,
            l10n.queueLock,
            l10n.songAnalysis,
          ],
        ),
        (
          SettingsPart.controls,
          [
            l10n.playbackOnHeadphonesConnected,
            l10n.playbackPauseOnMute,
            l10n.playbackShuffleWhenEmpty,
            l10n.playbackStopWhenCleared,
            l10n.settingsSkipBack,
            l10n.settingsSkipForward,
            l10n.settingsResumeRewind,
            l10n.musicHaptics,
            l10n.listeningStats,
            l10n.libraryExternalPlayer,
            l10n.libraryBuiltInPreviewPlayer,
          ],
        ),
        (
          SettingsPart.player,
          [
            l10n.playerCoverStyleCard,
            l10n.playerCoverStyleFullScreen,
            l10n.playerCoverSize,
            l10n.landscapeLyricsArtwork,
            l10n.autoHideLyricsControls,
            l10n.compactPlayer,
            l10n.motionArtwork,
            l10n.playerMovingBackground,
            l10n.trackArtworkFolder,
          ],
        ),
      ]) {
        await _pump(
          tester,
          SettingsPartPage(part, key: UniqueKey()),
          settings: on,
          size: size,
        );
        for (final title in titles) {
          // The row itself, not a group heading of the same name.
          final row = find.byElementPredicate(
            (element) =>
                element.widget is Text &&
                (element.widget as Text).data == title &&
                element
                        .findAncestorWidgetOfExactType<
                          SettingsSectionHeader
                        >() ==
                    null,
          );
          final page = find.byType(Scrollable).first;
          for (var step = 0; step < 40 && row.evaluate().isEmpty; step++) {
            await tester.drag(page, const Offset(0, -200));
            await tester.pump();
          }
          expect(row, findsWidgets, reason: '$part $title');
        }
        expect(tester.takeException(), isNull, reason: '$part');
      }
    });
  }

  testWidgets('Sound has an output part only where a device has one', (
    tester,
  ) async {
    debugDesktopPlatformOverride = false;
    addTearDown(() => debugDesktopPlatformOverride = null);
    late WidgetRef widgetRef;
    await _pump(
      tester,
      Consumer(
        builder: (context, ref, _) {
          widgetRef = ref;
          return const SizedBox();
        },
      ),
    );
    List<SettingsPart> parts() =>
        settingsPlaceParts(widgetRef, SettingsPlace.sound);
    expect(parts(), contains(SettingsPart.output));
    debugAndroidAudioSettingsOverride = false;
    expect(parts(), [SettingsPart.sound]);
    // The search then has no output row to lead to either.
    expect(
      settingsPartEntries(
        l10n,
        SettingsSearchCatalog(l10n, mornye: false),
      )[SettingsPart.output],
      isNull,
    );
  });

  testWidgets('the accounts read as one connected group', (tester) async {
    await _pumpWhole(tester, SettingsPart.accounts);
    for (final service in ['Last.fm', 'Libre.fm', 'ListenBrainz']) {
      expect(find.textContaining(service), findsWidgets, reason: service);
    }
    // 2dp between every row.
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

  testWidgets('another app playing leaves Controls with the player choice', (
    tester,
  ) async {
    await _pumpWhole(
      tester,
      SettingsPart.controls,
      settings: const AppSettings(playerMode: 'external'),
    );
    expect(find.text(l10n.libraryExternalPlayer), findsOneWidget);
    expect(find.text(l10n.libraryBuiltInPreviewPlayer), findsOneWidget);
    expect(find.text(l10n.playbackExternalHidden), findsOneWidget);
    expect(find.text(l10n.playbackShuffleWhenEmpty), findsNothing);
    expect(find.text(l10n.listeningStats), findsNothing);
  });

  testWidgets('Mornye keeps the single Playback page on a phone', (
    tester,
  ) async {
    await _pump(tester, const PlaybackSettingsPage(), mornye: true);
    // Rows from what Material splits into separate parts.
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

  group('on a computer', () {
    setUp(() {
      debugAndroidAudioSettingsOverride = false;
      debugDesktopPlatformOverride = true;
    });
    tearDown(() => debugDesktopPlatformOverride = null);

    testWidgets('Controls names only what a computer has', (tester) async {
      await _pumpWhole(tester, SettingsPart.controls, width: 1000);
      expect(find.text(l10n.playbackShuffleWhenEmpty), findsOneWidget);
      expect(find.text(l10n.playbackPauseOnSleep), findsOneWidget);
      expect(find.text(l10n.playbackPauseOnSleepDescription), findsOneWidget);
      expect(find.text(l10n.playbackPauseOnMute), findsNothing);
      expect(find.text(l10n.playbackOnHeadphonesConnected), findsNothing);
      expect(find.text(l10n.playbackVibration), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('Output has the output device rows', (tester) async {
      await _pumpWhole(tester, SettingsPart.output, width: 1000);
      expect(find.text(l10n.outputPlayThrough), findsOneWidget);
      expect(find.text(l10n.outputAutomatic), findsOneWidget);
      expect(find.text(l10n.outputExclusive), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a search for exclusive output lands in Output', (
      tester,
    ) async {
      final label = l10n.outputExclusive;
      expect(playbackSectionFor(l10n, label), PlaybackSettingsSection.output);
      expect(
        playbackSectionFor(l10n, l10n.windowsDolbyEngine),
        PlaybackSettingsSection.output,
      );
      await _pump(tester, SettingsPartPage(SettingsPart.output, target: label));
      expect(find.byKey(ValueKey('settings-highlight:$label')), findsOneWidget);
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

    testWidgets('the player part leaves out the phone player options', (
      tester,
    ) async {
      await _pumpWhole(tester, SettingsPart.player, width: 1000);
      for (final title in phonePlayerRows()) {
        expect(find.text(title, skipOffstage: false), findsNothing);
      }
      expect(find.text(l10n.playerCoverStyle), findsNothing);
      expect(find.text(l10n.sectionLyrics), findsNothing);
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
