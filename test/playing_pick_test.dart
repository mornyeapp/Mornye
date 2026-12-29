import 'dart:async';

import 'package:audio_service/audio_service.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/providers/music_player_provider.dart';
import 'package:mornye/providers/playing_pick_provider.dart';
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

  ProviderContainer create({RemotePlayback? remote}) {
    final container = ProviderContainer(
      overrides: [
        musicPlayerRuntimeProvider.overrideWithValue(runtime),
        activeRemotePlaybackProvider.overrideWithValue(remote),
        playQueueProvider.overrideWith((ref) => queues.stream),
      ],
    );
    addTearDown(container.dispose);
    container.listen(playingPickProvider, (_, _) {});
    return container;
  }

  setUp(() {
    runtime = _Runtime();
    queues = StreamController.broadcast();
    addTearDown(queues.close);
  });

  /// Another queue takes the player's place, as when a song starts.
  Future<void> replaceQueue() async {
    runtime.handler.queueGeneration++;
    queues.add([]);
    await pumpEventQueue();
  }

  test('a pick counts as playing from the press until another queue takes '
      'its place', () async {
    final container = create();
    String? playing() => container.read(playingPickProvider);
    Future<void> follow(String id, Future<void> Function() play) =>
        container.read(playingPickProvider.notifier).follow(id, play);

    expect(playing(), isNull);
    final songs = Completer<void>();
    final started = follow('mix', () async {
      await songs.future;
      await replaceQueue();
    });
    expect(playing(), 'mix');
    songs.complete();
    await started;
    expect(playing(), 'mix');

    // Shuffling, reordering and adding songs keep the queue.
    queues.add([]);
    await pumpEventQueue();
    expect(playing(), 'mix');
    await replaceQueue();
    expect(playing(), isNull);
  });

  test('a pick that starts nothing gives its place back', () async {
    final container = create();
    final picks = container.read(playingPickProvider.notifier);
    expect(await picks.follow('mix', replaceQueue), isTrue);
    expect(await picks.follow('gone', () async => null), isFalse);
    expect(await picks.follow('refused', () async => false), isFalse);
    expect(container.read(playingPickProvider), 'mix');
    await expectLater(
      picks.follow('broken', () async => throw StateError('No songs')),
      throwsStateError,
    );
    expect(container.read(playingPickProvider), 'mix');
  });

  test('another device plays no pick of this one', () async {
    final container = create(remote: _Remote());
    await container
        .read(playingPickProvider.notifier)
        .follow('mix', () async => queues.add([]));
    expect(container.read(playingPickProvider), isNull);
  });
}
