import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite/sqflite.dart';
import 'package:mornye/models/library_database_models.dart';
import 'package:mornye/services/library_queue_store.dart';

String _normalized(String sql) => sql.replaceAll(RegExp(r'\s+'), ' ').trim();

/// Records every query and returns no rows, so the generated SQL can be read
/// without a database.
class _RecordingDatabase implements Database {
  final queries = <String>[];

  @override
  Future<List<Map<String, Object?>>> rawQuery(
    String sql, [
    List<Object?>? arguments,
  ]) async {
    queries.add(_normalized(sql));
    return const [];
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

LibraryQueueStore _store(_RecordingDatabase db) =>
    LibraryQueueStore(db, historyFts: false, localFts: false);

Future<String> _songs(String sort, {QueueLibraryDbCursor? cursor}) async {
  final db = _RecordingDatabase();
  await _store(
    db,
  ).trackPage(QueueLibraryDbQuery(sortMode: sort, cursor: cursor));
  return db.queries.last;
}

Future<String> _albums(String sort) async {
  final db = _RecordingDatabase();
  await _store(db).albumPage(QueueLibraryDbQuery(sortMode: sort));
  return db.queries.last;
}

void main() {
  const songOrder =
      'ORDER BY sort_artist ASC, sort_album ASC, sort_disc ASC, '
      'sort_track_number ASC, sort_track ASC';

  test(
    'songs follow every picked sort in order, then settle by title',
    () async {
      final sql = await _songs('artist-asc,album-asc,track-number');
      // The page, then each source branch, which has no source term.
      expect(sql, contains('$songOrder, queue_source ASC, id ASC LIMIT ?'));
      expect(sql, contains('$songOrder, id ASC LIMIT ?'));
    },
  );

  test('Track Number adds its keys to both sources, and only then', () async {
    final sql = await _songs('album-asc,track-number');
    expect(
      sql,
      contains(
        'CASE WHEN h.disc_number > 0 THEN h.disc_number ELSE 1 END '
        'AS sort_disc, CASE WHEN h.track_number > 0 THEN h.track_number '
        'ELSE 1073741824 END AS sort_track_number',
      ),
    );
    expect(
      sql,
      contains(
        'CASE WHEN l.disc_number > 0 THEN l.disc_number ELSE 1 END '
        'AS sort_disc, CASE WHEN l.track_number > 0 THEN l.track_number '
        'ELSE 1073741824 END AS sort_track_number',
      ),
    );
    expect(await _songs('artist-asc,genre-asc'), isNot(contains('sort_disc')));
  });

  test('a single mode orders as it always did', () async {
    // An artist keeps each album together, in track order.
    expect(
      await _songs('artist-asc'),
      contains(
        'ORDER BY sort_artist ASC, sort_album ASC, sort_disc ASC, '
        'sort_track_number ASC, sort_track ASC, queue_source ASC, '
        'id ASC LIMIT ?',
      ),
    );
    expect(
      await _songs('a-z'),
      contains(
        'ORDER BY sort_track ASC, sort_artist ASC, queue_source ASC, '
        'id ASC LIMIT ?',
      ),
    );
  });

  test('each pick keeps its own direction', () async {
    expect(
      await _songs('z-a,genre-desc'),
      contains(
        'ORDER BY sort_track DESC, sort_genre DESC, queue_source ASC, '
        'id ASC LIMIT ?',
      ),
    );
    // Only the last sort settles its ties, so the title sort's artist
    // tie-breaker is not used when another sort follows it. The artist sort,
    // last, keeps each album together in track order.
    expect(
      await _songs('a-z,artist-desc'),
      contains(
        'ORDER BY sort_track ASC, sort_artist DESC, sort_album ASC, '
        'sort_disc ASC, sort_track_number ASC, queue_source ASC, '
        'id ASC LIMIT ?',
      ),
    );
  });

  test('a size pick anywhere fills the size columns and joins', () async {
    final sql = await _songs('size-desc,a-z');
    expect(
      sql,
      contains(
        'ORDER BY sort_size_unknown ASC, sort_size DESC, sort_track ASC, '
        'sort_artist ASC, queue_source ASC, id ASC LIMIT ?',
      ),
    );
    expect(sql, contains('LEFT JOIN history_db.track_file_sizes file_sizes'));
    expect(sql, contains('LEFT JOIN main.track_file_sizes file_sizes'));
    expect(await _songs('artist-asc,a-z'), isNot(contains('file_sizes')));
  });

  test('a year pick inside a combination builds the year key', () async {
    expect(
      await _songs('artist-asc,year-desc'),
      contains('END, 0) AS sort_release'),
    );
    expect(
      await _songs('artist-asc,year-asc'),
      contains('END, 10000) AS sort_release'),
    );
    final release = await _songs('artist-asc,release-newest');
    expect(
      release,
      contains(
        "COALESCE(NULLIF(TRIM(h.sort_release), ''), '') AS sort_release",
      ),
    );
    expect(
      await _songs('artist-asc,release-oldest'),
      contains(
        "COALESCE(NULLIF(TRIM(h.sort_release), ''), '9999-12-31') "
        'AS sort_release',
      ),
    );
  });

  test('albums order by the album name and ignore Track Number', () async {
    expect(
      await _albums('album-desc'),
      contains(
        'ORDER BY sort_album DESC, sort_artist DESC, queue_source ASC, '
        'album_key ASC LIMIT ?',
      ),
    );
    final sql = await _albums('album-asc,track-number');
    expect(
      sql,
      contains(
        'ORDER BY sort_album ASC, queue_source ASC, album_key ASC LIMIT ?',
      ),
    );
    expect(sql, isNot(contains('sort_disc')));
  });

  test('a cursor of a combined sort seeks on every term', () async {
    final sql = await _songs(
      'artist-asc,album-asc,track-number',
      cursor: const QueueLibraryDbCursor(['a', 'b', 1, 2, 'c', 3, 'd']),
    );
    expect(
      sql,
      contains(
        '(sort_artist >= ?) AND ((sort_artist > ?) OR '
        '(sort_artist = ? AND sort_album > ?) OR '
        '(sort_artist = ? AND sort_album = ? AND sort_disc > ?)',
      ),
    );
    expect(sql, isNot(contains('OFFSET')));

    final descending = await _songs(
      'z-a,genre-asc',
      cursor: const QueueLibraryDbCursor(['a', 'b', 3, 'd']),
    );
    expect(
      descending,
      contains(
        '(sort_track <= ?) AND ((sort_track < ?) OR '
        '(sort_track = ? AND sort_genre > ?)',
      ),
    );

    // A cursor from another sort has another length and is ignored.
    final stale = await _songs(
      'artist-asc,album-asc,track-number',
      cursor: const QueueLibraryDbCursor(['a', 'b', 3, 'd']),
    );
    expect(stale, contains('LIMIT ? OFFSET ?'));
  });
}
