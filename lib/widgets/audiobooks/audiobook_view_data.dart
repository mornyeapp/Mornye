import 'dart:io';

import 'package:audio_service/audio_service.dart' show MediaItem;
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show ProviderListenable;
import 'package:mornye/providers/audiobook_provider.dart';
import 'package:mornye/services/audiobooks/audiobook_chapters.dart';
import 'package:mornye/services/media_chapters.dart';
import 'package:mornye/services/media_kind.dart';
import 'package:mornye/utils/page_choices.dart';
import 'package:mornye/widgets/spoken/spoken_now.dart';

/// The chapters inside file [partIndex] of [book]; empty when it has none.
typedef AudiobookPartChapters =
    Future<List<MediaChapter>> Function(Audiobook book, int partIndex);

/// Reads chapters from what the scan cached. Only a book of one file is
/// probed when nothing is cached: there the chapters are the whole outline.
final audiobookPartChaptersProvider = Provider<AudiobookPartChapters>((ref) {
  final database = ref.watch(audiobookDatabaseProvider);
  final reader = AudiobookChapterReader(database: database);
  return (book, partIndex) async {
    final part = book.partAt(partIndex);
    if (part == null) return const [];
    final cached = await database.chapters(part.source, part.signature);
    if (cached != null) return cached;
    return book.parts.length == 1
        ? reader.ofPart(book, partIndex)
        : const <MediaChapter>[];
  };
});

/// One row of a book's chapter list: a whole file, or a chapter inside one.
@immutable
class AudiobookOutlineRow {
  const AudiobookOutlineRow({
    required this.number,
    required this.partIndex,
    required this.title,
    this.chapterIndex,
    this.start = Duration.zero,
    this.length,
  });

  /// From 1, across the whole book.
  final int number;
  final int partIndex;

  /// The chapter's place inside its file; null for a row that is a file.
  final int? chapterIndex;

  /// Empty when the file names no title; the screen words "Chapter n".
  final String title;

  /// Where the row starts inside its file.
  final Duration start;
  final Duration? length;

  bool get isChapter => chapterIndex != null;
}

/// The row of [rows] at [position] in file [partIndex]: the last chapter
/// started by then, or the file's first row.
int? audiobookRowAt(
  List<AudiobookOutlineRow> rows,
  int partIndex,
  Duration position,
) {
  // The outline follows file order, then chapter start time within a file.
  // Find the first row after the playhead on each position update.
  var low = 0;
  var high = rows.length;
  while (low < high) {
    final middle = low + (high - low) ~/ 2;
    final row = rows[middle];
    if (row.partIndex < partIndex ||
        (row.partIndex == partIndex && row.start <= position)) {
      low = middle + 1;
    } else {
      high = middle;
    }
  }
  if (low > 0 && rows[low - 1].partIndex == partIndex) return low - 1;
  return low < rows.length && rows[low].partIndex == partIndex ? low : null;
}

/// The rows of [book]: each file, or the chapters of a file that has them.
List<AudiobookOutlineRow> audiobookOutline(
  Audiobook book,
  List<List<MediaChapter>> chapters,
) {
  final rows = <AudiobookOutlineRow>[];
  for (final part in book.parts) {
    final inner = part.index < chapters.length
        ? chapters[part.index]
        : const <MediaChapter>[];
    if (inner.isEmpty) {
      rows.add(
        AudiobookOutlineRow(
          number: rows.length + 1,
          partIndex: part.index,
          title: part.title,
          length: part.duration,
        ),
      );
      continue;
    }
    for (var i = 0; i < inner.length; i++) {
      final chapter = inner[i];
      final end = MediaChapters.endOf(inner, i) ?? part.duration;
      rows.add(
        AudiobookOutlineRow(
          number: rows.length + 1,
          partIndex: part.index,
          chapterIndex: i,
          title: chapter.title,
          start: chapter.start,
          length: end == null || end <= chapter.start
              ? null
              : end - chapter.start,
        ),
      );
    }
  }
  return rows;
}

/// The chapter list of book [bookId], following rescans of the book.
final audiobookOutlineProvider = FutureProvider.autoDispose
    .family<List<AudiobookOutlineRow>, String>((ref, bookId) async {
      final book = ref.watch(audiobookProvider(bookId));
      if (book == null) return const [];
      final read = ref.watch(audiobookPartChaptersProvider);
      final chapters = await Future.wait([
        for (final part in book.parts)
          read(
            book,
            part.index,
          ).catchError((Object _) => const <MediaChapter>[]),
      ]);
      return audiobookOutline(book, chapters);
    });

/// Whether the file at [source] is still there.
typedef AudiobookSourceCheck = Future<bool> Function(String source);

/// Checks plain paths only: a document or network file is found by the
/// next scan instead of a call per file here.
final audiobookSourceExistsProvider = Provider<AudiobookSourceCheck>(
  (ref) => (source) async {
    if (source.startsWith('content://') || source.startsWith('network://')) {
      return true;
    }
    try {
      return await File(source).exists();
    } on FileSystemException {
      return true;
    }
  },
);

/// The indexes of the files of book [bookId] that are gone.
final audiobookMissingPartsProvider = FutureProvider.autoDispose
    .family<Set<int>, String>((ref, bookId) async {
      final book = ref.watch(audiobookProvider(bookId));
      if (book == null) return const {};
      final exists = ref.watch(audiobookSourceExistsProvider);
      final found = await Future.wait([
        for (final part in book.parts) exists(part.source),
      ]);
      return {
        for (var i = 0; i < found.length; i++)
          if (!found[i]) book.parts[i].index,
      };
    });

/// What the page of book [bookId] reads, for a tile to start under a press.
List<ProviderListenable<Object?>> audiobookPageReads(String bookId) => [
  audiobookStoredProgressProvider(bookId),
  audiobookOutlineProvider(bookId),
  audiobookBookmarksProvider(bookId),
  audiobookMissingPartsProvider(bookId),
  spokenSpeedProvider(bookId),
];

/// The order of the book grid, kept on this device.
class AudiobookSortNotifier extends Notifier<AudiobookSort> {
  @override
  AudiobookSort build() =>
      AudiobookSort.values.asNameMap()[PageChoices.audiobookSort] ??
      AudiobookSort.recent;

  void select(AudiobookSort sort) {
    state = sort;
    PageChoices.audiobookSort = sort.name;
  }
}

final audiobookSortProvider =
    NotifierProvider<AudiobookSortNotifier, AudiobookSort>(
      AudiobookSortNotifier.new,
    );

/// The index of the file of [book] the player has as [item], or null when
/// the player has something else.
int? audiobookPlayingPart(MediaItem? item, Audiobook book) {
  if (item == null || mediaCollectionOf(item) != book.id) return null;
  return book.partForMediaId(item.id)?.index;
}

/// Books whose title or author holds [query], ignoring case.
List<Audiobook> filterAudiobooks(List<Audiobook> books, String query) {
  final needle = query.trim().toLowerCase();
  if (needle.isEmpty) return books;
  return [
    for (final book in books)
      if (book.title.toLowerCase().contains(needle) ||
          book.author.toLowerCase().contains(needle))
        book,
  ];
}
