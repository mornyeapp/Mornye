import 'dart:async';

import 'package:audio_service/audio_service.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/controllers/player_metadata_controller.dart';
import 'package:mornye/l10n/app_localizations.dart';
import 'package:mornye/models/settings.dart';
import 'package:mornye/providers/lyrics_translation_provider.dart';
import 'package:mornye/providers/music_player_provider.dart';
import 'package:mornye/providers/runtime_profile_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/providers/transcript_provider.dart';
import 'package:mornye/services/lyrics_ai_client.dart';
import 'package:mornye/services/lyrics_translation.dart';
import 'package:mornye/services/spoken_transcript.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/utils/playback_seek_preview.dart';
import 'package:mornye/widgets/desktop/desktop_page_controls.dart'
    show DesktopCheckRow;
import 'package:mornye/widgets/desktop/desktop_sheet_controls.dart'
    show DesktopSheetChoiceRow;
import 'package:mornye/widgets/mini_player.dart';
import 'package:mornye/widgets/mornye_player_actions_sheet.dart';
import 'package:mornye/widgets/playback_seek_slider.dart';
import 'package:mornye/widgets/playback_tempo_sheet.dart';
import 'package:mornye/widgets/player_kinds/player_chapters_sheet.dart';
import 'package:mornye/widgets/player_kinds/player_kind_state.dart';
import 'package:mornye/widgets/player_kinds/player_kind_widgets.dart';
import 'package:mornye/widgets/player_kinds/player_sleep_timer.dart';
import 'package:mornye/widgets/player_kinds/player_transcript.dart';
import 'package:mornye/widgets/player_lyrics.dart';
import 'package:mornye/widgets/player_playback_controls.dart';
import 'package:mornye/widgets/settings_group.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/menu_flow.dart' show backButton, openSurfaces;
import 'support/tooltip_finder.dart';

/// No translation is saved yet.
class _NoTranslations extends LyricsTranslationCache {
  @override
  Future<LyricsTranslationResult?> read(String key) async => null;
}

class _Jobs extends TranscriptJobs {
  final translated = <String>[];

  /// A translation goes on for as long as this is open.
  final writing = Completer<void>();

  @override
  TranscriptProgress? build() => null;

  @override
  Future<void> translate(
    TranscriptTranslation request,
    String title,
    LyricsAiConfig config,
  ) {
    translated.add(request.language.code);
    return writing.future;
  }
}

class _Player extends MusicPlayerController {
  _Player({this.itemEnd = true, this.mode = SleepTimerMode.off, this.endsAt});

  final bool itemEnd;
  final SleepTimerMode mode;
  final DateTime? endsAt;
  final calls = <String>[];

  @override
  Future<void> seek(Duration position) async =>
      calls.add('seek:${position.inSeconds}');

  @override
  Future<void> togglePlayPause(bool isPlaying) async =>
      calls.add(isPlaying ? 'pause' : 'play');

  @override
  Future<void> next() async => calls.add('next');

  @override
  Future<void> previous() async => calls.add('previous');

  @override
  Future<void> skipBack() async => calls.add('back');

  @override
  Future<void> skipForward() async => calls.add('forward');

  @override
  Future<void> skipToChapter(int index) async => calls.add('chapter:$index');

  @override
  Future<void> setCollectionSpeed(double? speed) async =>
      calls.add('collectionSpeed:$speed');

  @override
  Future<void> setSongTempo(SongTempo? tempo) async => calls.add(
    tempo == null
        ? 'songTempo:null'
        : 'songTempo:${tempo.speed},${tempo.keepPitch},${tempo.pitch}',
  );

  @override
  bool get canSleepAtItemEnd => itemEnd;

  @override
  SleepTimerMode get sleepTimerMode => mode;

  @override
  bool get sleepAtEndOfSong => mode == SleepTimerMode.endOfItem;

  @override
  DateTime? get sleepTimerEndsAt => endsAt;

  @override
  void setSleepTimer(Duration duration) =>
      calls.add('sleep:${duration.inMinutes}');

  @override
  void setSleepTimerEndOfSong() => calls.add('sleepItem');

  @override
  void setSleepTimerEndOfChapter() => calls.add('sleepChapter');

  @override
  void cancelSleepTimer() => calls.add('sleepOff');
}

class _TimedPlayer extends _Player {
  @override
  DateTime? get sleepTimerEndsAt => DateTime(2026, 1, 1, 22, 45);
}

const _song = MediaItem(
  id: 'song',
  title: 'Song',
  artist: 'Artist',
  duration: Duration(minutes: 3),
);

const _station = MediaItem(
  id: 'radio:station-1',
  title: 'Example FM',
  artist: 'Now on air',
  extras: {
    'kind': 'radio',
    'collectionId': 'station-1',
    'liveTitle': 'Now on air',
    'source': 'https://radio.example.com/stream',
  },
);

const _episode = MediaItem(
  id: 'episode-1',
  title: 'Episode',
  artist: 'Example Show',
  duration: Duration(hours: 1, minutes: 30),
  extras: {'kind': 'episode', 'collectionId': 'show-1'},
);

const _bookPart = MediaItem(
  id: 'book-1:part-1',
  title: 'Part one',
  artist: 'Example Author',
  duration: Duration(minutes: 40),
  extras: {'kind': 'book', 'collectionId': 'book-1'},
);

const _chapters = [
  MediaChapter(title: 'Opening', start: Duration.zero),
  MediaChapter(title: 'Middle', start: Duration(seconds: 60)),
  MediaChapter(title: '', start: Duration(seconds: 120)),
];

ThemeData _theme(bool mornye) =>
    mornye ? MornyeTheme.build(Brightness.dark) : AppTheme.light();

const _settings = AppSettings(skipBackSeconds: 15, skipForwardSeconds: 45);

/// Pumps [child] for [item] playing on [player], with the handler's values
/// given directly.
Future<ProviderContainer> _pump(
  WidgetTester tester, {
  required bool mornye,
  required MediaItem item,
  required _Player player,
  required Widget child,
  List<MediaChapter> chapters = const [],
  double? collectionSpeed,
  SongTempo? songTempo,
  List<MediaItem>? queue,
  AppSettings settings = _settings,
  bool settle = false,
  String? transcript,
  bool sleepTimer = true,
  bool pausedBySleep = false,
}) async {
  SharedPreferences.setMockInitialValues({});
  tester.view.physicalSize = const Size(420, 900);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final container = ProviderContainer(
    overrides: [
      initialSettingsProvider.overrideWithValue(settings),
      speechModelInstalledProvider.overrideWith((ref) async => false),
      transcriptProvider.overrideWith(
        (ref, item) async =>
            transcript == null ? null : parseTranscript(transcript),
      ),
      translatedTranscriptProvider.overrideWith((ref, request) async => null),
      transcriptJobsProvider.overrideWith(_Jobs.new),
      lyricsTranslationCacheProvider.overrideWithValue(_NoTranslations()),
      lyricsAiKeyProvider.overrideWith((ref, provider) async => 'test-key'),
      currentMediaItemProvider.overrideWithBuild(
        (ref, notifier) => Stream.value(item),
      ),
      playQueueProvider.overrideWith((ref) => Stream.value(queue ?? [item])),
      playbackStateProvider.overrideWith((ref) => const Stream.empty()),
      playbackPlayingProvider.overrideWithValue(!settle),
      playbackLoadingProvider.overrideWithValue(false),
      playbackPositionProvider.overrideWithValue(const Duration(seconds: 90)),
      musicPlayerControllerProvider.overrideWithValue(player),
      playerChaptersProvider.overrideWithValue(chapters),
      playerCollectionSpeedProvider.overrideWithValue(collectionSpeed),
      playerSongTempoProvider.overrideWithValue(songTempo),
      playerSleepModeProvider.overrideWithValue(player.mode),
      playerPausedBySleepProvider.overrideWithValue(pausedBySleep),
      sleepTimerAvailableProvider.overrideWithValue(sleepTimer),
      playerStationProvider.overrideWith((ref, id) => null),
      playerStationFavoriteProvider.overrideWith((ref, id) => false),
      mornyeLiquidGlassProvider.overrideWithValue(false),
      backdropBlurEnabledProvider.overrideWithValue(false),
    ],
  );
  addTearDown(container.dispose);
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        theme: _theme(mornye),
        locale: const Locale('en'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        // The playing timeline keeps moving; the player rests here. The
        // mini player runs its entrance, paused.
        home: TickerMode(
          enabled: settle,
          child: Scaffold(body: child),
        ),
      ),
    ),
  );
  if (settle) {
    await tester.pumpAndSettle();
  } else {
    await tester.pump();
    await tester.pump();
  }
  return container;
}

Widget _controls(MediaItem item, {ColorScheme? scheme}) => Builder(
  builder: (context) {
    final metadata = PlayerMetadataController();
    final preview = PlaybackSeekPreview();
    return SingleChildScrollView(
      child: PlayerPlaybackControls(
        mediaId: item.id,
        duration: item.duration ?? Duration.zero,
        seekPreview: preview,
        colorScheme: scheme ?? Theme.of(context).colorScheme,
        metadata: metadata,
        showPlaybackModes: false,
        kind: mediaKindOf(item),
      ),
    );
  },
);

/// The transcript with its options over the end of the text, as a computer
/// and Material phones show it.
Widget _transcript(PlaybackSeekPreview preview) => Builder(
  builder: (context) {
    final scheme = Theme.of(context).colorScheme;
    return PlayerTranscript(
      seekPreview: preview,
      colorScheme: scheme,
      options: TranscriptOptionsButton(colorScheme: scheme),
    );
  },
);

AppLocalizations _l10n(WidgetTester tester) =>
    AppLocalizations.of(tester.element(find.byType(Scaffold).first));

const _rememberKey = ValueKey('playback-tempo-remember');

/// The Remember for this song, show or book switch of the speed sheet.
SettingsSwitchItem _remember(WidgetTester tester) =>
    tester.widget<SettingsSwitchItem>(find.byKey(_rememberKey));

/// A button that opens [open] with the pumped context.
Widget _opener(Future<void> Function(BuildContext context) open) => Builder(
  builder: (context) => Center(
    child: TextButton(
      onPressed: () => open(context),
      child: const Text('Open'),
    ),
  ),
);

void main() {
  for (final mornye in [false, true]) {
    final style = mornye ? 'Mornye' : 'Material';

    testWidgets(
      '$style: audiobook transcript seeks and keeps chapters accessible',
      (tester) async {
        final player = _Player();
        final preview = PlaybackSeekPreview();
        addTearDown(preview.dispose);
        await _pump(
          tester,
          mornye: mornye,
          item: _bookPart,
          player: player,
          chapters: _chapters,
          settle: true,
          transcript: '[01:30.00]A sentence\n[01:35.00]Next sentence',
          child: _transcript(preview),
        );
        expect(find.byType(SyncedLyricsView), findsOneWidget);
        // The text starts at once, with no title row above it.
        expect(find.text('Transcript'), findsNothing);
        await tester.tap(find.text('A sentence', findRichText: true).first);
        await tester.pump();
        expect(player.calls, contains('seek:90'));
        final options = find.byKey(const ValueKey('transcript-options'));
        double fill() => tester
            .widget<IconButton>(
              find.descendant(of: options, matching: find.byType(IconButton)),
            )
            .style!
            .backgroundColor!
            .resolve({})!
            .a;
        expect(fill(), moreOrLessEquals(0.16, epsilon: 0.01));
        await tester.tap(options);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 40));
        // Material eases the fill as the menu opens; Mornye swaps it.
        expect(
          fill(),
          mornye
              ? moreOrLessEquals(0.85, epsilon: 0.01)
              : allOf(greaterThan(0.17), lessThan(0.84)),
        );
        await tester.pumpAndSettle();
        expect(fill(), moreOrLessEquals(0.85, epsilon: 0.01));
        if (!mornye) {
          // Each action is a page of the menu, with the way back to it.
          for (final (row, page) in [
            ('Text Size and Timing', 'Subtitle timing'),
            ('Chapters', 'Opening'),
          ]) {
            await tester.tap(find.text(row).last);
            await tester.pumpAndSettle();
            expect(find.text(page), findsOneWidget);
            expect(openSurfaces(), 1);
            await tester.tap(backButton());
            await tester.pumpAndSettle();
          }
        }
        await tester.tap(find.text('Chapters').last);
        await tester.pumpAndSettle();
        expect(find.text('Opening'), findsOneWidget);
        await tester.tapAt(const Offset(10, 10));
        await tester.pumpAndSettle();
        expect(find.text('Opening'), findsNothing);
        expect(find.byType(SyncedLyricsView), findsOneWidget);
      },
    );

    testWidgets('$style: a transcript is translated after a language and a '
        'question', (tester) async {
      final preview = PlaybackSeekPreview();
      addTearDown(preview.dispose);
      final container = await _pump(
        tester,
        mornye: mornye,
        item: _episode,
        player: _Player(),
        settle: true,
        transcript: '[00:01.00]A sentence\n[00:05.00]Next sentence',
        child: _transcript(preview),
      );
      final jobs = container.read(transcriptJobsProvider.notifier) as _Jobs;
      Future<void> tap(Finder target) async {
        await tester.tap(target);
        await tester.pumpAndSettle();
      }

      await tap(find.byKey(const ValueKey('transcript-options')));
      await tap(find.text('Translate Into…'));
      expect(openSurfaces(), 1);
      await tap(find.byKey(const ValueKey('lyrics-language-ar')));
      expect(find.textContaining('Provider charges may apply'), findsOneWidget);
      expect(openSurfaces(), 1);
      if (!mornye) {
        // Back from the question is the list, and from there the menu.
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        await tap(find.byKey(const ValueKey('lyrics-language-ar')));
        await tap(find.text('Cancel').hitTestable());
        await tap(backButton());
        expect(jobs.translated, isEmpty);
        await tap(find.text('Translate Into…'));
        await tap(find.byKey(const ValueKey('lyrics-language-ar')));
      }
      await tap(find.text('AI Translation').hitTestable());
      // The sheet does not wait for the translation.
      expect(openSurfaces(), 0);
      expect(jobs.translated, ['ar']);
      jobs.writing.complete();
      await tester.pumpAndSettle();
      expect(container.read(settingsProvider).playerShowTranslation, isTrue);
    });

    testWidgets(
      '$style: podcast transcript offers optional model before download',
      (tester) async {
        final preview = PlaybackSeekPreview();
        addTearDown(preview.dispose);
        final container = await _pump(
          tester,
          mornye: mornye,
          item: _episode,
          player: _Player(),
          settle: true,
          child: _transcript(preview),
        );
        expect(find.text('Import Subtitles'), findsOneWidget);
        // Without a transcript or chapters the menu has nothing to add.
        expect(find.byKey(const ValueKey('transcript-options')), findsNothing);
        await tester.tap(find.text('Download Whisper Base (60 MB)'));
        await tester.pumpAndSettle();
        expect(find.textContaining('Hugging Face'), findsOneWidget);
        await tester.tap(find.text('Cancel'));
        await tester.pumpAndSettle();
        expect(container.read(transcriptJobsProvider), isNull);
      },
    );

    testWidgets('$style: a song keeps its timeline and track buttons', (
      tester,
    ) async {
      final player = _Player();
      await _pump(
        tester,
        mornye: mornye,
        item: _song,
        player: player,
        child: _controls(_song),
      );
      final l10n = _l10n(tester);
      expect(find.byType(PlaybackSeekSlider), findsOneWidget);
      expect(find.byKey(const ValueKey('player-live-mark')), findsNothing);
      expect(find.byKey(const ValueKey('player-speed-chip')), findsNothing);
      expect(findByTooltip(l10n.playerSkipBack(15)), findsNothing);
      await tester.tap(findByTooltip(l10n.nowPlayingPreviousTrack));
      await tester.tap(findByTooltip(l10n.nowPlayingNextTrack));
      expect(player.calls, ['previous', 'next']);
      expect(tester.takeException(), isNull);
    });

    testWidgets('$style: a station shows Live and changes station', (
      tester,
    ) async {
      final player = _Player(itemEnd: false);
      await _pump(
        tester,
        mornye: mornye,
        item: _station,
        player: player,
        child: _controls(_station),
      );
      final l10n = _l10n(tester);
      expect(find.byKey(const ValueKey('player-live-mark')), findsOneWidget);
      expect(find.text(l10n.playerLiveBadge), findsOneWidget);
      expect(find.byType(PlaybackSeekSlider), findsNothing);
      expect(find.byKey(const ValueKey('player-speed-chip')), findsNothing);
      expect(find.byKey(const ValueKey('playback-tempo-badge')), findsNothing);
      await tester.tap(findByTooltip(l10n.playerPreviousStation));
      await tester.tap(findByTooltip(l10n.playerNextStation));
      expect(player.calls, ['previous', 'next']);
      expect(tester.takeException(), isNull);
    });

    for (final item in [_song, _station, _episode]) {
      testWidgets('$style: ${item.title} '
          '${mornye ? 'does not say' : 'says'} the sleep timer paused it', (
        tester,
      ) async {
        await _pump(
          tester,
          mornye: mornye,
          item: item,
          player: _Player(),
          pausedBySleep: true,
          child: _controls(item),
        );
        expect(
          find.text(_l10n(tester).nowPlayingSleepTimerPaused),
          mornye ? findsNothing : findsOneWidget,
        );
        // Talk keeps its speed in reach.
        expect(
          find.byKey(const ValueKey('player-speed-chip')),
          item == _episode ? findsOneWidget : findsNothing,
        );
        expect(tester.takeException(), isNull);
      });
    }

    testWidgets('$style: a station line shows what is on air', (tester) async {
      await _pump(
        tester,
        mornye: mornye,
        item: _station,
        player: _Player(itemEnd: false),
        child: PlayerKindSubtitle(item: _station),
      );
      expect(find.text('Now on air'), findsOneWidget);
    });

    testWidgets('$style: a station without a live title says Live radio', (
      tester,
    ) async {
      const quiet = MediaItem(
        id: 'radio:station-2',
        title: 'Quiet FM',
        extras: {'kind': 'radio', 'collectionId': 'station-2'},
      );
      await _pump(
        tester,
        mornye: mornye,
        item: quiet,
        player: _Player(itemEnd: false),
        child: PlayerKindSubtitle(item: quiet),
      );
      expect(find.text(_l10n(tester).playerLiveRadio), findsOneWidget);
    });

    testWidgets('$style: talk skips by the configured seconds', (tester) async {
      final player = _Player();
      await _pump(
        tester,
        mornye: mornye,
        item: _episode,
        player: player,
        child: _controls(_episode),
      );
      final l10n = _l10n(tester);
      expect(find.byType(PlaybackSeekSlider), findsOneWidget);
      expect(find.byKey(const ValueKey('player-speed-chip')), findsOneWidget);
      await tester.tap(findByTooltip(l10n.playerSkipBack(15)));
      await tester.tap(findByTooltip(l10n.playerSkipForward(45)));
      // Previous and next stay, by episode without chapters.
      await tester.tap(findByTooltip(l10n.playerPreviousEpisode));
      await tester.tap(findByTooltip(l10n.playerNextEpisode));
      expect(player.calls, ['back', 'forward', 'previous', 'next']);
      expect(findByTooltip(l10n.nowPlayingNextTrack), findsNothing);
      if (!mornye) {
        // Hours count for a long episode.
        expect(find.text('1:30:00'), findsOneWidget);
        expect(find.text('1:30'), findsOneWidget);
      }
      expect(tester.takeException(), isNull);
    });

    testWidgets('$style: previous and next move by chapter when there are', (
      tester,
    ) async {
      await _pump(
        tester,
        mornye: mornye,
        item: _bookPart,
        player: _Player(),
        chapters: _chapters,
        child: _controls(_bookPart),
      );
      final l10n = _l10n(tester);
      expect(findByTooltip(l10n.playerPreviousChapter), findsOneWidget);
      expect(findByTooltip(l10n.playerNextChapter), findsOneWidget);
    });

    testWidgets('$style: the chapter line shows only with chapters', (
      tester,
    ) async {
      await _pump(
        tester,
        mornye: mornye,
        item: _episode,
        player: _Player(),
        child: const PlayerChapterLine(color: Colors.grey),
      );
      expect(find.byKey(const ValueKey('player-chapter-line')), findsNothing);
    });

    testWidgets('$style: the chapter sheet jumps to a chapter', (tester) async {
      final player = _Player();
      await _pump(
        tester,
        mornye: mornye,
        item: _episode,
        player: player,
        chapters: _chapters,
        child: const Center(child: PlayerChapterLine(color: Colors.grey)),
      );
      final l10n = _l10n(tester);
      // At 1:30 the second chapter plays.
      expect(find.text('Middle'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('player-chapter-line')));
      await tester.pumpAndSettle();
      expect(find.text(l10n.playerChapters), findsOneWidget);
      expect(find.text('Opening'), findsOneWidget);
      // A chapter without a title takes its number.
      expect(find.text(l10n.playerChapterNumber(3)), findsOneWidget);
      expect(find.text('2:00'), findsOneWidget);
      await tester.tap(find.text(l10n.playerChapterNumber(3)));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 16));
      expect(player.calls, ['chapter:2']);
      if (!mornye) {
        // The check moves to the chapter tapped before the sheet closes.
        expect(find.text(l10n.playerChapters), findsOneWidget);
        expect(
          tester
              .widget<SettingsChoiceMark>(
                find.descendant(
                  of: find.byKey(const ValueKey('player-chapter-2')),
                  matching: find.byType(SettingsChoiceMark),
                ),
              )
              .selected,
          isTrue,
        );
      }
      await tester.pumpAndSettle();
      expect(find.text(l10n.playerChapters), findsNothing);
    });

    testWidgets('$style: a computer lists chapters as small rows only in '
        'Mornye', (tester) async {
      debugDesktopPlatformOverride = true;
      addTearDown(() => debugDesktopPlatformOverride = null);
      final player = _Player();
      await _pump(
        tester,
        mornye: mornye,
        item: _episode,
        player: player,
        chapters: _chapters,
        child: const PlayerChaptersList(),
      );
      final rows = find.byType(DesktopSheetChoiceRow);
      if (!mornye) {
        expect(rows, findsNothing);
        expect(find.byType(SettingsItem), findsNWidgets(_chapters.length));
        return;
      }
      expect(find.byType(SettingsItem), findsNothing);
      expect(rows, findsNWidgets(_chapters.length));
      expect(tester.getSize(rows.first).height, DesktopSheetChoiceRow.height);
      // At 1:30 the second chapter plays and carries the check.
      expect(
        tester.widgetList<DesktopSheetChoiceRow>(rows).map((r) => r.selected),
        [false, true, false],
      );
      expect(find.text('2:00'), findsOneWidget);
      await tester.tap(find.text('Opening'));
      await tester.pump();
      expect(player.calls, ['chapter:0']);
      expect(tester.takeException(), isNull);
    });

    testWidgets('$style: the speed sheet keeps a show its own speed', (
      tester,
    ) async {
      final player = _Player();
      final container = await _pump(
        tester,
        mornye: mornye,
        item: _episode,
        player: player,
        child: _opener(showPlaybackTempoSheet),
      );
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
      final l10n = _l10n(tester);
      expect(find.text(l10n.playerSpeedForShow), findsOneWidget);
      // Voices keep their own pitch, so the sheet is only Speed.
      expect(find.text(l10n.playbackTempoSpeed), findsOneWidget);
      expect(find.text(l10n.playbackTempoTitle), findsNothing);
      expect(find.text(l10n.playbackTempoKeepPitch), findsNothing);
      expect(find.text(l10n.playbackTempoPitch), findsNothing);
      await tester.tap(find.text('1.5x').hitTestable().first);
      await tester.pumpAndSettle();
      expect(player.calls, ['collectionSpeed:1.5']);
      expect(container.read(settingsProvider).playbackSpeed, 1);
    });

    testWidgets('$style: a kept speed can return to the app speed', (
      tester,
    ) async {
      final player = _Player();
      await _pump(
        tester,
        mornye: mornye,
        item: _bookPart,
        player: player,
        collectionSpeed: 1.25,
        child: _opener(showPlaybackTempoSheet),
      );
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
      final l10n = _l10n(tester);
      expect(find.text(l10n.playerSpeedForBook), findsOneWidget);
      expect(find.text(l10n.playbackTempoRememberBook), findsOneWidget);
      expect(
        find.text(l10n.playbackTempoRememberSpokenDescription('1x')),
        findsOneWidget,
      );
      expect(_remember(tester).value, isTrue);
      await tester.tap(find.byKey(_rememberKey));
      await tester.pumpAndSettle();
      expect(player.calls, ['collectionSpeed:null']);
    });

    testWidgets('$style: a show can keep the app speed as its own', (
      tester,
    ) async {
      final player = _Player();
      await _pump(
        tester,
        mornye: mornye,
        item: _episode,
        player: player,
        settings: _settings.copyWith(playbackSpeed: 1.25),
        child: _opener(showPlaybackTempoSheet),
      );
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
      expect(
        find.text(_l10n(tester).playbackTempoRememberShow),
        findsOneWidget,
      );
      expect(_remember(tester).value, isFalse);
      await tester.tap(find.byKey(_rememberKey));
      await tester.pumpAndSettle();
      expect(player.calls, ['collectionSpeed:1.25']);
    });

    testWidgets('$style: a song remembers the speed and pitch shown', (
      tester,
    ) async {
      final player = _Player();
      final container = await _pump(
        tester,
        mornye: mornye,
        item: _song,
        player: player,
        settings: _settings.copyWith(
          playbackSpeed: 1.25,
          playbackKeepPitch: false,
          playbackPitch: -1,
        ),
        child: _opener(showPlaybackTempoSheet),
      );
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
      final l10n = _l10n(tester);
      expect(find.text(l10n.playbackTempoRememberSong), findsOneWidget);
      expect(
        find.text(l10n.playbackTempoRememberSongDescription),
        findsOneWidget,
      );
      expect(_remember(tester).value, isFalse);
      await tester.tap(find.byKey(_rememberKey));
      await tester.pumpAndSettle();
      expect(player.calls, ['songTempo:1.25,false,-1.0']);
      expect(container.read(settingsProvider).playbackSpeed, 1.25);
    });

    testWidgets('$style: a remembered song edits and forgets its own values', (
      tester,
    ) async {
      final player = _Player();
      final container = await _pump(
        tester,
        mornye: mornye,
        item: _song,
        player: player,
        songTempo: const SongTempo(speed: 1.5, keepPitch: false, pitch: 2),
        child: _opener(showPlaybackTempoSheet),
      );
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
      expect(_remember(tester).value, isTrue);
      // The song's own values show, not the settings.
      expect(find.text('+2'), findsWidgets);
      await tester.tap(find.text('0.75x').hitTestable().first);
      await tester.pumpAndSettle();
      expect(player.calls, ['songTempo:0.75,false,2.0']);
      expect(container.read(settingsProvider).playbackSpeed, 1);

      final reset = find.text(_l10n(tester).playbackTempoReset);
      await tester.ensureVisible(reset);
      await tester.tap(reset);
      await tester.pumpAndSettle();
      expect(player.calls.last, 'songTempo:1.0,true,0.0');

      await tester.ensureVisible(find.byKey(_rememberKey));
      await tester.tap(find.byKey(_rememberKey));
      await tester.pumpAndSettle();
      expect(player.calls.last, 'songTempo:null');
      expect(container.read(settingsProvider).playbackPitch, 0);
    });

    testWidgets('$style: the tempo label marks a song with its own values', (
      tester,
    ) async {
      final player = _Player();
      await _pump(
        tester,
        mornye: mornye,
        item: _song,
        player: player,
        songTempo: const SongTempo(),
        settings: _settings.copyWith(playbackSpeed: 1.5),
        child: Builder(
          builder: (context) =>
              PlaybackTempoBadge(colorScheme: Theme.of(context).colorScheme),
        ),
      );
      // Kept at normal speed, the label still shows, with its pin.
      expect(find.text('1x'), findsOneWidget);
      expect(find.text('1.5x'), findsNothing);
      expect(
        find.byKey(const ValueKey('playback-tempo-remembered')),
        findsOneWidget,
      );
      final remembered = _l10n(tester).playbackTempoRemembered;
      expect(
        find.byWidgetPredicate(
          (widget) =>
              widget is Semantics &&
              (widget.properties.label?.contains(remembered) ?? false),
        ),
        findsOneWidget,
      );
    });

    testWidgets('$style: a computer remembers a song with its own control', (
      tester,
    ) async {
      debugDesktopPlatformOverride = true;
      addTearDown(() => debugDesktopPlatformOverride = null);
      final player = _Player();
      await _pump(
        tester,
        mornye: mornye,
        item: _song,
        player: player,
        child: _opener(showPlaybackTempoSheet),
      );
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
      final remember = find.byKey(_rememberKey);
      // Mornye's small panel uses a checkbox; Material keeps its switch row.
      expect(
        tester.widget(remember),
        mornye ? isA<DesktopCheckRow>() : isA<SettingsSwitchItem>(),
      );
      await tester.tap(remember);
      await tester.pumpAndSettle();
      expect(player.calls, ['songTempo:1.0,true,0.0']);
    });

    testWidgets('$style: the tempo label follows the settings otherwise', (
      tester,
    ) async {
      final player = _Player();
      await _pump(
        tester,
        mornye: mornye,
        item: _song,
        player: player,
        settings: _settings.copyWith(playbackSpeed: 1.5),
        child: Builder(
          builder: (context) =>
              PlaybackTempoBadge(colorScheme: Theme.of(context).colorScheme),
        ),
      );
      expect(find.text('1.5x'), findsOneWidget);
      expect(
        find.byKey(const ValueKey('playback-tempo-remembered')),
        findsNothing,
      );
    });

    testWidgets('$style: the speed sheet sets the app speed for a song', (
      tester,
    ) async {
      final player = _Player();
      final container = await _pump(
        tester,
        mornye: mornye,
        item: _song,
        player: player,
        child: _opener(showPlaybackTempoSheet),
      );
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
      expect(find.text(_l10n(tester).playerSpeedForShow), findsNothing);
      await tester.tap(find.text('1.5x').hitTestable().first);
      await tester.pumpAndSettle();
      expect(container.read(settingsProvider).playbackSpeed, 1.5);
      expect(player.calls, isEmpty);
    });

    for (final (name, item, chapters, itemEnd, expected, absent) in [
      ('a song', _song, false, true, ['End of song'], ['End of chapter']),
      (
        'a station',
        _station,
        false,
        false,
        <String>[],
        ['End of song', 'End of episode', 'End of chapter'],
      ),
      (
        'an episode with chapters',
        _episode,
        true,
        true,
        ['End of episode', 'End of chapter'],
        ['End of song'],
      ),
      (
        'a book part',
        _bookPart,
        false,
        true,
        ['End of this part'],
        ['End of song', 'End of chapter'],
      ),
    ]) {
      testWidgets('$style: the sleep sheet offers what fits $name', (
        tester,
      ) async {
        final player = _Player(itemEnd: itemEnd);
        await _pump(
          tester,
          mornye: mornye,
          item: item,
          player: player,
          child: _opener(
            (context) => showPlayerSleepTimerSheet(
              context,
              player,
              Theme.of(context).colorScheme,
              kind: mediaKindOf(item),
              chapters: chapters,
            ),
          ),
        );
        await tester.tap(find.text('Open'));
        await tester.pumpAndSettle();
        final l10n = _l10n(tester);
        for (final minutes in [15, 30, 45, 60]) {
          expect(
            find.text(
              mornye
                  ? l10n.nowPlayingSleepTimerMinutes(minutes)
                  : l10n.nowPlayingSleepTimerShortMinutes(minutes),
            ),
            findsOneWidget,
          );
        }
        for (final text in expected) {
          expect(find.text(text), findsOneWidget, reason: text);
        }
        for (final text in absent) {
          expect(find.text(text), findsNothing, reason: text);
        }
        if (expected.isNotEmpty) {
          await tester.tap(find.text(expected.last));
          await tester.pumpAndSettle();
          // The flower's sheet stays a moment, then closes by itself.
          await tester.pump(const Duration(seconds: 2));
          await tester.pumpAndSettle();
          expect(find.text(expected.last), findsNothing);
          expect(player.calls, [
            expected.last == 'End of chapter' ? 'sleepChapter' : 'sleepItem',
          ]);
        }
      });
    }

    for (final wide in [false, true]) {
      testWidgets('$style: a picked sleep length '
          '${mornye ? 'closes the sheet at once' : 'is marked before it closes'}'
          '${wide ? ' on a tablet' : ''}', (tester) async {
        final player = _Player();
        await _pump(
          tester,
          mornye: mornye,
          item: _song,
          player: player,
          child: _opener(
            (context) => showPlayerSleepTimerSheet(
              context,
              player,
              Theme.of(context).colorScheme,
            ),
          ),
        );
        if (wide) {
          tester.view.physicalSize = const Size(1280, 800);
          await tester.pump();
        }
        await tester.tap(find.text('Open'));
        await tester.pumpAndSettle();
        final l10n = _l10n(tester);
        final length = mornye
            ? l10n.nowPlayingSleepTimerMinutes(30)
            : l10n.nowPlayingSleepTimerShortMinutes(30);
        await tester.tap(find.text(length));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 16));
        expect(player.calls, ['sleep:30']);
        if (!mornye) {
          await tester.pump(const Duration(milliseconds: 900));
          expect(find.text(length), findsOneWidget);
          await tester.pump(const Duration(milliseconds: 400));
        }
        await tester.pumpAndSettle();
        expect(player.calls, ['sleep:30']);
        expect(find.text(length), findsNothing);
      });
    }

    testWidgets('$style: the sleep sheet marks a chapter stop', (tester) async {
      final player = _Player(mode: SleepTimerMode.endOfChapter);
      await _pump(
        tester,
        mornye: mornye,
        item: _episode,
        player: player,
        chapters: _chapters,
        child: _opener(
          (context) => showPlayerSleepTimerSheet(
            context,
            player,
            Theme.of(context).colorScheme,
            kind: MediaKind.episode,
            chapters: true,
          ),
        ),
      );
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
      final l10n = _l10n(tester);
      if (mornye) {
        expect(find.text(l10n.playerSleepEndOfChapterActive), findsOneWidget);
      } else {
        expect(find.text(l10n.playerSleepEndOfChapterSet), findsOneWidget);
        expect(
          tester.getSemantics(find.text(l10n.playerSleepEndOfChapter)),
          isSemantics(isButton: true, isSelected: true),
        );
      }
      await tester.tap(
        find.text(
          mornye
              ? l10n.nowPlayingSleepTimerOff
              : l10n.nowPlayingSleepTimerTurnOff,
        ),
      );
      await tester.pumpAndSettle();
      expect(player.calls, ['sleepOff']);
      await tester.pump(const Duration(seconds: 1));
      await tester.pumpAndSettle();
      expect(find.text(l10n.playerSleepEndOfChapter), findsNothing);
    });

    testWidgets('$style: the mini player shows a station on air', (
      tester,
    ) async {
      final player = _Player(itemEnd: false);
      await _pump(
        tester,
        mornye: mornye,
        item: _station,
        player: player,
        settle: true,
        child: const Align(
          alignment: Alignment.bottomCenter,
          child: SizedBox(width: 360, child: MiniPlayer()),
        ),
      );
      final l10n = _l10n(tester);
      expect(find.text('Example FM'), findsOneWidget);
      expect(find.text('Now on air'), findsOneWidget);
      // No progress line can be seen.
      for (final bar in tester.widgetList<LinearProgressIndicator>(
        find.byType(LinearProgressIndicator),
      )) {
        expect(bar.value, anyOf(isNull, 0));
      }
      await tester.tap(findByTooltip(l10n.playerNextStation));
      expect(player.calls, ['next']);
      expect(tester.takeException(), isNull);
    });

    testWidgets('$style: the mini player skips talk back', (tester) async {
      final player = _Player();
      await _pump(
        tester,
        mornye: mornye,
        item: _episode,
        player: player,
        settle: true,
        child: const Align(
          alignment: Alignment.bottomCenter,
          child: SizedBox(width: 360, child: MiniPlayer()),
        ),
      );
      final l10n = _l10n(tester);
      expect(findByTooltip(l10n.nowPlayingNextTrack), findsNothing);
      await tester.tap(findByTooltip(l10n.playerSkipBack(15)));
      expect(player.calls, ['back']);
      expect(tester.takeException(), isNull);
    });

    testWidgets('$style: the mini player keeps Next for a song', (
      tester,
    ) async {
      final player = _Player();
      await _pump(
        tester,
        mornye: mornye,
        item: _song,
        player: player,
        settle: true,
        child: const Align(
          alignment: Alignment.bottomCenter,
          child: SizedBox(width: 360, child: MiniPlayer()),
        ),
      );
      final l10n = _l10n(tester);
      expect(find.text('Artist'), findsOneWidget);
      await tester.tap(findByTooltip(l10n.nowPlayingNextTrack));
      expect(player.calls, ['next']);
    });
  }

  for (final item in [_station, _song]) {
    testWidgets('the menu of a ${mediaKindOf(item).name} on a paired device '
        'has no sleep timer', (tester) async {
      await _pump(
        tester,
        mornye: true,
        item: item,
        player: _Player(),
        sleepTimer: false,
        child: SingleChildScrollView(
          child: MornyePlayerActionsSheet(mediaItem: item),
        ),
      );
      final l10n = _l10n(tester);
      expect(find.text(l10n.equalizerTitle), findsOneWidget);
      expect(find.text(l10n.nowPlayingSleepTimer), findsNothing);
    });
  }

  testWidgets('the sleep timer names its end in the clock of the device', (
    tester,
  ) async {
    final player = _Player(endsAt: DateTime(2026, 1, 1, 21, 30));
    late String shown;
    await _pump(
      tester,
      mornye: false,
      item: _song,
      player: player,
      child: MediaQuery(
        data: const MediaQueryData(alwaysUse24HourFormat: true),
        child: Builder(
          builder: (context) {
            shown = playerSleepTimerSubtitle(context, player)!;
            return const SizedBox();
          },
        ),
      ),
    );
    expect(shown, contains('21:30'));
  });

  testWidgets('a key opens the book from its author line', (tester) async {
    await _pump(
      tester,
      mornye: false,
      item: _bookPart,
      player: _Player(),
      child: const PlayerKindSubtitle(item: _bookPart),
    );
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    // Not among the listener's books here, which the open says.
    expect(find.text(_l10n(tester).playerBookUnavailable), findsOneWidget);
  });

  testWidgets('the Mornye menu of a station has no song or speed entries', (
    tester,
  ) async {
    await _pump(
      tester,
      mornye: true,
      item: _station,
      player: _Player(itemEnd: false),
      child: const SingleChildScrollView(
        child: MornyePlayerActionsSheet(mediaItem: _station),
      ),
    );
    final l10n = _l10n(tester);
    expect(find.text(l10n.playerStationAdd), findsOneWidget);
    expect(find.text(l10n.nowPlayingSleepTimer), findsOneWidget);
    expect(find.text(l10n.playbackTempoTitle), findsNothing);
    expect(find.text(l10n.lyricsShareTitle), findsNothing);
    expect(find.text(l10n.collectionAddToPlaylist), findsNothing);
    expect(find.text(l10n.nowPlayingDetails), findsNothing);
  });

  testWidgets('the Mornye menu of a book offers a bookmark and the book', (
    tester,
  ) async {
    await _pump(
      tester,
      mornye: true,
      item: _bookPart,
      player: _Player(),
      child: const SingleChildScrollView(
        child: MornyePlayerActionsSheet(mediaItem: _bookPart),
      ),
    );
    final l10n = _l10n(tester);
    expect(find.text(l10n.playerAddBookmark), findsOneWidget);
    expect(find.text(l10n.playerGoToBook), findsOneWidget);
    expect(find.text(l10n.playbackTempoSpeed), findsOneWidget);
    expect(find.text(l10n.playbackTempoTitle), findsNothing);
    expect(find.text(l10n.playerMarkPlayed), findsNothing);
    expect(find.text(l10n.collectionAddToPlaylist), findsNothing);
  });

  testWidgets('a book queue shows each part with its length', (tester) async {
    late WidgetRef captured;
    await _pump(
      tester,
      mornye: false,
      item: _bookPart,
      player: _Player(),
      child: Consumer(
        builder: (context, ref, _) {
          captured = ref;
          return const SizedBox();
        },
      ),
    );
    final l10n = _l10n(tester);
    expect(
      playerQueueSubtitle(l10n, captured, _bookPart),
      'Example Author · 40:00',
    );
    expect(playerQueueSubtitle(l10n, captured, _station), l10n.playerLiveRadio);
    expect(playerQueueSubtitle(l10n, captured, _song), 'Artist');
  });

  testWidgets('Part n of m shows when the queue is one book', (tester) async {
    const second = MediaItem(
      id: 'book-1:part-2',
      title: 'Part two',
      extras: {'kind': 'book', 'collectionId': 'book-1'},
    );
    await _pump(
      tester,
      mornye: false,
      item: _bookPart,
      player: _Player(),
      queue: const [_bookPart, second],
      settle: true,
      child: const PlayerBookPartLabel(color: Colors.grey),
    );
    expect(find.text(_l10n(tester).playerPartOf(1, 2)), findsOneWidget);
  });

  test('the player clock counts hours for long items', () {
    expect(formatPlayerClock(59), '0:59');
    expect(formatPlayerClock(600), '10:00');
    expect(formatPlayerClock(3600), '1:00:00');
    expect(formatPlayerClock(5405), '1:30:05');
    expect(formatPlayerClock(-4), '0:00');
  });

  testWidgets('the sleep timer ends in the clock the phone uses', (
    tester,
  ) async {
    late BuildContext context;
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('en'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(alwaysUse24HourFormat: true),
          child: child!,
        ),
        home: Builder(
          builder: (inner) {
            context = inner;
            return const SizedBox();
          },
        ),
      ),
    );
    expect(
      playerSleepTimerSubtitle(context, _TimedPlayer()),
      contains('22:45'),
    );
  });
}
