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
import 'package:mornye/services/network_storage_service.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:sqflite/sqflite.dart';

import '../test/support/subsonic_fixture.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets(
    'Android can seek and pause a partially buffered raw Opus stream',
    (tester) async {
      await tester.pumpWidget(const SizedBox.shrink());
      final root = await (await getTemporaryDirectory()).createTemp(
        'opus-seek-',
      );
      addTearDown(() => root.delete(recursive: true));
      // Constant bitrate makes the silent fixture large enough for independent
      // Ogg page reads at the beginning, middle and end.
      final pcm = await File(
        p.join(root.path, 'silence.pcm'),
      ).writeAsBytes(Uint8List(8000 * 2 * 120));
      final opus = File(p.join(root.path, 'silence.opus'));
      final encode = await FFmpegKit.executeWithArguments([
        '-f',
        's16le',
        '-ar',
        '8000',
        '-ac',
        '1',
        '-i',
        pcm.path,
        '-c:a',
        'libopus',
        '-b:a',
        '96k',
        '-vbr',
        'off',
        opus.path,
      ]);
      expect(ReturnCode.isSuccess(await encode.getReturnCode()), isTrue);

      final server = await SubsonicFixture.start();
      addTearDown(server.close);
      server.song['suffix'] = 'opus';
      server.song['contentType'] = 'audio/ogg';
      server.audio = await opus.readAsBytes();
      server.holdAudioAfterBytes = 192 * 1024;
      final storage = NetworkStorageService(
        read: () async => null,
        write: (_) async {},
      );
      addTearDown(storage.dispose);
      await storage.save(server.connection());
      final database = await AppStateDatabase.openWithFactory(
        databaseFactory,
        p.join(root.path, 'session.db'),
      );
      addTearDown(database.close);
      late Media3EngineDeck engine;
      final runtime =
          MusicPlayerRuntime(
            dependencies: PlaybackDependencies(
              createDeck: (id) => engine =
                  const PlaybackDependencies().createDeck(id)
                      as Media3EngineDeck,
              resolveNetworkSource: (source) =>
                  storage.resolve(source, playback: true),
              networkCache: () => null,
              sessionDatabase: AppStateDatabase.withDatabase(database),
              recorder: ListeningRecorder(
                write: (_) async {},
                elapsed: () => Duration.zero,
                now: DateTime.now,
              ),
            ),
          )..configure(
            const AppSettings(
              pauseOnMute: false,
              media3Engine: false,
              gaplessPlayback: false,
              autoplayPersonalization: false,
            ),
          );
      addTearDown(runtime.dispose);
      addTearDown(() {
        if (!server.release.isCompleted) server.release.complete();
      });
      final player = await runtime.initialize();
      const limit = Duration(seconds: 5);
      await player
          .setQueueAndPlay([
            for (final id in ['first', 'second'])
              PlayableMedia(
                id: id,
                source: NetworkStorageService.source(
                  'fixture',
                  subsonicSongPath(id, 'opus'),
                ),
                title: 'Silence',
                artist: 'Test fixture',
                duration: const Duration(minutes: 2),
                format: 'opus',
              ),
          ])
          .timeout(const Duration(seconds: 15));
      await server.held.future.timeout(limit);
      expect(engine.activeDeck, isA<Media3PlaybackDeck>());
      for (final seconds in [65, 111]) {
        final target = Duration(seconds: seconds);
        await player.seek(target).timeout(limit);
        // A UI jump is insufficient: the native playback clock must advance
        // after the seek while the original response is still held.
        final minimum = target + const Duration(milliseconds: 200);
        final elapsed = Stopwatch()..start();
        var position = Duration.zero;
        while (position < minimum && elapsed.elapsed < limit) {
          await tester.pump(const Duration(milliseconds: 100));
          position =
              await engine.getCurrentPosition().timeout(limit) ?? Duration.zero;
        }
        expect(
          position.inMilliseconds,
          inInclusiveRange(
            minimum.inMilliseconds,
            (target + limit).inMilliseconds,
          ),
        );
        expect(server.release.isCompleted, isFalse);
        await player.pause().timeout(limit);
        expect(player.playbackState.value.playing, isFalse);
        await player.play().timeout(limit);
      }
      expect(
        server.ranges.whereType<String>(),
        contains(matches(r'^bytes=[1-9]')),
      );
      server.release.complete();
      await player.skipToNext().timeout(limit);
      expect(player.mediaItem.value?.id, 'second');
      expect(runtime.settings.media3Engine, isFalse);
      await player.stop().timeout(limit);
      expect(player.mediaItem.value, isNull);
    },
    skip: !Platform.isAndroid,
  );
}
