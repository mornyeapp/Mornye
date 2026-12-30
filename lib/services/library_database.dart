import 'dart:collection' show UnmodifiableSetView;

import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:sqflite/sqflite.dart';
import 'package:path/path.dart';
import 'package:mornye/utils/logger.dart';
import 'package:mornye/utils/audio_format_utils.dart';
import 'package:mornye/utils/file_access.dart';
import 'package:mornye/services/album_completeness.dart';
import 'package:mornye/services/history_database.dart';
import 'package:mornye/services/library_queue_store.dart';
import 'package:mornye/services/library_file_sizes.dart';
import 'package:mornye/services/library_cleanup.dart';
import 'package:mornye/services/library_search.dart';
import 'package:mornye/services/library_lyrics_search.dart';
import 'package:mornye/models/library_database_models.dart';
import 'package:mornye/services/library_duplicates.dart';
import 'package:mornye/services/network_storage_service.dart';
import 'package:mornye/services/library_ingestion_store.dart';
import 'package:mornye/services/library_native_adapter.dart';
import 'package:mornye/services/library_row_mapper.dart';
import 'package:mornye/services/library_schema.dart';
import 'package:mornye/services/library_android_covers.dart';
import 'package:mornye/services/platform_bridge.dart';
import 'package:mornye/services/sqlite_helpers.dart' as sqlite;

export 'package:mornye/models/library_database_models.dart';

export 'library_queue_store.dart'
    show confirmedMissingLyricsSqlPredicate, missingReplayGainSqlPredicate;

final _log = AppLogger('LibraryDatabase');

class LibraryDatabase {
  static final LibraryDatabase instance = LibraryDatabase._init();
  // The FTS table is a derived, optional index and is initialized lazily after
  // the existing schema migration, so it does not require a user_version bump.
  static const int schemaVersion = LibrarySchema.version;
  static const String legacySourceId = LocalLibraryItem.legacySourceId;
  static const String visibleLibraryView = LibrarySchema.visibleView;
  static const String lookupSummaryTable = LibrarySchema.lookupSummaryTable;
  // v4 records ReplayGain availability; older rows rescan once.
  static const int audioMetadataScanVersion = libraryAudioMetadataScanVersion;

  /// First scan version whose rows record lyrics availability (v3).
  static const int lyricsMetadataScanVersion = libraryLyricsMetadataScanVersion;
  static final sqlite.SingleFlightInitializer<Database> _database =
      sqlite.SingleFlightInitializer<Database>();
  bool _historyAttached = false;
  LibraryFileSizes? _fileSizes;
  late final LibraryIngestionStore _ingestion = LibraryIngestionStore(
    openDatabase: () => database,
    ensureHistoryAttached: _ensureHistoryAttached,
  );
  // null means this database connection has not attempted FTS setup yet.
  // false is a completed capability/setup result and must not be retried.
  bool? _searchFtsAvailable;
  final _shadow = sqlite.LibraryShadowSnapshot();
  ({Database db, String stamp, LocalLibraryLookupIndex index})? _lookupIndex;
  ({Database db, Future<void> done})? _attaching;
  final Database? _databaseOverride;

  LibraryDatabase._init() : _databaseOverride = null;

  /// Keeps integration fixtures on a private connection while exercising the
  /// same summary, search and browse routes as the application.
  @visibleForTesting
  LibraryDatabase.withDatabase(
    Database database, {
    bool historyAttached = false,
    bool searchFtsAvailable = false,
  }) : _databaseOverride = database {
    _historyAttached = historyAttached;
    _searchFtsAvailable = searchFtsAvailable;
  }

  Future<Database> get database {
    final override = _databaseOverride;
    if (override != null) return Future.value(override);
    return _database.getOrCreate(() async {
      final db = await sqlite.openAppDatabase(
        'local_library.db',
        version: schemaVersion,
        onCreate: (db, version) async {
          _searchFtsAvailable = await LibrarySchema.create(db, version);
        },
        onUpgrade: LibrarySchema.upgrade,
        onOpen: (db) async {
          await LibrarySchema.onOpen(db);
          await migrateAndroidLibraryCovers(db);
        },
      );
      // Library upserts use INSERT OR REPLACE. Recursive triggers ensure the
      // implicit delete also decrements materialized lookup ref-counts.
      await db.execute('PRAGMA recursive_triggers = ON');
      // onCreate normally initializes this derived index. Retry once after
      // opening an existing database in case an earlier setup was
      // interrupted; unsupported SQLite builds remain on the LIKE fallback.
      _searchFtsAvailable ??= await LibrarySchema.createSearchFts(db);
      sqlite.returnFreePagesLater(db);
      return db;
    });
  }

  bool get searchFtsAvailable => _searchFtsAvailable ?? false;

  Future<Map<String, Map<String, dynamic>>> readNetworkScanRows(
    String sourceId,
    List<String> paths,
  ) => _ingestion.readNetworkScanRows(sourceId, paths);

  /// Keeps native scan output native through parsing, indexing and the atomic
  /// source swap. The stream implementation remains the desktop/test adapter.
  Future<({int inserted, int skipped})> replaceSourceScanFile(
    String sourceId,
    LibraryScanNDJSONFile scan, {
    bool firstScan = false,
    required String requestId,
    required bool Function() isCancelled,
  }) => _ingestion.replaceSourceScanFile(
    sourceId,
    scan,
    firstScan: firstScan,
    requestId: requestId,
    isCancelled: isCancelled,
  );

  /// Exports timestamps directly from the DB on the worker. Android's adapter
  /// backfills zero SAF timestamps in bounded ContentResolver batches first.
  Future<String> writeNativeFileModTimesSnapshot(
    String sourceId, {
    required String requestId,
    required bool Function() isCancelled,
  }) async {
    return LibraryNativeAdapter(await database).writeFileModTimesSnapshot(
      sourceId,
      requestId: requestId,
      isCancelled: isCancelled,
    );
  }

  /// Native folder scanning and delta ingestion share one operation, so delta
  /// track maps never return to Flutter. SAF traversal stays in its OS adapter.
  Future<Map<String, dynamic>> scanIncrementalNative(
    String sourceId,
    String folderPath,
    String snapshotPath, {
    required bool isSaf,
    required String requestId,
    required bool Function() isCancelled,
  }) => _ingestion.scanIncrementalNative(
    sourceId,
    folderPath,
    snapshotPath,
    isSaf: isSaf,
    requestId: requestId,
    isCancelled: isCancelled,
  );

  Future<List<LibrarySearchHit>> searchLibrary({
    required String query,
    required LibrarySearchKind kind,
    required bool includeLocal,
    String? source,
    String? sourceId,
    int limit = 40,
    int offset = 0,
    bool typosOnly = false,
    bool Function()? isCancelled,
  }) async {
    final db = await database;
    await _ensureHistoryAttached(db);
    // The row check runs only on the matching rows, so a search after a
    // write keeps it rather than wait for a snapshot build.
    return _shadowRead(
      db,
      includeLocal,
      (snapshot) =>
          LibrarySearchStore(
            db,
            historyFts: HistoryDatabase.instance.searchFtsAvailable,
            localFts: searchFtsAvailable,
            shadowSnapshot: snapshot,
          ).search(
            query: query,
            kind: kind,
            includeLocal: includeLocal,
            source: source,
            sourceId: sourceId,
            limit: limit,
            offset: offset,
            typosOnly: typosOnly,
            isCancelled: isCancelled,
          ),
      rebuild: false,
    );
  }

  /// The library connection with download history attached as history_db.
  Future<Database> openWithHistory() async {
    final db = await database;
    await _ensureHistoryAttached(db);
    return db;
  }

  Future<void> invalidateLyricsSearch(String path) async {
    final db = await openWithHistory();
    await LibraryLyricsSearchStore.invalidateStored(db, path);
  }

  /// [includeLocal] reads scanned rows, which the shadow snapshot serves.
  /// [rebuild] false keeps the row check while the snapshot is stale.
  Future<T> _shadowRead<T>(
    Database db,
    bool includeLocal,
    Future<T> Function(bool snapshot) read, {
    bool rebuild = true,
  }) => includeLocal ? _shadow.read(db, read, rebuild: rebuild) : read(false);

  Future<void> _ensureHistoryAttached(Database db) {
    if (_historyAttached) return Future.value();
    // Reads that start together share one attach; a failed one runs again.
    final running = _attaching;
    if (running != null && identical(running.db, db)) return running.done;
    final done = _attachHistory(db).whenComplete(() {
      if (identical(_attaching?.db, db)) _attaching = null;
    });
    _attaching = (db: db, done: done);
    return done;
  }

  Future<void> _attachHistory(Database db) async {
    await HistoryDatabase.instance.database;
    final dbPath = await sqlite.appDatabaseDirectory();
    final historyPath = join(dbPath.path, 'history.db');
    try {
      await db.execute('ATTACH DATABASE ? AS history_db', [historyPath]);
    } catch (e) {
      final message = e.toString().toLowerCase();
      if (!message.contains('already in use') &&
          !message.contains('already exists')) {
        rethrow;
      }
    }
    // From here every write transaction on this connection locks history.db.
    sqlite.joinWriterQueue(db, sqlite.historyWriterQueue);
    _historyAttached = true;
  }

  void _putPathKeysInBatch(Batch batch, String id, String? filePath) =>
      sqlite.putPathKeysInBatch(batch, 'library_path_keys', id, filePath);

  static String normalizeLookupText(String? value) =>
      sqlite.normalizeLookupText(value);

  static String matchKeyFor(String trackName, String artistName) {
    return '${normalizeLookupText(trackName)}|${normalizeLookupText(artistName)}';
  }

  static String albumKeyFor(
    String albumName,
    String? albumArtist,
    String artistName,
  ) {
    return sqlite.libraryAlbumKey(albumName, albumArtist, artistName);
  }

  /// Removes rows from one source whose normalized path keys already exist in
  /// download History, without materializing either database's paths in Dart.
  Future<int> deleteDownloadedRowsForSource(String sourceId) =>
      _ingestion.deleteDownloadedRowsForSource(sourceId);

  /// Upserts incremental scan rows after filtering them through the attached
  /// History path-key index. This keeps the hot incremental path independent
  /// of total History size.
  Future<({int upserted, int skipped})> upsertBatchExcludingHistory(
    List<Map<String, dynamic>> items, {
    required String sourceId,
  }) => _ingestion.upsertBatchExcludingHistory(items, sourceId: sourceId);

  /// Retains the original of a NAS download before History moves to its local
  /// copy. Unlike a scan import this must keep the currently shadowed row.
  Future<void> retainOfflineOrigin(
    LocalLibraryItem item,
    String sourceId,
  ) async {
    final db = await database;
    await db.transaction((txn) async {
      final batch = txn.batch();
      batch.insert(
        'library',
        LibraryRowMapper.encode(item.toJson(), sourceId: sourceId),
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
      sqlite.putPathKeysInBatch(
        batch,
        'library_path_keys',
        item.id,
        item.filePath,
      );
      await batch.commit(noResult: true);
    });
  }

  Future<List<LocalLibrarySource>> getSources() async {
    final db = await database;
    // Counting source_id stays inside its index and reads no song rows.
    final rows = await db.rawQuery('''
      SELECT s.*, COUNT(l.source_id) AS track_count
      FROM library_sources s
      LEFT JOIN library l ON l.source_id = s.id
      GROUP BY s.id
      HAVING s.path != 'legacy://local-library' OR COUNT(l.source_id) > 0
      ORDER BY s.is_removable, LOWER(s.display_name), LOWER(s.path)
    ''');
    return rows.map(_sourceFromRow).toList(growable: false);
  }

  Future<LocalLibrarySource?> getSourceByPath(String path) async {
    final db = await database;
    final rows = await db.rawQuery(
      '''
      SELECT s.*, COUNT(l.source_id) AS track_count
      FROM library_sources s
      LEFT JOIN library l ON l.source_id = s.id
      WHERE s.path = ?
      GROUP BY s.id
      LIMIT 1
      ''',
      [path],
    );
    return rows.isEmpty ? null : _sourceFromRow(rows.first);
  }

  LocalLibrarySource _sourceFromRow(Map<String, Object?> row) {
    DateTime? parseDate(Object? value) =>
        value is String ? DateTime.tryParse(value) : null;
    return LocalLibrarySource(
      id: row['id'] as String,
      path: row['path'] as String,
      displayName: row['display_name'] as String,
      bookmark: row['bookmark'] as String?,
      volumeId: row['volume_id'] as String?,
      isRemovable: (row['is_removable'] as num?)?.toInt() == 1,
      enabled: (row['enabled'] as num?)?.toInt() != 0,
      available: (row['available'] as num?)?.toInt() != 0,
      trackCount: (row['track_count'] as num?)?.toInt() ?? 0,
      lastScannedAt: parseDate(row['last_scanned_at']),
      lastSeenAt: parseDate(row['last_seen_at']),
      lastScanError: row['last_scan_error'] as String?,
    );
  }

  Future<void> upsertSource(LocalLibrarySource source) async {
    final db = await database;
    final values = <String, Object?>{
      'path': source.path,
      'display_name': source.displayName,
      'bookmark': source.bookmark,
      'volume_id': source.volumeId,
      'is_removable': source.isRemovable ? 1 : 0,
      'enabled': source.enabled ? 1 : 0,
      'available': source.available ? 1 : 0,
      'last_scanned_at': source.lastScannedAt?.toIso8601String(),
      'last_seen_at': source.lastSeenAt?.toIso8601String(),
      'last_scan_error': source.lastScanError,
    };
    final updated = await db.update(
      'library_sources',
      values,
      where: 'id = ?',
      whereArgs: [source.id],
    );
    if (updated == 0) {
      await db.insert('library_sources', {'id': source.id, ...values});
    }
  }

  Future<void> updateSourceState(
    String sourceId, {
    bool? enabled,
    bool? available,
    DateTime? lastScannedAt,
    DateTime? lastSeenAt,
    String? lastScanError,
    bool clearLastScanError = false,
  }) async {
    final values = <String, Object?>{};
    if (enabled != null) values['enabled'] = enabled ? 1 : 0;
    if (available != null) values['available'] = available ? 1 : 0;
    if (lastScannedAt != null) {
      values['last_scanned_at'] = lastScannedAt.toIso8601String();
    }
    if (lastSeenAt != null) {
      values['last_seen_at'] = lastSeenAt.toIso8601String();
    }
    if (lastScanError != null || clearLastScanError) {
      values['last_scan_error'] = clearLastScanError ? null : lastScanError;
    }
    if (values.isEmpty) return;
    final db = await database;
    await db.update(
      'library_sources',
      values,
      where: 'id = ?',
      whereArgs: [sourceId],
    );
  }

  Future<void> migrateLegacySource({
    required String path,
    required String displayName,
    String? bookmark,
    String? volumeId,
    bool isRemovable = false,
    bool available = true,
    DateTime? lastScannedAt,
  }) async {
    if (path.trim().isEmpty) return;
    final db = await database;
    await persistLegacyLibrarySource(
      db,
      LocalLibrarySource(
        id: legacySourceId,
        path: path,
        displayName: displayName,
        bookmark: bookmark,
        volumeId: volumeId,
        isRemovable: isRemovable,
        available: available,
        lastScannedAt: lastScannedAt,
        lastSeenAt: available ? DateTime.now() : null,
      ),
    );
  }

  Future<void> removeSource(String sourceId) async {
    final db = await database;
    await sqlite.transactionWithBusyRetry(db, (txn) async {
      await txn.rawDelete(
        'DELETE FROM library_path_keys WHERE item_id IN '
        '(SELECT id FROM library WHERE source_id = ?)',
        [sourceId],
      );
      await txn.delete(
        'library',
        where: 'source_id = ?',
        whereArgs: [sourceId],
      );
      if (sourceId == legacySourceId) {
        await txn.update(
          'library_sources',
          {
            'path': 'legacy://local-library',
            'display_name': 'Music',
            'bookmark': null,
            'volume_id': null,
            'is_removable': 0,
            'enabled': 1,
            'available': 1,
            'last_scanned_at': null,
            'last_seen_at': null,
            'last_scan_error': null,
          },
          where: 'id = ?',
          whereArgs: [sourceId],
        );
      } else {
        await txn.delete(
          'library_sources',
          where: 'id = ?',
          whereArgs: [sourceId],
        );
      }
    });
  }

  String _orderByForSort(LocalLibrarySortMode sortMode) {
    return switch (sortMode) {
      LocalLibrarySortMode.title =>
        'track_name_norm, artist_name_norm, album_name_norm, disc_number, track_number',
      LocalLibrarySortMode.artist =>
        'artist_name_norm, album_name_norm, disc_number, track_number, track_name_norm',
      LocalLibrarySortMode.latest =>
        'scanned_at DESC, album_artist_norm, album_name_norm, disc_number, track_number',
      LocalLibrarySortMode.quality =>
        'COALESCE(bit_depth, 0) DESC, COALESCE(sample_rate, 0) DESC, COALESCE(bitrate, 0) DESC, album_artist_norm, album_name_norm, disc_number, track_number',
      LocalLibrarySortMode.album =>
        'album_artist_norm, album_name_norm, COALESCE(disc_number, 0), COALESCE(track_number, 0), track_name_norm',
    };
  }

  Future<List<Map<String, dynamic>>> getQueueTrackPage(
    QueueLibraryDbQuery request,
  ) async {
    return (await getQueueTrackPageResult(request)).rows;
  }

  /// [files] reads file sizes or dates first when it sorts by them.
  Future<T> _queueRead<T>(
    Future<T> Function(LibraryQueueStore store) read, {
    required bool includeLocal,
    QueueLibraryDbQuery? files,
    bool rebuild = true,
  }) async {
    final db = await database;
    await _ensureHistoryAttached(db);
    if (files != null && isLibraryModifiedSort(files.sortMode)) {
      // The scan already keeps the dates of its own files.
      if (files.source != 'local') {
        await (_fileSizes ??= LibraryFileSizes(db)).refreshDownloadDates();
      }
    } else if (files != null && isLibrarySizeSort(files.sortMode)) {
      await (_fileSizes ??= LibraryFileSizes(db)).refresh(
        includeLocal: files.includeLocal && files.source != 'downloaded',
        includeHistory: files.source != 'local',
      );
    }
    return _shadowRead(
      db,
      includeLocal,
      (snapshot) => read(
        LibraryQueueStore(
          db,
          historyFts: HistoryDatabase.instance.searchFtsAvailable,
          localFts: searchFtsAvailable,
          shadowSnapshot: snapshot,
        ),
      ),
      rebuild: rebuild,
    );
  }

  /// After a write a page keeps the row check, at its old cost, rather than
  /// wait for a snapshot build. An album completeness filter assesses every
  /// album, so it builds one.
  Future<QueueLibraryDbPage> getQueueTrackPageResult(
    QueueLibraryDbQuery request,
  ) => _queueRead(
    (store) => store.trackPage(request),
    includeLocal: request.includeLocal,
    files: request,
    rebuild: isAlbumCompletenessFilter(request.metadata),
  );

  /// Reads the playable rows in Songs order, without paging limits.
  /// A shadow snapshot retry may decode the same row again.
  Future<List<T>> readPlaybackTracks<T extends Object>(
    QueueLibraryDbQuery request,
    T Function(Map<String, Object?> row) decode, {
    bool Function()? isCancelled,
  }) => _queueRead(
    (store) => store.playbackTracks(request, decode, isCancelled: isCancelled),
    includeLocal: request.includeLocal,
    files: request,
    rebuild: isAlbumCompletenessFilter(request.metadata),
  );

  Future<QueueLibraryCounts> getQueueCounts(QueueLibraryDbQuery request) =>
      _queueRead(
        (store) => store.counts(request),
        includeLocal: request.includeLocal,
      );

  /// Visible songs in an enabled folder, including downloads stored there.
  Future<LibraryFolderCounts> getFolderCounts(String sourceId, String path) =>
      _queueRead(
        (store) => store.folderCounts(sourceId, path),
        includeLocal: true,
      );

  /// Ids, paths and covers of every Library song, for the Folders index.
  Future<List<Map<String, Object?>>> getDirectoryEntries({
    required bool includeLocal,
  }) => _queueRead(
    (store) => store.directoryEntries(includeLocal: includeLocal),
    includeLocal: includeLocal,
  );

  Future<List<Map<String, Object?>>> getSongFiles() =>
      _queueRead((store) => store.songFiles(), includeLocal: true);

  /// One page of the downloaded ('downloaded') or scanned ('local') songs'
  /// metadata by id after [afterId], for the Home mixes.
  Future<List<Map<String, Object?>>> getMixSongPage({
    required String source,
    String? afterId,
    required int limit,
  }) => _queueRead(
    (store) => store.mixSongs(source: source, afterId: afterId, limit: limit),
    includeLocal: source == 'local',
  );

  /// See [LibraryQueueStore.systemSearchSongs].
  Future<List<Map<String, Object?>>> getSystemSearchSongs({
    required String source,
    String? afterId,
    required int limit,
  }) => _queueRead(
    (store) =>
        store.systemSearchSongs(source: source, afterId: afterId, limit: limit),
    includeLocal: source == 'local',
  );

  /// See [LibraryQueueStore.songsStamp].
  Future<String> getSongsStamp({required bool includeLocal}) => _queueRead(
    (store) => store.songsStamp(includeLocal: includeLocal),
    includeLocal: includeLocal,
    rebuild: false,
  );

  @visibleForTesting
  Future<List<Map<String, dynamic>>> getQueueAlbumPage(
    QueueLibraryDbQuery request,
  ) async {
    return (await getQueueAlbumPageResult(request)).rows;
  }

  Future<QueueLibraryDbPage> getQueueAlbumPageResult(
    QueueLibraryDbQuery request,
  ) => _queueRead(
    (store) => store.albumPage(request),
    includeLocal: request.includeLocal,
    files: request,
  );

  /// Album artists across downloaded and scanned music, excluding duplicate paths.
  Future<List<Map<String, dynamic>>> getQueueArtistPage(
    QueueLibraryDbQuery request,
  ) => _queueRead(
    (store) => store.artistPage(request),
    includeLocal: request.includeLocal,
  );

  /// Each spelling of each genre across downloaded and scanned music, with
  /// its song count and a cover; see [LibraryQueueStore.genreSpellings].
  Future<List<Map<String, Object?>>> getGenreSpellings({
    required bool includeLocal,
  }) => _queueRead(
    (store) => store.genreSpellings(includeLocal: includeLocal),
    includeLocal: includeLocal,
  );

  /// The genre tags of the Library songs with [matchKeys]; see
  /// [LibraryQueueStore.genresOfSongs].
  Future<List<Map<String, Object?>>> getGenresOfSongs(
    List<String> matchKeys, {
    required bool includeLocal,
  }) => _queueRead(
    (store) => store.genresOfSongs(matchKeys, includeLocal: includeLocal),
    includeLocal: includeLocal,
  );

  /// The release date, format and resolution of the Library songs with
  /// [matchKeys]; see [LibraryQueueStore.detailsOfSongs].
  Future<List<Map<String, Object?>>> getDetailsOfSongs(
    List<String> matchKeys, {
    required bool includeLocal,
  }) => _queueRead(
    (store) => store.detailsOfSongs(matchKeys, includeLocal: includeLocal),
    includeLocal: includeLocal,
  );

  /// Genre, release date, format, bit depth and sample rate of each song
  /// among [matchKeys] in a single pass; see
  /// [LibraryQueueStore.genresAndDetailsOfSongs].
  Future<List<Map<String, Object?>>> getGenresAndDetailsOfSongs(
    List<String> matchKeys, {
    required bool includeLocal,
  }) => _queueRead(
    (store) =>
        store.genresAndDetailsOfSongs(matchKeys, includeLocal: includeLocal),
    includeLocal: includeLocal,
  );

  Future<List<Map<String, dynamic>>> getQueueLocalAlbumTracks(
    String albumName,
    String artistName,
  ) async {
    final db = await database;
    final rows = await db.query(
      visibleLibraryView,
      where:
          "LOWER(album_name) = ? AND LOWER(COALESCE(NULLIF(album_artist, ''), artist_name)) = ?",
      whereArgs: [albumName.toLowerCase(), artistName.toLowerCase()],
      orderBy:
          'COALESCE(disc_number, 0), COALESCE(track_number, 0), track_name',
    );
    return rows.map(LibraryRowMapper.decode).toList(growable: false);
  }

  /// How complete one album is, by the rules of the Incomplete albums filter.
  /// Null when it has no songs.
  Future<AlbumCompleteness?> getAlbumCompleteness(
    String albumKey, {
    required bool includeLocal,
  }) async {
    final db = await openWithHistory();
    final inventory = albumInventorySql(includeLocal: includeLocal);
    final rows = await db.rawQuery(
      albumCompletenessSql(
        'SELECT * FROM ($inventory) songs WHERE songs.album_key = ?',
      ),
      [albumKey],
    );
    return rows.isEmpty ? null : AlbumCompleteness.fromRow(rows.first);
  }

  /// The place each scanned song of an album holds and the totals its tags
  /// give: `disc`, `track_number`, `total_tracks` and `total_discs`.
  Future<List<Map<String, Object?>>> getAlbumSlotRows(String albumKey) async {
    final db = await database;
    return db.rawQuery(
      'SELECT COALESCE(NULLIF(disc_number, 0), 1) AS disc, track_number, '
      'total_tracks, total_discs FROM $visibleLibraryView '
      'WHERE album_key = ? AND track_number > 0',
      [albumKey],
    );
  }

  Future<List<Map<String, dynamic>>> getQueueLocalAlbumTracksByKey(
    String albumKey,
  ) async {
    final db = await database;
    final rows = await db.query(
      visibleLibraryView,
      where: 'album_key = ?',
      whereArgs: [albumKey],
      orderBy:
          'COALESCE(disc_number, 0), COALESCE(track_number, 0), track_name',
    );
    return rows.map(LibraryRowMapper.decode).toList(growable: false);
  }

  /// The path of every visible file, for grouping by folder and matching
  /// imported playlist entries without decoding whole rows.
  Future<List<LibraryFilePathRow>> getFilePathRows() async {
    final db = await database;
    final rows = await db.query(
      visibleLibraryView,
      columns: const ['id', 'source_id', 'file_path'],
    );
    return [
      for (final row in rows)
        (
          id: row['id'] as String,
          sourceId: row['source_id'] as String? ?? '',
          filePath: row['file_path'] as String? ?? '',
        ),
    ];
  }

  /// Keep saved IDs in order, even when Songs displays another path for
  /// the same file. Inactive sources and split CUE sheets are excluded.
  Future<List<Map<String, dynamic>>> getByIds(List<String> ids) async {
    if (ids.isEmpty) return const [];
    final byId = <String, Map<String, dynamic>>{};
    await sqlite.loadRowsByColumn(
      await database,
      table: LibrarySchema.activeView,
      column: 'id',
      rawValues: ids,
      destination: byId,
      mapRow: LibraryRowMapper.decode,
    );
    return [for (final id in ids) ?byId[id]];
  }

  Future<Map<String, dynamic>?> getById(String id) async {
    final db = await database;
    final rows = await db.query(
      LibrarySchema.activeView,
      where: 'id = ?',
      whereArgs: [id],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    return LibraryRowMapper.decode(rows.first);
  }

  Future<Map<String, dynamic>?> getByIsrc(String isrc) async {
    final db = await database;
    final rows = await db.query(
      visibleLibraryView,
      where: 'isrc = ?',
      whereArgs: [isrc],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    return LibraryRowMapper.decode(rows.first);
  }

  Future<List<Map<String, dynamic>>> findByTrackAndArtist(
    String trackName,
    String artistName,
  ) async {
    final db = await database;
    final rows = await db.query(
      visibleLibraryView,
      where: 'match_key = ?',
      whereArgs: [matchKeyFor(trackName, artistName)],
    );
    return rows.map(LibraryRowMapper.decode).toList();
  }

  Future<Map<String, dynamic>?> findFirstByTrackAndArtist(
    String trackName,
    String artistName,
  ) async {
    final db = await database;
    final rows = await db.query(
      visibleLibraryView,
      where: 'match_key = ?',
      whereArgs: [matchKeyFor(trackName, artistName)],
      orderBy: _orderByForSort(LocalLibrarySortMode.album),
      limit: 1,
    );
    if (rows.isEmpty) return null;
    return LibraryRowMapper.decode(rows.first);
  }

  Future<Map<String, dynamic>?> findExisting({
    String? isrc,
    String? trackName,
    String? artistName,
  }) async {
    if (isrc != null && isrc.isNotEmpty) {
      final byIsrc = await getByIsrc(isrc);
      if (byIsrc != null) return byIsrc;
    }

    if (trackName != null && artistName != null) {
      final matches = await findByTrackAndArtist(trackName, artistName);
      if (matches.isNotEmpty) return matches.first;
    }

    return null;
  }

  /// Resolves a track list with a bounded number of indexed queries instead
  /// of issuing up to three SQLite calls for every track. When several rows
  /// answer one track, a file on this device comes before the same song on
  /// network storage or a Link device, so it plays without the network and
  /// is not taken for a song this device still lacks.
  Future<List<Map<String, dynamic>?>> findExistingBatch(
    List<LocalLibraryBatchLookupRequest> requests,
  ) async {
    if (requests.isEmpty) return const [];
    final db = await database;
    final byId = <String, Map<String, dynamic>>{};
    final byIsrc = <String, Map<String, dynamic>>{};
    final byMatchKey = <String, Map<String, dynamic>>{};
    final indexByAlbum = requests.any(
      (request) => request.albumName?.isNotEmpty == true,
    );

    Future<void> loadColumn(
      String column,
      Iterable<String> rawValues,
      Map<String, Map<String, dynamic>> destination,
    ) {
      return sqlite.loadRowsByColumn(
        db,
        table: column == 'id' ? LibrarySchema.activeView : visibleLibraryView,
        column: column,
        rawValues: rawValues,
        destination: destination,
        mapRow: LibraryRowMapper.decode,
        orderBy: "file_path LIKE 'network://%', id",
        indexByAlbum: indexByAlbum,
      );
    }

    await Future.wait([
      loadColumn('id', requests.map((request) => request.id ?? ''), byId),
      loadColumn('isrc', requests.map((request) => request.isrc ?? ''), byIsrc),
      loadColumn(
        'match_key',
        requests.map(
          (request) => matchKeyFor(request.trackName, request.artistName),
        ),
        byMatchKey,
      ),
    ]);

    return requests
        .map((request) {
          String key(String value) =>
              sqlite.albumLookupKey(value, request.albumName);
          final id = key(request.id?.trim() ?? '');
          if (id.isNotEmpty && byId[id] != null) return byId[id];
          final isrc = key(request.isrc?.trim() ?? '');
          if (isrc.isNotEmpty && byIsrc[isrc] != null) return byIsrc[isrc];
          return byMatchKey[key(
            matchKeyFor(request.trackName, request.artistName),
          )];
        })
        .toList(growable: false);
  }

  /// Unchanged after a summary refresh that wrote nothing, such as a reload,
  /// so it skips copying every ISRC and match key to Dart again.
  Future<LocalLibraryLookupIndex> getLookupIndex() async {
    final db = await database;
    final stamp = await sqlite.readWriteStamp(db, const ['main']);
    final cached = _lookupIndex;
    if (stamp != null &&
        cached != null &&
        identical(cached.db, db) &&
        cached.stamp == stamp) {
      return cached.index;
    }
    var index = stamp == null ? null : await _readLookupIndexInPages(db);
    // A write between two pages could hide a value both states hold.
    if (index == null ||
        await sqlite.readWriteStamp(db, const ['main']) != stamp) {
      index = await _readLookupIndexAtOnce(db);
    }
    _lookupIndex = stamp == null ? null : (db: db, stamp: stamp, index: index);
    return index;
  }

  /// Android runs a query again for every 2 MB of its answer, which for a
  /// large Library cost several runs over all of it. A page stays below that,
  /// seeks its start and is short enough to decode without holding up frames.
  Future<LocalLibraryLookupIndex> _readLookupIndexInPages(Database db) async {
    const pageSize = 2000;
    final found = {'isrc': <String>{}, 'match': <String>{}};
    final sources = await db.rawQuery(
      'SELECT id FROM library_sources WHERE enabled = 1 AND available = 1',
    );
    for (final source in sources) {
      for (final MapEntry(key: kind, value: values) in found.entries) {
        var last = '';
        while (true) {
          final rows = await db.rawQuery(
            'SELECT value FROM $lookupSummaryTable '
            'WHERE source_id = ? AND kind = ? AND value > ? '
            'ORDER BY value LIMIT $pageSize',
            [source['id'], kind, last],
          );
          for (final row in rows) {
            values.add(last = row['value']! as String);
          }
          if (rows.length < pageSize) break;
        }
      }
    }
    return LocalLibraryLookupIndex(
      isrcs: UnmodifiableSetView(found['isrc']!),
      matchKeys: UnmodifiableSetView(found['match']!),
    );
  }

  Future<LocalLibraryLookupIndex> _readLookupIndexAtOnce(Database db) async {
    final rows = await db.rawQuery('''
      SELECT summary.kind, summary.value
      FROM $lookupSummaryTable summary
      JOIN library_sources source ON source.id = summary.source_id
      WHERE source.enabled = 1 AND source.available = 1
      GROUP BY summary.kind, summary.value
    ''');
    final isrcs = <String>{};
    final matchKeys = <String>{};
    for (final row in rows) {
      final value = row['value'] as String?;
      if (value == null || value.isEmpty) continue;
      if (row['kind'] == 'isrc') {
        isrcs.add(value);
      } else if (row['kind'] == 'match') {
        matchKeys.add(value);
      }
    }
    return LocalLibraryLookupIndex(
      isrcs: UnmodifiableSetView(isrcs),
      matchKeys: UnmodifiableSetView(matchKeys),
    );
  }

  /// Physical copies sharing one ISRC, excluding inactive NAS sources and
  /// alternate index/URI references to the same file. Best quality comes first.
  Future<List<IsrcDuplicateGroup>> findIsrcDuplicateGroups() async {
    final db = await database;
    await _ensureHistoryAttached(db);
    return readIsrcDuplicateGroups(
      db,
      loadNetworkConnections: NetworkStorageService.instance.connections,
    );
  }

  Future<List<String>> getPhysicalFileIds(Iterable<String> filePaths) async =>
      sqlite.findPhysicalFileRowIds(await database, 'library', filePaths);

  Future<Map<String, String>> getPhysicalFileIdsByPath(
    Iterable<String> filePaths,
  ) async => sqlite.findPhysicalFileRowIdsByPath(
    await database,
    'library',
    filePaths,
    visibleView: visibleLibraryView,
  );

  Future<void> deleteByPath(String filePath) async {
    final db = await database;
    final rows = await db.query(
      'library',
      columns: ['id'],
      where: 'file_path = ?',
      whereArgs: [filePath],
    );
    final ids = rows.map((row) => row['id'] as String).toList(growable: false);
    await sqlite.transactionWithBusyRetry(db, (txn) async {
      for (final id in ids) {
        await txn.delete(
          'library_path_keys',
          where: 'item_id = ?',
          whereArgs: [id],
        );
      }
      await txn.delete(
        'library',
        where: 'file_path = ?',
        whereArgs: [filePath],
      );
    });
  }

  /// Decoded visible rows in a stable order, for passes over the whole
  /// library such as reorganizing files.
  Future<List<Map<String, dynamic>>> getPage({
    required int limit,
    int offset = 0,
  }) async {
    final db = await database;
    final rows = await db.query(
      visibleLibraryView,
      orderBy: 'id',
      limit: limit,
      offset: offset,
    );
    return rows.map(LibraryRowMapper.decode).toList(growable: false);
  }

  /// Points the row for [oldPath] at [newPath] after the file was moved. The
  /// id is derived from the new path, as a scan of that location would, so a
  /// later rescan updates this row instead of adding a duplicate. Returns
  /// false when no row has [oldPath].
  Future<bool> relinkMovedFile(String oldPath, String newPath) async {
    final db = await database;
    final newId = _generateLibraryId(newPath);
    return sqlite.transactionWithBusyRetry(db, (txn) async {
      final rows = await txn.query(
        'library',
        columns: ['id'],
        where: 'file_path = ?',
        whereArgs: [oldPath],
        limit: 1,
      );
      if (rows.isEmpty) return false;
      final oldId = rows.first['id'] as String;
      // A stale row can still claim the destination path or its id.
      final stale = await txn.query(
        'library',
        columns: ['id'],
        where: '(file_path = ? OR id = ?) AND id != ?',
        whereArgs: [newPath, newId, oldId],
      );
      for (final id in [oldId, for (final row in stale) row['id'] as String]) {
        await txn.delete(
          'library_path_keys',
          where: 'item_id = ?',
          whereArgs: [id],
        );
      }
      for (final row in stale) {
        await txn.delete('library', where: 'id = ?', whereArgs: [row['id']]);
      }
      await txn.update(
        'library',
        {'id': newId, 'file_path': newPath},
        where: 'id = ?',
        whereArgs: [oldId],
      );
      final batch = txn.batch();
      _putPathKeysInBatch(batch, newId, newPath);
      await batch.commit(noResult: true);
      return true;
    });
  }

  Future<void> replaceWithConvertedItem({
    required LocalLibraryItem item,
    required String newFilePath,
    required String targetFormat,
    required String bitrate,
    int? bitDepth,
    int? sampleRate,
    bool keepOriginal = false,
  }) async {
    final db = await database;
    final stat = await fileStat(newFilePath);
    final now = DateTime.now();
    final normalizedFormat = _normalizeConvertedFormat(targetFormat);
    final convertedBitrate =
        _convertedBitrate(targetFormat: targetFormat, bitrate: bitrate) ??
        estimateAverageBitrateKbps(
          fileSizeBytes: stat?.size,
          durationSeconds: item.duration,
        );
    final updated = item.toJson()
      ..['id'] = _generateLibraryId(newFilePath)
      ..['filePath'] = newFilePath
      ..['scannedAt'] = now.toIso8601String()
      ..['fileModTime'] = stat?.modified?.millisecondsSinceEpoch
      ..['format'] = normalizedFormat
      ..['bitrate'] = convertedBitrate
      // Conversion may rewrite gain tags; rescan the resulting file.
      ..['hasReplayGain'] = false
      ..['audioMetadataScanVersion'] = 0;

    if (normalizedFormat == 'mp3' ||
        normalizedFormat == 'opus' ||
        normalizedFormat == 'aac') {
      updated['bitDepth'] = null;
      updated['sampleRate'] = null;
    } else {
      updated['bitDepth'] = bitDepth ?? item.bitDepth;
      updated['sampleRate'] = sampleRate ?? item.sampleRate;
    }

    await sqlite.transactionWithBusyRetry(db, (txn) async {
      // A song opened from a list does not carry its folder. Filed under
      // the default one, the converted file would stay hidden wherever that
      // folder is gone, so it joins the folder its original is stored in.
      final stored = await txn.query(
        'library',
        columns: ['source_id'],
        where: 'id = ? OR file_path = ?',
        whereArgs: [item.id, item.filePath],
        limit: 1,
      );
      if (stored.isNotEmpty) {
        updated['sourceId'] = stored.first['source_id'];
      }
      if (!keepOriginal) {
        await txn.delete(
          'library_path_keys',
          where: 'item_id = ?',
          whereArgs: [item.id],
        );
        await txn.delete(
          'library',
          where: 'id = ? OR file_path = ?',
          whereArgs: [item.id, item.filePath],
        );
      }
      await txn.insert(
        'library',
        LibraryRowMapper.encode(updated),
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
      final batch = txn.batch();
      _putPathKeysInBatch(
        batch,
        updated['id'] as String,
        updated['filePath'] as String?,
      );
      await batch.commit(noResult: true);
    });
  }

  /// The editor can outlive a scan, move or removal. Only update tags of the
  /// same indexed file, leaving its folder, dates and scan results in place.
  Future<bool> updateFileTags(
    LocalLibraryItem item, {
    bool? explicit,
    bool? hasLyrics,
    String? coverPath,
  }) async {
    final db = await database;
    final updated = await db.update(
      'library',
      {
        ...LibraryRowMapper.tagChanges(item.toJson()),
        if (explicit != null) 'explicit': explicit ? 1 : 0,
        if (hasLyrics != null) 'has_lyrics': hasLyrics ? 1 : 0,
        'cover_path': ?coverPath,
        // Verify the newly written remote file on the next scan.
        if (item.filePath.startsWith('network://'))
          'network_file_version': null,
      },
      where: 'id = ? AND file_path = ?',
      whereArgs: [item.id, item.filePath],
    );
    return updated != 0;
  }

  Future<void> updateAudioMetadata(
    String id, {
    int? duration,
    int? bitDepth,
    int? sampleRate,
    int? bitrate,
    bool? explicit,
    bool? hasLyrics,
    bool? hasReplayGain,
    String? format,
  }) async {
    final values = <String, dynamic>{};
    if (duration != null && duration > 0) {
      values['duration'] = duration;
    }
    if (bitDepth != null && bitDepth > 0) {
      values['bit_depth'] = bitDepth;
    }
    if (sampleRate != null && sampleRate > 0) {
      values['sample_rate'] = sampleRate;
    }
    if (bitrate != null && bitrate > 0) {
      values['bitrate'] = bitrate;
    }
    if (explicit != null) {
      values['explicit'] = explicit ? 1 : 0;
    }
    if (hasLyrics != null) {
      values['has_lyrics'] = hasLyrics ? 1 : 0;
    }
    if (hasReplayGain != null) {
      values['has_replaygain'] = hasReplayGain ? 1 : 0;
    }
    final normalizedFormat = normalizeAudioFormatValue(format);
    if (normalizedFormat != null) {
      values['format'] = normalizedFormat;
    }
    if (values.isEmpty) return;

    final db = await database;
    if (hasReplayGain == null && hasLyrics == null) {
      await db.update('library', values, where: 'id = ?', whereArgs: [id]);
      return;
    }
    // A quality-only update must not confirm absent tags. ReplayGain-only
    // writes can advance lyrics-aware rows, while older rows still rescan.
    final replayGainOnly = hasReplayGain != null && hasLyrics == null;
    final scanVersion = hasReplayGain != null
        ? audioMetadataScanVersion
        : lyricsMetadataScanVersion;
    final versionSql = replayGainOnly
        ? 'CASE WHEN COALESCE(audio_metadata_scan_version, 0) >= ? '
              'THEN MAX(COALESCE(audio_metadata_scan_version, 0), ?) '
              'ELSE COALESCE(audio_metadata_scan_version, 0) END'
        : 'MAX(COALESCE(audio_metadata_scan_version, 0), ?)';
    final columns = values.keys.toList(growable: false);
    await db.rawUpdate(
      'UPDATE library SET ${columns.map((column) => '$column = ?').join(', ')}, '
      'audio_metadata_scan_version = $versionSql WHERE id = ?',
      [
        ...columns.map((column) => values[column]),
        if (replayGainOnly) lyricsMetadataScanVersion,
        scanVersion,
        id,
      ],
    );
  }

  Future<void> deleteByIds(Iterable<String> ids) async {
    if (ids.isEmpty) return;
    await deleteLibraryItemsByIds(await database, ids);
  }

  Future<int> cleanupMissingFiles({
    String? sourceId,
    Future<bool> Function()? canDelete,
    void Function(Iterable<String> ids)? onMissing,
  }) async {
    final db = await database;
    final removed = await cleanupMissingLibraryRows(
      db,
      sourceId: sourceId,
      canDelete: canDelete,
      onMissing: onMissing,
    );

    if (removed > 0) {
      _log.i('Cleaned up $removed missing files from library');
    }
    return removed;
  }

  Future<void> clearAll() async {
    final db = await database;
    await sqlite.transactionWithBusyRetry(db, (txn) async {
      await txn.delete('library_path_keys');
      await txn.delete('library');
      await txn.update('library_sources', {
        'last_scanned_at': null,
        'last_scan_error': null,
      });
    });
    _log.i('Cleared all library data');
  }

  Future<int> getCount() async {
    final db = await database;
    final result = await db.rawQuery(
      'SELECT COUNT(*) as count FROM $visibleLibraryView',
    );
    return Sqflite.firstIntValue(result) ?? 0;
  }

  Future<int> getSourceCount(String sourceId) async {
    final db = await database;
    final result = await db.rawQuery(
      'SELECT COUNT(*) as count FROM library WHERE source_id = ?',
      [sourceId],
    );
    return Sqflite.firstIntValue(result) ?? 0;
  }

  /// Covers of up to [limit] different albums of a source, among the first
  /// songs it has.
  Future<List<String>> getSourceCovers(String sourceId, int limit) async {
    final db = await database;
    final rows = await db.rawQuery(
      'SELECT album_name, cover_path FROM library '
      "WHERE source_id = ? AND cover_path IS NOT NULL AND cover_path != '' "
      'LIMIT 400',
      [sourceId],
    );
    final covers = <Object?, String>{};
    for (final row in rows) {
      covers.putIfAbsent(row['album_name'], () => row['cover_path'] as String);
      if (covers.length == limit) break;
    }
    return covers.values.toList(growable: false);
  }

  Future<void> close() async {
    final db = await database;
    await db.close();
    if (_databaseOverride == null) _database.reset();
    _historyAttached = false;
    _fileSizes = null;
    _searchFtsAvailable = null;
    _lookupIndex = null;
  }

  Future<Map<String, int>> getFileModTimes({String? sourceId}) async {
    final db = await database;
    final rows = await db.rawQuery(
      'SELECT file_path, COALESCE(file_mod_time, 0) AS file_mod_time, '
      'audio_metadata_scan_version FROM library '
      '${sourceId == null ? '' : 'WHERE source_id = ?'}',
      sourceId == null ? const [] : [sourceId],
    );
    final result = <String, int>{};
    for (final row in rows) {
      final path = row['file_path'] as String;
      final modTime = (row['file_mod_time'] as num?)?.toInt() ?? 0;
      final scanVersion =
          (row['audio_metadata_scan_version'] as num?)?.toInt() ?? 0;
      // A sentinel timestamp keeps the path in deletion/dedup checks while
      // making the incremental scanner treat a legacy row as changed once.
      result[path] = libraryIncrementalSnapshotModTime(
        storedModTime: modTime,
        storedScanVersion: scanVersion,
      );
    }
    return result;
  }

  Future<void> updateFileModTimes(Map<String, int> fileModTimes) async {
    if (fileModTimes.isEmpty) return;
    final db = await database;
    final batch = db.batch();
    for (final entry in fileModTimes.entries) {
      batch.update(
        'library',
        {'file_mod_time': entry.value},
        where: 'file_path = ?',
        whereArgs: [entry.key],
      );
    }
    await batch.commit(noResult: true);
  }

  Future<int> deleteByPaths(List<String> filePaths) async {
    if (filePaths.isEmpty) return 0;
    final db = await database;
    var totalDeleted = 0;
    const chunkSize = 500;
    // One commit for the whole removal; a rescan that dropped a folder can
    // otherwise pay several WAL commits per chunk.
    await sqlite.transactionWithBusyRetry(db, (txn) async {
      for (var i = 0; i < filePaths.length; i += chunkSize) {
        final end = (i + chunkSize < filePaths.length)
            ? i + chunkSize
            : filePaths.length;
        final chunk = filePaths.sublist(i, end);
        final placeholders = List.filled(chunk.length, '?').join(',');
        await txn.rawDelete(
          'DELETE FROM library_path_keys WHERE item_id IN '
          '(SELECT id FROM library WHERE file_path IN ($placeholders))',
          chunk,
        );
        totalDeleted += await txn.rawDelete(
          'DELETE FROM library WHERE file_path IN ($placeholders)',
          chunk,
        );
      }
    });
    if (totalDeleted > 0) {
      _log.i('Deleted $totalDeleted items from library');
    }
    return totalDeleted;
  }

  String _normalizeConvertedFormat(String targetFormat) {
    return normalizeAudioFormatValue(targetFormat) ?? 'mp3';
  }

  int? _convertedBitrate({
    required String targetFormat,
    required String bitrate,
  }) {
    switch (targetFormat.trim().toLowerCase()) {
      case 'mp3':
      case 'opus':
      case 'aac':
        final match = RegExp(r'(\d+)').firstMatch(bitrate);
        return match != null ? int.tryParse(match.group(1)!) : null;
      default:
        return null;
    }
  }

  String _generateLibraryId(String filePath) {
    return 'lib_${_hashString(filePath).toRadixString(16)}';
  }

  int _hashString(String input) {
    var hash = 5381;
    for (final codeUnit in input.codeUnits) {
      hash = (((hash << 5) + hash) + codeUnit) & 0xffffffff;
    }
    return hash;
  }
}

/// Migrates the pre-multiple-folder setting even when its placeholder row is
/// absent. Do not REPLACE an existing source or change the IDs of its tracks.
Future<void> persistLegacyLibrarySource(
  Database db,
  LocalLibrarySource source,
) async {
  final values = <String, Object?>{
    'path': source.path,
    'display_name': source.displayName,
    'bookmark': source.bookmark,
    'volume_id': source.volumeId,
    'is_removable': source.isRemovable ? 1 : 0,
    'available': source.available ? 1 : 0,
    'last_scanned_at': source.lastScannedAt?.toIso8601String(),
    'last_seen_at': source.lastSeenAt?.toIso8601String(),
  };
  await sqlite.transactionWithBusyRetry(db, (txn) async {
    final updated = await txn.update(
      'library_sources',
      values,
      where: 'id = ?',
      whereArgs: [source.id],
    );
    if (updated == 0) {
      await txn.insert('library_sources', {
        'id': source.id,
        'enabled': source.enabled ? 1 : 0,
        ...values,
      });
    }
  });
}
