import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:audio_service/audio_service.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/models/settings.dart';
import 'package:mornye/providers/music_player_provider.dart';
import 'package:mornye/providers/player_artwork_video_provider.dart';
import 'package:mornye/providers/player_motion_artwork_provider.dart';
import 'package:mornye/providers/runtime_profile_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/services/motion_artwork_store.dart';
import 'package:mornye/widgets/cached_cover_image.dart';
import 'package:mornye/widgets/player_next_artwork_prewarmer.dart';
import 'package:video_player/video_player.dart';

import 'support/fixed_settings.dart';

const _pixel =
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk'
    'YPhfDwAChwGA60e6kgAAAABJRU5ErkJggg==';

String _video(String album) => 'file:///covers/$album.mp4';

void main() {
  late Directory covers;
  late StreamController<MediaItem?> current;
  late List<String> prepared;
  late List<String> released;

  setUp(() {
    covers = Directory.systemTemp.createTempSync('next_artwork_test');
    current = StreamController<MediaItem?>.broadcast();
    prepared = [];
    released = [];
  });

  tearDown(() async {
    await current.close();
    imageCache.clear();
    covers.deleteSync(recursive: true);
  });

  MediaItem song(String name) {
    final cover = File('${covers.path}/$name.png')
      ..writeAsBytesSync(base64Decode(_pixel));
    return MediaItem(
      id: name,
      title: name,
      artist: 'Artist',
      album: name,
      artUri: cover.uri,
    );
  }

  Future<void> pumpPrewarmer(
    WidgetTester tester,
    List<MediaItem> queue, {
    bool effects = true,
    bool motion = true,
    bool videoFails = false,
    AppSettings settings = const AppSettings(),
  }) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          currentMediaItemProvider.overrideWithBuild(
            (ref, notifier) => current.stream,
          ),
          playbackStateProvider.overrideWith((ref) => const Stream.empty()),
          playQueueProvider.overrideWith((ref) => Stream.value(queue)),
          mornyeLiquidGlassProvider.overrideWithValue(effects),
          settingsProvider.overrideWith(() => FixedSettingsNotifier(settings)),
          playerMotionArtworkProvider.overrideWith(
            (ref, album) async => MotionArtwork(_video(album.album)),
          ),
          playerArtworkVideoProvider.overrideWith((ref, source) {
            prepared.add(source);
            ref.onDispose(() => released.add(source));
            return videoFails
                ? Future<VideoPlayerController>.error(StateError('busy'))
                : Completer<VideoPlayerController>().future;
          }),
        ],
        child: Directionality(
          textDirection: TextDirection.ltr,
          child: PlayerNextArtworkPrewarmer(coverWidth: 600, motion: motion),
        ),
      ),
    );
    current.add(queue.first);
    await tester.pump();
    await tester.pump();
  }

  Future<void> settle(WidgetTester tester) async {
    await tester.pump(PlayerNextArtworkPrewarmer.settle);
    await tester.pump();
    await tester.pump();
  }

  Future<ImageCacheStatus?> coverStatus(MediaItem item) => coverImageProvider(
    item.artUri.toString(),
    cacheWidth: 600,
  )!.obtainCacheStatus(configuration: ImageConfiguration.empty);

  testWidgets('the next song has its cover and animated cover prepared', (
    tester,
  ) async {
    final queue = [song('First'), song('Second'), song('Third')];
    await pumpPrewarmer(tester, queue);

    // Nothing is prepared on the change that made the song next.
    expect(prepared, isEmpty);
    expect((await coverStatus(queue[1]))?.tracked ?? false, isFalse);

    await settle(tester);

    expect(prepared, [_video('Second')]);
    expect((await coverStatus(queue[1]))?.tracked, isTrue);
    expect((await coverStatus(queue[2]))?.tracked ?? false, isFalse);
  });

  testWidgets('a song skipped past is never prepared', (tester) async {
    final queue = [song('First'), song('Second'), song('Third')];
    await pumpPrewarmer(tester, queue);

    await tester.pump(PlayerNextArtworkPrewarmer.settle ~/ 2);
    current.add(queue[1]);
    await tester.pump();
    await tester.pump(PlayerNextArtworkPrewarmer.settle ~/ 2);
    expect(prepared, isEmpty);

    await settle(tester);

    expect(prepared, [_video('Third')]);
    expect((await coverStatus(queue[1]))?.tracked ?? false, isFalse);
  });

  testWidgets('the animated cover is held through the change to its song', (
    tester,
  ) async {
    final queue = [song('First'), song('Second'), song('Third')];
    await pumpPrewarmer(tester, queue);
    await settle(tester);

    current.add(queue[1]);
    await tester.pump();
    await tester.pump(PlayerNextArtworkPrewarmer.settle ~/ 2);

    expect(prepared, [_video('Second')]);
    expect(released, isEmpty);

    await settle(tester);

    expect(prepared, [_video('Second'), _video('Third')]);
    expect(released, [_video('Second')]);
  });

  testWidgets('a video that fails ahead of its song is let go', (tester) async {
    final queue = [song('First'), song('Second')];
    await pumpPrewarmer(tester, queue, videoFails: true);
    await settle(tester);
    await tester.pump();

    // The player prepares it again, alone, when the song starts.
    expect(prepared, [_video('Second')]);
    expect(released, [_video('Second')]);
  });

  testWidgets('only the cover is prepared where the player shows no video', (
    tester,
  ) async {
    final queue = [song('First'), song('Second')];
    for (final (effects, motion, settings) in [
      (false, true, const AppSettings()),
      (true, false, const AppSettings()),
      (true, true, const AppSettings(motionArtworkEnabled: false)),
    ]) {
      imageCache.clear();
      await tester.pumpWidget(const SizedBox.shrink());
      await pumpPrewarmer(
        tester,
        queue,
        effects: effects,
        motion: motion,
        settings: settings,
      );
      await settle(tester);

      expect(prepared, isEmpty);
      expect((await coverStatus(queue[1]))?.tracked, isTrue);
    }
  });
}
