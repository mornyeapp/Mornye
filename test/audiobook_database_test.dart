import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/services/audiobooks/audiobook_chapters.dart';
import 'package:mornye/services/audiobooks/audiobook_database.dart';
import 'package:mornye/services/audiobooks/audiobook_models.dart';
import 'package:mornye/services/audiobooks/audiobook_probe.dart';
import 'package:mornye/services/media_chapters.dart';
import 'package:mornye/services/media_kind.dart';
import 'package:mornye/services/playable_media.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

Audiobook _book(String id, String folderId, {String title = 'Book'}) =>
    Audiobook(
      id: id,
      folderId: folderId,
      rootSource: '/books/$title',
      title: title,
      author: 'Writer',
      parts: [
        AudiobookPart(
          index: 0,
          source: '/books/$title/01.m4b',
          title: 'One',
          duration: const Duration(hours: 1),
          sizeBytes: 100000,
          modified: DateTime.fromMillisecondsSinceEpoch(5000),
          probed: true,
        ),
      ],
      addedAt: DateTime(2026, 11, 1),
      tagged: true,
    );

/// ffprobe output for a file with two chapters.
const _probeJson = {
  'format': {
    'duration': '3600.5',
    'tags': {'title': 'One', 'ALBUM': 'Book', 'artist': 'Writer'},
  },
  'streams': [
    {'codec_type': 'audio', 'duration': '3600.5'},
    {
      'codec_type': 'video',
      'disposition': {'attached_pic': 1},
    },
  ],
  'chapters': [
    {
      'start_time': '1800.000000',
      'end_time': '3600.500000',
      'tags': {'title': 'Second half'},
    },
    {
      'start_time': '0.000000',
      'end_time': '1800.000000',
      'tags': {'title': 'First half'},
    },
  ],
};

void main() {
  late Database database;
  late AudiobookDatabase store;

  setUp(() async {
    sqfliteFfiInit();
    database = await AudiobookDatabase.openWithFactory(
      databaseFactoryFfi,
      inMemoryDatabasePath,
    );
    store = AudiobookDatabase.withDatabase(database);
  });

  tearDown(() => database.close());

  test('folders and books round trip', () async {
    final folder = AudiobookFolder.create(
      kind: AudiobookFolderKind.network,
      location: 'network://nas/Audiobooks',
      bookmark: 'abc',
      now: DateTime(2026, 11, 2),
    );
    await store.upsertFolder(folder);
    await store.replaceBooks(folder.id, [
      _book('book:b', folder.id, title: 'Beta'),
      _book('book:a', folder.id, title: 'alpha'),
    ]);

    final folders = await store.folders();
    expect(folders.single.location, 'network://nas/Audiobooks');
    expect(folders.single.kind, AudiobookFolderKind.network);
    expect(folders.single.bookmark, 'abc');
    expect(folders.single.name, 'Audiobooks');

    final books = await store.books(folderId: folder.id);
    expect(books.map((b) => b.title), ['alpha', 'Beta']);
    final beta = (await store.book('book:b'))!;
    expect(beta.parts.single.duration, const Duration(hours: 1));
    expect(beta.parts.single.signature, '100000:5000');
    expect(beta.parts.single.probed, isTrue);
    expect(beta.tagged, isTrue);
  });

  Future<void> mark(String id) => store.upsertBookmark(
    AudiobookBookmark(
      id: 'mark:$id',
      bookId: id,
      partIndex: 0,
      position: const Duration(minutes: 3),
      createdAt: DateTime(2026),
    ),
  );

  test('replacing a folder keeps bookmarks across deletion batches', () async {
    final folder = AudiobookFolder.create(
      kind: AudiobookFolderKind.localPath,
      location: '/books',
    );
    final other = AudiobookFolder.create(
      kind: AudiobookFolderKind.localPath,
      location: '/other',
    );
    await store.replaceFolders([folder, other]);
    final keep = _book('book:keep', folder.id);
    final untouched = _book('book:other', other.id);
    await store.replaceBooks(folder.id, [
      keep,
      for (var i = 0; i <= 400; i++) _book('book:$i', folder.id),
    ]);
    await store.replaceBooks(other.id, [untouched]);
    for (final id in ['book:0', 'book:400', keep.id, untouched.id]) {
      await mark(id);
    }
    final removed = await store.replaceBooks(folder.id, [keep]);
    expect(removed, hasLength(401));
    expect((await store.books(folderId: folder.id)).single.id, keep.id);
    expect(
      (await store.allBookmarks()).map((b) => b.bookId),
      unorderedEquals([keep.id, untouched.id]),
    );
    expect((await store.replaceFolders([other])).single.id, keep.id);
    expect((await store.books()).single.id, untouched.id);
    expect((await store.allBookmarks()).single.bookId, untouched.id);
  });

  test('a failed rescan rolls back book and bookmark changes', () async {
    final original = _book('book:original', 'f');
    await store.replaceBooks('f', [original]);
    await mark(original.id);
    await database.execute('''
      CREATE TRIGGER reject_book BEFORE INSERT ON books
      WHEN NEW.id = 'book:broken' BEGIN SELECT RAISE(ABORT, 'rejected'); END
    ''');
    await expectLater(
      store.replaceBooks('f', [
        _book('book:added', 'f'),
        _book('book:broken', 'f'),
      ]),
      throwsA(isA<DatabaseException>()),
    );
    expect((await store.books()).single.id, original.id);
    expect(
      (await store.bookmarks(original.id)).single.id,
      'mark:book:original',
    );
  });

  test(
    'chapter cache replaces a version and removes only requested sources',
    () async {
      await store.saveChapters('first', 'old', []);
      await store.saveChapters('first', 'new', []);
      await store.saveChapters('last', 'new', []);
      await store.saveChapters('other', 'new', []);
      expect(await store.chapters('first', 'old'), isNull);
      expect(await store.chapters('first', 'new'), isEmpty);
      await store.removeChapters([
        'first',
        for (var i = 0; i < 399; i++) 'part:$i',
        'last',
      ]);
      expect(await store.chapters('first', 'new'), isNull);
      expect(await store.chapters('last', 'new'), isNull);
      expect(await store.chapters('other', 'new'), isEmpty);
    },
  );

  test('removing a folder removes its books', () async {
    final folder = AudiobookFolder.create(
      kind: AudiobookFolderKind.localPath,
      location: '/books',
    );
    await store.upsertFolder(folder);
    await store.replaceBooks(folder.id, [_book('book:a', folder.id)]);
    await store.replaceBooks('x', [_book('book:z', 'x')]);
    final removed = await store.removeFolder(folder.id);
    expect(removed.single.id, 'book:a');
    expect(await store.folders(), isEmpty);
    expect((await store.books()).single.id, 'book:z');
  });

  test('bookmarks sort by part and place, and keep notes', () async {
    for (final (id, part, minutes) in [('c', 1, 1), ('a', 0, 9), ('b', 0, 2)]) {
      await store.upsertBookmark(
        AudiobookBookmark(
          id: id,
          bookId: 'book:a',
          partIndex: part,
          position: Duration(minutes: minutes),
          createdAt: DateTime(2026),
        ),
      );
    }
    expect((await store.bookmarks('book:a')).map((b) => b.id), ['b', 'a', 'c']);
    final edited = (await store.bookmark('a'))!.copyWith(note: 'Twist');
    await store.upsertBookmark(edited);
    expect((await store.bookmark('a'))!.note, 'Twist');
    await store.removeBookmark('a');
    expect(await store.bookmark('a'), isNull);
  });

  test('probe JSON gives tags, length, ordered chapters and cover', () {
    final info = AudiobookFileInfo.fromProbeJson(_probeJson);
    expect(info.tag('album'), 'Book');
    expect(info.tag('title'), 'One');
    expect(info.duration, const Duration(milliseconds: 3600500));
    expect(info.hasEmbeddedCover, isTrue);
    expect(info.chapters.map((c) => c.title), ['First half', 'Second half']);
    expect(info.chapters.first.start, Duration.zero);
    expect(info.chapters.last.end, const Duration(milliseconds: 3600500));
  });

  test('one chapter over the whole file counts as none', () {
    final info = AudiobookFileInfo.fromProbeJson({
      'format': {'duration': '60'},
      'chapters': [
        {'start_time': '0.0', 'end_time': '60.0'},
      ],
    });
    expect(info.chapters, isEmpty);
  });

  test('Ogg stream tags fill in what the container lacks', () {
    final info = AudiobookFileInfo.fromProbeJson({
      'format': {
        'tags': {'title': 'From format'},
      },
      'streams': [
        {
          'codec_type': 'audio',
          'duration': '12.5',
          'tags': {'TITLE': 'From stream', 'ALBUM': 'Stream album'},
        },
      ],
    });
    expect(info.tag('title'), 'From format');
    expect(info.tag('album'), 'Stream album');
    expect(info.duration, const Duration(milliseconds: 12500));
  });

  group('chapter reader', () {
    late List<String> probes;
    late AudiobookChapterReader reader;

    setUp(() {
      probes = [];
      reader = AudiobookChapterReader(
        database: store,
        probe: (source) async {
          probes.add(source);
          if (source.endsWith('broken.m4b')) return null;
          return AudiobookFileInfo.fromProbeJson(
            source.endsWith('01.m4b')
                ? _probeJson
                : const {'format': <String, Object?>{}},
          );
        },
      );
    });

    test('reads once per file version and caches empty lists', () async {
      final book = _book('book:a', 'f', title: 'Novel');
      await store.replaceBooks(book.folderId, [book]);

      final first = await reader.ofPart(book, 0);
      final again = await reader.ofPart(book, 0);
      expect(first.map((c) => c.title), ['First half', 'Second half']);
      expect(again.map((c) => c.start), first.map((c) => c.start));
      expect(probes, hasLength(1));

      final changed = book.copyWith(
        parts: [book.parts.single.copyWith(sizeBytes: 1)],
      );
      await reader.ofPart(changed, 0);
      expect(probes, hasLength(2));
    });

    test('a book queue item finds its part by id', () async {
      final book = _book('book:a', 'f', title: 'Novel');
      await store.replaceBooks(book.folderId, [book]);
      final media = PlayableMedia(
        id: book.partMediaId(0),
        source: book.parts.single.source,
        title: 'One',
        artist: 'Writer',
        kind: MediaKind.book,
        collectionId: book.id,
      );
      expect(await reader.ofMedia(media), hasLength(2));
      expect(await reader.ofMedia(media), hasLength(2));
      expect(probes, hasLength(1));

      final song = PlayableMedia(
        id: 's',
        source: '/x.mp3',
        title: '',
        artist: '',
      );
      expect(await reader.ofMedia(song), isEmpty);
    });

    test(
      'a file without chapters and a failed probe give empty lists',
      () async {
        final plain = _book('book:p', 'f', title: 'Plain');
        final noChapters = plain.copyWith(
          parts: [plain.parts.single.copyWith(source: '/books/Plain/02.m4b')],
        );
        expect(await reader.ofPart(noChapters, 0), isEmpty);
        expect(await reader.ofPart(noChapters, 0), isEmpty);
        expect(probes, hasLength(1));

        final broken = plain.copyWith(
          parts: [plain.parts.single.copyWith(source: '/books/broken.m4b')],
        );
        expect(await reader.ofPart(broken, 0), isEmpty);
        expect(await reader.ofPart(broken, 0), isEmpty);
        expect(probes, hasLength(3));
      },
    );

    test('installing registers the book loader', () async {
      installAudiobookChapters(reader: reader);
      final book = _book('book:a', 'f', title: 'Novel');
      await store.replaceBooks(book.folderId, [book]);
      final chapters = await MediaChapters.instance.of(
        PlayableMedia(
          id: book.partMediaId(0),
          source: book.parts.single.source,
          title: 'One',
          artist: 'Writer',
          kind: MediaKind.book,
          collectionId: book.id,
        ),
      );
      expect(chapters, hasLength(2));
    });
  });

  test('part media ids carry a key of the file, not its index', () {
    final book = _book('book:0123456789abcdef', 'f', title: 'Novel');
    final part = book.parts.single;
    final key = audiobookPartKey(part.source);
    expect(key, hasLength(12));
    expect(part.key, key);
    expect(book.partMediaId(0), 'book:0123456789abcdef:$key');
    expect(parseAudiobookPartMediaId(book.partMediaId(0)), (
      bookId: 'book:0123456789abcdef',
      partKey: key,
    ));
    expect(book.partForMediaId(book.partMediaId(0)), same(part));
    expect(book.partForMediaId('book:other:$key'), isNull);
    expect(parseAudiobookPartMediaId('book:0123456789abcdef:12'), isNull);
    expect(parseAudiobookPartMediaId('book:0123456789abcdef'), isNull);
    expect(parseAudiobookPartMediaId('episode:a:b'), isNull);

    // A rebased source keeps the key, and so the queue id, it was found with.
    final moved = part.copyWith(source: '/elsewhere/Novel/01.m4b');
    expect(moved.key, key);
    expect(AudiobookPart.fromJson(moved.toJson())!.key, key);
  });
}
