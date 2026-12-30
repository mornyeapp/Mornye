import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';
import 'package:mornye/providers/music_player_provider.dart'
    show musicPlayerControllerProvider;
import 'package:mornye/services/audiobooks/audiobook_chapters.dart';
import 'package:mornye/services/audiobooks/audiobook_database.dart';
import 'package:mornye/services/audiobooks/audiobook_listing.dart';
import 'package:mornye/services/audiobooks/audiobook_models.dart';
import 'package:mornye/services/audiobooks/audiobook_names.dart';
import 'package:mornye/services/audiobooks/audiobook_progress.dart';
import 'package:mornye/services/audiobooks/audiobook_scanner.dart';
import 'package:mornye/services/media_kind.dart';
import 'package:mornye/services/media_progress.dart';
import 'package:mornye/services/playable_media.dart';
import 'package:mornye/services/spoken_playables.dart';
import 'package:mornye/utils/ios_container_paths.dart';
import 'package:mornye/utils/logger.dart';

export 'package:mornye/services/audiobooks/audiobook_models.dart';
export 'package:mornye/services/audiobooks/audiobook_progress.dart';
export 'package:mornye/services/audiobooks/audiobook_scanner.dart'
    show AudiobookScanProgress;
export 'package:mornye/services/spoken_playables.dart' show bookPlayables;

final _log = AppLogger('Audiobooks');

/// Why the last scan of a folder did not finish.
enum AudiobookScanFailure {
  /// The folder could not be read: unmounted, permission lost, offline.
  unavailable,

  /// Anything else went wrong.
  failed,
}

/// Shared across scan ticks until the scanner publishes a new list. Each
/// file read changes the status line, but need not re-sort the grid or
/// reload listening progress for every book.
class _BookIndex {
  _BookIndex(List<Audiobook> books) : books = List.unmodifiable(books);

  final List<Audiobook> books;
  late final byId = {for (final book in books) book.id: book};
  late final counts = _folderCounts();

  Map<String, int> _folderCounts() {
    final counts = <String, int>{};
    for (final book in books) {
      counts[book.folderId] = (counts[book.folderId] ?? 0) + 1;
    }
    return counts;
  }
}

/// The audiobook folders, the books found in them and the scan running.
@immutable
class AudiobooksState {
  AudiobooksState({
    this.folders = const [],
    List<Audiobook> books = const [],
    this.isLoaded = false,
    this.scan = AudiobookScanProgress.idle,
    this.failures = const {},
  }) : _index = _BookIndex(books);

  const AudiobooksState._(
    this._index, {
    required this.folders,
    required this.isLoaded,
    required this.scan,
    required this.failures,
  });

  final List<AudiobookFolder> folders;
  final _BookIndex _index;

  /// Every book, by title.
  List<Audiobook> get books => _index.books;
  final bool isLoaded;
  final AudiobookScanProgress scan;

  /// The folders whose last scan failed, by folder id.
  final Map<String, AudiobookScanFailure> failures;

  bool get isScanning => scan.running;

  Audiobook? bookById(String id) => _index.byId[id];

  int bookCountIn(String folderId) => _index.counts[folderId] ?? 0;

  List<Audiobook> booksIn(String folderId) => [
    for (final book in books)
      if (book.folderId == folderId) book,
  ];

  AudiobooksState copyWith({
    List<AudiobookFolder>? folders,
    List<Audiobook>? books,
    bool? isLoaded,
    AudiobookScanProgress? scan,
    Map<String, AudiobookScanFailure>? failures,
  }) => AudiobooksState._(
    books == null ? _index : _BookIndex(books),
    folders: folders ?? this.folders,
    isLoaded: isLoaded ?? this.isLoaded,
    scan: scan ?? this.scan,
    failures: failures ?? this.failures,
  );
}

int _byTitle(Audiobook a, Audiobook b) {
  final order = AudiobookNames.natural(a.title, b.title);
  return order != 0 ? order : a.id.compareTo(b.id);
}

final audiobookDatabaseProvider = Provider<AudiobookDatabase>(
  (ref) => AudiobookDatabase.instance,
);

/// Where the player keeps each book file's position.
final audiobookProgressStoreProvider = Provider<MediaProgressStore>(
  (ref) => MediaProgressStore.instance,
);

final audiobookScannerProvider = Provider<AudiobookScanner>((ref) {
  final database = ref.watch(audiobookDatabaseProvider);
  return AudiobookScanner(onChapters: database.saveChapters);
});

/// Starts [items] at [index]; [position] is an explicit start, else the
/// player resumes from the progress store by itself.
typedef AudiobookPlayer =
    Future<void> Function(
      List<PlayableMedia> items, {
      required int index,
      Duration? position,
    });

final audiobookPlayerProvider = Provider<AudiobookPlayer>(
  (ref) =>
      (items, {required index, position}) => ref
          .read(musicPlayerControllerProvider)
          .playAll(items, initialIndex: index, initialPosition: position),
);

class AudiobooksNotifier extends Notifier<AudiobooksState> {
  late AudiobookDatabase _db;
  late MediaProgressStore _progress;
  late AudiobookScanner _scanner;
  Future<void>? _loadFuture;
  Future<void> _mutationTail = Future<void>.value();
  Future<void> _scanTail = Future<void>.value();
  final _cancelled = <String>{};
  int _bookmarkCounter = 0;
  static final _held = <String>{};

  @override
  AudiobooksState build() {
    _db = ref.watch(audiobookDatabaseProvider);
    _progress = ref.watch(audiobookProgressStoreProvider);
    _scanner = ref.watch(audiobookScannerProvider);
    installAudiobookChapters(reader: AudiobookChapterReader(database: _db));
    void onScan() {
      if (ref.mounted) state = state.copyWith(scan: _scanner.progress.value);
    }

    _scanner.progress.addListener(onScan);
    ref.onDispose(() => _scanner.progress.removeListener(onScan));
    _loadFuture = _load();
    return AudiobooksState();
  }

  Future<void> _load() async {
    try {
      final folders = await _db.folders();
      if (Platform.isIOS) unawaited(_holdFolders(folders));
      final books = await _rebased(await _db.books());
      if (!ref.mounted) return;
      state = state.copyWith(
        folders: folders,
        books: books..sort(_byTitle),
        isLoaded: true,
      );
    } catch (error, stack) {
      _log.e('Failed to load audiobooks', error, stack);
      if (ref.mounted) state = state.copyWith(isLoaded: true);
    }
  }

  /// iOS lets the app read a chosen folder once its bookmark was opened, and
  /// no scan does that at launch. The folders stay open while the app runs.
  static Future<void> _holdFolders(List<AudiobookFolder> folders) async {
    for (final folder in folders) {
      if (!_held.add(folder.id)) continue;
      try {
        await AudiobookScanner.defaultOpen(folder);
      } on Object catch (error) {
        _held.remove(folder.id);
        _log.w('Could not open an audiobook folder: $error');
      }
    }
  }

  /// iOS moves the app's data folder on updates; follow it for app paths.
  static Future<List<Audiobook>> _rebased(List<Audiobook> books) async {
    if (!Platform.isIOS) return books;
    final String documents;
    try {
      documents = (await getApplicationDocumentsDirectory()).path;
    } on Object {
      return books;
    }
    String move(String path) =>
        path.startsWith('/') ? rebaseIosSandboxPath(path, documents) : path;
    return [
      for (final book in books)
        book.copyWith(
          coverPath: () =>
              book.coverPath == null ? null : move(book.coverPath!),
          parts: [
            for (final part in book.parts)
              part.copyWith(source: move(part.source)),
          ],
        ),
    ];
  }

  Future<void> _ensureLoaded() async {
    final loading = _loadFuture;
    if (loading != null) await loading;
  }

  /// Runs writes one after another and publishes after they persist.
  Future<T> _mutate<T>(Future<T> Function() mutation) {
    final operation = _mutationTail.then((_) async {
      await _ensureLoaded();
      if (!ref.mounted) throw StateError('Audiobooks provider was disposed');
      return mutation();
    });
    _mutationTail = operation.then<void>(
      (_) {},
      onError: (Object error, StackTrace stack) {},
    );
    return operation;
  }

  /// Adds the folder at [location] and, with [scan], starts looking for
  /// books in it. Adding a folder that is already there returns it.
  Future<AudiobookFolder> addFolder({
    required AudiobookFolderKind kind,
    required String location,
    String? name,
    String? bookmark,
    bool scan = true,
  }) async {
    final folder = await _mutate(() async {
      final trimmed = location.trim();
      if (trimmed.isEmpty) {
        throw const FormatException('Audiobook folder location is empty');
      }
      final existing = state.folders
          .where((folder) => folder.location == trimmed)
          .firstOrNull;
      if (existing != null && (bookmark == null || bookmark.isEmpty)) {
        return existing;
      }
      final folder = AudiobookFolder.create(
        kind: kind,
        location: trimmed,
        name: name ?? existing?.name,
        bookmark: bookmark,
        now: existing?.addedAt,
      );
      await _db.upsertFolder(folder);
      state = state.copyWith(
        folders: [
          for (final other in state.folders)
            if (other.id != folder.id) other,
          folder,
        ],
      );
      return folder;
    });
    if (scan) unawaited(rescan(folderId: folder.id));
    return folder;
  }

  /// Removes folder [id] with its books, their covers, chapters, bookmarks
  /// and listening progress.
  Future<void> removeFolder(String id) async {
    _cancelled.add(id);
    await _mutate(() async {
      final removed = await _db.removeFolder(id);
      await _forget(removed);
      final failures = Map.of(state.failures)..remove(id);
      state = state.copyWith(
        folders: [
          for (final folder in state.folders)
            if (folder.id != id) folder,
        ],
        books: [
          for (final book in state.books)
            if (book.folderId != id) book,
        ],
        failures: failures,
      );
    });
  }

  Future<void> _forget(List<Audiobook> books) async {
    if (books.isEmpty) return;
    await _db.removeChapters([
      for (final book in books)
        for (final part in book.parts) part.source,
    ]);
    for (final book in books) {
      await _progress.removeCollection(book.id);
      final cover = book.coverPath;
      if (cover == null) continue;
      try {
        await File(cover).delete();
      } on FileSystemException {
        // Already gone.
      }
    }
  }

  /// Scans [folderId], or every folder, one after another. Failures are
  /// kept in [AudiobooksState.failures] rather than thrown.
  Future<void> rescan({String? folderId}) {
    final run = _scanTail.then((_) async {
      await _ensureLoaded();
      if (!ref.mounted) return;
      final folders = [
        for (final folder in state.folders)
          if (folderId == null || folder.id == folderId) folder,
      ];
      for (final folder in folders) {
        if (!ref.mounted) return;
        await _scanFolder(folder);
      }
    });
    _scanTail = run.then<void>((_) {}, onError: (Object _, StackTrace _) {});
    return run;
  }

  Future<void> _scanFolder(AudiobookFolder folder) async {
    _cancelled.remove(folder.id);
    bool present() =>
        ref.mounted && state.folders.any((other) => other.id == folder.id);
    try {
      final result = await _scanner.scan(
        folder,
        previous: state.booksIn(folder.id),
        onBooks: (books) {
          if (present()) _publish(folder.id, books);
        },
        isCancelled: () => _cancelled.contains(folder.id) || !present(),
      );
      await _mutate(() async {
        if (!present()) return;
        final removed = await _db.replaceBooks(folder.id, result.books);
        await _forget(removed);
        _publish(folder.id, result.books);
        state = state.copyWith(
          failures: Map.of(state.failures)..remove(folder.id),
        );
      });
    } on AudiobookScanCancelled {
      // Removed or stopped; what was stored stays.
    } on AudiobookFolderUnavailable catch (error) {
      _log.w('Audiobook folder unavailable: $error');
      _fail(folder.id, AudiobookScanFailure.unavailable);
    } catch (error, stack) {
      _log.e('Audiobook scan failed', error, stack);
      _fail(folder.id, AudiobookScanFailure.failed);
    }
  }

  void _publish(String folderId, List<Audiobook> books) {
    state = state.copyWith(
      books: [
        for (final book in state.books)
          if (book.folderId != folderId) book,
        ...books,
      ]..sort(_byTitle),
    );
  }

  void _fail(String folderId, AudiobookScanFailure failure) {
    if (!ref.mounted) return;
    state = state.copyWith(failures: {...state.failures, folderId: failure});
  }

  /// The folders, listening places, speeds and bookmarks for the app's
  /// backup; the books themselves are found again by a scan.
  Future<String> exportJson() async {
    await _ensureLoaded();
    final bookmarks = await _db.allBookmarks();
    return jsonEncode({
      'version': 1,
      'folders': [for (final folder in state.folders) folder.toJson()],
      ...await _progress.exportJson(MediaKind.book),
      if (bookmarks.isNotEmpty)
        'bookmarks': [for (final bookmark in bookmarks) bookmark.toJson()],
    });
  }

  /// Puts the folders of a backup made by [exportJson] in place of the
  /// current ones, adds its places and bookmarks, then scans the folders.
  /// [json] is the text or its decoded map.
  Future<void> restoreFromBackup(Object json) async {
    final decoded = json is String ? jsonDecode(json) : json;
    if (decoded is! Map) {
      throw const FormatException('Invalid audiobook backup');
    }
    final raw = decoded['folders'];
    final folders = <AudiobookFolder>[
      if (raw is List)
        for (final entry in raw)
          if (entry is Map)
            ?AudiobookFolder.fromJson(Map<String, dynamic>.from(entry)),
    ];
    final marks = decoded['bookmarks'];
    final bookmarks = <AudiobookBookmark>[
      if (marks is List)
        for (final entry in marks)
          if (entry is Map)
            ?AudiobookBookmark.fromJson(Map<String, dynamic>.from(entry)),
    ];
    await _mutate(() async {
      _cancelled.addAll(state.folders.map((folder) => folder.id));
      final removed = await _db.replaceFolders(folders);
      await _forget(removed);
      // A book's id comes from where it is, so its place waits for the scan.
      await _progress.restoreFromBackup(MediaKind.book, decoded);
      await _db.addMissingBookmarks(bookmarks);
      ref.invalidate(_storedBookmarksProvider);
      final gone = {for (final book in removed) book.id};
      state = state.copyWith(
        folders: folders,
        books: [
          for (final book in state.books)
            if (!gone.contains(book.id)) book,
        ],
        failures: const {},
      );
    });
    unawaited(rescan());
  }

  /// Marks [position] in part [partIndex] of [bookId]. The bookmark follows
  /// that file by its key, so it stays on it when files are added before it.
  Future<AudiobookBookmark> addBookmark(
    String bookId, {
    required int partIndex,
    required Duration position,
    String note = '',
  }) async {
    await _ensureLoaded();
    final now = DateTime.now();
    final bookmark = AudiobookBookmark(
      id: 'bookmark:${now.microsecondsSinceEpoch}:${_bookmarkCounter++}',
      bookId: bookId,
      partIndex: partIndex,
      partKey: state.bookById(bookId)?.partAt(partIndex)?.key ?? '',
      position: position,
      note: note.trim(),
      createdAt: now,
    );
    await _mutate(() => _db.upsertBookmark(bookmark));
    ref.invalidate(_storedBookmarksProvider(bookId));
    return bookmark;
  }

  Future<void> editBookmarkNote(AudiobookBookmark bookmark, String note) async {
    await _mutate(
      () => _db.upsertBookmark(bookmark.copyWith(note: note.trim())),
    );
    ref.invalidate(_storedBookmarksProvider(bookmark.bookId));
  }

  Future<void> deleteBookmark(AudiobookBookmark bookmark) async {
    await _mutate(() => _db.removeBookmark(bookmark.id));
    ref.invalidate(_storedBookmarksProvider(bookmark.bookId));
  }
}

final audiobooksProvider =
    NotifierProvider<AudiobooksNotifier, AudiobooksState>(
      AudiobooksNotifier.new,
    );

/// One book by id, or null once it is gone.
final audiobookProvider = Provider.family<Audiobook?, String>(
  (ref, id) => ref.watch(audiobooksProvider.select((s) => s.bookById(id))),
);

/// Recomputes [ref]'s provider whenever the player stores book progress
/// (optionally narrowed to one [collectionId]).
void _followProgress(
  Ref ref,
  MediaProgressStore store, {
  String? collectionId,
}) {
  void changed() {
    final change = store.lastChange;
    if (change != null) {
      if (change.speedChanged) return;
      if (change.kind != null && change.kind != MediaKind.book) return;
      if (collectionId != null &&
          change.collectionId != null &&
          change.collectionId != collectionId) {
        return;
      }
    }
    ref.invalidateSelf();
  }

  store.revision.addListener(changed);
  ref.onDispose(() => store.revision.removeListener(changed));
}

/// The progress of each file of [bookId], shared by the chapter list and
/// the book's tile while both are mounted.
final audiobookStoredProgressProvider = FutureProvider.autoDispose
    .family<Map<String, MediaProgress>, String>((ref, bookId) {
      final store = ref.watch(audiobookProgressStoreProvider);
      _followProgress(ref, store, collectionId: bookId);
      return store.forCollection(bookId);
    });

/// How far the listener is through book [bookId].
final audiobookProgressProvider = FutureProvider.autoDispose
    .family<AudiobookProgress, String>((ref, bookId) async {
      final book = ref.watch(audiobookProvider(bookId));
      if (book == null) return AudiobookProgress.none(bookId);
      final stored = await ref.watch(
        audiobookStoredProgressProvider(bookId).future,
      );
      return AudiobookProgress.of(book, stored);
    });

/// Books started and not finished, the one played last first.
final audiobooksInProgressProvider =
    FutureProvider.autoDispose<
      List<({Audiobook book, AudiobookProgress progress})>
    >((ref) async {
      // A page that comes back shows them at once instead of a moment late.
      ref.keepAlive();
      final store = ref.watch(audiobookProgressStoreProvider);
      _followProgress(ref, store);
      final books = ref.watch(audiobooksProvider.select((s) => s.books));
      if (books.isEmpty) return const [];
      final byCollection = await store.forCollections([
        for (final book in books) book.id,
      ]);
      final started = <({Audiobook book, AudiobookProgress progress})>[];
      for (final book in books) {
        final stored = byCollection[book.id];
        if (stored == null || stored.isEmpty) continue;
        final progress = AudiobookProgress.of(book, stored);
        if (progress.inProgress) {
          started.add((book: book, progress: progress));
        }
      }
      started.sort(
        (a, b) => (b.progress.updatedAt ?? DateTime(0)).compareTo(
          a.progress.updatedAt ?? DateTime(0),
        ),
      );
      return started;
    });

/// Orders of the book list.
enum AudiobookSort {
  /// Added last first.
  recent,
  title,

  /// By author, then title; books without an author last.
  author,
}

final audiobooksSortedProvider =
    Provider.family<List<Audiobook>, AudiobookSort>((ref, sort) {
      final books = List.of(
        ref.watch(audiobooksProvider.select((s) => s.books)),
      );
      switch (sort) {
        case AudiobookSort.recent:
          books.sort((a, b) {
            final order = b.addedAt.compareTo(a.addedAt);
            return order != 0 ? order : _byTitle(a, b);
          });
        case AudiobookSort.title:
          books.sort(_byTitle);
        case AudiobookSort.author:
          books.sort((a, b) {
            if (a.author.isEmpty != b.author.isEmpty) {
              return a.author.isEmpty ? 1 : -1;
            }
            final order = AudiobookNames.natural(a.author, b.author);
            return order != 0 ? order : _byTitle(a, b);
          });
      }
      return List.unmodifiable(books);
    });

/// Books grouped by author in author order; books without an author come
/// last under an empty name.
final audiobooksByAuthorProvider =
    Provider<List<({String author, List<Audiobook> books})>>((ref) {
      final sorted = ref.watch(audiobooksSortedProvider(AudiobookSort.author));
      final groups = <({String author, List<Audiobook> books})>[];
      for (final book in sorted) {
        final last = groups.lastOrNull;
        if (last != null &&
            last.author.toLowerCase() == book.author.toLowerCase()) {
          last.books.add(book);
        } else {
          groups.add((author: book.author, books: [book]));
        }
      }
      return groups;
    });

/// The stored bookmarks; apart from the book so the notifier can refresh
/// them without depending on itself.
final _storedBookmarksProvider = FutureProvider.autoDispose
    .family<List<AudiobookBookmark>, String>(
      (ref, bookId) => ref.watch(audiobookDatabaseProvider).bookmarks(bookId),
    );

/// The bookmarks of book [bookId] in listening order. Each one's
/// [AudiobookBookmark.partIndex] is where its file sits now;
/// bookmarks whose file left the book are not listed.
final audiobookBookmarksProvider = FutureProvider.autoDispose
    .family<List<AudiobookBookmark>, String>((ref, bookId) async {
      final book = ref.watch(audiobookProvider(bookId));
      final stored = await ref.watch(_storedBookmarksProvider(bookId).future);
      if (book == null) return stored;
      final resolved = [
        for (final bookmark in stored) ?bookmark.resolvedIn(book),
      ];
      resolved.sort((a, b) {
        final byPart = a.partIndex.compareTo(b.partIndex);
        return byPart != 0 ? byPart : a.position.compareTo(b.position);
      });
      return resolved;
    });

/// Playing and marking books.
class AudiobookActions {
  AudiobookActions({
    required MediaProgressStore progress,
    required AudiobookPlayer player,
    required Future<void> Function(Set<String> ids, {required bool finished})
    moveLoaded,
  }) : _progress = progress,
       _player = player,
       _moveLoaded = moveLoaded;

  final MediaProgressStore _progress;
  final AudiobookPlayer _player;

  /// Takes a loaded part along with a mark; see
  /// [MusicPlayerController.followMark].
  final Future<void> Function(Set<String> ids, {required bool finished})
  _moveLoaded;

  /// Plays [book] from [partIndex], else from where listening stopped,
  /// else from the start. [position] is an explicit start (a chapter or
  /// bookmark); without it the player resumes the part from the store.
  Future<void> play(
    Audiobook book, {
    int? partIndex,
    Duration? position,
  }) async {
    final items = bookPlayables(book);
    if (items.isEmpty) return;
    var index = partIndex;
    if (index == null) {
      final progress = AudiobookProgress.of(
        book,
        await _progress.forCollection(book.id),
      );
      index = progress.started && !progress.finished ? progress.currentPart : 0;
    }
    await _player(
      items,
      index: index.clamp(0, items.length - 1),
      position: position,
    );
  }

  /// Marks every part of [book] heard, or not heard (which forgets the
  /// positions too).
  Future<void> markFinished(Audiobook book, bool finished) async {
    final items = [
      for (final part in book.parts)
        (mediaId: book.partMediaId(part.index), duration: part.duration),
    ];
    await _moveLoaded({
      for (final item in items) item.mediaId,
    }, finished: finished);
    await _progress.setFinishedBatch(
      items: items,
      kind: MediaKind.book,
      collectionId: book.id,
      finished: finished,
    );
  }

  /// Forgets how far [book] got and, with [play], plays it from the start.
  Future<void> restart(Audiobook book, {bool play = true}) async {
    await markFinished(book, false);
    if (play) await this.play(book, partIndex: 0, position: Duration.zero);
  }
}

final audiobookActionsProvider = Provider<AudiobookActions>(
  (ref) => AudiobookActions(
    progress: ref.watch(audiobookProgressStoreProvider),
    player: ref.watch(audiobookPlayerProvider),
    moveLoaded: (ids, {required finished}) => ref
        .read(musicPlayerControllerProvider)
        .followMark(ids, finished: finished, pause: finished),
  ),
);

/// Plays [book] for a screen; see [AudiobookActions.play].
Future<void> playBook(
  WidgetRef ref,
  Audiobook book, {
  int? partIndex,
  Duration? position,
}) => ref
    .read(audiobookActionsProvider)
    .play(book, partIndex: partIndex, position: position);
