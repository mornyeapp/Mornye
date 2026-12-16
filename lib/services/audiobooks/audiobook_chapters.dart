import 'package:mornye/services/audiobooks/audiobook_database.dart';
import 'package:mornye/services/audiobooks/audiobook_models.dart';
import 'package:mornye/services/audiobooks/audiobook_probe.dart';
import 'package:mornye/services/media_chapters.dart';
import 'package:mornye/services/media_kind.dart';
import 'package:mornye/services/playable_media.dart';

/// The chapters inside audiobook files, read with the probe once per file
/// version and kept in the audiobook database. Most multi-file books have
/// none: that is an empty list, not an error.
class AudiobookChapterReader {
  AudiobookChapterReader({AudiobookDatabase? database, AudiobookProbe? probe})
    : _database = database ?? AudiobookDatabase.instance,
      _probe = probe ?? probeAudiobookFile;

  final AudiobookDatabase _database;
  final AudiobookProbe _probe;

  /// The chapters of part [partIndex] of [book].
  Future<List<MediaChapter>> ofPart(Audiobook book, int partIndex) async {
    final part = book.partAt(partIndex);
    if (part == null) return const [];
    return _read(part.source, part.signature);
  }

  /// The chapters of the book queue item [media], found by its id
  /// (`<book id>:<part key>`). A part the store does not know is probed
  /// each time and not cached.
  Future<List<MediaChapter>> ofMedia(PlayableMedia media) async {
    if (media.kind != MediaKind.book) return const [];
    final ids = parseAudiobookPartMediaId(media.id);
    final book = ids == null ? null : await _database.book(ids.bookId);
    final part = book?.partForMediaId(media.id);
    if (part == null || part.source != media.source) {
      return (await _probe(media.source))?.chapters ?? const [];
    }
    return _read(part.source, part.signature);
  }

  Future<List<MediaChapter>> _read(String source, String signature) async {
    final cached = await _database.chapters(source, signature);
    if (cached != null) return cached;
    final info = await _probe(source);
    // A failed probe is not cached, so the next play tries again.
    if (info == null) return const [];
    await _database.saveChapters(source, signature, info.chapters);
    return info.chapters;
  }
}

AudiobookChapterReader? _installed;

/// Makes [MediaChapters.instance] read book chapters through [reader].
/// Safe to call more than once; the first reader stays unless [reader] is
/// given.
void installAudiobookChapters({AudiobookChapterReader? reader}) {
  if (_installed != null && reader == null) return;
  final installed = _installed = reader ?? AudiobookChapterReader();
  MediaChapters.instance.register(MediaKind.book, installed.ofMedia);
}
