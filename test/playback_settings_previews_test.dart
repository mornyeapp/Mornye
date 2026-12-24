import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/models/settings.dart';
import 'package:mornye/providers/extension_provider.dart';
import 'package:mornye/providers/local_library_provider.dart';
import 'package:mornye/providers/podcast_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/screens/settings/playback_settings_page.dart';
import 'package:mornye/screens/settings/podcasts_settings_page.dart';
import 'package:mornye/services/playback_output_volume.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/settings_search_catalog.dart';
import 'package:mornye/widgets/settings_group.dart';
import 'package:mornye/widgets/settings_previews.dart';
import 'package:mornye/widgets/settings_previews_playback.dart';

import 'support/preview_ink.dart';

class _Library extends LocalLibraryNotifier {
  @override
  LocalLibraryState build() => LocalLibraryState();
}

class _Extensions extends ExtensionNotifier {
  @override
  ExtensionState build() => const ExtensionState();
}

// Wide enough for the pre-amp value next to its label in the test font.
const _phone = Size(412, 915);
const _tablet = Size(1200, 1600);
final _l10n = lookupAppLocalizations(const Locale('en'));

Future<ProviderContainer> _pump(
  WidgetTester tester,
  Widget page, {
  AppSettings settings = const AppSettings(),
  bool mornye = false,
  Size size = _phone,
}) async {
  SharedPreferences.setMockInitialValues({});
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final container = ProviderContainer(
    overrides: [
      initialSettingsProvider.overrideWithValue(settings),
      localLibraryProvider.overrideWith(_Library.new),
      extensionProvider.overrideWith(_Extensions.new),
      podcastDownloadsSizeProvider.overrideWith((ref) async => 0),
      notificationPermissionRequestProvider.overrideWithValue(() async => true),
      podcastFolderPickerProvider.overrideWithValue(
        (title, current) async => null,
      ),
    ],
  );
  addTearDown(container.dispose);
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        theme: mornye ? MornyeTheme.build(Brightness.dark) : AppTheme.light(),
        localizationsDelegates: appLocalizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: page,
      ),
    ),
  );
  await tester.pumpAndSettle();
  return container;
}

/// Scrolls until [finder] is built; it may match more than once.
Future<void> _show(WidgetTester tester, Finder finder) async {
  final page = find.byType(Scrollable).first;
  for (var step = 0; step < 60 && finder.evaluate().isEmpty; step++) {
    await tester.drag(page, const Offset(0, -200));
    await tester.pump();
  }
  await tester.ensureVisible(finder.first);
  await tester.pumpAndSettle();
}

Future<void> _tap(WidgetTester tester, String text) async {
  await _show(tester, find.text(text));
  await tester.tap(find.text(text).first);
  await tester.pumpAndSettle();
}

T _one<T extends Widget>(WidgetTester tester) =>
    tester.widget<T>(find.byType(T, skipOffstage: false));

// A fresh page each pump, so a long part starts at its top again.
Widget _part(PlaybackSettingsSection section) =>
    PlaybackSettingsPage(key: UniqueKey(), section: section);

/// Every settled state of each drawing, with the height of its box.
List<(String, double, List<Widget>)> _drawings() {
  List<Widget> flags(int count, Widget Function(List<bool> on) build) => [
    for (var mask = 0; mask < 1 << count; mask++)
      build([for (var i = 0; i < count; i++) mask & (1 << i) != 0]),
  ];
  return [
    (
      'normalization',
      NormalizationPreview.height,
      [
        const NormalizationPreview(
          on: false,
          album: false,
          boost: false,
          preamp: 0,
        ),
        for (final album in [false, true])
          for (final boost in [false, true])
            for (final preamp in [-15.0, 0.0, 6.0])
              NormalizationPreview(
                on: true,
                album: album,
                boost: boost,
                preamp: preamp,
              ),
      ],
    ),
    (
      'loud volume',
      LoudVolumePreview.height,
      [
        for (final on in [false, true])
          for (final level in [60, 70, 80, 90])
            LoudVolumePreview(on: on, level: level),
      ],
    ),
    (
      'fine volume',
      FineVolumePreview.height,
      [
        for (final fine in [false, true]) FineVolumePreview(fine: fine),
      ],
    ),
    (
      'spatial audio',
      SpatialAudioPreview.height,
      [
        for (final on in [false, true]) SpatialAudioPreview(on: on),
      ],
    ),
    (
      'skip silence',
      SkipSilencePreview.height,
      [
        for (final skipping in [false, true])
          SkipSilencePreview(skipping: skipping),
      ],
    ),
    (
      'output path',
      OutputPathPreview.height,
      [
        for (final path in OutputPath.values)
          for (final usb in [false, true])
            OutputPathPreview(path: path, usb: usb),
      ],
    ),
    (
      'song change',
      SongChangePreview.height,
      [
        for (final mode in TransitionPreviewMode.values)
          for (final length in [0.0, 0.27, 1.0])
            SongChangePreview(mode: mode, blendLength: length),
      ],
    ),
    (
      'autoplay',
      AutoplayPreview.height,
      [
        for (final on in [false, true])
          for (final randomness in [0.0, 1.0])
            AutoplayPreview(on: on, randomness: randomness),
      ],
    ),
    (
      'queue',
      QueuePreview.height,
      [...flags(2, (f) => QueuePreview(noDuplicates: f[0], locked: f[1]))],
    ),
    (
      'headphones',
      HeadphonesPreview.height,
      [
        for (final mode in ['off', 'after_disconnect', 'always'])
          HeadphonesPreview(mode: mode),
      ],
    ),
    (
      'recents',
      RecentsStopPreview.height,
      [
        for (final stops in [false, true]) RecentsStopPreview(stops: stops),
      ],
    ),
    (
      'skip buttons',
      SkipButtonsPreview.height,
      [
        for (final back in [5, 60])
          for (final forward in [5, 60])
            for (final rewind in [false, true])
              SkipButtonsPreview(back: back, forward: forward, rewind: rewind),
      ],
    ),
    (
      'haptics',
      HapticsPreview.height,
      [
        const HapticsPreview(on: false, sensitivity: 0.5, strength: 0.5),
        for (final sensitivity in [0.0, 0.5, 1.0])
          for (final strength in [0.0, 1.0])
            HapticsPreview(
              on: true,
              sensitivity: sensitivity,
              strength: strength,
            ),
      ],
    ),
    (
      'lyrics view',
      LyricsViewPreview.height,
      [
        ...flags(
          3,
          (f) =>
              LyricsViewPreview(compact: f[0], autoHide: f[1], artBeside: f[2]),
        ),
      ],
    ),
    (
      'radio tab',
      RadioTabPreview.height,
      [
        for (final on in [false, true]) RadioTabPreview(on: on),
      ],
    ),
    (
      'episodes',
      EpisodesPreview.height,
      [
        ...flags(
          4,
          (f) => EpisodesPreview(
            check: f[0],
            notify: f[1],
            download: f[2],
            removePlayed: f[3],
          ),
        ),
      ],
    ),
  ];
}

void main() {
  setUp(() {
    debugAndroidAudioSettingsOverride = true;
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(
      const MethodChannel('com.zarz.mornye/spatial_audio'),
      (call) async => null,
    );
  });
  tearDown(() {
    debugAndroidAudioSettingsOverride = null;
    FinePlayerVolume.instance.value = null;
  });

  // First: the saved fine volume loads once per run, in this test's zone.
  testWidgets('precise volume shows its steps in its own row', (tester) async {
    await _pump(tester, _part(PlaybackSettingsSection.volume));
    await _show(tester, find.text(_l10n.precisePlayerVolume));
    expect(_one<FineVolumePreview>(tester).fine, isFalse);
    expect(find.text(_l10n.precisePlayerVolumeShortHint), findsOneWidget);

    await _tap(tester, _l10n.precisePlayerVolume);
    expect(FinePlayerVolume.instance.value, 100);
    expect(_one<FineVolumePreview>(tester).fine, isTrue);
  });

  testWidgets('Volume draws leveling and the loud limit from the settings', (
    tester,
  ) async {
    await _pump(tester, _part(PlaybackSettingsSection.volume));
    expect(_one<NormalizationPreview>(tester).on, isFalse);
    expect(find.text(_l10n.playbackNormalizationHint), findsOneWidget);
    expect(find.text(_l10n.libraryPlaybackNormalizationSubtitle), findsNothing);

    await _tap(tester, _l10n.libraryPlaybackNormalization);
    expect(_one<NormalizationPreview>(tester).on, isTrue);
    expect(_one<NormalizationPreview>(tester).album, isFalse);

    expect(_one<LoudVolumePreview>(tester).on, isTrue);
    expect(_one<LoudVolumePreview>(tester).level, 80);
    await _tap(tester, '70%');
    expect(_one<LoudVolumePreview>(tester).level, 70);
  });

  testWidgets('bit-perfect output draws leveling off', (tester) async {
    await _pump(
      tester,
      _part(PlaybackSettingsSection.volume),
      settings: const AppSettings(
        playbackNormalization: true,
        usbBitPerfect: true,
      ),
    );
    expect(_one<NormalizationPreview>(tester).on, isFalse);
  });

  testWidgets('Between songs draws the blend length and bit-perfect pauses', (
    tester,
  ) async {
    await _pump(
      tester,
      _part(PlaybackSettingsSection.upNext),
      settings: const AppSettings(autoMix: true, autoMixDuration: 60),
    );
    var preview = _one<SongChangePreview>(tester);
    expect(preview.mode, TransitionPreviewMode.blend);
    expect(preview.blendLength, 1);

    await _pump(
      tester,
      _part(PlaybackSettingsSection.upNext),
      settings: const AppSettings(autoMix: true, usbBitPerfect: true),
    );
    preview = _one<SongChangePreview>(tester);
    expect(preview.mode, TransitionPreviewMode.pause);
    expect(blendLengthOf(0), lessThan(blendLengthOf(30)));
  });

  testWidgets('Up next reveals randomness with Autoplay and draws the queue', (
    tester,
  ) async {
    await _pump(tester, _part(PlaybackSettingsSection.upNext));
    expect(_one<AutoplayPreview>(tester).on, isFalse);
    expect(find.text(_l10n.autoplayRandomness), findsNothing);

    await _tap(tester, _l10n.autoplayFromLibrary);
    expect(_one<AutoplayPreview>(tester).on, isTrue);
    expect(find.text(_l10n.autoplayRandomness), findsOneWidget);
    // Personalization below the revealed slider kept its place and value.
    expect(find.text(_l10n.autoplayPersonalizationHint), findsOneWidget);

    await _show(tester, find.byType(QueuePreview));
    expect(_one<QueuePreview>(tester).noDuplicates, isFalse);
    await _tap(tester, _l10n.queueNoDuplicates);
    expect(_one<QueuePreview>(tester).noDuplicates, isTrue);
    await _tap(tester, _l10n.queueLock);
    expect(_one<QueuePreview>(tester).locked, isTrue);
  });

  testWidgets('Controls draw headphones, skip buttons and vibration', (
    tester,
  ) async {
    await _pump(tester, _part(PlaybackSettingsSection.controls));
    expect(_one<HeadphonesPreview>(tester).mode, 'off');
    await _tap(tester, _l10n.playbackHeadphonesAlways);
    expect(_one<HeadphonesPreview>(tester).mode, 'always');
    expect(find.text(_l10n.playbackHeadphonesAlwaysHint), findsOneWidget);
    expect(
      find.text(_l10n.playbackOnHeadphonesConnectedDescription),
      findsNothing,
    );

    // Android: the recents drawing sits inside its own row.
    expect(_one<RecentsStopPreview>(tester).stops, isFalse);
    await _tap(tester, _l10n.playbackStopWhenCleared);
    expect(_one<RecentsStopPreview>(tester).stops, isTrue);

    final skips = _one<SkipButtonsPreview>(tester);
    expect((skips.back, skips.forward), (15, 30));
    expect(_one<HapticsPreview>(tester).on, isFalse);
    await _tap(tester, _l10n.musicHaptics);
    expect(_one<HapticsPreview>(tester).on, isTrue);
  });

  testWidgets('Player screen draws the lyrics view', (tester) async {
    await _pump(tester, _part(PlaybackSettingsSection.playerScreen));
    var lyrics = _one<LyricsViewPreview>(tester);
    expect((lyrics.autoHide, lyrics.compact), (true, false));
    await _tap(tester, _l10n.compactPlayer);
    lyrics = _one<LyricsViewPreview>(tester);
    expect(lyrics.compact, isTrue);
  });

  testWidgets('Audio output draws the path sound takes', (tester) async {
    await _pump(tester, _part(PlaybackSettingsSection.output));
    await _show(tester, find.byType(OutputPathPreview));
    expect(_one<SpatialAudioPreview>(tester).on, isTrue);
    expect(_one<SkipSilencePreview>(tester).skipping, isFalse);
    expect(_one<OutputPathPreview>(tester).path, OutputPath.mixed);
    await _show(tester, find.text(_l10n.usbBitPerfectHint));
    expect(find.text(_l10n.usbBitPerfectDescription), findsNothing);

    await _pump(
      tester,
      _part(PlaybackSettingsSection.output),
      settings: const AppSettings(usbBitPerfect: true, usbDirect: true),
    );
    await _show(tester, find.byType(OutputPathPreview));
    final path = _one<OutputPathPreview>(tester);
    expect((path.path, path.usb), (OutputPath.direct, true));
    await _show(tester, find.text(_l10n.usbHardwareVolume));
    expect(find.text(_l10n.usbDirectHint), findsOneWidget);

    await _pump(
      tester,
      _part(PlaybackSettingsSection.output),
      settings: const AppSettings(usbBitPerfect: true),
    );
    await _show(tester, find.byType(OutputPathPreview));
    expect(_one<OutputPathPreview>(tester).path, OutputPath.untouched);
  });

  testWidgets('Podcasts draws the Radio tab and the episode rules', (
    tester,
  ) async {
    await _pump(tester, const PodcastsSettingsPage());
    expect(_one<RadioTabPreview>(tester).on, isTrue);
    await _tap(tester, _l10n.settingsRadioTab);
    expect(_one<RadioTabPreview>(tester).on, isFalse);

    var episodes = _one<EpisodesPreview>(tester);
    expect((episodes.check, episodes.download), (true, false));
    await _tap(tester, _l10n.settingsPodcastAutoDownload);
    episodes = _one<EpisodesPreview>(tester);
    expect(episodes.download, isTrue);
  });

  testWidgets('Mornye keeps the pages without drawings', (tester) async {
    await _pump(tester, const PlaybackSettingsPage(), mornye: true);
    expect(find.byType(NormalizationPreview), findsNothing);
    expect(find.byType(RecentsStopPreview), findsNothing);
    await _show(tester, find.text(_l10n.playbackStopWhenCleared));
    expect(find.text(_l10n.playbackStopWhenClearedDescription), findsWidgets);
    expect(find.text(_l10n.playbackStopWhenClearedHint), findsNothing);

    await _pump(tester, const PodcastsSettingsPage(), mornye: true);
    expect(find.byType(RadioTabPreview), findsNothing);
    expect(find.byType(EpisodesPreview), findsNothing);
  });

  // A tablet used to keep Playback without drawings; it now shows the
  // phone's parts with their drawings and short hints.
  testWidgets('a tablet shows the drawings in Playback\'s parts', (
    tester,
  ) async {
    await _pump(
      tester,
      const PlaybackSettingsPage(section: PlaybackSettingsSection.volume),
      size: _tablet,
    );
    expect(find.byType(NormalizationPreview), findsOneWidget);
    await _pump(
      tester,
      const PlaybackSettingsPage(section: PlaybackSettingsSection.controls),
      size: _tablet,
    );
    expect(find.byType(RecentsStopPreview), findsOneWidget);
    await _show(tester, find.text(_l10n.playbackStopWhenCleared));
    expect(find.text(_l10n.playbackStopWhenClearedHint), findsWidgets);
    expect(find.text(_l10n.playbackStopWhenClearedDescription), findsNothing);
  });

  test('a Material catalog leaves out Mornye rows and finds fine volume', () {
    Set<String> labels({bool? mornye}) => {
      for (final entry in SettingsSearchCatalog(
        _l10n,
        androidAudio: true,
        mornye: mornye,
      ).playback)
        entry.targetLabel,
    };
    final mornyeRow = _l10n.motionArtworkFullScreen;
    expect(labels(mornye: false), isNot(contains(mornyeRow)));
    expect(labels(mornye: true), contains(mornyeRow));
    expect(labels(), contains(mornyeRow));
    for (final mornye in [true, false]) {
      expect(labels(mornye: mornye), contains(_l10n.playerMovingBackground));
    }
    expect(labels(mornye: false), contains(_l10n.precisePlayerVolume));
    expect({
      for (final entry in SettingsSearchCatalog(_l10n).playback)
        entry.targetLabel,
    }, isNot(contains(_l10n.precisePlayerVolume)));
  });

  // Last: the app's fonts stay loaded for the rest of the file.
  group('in the fonts the app ships', () {
    setUpAll(() async {
      for (final (family, asset) in [
        ('MaterialIcons', 'fonts/MaterialIcons-Regular.otf'),
        ('Google Sans Flex', 'assets/fonts/GoogleSansFlex.ttf'),
        (
          'packages/mornye_symbols/MornyeSymbolsRounded',
          'packages/mornye_symbols/fonts/MornyeSymbolsRounded.ttf',
        ),
      ]) {
        await (FontLoader(family)..addFont(rootBundle.load(asset))).load();
      }
    });

    testWidgets('every drawing sits centred in a box that hugs it', (
      tester,
    ) async {
      for (final width in [360.0, 412.0]) {
        tester.view.physicalSize = Size(width, 400);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        for (final (name, height, states) in _drawings()) {
          for (final (index, drawing) in states.indexed) {
            await tester.pumpWidget(
              MaterialApp(
                theme: AppTheme.light(),
                home: Scaffold(
                  body: ListView(
                    children: [
                      SettingsGroup(
                        children: [
                          SettingsPreviewRow(height: height, child: drawing),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            );
            await tester.pumpAndSettle();
            final ink = await previewInk(
              tester,
              find.byType(SettingsPreviewRow),
            );
            expectPreviewFits(ink, reason: '$name state $index at $width');
          }
        }
      }
    });
  });
}
