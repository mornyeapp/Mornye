import 'dart:io';

import 'package:ffmpeg_kit_flutter_new_audio/ffmpeg_kit.dart';
import 'package:ffmpeg_kit_flutter_new_audio/return_code.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:mornye/models/output_tuning.dart';
import 'package:mornye/models/settings.dart';
import 'package:mornye/services/app_state_database.dart';
import 'package:mornye/services/listening_statistics.dart';
import 'package:mornye/services/media3_playback_deck.dart';
import 'package:mornye/services/music_playback_deck.dart';
import 'package:mornye/services/music_player_service.dart';
import 'package:mornye/services/platform_bridge.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:sqflite/sqflite.dart';

/// Inject only the two rejection signals. Preparation, leases, playback,
/// seeking and the transition to the next song all run on Android.
class _RejectingOutput extends AudioplayersPlaybackDeck {
  _RejectingOutput({required super.playerId});

  bool reject = false;

  @override
  Future<void> resume() {
    if (!reject) return super.resume();
    if (isDirect) throw const HiResPlaybackFailure();
    reject = false;
    throw PlatformException(
      code: 'AndroidAudioError',
      details: 'MEDIA_ERROR_UNKNOWN {what:1}, MEDIA_ERROR_UNSUPPORTED',
    );
  }
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets('Android recovers a paused FLAC document on the mixer', (
    tester,
  ) async {
    await tester.pumpWidget(const SizedBox.shrink());
    final cache = await getTemporaryDirectory();
    final root = await cache.createTemp('mixer-');
    addTearDown(() => root.delete(recursive: true));
    final pcm = await File(
      p.join(root.path, 'silence.pcm'),
    ).writeAsBytes(Uint8List(44100 * 2 * 2 * 70));
    final flac = File(p.join(root.path, 'song.flac'));
    final encode = await FFmpegKit.executeWithArguments([
      '-f',
      's16le',
      '-ar',
      '44100',
      '-ac',
      '2',
      '-i',
      pcm.path,
      '-c:a',
      'flac',
      flac.path,
    ]);
    expect(ReturnCode.isSuccess(await encode.getReturnCode()), isTrue);
    final uri =
        'content://${p.basename(cache.parent.path)}.fileProvider/'
        'cache/${p.basename(root.path)}/song.flac';
    final database = await AppStateDatabase.openWithFactory(
      databaseFactory,
      p.join(root.path, 'session.db'),
    );
    addTearDown(database.close);
    late _RejectingOutput output;
    late Media3EngineDeck engine;
    var leases = 0;
    const settings = AppSettings(
      pauseOnMute: false,
      gaplessPlayback: false,
      autoplayPersonalization: false,
      usbBitPerfect: true,
      dapExclusive: true,
      media3Engine: false,
      outputTuning: OutputTuning(
        aaudioSharing: AAudioSharing.shared,
        aaudioFormat: OutputSampleFormat.float32,
      ),
    );
    final runtime = MusicPlayerRuntime(
      dependencies: PlaybackDependencies(
        createDeck: (id) => engine = Media3EngineDeck(
          audioplayers: output = _RejectingOutput(playerId: id),
          createMedia3: () => Media3PlaybackDeck(playerId: '$id-mixer'),
        ),
        openPlaybackLease: (source) async {
          final lease = await PlatformBridge.openContentUriPlaybackLease(
            source,
          );
          if (lease != null) leases++;
          return lease;
        },
        sessionDatabase: AppStateDatabase.withDatabase(database),
        recorder: ListeningRecorder(
          write: (_) async {},
          elapsed: () => Duration.zero,
          now: DateTime.now,
        ),
      ),
    )..configure(settings);
    addTearDown(runtime.dispose);
    final player = await runtime.initialize();
    await player.setQueueAndPlay([
      for (final source in [uri, flac.path])
        PlayableMedia(
          id: source,
          source: source,
          title: 'Silence',
          artist: 'Test fixture',
          duration: const Duration(seconds: 70),
          format: 'FLAC',
          bitDepth: 16,
          sampleRate: 44100,
        ),
    ]);
    expect(engine.isDirect, isTrue);
    await player.pause();
    await player.seek(const Duration(seconds: 56));
    output.reject = true;
    await player.play();
    expect(player.playbackState.value.errorMessage, isNull);
    expect(leases, 2);
    expect(engine.currentMixer, AndroidMixer.compatibility);
    expect(usbAudioStatus.value.reason, 'unsupported');
    expect(engine.activeDeck, isA<Media3PlaybackDeck>());
    final position = await engine.getCurrentPosition();
    expect(position!.inMilliseconds, closeTo(56000, 1500));
    await tester.pump(const Duration(seconds: 1));
    expect(await engine.getCurrentPosition(), greaterThan(position));
    expect(player.playbackState.value.queueIndex, 0);
    await player.skipToNext();
    expect(engine.currentMixer, isNull);
    expect(engine.isDirect, isTrue);
    expect(usbAudioStatus.value.reason, 'active');
    expect(player.playbackState.value.queueIndex, 1);
    expect(runtime.settings.dapExclusive, isTrue);
    expect(runtime.settings.media3Engine, isFalse);
    await player.stop();
  }, skip: !Platform.isAndroid);
}
