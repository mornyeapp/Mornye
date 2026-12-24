import 'dart:convert';

import 'package:sqflite/sqflite.dart';
import 'package:mornye/models/library_artist_grouping.dart';
import 'package:mornye/models/library_database_models.dart';
import 'package:mornye/services/album_completeness.dart';
import 'package:mornye/services/library_artist_counts.dart';
import 'package:mornye/services/library_schema.dart';
import 'package:mornye/services/library_file_sizes.dart';
import 'package:mornye/services/sqlite_helpers.dart' as sqlite;
import 'package:mornye/utils/library_format_filters.dart';
import 'package:mornye/utils/artist_utils.dart';
import 'package:mornye/utils/library_artist_name.dart';

String confirmedMissingLyricsSqlPredicate({
  required String hasLyricsExpr,
  required String lyricsKnownExpr,
}) => '($lyricsKnownExpr) AND COALESCE($hasLyricsExpr, 0) = 0';

String missingReplayGainSqlPredicate({required String hasReplayGainExpr}) =>
    'COALESCE($hasReplayGainExpr, 0) = 0';

/// For a query with an album artist, the album-artist keys that credit that
/// artist ("a & b" for "a"), read by [LibraryQueueStore] at the start of each
/// page or count read, before it builds the query's filters.
final _albumArtistOwnerKeys = Expando<List<String>>('albumArtistOwnerKeys');
final _creditedAlbumKeys = Expando<String>('creditedAlbumKeys');

/// The Artists list for each source and the album artists that credit each
/// artist. Kept until either database is written ([sqlite.readWriteStamp]),
/// so names are split once per Library change.
class _ArtistCredits {
  _ArtistCredits(this.db, this.stamp);

  final Database db;
  final String? stamp;

  /// Sorted, unmodifiable artist rows by source and grouping.
  final lists = <String, List<Map<String, Object?>>>{};

  /// Reuse the last artist's release keys while paging through their albums.
  ({String artist, String source, String keys})? releases;

  /// Album-artist keys by each artist they credit, for keys that credit
  /// someone other than themselves ("a & b" under "a" and "b").
  Map<String, List<String>>? owners;
}

/// The page order of whole lists, kept in temporary tables of one connection
/// so a page reads its own rows instead of sorting the Library again. Stale
/// once either database is written ([sqlite.readWriteStamp]).
class _SavedOrders {
  _SavedOrders(this.db, this.stamp);

  /// A few lists stay open side by side: Songs, Albums and Singles.
  static const _limit = 4;
  static int _next = 0;
  static _SavedOrders? _current;

  /// Connections that cannot keep, or cannot see, a temporary table.
  static final _unsupported = Expando<bool>('savedOrdersUnsupported');

  final Database db;
  final String stamp;
  final _tables = <String, Future<String?>>{};

  static Future<String?> _stamp(Database db) =>
      sqlite.readWriteStamp(db, const ['main', 'history_db']);

  /// The table that holds the rows of [select] in order, made on first use.
  static Future<({String table, String stamp})?> of(
    Database db,
    String select,
    List<Object?> args,
  ) async {
    if (_unsupported[db] == true) return null;
    final stamp = await _stamp(db);
    if (stamp == null) return null;
    var orders = _current;
    if (orders == null || !identical(orders.db, db) || orders.stamp != stamp) {
      final stale = orders;
      orders = _current = _SavedOrders(db, stamp);
      if (stale != null && identical(stale.db, db)) await stale._dropAll();
    }
    final key = '$select\n${jsonEncode(args)}';
    final tables = orders._tables;
    final table = await (tables[key] =
        tables.remove(key) ?? _create(db, select, args));
    if (tables.length > _limit) {
      await _drop(db, tables.remove(tables.keys.first));
    }
    return table == null ? null : (table: table, stamp: stamp);
  }

  static Future<bool> isCurrent(Database db, String stamp) async =>
      await _stamp(db) == stamp;

  static Future<String?> _create(
    Database db,
    String select,
    List<Object?> args,
  ) async {
    final table = 'temp.library_order_${_next++}';
    try {
      // SQLite numbers the rows of CREATE TABLE AS SELECT in their order.
      await db.execute('CREATE TEMP TABLE $table AS $select', args);
      await db.rawQuery('SELECT 1 FROM $table LIMIT 1');
      return table;
    } on DatabaseException {
      _unsupported[db] = true;
      return null;
    }
  }

  Future<void> _dropAll() async {
    for (final table in _tables.values.toList()) {
      await _drop(db, table);
    }
  }

  static Future<void> _drop(Database db, Future<String?>? saved) async {
    final table = await saved;
    if (table == null) return;
    try {
      await db.execute('DROP TABLE IF EXISTS $table');
    } on DatabaseException {
      // The connection frees it when it closes.
    }
  }
}

/// The rows of one page in a [_SavedOrders] table.
class _SavedPage {
  const _SavedPage(this.table, this.offset, this.limit);

  final String table;
  final int offset;
  final int limit;

  String filter(String column, {String? source}) =>
      '$column IN (SELECT item FROM $table '
      'WHERE rowid > $offset AND rowid <= ${offset + limit}'
      "${source == null ? '' : " AND queue_source = '$source'"})";
}

/// Each Library artist an album-artist key credits, by key: "a & b" credits
/// "a" and "b". A key that names one artist credits only itself.
Set<String> libraryCreditedArtistKeys(String? ownerKey) {
  final key = libraryArtistKey(ownerKey);
  if (key.isEmpty) return const {};
  final names = splitArtistNames(key);
  if (names.length <= 1) return {key};
  return {
    for (final name in names)
      if (libraryArtistKey(name) case final part when part.isNotEmpty) part,
  };
}

bool _isReleaseSort(String mode) =>
    mode == 'release-newest' || mode == 'release-oldest';

/// The song sorts that keep an album's songs together, in track order.
bool isAlbumOrderSort(String mode) =>
    _isReleaseSort(mode) ||
    mode.startsWith('artist-') ||
    mode.startsWith('album-') ||
    mode.startsWith('year-');

class _QueueOrderTerm {
  final String column;
  final bool descending;

  const _QueueOrderTerm(this.column, {this.descending = false});
}

/// Queue reads against an already opened library with history attached.
class LibraryQueueStore {
  final Database _db;
  final bool historyFts;
  final bool localFts;

  /// Whether the connection holds a current [sqlite.libraryShadowTable].
  final bool shadowSnapshot;

  const LibraryQueueStore(
    this._db, {
    required this.historyFts,
    required this.localFts,
    this.shadowSnapshot = false,
  });

  // Stores are made for each read, so the cache outlives them.
  static _ArtistCredits? _artistCredits;

  Future<_ArtistCredits> _currentArtistCredits() async {
    final stamp = await sqlite.readWriteStamp(_db, const [
      'main',
      'history_db',
    ]);
    final cached = _artistCredits;
    if (stamp != null &&
        cached != null &&
        identical(cached.db, _db) &&
        cached.stamp == stamp) {
      return cached;
    }
    final credits = _ArtistCredits(_db, stamp);
    // Without a stamp nothing tells when the Library changed: keep nothing.
    _artistCredits = stamp == null ? null : credits;
    return credits;
  }

  String _notShadowedByHistory(String alias) =>
      sqlite.libraryNotShadowedSql(alias, snapshot: shadowSnapshot);

  bool _combinesAlbums(QueueLibraryDbQuery query) =>
      query.combineAlbumSources &&
      query.includeLocal &&
      query.source != 'local' &&
      query.source != 'downloaded';

  String _albumInventory({
    List<String> history = const [],
    List<String> local = const [],
  }) =>
      '''
    SELECT album_key, SUM(n) AS total, COUNT(*) AS sources FROM (
      SELECT h.album_key, COUNT(*) AS n FROM history_db.history h
      ${history.isEmpty ? '' : 'WHERE ${history.join(' AND ')}'} GROUP BY h.album_key
      UNION ALL
      SELECT l.album_key, COUNT(*) AS n FROM ${LibrarySchema.visibleView} l
      WHERE ${[_notShadowedByHistory('l'), ...local].join(' AND ')} GROUP BY l.album_key
    ) GROUP BY album_key
  ''';

  List<_QueueOrderTerm> _trackOrder(String sortMode) =>
      _queueOrderTerms(sortMode, 'sort_track', 'id', songs: true);

  Future<QueueLibraryDbPage> trackPage(QueueLibraryDbQuery request) {
    final order = _trackOrder(request.sortMode);
    return _queuePage(
      request,
      order,
      _queueTrackUnionSql,
      _queueTrackRowToJson,
      columns: request.playbackOnly ? _playbackColumns(order) : '*',
      saveOrder: _sortsWholeLibrary(request),
      // The saved order holds the songs the filters keep.
      savedRequest: QueueLibraryDbQuery(
        source: switch (request.source) {
          'local' || 'downloaded' => request.source,
          _ => null,
        },
        sortMode: request.sortMode,
        favoriteKeysJson: request.favoriteKeysJson,
        includeLocal: request.includeLocal,
        limit: request.limit,
        offset: request.offset,
        cursor: request.cursor,
      ),
    );
  }

  /// Whether a page of songs has to sort or count the whole Library first.
  /// The other sorts read an index in order and stop after one page.
  static bool _sortsWholeLibrary(QueueLibraryDbQuery request) =>
      _readsWholeLibrary(request) &&
      (request.filterMode == 'singles' ||
          isAlbumCompletenessFilter(request.metadata) ||
          !const {
            'latest',
            'a-z',
            'z-a',
            'genre-asc',
          }.contains(request.sortMode));

  /// A search, an artist, an album or a genre leaves few rows to sort.
  static bool _readsWholeLibrary(QueueLibraryDbQuery request) =>
      request.albumKey == null &&
      request.albumArtist == null &&
      request.genreTags == null &&
      request.creditedArtist == null &&
      sqlite.normalizeLookupText(request.searchQuery).isEmpty;

  // Independent requests (including a new tap during cancellation) may
  // share the same database connection.
  static int _nextPlaybackRead = 0;
  static const _playbackBatch = 512;

  /// Sort just the keys once. A wide Android cursor can restart the sorted
  /// query every time its native window fills up. SQLite gives the rows of
  /// CREATE TABLE AS SELECT consecutive rowids in the selected order, so
  /// each batch can seek straight to the next keys and fetch only their tags.
  Future<List<T>> playbackTracks<T extends Object>(
    QueueLibraryDbQuery request,
    T Function(Map<String, Object?> row) decode, {
    bool Function()? isCancelled,
  }) async {
    if (isCancelled?.call() == true) return [];
    await _resolveAlbumArtistOwners(request);
    final order = _trackOrder(request.sortMode);
    final args = <Object?>[];
    final union = _queueTrackUnionSql(
      request,
      args,
      orderTerms: order,
      usesCursor: false,
      wholeList: true,
    );
    final ordered = 'FROM ($union) ORDER BY ${_queueOrderBy(order)}';
    final keys = 'temp.playback_order_${_nextPlaybackRead++}';
    try {
      await _db.execute(
        'CREATE TEMP TABLE $keys AS SELECT queue_source, id $ordered',
        args,
      );
      try {
        final sql = _playbackBatchSql(keys);
        final tracks = <T>[];
        for (var offset = 0; ; offset += _playbackBatch) {
          if (isCancelled?.call() == true) return [];
          final rows = await _db.rawQuery(sql, [offset, _playbackBatch]);
          for (final row in rows) {
            if (isCancelled?.call() == true) return [];
            // A concurrent removal can leave a key without a file.
            if ((row['file_path'] as String?)?.trim().isNotEmpty == true) {
              tracks.add(decode(row));
            }
          }
          if (rows.length < _playbackBatch) return tracks;
        }
      } finally {
        await _db.execute('DROP TABLE IF EXISTS $keys');
      }
    } on DatabaseException catch (error) {
      // Some connection pools cannot see the writer's temporary tables on
      // reads. A single cursor needs no temporary table on those connections.
      if (!error.isNoSuchTableError(keys) && !error.isReadOnlyError()) rethrow;
    }
    if (isCancelled?.call() == true) return [];
    final cursor = await _db.rawQueryCursor(
      'SELECT ${_playbackColumns()} $ordered',
      args,
      bufferSize: _playbackBatch,
    );
    final tracks = <T>[];
    try {
      while (await cursor.moveNext()) {
        if (isCancelled?.call() == true) return [];
        final row = cursor.current;
        if ((row['file_path'] as String).trim().isEmpty) continue;
        tracks.add(decode(row));
      }
      return tracks;
    } finally {
      await cursor.close();
    }
  }

  String _playbackBatchSql(String keys) =>
      '''
    SELECT q.queue_source, q.id, l.cover_path, h.cover_url, h.origin_file_path,
      $_joinedPlaybackTags
    FROM $keys q
    LEFT JOIN library l ON q.queue_source = 'local' AND l.id = q.id
    LEFT JOIN history_db.history h ON q.queue_source = 'downloaded' AND h.id = q.id
    WHERE q.rowid > ? ORDER BY q.rowid LIMIT ?
  ''';

  static const _playbackNames = [
    'track_name',
    'artist_name',
    'album_name',
    'album_artist',
    'file_path',
  ];
  static const _playbackTags = [
    'track_number',
    'disc_number',
    'duration',
    'bit_depth',
    'sample_rate',
    'bitrate',
    'format',
    'genre',
  ];
  static final _joinedPlaybackTags = [
    for (final tag in [..._playbackNames, ..._playbackTags, 'explicit'])
      'COALESCE(l.$tag, h.$tag) AS $tag',
  ].join(', ');

  // A whole Library can cross the SQLite platform channel on a single tap.
  // Only paged reads need dates and sort keys. A whole playback queue
  // decodes the SQL rows directly without building Library display models.
  String _playbackColumns([List<_QueueOrderTerm>? pageOrder]) => {
    'queue_source',
    'id',
    ..._playbackNames,
    'origin_file_path',
    'cover_url',
    'cover_path',
    ..._playbackTags,
    if (pageOrder == null)
      'explicit'
    else ...[
      'service',
      'downloaded_at',
      'scanned_at',
      for (final term in pageOrder) term.column,
    ],
  }.join(', ');

  Future<QueueLibraryDbPage> albumPage(QueueLibraryDbQuery request) =>
      _queuePage(
        request,
        _queueOrderTerms(
          switch (request.sortMode) {
            'album-asc' => 'a-z',
            'album-desc' => 'z-a',
            final sortMode => sortMode,
          },
          'sort_album',
          'album_key',
        ),
        _queueAlbumUnionSql,
        (row) => row,
        // A completeness filter assesses every album for each page anyway.
        saveOrder:
            _readsWholeLibrary(request) &&
            !isAlbumCompletenessFilter(request.metadata),
      );

  Future<QueueLibraryDbPage> _queuePage(
    QueueLibraryDbQuery request,
    List<_QueueOrderTerm> orderTerms,
    String Function(
      QueueLibraryDbQuery request,
      List<Object?> args, {
      required List<_QueueOrderTerm> orderTerms,
      required bool usesCursor,
      bool wholeList,
      _SavedPage? saved,
    })
    unionSql,
    Map<String, dynamic> Function(Map<String, dynamic> row) mapRow, {
    String columns = '*',
    bool saveOrder = false,
    QueueLibraryDbQuery? savedRequest,
  }) async {
    await _resolveAlbumArtistOwners(request);
    final orderBy = _queueOrderBy(orderTerms);
    // Without a snapshot the Library is being written: sort for this page.
    if (saveOrder && (shadowSnapshot || !request.includeLocal)) {
      final listArgs = <Object?>[];
      final list = unionSql(
        request,
        listArgs,
        orderTerms: orderTerms,
        usesCursor: false,
        wholeList: true,
      );
      final rows = await _savedOrderRows(
        request,
        orderTerms,
        'SELECT queue_source, ${orderTerms.last.column} AS item '
        'FROM ($list) ORDER BY $orderBy',
        listArgs,
        (saved, args) {
          final page = unionSql(
            savedRequest ?? request,
            args,
            orderTerms: orderTerms,
            usesCursor: false,
            saved: saved,
          );
          return 'SELECT $columns FROM ($page) ORDER BY $orderBy';
        },
      );
      if (rows != null) {
        return QueueLibraryDbPage(
          rows: rows.map(mapRow).toList(growable: false),
          nextCursor: _queueCursorFromRow(rows.lastOrNull, orderTerms),
        );
      }
    }
    final args = <Object?>[];
    final usesCursor =
        request.cursor != null &&
        request.cursor!.values.length == orderTerms.length;
    final union = unionSql(
      request,
      args,
      orderTerms: orderTerms,
      usesCursor: usesCursor,
    );
    final rows = await _db.rawQuery(
      '''
      SELECT $columns
      FROM ($union)
      ORDER BY $orderBy
      LIMIT ? ${usesCursor ? '' : 'OFFSET ?'}
      ''',
      [...args, request.limit, if (!usesCursor) request.offset],
    );
    return QueueLibraryDbPage(
      rows: rows.map(mapRow).toList(growable: false),
      nextCursor: _queueCursorFromRow(rows.lastOrNull, orderTerms),
    );
  }

  /// The rows of [request]'s page from the order [select] gives, or null
  /// when it cannot be kept or the cursor is from an older order.
  Future<List<Map<String, Object?>>?> _savedOrderRows(
    QueueLibraryDbQuery request,
    List<_QueueOrderTerm> orderTerms,
    String select,
    List<Object?> selectArgs,
    String Function(_SavedPage saved, List<Object?> args) pageSql,
  ) async {
    final order = await _SavedOrders.of(_db, select, selectArgs);
    if (order == null) return null;
    try {
      if (request.cursor case final cursor?) {
        final values = cursor.values;
        if (values.length != orderTerms.length) return null;
        final last = await _db.rawQuery(
          'SELECT 1 FROM ${order.table} '
          'WHERE rowid = ? AND queue_source = ? AND item = ?',
          [request.offset, values[values.length - 2], values.last],
        );
        if (last.isEmpty) return null;
      }
      final args = <Object?>[];
      final sql = pageSql(
        _SavedPage(order.table, request.offset, request.limit),
        args,
      );
      final rows = await _db.rawQuery(sql, args);
      // With [shadowSnapshot] the caller checks that nothing was written.
      if (!shadowSnapshot && !await _SavedOrders.isCurrent(_db, order.stamp)) {
        return null;
      }
      return rows;
    } on DatabaseException catch (error) {
      // Another list or a write replaced the table in the meantime.
      if (!error.isNoSuchTableError(order.table)) rethrow;
      return null;
    }
  }

  /// Every Library file for the Folders index: downloads, then the scanned
  /// files no download shadows, the set the Songs page lists.
  Future<List<Map<String, Object?>>> directoryEntries({
    required bool includeLocal,
  }) => _db.rawQuery('''
    SELECT
      'downloaded' AS source,
      h.id,
      h.file_path,
      h.cover_url AS cover,
      h.disc_number,
      h.track_number,
      h.download_tree_uri,
      h.saf_relative_dir,
      h.saf_file_name
    FROM history_db.history h
    WHERE COALESCE(h.file_path, '') != ''
    ${includeLocal ? '''
    UNION ALL
    SELECT
      'local' AS source,
      l.id,
      l.file_path,
      l.cover_path AS cover,
      l.disc_number,
      l.track_number,
      NULL AS download_tree_uri,
      NULL AS saf_relative_dir,
      NULL AS saf_file_name
    FROM ${LibrarySchema.visibleView} l
    WHERE COALESCE(l.file_path, '') != '' AND ${_notShadowedByHistory('l')}
    ''' : ''}
  ''');

  /// The path and duration in seconds of every Library song, the same set
  /// as [directoryEntries], for analyzing how each sounds.
  Future<List<Map<String, Object?>>> songFiles() => _db.rawQuery('''
    SELECT 'downloaded' AS source, h.file_path, h.duration
    FROM history_db.history h
    WHERE COALESCE(h.file_path, '') != ''
    UNION ALL
    SELECT 'local' AS source, l.file_path, l.duration
    FROM ${LibrarySchema.visibleView} l
    WHERE COALESCE(l.file_path, '') != '' AND ${_notShadowedByHistory('l')}
  ''');

  /// One page of the metadata Home mixes group songs by, over the same set
  /// as [directoryEntries]: only the columns ranking, decades and the New
  /// Additions mix read, so a large Library arrives in small rows. Pages of
  /// [source] ('downloaded' or 'local') run by id after [afterId], so each
  /// seeks its primary key; downloads, then scanned files, each by id, is
  /// the order of the whole set.
  Future<List<Map<String, Object?>>> mixSongs({
    required String source,
    String? afterId,
    required int limit,
  }) {
    final after = afterId == null ? '' : 'AND song.id > ?';
    final sql = switch (source) {
      'downloaded' =>
        '''
        SELECT 'downloaded' AS source, song.id, song.file_path,
          song.track_name, song.artist_name, song.album_name, song.genre,
          song.duration, song.release_date, song.downloaded_at AS added_at,
          NULL AS file_mod_time
        FROM history_db.history song
        WHERE COALESCE(song.file_path, '') != '' $after
        ''',
      'local' =>
        '''
        SELECT 'local' AS source, song.id, song.file_path, song.track_name,
          song.artist_name, song.album_name, song.genre, song.duration,
          song.release_date, song.scanned_at AS added_at, song.file_mod_time
        FROM ${LibrarySchema.visibleView} song
        WHERE COALESCE(song.file_path, '') != ''
          AND ${_notShadowedByHistory('song')} $after
        ''',
      _ => throw ArgumentError.value(source, 'source'),
    };
    return _db.rawQuery('$sql ORDER BY song.id LIMIT ?', [?afterId, limit]);
  }

  /// One page of what the system's search shows of songs, over the same set
  /// and in the same order as [mixSongs].
  Future<List<Map<String, Object?>>> systemSearchSongs({
    required String source,
    String? afterId,
    required int limit,
  }) {
    final local = source == 'local';
    return _db.rawQuery(
      '''
      SELECT '$source' AS source, song.id, song.track_name, song.artist_name,
        song.album_name, song.duration,
        ${local ? 'song.cover_path' : 'song.cover_url'} AS cover
      FROM ${local ? LibrarySchema.visibleView : 'history_db.history'} song
      WHERE COALESCE(song.file_path, '') != ''
        ${local ? 'AND ${_notShadowedByHistory('song')}' : ''}
        ${afterId == null ? '' : 'AND song.id > ?'}
      ORDER BY song.id LIMIT ?
      ''',
      [?afterId, limit],
    );
  }

  /// Changes when songs were added, removed or written anew, without reading
  /// them: the row counts and the sums of their row numbers.
  Future<String> songsStamp({required bool includeLocal}) async {
    final rows = await _db.rawQuery('''
      SELECT COUNT(*) AS songs, COALESCE(SUM(rowid), 0) AS numbers
      FROM history_db.history
      ${includeLocal ? '''
      UNION ALL SELECT COUNT(*), 0 FROM ${LibrarySchema.visibleView}
      UNION ALL SELECT 0, COALESCE(SUM(rowid), 0) FROM library
      ''' : ''}
    ''');
    return [for (final row in rows) '${row['songs']}:${row['numbers']}'].join();
  }

  Future<QueueLibraryCounts> counts(QueueLibraryDbQuery request) async {
    await _resolveAlbumArtistOwners(request);
    if (_combinesAlbums(request)) {
      final args = <Object?>[];
      final history = <String>[];
      final local = <String>[];
      _appendQueueHistoryFilters(history, args, request);
      _appendQueueLocalFilters(local, args, request);
      final filtered = history.isNotEmpty || local.isNotEmpty;
      final matches = filtered ? 'matches.total' : 'inventory.total';
      final minimum = isAlbumCompletenessFilter(request.metadata) ? 0 : 1;
      return _sumQueueCounts(
        [
          '''
        SELECT SUM($matches) AS all_count,
          SUM(CASE WHEN inventory.total = 1 THEN $matches ELSE 0 END) AS single_count,
          COUNT(CASE WHEN inventory.total > $minimum THEN 1 END) AS album_count
        FROM (${_albumInventory()}) inventory
        ${filtered ? 'JOIN (${_albumInventory(history: history, local: local)}) matches USING (album_key)' : ''}
      ''',
        ],
        const ['all_count', 'album_count', 'single_count'],
        args,
      );
    }
    final fastCounts = await _getUnfilteredQueueCounts(request);
    if (fastCounts != null) return fastCounts;
    final parts = <String>[];
    final args = <Object?>[];

    if (request.source != 'local') {
      final where = <String>[];
      _appendQueueHistoryFilters(where, args, request);
      parts.add('''
        SELECT
          COUNT(*) AS all_count,
          COUNT(DISTINCT CASE WHEN grouped.track_count > ${isAlbumCompletenessFilter(request.metadata) ? 0 : 1} THEN h.album_key END) AS album_count,
          COALESCE(SUM(CASE WHEN grouped.track_count = 1 THEN 1 ELSE 0 END), 0) AS single_count
        FROM history_db.history h
        JOIN (
          SELECT album_key, COUNT(*) AS track_count
          FROM history_db.history
          GROUP BY album_key
        ) grouped ON grouped.album_key = h.album_key
        ${where.isEmpty ? '' : 'WHERE ${where.join(' AND ')}'}
      ''');
    }

    if (request.includeLocal && request.source != 'downloaded') {
      final where = <String>[_notShadowedByHistory('l')];
      _appendQueueLocalFilters(where, args, request);
      parts.add('''
        SELECT
          COUNT(*) AS all_count,
          COUNT(DISTINCT CASE WHEN grouped.track_count > ${isAlbumCompletenessFilter(request.metadata) ? 0 : 1} THEN l.album_key END) AS album_count,
          COALESCE(SUM(CASE WHEN grouped.track_count = 1 THEN 1 ELSE 0 END), 0) AS single_count
        FROM ${LibrarySchema.visibleView} l
        JOIN (
          SELECT album_key, COUNT(*) AS track_count
          FROM ${LibrarySchema.visibleView} candidate
          WHERE ${_notShadowedByHistory('candidate')}
          GROUP BY album_key
        ) grouped ON grouped.album_key = l.album_key
        WHERE ${where.join(' AND ')}
      ''');
    }
    return _sumQueueCounts(parts, const [
      'all_count',
      'single_count',
      'album_count',
    ], args);
  }

  /// Sums per-source count rows. [columns] only sets the SELECT order; the
  /// result is read by name.
  Future<QueueLibraryCounts> _sumQueueCounts(
    List<String> parts,
    List<String> columns, [
    List<Object?>? args,
  ]) async {
    if (parts.isEmpty) {
      return const QueueLibraryCounts(
        allTrackCount: 0,
        albumCount: 0,
        singleTrackCount: 0,
      );
    }
    final rows = await _db.rawQuery('''
      SELECT ${columns.map((column) => 'COALESCE(SUM($column), 0) AS $column').join(', ')}
      FROM (${parts.join(' UNION ALL ')})
    ''', args);
    final row = rows.isEmpty ? const <String, Object?>{} : rows.first;
    return QueueLibraryCounts(
      allTrackCount: (row['all_count'] as num?)?.toInt() ?? 0,
      albumCount: (row['album_count'] as num?)?.toInt() ?? 0,
      singleTrackCount: (row['single_count'] as num?)?.toInt() ?? 0,
    );
  }

  /// The default Library badges do not need a row-by-row join against album
  /// counts. Aggregate the covering album-key indexes directly and reserve the
  /// more expensive filtered query for active search/quality/metadata filters.
  Future<QueueLibraryCounts?> _getUnfilteredQueueCounts(
    QueueLibraryDbQuery request,
  ) async {
    if (sqlite.normalizeLookupText(request.searchQuery).isNotEmpty ||
        request.excludeNetwork ||
        request.albumKey != null ||
        request.albumArtist != null ||
        request.genreTags != null ||
        request.creditedArtist != null ||
        request.quality != null ||
        request.format != null ||
        request.metadata != null) {
      return null;
    }
    final source = request.source;
    if (request.sourceId != null ||
        (source != null && source != 'downloaded' && source != 'local')) {
      return null;
    }

    final parts = <String>[];
    if (source != 'local') {
      parts.add('''
        SELECT
          COALESCE(SUM(track_count), 0) AS all_count,
          COALESCE(SUM(CASE WHEN track_count > 1 THEN 1 ELSE 0 END), 0) AS album_count,
          COALESCE(SUM(CASE WHEN track_count = 1 THEN 1 ELSE 0 END), 0) AS single_count
        FROM (
          SELECT album_key, COUNT(*) AS track_count
          FROM history_db.history
          GROUP BY album_key
        )
      ''');
    }
    if (request.includeLocal && source != 'downloaded') {
      parts.add('''
        SELECT
          COALESCE(SUM(track_count), 0) AS all_count,
          COALESCE(SUM(CASE WHEN track_count > 1 THEN 1 ELSE 0 END), 0) AS album_count,
          COALESCE(SUM(CASE WHEN track_count = 1 THEN 1 ELSE 0 END), 0) AS single_count
        FROM (
          SELECT l.album_key, COUNT(*) AS track_count
          FROM ${LibrarySchema.visibleView} l
          WHERE ${_notShadowedByHistory('l')}
          GROUP BY l.album_key
        )
      ''');
    }
    return _sumQueueCounts(parts, const [
      'all_count',
      'album_count',
      'single_count',
    ]);
  }

  String _artistSource(QueueLibraryDbQuery request) =>
      '${request.source}|${request.sourceId}|${request.includeLocal}|$shadowSnapshot';

  /// Artists credited by albums or tracks across downloaded and scanned
  /// music. The list is built once per Library change and source.
  Future<List<Map<String, dynamic>>> artistPage(
    QueueLibraryDbQuery request,
  ) async {
    final local = request.includeLocal && request.source != 'downloaded';
    final credits = await _currentArtistCredits();
    final listKey = '${_artistSource(request)}|${request.artistGrouping}';
    final artists = credits.lists[listKey] ??= await _readArtistList(
      request,
      local: local,
    );
    final search = libraryArtistKey(request.searchQuery);
    final found = search.isEmpty
        ? artists
        : [
            for (final artist in artists)
              if ((artist['artist_key']! as String).contains(search)) artist,
          ];
    return found.skip(request.offset).take(request.limit).toList();
  }

  /// Every Library artist of [request]'s source, sorted by key.
  Future<List<Map<String, Object?>>> _readArtistList(
    QueueLibraryDbQuery request, {
    required bool local,
  }) async {
    final onDevice = request.source == 'on-device';
    final folder = request.sourceId;
    final parts = <String>[
      if (request.source != 'local')
        '''
        SELECT ${LibraryArtistCounts.columns('h', local: false)}
        FROM history_db.history h
        ${onDevice ? "WHERE h.file_path NOT LIKE 'network://%'" : ''}
      ''',
      if (local)
        '''
          SELECT ${LibraryArtistCounts.columns('l', local: true)}
          FROM ${LibrarySchema.visibleView} l
          WHERE ${_notShadowedByHistory('l')}
            ${onDevice ? "AND l.file_path NOT LIKE 'network://%'" : ''}
            ${folder == null ? '' : 'AND l.source_id = ?'}
        ''',
    ];
    // A folder without scanning turned on has nothing to list.
    if (parts.isEmpty) return const [];
    final groups = await _db.rawQuery(
      LibraryArtistCounts.groupedSql(
        parts.join(' UNION ALL '),
        albumOnly: request.artistGrouping == LibraryArtistGrouping.album,
      ),
      [if (local) ?folder],
    );
    final artists = LibraryArtistCounts(
      grouping: request.artistGrouping ?? LibraryArtistGrouping.all,
    );
    for (final group in groups) {
      artists.add(group);
    }
    return List.unmodifiable(artists.sorted());
  }

  /// Genre tags across downloaded and scanned music, one row for each
  /// spelling of a tag with its song count and a cover, without loading
  /// songs into Dart. Tags compare trimmed and case-folded, as the genre
  /// sort does, and a tag listing several genres is still one tag here.
  /// Songs without a genre and scanned paths already represented by
  /// downloads are left out. Within a tag the most common spelling comes
  /// first.
  Future<List<Map<String, Object?>>> genreSpellings({
    required bool includeLocal,
  }) {
    final parts = <String>[
      '''
        SELECT sort_genre AS genre_key, TRIM(genre) AS genre_name,
          cover_url, NULL AS cover_path, file_path AS sample_file_path
        FROM history_db.history
        WHERE sort_genre != ''
      ''',
      if (includeLocal)
        '''
          SELECT l.sort_genre AS genre_key, TRIM(l.genre) AS genre_name,
            NULL AS cover_url, l.cover_path, l.file_path AS sample_file_path
          FROM ${LibrarySchema.visibleView} l
          WHERE l.sort_genre != '' AND ${_notShadowedByHistory('l')}
        ''',
    ];
    return _db.rawQuery('''
      SELECT genre_key, genre_name, COUNT(*) AS track_count,
        MAX(NULLIF(cover_url, '')) AS cover_url,
        MAX(NULLIF(cover_path, '')) AS cover_path,
        MAX(sample_file_path) AS sample_file_path
      FROM (${parts.join(' UNION ALL ')})
      GROUP BY genre_key, genre_name
      ORDER BY genre_key, track_count DESC, genre_name
    ''');
  }

  /// The genre tag of each Library song among [matchKeys] (title and artist
  /// as the Library compares them) that has one, as `match_key` and
  /// `genre_name` rows. A song in both sources, or in several files, is
  /// listed once per file.
  Future<List<Map<String, Object?>>> genresOfSongs(
    List<String> matchKeys, {
    required bool includeLocal,
  }) => _rowsOfSongs(
    matchKeys,
    includeLocal: includeLocal,
    columns: 'TRIM(genre) AS genre_name',
    where: "sort_genre != ''",
  );

  /// The release date, format, bit depth and sample rate of each Library
  /// song among [matchKeys], listed like [genresOfSongs].
  Future<List<Map<String, Object?>>> detailsOfSongs(
    List<String> matchKeys, {
    required bool includeLocal,
  }) => _rowsOfSongs(
    matchKeys,
    includeLocal: includeLocal,
    columns: 'release_date, format, bit_depth, sample_rate',
  );

  /// Genre, release date, format, bit depth and sample rate of each Library
  /// song among [matchKeys] in a single SQLite pass.
  Future<List<Map<String, Object?>>> genresAndDetailsOfSongs(
    List<String> matchKeys, {
    required bool includeLocal,
  }) => _rowsOfSongs(
    matchKeys,
    includeLocal: includeLocal,
    // A genre counts where [genresOfSongs] counts it: with a sort genre.
    columns:
        "CASE WHEN sort_genre != '' THEN TRIM(genre) ELSE '' END "
        'AS genre_name, release_date, format, bit_depth, sample_rate',
  );

  /// `match_key` and [columns] of the songs among [matchKeys] in both
  /// sources, in chunks under SQLite's limit of 999 variables.
  Future<List<Map<String, Object?>>> _rowsOfSongs(
    List<String> matchKeys, {
    required bool includeLocal,
    required String columns,
    String? where,
  }) async {
    final rows = <Map<String, Object?>>[];
    final filter = where == null ? '' : '$where AND ';
    const chunk = 400;
    for (var start = 0; start < matchKeys.length; start += chunk) {
      final keys = matchKeys.sublist(
        start,
        (start + chunk).clamp(0, matchKeys.length),
      );
      final marks = List.filled(keys.length, '?').join(',');
      final parts = <String>[
        '''
          SELECT match_key, $columns
          FROM history_db.history
          WHERE ${filter}match_key IN ($marks)
        ''',
        if (includeLocal)
          '''
            SELECT match_key, $columns
            FROM ${LibrarySchema.visibleView}
            WHERE ${filter}match_key IN ($marks)
          ''',
      ];
      rows.addAll(
        await _db.rawQuery(parts.join(' UNION ALL '), [
          ...keys,
          if (includeLocal) ...keys,
        ]),
      );
    }
    return rows;
  }

  /// Finds the album-artist keys that credit [QueueLibraryDbQuery.albumArtist]
  /// for this query, so an artist's albums include the albums credited to
  /// them with others ("A & B"). The page query still applies the source.
  Future<void> _resolveAlbumArtistOwners(QueueLibraryDbQuery request) async {
    final artist = libraryArtistKey(request.albumArtist);
    // Read on every call: a const query object is shared between reads.
    if (artist.isEmpty) return;
    if (request.artistGrouping == LibraryArtistGrouping.album) {
      _albumArtistOwnerKeys[request] = [artist];
      return;
    }
    final credits = await _currentArtistCredits();
    if (request.artistGrouping != null) {
      final source = _artistSource(request);
      final cached = credits.releases;
      final keys =
          cached != null && cached.artist == artist && cached.source == source
          ? cached.keys
          : await _artistAlbumKeys(request, artist);
      credits.releases = (artist: artist, source: source, keys: keys);
      _creditedAlbumKeys[request] = keys;
      if (request.artistGrouping == LibraryArtistGrouping.track) return;
    }
    final owners = credits.owners ??= await _readAlbumArtistOwners();
    _albumArtistOwnerKeys[request] = [artist, ...?owners[artist]];
  }

  /// Match a guest's releases, not every compilation with the same owner.
  /// Filtering by release key keeps the album card's full track count.
  Future<String> _artistAlbumKeys(
    QueueLibraryDbQuery request,
    String artist,
  ) async {
    final folder = request.sourceId;
    final onDevice = request.source == 'on-device';
    final local = request.includeLocal && request.source != 'downloaded';
    final like = '%${_escapeLikePattern(artist)}%';
    final parts = [
      if (request.source != 'local')
        '''
          SELECT DISTINCT h.album_key, h.artist_name, h.album_artist
          FROM history_db.history h
          WHERE (h.sort_artist LIKE ? ESCAPE '\\' OR COALESCE(h.sort_artist, '') = '')
            ${onDevice ? "AND h.file_path NOT LIKE 'network://%'" : ''}
        ''',
      if (local)
        '''
          SELECT DISTINCT l.album_key, l.artist_name, l.album_artist
          FROM ${LibrarySchema.visibleView} l
          WHERE (l.artist_name_norm LIKE ? ESCAPE '\\' OR COALESCE(l.artist_name_norm, '') = '')
            AND ${_notShadowedByHistory('l')}
            ${onDevice ? "AND l.file_path NOT LIKE 'network://%'" : ''}
            ${folder == null ? '' : 'AND l.source_id = ?'}
        ''',
    ];
    if (parts.isEmpty) return '[]';
    final rows = await _db.rawQuery(parts.join(' UNION ALL '), [
      if (request.source != 'local') like,
      if (local) like,
      if (local) ?folder,
    ]);
    return jsonEncode(
      {
        for (final row in rows)
          if (row['album_key'] case final String key)
            if (libraryArtistCredits(
              row['album_artist'] as String?,
              row['artist_name'] as String?,
              grouping: LibraryArtistGrouping.track,
            ).containsKey(artist))
              key,
      }.toList(),
    );
  }

  /// Every album-artist key that credits someone other than itself, under
  /// each artist it credits. Only the album-artist indexes are read.
  Future<Map<String, List<String>>> _readAlbumArtistOwners() async {
    final rows = await _db.rawQuery('''
      SELECT DISTINCT sort_album_artist AS owner FROM history_db.history
      UNION
      SELECT DISTINCT album_artist_norm AS owner FROM library
    ''');
    final owners = <String, List<String>>{};
    for (final row in rows) {
      if (row['owner'] case final String owner when owner.isNotEmpty) {
        for (final artist in libraryCreditedArtistKeys(owner)) {
          if (artist != owner) owners.putIfAbsent(artist, () => []).add(owner);
        }
      }
    }
    return owners;
  }

  void _appendAlbumArtistFilter(
    List<String> where,
    List<Object?> args,
    QueueLibraryDbQuery request,
    String alias,
  ) {
    final column = alias == 'h' ? 'h.sort_album_artist' : 'l.album_artist_norm';
    if (_creditedAlbumKeys[request] case final keys?) {
      final match = '$alias.album_key IN (SELECT value FROM json_each(?))';
      args.add(keys);
      if (request.artistGrouping == LibraryArtistGrouping.track) {
        where.add(match);
        return;
      }
      final owners = _albumArtistOwnerKeys[request]!;
      where.add('($match OR $column IN (SELECT value FROM json_each(?)))');
      args.add(jsonEncode(owners));
      return;
    }
    final owners =
        _albumArtistOwnerKeys[request] ??
        [libraryArtistKey(request.albumArtist)];
    if (owners.length == 1) {
      where.add('$column = ?');
    } else {
      where.add('$column IN (${List.filled(owners.length, '?').join(', ')})');
    }
    args.addAll(owners);
  }

  String _escapeLikePattern(String value) {
    return value
        .replaceAll('\\', r'\\')
        .replaceAll('%', r'\%')
        .replaceAll('_', r'\_');
  }

  String _queueTrackUnionSql(
    QueueLibraryDbQuery request,
    List<Object?> args, {
    required List<_QueueOrderTerm> orderTerms,
    required bool usesCursor,
    bool wholeList = false,
    _SavedPage? saved,
  }) {
    final parts = <String>[];
    void addSource(String sql) {
      parts.add(
        wholeList || saved != null
            ? sql
            : _boundedQueuePart(
                sql,
                request,
                args,
                orderTerms,
                usesCursor: usesCursor,
              ),
      );
    }

    if (request.source != 'local') {
      final songOrder = _songOrderColumns(request, 'h', args);
      final where = <String>[?saved?.filter('h.id', source: 'downloaded')];
      _appendQueueHistoryFilters(where, args, request);
      if (request.filterMode == 'singles' && _combinesAlbums(request)) {
        where.add(
          'h.album_key IN (SELECT album_key FROM (${_albumInventory()}) WHERE total = 1)',
        );
      } else if (request.filterMode == 'singles') {
        where.add('''
          h.album_key IN (
            SELECT album_key
            FROM history_db.history
            GROUP BY album_key
            HAVING COUNT(*) = 1
          )
          ''');
      }
      final selectSql =
          '''
        SELECT
          'downloaded' AS queue_source,
          'dl_' || h.id AS unified_id,
          h.id,
          h.track_name,
          h.artist_name,
          h.album_name,
          h.album_artist,
          h.cover_url,
          h.file_path,
          h.origin_file_path,
          EXISTS(SELECT 1 FROM library origin
            WHERE origin.file_path = h.origin_file_path) AS origin_available,
          h.storage_mode,
          h.download_tree_uri,
          h.saf_relative_dir,
          h.saf_file_name,
          h.saf_repaired,
          h.service,
          h.downloaded_at,
          h.isrc,
          h.spotify_id,
          h.track_number,
          h.total_tracks,
          h.disc_number,
          h.total_discs,
          h.duration,
          h.release_date,
          h.quality,
          h.bit_depth,
          h.sample_rate,
          h.genre,
          h.composer,
          h.label,
          h.copyright,
          NULL AS cover_path,
          NULL AS scanned_at,
          NULL AS file_mod_time,
          h.bitrate,
          h.format,
          h.has_replaygain,
          h.replaygain_metadata_scan_version,
          h.sort_track,
          h.sort_artist,
          h.sort_album,
          h.sort_genre,
          ${_releaseSortColumn(request.sortMode, 'h')},
          h.sort_added${wholeList ? ', h.explicit' : ''}
          $songOrder
          ${_trackSizeColumns(request.sortMode)}
          ${_albumOrderColumns(request.sortMode, 'h')}
        FROM history_db.history h
        ${_sizeJoin(request.sortMode, 'history_db', 'h')}
        ${where.isEmpty ? '' : 'WHERE ${where.join(' AND ')}'}
        ''';
      addSource(selectSql);
    }

    if (request.includeLocal && request.source != 'downloaded') {
      final songOrder = _songOrderColumns(request, 'l', args);
      final where = <String>[
        ?saved?.filter('l.id', source: 'local'),
        _notShadowedByHistory('l'),
      ];
      _appendQueueLocalFilters(where, args, request);
      if (request.filterMode == 'singles' && _combinesAlbums(request)) {
        where.add(
          'l.album_key IN (SELECT album_key FROM (${_albumInventory()}) WHERE total = 1)',
        );
      } else if (request.filterMode == 'singles') {
        where.add('''
          l.album_key IN (
            SELECT album_key
            FROM ${LibrarySchema.visibleView} candidate
            WHERE ${_notShadowedByHistory('candidate')}
            GROUP BY album_key
            HAVING COUNT(*) = 1
          )
          ''');
      }
      final selectSql =
          '''
        SELECT
          'local' AS queue_source,
          'local_' || l.id AS unified_id,
          l.id,
          l.track_name,
          l.artist_name,
          l.album_name,
          l.album_artist,
          NULL AS cover_url,
          l.file_path,
          NULL AS origin_file_path,
          0 AS origin_available,
          NULL AS storage_mode,
          NULL AS download_tree_uri,
          NULL AS saf_relative_dir,
          NULL AS saf_file_name,
          0 AS saf_repaired,
          'local' AS service,
          NULL AS downloaded_at,
          l.isrc,
          NULL AS spotify_id,
          l.track_number,
          l.total_tracks,
          l.disc_number,
          l.total_discs,
          l.duration,
          l.release_date,
          NULL AS quality,
          l.bit_depth,
          l.sample_rate,
          l.genre,
          l.composer,
          l.label,
          l.copyright,
          l.cover_path,
          l.scanned_at,
          l.file_mod_time,
          l.bitrate,
          l.format,
          l.has_replaygain,
          CASE WHEN l.audio_metadata_scan_version >= $libraryAudioMetadataScanVersion
            THEN 1 ELSE 0 END AS replaygain_metadata_scan_version,
          l.track_name_norm AS sort_track,
          l.artist_name_norm AS sort_artist,
          l.album_name_norm AS sort_album,
          l.sort_genre,
          ${_releaseSortColumn(request.sortMode, 'l')},
          l.sort_added${wholeList ? ', l.explicit' : ''}
          $songOrder
          ${_trackSizeColumns(request.sortMode)}
          ${_albumOrderColumns(request.sortMode, 'l')}
        FROM ${LibrarySchema.visibleView} l
        ${_sizeJoin(request.sortMode, 'main', 'l')}
        ${where.isEmpty ? '' : 'WHERE ${where.join(' AND ')}'}
        ''';
      addSource(selectSql);
    }

    if (parts.isEmpty) {
      return '''
        SELECT
          NULL AS queue_source,
          NULL AS unified_id,
          NULL AS id,
          NULL AS track_name,
          NULL AS artist_name,
          NULL AS album_name,
          NULL AS album_artist,
          NULL AS cover_url,
          NULL AS file_path,
          NULL AS origin_file_path,
          0 AS origin_available,
          NULL AS storage_mode,
          NULL AS download_tree_uri,
          NULL AS saf_relative_dir,
          NULL AS saf_file_name,
          NULL AS saf_repaired,
          NULL AS service,
          NULL AS downloaded_at,
          NULL AS isrc,
          NULL AS spotify_id,
          NULL AS track_number,
          NULL AS total_tracks,
          NULL AS disc_number,
          NULL AS total_discs,
          NULL AS duration,
          NULL AS release_date,
          NULL AS quality,
          NULL AS bit_depth,
          NULL AS sample_rate,
          NULL AS genre,
          NULL AS composer,
          NULL AS label,
          NULL AS copyright,
          NULL AS cover_path,
          NULL AS scanned_at,
          NULL AS file_mod_time,
          NULL AS bitrate,
          NULL AS format,
          NULL AS has_replaygain,
          NULL AS replaygain_metadata_scan_version,
          NULL AS sort_track,
          NULL AS sort_artist,
          NULL AS sort_album,
          NULL AS sort_genre,
          NULL AS sort_release,
          NULL AS sort_added${wholeList ? ', NULL AS explicit' : ''}
          ${_songOrderColumns(request, null, args)}
          ${isLibrarySizeSort(request.sortMode) ? ', NULL AS file_size_bytes, 1 AS sort_size_unknown, 0 AS sort_size' : ''}
          ${isAlbumOrderSort(request.sortMode) ? ', 0 AS sort_disc, 999 AS sort_track_number' : ''}
        WHERE 0
      ''';
    }
    return parts.join(' UNION ALL ');
  }

  String _queueAlbumUnionSql(
    QueueLibraryDbQuery request,
    List<Object?> args, {
    required List<_QueueOrderTerm> orderTerms,
    required bool usesCursor,
    bool wholeList = false,
    _SavedPage? saved,
  }) {
    final unfiltered =
        sqlite.normalizeLookupText(request.searchQuery).isEmpty &&
        !request.excludeNetwork &&
        request.source != 'on-device' &&
        request.sourceId == null &&
        request.albumKey == null &&
        request.albumArtist == null &&
        request.genreTags == null &&
        request.creditedArtist == null &&
        request.quality == null &&
        request.format == null &&
        request.metadata == null;
    final assessesCompleteness = isAlbumCompletenessFilter(request.metadata);
    final combined = _combinesAlbums(request);
    final bounded = !combined && !wholeList && saved == null;
    String? savedAlbums(String alias, String source) =>
        saved?.filter('$alias.album_key', source: combined ? null : source);
    final minimumTracks =
        request.includeSingleTrackAlbums || assessesCompleteness ? 0 : 1;
    final branchMinimum = combined ? 0 : minimumTracks;
    final completenessSql = assessesCompleteness
        ? albumCompletenessSql(
            albumInventorySql(
              includeLocal: request.includeLocal,
              shadowSnapshot: shadowSnapshot,
            ),
          )
        : null;
    final completenessColumns = assessesCompleteness
        ? 'ac.album_completeness, ac.album_present_tracks, ac.album_expected_tracks,'
        : 'NULL AS album_completeness, NULL AS album_present_tracks, NULL AS album_expected_tracks,';
    final parts = <String>[];
    if (request.source != 'local') {
      final albumKey = unfiltered ? 'h.album_key' : 'c.album_key';
      final albums = <String>[?savedAlbums('h', 'downloaded')];
      if (!unfiltered) {
        _appendQueueHistoryFilters(
          albums,
          args,
          request,
          albumCompleteness: false,
        );
      }
      final where = <String>[?savedAlbums('h', 'downloaded')];
      _appendQueueHistoryFilters(
        where,
        args,
        request,
        hasCompletenessJoin: assessesCompleteness,
      );
      final selectSql =
          '''
        SELECT
          'downloaded' AS queue_source,
          $albumKey AS album_key,
          MIN(h.album_name) AS album_name,
          MIN(${sqlite.libraryArtistLabelSql('h')}) AS artist_name,
          MAX(CASE WHEN h.cover_url IS NOT NULL AND h.cover_url != '' THEN h.cover_url END) AS cover_url,
          NULL AS cover_path,
          MAX(h.file_path) AS sample_file_path,
          COUNT(*) AS track_count,
          $completenessColumns
          ${unfiltered ? 'MAX(COALESCE(h.sort_added, 0))' : 'c.latest_added'} AS sort_added,
          MIN(COALESCE(h.sort_album, '')) AS sort_album,
          MIN(COALESCE(h.sort_album_artist, '')) AS sort_artist,
          ${_releaseSortColumn(request.sortMode, 'h', album: true)},
          COALESCE(MAX(h.sort_genre), '') AS sort_genre
          ${_albumSizeColumns(request.sortMode)}
        FROM history_db.history h
        ${_sizeJoin(request.sortMode, 'history_db', 'h')}
        ${unfiltered ? '' : '''JOIN (
          SELECT
            album_key,
            COUNT(*) AS track_count,
            MAX(COALESCE(sort_added, 0)) AS latest_added
          FROM history_db.history
          ${_albumKeysIn('history_db.history', 'h', albums)}
          GROUP BY album_key
          HAVING COUNT(*) > $branchMinimum
        ) c
          ON c.album_key = h.album_key'''}
        ${assessesCompleteness ? 'JOIN ($completenessSql) ac ON ac.album_key = h.album_key' : ''}
        ${where.isEmpty ? '' : 'WHERE ${where.join(' AND ')}'}
        GROUP BY $albumKey
        ${unfiltered ? 'HAVING $albumKey IS NOT NULL AND COUNT(*) > $branchMinimum' : ''}
        ''';
      parts.add(
        bounded
            ? _boundedQueuePart(
                selectSql,
                request,
                args,
                orderTerms,
                usesCursor: usesCursor,
              )
            : selectSql,
      );
    }

    if (request.includeLocal && request.source != 'downloaded') {
      final albumKey = unfiltered ? 'l.album_key' : 'c.album_key';
      final albums = <String>[?savedAlbums('l', 'local')];
      if (!unfiltered) {
        _appendQueueLocalFilters(
          albums,
          args,
          request,
          albumCompleteness: false,
        );
      }
      final where = <String>[
        ?savedAlbums('l', 'local'),
        _notShadowedByHistory('l'),
      ];
      _appendQueueLocalFilters(
        where,
        args,
        request,
        hasCompletenessJoin: assessesCompleteness,
      );
      final selectSql =
          '''
        SELECT
          'local' AS queue_source,
          $albumKey AS album_key,
          MIN(l.album_name) AS album_name,
          MIN(${sqlite.libraryArtistLabelSql('l')}) AS artist_name,
          NULL AS cover_url,
          MAX(CASE WHEN l.cover_path IS NOT NULL AND l.cover_path != '' THEN l.cover_path END) AS cover_path,
          MAX(l.file_path) AS sample_file_path,
          COUNT(*) AS track_count,
          $completenessColumns
          ${unfiltered ? 'MAX(COALESCE(l.sort_added, 0))' : 'c.latest_added'} AS sort_added,
          MIN(l.album_name_norm) AS sort_album,
          MIN(l.album_artist_norm) AS sort_artist,
          ${_releaseSortColumn(request.sortMode, 'l', album: true)},
          COALESCE(MAX(l.sort_genre), '') AS sort_genre
          ${_albumSizeColumns(request.sortMode)}
        FROM ${LibrarySchema.visibleView} l
        ${_sizeJoin(request.sortMode, 'main', 'l')}
        ${unfiltered ? '' : '''JOIN (
          SELECT
            album_key,
            COUNT(*) AS track_count,
            MAX(COALESCE(sort_added, 0)) AS latest_added
          FROM ${LibrarySchema.visibleView} candidate
          WHERE ${_notShadowedByHistory('candidate')}
          ${_albumKeysIn('library', 'l', albums, and: true)}
          GROUP BY album_key
          HAVING COUNT(*) > $branchMinimum
        ) c ON c.album_key = l.album_key'''}
        ${assessesCompleteness ? 'JOIN ($completenessSql) ac ON ac.album_key = l.album_key' : ''}
        ${where.isEmpty ? '' : 'WHERE ${where.join(' AND ')}'}
        GROUP BY $albumKey
        ${unfiltered ? 'HAVING $albumKey IS NOT NULL AND COUNT(*) > $branchMinimum' : ''}
        ''';
      parts.add(
        bounded
            ? _boundedQueuePart(
                selectSql,
                request,
                args,
                orderTerms,
                usesCursor: usesCursor,
              )
            : selectSql,
      );
    }

    if (combined) {
      final cursor = usesCursor
          ? _queueCursorPredicate(request.cursor, orderTerms, args)
          : '';
      // A filter can hide songs, or a whole source, of an album it keeps.
      // Count just those albums rather than every album of the Library.
      const downloads =
          'FROM history_db.history candidate '
          'WHERE candidate.album_key = albums.album_key';
      final scans =
          'FROM ${LibrarySchema.visibleView} candidate '
          'WHERE candidate.album_key = albums.album_key '
          'AND ${_notShadowedByHistory('candidate')}';
      final inBothSources = unfiltered
          ? 'COUNT(*) > 1'
          : 'EXISTS (SELECT 1 $downloads) AND EXISTS (SELECT 1 $scans)';
      final trackTotal = unfiltered
          ? 'SUM(track_count)'
          : '(SELECT COUNT(*) $downloads) + (SELECT COUNT(*) $scans)';
      return '''
        SELECT * FROM (
          SELECT CASE WHEN $inBothSources THEN 'mixed' ELSE MIN(queue_source) END AS queue_source,
            album_key, MIN(album_name) AS album_name, MIN(artist_name) AS artist_name,
            MAX(cover_url) AS cover_url, MAX(cover_path) AS cover_path,
            MAX(sample_file_path) AS sample_file_path, SUM(track_count) AS track_count,
            MAX(album_completeness) AS album_completeness,
            MAX(album_present_tracks) AS album_present_tracks,
            MAX(album_expected_tracks) AS album_expected_tracks,
            MAX(sort_added) AS sort_added, MIN(sort_album) AS sort_album,
            MIN(sort_artist) AS sort_artist, ${switch (request.sortMode) {
        'release-oldest' => "COALESCE(MAX(NULLIF(sort_release, '9999-12-31')), '9999-12-31')",
        'year-asc' => 'COALESCE(MAX(NULLIF(sort_release, 10000)), 10000)',
        _ => 'MAX(sort_release)',
      }} AS sort_release,
            MAX(sort_genre) AS sort_genre
            ${isLibrarySizeSort(request.sortMode) ? ', MAX(sort_size_unknown) AS sort_size_unknown, SUM(sort_size) AS sort_size' : ''}
          FROM (${parts.join(' UNION ALL ')}) ${unfiltered ? '' : 'albums'}
          GROUP BY album_key
          HAVING $trackTotal > $minimumTracks
        ) ${cursor.isEmpty ? '' : 'WHERE $cursor'}
      ''';
    }
    if (parts.isEmpty) {
      return '''
        SELECT
          NULL AS queue_source,
          NULL AS album_key,
          NULL AS album_name,
          NULL AS artist_name,
          NULL AS cover_url,
          NULL AS cover_path,
          NULL AS sample_file_path,
          NULL AS track_count,
          NULL AS album_completeness,
          NULL AS album_present_tracks,
          NULL AS album_expected_tracks,
          NULL AS sort_added,
          NULL AS sort_album,
          NULL AS sort_artist,
          NULL AS sort_release,
          NULL AS sort_genre
          ${isLibrarySizeSort(request.sortMode) ? ', 1 AS sort_size_unknown, 0 AS sort_size' : ''}
        WHERE 0
      ''';
    }
    return parts.join(' UNION ALL ');
  }

  /// Limits a per-album aggregate to the albums of the rows [where] keeps,
  /// so a filtered album page aggregates only those albums. The aggregate
  /// is joined on `album_key`, so any superset of those albums gives the
  /// same rows.
  String _albumKeysIn(
    String table,
    String alias,
    List<String> where, {
    bool and = false,
  }) => where.isEmpty
      ? ''
      : '${and ? 'AND' : 'WHERE'} album_key IN ('
            'SELECT $alias.album_key FROM $table $alias '
            'WHERE ${where.join(' AND ')})';

  /// [albumCompleteness] false leaves out the album completeness filter.
  void _appendQueueHistoryFilters(
    List<String> where,
    List<Object?> args,
    QueueLibraryDbQuery request, {
    bool hasCompletenessJoin = false,
    bool albumCompleteness = true,
  }) {
    if (request.albumKey != null) {
      where.add('h.album_key = ?');
      args.add(request.albumKey);
    }
    if (request.source == 'on-device') {
      where.add("h.file_path NOT LIKE 'network://%'");
    }
    if (albumCompleteness) {
      _appendAlbumCompletenessFilter(
        where,
        request,
        albumKey: 'h.album_key',
        hasJoin: hasCompletenessJoin,
      );
    }
    if (request.albumArtist != null) {
      _appendAlbumArtistFilter(where, args, request, 'h');
    }
    if (request.genreTags case final tags?) {
      where.add(
        'h.sort_genre IN (${List.filled(tags.length, '?').join(', ')})',
      );
      args.addAll(tags.map(sqlite.normalizeLookupText));
    }
    if (request.creditedArtist case final artist?) {
      final key = libraryArtistKey(artist);
      where.add(
        "(h.sort_album_artist LIKE ? ESCAPE '\\' "
        "OR h.sort_artist LIKE ? ESCAPE '\\')",
      );
      final like = '%${_escapeLikePattern(key)}%';
      args
        ..add(like)
        ..add(like);
    }
    final query = sqlite.normalizeLookupText(request.searchQuery);
    if (query.isNotEmpty) {
      final ftsQuery = sqlite.ftsPhraseSearchQuery(query);
      if (historyFts && ftsQuery != null) {
        where.add('''
          h.rowid IN (
            SELECT rowid
            FROM history_db.history_search_fts
            WHERE history_search_fts MATCH ?
          )
          ''');
        args.add(ftsQuery);
      } else {
        final like = '%${_escapeLikePattern(query)}%';
        where.add("h.search_text LIKE ? ESCAPE '\\'");
        args.add(like);
      }
    }
    _appendQueueCommonFilters(
      where,
      args,
      request,
      filePathExpr: 'h.file_path',
      formatExpr: 'h.format',
      qualityExpr: 'h.quality',
      bitDepthExpr: 'h.bit_depth',
      artistExpr: 'h.artist_name',
      albumArtistExpr: 'h.album_artist',
      releaseDateExpr: 'h.release_date',
      genreExpr: 'h.genre',
      trackNumberExpr: 'h.track_number',
      discNumberExpr: 'h.disc_number',
      isrcExpr: 'h.isrc',
      labelExpr: 'h.label',
      hasLyricsExpr: 'h.has_lyrics',
      lyricsKnownExpr: 'COALESCE(h.lyrics_metadata_scan_version, 0) >= 1',
      hasReplayGainExpr: 'h.has_replaygain',
    );
  }

  void _appendQueueLocalFilters(
    List<String> where,
    List<Object?> args,
    QueueLibraryDbQuery request, {
    bool hasCompletenessJoin = false,
    bool albumCompleteness = true,
  }) {
    if (request.albumKey != null) {
      where.add('l.album_key = ?');
      args.add(request.albumKey);
    }
    if (request.source == 'on-device') {
      where.add("l.file_path NOT LIKE 'network://%'");
    }
    if (request.sourceId != null) {
      where.add('l.source_id = ?');
      args.add(request.sourceId);
    }
    if (albumCompleteness) {
      _appendAlbumCompletenessFilter(
        where,
        request,
        albumKey: 'l.album_key',
        hasJoin: hasCompletenessJoin,
      );
    }
    if (request.albumArtist != null) {
      _appendAlbumArtistFilter(where, args, request, 'l');
    }
    if (request.genreTags case final tags?) {
      where.add(
        'l.sort_genre IN (${List.filled(tags.length, '?').join(', ')})',
      );
      args.addAll(tags.map(sqlite.normalizeLookupText));
    }
    if (request.creditedArtist case final artist?) {
      final key = libraryArtistKey(artist);
      where.add(
        "(l.album_artist_norm LIKE ? ESCAPE '\\' "
        "OR l.artist_name_norm LIKE ? ESCAPE '\\')",
      );
      final like = '%${_escapeLikePattern(key)}%';
      args
        ..add(like)
        ..add(like);
    }
    final query = sqlite.normalizeLookupText(request.searchQuery);
    if (query.isNotEmpty) {
      final ftsQuery = sqlite.ftsPhraseSearchQuery(query);
      if (localFts && ftsQuery != null) {
        where.add('''
          l.id IN (
            SELECT id FROM library WHERE rowid IN (
              SELECT rowid
              FROM library_search_fts
              WHERE library_search_fts MATCH ?
            )
          )
          ''');
        args.add(ftsQuery);
      } else {
        final like = '%${_escapeLikePattern(query)}%';
        where.add("l.search_text LIKE ? ESCAPE '\\'");
        args.add(like);
      }
    }
    _appendQueueCommonFilters(
      where,
      args,
      request,
      filePathExpr: 'l.file_path',
      formatExpr: 'l.format',
      qualityExpr: 'NULL',
      bitDepthExpr: 'l.bit_depth',
      artistExpr: 'l.artist_name',
      albumArtistExpr: 'l.album_artist',
      releaseDateExpr: 'l.release_date',
      genreExpr: 'l.genre',
      trackNumberExpr: 'l.track_number',
      discNumberExpr: 'l.disc_number',
      isrcExpr: 'l.isrc',
      labelExpr: 'l.label',
      hasLyricsExpr: 'l.has_lyrics',
      lyricsKnownExpr:
          'COALESCE(l.audio_metadata_scan_version, 0) >= $libraryLyricsMetadataScanVersion',
      hasReplayGainExpr: 'l.has_replaygain',
    );
  }

  void _appendAlbumCompletenessFilter(
    List<String> where,
    QueueLibraryDbQuery request, {
    required String albumKey,
    required bool hasJoin,
  }) {
    if (!isAlbumCompletenessFilter(request.metadata)) return;
    final status = request.metadata == incompleteAlbumFilter
        ? 'incomplete'
        : 'unknown';
    if (hasJoin) {
      where.add("ac.album_completeness = '$status'");
      return;
    }
    final assessment = albumCompletenessSql(
      albumInventorySql(
        includeLocal: request.includeLocal,
        shadowSnapshot: shadowSnapshot,
      ),
    );
    where.add(
      "$albumKey IN (SELECT album_key FROM ($assessment) WHERE album_completeness = '$status')",
    );
  }

  void _appendQueueCommonFilters(
    List<String> where,
    List<Object?> args,
    QueueLibraryDbQuery request, {
    required String filePathExpr,
    required String? formatExpr,
    required String qualityExpr,
    required String bitDepthExpr,
    required String artistExpr,
    required String albumArtistExpr,
    required String releaseDateExpr,
    required String genreExpr,
    required String trackNumberExpr,
    required String discNumberExpr,
    required String isrcExpr,
    required String labelExpr,
    required String hasLyricsExpr,
    required String lyricsKnownExpr,
    required String hasReplayGainExpr,
  }) {
    if (request.excludeNetwork) {
      where.add("COALESCE($filePathExpr, '') NOT LIKE 'network://%'");
    }
    final quality = request.quality?.trim().toLowerCase();
    if (quality != null && quality.isNotEmpty) {
      final isHiRes =
          '(COALESCE($bitDepthExpr, 0) >= 24 OR LOWER(COALESCE($qualityExpr, \'\')) LIKE \'24%\')';
      final isCd =
          '(COALESCE($bitDepthExpr, 0) = 16 OR LOWER(COALESCE($qualityExpr, \'\')) LIKE \'16%\')';
      switch (quality) {
        case 'hires':
          where.add(isHiRes);
          break;
        case 'cd':
          where.add(isCd);
          break;
        case 'lossy':
          where.add('NOT ($isHiRes OR $isCd)');
          break;
      }
    }

    final format = request.format?.trim().toLowerCase();
    if (format != null && format.isNotEmpty) {
      final aliases = libraryFormatFilterAliases[format] ?? [format];
      final matches = <String>[];
      if (formatExpr != null) {
        matches.add(
          'LOWER(REPLACE(TRIM(COALESCE($formatExpr, \'\')), \'-\', \'_\')) '
          'IN (${List.filled(aliases.length, '?').join(', ')})',
        );
        args.addAll(aliases);
      }
      for (final alias in aliases) {
        matches.add("LOWER($filePathExpr) LIKE ? ESCAPE '\\'");
        args.add('%.${_escapeLikePattern(alias)}');
      }
      where.add('(${matches.join(' OR ')})');
    }

    final metadata = request.metadata?.trim();
    if (metadata == null || metadata.isEmpty) return;
    final hasArtist = 'TRIM(COALESCE($artistExpr, \'\')) != \'\'';
    final hasAlbumArtist = 'TRIM(COALESCE($albumArtistExpr, \'\')) != \'\'';
    final hasReleaseDate =
        'TRIM(COALESCE($releaseDateExpr, \'\')) GLOB \'*[0-9][0-9][0-9][0-9]*\'';
    final hasGenre = 'TRIM(COALESCE($genreExpr, \'\')) != \'\'';
    final hasTrackNumber = 'COALESCE($trackNumberExpr, 0) > 0';
    final hasDiscNumber = 'COALESCE($discNumberExpr, 0) > 0';
    final hasLabel = 'TRIM(COALESCE($labelExpr, \'\')) != \'\'';
    final normalizedIsrc =
        'REPLACE(REPLACE(UPPER(TRIM(COALESCE($isrcExpr, \'\'))), \'-\', \'\'), \' \', \'\')';
    final hasIncorrectIsrc =
        'TRIM(COALESCE($isrcExpr, \'\')) != \'\' AND LENGTH($normalizedIsrc) != 12';
    final isComplete =
        '($hasArtist AND $hasAlbumArtist AND $hasReleaseDate AND $hasGenre AND $hasTrackNumber AND $hasDiscNumber AND $hasLabel AND NOT ($hasIncorrectIsrc))';

    switch (metadata) {
      case 'complete':
        where.add(isComplete);
        break;
      case 'missing-any':
        where.add('NOT $isComplete');
        break;
      case 'missing-year':
        where.add('NOT ($hasReleaseDate)');
        break;
      case 'missing-genre':
        where.add('NOT ($hasGenre)');
        break;
      case 'missing-album-artist':
        where.add('NOT ($hasAlbumArtist)');
        break;
      case 'missing-track-number':
        where.add('NOT ($hasTrackNumber)');
        break;
      case 'missing-disc-number':
        where.add('NOT ($hasDiscNumber)');
        break;
      case 'missing-artist':
        where.add('NOT ($hasArtist)');
        break;
      case 'incorrect-isrc-format':
        where.add('($hasIncorrectIsrc)');
        break;
      case 'missing-isrc':
        where.add('TRIM(COALESCE($isrcExpr, \'\')) = \'\'');
        break;
      case 'missing-label':
        where.add('NOT ($hasLabel)');
        break;
      case 'missing-lyrics':
        // A default false value on legacy rows means "not scanned yet", not
        // "confirmed missing". Only show files whose lyrics probe completed.
        where.add(
          confirmedMissingLyricsSqlPredicate(
            hasLyricsExpr: hasLyricsExpr,
            lyricsKnownExpr: lyricsKnownExpr,
          ),
        );
        break;
      case 'has-replaygain':
        where.add('COALESCE($hasReplayGainExpr, 0) != 0');
        break;
      case 'missing-replaygain':
        // Include legacy rows without indexed ReplayGain as candidates until
        // a metadata refresh confirms their tags. Requiring a new scan version
        // hides the entire older collection before it has been rescanned.
        where.add(
          missingReplayGainSqlPredicate(hasReplayGainExpr: hasReplayGainExpr),
        );
        break;
    }
  }

  String _boundedQueuePart(
    String selectSql,
    QueueLibraryDbQuery request,
    List<Object?> args,
    List<_QueueOrderTerm> orderTerms, {
    required bool usesCursor,
  }) {
    final cursorPredicate = usesCursor
        ? _queueCursorPredicate(request.cursor, orderTerms, args)
        : '';
    final branchLimit = usesCursor
        ? request.limit
        : request.limit + request.offset;
    args.add(branchLimit);
    final branchOrder = orderTerms
        .where((term) => term.column != 'queue_source')
        .toList(growable: false);
    return '''
      SELECT * FROM (
        SELECT *
        FROM ($selectSql)
        ${cursorPredicate.isEmpty ? '' : 'WHERE $cursorPredicate'}
        ORDER BY ${_queueOrderBy(branchOrder)}
        LIMIT ?
      )
    ''';
  }

  /// Project non-null seek keys only for the active Songs column. Bind any
  /// SELECT parameters before the filters and cursor of this source.
  String _songOrderColumns(
    QueueLibraryDbQuery request,
    String? alias,
    List<Object?> args,
  ) {
    final mode = request.sortMode;
    String field(String name) => alias == null ? 'NULL' : '$alias.$name';
    if (mode.startsWith('duration-')) {
      final seconds = "COALESCE(${field('duration')}, 0)";
      return ', ($seconds <= 0) AS sort_unknown, $seconds AS sort_duration';
    }
    if (mode.startsWith('quality-')) {
      // Older downloads may only have a display label. Prefer measured
      // tags, then recover the common leading bit-depth and bitrate labels.
      final legacyDepth = alias == 'h'
          ? "CASE WHEN LOWER(TRIM(h.quality)) GLOB '[0-9][0-9][- ]bit*' "
                "THEN CAST(h.quality AS INTEGER) END"
          : 'NULL';
      final legacyBitrate = alias == 'h'
          ? "CASE WHEN h.quality LIKE '%kbps' AND h.quality NOT LIKE '%bit%' "
                "THEN CAST(h.quality AS INTEGER) END"
          : 'NULL';
      final depth =
          "COALESCE(NULLIF(${field('bit_depth')}, 0), $legacyDepth, 0)";
      final rate = "COALESCE(${field('sample_rate')}, 0)";
      final bitrate =
          "COALESCE(NULLIF(${field('bitrate')}, 0), $legacyBitrate, 0)";
      // With no bit depth, rank encoded files by bitrate before sample rate.
      return '''
        , ($depth <= 0 AND $rate <= 0 AND $bitrate <= 0) AS sort_unknown,
          $depth AS sort_depth,
          CASE WHEN $depth > 0 THEN $rate ELSE $bitrate END AS sort_resolution,
          CASE WHEN $depth > 0 THEN $bitrate ELSE $rate END AS sort_detail
      ''';
    }
    if (!mode.startsWith('favorite-')) return '';
    if (alias == null || request.favoriteKeysJson == '[]') {
      return ', 1 AS sort_favorite';
    }
    // Match UnifiedLibraryItem.collectionKey, including offline copies.
    final fallback = alias == 'l'
        ? "'local:' || l.id"
        : '''CASE WHEN h.origin_file_path IS NOT NULL
                    AND h.service IN ('Network offline', 'Mornye Link')
                  THEN 'local:' || COALESCE(h.spotify_id, h.id)
                  ELSE COALESCE(NULLIF(TRIM(h.service), ''), 'builtin') || ':' || h.id
             END''';
    args.add(request.favoriteKeysJson);
    return '''
      , (CASE WHEN TRIM(COALESCE($alias.isrc, '')) <> ''
              THEN 'isrc:' || UPPER(TRIM($alias.isrc))
              ELSE $fallback END
         NOT IN (SELECT value FROM json_each(?))) AS sort_favorite
    ''';
  }

  String _sizeJoin(String sortMode, String schema, String alias) =>
      isLibrarySizeSort(sortMode)
      ? 'LEFT JOIN $schema.track_file_sizes file_sizes ON file_sizes.item_id = $alias.id'
      : '';

  String _trackSizeColumns(String sortMode) => isLibrarySizeSort(sortMode)
      ? ', file_sizes.size_bytes AS file_size_bytes, '
            '(file_sizes.size_bytes IS NULL) AS sort_size_unknown, '
            'COALESCE(file_sizes.size_bytes, 0) AS sort_size'
      : '';

  /// Disc and track numbers as non-null sort keys for the album-order
  /// sorts, so an album's songs stay in track order and the keyset cursor
  /// keeps working. A missing track number, saved as 0 or NULL, sorts after
  /// the numbered tracks.
  String _albumOrderColumns(String sortMode, String alias) =>
      isAlbumOrderSort(sortMode)
      ? ', CASE WHEN $alias.disc_number > 0 THEN $alias.disc_number '
            'ELSE 0 END AS sort_disc, '
            'CASE WHEN $alias.track_number > 0 THEN $alias.track_number '
            'ELSE 999 END AS sort_track_number'
      : '';

  String _albumSizeColumns(String sortMode) => isLibrarySizeSort(sortMode)
      ? ', (COUNT(file_sizes.size_bytes) < COUNT(*)) AS sort_size_unknown, '
            'COALESCE(SUM(file_sizes.size_bytes), 0) AS sort_size'
      : '';

  String _releaseSortColumn(
    String sortMode,
    String alias, {
    bool album = false,
  }) {
    if (_isReleaseSort(sortMode)) {
      // Undated items sort after every dated one in both directions: the
      // newest-first run ends on '', the oldest-first run on a date no real
      // release can reach.
      final unknown = sortMode == 'release-oldest' ? "'9999-12-31'" : "''";
      return album
          ? "COALESCE(MAX(NULLIF(TRIM($alias.release_date), '')), $unknown) "
                'AS sort_release'
          : "COALESCE(NULLIF(TRIM($alias.sort_release), ''), $unknown) "
                'AS sort_release';
    }
    if (sortMode != 'year-asc' && sortMode != 'year-desc') {
      return album
          ? "COALESCE(MAX($alias.release_date), '') AS sort_release"
          : '$alias.sort_release';
    }
    final date = 'TRIM($alias.release_date)';
    final year = 'SUBSTR($date, 1, 4)';
    final value =
        '''CASE
      WHEN $year GLOB '[0-9][0-9][0-9][0-9]'
        AND CAST($year AS INTEGER) > 0
        AND (LENGTH($date) = 4 OR SUBSTR($date, 5, 1) = '-')
      THEN CAST($year AS INTEGER) END''';
    // Both sentinels put undated items after every valid four-digit year.
    final unknown = sortMode == 'year-asc' ? 10000 : 0;
    return 'COALESCE(${album ? 'MAX($value)' : value}, $unknown) AS sort_release';
  }

  /// Leading sort terms, then [nameColumn], the source and [keyColumn] as the
  /// unique tie-breakers that keyset cursors seek on. A [songs] list keeps
  /// each album together in track order under an album-order sort.
  List<_QueueOrderTerm> _queueOrderTerms(
    String sortMode,
    String nameColumn,
    String keyColumn, {
    bool songs = false,
  }) {
    final name = _QueueOrderTerm(nameColumn);
    final albumOrder = songs && isAlbumOrderSort(sortMode);
    final inTrackOrder = [
      if (albumOrder) ...const [
        _QueueOrderTerm('sort_disc'),
        _QueueOrderTerm('sort_track_number'),
      ],
      name,
    ];
    final inAlbumOrder = [
      if (albumOrder) const _QueueOrderTerm('sort_album'),
      ...inTrackOrder,
    ];
    return [
      ...switch (sortMode) {
        'duration-asc' || 'duration-desc' when songs => [
          const _QueueOrderTerm('sort_unknown'),
          _QueueOrderTerm(
            'sort_duration',
            descending: sortMode == 'duration-desc',
          ),
          name,
        ],
        'quality-asc' || 'quality-desc' when songs => [
          const _QueueOrderTerm('sort_unknown'),
          for (final column in ['sort_depth', 'sort_resolution', 'sort_detail'])
            _QueueOrderTerm(column, descending: sortMode == 'quality-desc'),
          name,
        ],
        'favorite-asc' || 'favorite-desc' when songs => [
          _QueueOrderTerm(
            'sort_favorite',
            descending: sortMode == 'favorite-desc',
          ),
          name,
        ],
        'size-asc' || 'size-desc' => [
          const _QueueOrderTerm('sort_size_unknown'),
          _QueueOrderTerm('sort_size', descending: sortMode == 'size-desc'),
          name,
        ],
        'a-z' || 'z-a' => [
          _QueueOrderTerm(nameColumn, descending: sortMode == 'z-a'),
          _QueueOrderTerm('sort_artist', descending: sortMode == 'z-a'),
        ],
        'oldest' => [const _QueueOrderTerm('sort_added'), name],
        'artist-asc' || 'artist-desc' => [
          _QueueOrderTerm('sort_artist', descending: sortMode == 'artist-desc'),
          ...inAlbumOrder,
        ],
        'album-asc' || 'album-desc' => [
          _QueueOrderTerm('sort_album', descending: sortMode == 'album-desc'),
          ...inTrackOrder,
        ],
        'year-asc' || 'year-desc' || 'release-oldest' || 'release-newest' => [
          _QueueOrderTerm(
            'sort_release',
            descending: sortMode == 'release-newest' || sortMode == 'year-desc',
          ),
          ...inAlbumOrder,
        ],
        'genre-asc' || 'genre-desc' => [
          _QueueOrderTerm('sort_genre', descending: sortMode == 'genre-desc'),
          name,
        ],
        _ => [const _QueueOrderTerm('sort_added', descending: true), name],
      },
      const _QueueOrderTerm('queue_source'),
      _QueueOrderTerm(keyColumn),
    ];
  }

  String _queueOrderBy(List<_QueueOrderTerm> terms) => terms
      .map((term) => '${term.column} ${term.descending ? 'DESC' : 'ASC'}')
      .join(', ');

  String _queueCursorPredicate(
    QueueLibraryDbCursor? cursor,
    List<_QueueOrderTerm> terms,
    List<Object?> args,
  ) {
    if (cursor == null || cursor.values.length != terms.length) return '';
    final clauses = <String>[];
    final first = terms.first;
    final coarseOperator = first.descending ? '<=' : '>=';
    args.add(cursor.values.first);
    for (var i = 0; i < terms.length; i++) {
      final comparisons = <String>[];
      for (var j = 0; j < i; j++) {
        comparisons.add('${terms[j].column} = ?');
        args.add(cursor.values[j]);
      }
      comparisons.add(
        '${terms[i].column} ${terms[i].descending ? '<' : '>'} ?',
      );
      args.add(cursor.values[i]);
      clauses.add('(${comparisons.join(' AND ')})');
    }
    return '(${first.column} $coarseOperator ?) AND (${clauses.join(' OR ')})';
  }

  QueueLibraryDbCursor? _queueCursorFromRow(
    Map<String, dynamic>? row,
    List<_QueueOrderTerm> terms,
  ) {
    if (row == null) return null;
    final values = <Object>[];
    for (final term in terms) {
      final value = row[term.column];
      if (value is! Object) return null;
      values.add(value);
    }
    return QueueLibraryDbCursor(List<Object>.unmodifiable(values));
  }

  Map<String, dynamic> _queueTrackRowToJson(Map<String, dynamic> row) {
    final source = row['queue_source'] as String? ?? '';
    final item = <String, dynamic>{
      'id': row['id'],
      'trackName': row['track_name'],
      'artistName': row['artist_name'],
      'albumName': row['album_name'],
      'albumArtist': row['album_artist'],
      'filePath': row['file_path'],
      'fileSize': row['file_size_bytes'],
      'isrc': row['isrc'],
      'trackNumber': row['track_number'],
      'totalTracks': row['total_tracks'],
      'discNumber': row['disc_number'],
      'totalDiscs': row['total_discs'],
      'duration': row['duration'],
      'releaseDate': row['release_date'],
      'bitDepth': row['bit_depth'],
      'sampleRate': row['sample_rate'],
      'bitrate': row['bitrate'],
      'format': row['format'],
      'hasReplayGain':
          row['has_replaygain'] == 1 || row['has_replaygain'] == true,
      'genre': row['genre'],
      'composer': row['composer'],
      'label': row['label'],
      'copyright': row['copyright'],
      if (source == 'local') ...{
        'coverPath': row['cover_path'],
        'scannedAt': row['scanned_at'],
        'fileModTime': row['file_mod_time'],
      } else ...{
        'coverUrl': row['cover_url'],
        'originFilePath': row['origin_file_path'],
        'originAvailable': row['origin_available'] == 1,
        'storageMode': row['storage_mode'],
        'downloadTreeUri': row['download_tree_uri'],
        'safRelativeDir': row['saf_relative_dir'],
        'safFileName': row['saf_file_name'],
        'safRepaired': row['saf_repaired'] == 1 || row['saf_repaired'] == true,
        'service': row['service'],
        'downloadedAt': row['downloaded_at'],
        'spotifyId': row['spotify_id'],
        'quality': row['quality'],
        'replayGainMetadataScanVersion':
            row['replaygain_metadata_scan_version'] ?? 0,
      },
    };
    return {'source': source, 'item': item};
  }
}
