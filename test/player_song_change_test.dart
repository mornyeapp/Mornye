import 'dart:async';

import 'package:audio_service/audio_service.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/controllers/player_metadata_controller.dart';
import 'package:mornye/l10n/app_localizations.dart';
import 'package:mornye/models/settings.dart';
import 'package:mornye/providers/music_player_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/lyrics_parser.dart';
import 'package:mornye/utils/playback_seek_preview.dart';
import 'package:mornye/widgets/app_loading_indicator.dart';
import 'package:mornye/widgets/audio_quality_badges.dart';
import 'package:mornye/widgets/expressive_playback_transport.dart';
import 'package:mornye/widgets/mornye_playback_button.dart';
import 'package:mornye/widgets/player_kinds/player_kind_state.dart'
    show MediaKind;
import 'package:mornye/widgets/player_lyrics_section.dart';
import 'package:mornye/widgets/player_metadata_title.dart';
import 'package:mornye/widgets/player_playback_controls.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/empty_lyrics_sidecar.dart';
import 'support/fixed_settings.dart';
import 'support/queue_player.dart';

/// A song whose library entry says nothing about its file.
MediaItem _song(int number, {Map<String, Object> known = const {}}) =>
    MediaItem(
      id: 'song$number',
      title: 'Song $number',
      extras: {'source': '/music/song$number.flac', ...known},
    );

void main() {
  const quality = {'format': 'flac', 'bit_depth': 24, 'sample_rate': 96000};
  late Map<String, Completer<Map<String, dynamic>>> files;
  late PlayerMetadataController metadata;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    files = {};
    metadata = PlayerMetadataController(
      sidecar: const EmptyLyricsSidecar(),
      lrcFile: const EmptyLyricsSidecar(),
      readMetadata: (path) => (files[path] = Completer()).future,
      parseLyrics: (raw) async => LyricsParser.parse(raw ?? ''),
    );
  });

  tearDown(() => metadata.dispose());

  void answer(int number, Map<String, dynamic> tags) =>
      files['/music/song$number.flac']!.complete(tags);

  Future<void> pump(
    WidgetTester tester,
    Widget child, {
    bool mornye = false,
  }) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          settingsProvider.overrideWith(
            () => FixedSettingsNotifier(const AppSettings()),
          ),
          playbackStateProvider.overrideWith((_) => const Stream.empty()),
        ],
        child: MaterialApp(
          theme: mornye ? MornyeTheme.build(Brightness.dark) : AppTheme.dark(),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(body: child),
        ),
      ),
    );
    await tester.pump();
  }

  /// How much of [finder] shows, or null where it is not there.
  double? shown(WidgetTester tester, Finder finder) => finder.evaluate().isEmpty
      ? null
      : tester
            .widget<FadeTransition>(
              find
                  .ancestor(of: finder, matching: find.byType(FadeTransition))
                  .first,
            )
            .opacity
            .value;

  for (final mornye in [false, true]) {
    Future<void> reading(
      WidgetTester tester, {
      ValueNotifier<bool>? showing,
    }) async {
      final preview = PlaybackSeekPreview();
      addTearDown(preview.dispose);
      unawaited(metadata.load(_song(1)));
      final section = PlayerLyricsSection(
        metadata: metadata,
        seekPreview: preview,
        colorScheme: const ColorScheme.dark(),
        isActive: true,
      );
      await pump(
        tester,
        showing == null
            ? section
            : ValueListenableBuilder(
                valueListenable: showing,
                child: section,
                builder: (_, enabled, child) =>
                    TickerMode(enabled: enabled, child: child!),
              ),
        mornye: mornye,
      );
    }

    double spinner(WidgetTester tester) => tester
        .widget<Opacity>(
          find.ancestor(
            of: find.byType(AppLoadingIndicator),
            matching: find.byType(Opacity),
          ),
        )
        .opacity;

    testWidgets('reading lyrics waits quietly before fading in the spinner '
        '(Mornye: $mornye)', (tester) async {
      await reading(tester);
      var requests = 0;
      const frame = Duration(microseconds: 8333);
      for (var i = 0; i < 24; i++) {
        await tester.pump(frame);
        if (tester.binding.hasScheduledFrame) requests++;
      }
      expect(requests, 0);
      expect(spinner(tester), 0);
      await tester.pump(const Duration(milliseconds: 325) - frame * 24);
      expect(spinner(tester), closeTo(0.5, 0.01));
      await tester.pump(const Duration(milliseconds: 75));
      expect(spinner(tester), 1);
      expect(tester.binding.hasScheduledFrame, isTrue);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('a hidden lyrics read resumes without restarting its wait '
        '(Mornye: $mornye)', (tester) async {
      final showing = ValueNotifier(true);
      addTearDown(showing.dispose);
      await reading(tester, showing: showing);
      await tester.pump(const Duration(milliseconds: 120));
      showing.value = false;
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(spinner(tester), 0);
      expect(tester.binding.hasScheduledFrame, isFalse);
      showing.value = true;
      await tester.pump();
      expect(spinner(tester), 1);
      expect(tester.binding.hasScheduledFrame, isTrue);
      answer(1, {'lyrics': 'Words'});
      await tester.pumpAndSettle();
      expect(find.byType(AppLoadingIndicator), findsNothing);
      expect(find.text('Words'), findsOneWidget);
    });

    testWidgets('a finished lyrics lookup never starts a leaving spinner '
        '(Mornye: $mornye)', (tester) async {
      await reading(tester);
      await tester.pump(const Duration(milliseconds: 240));
      answer(1, {'lyrics': 'Words'});
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      expect(find.text('Words'), findsOneWidget);
      expect(spinner(tester), 0);
      await tester.pumpAndSettle();
      expect(find.byType(AppLoadingIndicator), findsNothing);
    });

    testWidgets('a new song cannot wake the previous lyrics spinner '
        '(Mornye: $mornye)', (tester) async {
      await reading(tester);
      await tester.pump(const Duration(milliseconds: 220));
      answer(1, {'lyrics': 'Words'});
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 16));
      expect(find.text('Words'), findsOneWidget);
      unawaited(metadata.load(_song(2)));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 48));
      final indicators = find.byType(AppLoadingIndicator);
      final fades = tester.widgetList<Opacity>(
        find.ancestor(of: indicators, matching: find.byType(Opacity)),
      );
      expect(fades, isNotEmpty);
      expect(fades.map((fade) => fade.opacity), everyElement(0));
      await tester.pump(const Duration(milliseconds: 280));
      expect(indicators, findsOneWidget);
      expect(spinner(tester), closeTo(.52, .01));
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('a format read late fades into its own room '
        '(Mornye: $mornye)', (tester) async {
      final preview = PlaybackSeekPreview();
      addTearDown(preview.dispose);
      Widget controls(int number) => Align(
        alignment: Alignment.topCenter,
        child: PlayerPlaybackControls(
          mediaId: 'song$number',
          duration: const Duration(minutes: 3),
          seekPreview: preview,
          colorScheme: const ColorScheme.dark(),
          metadata: metadata,
          phoneLayout: true,
        ),
      );
      unawaited(metadata.load(_song(1)));
      await pump(tester, controls(1), mornye: mornye);
      final pill = find.textContaining(mornye ? 'Lossless' : 'kHz');
      final height = tester.getSize(find.byType(PlayerPlaybackControls)).height;
      expect(shown(tester, pill), isNull);

      answer(1, quality);
      await tester.pump();
      await tester.pump();
      expect(shown(tester, pill), lessThan(0.1));
      expect(
        tester.getSize(find.byType(PlayerPlaybackControls)).height,
        height,
      );
      await tester.pump(const Duration(seconds: 1));
      expect(shown(tester, pill), 1);
      expect(pill.hitTestable(), findsOneWidget);
      final audioInfo = find.semantics.byLabel(RegExp('Audio info'));
      expect(audioInfo, findsWidgets);

      // The next song's file is not read yet: the pill leaves the same way.
      final press = await tester.startGesture(tester.getCenter(pill));
      unawaited(metadata.load(_song(2)));
      await pump(tester, controls(2), mornye: mornye);
      expect(shown(tester, pill), greaterThan(0.5));
      expect(pill.hitTestable(), findsNothing);
      expect(audioInfo, findsNothing);
      await press.up();
      await tester.pump();
      expect(find.text('Audio info'), findsNothing);
      expect(
        tester.getSize(find.byType(PlayerPlaybackControls)).height,
        height,
      );
      await tester.pump(const Duration(seconds: 1));
      expect(shown(tester, pill), isNull);
    });
  }

  testWidgets('an episode after a song leaves the Mornye play button alone', (
    tester,
  ) async {
    final preview = PlaybackSeekPreview();
    addTearDown(preview.dispose);
    Widget controls(MediaKind kind) => PlayerPlaybackControls(
      mediaId: kind.name,
      duration: const Duration(minutes: 3),
      seekPreview: preview,
      colorScheme: const ColorScheme.dark(),
      metadata: metadata,
      phoneLayout: true,
      kind: kind,
    );
    final buttons = find.byType(MornyePlaybackButton);
    State button(String tooltip) => tester.state(
      find.byWidgetPredicate(
        (widget) => widget is MornyePlaybackButton && widget.tooltip == tooltip,
      ),
    );
    await pump(tester, controls(MediaKind.song), mornye: true);
    expect(buttons, findsNWidgets(3));
    final play = button('Play');
    await pump(tester, controls(MediaKind.episode), mornye: true);
    expect(buttons, findsNWidgets(5));
    // Taken for another button, it would change its size and its glyph.
    expect(button('Play'), same(play));
    await pump(tester, controls(MediaKind.song), mornye: true);
    expect(button('Play'), same(play));
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('an explicit mark read late grows beside a title that stays', (
    tester,
  ) async {
    unawaited(metadata.load(_song(1)));
    await pump(
      tester,
      PlayerMetadataTitle(mediaItem: _song(1), metadata: metadata),
    );
    double width() => tester.getSize(find.byType(ExplicitTrackTitle)).width;
    final plain = width();

    answer(1, {'explicit': true});
    await tester.pump();
    await tester.pump();
    expect(find.byType(ExplicitBadge), findsOneWidget);
    expect(width(), closeTo(plain, 1));
    await tester.pump(const Duration(milliseconds: 100));
    final growing = width();
    expect(growing, greaterThan(plain + 1));
    await tester.pump(const Duration(seconds: 1));
    expect(width(), greaterThan(growing + 1));

    // The controller goes on to the next song while this title leaves.
    unawaited(metadata.load(_song(2)));
    await tester.pump();
    expect(find.byType(ExplicitBadge), findsOneWidget);
  });

  testWidgets('an explicit mark the library knows is there at once', (
    tester,
  ) async {
    final song = _song(1, known: {'explicit': true});
    unawaited(metadata.load(song));
    await pump(
      tester,
      PlayerMetadataTitle(mediaItem: song, metadata: metadata),
    );
    final width = tester.getSize(find.byType(ExplicitTrackTitle)).width;
    await tester.pump(const Duration(seconds: 1));
    expect(tester.getSize(find.byType(ExplicitTrackTitle)).width, width);
  });

  testWidgets('a skip keeps the pressed buttons and lets the line glide back', (
    tester,
  ) async {
    final player = QueuePlayer([
      queueSong('First'),
      queueSong('Second'),
    ], position: const Duration(seconds: 100))..playing = false;
    await pumpQueuePlayer(tester, player);
    final transport = tester.state(find.byType(ExpressivePlaybackTransport));
    double line() => tester.widget<Slider>(find.byType(Slider).first).value;
    expect(line(), greaterThan(90000));

    await player.jumpTo(1);
    await queueFrames(tester, 3);
    expect(find.text('Second'), findsWidgets);
    expect(
      tester.state(find.byType(ExpressivePlaybackTransport)),
      same(transport),
    );
    expect(line(), inExclusiveRange(0, 99000));
    await queueFrames(tester, 60);
    expect(line(), 0);
  });
}
