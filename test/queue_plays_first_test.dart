import 'package:audio_service/audio_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/models/settings.dart';
import 'package:mornye/services/music_player_runtime.dart';
import 'package:mornye/services/playable_media.dart';

import 'support/music_player_automix_harness.dart';

PlayableMedia _song(String id) =>
    PlayableMedia(id: id, source: '/$id.flac', title: id, artist: 'Artist');

List<PlayableMedia> _songs(String ids) => [
  for (final id in ids.split(' ')) _song(id),
];

void _configure({bool playsFirst = true, bool noDuplicates = false}) =>
    musicPlayerRuntime.configure(
      musicPlayerRuntime.settings.copyWith(
        queuePlaysFirst: playsFirst,
        queueNoDuplicates: noDuplicates,
      ),
    );

void main() {
  setUpMusicPlayerHarness();

  String ids() => handler.queue.value.map((item) => item.id).join(' ');

  Future<void> play(String ids, {int index = 0}) =>
      handler.setQueueAndPlay(_songs(ids), initialIndex: index);

  Future<void> add(String ids) async {
    for (final song in _songs(ids)) {
      await handler.enqueue(song);
    }
  }

  Future<void> shuffle(bool on) => handler.setShuffleMode(
    on ? AudioServiceShuffleMode.all : AudioServiceShuffleMode.none,
  );

  test('off, songs go behind the list', () async {
    await play('1 2 3');
    await add('a b');
    expect(ids(), '1 2 3 a b');
    expect(const AppSettings().queuePlaysFirst, isFalse);
  });

  test('on, songs follow the current one in the order added', () async {
    _configure();
    await play('1 2 3 4', index: 1);
    await add('a b c');
    expect(ids(), '1 2 a b c 3 4');

    // Also while the first of them plays, and for a whole list at once.
    await handler.skipToNext();
    expect(handler.mediaItem.value?.id, 'a');
    await handler.enqueueAll(_songs('d e'));
    expect(ids(), '1 2 a b c d e 3 4');

    // Behind the queued songs the list goes on, and a song added there
    // follows the song that plays then.
    await handler.skipToQueueItem(7);
    expect(handler.mediaItem.value?.id, '3');
    await add('f');
    expect(ids(), '1 2 a b c d e 3 f 4');
  });

  test('Play next goes before the queued songs', () async {
    _configure();
    await play('1 2');
    await add('a');
    await handler.enqueue(_song('n'), playNext: true);
    expect(ids(), '1 n a 2');
    await add('b');
    expect(ids(), '1 n a b 2');
  });

  test('the rest of a list sent in parts stays behind it', () async {
    _configure();
    await play('1 2');
    await add('a');
    await handler.enqueueAll(_songs('3 4'), atEnd: true);
    expect(ids(), '1 a 2 3 4');
    await add('b');
    expect(ids(), '1 a b 2 3 4');
  });

  test('songs go before what Autoplay added', () async {
    _configure();
    setAutoplayEnabled(true);
    await handler.setQueueAndPlay([testTracks.first]);
    await waitUntil(() => handler.queue.value.length == 3);
    await add('a b');
    expect(ids(), startsWith('one a b '));
    expect(ids().split(' '), hasLength(5));
  });

  test('without duplicates, a song added again goes behind them', () async {
    _configure(noDuplicates: true);
    await play('1 2 3');
    await add('a b 3 a');
    expect(ids(), '1 b 3 a 2');
  });

  test('shuffle keeps the queued songs first and in order', () async {
    _configure();
    await play('1 2 3 4 5 6 7 8');
    await add('a b c');
    await shuffle(true);
    expect(ids(), startsWith('1 a b c '));
    expect(
      ids().split(' '),
      unorderedEquals('1 a b c 2 3 4 5 6 7 8'.split(' ')),
    );

    await add('d');
    expect(ids(), startsWith('1 a b c d '));
    await shuffle(false);
    expect(ids(), '1 a b c d 2 3 4 5 6 7 8');
    await add('e');
    expect(ids(), '1 a b c d e 2 3 4 5 6 7 8');
  });

  test('songs that played are part of the list once it is shuffled', () async {
    _configure();
    await play('1 2');
    await add('a b');
    await handler.skipToQueueItem(3);
    expect(handler.mediaItem.value?.id, '2');
    await shuffle(true);
    await add('c');
    expect(ids(), startsWith('2 c '));
  });

  test('a song dragged among the queued ones is one of them', () async {
    _configure();
    await play('1 2 3 4');
    await add('a b');
    expect(ids(), '1 a b 2 3 4');
    handler.moveQueueItem(4, 2);
    expect(ids(), '1 a 3 b 2 4');
    await add('c');
    expect(ids(), '1 a 3 b c 2 4');

    // One dragged out into the list is not.
    handler.moveQueueItem(4, 6);
    expect(ids(), '1 a 3 b 2 4 c');
    await add('d');
    expect(ids(), '1 a 3 b d 2 4 c');
  });

  test(
    'a song dragged right after the current one plays before them',
    () async {
      _configure();
      await play('1 2 3');
      handler.moveQueueItem(2, 1);
      expect(ids(), '1 3 2');
      await add('a');
      expect(ids(), '1 3 a 2');
    },
  );

  test('a removed and restored song keeps its place among them', () async {
    _configure();
    await play('1 2');
    await add('a b');
    final a = handler.queue.value[1];
    final undo = handler.undoRemovalOf([a]);
    handler.removeQueuedItem(a);
    undo();
    await add('c');
    expect(ids(), '1 a b c 2');
  });

  test('the queue keeps them apart after a restart', () async {
    _configure();
    final saved = [
      _song('1'),
      for (final id in ['a', 'b']) _song(id).markQueuedAhead(true),
      _song('2'),
    ].map((song) => PlayableMedia.fromJson(song.toJson())!).toList();
    await handler.restoreSession(
      items: saved,
      index: 0,
      position: Duration.zero,
      shuffle: false,
    );
    await add('c');
    expect(ids(), '1 a b c 2');
  });

  test('the first song added to an empty queue starts it', () async {
    _configure();
    await add('a b c');
    expect(ids(), 'a b c');
    expect(handler.mediaItem.value?.id, 'a');
  });
}
