import 'dart:io';

import 'package:audio_service/audio_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/providers/music_player_provider.dart';
import 'package:mornye/services/app_state_database.dart';
import 'package:mornye/services/autoplay_history.dart';
import 'package:mornye/services/media_kind.dart';
import 'package:mornye/services/music_player_service.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'support/music_player_automix_harness.dart';

void main() {
  setUpMusicPlayerHarness();
  sqfliteFfiInit();

  late Directory files;
  late Database db;
  late AppStateDatabase store;
  late MusicPlayerRuntime runtime;
  late MusicPlayerHandler player;

  PlayableMedia song(String id, {MediaKind kind = MediaKind.song}) {
    final file = File('${files.path}/$id.flac')..createSync();
    return PlayableMedia(
      id: id,
      source: file.path,
      title: id,
      artist: 'Artist',
      kind: kind,
    );
  }

  List<PlayableMedia> songs(String ids) => [
    for (final id in ids.split(' ')) song(id),
  ];

  String ids() => player.queue.value.map((item) => item.id).join(' ');

  void start() {
    runtime = MusicPlayerRuntime(
      settings: musicPlayerRuntime.settings,
      dependencies: PlaybackDependencies(sessionDatabase: store),
    );
    player = MusicPlayerHandler(
      runtime: runtime,
      autoMixAnalyzer: analyzer,
      autoplayLibraryLoader: (seed) => autoplayLoader(seed),
      autoplayHistory: AutoplayHistory(
        read: () async => null,
        write: (_) async {},
      ),
    );
  }

  Future<void> close() async {
    await player.dispose();
    await runtime.dispose();
  }

  Future<List<Object?>?> kept() async {
    // Storage follows the queue change.
    await player.storedPreviousQueue();
    final queue = await store.getPreviousQueue();
    return (queue?['media'] as List?)
        ?.map((item) => (item as Map)['id'])
        .toList();
  }

  setUp(() async {
    files = await Directory.systemTemp.createTemp('previous-queue-');
    db = await AppStateDatabase.openWithFactory(
      databaseFactoryFfi,
      '${files.path}/state.db',
    );
    store = AppStateDatabase.withDatabase(db);
    // One player at a time drives the audio channel.
    await handler.dispose();
    start();
  });
  tearDown(() async {
    await close();
    await db.close();
    await files.delete(recursive: true);
  });

  test('going back twice returns to where one was', () async {
    await player.setQueueAndPlay(songs('a b c'), initialIndex: 1);
    await player.setQueueAndPlay(songs('x y'));
    expect(await kept(), ['a', 'b', 'c']);
    expect(await player.previousQueueAvailable.first, isTrue);

    expect(await playPreviousQueue(runtime), isTrue);
    expect(ids(), 'a b c');
    expect(player.mediaItem.value?.id, 'b');
    expect(await kept(), ['x', 'y']);

    expect(await playPreviousQueue(runtime), isTrue);
    expect(ids(), 'x y');
    expect(player.mediaItem.value?.id, 'x');
    expect(await kept(), ['a', 'b', 'c']);
  });

  test('the queue comes back at its place, shuffled as it was', () async {
    await player.setQueueAndPlay(songs('a b c d e'));
    await player.setShuffleMode(AudioServiceShuffleMode.all);
    await player.skipToQueueItem(2);
    final shuffled = ids();
    final current = player.mediaItem.value?.id;
    await player.seek(const Duration(seconds: 21));
    await player.setQueueAndPlay(songs('x y'), shuffle: false);

    expect(await playPreviousQueue(runtime), isTrue);
    expect(ids(), shuffled);
    expect(player.mediaItem.value?.id, current);
    expect(player.playbackState.value.position.inSeconds, 21);
    await player.setShuffleMode(AudioServiceShuffleMode.none);
    expect(ids(), 'a b c d e');
  });

  test('it is still there after a restart', () async {
    await player.setQueueAndPlay(songs('a b c'), initialIndex: 2);
    await player.setQueueAndPlay(songs('x y'));
    await kept();
    await close();

    start();
    expect(await player.previousQueueAvailable.firstWhere((on) => on), isTrue);
    expect(await playPreviousQueue(runtime), isTrue);
    expect(ids(), 'a b c');
    expect(player.mediaItem.value?.id, 'c');
  });

  test('restoring the last session keeps nothing', () async {
    await player.setQueueAndPlay(songs('a b c'));
    await waitUntil(() => player.playbackState.value.playing);
    await player.pause();
    await player.storedPreviousQueue();
    await close();

    start();
    await restorePlaybackSession(runtime);
    expect(ids(), 'a b c');
    expect(await kept(), isNull);
  });

  test('one song, a station and a linked queue are not kept', () async {
    await player.setQueueAndPlay(songs('a'));
    await player.setQueueAndPlay(songs('x y'), linked: true);
    expect(await kept(), isNull);
    await player.setQueueAndPlay([
      song('station', kind: MediaKind.radio),
      song('station2', kind: MediaKind.radio),
    ]);
    expect(await kept(), isNull);
    await player.setQueueAndPlay(songs('b c'));
    expect(await kept(), isNull);
    expect(await player.previousQueueAvailable.first, isFalse);
  });

  test('a linked device taking over keeps the queue it replaced', () async {
    await player.setQueueAndPlay(songs('a b c'));
    await player.setQueueAndPlay(songs('x y'), linked: true);
    await player.setQueueAndPlay(songs('p q'));
    expect(await kept(), ['a', 'b', 'c']);
  });

  test('starting the same list again does not replace the kept one', () async {
    await player.setQueueAndPlay(songs('a b c'));
    await player.setQueueAndPlay(songs('x y z'));
    await player.setQueueAndPlay(songs('x y z'), initialIndex: 2);
    expect(await kept(), ['a', 'b', 'c']);

    // The same through a song whose list loads after it.
    await player.playWithQueue(
      song('y'),
      (_) async => (items: songs('x y z'), index: 1),
    );
    expect(await kept(), ['a', 'b', 'c']);
    expect(ids(), 'x y z');
  });

  test('songs picked one after another keep the queue before them', () async {
    await player.setQueueAndPlay(songs('a b c'));
    await player.playWithQueue(
      song('x'),
      (_) async => (items: songs('x y'), index: 0),
    );
    expect(await kept(), ['a', 'b', 'c']);
    expect(ids(), 'x y');
  });

  test('what Autoplay added does not make one song a queue', () async {
    await player.setQueueAndPlay([
      song('a'),
      PlayableMedia.fromJson({...song('b').toJson(), 'autoplay': true})!,
    ]);
    await player.setQueueAndPlay(songs('x y'));
    expect(await kept(), isNull);
  });

  test('a kept queue whose files are gone is dropped', () async {
    await player.setQueueAndPlay(songs('a b'));
    await player.setQueueAndPlay(songs('x y'));
    await kept();
    for (final name in ['a', 'b']) {
      File('${files.path}/$name.flac').deleteSync();
    }
    expect(await playPreviousQueue(runtime), isFalse);
    expect(ids(), 'x y');
    expect(await kept(), isNull);
    expect(await player.previousQueueAvailable.first, isFalse);
  });

  group('undoing Clear', () {
    MusicPlayerController controller() =>
        MusicPlayerController(runtime: runtime);

    test('puts the songs back in their places', () async {
      await player.setQueueAndPlay(songs('a b c d'), initialIndex: 1);
      final undo = controller().clearUpcoming(player.queue.value.sublist(2))!;
      expect(ids(), 'a b');
      undo();
      expect(ids(), 'a b c d');
      expect(player.mediaItem.value?.id, 'b');
      expect(player.playbackState.value.queueIndex, 1);
      undo();
      expect(ids(), 'a b c d');
    });

    test('keeps both orders with shuffle on', () async {
      await player.setQueueAndPlay(songs('a b c d e'), initialIndex: 2);
      await player.setShuffleMode(AudioServiceShuffleMode.all);
      final shuffled = ids();
      final undo = controller().clearUpcoming(player.queue.value.sublist(1))!;
      expect(ids(), 'c');
      undo();
      expect(ids(), shuffled);
      await player.setShuffleMode(AudioServiceShuffleMode.none);
      expect(ids(), 'a b c d e');
      expect(player.mediaItem.value?.id, 'c');
    });

    test('also after shuffle was turned off in between', () async {
      await player.setQueueAndPlay(songs('a b c d e'));
      await player.setShuffleMode(AudioServiceShuffleMode.all);
      final undo = controller().clearUpcoming(player.queue.value.sublist(1))!;
      await player.setShuffleMode(AudioServiceShuffleMode.none);
      undo();
      expect(ids(), 'a b c d e');
    });

    test(
      'keeps songs added since, and does nothing to another queue',
      () async {
        await player.setQueueAndPlay(songs('a b c'));
        final undo = controller().clearUpcoming(player.queue.value.sublist(1))!;
        await player.enqueue(song('x'));
        undo();
        expect(ids(), 'a x b c');

        final late = controller().clearUpcoming(player.queue.value.sublist(1))!;
        await player.setQueueAndPlay(songs('p q'));
        late();
        expect(ids(), 'p q');
      },
    );
  });
}
