import 'package:flutter/foundation.dart';
import 'package:mornye/services/audiobooks/audiobook_models.dart';
import 'package:mornye/widgets/audiobooks/audiobook_view_data.dart';

/// A book as one stretch of time, across its files and their chapters.
@immutable
class BookTimeline {
  const BookTimeline._(this.rows, this._starts, this._parts, this.total);

  /// Null while the length of a file is not known, as no place in the book
  /// has a time then.
  static BookTimeline? of(Audiobook book, List<AudiobookOutlineRow> rows) {
    if (rows.isEmpty || !book.durationComplete) return null;
    final parts = <Duration>[];
    var total = Duration.zero;
    for (final part in book.parts) {
      parts.add(total);
      total += part.duration!;
    }
    if (total <= Duration.zero) return null;
    final starts = <Duration>[];
    for (final (index, row) in rows.indexed) {
      if (row.partIndex >= parts.length) return null;
      final first = index == 0 || rows[index - 1].partIndex != row.partIndex;
      final start = parts[row.partIndex] + (first ? Duration.zero : row.start);
      starts.add(start > total ? total : start);
    }
    return BookTimeline._(rows, starts, parts, total);
  }

  final List<AudiobookOutlineRow> rows;
  final List<Duration> _starts;
  final List<Duration> _parts;
  final Duration total;

  Duration startOf(int row) => _starts[row];

  Duration endOf(int row) =>
      row + 1 < _starts.length ? _starts[row + 1] : total;

  Duration lengthOf(int row) => endOf(row) - startOf(row);

  /// The place in the book of [position] in file [part].
  Duration placeOf(int part, Duration position) {
    if (part < 0 || part >= _parts.length) return Duration.zero;
    final end = part + 1 < _parts.length ? _parts[part + 1] : total;
    final at = _parts[part] + position;
    return at > end ? end : at;
  }

  /// The row at [place], the last one that has started by then.
  int rowAt(Duration place) => _lastBy(_starts, place);

  /// The file at [place] and the position in it.
  ({int part, Duration position}) fileAt(Duration place) {
    final at = place < Duration.zero
        ? Duration.zero
        : place > total
        ? total
        : place;
    final part = _lastBy(_parts, at);
    return (part: part, position: at - _parts[part]);
  }

  /// The place as a share of the book.
  double shareOf(Duration place) =>
      (place.inMilliseconds / total.inMilliseconds).clamp(0.0, 1.0);

  Duration placeAt(double share) => Duration(
    milliseconds: (total.inMilliseconds * share.clamp(0.0, 1.0)).round(),
  );

  static int _lastBy(List<Duration> starts, Duration place) {
    var low = 0;
    var high = starts.length;
    while (low < high) {
      final middle = low + (high - low) ~/ 2;
      starts[middle] <= place ? low = middle + 1 : high = middle;
    }
    return low == 0 ? 0 : low - 1;
  }
}
