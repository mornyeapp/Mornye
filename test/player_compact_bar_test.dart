import 'dart:async';

import 'package:audio_service/audio_service.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/l10n/app_localizations.dart';
import 'package:mornye/models/settings.dart';
import 'package:mornye/providers/music_player_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/utils/playback_seek_preview.dart';
import 'package:mornye/widgets/playback_seek_slider.dart';
import 'package:mornye/widgets/player_compact_bar.dart';

import 'support/tooltip_finder.dart';

class _Player extends MusicPlayerController {
  final calls = <String>[];

  @override
  Future<void> togglePlayPause(bool isPlaying) async =>
      calls.add(isPlaying ? 'pause' : 'play');

  @override
  Future<void> next() async => calls.add('next');

  @override
  Future<void> previous() async => calls.add('previous');
}

Future<void> _pumpBar(
  WidgetTester tester, {
  required _Player player,
  required VoidCallback onOpenQueue,
  AppSettings settings = const AppSettings(),
  Stream<PlaybackState>? states,
}) async {
  final seekPreview = PlaybackSeekPreview();
  addTearDown(seekPreview.dispose);
  final theme = AppTheme.light();
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        initialSettingsProvider.overrideWithValue(settings),
        playbackPlayingProvider.overrideWith((ref) => true),
        playbackLoadingProvider.overrideWith((ref) => false),
        if (states == null)
          playbackPositionProvider.overrideWith(
            (ref) => const Duration(seconds: 30),
          )
        else
          playbackStateProvider.overrideWith((ref) => states),
        musicPlayerControllerProvider.overrideWithValue(player),
      ],
      child: MaterialApp(
        theme: theme,
        locale: const Locale('en'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        // The playing timeline keeps moving; the player rests here.
        home: TickerMode(
          enabled: states != null,
          child: Scaffold(
            body: Align(
              alignment: Alignment.bottomCenter,
              child: PlayerCompactBar(
                mediaItem: const MediaItem(
                  id: 'song',
                  title: 'Song',
                  artist: 'Artist',
                  duration: Duration(minutes: 2),
                ),
                seekPreview: seekPreview,
                colorScheme: theme.colorScheme,
                onOpenQueue: onOpenQueue,
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

const _tempoBadge = ValueKey('playback-tempo-badge');

void main() {
  testWidgets('the compact clock rebuilds only on a new second', (
    tester,
  ) async {
    final states = StreamController<PlaybackState>();
    addTearDown(states.close);
    await _pumpBar(
      tester,
      player: _Player(),
      onOpenQueue: () {},
      states: states.stream,
    );
    Future<void> report(int milliseconds) async {
      states.add(
        PlaybackState(
          processingState: AudioProcessingState.ready,
          updatePosition: Duration(milliseconds: milliseconds),
        ),
      );
      await tester.pump();
      await tester.pump();
    }

    await report(30100);
    final elapsed = tester.widget(find.text('0:30'));
    await report(30900);
    expect(tester.widget(find.text('0:30')), same(elapsed));
    await report(31000);
    expect(find.text('0:31'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('the compact player keeps the transport, timeline and queue', (
    tester,
  ) async {
    final player = _Player();
    var queueOpened = 0;
    await _pumpBar(tester, player: player, onOpenQueue: () => queueOpened++);

    expect(find.text('Song'), findsOneWidget);
    expect(find.text('Artist'), findsOneWidget);
    expect(find.text('0:30'), findsOneWidget);
    expect(find.text('2:00'), findsOneWidget);
    expect(find.byType(PlaybackSeekSlider), findsOneWidget);
    // Normal speed and pitch show no label.
    expect(find.byKey(_tempoBadge), findsNothing);
    final l10n = AppLocalizations.of(tester.element(find.text('Song')));
    await tester.tap(findByTooltip(l10n.nowPlayingPreviousTrack));
    await tester.tap(findByTooltip(l10n.actionPause));
    await tester.tap(findByTooltip(l10n.nowPlayingNextTrack));
    expect(player.calls, ['previous', 'pause', 'next']);
    await tester.tap(findByTooltip(l10n.nowPlayingUpNext));
    expect(queueOpened, 1);
    expect(tester.takeException(), isNull);
  });

  testWidgets('the compact player shows a changed speed and pitch', (
    tester,
  ) async {
    await _pumpBar(
      tester,
      player: _Player(),
      onOpenQueue: () {},
      settings: const AppSettings(playbackSpeed: 1.25, playbackPitch: -2),
    );

    expect(find.byKey(_tempoBadge), findsOneWidget);
    expect(find.text('1.25x · −2'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
