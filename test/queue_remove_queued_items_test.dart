import 'package:audio_service/audio_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/services/music_player_service.dart';

import 'support/music_player_automix_harness.dart';

void main() {
  setUpMusicPlayerHarness();

  List<String> ids() => [for (final item in handler.queue.value) item.id];

  test('clearing the songs after the current one keeps the played ones and '
      'the current song', () async {
    await handler.setQueueAndPlay(testTracks);
    await handler.skipToQueueItem(1);
    expect(handler.mediaItem.value?.id, 'two');

    final updates = <int>[];
    final listening = handler.queue
        .skip(1)
        .listen((queue) => updates.add(queue.length));
    addTearDown(listening.cancel);
    handler.removeQueuedItems(handler.queue.value.sublist(2));
    await pumpEventQueue();

    expect(ids(), ['one', 'two']);
    expect(handler.mediaItem.value?.id, 'two');
    // One queue change for the whole batch.
    expect(updates, [2]);
  });

  test('the current song is never removed, nor a song already gone', () async {
    await handler.setQueueAndPlay(testTracks);
    final gone = handler.queue.value[2];
    handler.removeQueuedItem(gone);

    handler.removeQueuedItems([...handler.queue.value, gone]);

    expect(ids(), ['one']);
    expect(handler.mediaItem.value?.id, 'one');
  });

  test(
    'a batch keeps duplicate occurrences and translates play history',
    () async {
      await handler.setQueueAndPlay([
        ...testTracks,
        ...testTracks,
      ], shuffle: true);
      await handler.skipToQueueItem(1);
      await handler.skipToQueueItem(3);
      final before = handler.queue.value;
      handler.removeQueuedItems([before[0], before[2], before[3], before[5]]);
      expect(ids(), ['two', 'one', 'two']);
      expect(handler.queue.value[0], same(before[1]));
      expect(handler.queue.value[2], same(before[4]));
      expect(handler.playbackState.value.queueIndex, 1);
      await handler.skipToPrevious();
      expect(handler.playbackState.value.queueIndex, 0);
      expect(handler.mediaItem.value?.id, 'two');
    },
  );

  test('a batch leaves the unshuffled order paired by identity', () async {
    await handler.setQueueAndPlay([...testTracks, ...testTracks]);
    final before = handler.queue.value;
    await handler.setShuffleMode(AudioServiceShuffleMode.all);
    handler.removeQueuedItems([before[1], before[3]]);
    await handler.setShuffleMode(AudioServiceShuffleMode.none);
    expect(ids(), ['one', 'three', 'two', 'three']);
    expect(handler.queue.value.last, same(before.last));
  });

  test(
    'moving several upcoming songs together removes all their copies',
    () async {
      final settings = musicPlayerRuntime.settings;
      musicPlayerRuntime.configure(settings.copyWith(queueNoDuplicates: true));
      addTearDown(() => musicPlayerRuntime.configure(settings));
      await handler.setQueueAndPlay([...testTracks, ...testTracks]);
      await handler.enqueueAll([
        testTracks[2],
        testTracks[1],
        testTracks[2],
      ], playNext: true);
      expect(ids(), ['one', 'three', 'two', 'one']);
      expect(handler.playbackState.value.queueIndex, 0);
    },
  );

  test('songs put before the queue leave the current one playing and '
      'Previous reaches them', () async {
    await handler.setQueueAndPlay(testTracks.sublist(1));
    await handler.skipToQueueItem(1);
    expect(handler.mediaItem.value?.id, 'three');

    await handler.prependAll(testTracks.sublist(0, 1));
    expect(ids(), ['one', 'two', 'three']);
    expect(handler.mediaItem.value?.id, 'three');
    expect(handler.playbackState.value.queueIndex, 2);
    await handler.skipToPrevious();
    expect(handler.mediaItem.value?.id, 'two');
    await handler.skipToPrevious();
    expect(handler.mediaItem.value?.id, 'one');
  });
}
