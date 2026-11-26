part of 'library_search.dart';

class _TypoTerm {
  _TypoTerm(this.text) : letters = text.runes.toList();

  final String text;
  final List<int> letters;
  int get budget => budgetFor(letters.length);

  static int budgetFor(int length) => switch (length) {
    < 4 => 0,
    < 8 => 1,
    _ => 2,
  };

  // At least one of these strings survives the allowed edits.
  List<String> get fragments {
    if (budget == 0) return [text];
    if (budget == 1) {
      final middle = letters.length ~/ 2;
      // A swap across the cut is the only single edit that damages both
      // halves. Including it keeps the other filters selective on short words.
      return [
        String.fromCharCodes(letters, 0, middle),
        String.fromCharCodes(letters, middle),
        String.fromCharCodes([
          ...letters.take(middle - 1),
          letters[middle],
          letters[middle - 1],
          ...letters.skip(middle + 1),
        ]),
      ];
    }
    // Leave a letter between pieces so a swap cannot damage two at once.
    final pieces = budget + 1;
    final available = letters.length - budget;
    final result = <String>[];
    var start = 0;
    for (var i = 0; i < pieces; i++) {
      final length = available ~/ pieces + (i < available % pieces ? 1 : 0);
      result.add(String.fromCharCodes(letters, start, start + length));
      start += length + 1;
    }
    return result;
  }
}

class _LibraryTypoQuery {
  _LibraryTypoQuery(String text)
    : terms = [
        for (final match in LibrarySearchQuery._words.allMatches(text))
          _TypoTerm(match.group(0)!),
      ];

  final List<_TypoTerm> terms;

  String predicate(
    String column,
    List<Object?> args, {
    required String alias,
    required bool local,
    required String? fts,
  }) {
    final filters = <String>[];
    final indexed = <String>[];
    for (final term in terms) {
      final pieces = term.fragments.toSet();
      if (fts != null && pieces.every((piece) => piece.runes.length >= 3)) {
        indexed.add('(${pieces.map((piece) => '"$piece"').join(' OR ')})');
      } else {
        filters.add(
          '(${pieces.map((_) => 'instr($column, ?) > 0').join(' OR ')})',
        );
        args.addAll(pieces);
      }
    }
    if (indexed.isNotEmpty) {
      filters.add(
        _ftsPredicate(
          fts!,
          local ? '$alias.id' : '$alias.rowid',
          local ? 'library' : null,
        ),
      );
      args.add(indexed.join(' AND '));
    }
    return filters.join(' AND ');
  }

  int? _score(String value, String? album) {
    final text = value.toLowerCase();
    final literal = album == null ? text : '$text ${album.toLowerCase()}';
    List<List<int>>? words;
    var total = 0;
    for (final term in terms) {
      if (literal.contains(term.text)) continue;
      if (term.budget == 0 || total == 2) return null;
      words ??= [
        for (final word in LibrarySearchQuery._words.allMatches(text))
          word.group(0)!.runes.toList(),
      ];
      var edits = 1;
      while (!words.any(
        (word) => _withinEdits(term.letters, 0, word, 0, edits),
      )) {
        edits++;
        if (edits > term.budget || total + edits > 2) return null;
      }
      total += edits;
    }
    return total;
  }

  Future<List<LibrarySearchHit>> page(
    DatabaseExecutor db,
    String select,
    List<Object?> args,
    LibrarySearchKind kind, {
    required int limit,
    required int offset,
    bool Function()? isCancelled,
  }) async {
    if (limit == 0 || isCancelled?.call() == true) return [];
    final capacity = limit + offset;
    final nearer = <LibrarySearchHit>[];
    final farther = <LibrarySearchHit>[];
    final songFields = kind == LibrarySearchKind.songs
        ? ', album_artist, album'
        : '';
    // SQLite supplies the tie-break order. Keep only the requested prefix
    // for each score, even if a short query has many candidate songs.
    final cursor = await db.rawQueryCursor(
      '''SELECT id, title, artist, source, cover, sample_path, track_count $songFields
         FROM ($select) ORDER BY title_key, artist, source, id''',
      args,
      bufferSize: 128,
    );
    try {
      while (await cursor.moveNext()) {
        if (isCancelled?.call() == true) return [];
        final row = cursor.current;
        final text = kind == LibrarySearchKind.artists
            ? row['title'] as String
            : "${row['title'] ?? ''} ${row['artist'] ?? ''} ${row['album_artist'] ?? ''}";
        final edits = _score(text, row['album'] as String?);
        if (edits == null) continue;
        final bucket = edits <= 1 ? nearer : farther;
        if (bucket.length < capacity) {
          bucket.add(LibrarySearchHit.fromRow(kind, row));
        }
        if (nearer.length == capacity) break;
      }
    } finally {
      await cursor.close();
    }
    return nearer.followedBy(farther).skip(offset).take(limit).toList();
  }
}

// Only branch at a mismatch. At most two edits are allowed, so comparing
// long titles does not need a quadratic edit-distance matrix.
bool _withinEdits(List<int> a, int i, List<int> b, int j, int left) {
  if (((a.length - i) - (b.length - j)).abs() > left) return false;
  while (i < a.length && j < b.length && a[i] == b[j]) {
    i++;
    j++;
  }
  if (i == a.length || j == b.length) return true;
  if (left == 0) return false;
  // Two edits can also swap neighbours and insert a letter between them
  // (CA -> ABC), or remove that middle letter on the way back.
  if (left == 2) {
    if (i + 1 < a.length &&
        j + 2 < b.length &&
        a[i] == b[j + 2] &&
        a[i + 1] == b[j] &&
        _withinEdits(a, i + 2, b, j + 3, 0)) {
      return true;
    }
    if (i + 2 < a.length &&
        j + 1 < b.length &&
        a[i] == b[j + 1] &&
        a[i + 2] == b[j] &&
        _withinEdits(a, i + 3, b, j + 2, 0)) {
      return true;
    }
  }
  return _withinEdits(a, i + 1, b, j + 1, left - 1) ||
      _withinEdits(a, i + 1, b, j, left - 1) ||
      _withinEdits(a, i, b, j + 1, left - 1) ||
      (i + 1 < a.length &&
          j + 1 < b.length &&
          a[i] == b[j + 1] &&
          a[i + 1] == b[j] &&
          _withinEdits(a, i + 2, b, j + 2, left - 1));
}
