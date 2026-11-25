import 'package:flutter/foundation.dart';
import 'package:mornye/services/audiobooks/audiobook_models.dart';
import 'package:mornye/services/media_progress.dart';

/// How far the listener is through a whole book, from the stored progress
/// of its parts.
@immutable
class AudiobookProgress {
  const AudiobookProgress({
    required this.bookId,
    required this.currentPart,
    required this.position,
    required this.listened,
    required this.total,
    required this.started,
    required this.finished,
    this.updatedAt,
  });

  /// Nothing heard yet.
  const AudiobookProgress.none(this.bookId)
    : currentPart = 0,
      position = Duration.zero,
      listened = Duration.zero,
      total = Duration.zero,
      started = false,
      finished = false,
      updatedAt = null;

  final String bookId;

  /// Where listening goes on: the part touched last, or the one after it
  /// when that part was heard to the end.
  final int currentPart;
  final Duration position;

  /// Finished parts count whole; the others count to their position.
  final Duration listened;

  /// The sum of the part lengths known.
  final Duration total;
  final bool started;

  /// Every part heard.
  final bool finished;

  /// When any part was last played or marked.
  final DateTime? updatedAt;

  Duration get remaining => total > listened ? total - listened : Duration.zero;

  /// From 0 to 1; a finished book counts as 1.
  double get fraction {
    if (finished) return 1;
    if (total <= Duration.zero) return 0;
    return (listened.inMilliseconds / total.inMilliseconds).clamp(0.0, 1.0);
  }

  bool get inProgress => started && !finished;

  /// Computes [book]'s progress from [stored], the store's items of the
  /// book by media id.
  static AudiobookProgress of(
    Audiobook book,
    Map<String, MediaProgress> stored,
  ) {
    if (book.parts.isEmpty) return AudiobookProgress.none(book.id);
    var listened = Duration.zero;
    var total = Duration.zero;
    var finishedAll = true;
    var started = false;
    MediaProgress? latest;
    var latestIndex = 0;
    for (final part in book.parts) {
      final progress = stored[book.partMediaId(part.index)];
      var length = part.duration ?? Duration.zero;
      if (length <= Duration.zero && progress != null) {
        length = progress.duration;
      }
      total += length;
      if (progress == null) {
        finishedAll = false;
        continue;
      }
      if (progress.started) started = true;
      if (progress.finished) {
        listened += length > Duration.zero ? length : progress.position;
      } else {
        finishedAll = false;
        listened += length > Duration.zero && progress.position > length
            ? length
            : progress.position;
      }
      if (latest == null || progress.updatedAt.isAfter(latest.updatedAt)) {
        latest = progress;
        latestIndex = part.index;
      }
    }
    var current = latestIndex;
    var position = latest?.position ?? Duration.zero;
    if (latest != null &&
        latest.finished &&
        latestIndex + 1 < book.parts.length) {
      current = latestIndex + 1;
      final following = stored[book.partMediaId(current)];
      position = following == null || following.finished
          ? Duration.zero
          : following.position;
    }
    return AudiobookProgress(
      bookId: book.id,
      currentPart: current,
      position: position,
      listened: listened,
      total: total,
      started: started,
      finished: finishedAll,
      updatedAt: latest?.updatedAt,
    );
  }
}
