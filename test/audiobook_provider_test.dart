import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/providers/audiobook_provider.dart';
import 'package:mornye/services/audiobooks/audiobook_database.dart';
import 'package:mornye/services/audiobooks/audiobook_listing.dart';
import 'package:mornye/services/audiobooks/audiobook_probe.dart';
import 'package:mornye/services/audiobooks/audiobook_scanner.dart';
import 'package:mornye/services/media_kind.dart';
import 'package:mornye/services/media_progress.dart';
import 'package:mornye/services/playable_media.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

/// Folders held in memory: location to its files, each `name: size`.
class _Listing implements AudiobookListing {
  final folders = <String, Map<String, int>>{};
  final unavailable = <String>{};

  @override
  Future<List<AudiobookEntry>> list(String location) async {
    if (unavailable.contains(location)) {
      throw AudiobookFolderUnavailable(location);
    }
    final entries = <AudiobookEntry>[];
    for (final MapEntry(key: path, value: files) in folders.entries) {
      if (path == location) {
        for (final MapEntry(key: name, value: size) in files.entries) {
          entries.add(
            AudiobookEntry(
              name: name,
              location: '$path/$name',
              size: size,
              modified: DateTime.fromMillisecondsSinceEpoch(1),
            ),
          );
        }
      } else if (path.startsWith('$location/') &&
          !path.substring(location.length + 1).contains('/')) {
        entries.add(
          AudiobookEntry(
            name: path.substring(location.length + 1),
            location: path,
            isDirectory: true,
          ),
        );
      }
    }
    return entries;
  }

  @override
  Future<bool> copy(String location, File output) async => false;
}

class _Played {
  _Played(this.items, this.index, this.position);

  final List<PlayableMedia> items;
  final int index;
  final Duration? position;
}

class _ProgressStore extends MediaProgressStore {
  _ProgressStore(super.database) : super.withDatabase();

  int reads = 0;

  @override
  Future<Map<String, MediaProgress>> forCollection(String collectionId) {
    reads++;
    return super.forCollection(collectionId);
  }
}

void main() {
  late Database booksDb;
  late Database progressDb;
  late _ProgressStore progress;
  late _Listing listing;
  late Directory covers;
  late List<_Played> played;
  late ProviderContainer container;

  const big = 100000;

  setUp(() async {
    sqfliteFfiInit();
    covers = await Directory.systemTemp.createTemp('audiobook_provider');
    // Two in-memory opens would share one database; each gets a file.
    booksDb = await AudiobookDatabase.openWithFactory(
      databaseFactoryFfi,
      '${covers.path}/books.db',
    );
    progressDb = await MediaProgressStore.openWithFactory(
      databaseFactoryFfi,
      '${covers.path}/progress.db',
    );
    progress = _ProgressStore(progressDb);
    listing = _Listing();
    played = [];
    final database = AudiobookDatabase.withDatabase(booksDb);
    container = ProviderContainer(
      overrides: [
        audiobookDatabaseProvider.overrideWithValue(database),
        audiobookProgressStoreProvider.overrideWithValue(progress),
        audiobookScannerProvider.overrideWithValue(
          AudiobookScanner(
            listingFor: (_) => listing,
            probe: (source) async => AudiobookFileInfo(
              tags: {'artist': 'Writer ${source.split('/')[2]}'},
              duration: const Duration(minutes: 30),
              hasEmbeddedCover: true,
            ),
            extractCover: (_, output) async {
              await output.writeAsBytes([1]);
              return true;
            },
            coverDirectory: () async => covers,
            onChapters: database.saveChapters,
          ),
        ),
        audiobookPlayerProvider.overrideWithValue((
          items, {
          required index,
          position,
        }) async {
          played.add(_Played(items, index, position));
        }),
      ],
    );
    container.listen(audiobooksProvider, (_, _) {});
  });

  tearDown(() async {
    container.dispose();
    await booksDb.close();
    await progressDb.close();
    await covers.delete(recursive: true);
  });

  AudiobooksNotifier notifier() => container.read(audiobooksProvider.notifier);
  AudiobooksState state() => container.read(audiobooksProvider);

  Future<AudiobookFolder> addBooks(String root, List<String> books) async {
    for (final book in books) {
      listing.folders['$root/$book'] = {'01.mp3': big, '02.mp3': big};
    }
    listing.folders[root] = {};
    final folder = await notifier().addFolder(
      kind: AudiobookFolderKind.localPath,
      location: root,
      scan: false,
    );
    await notifier().rescan(folderId: folder.id);
    return folder;
  }

  test('a folder scan fills the state and the store', () async {
    final folder = await addBooks('/a', ['Beta', 'Alpha']);
    expect(state().isLoaded, isTrue);
    expect(state().folders.single.id, folder.id);
    expect(state().books.map((b) => b.title), ['Alpha', 'Beta']);
    expect(state().books.first.author, 'Writer Alpha');
    expect(state().isScanning, isFalse);

    final again = await notifier().addFolder(
      kind: AudiobookFolderKind.localPath,
      location: '/a',
      scan: false,
    );
    expect(again.id, folder.id);
    expect(state().folders, hasLength(1));

    final stored = await container.read(audiobookDatabaseProvider).books();
    expect(stored, hasLength(2));
  });

  test('the books to go on with are kept while the page is away', () async {
    await addBooks('/a', ['Alpha']);
    final page = container.listen(audiobooksInProgressProvider, (_, _) {});
    await container.read(audiobooksInProgressProvider.future);
    expect(page.read().hasValue, isTrue);
    page.close();
    await container.pump();
    final back = container.listen(audiobooksInProgressProvider, (_, _) {});
    expect(back.read().hasValue, isTrue);
  });

  test('an unreachable folder keeps its books and reports why', () async {
    final folder = await addBooks('/a', ['Alpha']);
    listing.unavailable.add('/a');
    await notifier().rescan();
    expect(state().books, hasLength(1));
    expect(state().failures[folder.id], AudiobookScanFailure.unavailable);

    listing.unavailable.clear();
    await notifier().rescan();
    expect(state().failures, isEmpty);
  });

  test(
    'removing a folder forgets its books, covers, bookmarks and progress',
    () async {
      final folder = await addBooks('/a', ['Alpha']);
      await addBooks('/b', ['Other']);
      final book = state().books.firstWhere((b) => b.title == 'Alpha');
      expect(await File(book.coverPath!).exists(), isTrue);
      await progress.save(
        mediaId: book.partMediaId(0),
        kind: MediaKind.book,
        collectionId: book.id,
        position: const Duration(minutes: 3),
        duration: const Duration(minutes: 30),
      );
      await notifier().addBookmark(
        book.id,
        partIndex: 0,
        position: const Duration(minutes: 2),
      );

      await notifier().removeFolder(folder.id);
      expect(state().folders.map((f) => f.location), ['/b']);
      expect(state().books.map((b) => b.title), ['Other']);
      expect(await File(book.coverPath!).exists(), isFalse);
      expect(await progress.forCollection(book.id), isEmpty);
      expect(
        await container.read(audiobookDatabaseProvider).bookmarks(book.id),
        isEmpty,
      );
    },
  );

  test('a backup keeps folders only and restores them', () async {
    await addBooks('/a', ['Alpha']);
    final json = await notifier().exportJson();
    final decoded = jsonDecode(json) as Map<String, dynamic>;
    expect(decoded['folders'], hasLength(1));
    expect(json, isNot(contains('Alpha')));

    await addBooks('/b', ['Other']);
    await notifier().restoreFromBackup(json);
    await notifier().rescan();
    expect(state().folders.map((f) => f.location), ['/a']);
    expect(state().books.map((b) => b.title), ['Alpha']);
  });

  test('a backup brings back places, speeds and bookmarks', () async {
    final folder = await addBooks('/a', ['Alpha']);
    final book = state().books.single;
    const place = Duration(minutes: 3);
    await progress.save(
      mediaId: book.partMediaId(1),
      kind: MediaKind.book,
      collectionId: book.id,
      position: place,
      duration: const Duration(minutes: 30),
    );
    await progress.setSpeed(book.id, 1.5);
    await notifier().addBookmark(
      book.id,
      partIndex: 1,
      position: place,
      note: 'Here',
    );
    final json = await notifier().exportJson();

    await notifier().removeFolder(folder.id);
    expect(await progress.read(book.partMediaId(1)), isNull);
    await notifier().restoreFromBackup(json);
    await notifier().rescan();
    expect(state().books.single.id, book.id);
    expect((await progress.read(book.partMediaId(1)))?.position, place);
    expect(await progress.speedFor(book.id), 1.5);
    final marks = await container.read(
      audiobookBookmarksProvider(book.id).future,
    );
    expect(marks.single.note, 'Here');
    expect(marks.single.partIndex, 1);
  });

  test('book progress follows the store', () async {
    await addBooks('/a', ['Alpha']);
    final book = state().books.single;
    final provider = audiobookProgressProvider(book.id);
    container.listen(provider, (_, _) {});
    expect((await container.read(provider.future)).started, isFalse);

    await progress.save(
      mediaId: book.partMediaId(1),
      kind: MediaKind.book,
      collectionId: book.id,
      position: const Duration(minutes: 10),
      duration: const Duration(minutes: 30),
    );
    final after = await container.read(provider.future);
    expect(after.currentPart, 1);
    expect(after.position, const Duration(minutes: 10));
    expect(after.remaining, const Duration(minutes: 50));
  });

  test('a tile and its chapters share progress reads for one book', () async {
    await addBooks('/a', ['Alpha', 'Beta']);
    final book = state().books.first;
    final id = book.partMediaId(0);
    final tile = audiobookProgressProvider(book.id);
    final chapters = audiobookStoredProgressProvider(book.id);
    final tileListener = container.listen(tile, (_, _) {});
    final chapterListener = container.listen(chapters, (_, _) {});
    Future<AudiobookProgress> read() async {
      await container.read(chapters.future);
      return container.read(tile.future);
    }

    Future<void> save(MediaKind kind, String collectionId) => progress.save(
      mediaId: collectionId == book.id ? id : 'other:$collectionId',
      kind: kind,
      collectionId: collectionId,
      position: const Duration(minutes: 1),
      duration: const Duration(minutes: 30),
    );

    expect((await read()).started, isFalse);
    final initial = progress.reads;
    await save(MediaKind.episode, 'show');
    await read();
    await save(MediaKind.book, state().books.last.id);
    await read();
    await progress.setSpeed(book.id, 1.5);
    await read();
    final unrelated = progress.reads - initial;
    await save(MediaKind.book, book.id);
    expect((await read()).position, const Duration(minutes: 1));
    final updated = progress.reads - initial - unrelated;
    expect((initial, unrelated, updated), (1, 0, 1));

    await progress.setFinished(
      mediaId: id,
      kind: MediaKind.book,
      collectionId: book.id,
      finished: true,
    );
    expect((await read()).currentPart, 1);
    expect(container.read(chapters).requireValue[id]?.finished, isTrue);
    // A deletion without collection metadata must still refresh both.
    await progress.remove(id);
    expect((await read()).started, isFalse);
    expect(container.read(chapters).requireValue, isEmpty);

    tileListener.close();
    chapterListener.close();
    await container.pump();
    expect(container.read(chapters.exists), isFalse);
  });

  test('books in progress come newest first', () async {
    await addBooks('/a', ['Alpha', 'Beta', 'Gamma']);
    final books = {for (final b in state().books) b.title: b};
    Future<void> touch(String title, int minute) => progress.save(
      mediaId: books[title]!.partMediaId(0),
      kind: MediaKind.book,
      collectionId: books[title]!.id,
      position: const Duration(minutes: 1),
      duration: const Duration(minutes: 30),
      now: DateTime(2026, 11, 25, 12, minute),
    );
    await touch('Alpha', 1);
    await touch('Gamma', 5);
    container.listen(audiobooksInProgressProvider, (_, _) {});
    final list = await container.read(audiobooksInProgressProvider.future);
    expect(list.map((e) => e.book.title), ['Gamma', 'Alpha']);
  });

  test('sorted lists and authors', () async {
    await addBooks('/a', ['Zed', 'Alpha']);
    expect(
      container
          .read(audiobooksSortedProvider(AudiobookSort.title))
          .map((b) => b.title),
      ['Alpha', 'Zed'],
    );
    final groups = container.read(audiobooksByAuthorProvider);
    expect(groups.map((g) => g.author), ['Writer Alpha', 'Writer Zed']);
    expect(
      container.read(audiobookProvider(state().books.first.id))?.title,
      'Alpha',
    );
  });

  test('bookmarks add, edit and delete', () async {
    await addBooks('/a', ['Alpha']);
    final book = state().books.single;
    final provider = audiobookBookmarksProvider(book.id);
    container.listen(provider, (_, _) {});
    final mark = await notifier().addBookmark(
      book.id,
      partIndex: 1,
      position: const Duration(minutes: 4),
      note: ' Clue ',
    );
    expect((await container.read(provider.future)).single.note, 'Clue');
    await notifier().editBookmarkNote(mark, 'Big clue');
    expect((await container.read(provider.future)).single.note, 'Big clue');
    await notifier().deleteBookmark(mark);
    expect(await container.read(provider.future), isEmpty);
  });

  test('playing a book starts where listening stopped', () async {
    await addBooks('/a', ['Alpha']);
    final book = state().books.single;
    final actions = container.read(audiobookActionsProvider);

    await actions.play(book);
    expect(played.last.index, 0);
    expect(played.last.position, isNull);
    expect(played.last.items, hasLength(2));

    await progress.save(
      mediaId: book.partMediaId(1),
      kind: MediaKind.book,
      collectionId: book.id,
      position: const Duration(minutes: 7),
      duration: const Duration(minutes: 30),
    );
    await actions.play(book);
    expect(played.last.index, 1);

    await actions.play(
      book,
      partIndex: 0,
      position: const Duration(minutes: 12),
    );
    expect(played.last.index, 0);
    expect(played.last.position, const Duration(minutes: 12));

    await actions.markFinished(book, true);
    final finished = await progress.forCollection(book.id);
    expect(finished.values.every((p) => p.finished), isTrue);
    await actions.play(book);
    expect(played.last.index, 0);

    await actions.restart(book);
    final reset = await progress.forCollection(book.id);
    expect(reset.values.any((p) => p.finished || p.started), isFalse);
    expect(played.last.index, 0);
    expect(played.last.position, Duration.zero);
  });

  test('book queue items follow the shared contract', () async {
    await addBooks('/a', ['Alpha']);
    final book = state().books.single;
    final items = bookPlayables(book);
    String key(String source) =>
        sha1.convert(utf8.encode(source)).toString().substring(0, 12);
    expect(items.map((i) => i.id), [
      '${book.id}:${key('/a/Alpha/01.mp3')}',
      '${book.id}:${key('/a/Alpha/02.mp3')}',
    ]);
    final first = items.first;
    expect(first.kind, MediaKind.book);
    expect(first.collectionId, book.id);
    expect(first.source, '/a/Alpha/01.mp3');
    expect(first.album, 'Alpha');
    expect(first.artist, 'Writer Alpha');
    expect(first.duration, const Duration(minutes: 30));
    expect(first.artUri, Uri.file(book.coverPath!).toString());
    final restored = PlayableMedia.fromJson(first.toJson())!;
    expect(restored.kind, MediaKind.book);
    expect(restored.collectionId, book.id);
  });

  test(
    'a file added in front keeps every old part\'s progress on its file',
    () async {
      await addBooks('/a', ['Alpha']);
      final before = state().books.single;
      final firstId = before.partMediaId(0);
      final secondId = before.partMediaId(1);
      await progress.setFinished(
        mediaId: firstId,
        kind: MediaKind.book,
        collectionId: before.id,
        finished: true,
        duration: const Duration(minutes: 30),
      );
      await progress.save(
        mediaId: secondId,
        kind: MediaKind.book,
        collectionId: before.id,
        position: const Duration(minutes: 7),
        duration: const Duration(minutes: 30),
      );
      await notifier().addBookmark(
        before.id,
        partIndex: 1,
        position: const Duration(minutes: 6),
      );

      // 00.mp3 sorts before both old files.
      listing.folders['/a/Alpha']!['00.mp3'] = big;
      await notifier().rescan();
      final after = state().books.single;
      expect(after.id, before.id);
      expect(after.parts.map((p) => p.fileName), [
        '00.mp3',
        '01.mp3',
        '02.mp3',
      ]);
      expect(after.partMediaId(1), firstId);
      expect(after.partMediaId(2), secondId);

      final stored = await progress.forCollection(after.id);
      expect(stored[after.partMediaId(1)]!.finished, isTrue);
      expect(
        stored[after.partMediaId(2)]!.position,
        const Duration(minutes: 7),
      );
      expect(stored.containsKey(after.partMediaId(0)), isFalse);

      final overall = AudiobookProgress.of(after, stored);
      expect(overall.currentPart, 2);
      expect(overall.position, const Duration(minutes: 7));
      expect(overall.listened, const Duration(minutes: 37));

      await container.read(audiobookActionsProvider).play(after);
      expect(played.last.index, 2);
      expect(played.last.items[2].id, secondId);

      final provider = audiobookBookmarksProvider(after.id);
      container.listen(provider, (_, _) {});
      final marks = await container.read(provider.future);
      expect(marks.single.partIndex, 2);
      expect(marks.single.partKey, after.parts[2].key);
    },
  );
}
