import 'dart:io';
import 'dart:typed_data';

import 'package:audio_service/audio_service.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:mornye/models/settings.dart';
import 'package:mornye/services/app_state_database.dart';
import 'package:mornye/services/listening_statistics.dart';
import 'package:mornye/services/media3_playback_deck.dart';
import 'package:mornye/services/music_playback_deck.dart';
import 'package:mornye/services/music_player_service.dart';
import 'package:mornye/services/playback_deck.dart';

class _SessionStore implements AppStateDatabase {
  @override
  Future<Map<String, dynamic>?> getPlaybackSession() async => null;

  @override
  Future<void> archivePlaybackSession(Map<String, dynamic> media) async {}

  @override
  Future<void> savePlaybackSession({
    required Uint8List mediaJson,
    required int index,
    required int positionMs,
    required bool shuffle,
    required String repeatMode,
  }) async {}

  @override
  Future<void> clearPlaybackSession() async {}

  @override
  Future<bool> updatePlaybackSessionState({
    required int index,
    required int positionMs,
    required bool shuffle,
    required String repeatMode,
  }) async => true;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

Uint8List _silentWav() {
  final wav = Uint8List(44 + 44100 * 2 * 90);
  final data = ByteData.sublistView(wav);
  wav.setRange(0, 4, 'RIFF'.codeUnits);
  data.setUint32(4, wav.length - 8, Endian.little);
  wav.setRange(8, 16, 'WAVEfmt '.codeUnits);
  data.setUint32(16, 16, Endian.little);
  data.setUint16(20, 1, Endian.little);
  data.setUint16(22, 1, Endian.little);
  data.setUint32(24, 44100, Endian.little);
  data.setUint32(28, 88200, Endian.little);
  data.setUint16(32, 2, Endian.little);
  data.setUint16(34, 16, Endian.little);
  wav.setRange(36, 40, 'data'.codeUnits);
  data.setUint32(40, wav.length - 44, Endian.little);
  return wav;
}

/// Run with android_background_playback_driver.dart on a dedicated emulator.
/// The driver backgrounds the activity and turns off the screen using adb.
/// Use --dart-define=MORNYE_TEST_MEDIA3=true for the new playback engine
/// or --dart-define=MORNYE_TEST_GAPLESS=false for ordinary track changes.
/// Use --dart-define=MORNYE_TEST_NATIVE_STALL=true with the default engine
/// to pause MediaPlayer without telling the Dart deck or the media session.
void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets('local playback survives screen off and background resume', (
    tester,
  ) async {
    await tester.pumpWidget(const SizedBox.shrink());
    final directory = await Directory.systemTemp.createTemp(
      'background-audio-',
    );
    final file = await File(
      '${directory.path}/silence.wav',
    ).writeAsBytes(_silentWav());
    final next = await file.copy('${directory.path}/next.wav');
    final decks = <PlaybackDeck>[];
    const settings = AppSettings(
      pauseOnMute: false,
      autoplayPersonalization: false,
      media3Engine: bool.fromEnvironment('MORNYE_TEST_MEDIA3'),
      gaplessPlayback: bool.fromEnvironment(
        'MORNYE_TEST_GAPLESS',
        defaultValue: true,
      ),
    );
    final runtime = MusicPlayerRuntime(
      dependencies: PlaybackDependencies(
        createDeck: (id) {
          final deck = const PlaybackDependencies().createDeck(id);
          decks.add(deck);
          return deck;
        },
        sessionDatabase: _SessionStore(),
        recorder: ListeningRecorder(
          write: (_) async {},
          elapsed: () => Duration.zero,
          now: DateTime.now,
        ),
      ),
    )..configure(settings);
    try {
      final handler = await runtime.initialize();
      await handler.setQueueAndPlay([
        PlayableMedia(
          id: 'background-audio',
          source: file.path,
          title: 'Background playback test',
          artist: 'Test fixture',
          duration: const Duration(seconds: 90),
        ),
        PlayableMedia(
          id: 'background-next',
          source: next.path,
          title: 'Background playback test (next)',
          artist: 'Test fixture',
          duration: const Duration(seconds: 90),
        ),
      ]);
      await Future<void>.delayed(const Duration(seconds: 2));
      final first = decks.single;
      expect(
        first is Media3EngineDeck && first.activeDeck is Media3PlaybackDeck,
        settings.media3Engine,
      );
      const stall = bool.fromEnvironment('MORNYE_TEST_NATIVE_STALL');
      if (first case Media3EngineDeck(
        activeDeck: final Media3PlaybackDeck player,
      )) {
        expect(
          stall,
          isFalse,
          reason: 'The stall fixture requires MediaPlayer',
        );
        expect(await player.isOutputPlaying(), isTrue);
      }
      if (stall) {
        final wait = Stopwatch()..start();
        while (binding.lifecycleState != AppLifecycleState.paused &&
            wait.elapsed < const Duration(seconds: 8)) {
          await Future<void>.delayed(const Duration(milliseconds: 100));
        }
        expect(binding.lifecycleState, AppLifecycleState.paused);
      }
      final before = (await first.getCurrentPosition())!;
      expect(before, greaterThan(const Duration(milliseconds: 500)));
      final generation = handler.playbackRequestGeneration;
      final elapsed = Stopwatch()..start();
      if (stall) {
        final player =
            (first as Media3EngineDeck).activeDeck as AudioplayersPlaybackDeck;
        await const MethodChannel(
          'xyz.luan/audioplayers',
        ).invokeMethod<void>('pause', {'playerId': player.playerId});
        final frozen = (await first.getCurrentPosition())!;
        await Future<void>.delayed(const Duration(milliseconds: 700));
        expect(
          ((await first.getCurrentPosition())! - frozen).abs(),
          lessThan(const Duration(milliseconds: 100)),
        );
        expect(handler.playbackState.value.playing, isTrue);
      }
      // ignore: avoid_print
      print('BACKGROUND_READY');
      await Future<void>.delayed(const Duration(seconds: 15) - elapsed.elapsed);
      expect(binding.lifecycleState, AppLifecycleState.paused);
      final background = (await first.getCurrentPosition())!;
      elapsed.stop();
      expect(
        background - before,
        greaterThan(Duration(seconds: stall ? 10 : 12)),
      );
      expect(handler.playbackState.value.playing, isTrue);
      expect(handler.playbackRequestGeneration, generation);
      expect(handler.mediaItem.value?.id, 'background-audio');

      // Cross a real track boundary with the activity still asleep.
      // Even a brief false pause releases the service's CPU wake lock.
      final states = <PlaybackState>[];
      final subscription = handler.playbackState.listen(states.add);
      try {
        await handler.seek(const Duration(seconds: 85));
        await Future<void>.delayed(const Duration(seconds: 7));
        await AudioService.synchronizePlaybackState();
      } finally {
        await subscription.cancel();
      }
      expect(binding.lifecycleState, AppLifecycleState.paused);
      expect(handler.mediaItem.value?.id, 'background-next');
      final deck = decks.singleWhere(
        (deck) => deck.state == PlaybackDeckState.playing,
      );
      final advanced = (await deck.getCurrentPosition())!;
      expect(advanced, greaterThan(const Duration(milliseconds: 500)));
      expect(advanced, lessThan(const Duration(seconds: 7)));

      await handler.pause();
      await AudioService.synchronizePlaybackState();
      final paused = (await deck.getCurrentPosition())!;
      await Future<void>.delayed(const Duration(seconds: 5));
      expect(
        ((await deck.getCurrentPosition())! - paused).abs(),
        lessThan(const Duration(milliseconds: 100)),
      );
      // ignore: avoid_print
      print('BACKGROUND_RESUMING');
      await handler.play();
      await Future<void>.delayed(const Duration(seconds: 8));
      final resumed = (await deck.getCurrentPosition())!;
      expect(resumed - paused, greaterThan(const Duration(seconds: 6)));
      expect(handler.playbackState.value.playing, isTrue);
      expect(states.map((state) => state.playing), everyElement(isTrue));
      binding.reportData = {
        'media3': settings.media3Engine,
        'native_stall': stall,
        'gapless': settings.gaplessPlayback,
        'before_ms': before.inMilliseconds,
        'elapsed_ms': elapsed.elapsedMilliseconds,
        'background_ms': background.inMilliseconds,
        'next_track_ms': advanced.inMilliseconds,
        'paused_ms': paused.inMilliseconds,
        'resumed_ms': resumed.inMilliseconds,
      };
    } finally {
      final handler = runtime.handler;
      if (handler != null) {
        await handler.stop();
        await AudioService.synchronizePlaybackState();
      }
      await runtime.dispose();
      await directory.delete(recursive: true);
    }
  }, skip: !Platform.isAndroid);
}
