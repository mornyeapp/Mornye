import 'package:flutter_test/flutter_test.dart';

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
}
