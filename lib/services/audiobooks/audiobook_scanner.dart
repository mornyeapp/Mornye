import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';
import 'package:mornye/services/audiobooks/audiobook_listing.dart';
import 'package:mornye/services/audiobooks/audiobook_models.dart';
import 'package:mornye/services/audiobooks/audiobook_names.dart';
import 'package:mornye/services/audiobooks/audiobook_probe.dart';
import 'package:mornye/services/media_chapters.dart';
import 'package:mornye/services/platform_bridge.dart';

/// How far a scan of one folder got.
@immutable
class AudiobookScanProgress {
  const AudiobookScanProgress({
    this.folderId,
    this.found = 0,
    this.read = 0,
    this.total = 0,
    this.running = false,
  });

  static const idle = AudiobookScanProgress();

  final String? folderId;

  /// Books found by the walk.
  final int found;

  /// Files read in the length pass, of [total].
  final int read;
  final int total;
  final bool running;

  @override
  bool operator ==(Object other) =>
      other is AudiobookScanProgress &&
      other.folderId == folderId &&
      other.found == found &&
      other.read == read &&
      other.total == total &&
      other.running == running;

  @override
  int get hashCode => Object.hash(folderId, found, read, total, running);
}

/// The books a scan found in a folder, and the ones it no longer holds.
@immutable
class AudiobookScanResult {
  const AudiobookScanResult({required this.books, required this.removed});

  final List<Audiobook> books;
  final List<Audiobook> removed;
}

/// A scan stopped on request; the books from before it stay.
class AudiobookScanCancelled implements Exception {
  const AudiobookScanCancelled();

  @override
  String toString() => 'Audiobook scan cancelled';
}

/// An opened folder: where to list it, and how to let it go.
typedef AudiobookFolderOpening = ({
  String location,
  Future<void> Function() close,
});

typedef AudiobookFolderOpener =
    Future<AudiobookFolderOpening> Function(AudiobookFolder folder);

/// Receives the chapters a probe read for a file at its signature.
typedef AudiobookChapterSink =
    Future<void> Function(
      String source,
      String signature,
      List<MediaChapter> chapters,
    );

/// Finds the books in an audiobook folder. A folder that directly holds
/// audio files is one book; disc folders inside it join it; a lone file in
/// the audiobook folder is a book by itself. The walk publishes the books
/// first, then a bounded pass reads tags and lengths, skipping files that
/// did not change since the last scan.
class AudiobookScanner {
  AudiobookScanner({
    AudiobookListing Function(AudiobookFolder folder)? listingFor,
    AudiobookFolderOpener? open,
    AudiobookProbe? probe,
    AudiobookCoverExtractor? extractCover,
    Future<Directory> Function()? coverDirectory,
    this.onChapters,
    DateTime Function()? now,
    this.concurrency = 3,
    this.maxDepth = 8,
    this.maxFolders = 5000,
  }) : _listingFor = listingFor ?? defaultListingFor,
       _open = open ?? defaultOpen,
       _probe = probe ?? probeAudiobookFile,
       _extractCover = extractCover ?? extractAudiobookCover,
       _coverDirectory = coverDirectory ?? defaultCoverDirectory,
       _now = now ?? DateTime.now;

  final AudiobookListing Function(AudiobookFolder folder) _listingFor;
  final AudiobookFolderOpener _open;
  final AudiobookProbe _probe;
  final AudiobookCoverExtractor _extractCover;
  final Future<Directory> Function() _coverDirectory;
  final AudiobookChapterSink? onChapters;
  final DateTime Function() _now;

  /// Files read at the same time in the length pass.
  final int concurrency;
  final int maxDepth;
  final int maxFolders;

  final _progress = ValueNotifier(AudiobookScanProgress.idle);

  ValueListenable<AudiobookScanProgress> get progress => _progress;

  static AudiobookListing defaultListingFor(AudiobookFolder folder) =>
      switch (folder.kind) {
        AudiobookFolderKind.localPath => const LocalAudiobookListing(),
        AudiobookFolderKind.documentTree =>
          const DocumentTreeAudiobookListing(),
        AudiobookFolderKind.network => NetworkAudiobookListing(),
      };

  /// Opens an iOS folder through its bookmark; others open as they are.
  static Future<AudiobookFolderOpening> defaultOpen(
    AudiobookFolder folder,
  ) async {
    final bookmark = folder.bookmark;
    if (Platform.isIOS && bookmark != null && bookmark.isNotEmpty) {
      final access = await PlatformBridge.startAccessingIosBookmark(bookmark);
      if (access == null) {
        throw AudiobookFolderUnavailable(folder.location, 'Bookmark refused');
      }
      return (
        location: access.path,
        close: () => PlatformBridge.stopAccessingIosBookmark(access),
      );
    }
    return (location: folder.location, close: () async {});
  }

  /// `<application support>/audiobooks/covers`.
  static Future<Directory> defaultCoverDirectory() async {
    final support = await getApplicationSupportDirectory();
    final directory = Directory(
      '${support.path}${Platform.pathSeparator}audiobooks'
      '${Platform.pathSeparator}covers',
    );
    await directory.create(recursive: true);
    return directory;
  }

  /// Scans [folder]. [previous] are its books from the last scan, so ids,
  /// added dates and read lengths carry over. [onBooks] sees the list as
  /// it fills in. Throws [AudiobookFolderUnavailable] when the folder
  /// cannot be read and [AudiobookScanCancelled] when [isCancelled] turns
  /// true; the books from before stay in both cases.
  Future<AudiobookScanResult> scan(
    AudiobookFolder folder, {
    List<Audiobook> previous = const [],
    void Function(List<Audiobook> books)? onBooks,
    bool Function()? isCancelled,
  }) async {
    void checkCancelled() {
      if (isCancelled?.call() ?? false) throw const AudiobookScanCancelled();
    }

    _progress.value = AudiobookScanProgress(folderId: folder.id, running: true);
    try {
      final opened = await _open(folder);
      try {
        final listing = _listingFor(folder);
        final root = await _walk(listing, opened.location, checkCancelled);
        if (root.files.isEmpty && root.dirs.isEmpty && previous.isNotEmpty) {
          // A provider can answer an empty root for a moment; never drop
          // every book on that.
          throw AudiobookFolderUnavailable(folder.location, 'Empty listing');
        }
        final candidates = _candidates(root, folder.location);
        final books = _merge(folder, candidates, previous);
        final keep = {for (final book in books) book.id};
        final removed = [
          for (final book in previous)
            if (!keep.contains(book.id)) book,
        ];
        _progress.value = AudiobookScanProgress(
          folderId: folder.id,
          found: books.length,
          running: true,
        );
        onBooks?.call(List.unmodifiable(books));
        await _read(
          folder,
          listing,
          candidates,
          books,
          previous,
          onBooks,
          checkCancelled,
        );
        return AudiobookScanResult(
          books: List.unmodifiable(books),
          removed: removed,
        );
      } finally {
        await opened.close();
      }
    } finally {
      _progress.value = AudiobookScanProgress.idle;
    }
  }

  Future<_Dir> _walk(
    AudiobookListing listing,
    String location,
    void Function() checkCancelled,
  ) async {
    var listed = 0;
    Future<_Dir> visit(
      String location,
      String name,
      String relative,
      int depth,
    ) async {
      checkCancelled();
      if (++listed > maxFolders) {
        throw AudiobookFolderUnavailable(location, 'Too many folders');
      }
      final entries = await listing.list(location);
      final files = <AudiobookEntry>[];
      final dirs = <_Dir>[];
      final sub = <AudiobookEntry>[];
      for (final entry in entries) {
        if (AudiobookNames.isHidden(entry.name)) continue;
        if (entry.isDirectory) {
          sub.add(entry);
        } else {
          files.add(entry);
        }
      }
      if (depth < maxDepth) {
        sub.sort((a, b) => AudiobookNames.natural(a.name, b.name));
        for (final entry in sub) {
          dirs.add(
            await visit(
              entry.location,
              entry.name,
              relative.isEmpty ? entry.name : '$relative/${entry.name}',
              depth + 1,
            ),
          );
        }
      }
      return _Dir(
        location: location,
        name: name,
        relative: relative,
        depth: depth,
        files: files,
        dirs: dirs,
      );
    }

    return visit(location, '', '', 0);
  }

  /// The audio files of [dir] in play order.
  static List<AudiobookEntry> _audioOf(_Dir dir) {
    bool sized(AudiobookEntry entry) =>
        entry.size == null || entry.size! >= AudiobookNames.minimumAudioBytes;
    final audio = [
      for (final entry in dir.files)
        if (AudiobookNames.audioExtensions.contains(
              AudiobookNames.extension(entry.name),
            ) &&
            sized(entry))
          entry,
    ];
    if (audio.isEmpty) {
      audio.addAll([
        for (final entry in dir.files)
          if (AudiobookNames.extension(entry.name) == 'mp4' && sized(entry))
            entry,
      ]);
    }
    if (audio.isNotEmpty && audio.every((entry) => entry.order != null)) {
      audio.sort((a, b) {
        final byOrder = a.order!.compareTo(b.order!);
        return byOrder != 0 ? byOrder : AudiobookNames.compare(a.name, b.name);
      });
    } else {
      audio.sort((a, b) => AudiobookNames.compare(a.name, b.name));
    }
    return audio;
  }

  static List<AudiobookEntry> _imagesOf(_Dir dir) => [
    for (final entry in dir.files)
      if (AudiobookNames.isCoverImage(entry.name)) entry,
  ];

  List<_Candidate> _candidates(_Dir root, String folderLocation) {
    String rootSource(String relative) {
      final base = folderLocation.endsWith('/')
          ? folderLocation.substring(0, folderLocation.length - 1)
          : folderLocation;
      return '$base/$relative';
    }

    final found = <_Candidate>[];
    for (final file in _audioOf(root)) {
      found.add(
        _Candidate(
          rootSource: rootSource(file.name),
          name: AudiobookNames.withoutExtension(file.name),
          parentName: null,
          lone: true,
          parts: [file],
          images: const [],
        ),
      );
    }

    void collect(_Dir dir, String? parentName) {
      final audio = _audioOf(dir);
      final discs = [
        for (final sub in dir.dirs)
          if (AudiobookNames.isDiscFolder(sub.name) && _audioOf(sub).isNotEmpty)
            sub,
      ];
      if (audio.isEmpty && discs.isEmpty) {
        for (final sub in dir.dirs) {
          collect(sub, dir.name);
        }
        return;
      }
      found.add(
        _Candidate(
          rootSource: rootSource(dir.relative),
          name: dir.name,
          parentName: dir.depth >= 2 ? parentName : null,
          lone: false,
          parts: [...audio, for (final disc in discs) ..._audioOf(disc)],
          images: [
            ..._imagesOf(dir),
            for (final disc in discs) ..._imagesOf(disc),
          ],
        ),
      );
      for (final sub in dir.dirs) {
        if (!discs.contains(sub)) collect(sub, dir.name);
      }
    }

    for (final dir in root.dirs) {
      collect(dir, null);
    }
    return found;
  }

  static String _signature(AudiobookEntry entry) =>
      '${entry.size ?? -1}:${entry.modified?.millisecondsSinceEpoch ?? -1}';

  List<Audiobook> _merge(
    AudiobookFolder folder,
    List<_Candidate> candidates,
    List<Audiobook> previous,
  ) {
    final before = {for (final book in previous) book.id: book};
    final now = _now();
    return [
      for (final candidate in candidates)
        _mergeOne(
          folder,
          candidate,
          before[audiobookIdFor(candidate.rootSource)],
          now,
        ),
    ];
  }

  Audiobook _mergeOne(
    AudiobookFolder folder,
    _Candidate candidate,
    Audiobook? old,
    DateTime now,
  ) {
    final oldParts = <String, AudiobookPart>{
      for (final part in old?.parts ?? const <AudiobookPart>[])
        part.source: part,
    };
    final parts = <AudiobookPart>[];
    for (var i = 0; i < candidate.parts.length; i++) {
      final entry = candidate.parts[i];
      final known = oldParts[entry.location];
      if (known != null &&
          known.probed &&
          known.signature == _signature(entry)) {
        parts.add(known.copyWith(index: i));
      } else {
        parts.add(
          AudiobookPart(
            index: i,
            source: entry.location,
            title: entry.title?.trim().isNotEmpty == true
                ? entry.title!.trim()
                : AudiobookNames.partTitle(entry.name),
            fileName: entry.name,
            duration: entry.duration,
            sizeBytes: entry.size,
            modified: entry.modified,
          ),
        );
      }
    }
    final id = audiobookIdFor(candidate.rootSource);
    final fallbackTitle = candidate.lone
        ? AudiobookNames.partTitle(candidate.parts.first.name)
        : AudiobookNames.bookTitle(candidate.name);
    final fallbackAuthor = candidate.parentName == null
        ? ''
        : AudiobookNames.tidy(candidate.parentName!);
    if (old != null && !_needsTags(old, parts)) {
      return old.copyWith(parts: parts, rootSource: candidate.rootSource);
    }
    return Audiobook(
      id: id,
      folderId: folder.id,
      rootSource: candidate.rootSource,
      title: fallbackTitle,
      author: fallbackAuthor,
      coverPath: old?.coverPath,
      parts: List.unmodifiable(parts),
      addedAt: old?.addedAt ?? now,
    );
  }

  /// Whether the first file is new or changed, or its tags were never read.
  static bool _needsTags(Audiobook old, List<AudiobookPart> parts) {
    if (!old.tagged || old.parts.isEmpty || parts.isEmpty) return true;
    final before = old.parts.first;
    final first = parts.first;
    return before.source != first.source || !first.probed;
  }

  Future<void> _read(
    AudiobookFolder folder,
    AudiobookListing listing,
    List<_Candidate> candidates,
    List<Audiobook> books,
    List<Audiobook> previous,
    void Function(List<Audiobook> books)? onBooks,
    void Function() checkCancelled,
  ) async {
    final tasks = <({int book, int part})>[];
    final tagging = <int>{};
    for (var b = 0; b < books.length; b++) {
      if (!books[b].tagged && books[b].parts.isNotEmpty) {
        tagging.add(b);
        tasks.add((book: b, part: 0));
      }
    }
    for (var b = 0; b < books.length; b++) {
      for (final part in books[b].parts) {
        if (part.probed) continue;
        if (part.index == 0 && tagging.contains(b)) continue;
        tasks.add((book: b, part: part.index));
      }
    }
    var done = 0;
    var sincePublish = 0;
    void report() {
      _progress.value = AudiobookScanProgress(
        folderId: folder.id,
        found: books.length,
        read: done,
        total: tasks.length,
        running: true,
      );
    }

    report();
    var next = 0;
    Future<void> worker() async {
      while (next < tasks.length) {
        checkCancelled();
        final task = tasks[next++];
        final source = books[task.book].parts[task.part].source;
        final info = await _probe(source);
        checkCancelled();
        _applyPart(books, task.book, task.part, source, info);
        if (info != null) {
          final part = books[task.book].parts[task.part];
          await onChapters?.call(source, part.signature, info.chapters);
        }
        if (task.part == 0 && tagging.contains(task.book)) {
          _applyTags(books, task.book, candidates[task.book], info);
          final cover = await _cover(
            listing,
            books[task.book],
            candidates[task.book],
            info,
          );
          if (cover != null) {
            books[task.book] = books[task.book].copyWith(
              coverPath: () => cover,
            );
          }
          sincePublish = 8;
        }
        done++;
        sincePublish++;
        report();
        if (sincePublish >= 8) {
          sincePublish = 0;
          onBooks?.call(List.unmodifiable(books));
        }
      }
    }

    await Future.wait([
      for (var i = 0; i < concurrency.clamp(1, 8); i++) worker(),
    ]);
    // A picture put beside a known book that has no cover yet.
    for (var b = 0; b < books.length; b++) {
      if (tagging.contains(b) ||
          books[b].coverPath != null ||
          candidates[b].images.isEmpty) {
        continue;
      }
      checkCancelled();
      final cover = await _cover(
        listing,
        books[b],
        candidates[b],
        const AudiobookFileInfo(),
      );
      books[b] = books[b].copyWith(coverPath: () => cover);
    }
    onBooks?.call(List.unmodifiable(books));
  }

  static void _applyPart(
    List<Audiobook> books,
    int bookIndex,
    int partIndex,
    String source,
    AudiobookFileInfo? info,
  ) {
    final book = books[bookIndex];
    final part = book.parts[partIndex];
    if (part.source != source || info == null) return;
    final title = info.tag('title');
    final parts = List<AudiobookPart>.of(book.parts);
    parts[partIndex] = AudiobookPart(
      index: part.index,
      source: part.source,
      key: part.key,
      title: title ?? part.title,
      fileName: part.fileName,
      duration: info.duration ?? part.duration,
      sizeBytes: part.sizeBytes,
      modified: part.modified,
      probed: true,
    );
    books[bookIndex] = book.copyWith(parts: List.unmodifiable(parts));
  }

  static void _applyTags(
    List<Audiobook> books,
    int bookIndex,
    _Candidate candidate,
    AudiobookFileInfo? info,
  ) {
    if (info == null) return;
    final book = books[bookIndex];
    final title =
        info.tag('album') ??
        (candidate.lone ? info.tag('title') : null) ??
        book.title;
    final author =
        info.tag('album_artist') ?? info.tag('artist') ?? book.author;
    final narrator = info.tag('narrator') ?? info.tag('composer');
    books[bookIndex] = book.copyWith(
      title: title,
      author: author,
      narrator: () =>
          narrator != null && narrator.toLowerCase() != author.toLowerCase()
          ? narrator
          : null,
      year: () => AudiobookNames.year(info.tag('date') ?? info.tag('year')),
      description: () =>
          info.tag('description') ??
          info.tag('synopsis') ??
          info.tag('comment'),
      tagged: true,
    );
  }

  /// A folder image, then a cover the server names, then the first file's
  /// embedded art, saved as `<book hash>.jpg`.
  Future<String?> _cover(
    AudiobookListing listing,
    Audiobook book,
    _Candidate candidate,
    AudiobookFileInfo? info,
  ) async {
    final Directory directory;
    try {
      directory = await _coverDirectory();
    } on Object {
      return null;
    }
    final target = File(
      '${directory.path}${Platform.pathSeparator}${book.hash}.jpg',
    );
    final staged = File('${target.path}.part');
    Future<bool> keep(Future<bool> Function() write) async {
      try {
        if (await staged.exists()) await staged.delete();
        if (!await write() || !await staged.exists()) return false;
        if (await staged.length() == 0) return false;
        await staged.rename(target.path);
        return true;
      } on Object {
        return false;
      } finally {
        if (await staged.exists()) {
          await staged.delete().catchError((Object _) => staged);
        }
      }
    }

    final images = List.of(candidate.images)
      ..sort((a, b) => _imageRank(a.name).compareTo(_imageRank(b.name)));
    for (final image in images) {
      if (await keep(() => listing.copy(image.location, staged))) {
        return target.path;
      }
    }
    final serverCover = candidate.parts.first.coverSource;
    if (serverCover != null &&
        await keep(() => listing.copy(serverCover, staged))) {
      return target.path;
    }
    if (info == null || info.hasEmbeddedCover) {
      final first = book.parts.first.source;
      if (await keep(() => _extractCover(first, staged))) return target.path;
    }
    return book.coverPath;
  }

  static int _imageRank(String name) {
    final base = AudiobookNames.withoutExtension(name).toLowerCase();
    return switch (base) {
      'cover' => 0,
      'folder' => 1,
      _ => 2,
    };
  }
}

class _Dir {
  _Dir({
    required this.location,
    required this.name,
    required this.relative,
    required this.depth,
    required this.files,
    required this.dirs,
  });

  final String location;
  final String name;

  /// The path below the audiobook folder, with `/` between names.
  final String relative;
  final int depth;
  final List<AudiobookEntry> files;
  final List<_Dir> dirs;
}

class _Candidate {
  _Candidate({
    required this.rootSource,
    required this.name,
    required this.parentName,
    required this.lone,
    required this.parts,
    required this.images,
  });

  final String rootSource;
  final String name;
  final String? parentName;

  /// A single file sitting directly in the audiobook folder.
  final bool lone;
  final List<AudiobookEntry> parts;
  final List<AudiobookEntry> images;
}
