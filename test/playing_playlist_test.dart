import 'dart:async';

import 'package:audio_service/audio_service.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/providers/music_player_provider.dart';
import 'package:mornye/providers/playing_playlist_provider.dart';
import 'package:mornye/services/music_player_service.dart';
import 'package:mornye/services/remote_playback.dart';

class _Handler extends Fake implements MusicPlayerHandler {
  @override
  int queueGeneration = 0;
}

class _Runtime extends Fake implements MusicPlayerRuntime {
  @override
  final _Handler handler = _Handler();
}

class _Remote extends Fake implements RemotePlayback {}

void main() {
  late _Runtime runtime;
  late StreamController<List<MediaItem>> queues;
  late ProviderContainer container;

  ProviderContainer create({RemotePlayback? remote}) {
    final container = ProviderContainer(
      overrides: [
        musicPlayerRuntimeProvider.overrideWithValue(runtime),
        activeRemotePlaybackProvider.overrideWithValue(remote),
        playQueueProvider.overrideWith((ref) => queues.stream),
      ],
    );
    addTearDown(container.dispose);
    container.listen(playingPlaylistProvider, (_, _) {});
    return container;
  }

  setUp(() {
    runtime = _Runtime();
    queues = StreamController.broadcast();
    addTearDown(queues.close);
    container = create();
  });

  String? playing() => container.read(playingPlaylistProvider);

  /// Another queue takes the player's place, as when a song starts.
  Future<void> replaceQueue() async {
    runtime.handler.queueGeneration++;
    queues.add([]);
    await pumpEventQueue();
  }

  Future<void> follow(String? id, Future<void> Function() play) =>
      container.read(playingPlaylistProvider.notifier).follow(id, play);

  test('a playlist plays from its queue until another replaces it', () async {
    expect(playing(), isNull);
    await follow('mix', replaceQueue);
    expect(playing(), 'mix');

    // Shuffling, reordering and adding songs keep the queue.
    queues.add([]);
    await pumpEventQueue();
    expect(playing(), 'mix');

    await follow('other', replaceQueue);
    expect(playing(), 'other');
    await replaceQueue();
    expect(playing(), isNull);
  });

  test('a playlist shows as soon as its queue is there', () async {
    final loaded = Completer<void>();
    final started = follow('mix', () async {
      await replaceQueue();
      await loaded.future;
    });
    await pumpEventQueue();
    expect(playing(), 'mix');
    loaded.complete();
    await started;
    expect(playing(), 'mix');
  });

  test('a list that is no playlist, or one with nothing to play, marks '
      'none', () async {
    await follow('mix', replaceQueue);
    await expectLater(
      follow('empty', () => throw Exception('nothing to play')),
      throwsException,
    );
    expect(playing(), 'mix');
    await follow(null, replaceQueue);
    expect(playing(), isNull);
  });

  test('another device in this one\'s place marks none', () async {
    container = create(remote: _Remote());
    await follow('mix', () async {});
    expect(playing(), isNull);
  });
}
