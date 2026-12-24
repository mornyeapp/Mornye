import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/services/media_chapters.dart';
import 'package:mornye/services/media_kind.dart';
import 'package:mornye/services/media_progress.dart';
import 'package:mornye/services/playable_media.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  late Database database;
  late MediaProgressStore store;
  final noon = DateTime(2026, 11, 25, 12);

  setUp(() async {
    sqfliteFfiInit();
    database = await MediaProgressStore.openWithFactory(
      databaseFactoryFfi,
      inMemoryDatabasePath,
    );
    store = MediaProgressStore.withDatabase(database);
  });

  tearDown(() => database.close());

  test('an episode keeps its position and a song keeps none', () async {
    await store.save(
      mediaId: 'episode:1',
      kind: MediaKind.episode,
      collectionId: 'show',
      position: const Duration(minutes: 12),
      duration: const Duration(minutes: 40),
      now: noon,
    );
    await store.save(
      mediaId: 'song:1',
      kind: MediaKind.song,
      position: const Duration(minutes: 1),
      duration: const Duration(minutes: 3),
    );

    final episode = await store.read('episode:1');
    expect(episode!.position, const Duration(minutes: 12));
    expect(episode.finished, isFalse);
    expect(episode.fraction, closeTo(0.3, 0.001));
    expect(await store.read('song:1'), isNull);
  });

  test('a backup restores places, never over a later one', () async {
    Future<void> play(String id, int minutes, DateTime now) => store.save(
      mediaId: id,
      kind: MediaKind.episode,
      collectionId: 'podcast:show',
      position: Duration(minutes: minutes),
      now: now,
    );
    Future<int?> placeOf(String id) async =>
        (await store.read(id))?.position.inMinutes;
    await play('episode:old', 5, noon);
    await play('episode:new', 5, noon);
    await store.setSpeed('podcast:show', 1.5);
    await store.setSpeed('book:other', 2);
    final backup = await store.exportJson(MediaKind.episode);
    expect(backup['speeds'], {'podcast:show': 1.5});
    expect(await store.exportJson(MediaKind.radio), {
      'speeds': {'book:other': 2.0},
    });

    final later = noon.add(const Duration(hours: 1));
    await play('episode:new', 20, later);
    await play('episode:old', 1, noon.subtract(const Duration(hours: 1)));
    await store.setSpeed('podcast:show', null);
    await store.restoreFromBackup(MediaKind.episode, {
      ...backup,
      'progress': [
        ...backup['progress']! as List,
        'damaged',
        {'media_id': 'episode:undated'},
      ],
    });
    expect(await placeOf('episode:old'), 5);
    expect(await placeOf('episode:new'), 20);
    expect(await store.read('episode:undated'), isNull);
    expect(await store.speedFor('podcast:show'), 1.5);
  });

  test('reaching the last seconds marks an item finished', () async {
    await store.save(
      mediaId: 'episode:1',
      kind: MediaKind.episode,
      position: const Duration(minutes: 39, seconds: 45),
      duration: const Duration(minutes: 40),
    );
    final heard = await store.read('episode:1');
    expect(heard!.finished, isTrue);
    expect(heard.resumeAt(DateTime.now()), Duration.zero);

    expect(
      MediaProgress.reachesEnd(
        const Duration(seconds: 55),
        const Duration(minutes: 1),
      ),
      isFalse,
    );
    expect(
      MediaProgress.reachesEnd(const Duration(minutes: 5), Duration.zero),
      isFalse,
    );
  });

  test('a break rewinds the resume point a little', () async {
    await store.save(
      mediaId: 'book:1:0',
      kind: MediaKind.book,
      collectionId: 'book:1',
      position: const Duration(minutes: 30),
      duration: const Duration(hours: 2),
      now: noon,
    );
    final progress = (await store.read('book:1:0'))!;

    expect(
      progress.resumeAt(noon.add(const Duration(seconds: 20))),
      const Duration(minutes: 30),
    );
    expect(
      progress.resumeAt(noon.add(const Duration(minutes: 10))),
      const Duration(minutes: 29, seconds: 57),
    );
    expect(
      progress.resumeAt(noon.add(const Duration(days: 3))),
      const Duration(minutes: 29, seconds: 40),
    );
    expect(
      progress.resumeAt(noon.add(const Duration(days: 3)), rewind: false),
      const Duration(minutes: 30),
    );
  });

  test('marking by hand sets and clears the finished state', () async {
    await store.save(
      mediaId: 'episode:2',
      kind: MediaKind.episode,
      collectionId: 'show',
      position: const Duration(minutes: 5),
      duration: const Duration(minutes: 40),
    );
    await store.setFinished(
      mediaId: 'episode:2',
      kind: MediaKind.episode,
      collectionId: 'show',
      finished: true,
    );
    expect((await store.read('episode:2'))!.finished, isTrue);
    expect(
      (await store.read('episode:2'))!.duration,
      const Duration(minutes: 40),
    );

    await store.setFinished(
      mediaId: 'episode:2',
      kind: MediaKind.episode,
      collectionId: 'show',
      finished: false,
    );
    final cleared = (await store.read('episode:2'))!;
    expect(cleared.finished, isFalse);
    expect(cleared.position, Duration.zero);
  });

  test(
    'a collection lists its items, its latest and what is unfinished',
    () async {
      await store.save(
        mediaId: 'book:1:0',
        kind: MediaKind.book,
        collectionId: 'book:1',
        position: const Duration(hours: 1),
        duration: const Duration(hours: 1),
        now: noon,
      );
      await store.save(
        mediaId: 'book:1:1',
        kind: MediaKind.book,
        collectionId: 'book:1',
        position: const Duration(minutes: 7),
        duration: const Duration(hours: 1),
        now: noon.add(const Duration(minutes: 1)),
      );
      await store.save(
        mediaId: 'episode:1',
        kind: MediaKind.episode,
        collectionId: 'show',
        position: const Duration(minutes: 2),
        duration: const Duration(minutes: 30),
        now: noon.add(const Duration(minutes: 2)),
      );

      expect((await store.forCollection('book:1')).keys, {
        'book:1:0',
        'book:1:1',
      });
      expect((await store.latestInCollection('book:1'))!.mediaId, 'book:1:1');
      expect(
        [for (final item in await store.unfinished()) item.mediaId],
        ['episode:1', 'book:1:1'],
      );
      expect(
        [
          for (final item in await store.unfinished(kind: MediaKind.book))
            item.mediaId,
        ],
        ['book:1:1'],
      );

      final before = store.revision.value;
      await store.removeCollection('book:1');
      expect(await store.forCollection('book:1'), isEmpty);
      expect(store.revision.value, greaterThan(before));
    },
  );

  test('a show or book remembers its own speed', () async {
    expect(await store.speedFor('show'), isNull);
    await store.setSpeed('show', 1.5);
    expect(await store.speedFor('show'), 1.5);
    await store.setSpeed('show', null);
    expect(await store.speedFor('show'), isNull);
  });

  test('a queue item keeps its kind and collection through JSON', () {
    const station = PlayableMedia(
      id: 'radio:1',
      source: 'https://stream.example/live',
      title: 'Example FM',
      artist: '',
      kind: MediaKind.radio,
      collectionId: 'radio:1',
    );
    final restored = PlayableMedia.fromJson(station.toJson())!;
    expect(restored.kind, MediaKind.radio);
    expect(restored.collectionId, 'radio:1');

    const song = PlayableMedia(
      id: 'a',
      source: '/music/a.flac',
      title: 'A',
      artist: 'B',
    );
    expect(song.toJson().containsKey('kind'), isFalse);
    expect(PlayableMedia.fromJson(song.toJson())!.kind, MediaKind.song);
    expect(MediaKind.parse('unknown'), MediaKind.song);
  });

  test('chapters are found by position and cached per item', () async {
    final chapters = MediaChapters();
    var loads = 0;
    chapters.register(MediaKind.book, (media) async {
      loads++;
      return const [
        MediaChapter(title: 'Two', start: Duration(minutes: 10)),
        MediaChapter(title: 'One', start: Duration.zero),
      ];
    });
    const part = PlayableMedia(
      id: 'book:1:0',
      source: '/books/one.m4b',
      title: 'One',
      artist: '',
      kind: MediaKind.book,
    );

    final list = await chapters.of(part);
    await chapters.of(part);
    expect(loads, 1);
    expect([for (final chapter in list) chapter.title], ['One', 'Two']);
    expect(MediaChapters.indexAt(list, const Duration(minutes: 3)), 0);
    expect(MediaChapters.indexAt(list, const Duration(minutes: 10)), 1);
    expect(MediaChapters.endOf(list, 0), const Duration(minutes: 10));
    expect(MediaChapters.endOf(list, 1), isNull);

    const song = PlayableMedia(
      id: 'a',
      source: '/a.flac',
      title: '',
      artist: '',
    );
    expect(await chapters.of(song), isEmpty);
  });
}
