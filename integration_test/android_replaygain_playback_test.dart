import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:ffmpeg_kit_flutter_new_audio/ffmpeg_kit.dart';
import 'package:ffmpeg_kit_flutter_new_audio/return_code.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:mornye/models/settings.dart';
import 'package:mornye/services/app_state_database.dart';
import 'package:mornye/services/listening_statistics.dart';
import 'package:mornye/services/media3_playback_deck.dart';
import 'package:mornye/services/music_player_service.dart';
import 'package:mornye/services/platform_bridge.dart';
import 'package:mornye/services/playback_deck.dart';
import 'package:mornye/services/replaygain_service.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:sqflite/sqflite.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets('Android applies FLAC gain from the original content URI', (
    tester,
  ) async {
    await tester.pumpWidget(const SizedBox.shrink());
    final cache = await getTemporaryDirectory();
    final root = await cache.createTemp('gain-');
    addTearDown(() => root.delete(recursive: true));
    final extensions = await Directory(
      p.join(root.path, 'extensions'),
    ).create();
    final data = await Directory(p.join(root.path, 'data')).create();
    final media = await Directory(p.join(root.path, 'media')).create();
    await PlatformBridge.initExtensionSystem(
      extensions.path,
      data.path,
      masterKey: base64Encode(Uint8List(32)),
      lyricsProviders: const [],
      lyricsFetchOptions: const {},
      allowedDirectories: [media.path],
    );
    addTearDown(PlatformBridge.cleanupExtensions);
    final pcm = await File(
      p.join(root.path, 'silence.pcm'),
    ).writeAsBytes(Uint8List(44100 * 2 * 20));
    final flac = p.join(media.path, 'song.flac');
    final encode = await FFmpegKit.executeWithArguments([
      '-f',
      's16le',
      '-ar',
      '44100',
      '-ac',
      '1',
      '-i',
      pcm.path,
      '-c:a',
      'flac',
      flac,
    ]);
    expect(
      ReturnCode.isSuccess(await encode.getReturnCode()),
      isTrue,
      reason: await encode.getOutput(),
    );

    // Use the app's own FileProvider so the test needs no folder picker.
    final source =
        'content://${p.basename(cache.parent.path)}.fileProvider/'
        'cache/${p.basename(root.path)}/media/song.flac';
    expect(
      await ReplayGainService.writeTrackTags(source, '-6.00 dB', '0.9'),
      isTrue,
    );
    expect(
      await ReplayGainService.writeAlbumTags(source, '-12.00 dB', '0.9'),
      isTrue,
    );
    final tags = await PlatformBridge.readFileMetadata(source);
    expect(tags['replaygain_track_gain'], '-6.00 dB');
    expect(tags['replaygain_album_gain'], '-12.00 dB');
    final database = await AppStateDatabase.openWithFactory(
      databaseFactory,
      p.join(root.path, 'session.db'),
    );
    addTearDown(database.close);
    late PlaybackDeck deck;
    var opened = 0;
    final runtime = MusicPlayerRuntime(
      dependencies: PlaybackDependencies(
        createDeck: (id) => deck = const PlaybackDependencies().createDeck(id),
        openPlaybackLease: (uri) async {
          final lease = await PlatformBridge.openContentUriPlaybackLease(uri);
          if (lease == null) return null;
          opened++;
          // A playable descriptor with no filename cannot select the FLAC
          // parser. Only the document itself has the required display name.
          return ContentUriPlaybackLease(path: lease.path, token: lease.token);
        },
        sessionDatabase: AppStateDatabase.withDatabase(database),
        recorder: ListeningRecorder(
          write: (_) async {},
          elapsed: () => Duration.zero,
          now: DateTime.now,
        ),
      ),
    );
    addTearDown(runtime.dispose);
    const settings = AppSettings(
      pauseOnMute: false,
      gaplessPlayback: false,
      autoplayPersonalization: false,
      playbackNormalization: true,
    );
    runtime.configure(settings);
    final player = await runtime.initialize();
    Future<void> expectGain(double gain) async {
      for (var i = 0; i < 100; i++) {
        if ((player.processing.normalizationGain - gain).abs() < 0.001) break;
        await tester.pump(const Duration(milliseconds: 20));
      }
      // Let the decoder render at this level and check that it kept playing.
      final position = await deck.getCurrentPosition() ?? Duration.zero;
      await tester.pump(const Duration(seconds: 1));
      expect(await deck.getCurrentPosition(), greaterThan(position));
      expect(player.processing.normalizationGain, closeTo(gain, 0.001));
      expect(player.playbackState.value.playing, isTrue);
    }

    for (final media3 in [false, true]) {
      final track = settings.copyWith(media3Engine: media3);
      runtime.configure(track);
      await player.setQueueAndPlay([
        PlayableMedia(
          id: 'gain-$media3',
          source: source,
          title: 'Test',
          artist: 'Fixture',
          duration: const Duration(seconds: 20),
        ),
      ]);
      final output = deck;
      expect(
        output is Media3EngineDeck && output.activeDeck is Media3PlaybackDeck,
        media3,
      );
      await expectGain(0.501);
      runtime.configure(track.copyWith(playbackNormalizationMode: 'album'));
      await expectGain(0.251);
      runtime.configure(track.copyWith(playbackNormalization: false));
      await expectGain(1);
      runtime.configure(track);
      await expectGain(0.501);
      await player.stop();
    }
    expect(opened, 2);
  }, skip: !Platform.isAndroid);
}
