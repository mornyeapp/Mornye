import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:sqflite/sqflite.dart';
import 'package:mornye/services/library_added_dates.dart';
import 'package:mornye/services/library_cleanup.dart';
import 'package:mornye/services/library_native_adapter.dart';
import 'package:mornye/services/library_row_mapper.dart';
import 'package:mornye/services/platform_bridge.dart';
import 'package:mornye/services/sqlite_helpers.dart' as sqlite;
import 'package:mornye/utils/logger.dart';

final _log = AppLogger('LibraryDatabase');

/// Temp tables holding staged Library rows and their path keys.
typedef _ScanStage = ({String rows, String keys});

/// Scan and incremental ingestion writes. The connection and the lazy
/// History attachment stay owned by LibraryDatabase and are passed in.
class LibraryIngestionStore {
  static const _ScanStage _scanStage = (
    rows: 'library_scan_stage',
    keys: 'library_scan_path_keys_stage',
  );
  static const _ScanStage _incrementalStage = (
    rows: 'library_incremental_stage',
    keys: 'library_incremental_path_keys_stage',
  );
  static const String _downloadedLibraryIdsStageTable =
      'library_downloaded_ids_stage';

  final Future<Database> Function() _openDatabase;
  final Future<void> Function(Database db) _attachHistory;

  LibraryIngestionStore({
    required Future<Database> Function() openDatabase,
    required Future<void> Function(Database db) ensureHistoryAttached,
  }) : _openDatabase = openDatabase,
       _attachHistory = ensureHistoryAttached;

  Future<Database> get database => _openDatabase();

  Future<void> _ensureHistoryAttached(Database db) => _attachHistory(db);

  /// The scanner requests at most one small listing batch at a time.
  Future<Map<String, Map<String, dynamic>>> readNetworkScanRows(
    String sourceId,
    List<String> paths,
  ) async {
    if (paths.isEmpty) return {};
    if (paths.length > 64) throw ArgumentError('Too many network scan paths');
    final db = await database;
    // Without statistics SQLite can prefer source_id and revisit every track
    // in the source for each batch. Seek only the requested paths instead.
    final rows = await db.rawQuery(
      'SELECT * FROM library INDEXED BY idx_library_file_path '
      'WHERE source_id = ? '
      'AND file_path IN (${List.filled(paths.length, '?').join(',')})',
      [sourceId, ...paths],
    );
    return {
      for (final row in rows)
        row['file_path'] as String: LibraryRowMapper.decode(row),
    };
  }

  /// Keeps native scan output native through parsing, indexing and the atomic
  /// source swap. The stream implementation remains the desktop/test adapter.
  Future<({int inserted, int skipped})> replaceSourceScanFile(
    String sourceId,
    LibraryScanNDJSONFile scan, {
    bool firstScan = false,
    required String requestId,
    required bool Function() isCancelled,
  }) async {
    if (isCancelled()) throw StateError('Library scan cancelled');
    if (PlatformBridge.supportsCoreBackend) {
      final db = await database;
      await _ensureHistoryAttached(db);
      final result = await LibraryNativeAdapter(db).importScanFile(
        sourceId,
        scan,
        firstScan: firstScan,
        requestId: requestId,
        isCancelled: isCancelled,
      );
      return (
        inserted: (result['inserted'] as num).toInt(),
        skipped: (result['skipped'] as num).toInt(),
      );
    }
    Stream<Map<String, dynamic>> validatedRows() async* {
      var count = 0;
      await for (final row in scan.rows()) {
        if (isCancelled()) {
          throw StateError('Library scan cancelled during ingestion');
        }
        count++;
        yield row;
      }
      if (count != scan.expectedCount) {
        throw FormatException(
          'Library scan row count mismatch: decoded $count, '
          'expected ${scan.expectedCount}',
        );
      }
    }

    return replaceSourceStream(
      sourceId,
      validatedRows(),
      firstScan: firstScan,
      preserveMissing: scan.errorCount > 0,
      preserveMissingPaths: scan.preserveMissingPaths,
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
  }) async {
    final db = await database;
    await _ensureHistoryAttached(db);
    return LibraryNativeAdapter(db).scanIncremental(
      sourceId,
      folderPath,
      snapshotPath,
      isSaf: isSaf,
      requestId: requestId,
      isCancelled: isCancelled,
    );
  }

  /// Removes rows from one source whose normalized path keys already exist in
  /// download History, without materializing either database's paths in Dart.
  Future<int> deleteDownloadedRowsForSource(String sourceId) async {
    final db = await database;
    await _ensureHistoryAttached(db);
    final downloadedMatch =
        'EXISTS (${sqlite.matchingDownloadSql('library.id')})';
    await db.execute('DROP TABLE IF EXISTS $_downloadedLibraryIdsStageTable');
    await db.execute(
      'CREATE TEMP TABLE $_downloadedLibraryIdsStageTable '
      '(id TEXT PRIMARY KEY)',
    );
    try {
      await db.rawInsert(
        'INSERT INTO $_downloadedLibraryIdsStageTable(id) '
        'SELECT id FROM library '
        'WHERE source_id = ? AND $downloadedMatch',
        [sourceId],
      );
      final countRows = await db.rawQuery(
        'SELECT COUNT(*) AS count FROM $_downloadedLibraryIdsStageTable',
      );
      final count = Sqflite.firstIntValue(countRows) ?? 0;
      if (count == 0) return 0;

      await sqlite.transactionWithBusyRetry(db, (txn) async {
        await txn.rawDelete(
          'DELETE FROM library_path_keys WHERE item_id IN '
          '(SELECT id FROM $_downloadedLibraryIdsStageTable)',
        );
        await txn.rawDelete(
          'DELETE FROM library WHERE id IN '
          '(SELECT id FROM $_downloadedLibraryIdsStageTable)',
        );
      });
      return count;
    } finally {
      await db.execute('DROP TABLE IF EXISTS $_downloadedLibraryIdsStageTable');
    }
  }

  /// Upserts incremental scan rows after filtering them through the attached
  /// History path-key index. This keeps the hot incremental path independent
  /// of total History size.
  Future<({int upserted, int skipped})> upsertBatchExcludingHistory(
    List<Map<String, dynamic>> items, {
    required String sourceId,
  }) async {
    if (items.isEmpty) return (upserted: 0, skipped: 0);
    final db = await database;
    await _ensureHistoryAttached(db);
    await _createScanStage(db, _incrementalStage);
    try {
      await _stageScanRows(db, _incrementalStage, items, sourceId, {});
      final (:staged, :skipped) = await _mergeStageExcludingHistory(
        db,
        _incrementalStage,
      );
      return (upserted: staged - skipped, skipped: skipped);
    } finally {
      await db.execute('DROP TABLE IF EXISTS ${_incrementalStage.keys}');
      await db.execute('DROP TABLE IF EXISTS ${_incrementalStage.rows}');
    }
  }

  Future<void> _createScanStage(Database db, _ScanStage stage) async {
    await db.execute('DROP TABLE IF EXISTS ${stage.rows}');
    await db.execute('DROP TABLE IF EXISTS ${stage.keys}');
    await db.execute(
      'CREATE TEMP TABLE ${stage.rows} AS SELECT * FROM library WHERE 0',
    );
    await db.execute(
      'CREATE UNIQUE INDEX idx_${stage.rows}_id ON ${stage.rows}(id)',
    );
    await db.execute(
      'CREATE UNIQUE INDEX idx_${stage.rows}_path ON ${stage.rows}(file_path)',
    );
    await db.execute('''
      CREATE TEMP TABLE ${stage.keys} (
        item_id TEXT NOT NULL,
        path_key TEXT NOT NULL,
        PRIMARY KEY (item_id, path_key)
      )
    ''');
    await db.execute(
      'CREATE INDEX idx_${stage.keys}_key ON ${stage.keys}(path_key)',
    );
  }

  /// Stages [rows]; [staged] holds the path of every id staged before them.
  ///
  /// A scan by path makes ids from a 32-bit hash. In a very large Library two
  /// songs can get the same one; the later song then takes a longer id, as in
  /// the native import, and not the row.
  Future<void> _stageScanRows(
    Database db,
    _ScanStage stage,
    List<Map<String, dynamic>> rows,
    String sourceId,
    Map<String, String?> staged,
  ) async {
    final ids = [
      for (final json in rows)
        switch (json['id']) {
          final String id when id.trim().isNotEmpty => id,
          _ => throw const FormatException('Library scan row has no valid id'),
        },
    ];
    final known = <String, String?>{};
    for (var start = 0; start < ids.length; start += 500) {
      final part = ids.sublist(start, min(start + 500, ids.length));
      for (final row in await db.rawQuery(
        'SELECT id, file_path FROM library '
        'WHERE id IN (${List.filled(part.length, '?').join(',')})',
        part,
      )) {
        known[row['id'] as String] = row['file_path'] as String?;
      }
    }
    final batch = db.batch();
    for (var i = 0; i < rows.length; i++) {
      final path = rows[i]['filePath'] as String?;
      bool taken(Map<String, String?> paths) =>
          paths.containsKey(ids[i]) && paths[ids[i]] != path;
      final id =
          path != null &&
              _shortId.hasMatch(ids[i]) &&
              !path.contains('#track') &&
              (taken(staged) || taken(known))
          ? 'lib_${sha256.convert(utf8.encode(path)).toString().substring(0, 32)}'
          : ids[i];
      batch.insert(
        stage.rows,
        LibraryRowMapper.encode({...rows[i], 'id': id}, sourceId: sourceId),
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
      sqlite.putPathKeysInBatch(
        batch,
        stage.keys,
        id,
        path,
        // The stage starts empty: only a repeated id has keys to replace.
        replaceExisting: staged.containsKey(id),
      );
      staged[id] = path;
    }
    await batch.commit(noResult: true);
  }

  static final _shortId = RegExp(r'^lib_[0-9a-f]{1,8}$');

  /// Counts the staged rows, then merges those without a History file into
  /// the Library in one transaction, after [beforeMerge] when given.
  Future<({int staged, int skipped})> _mergeStageExcludingHistory(
    Database db,
    _ScanStage stage, {
    String? firstScanOf,
    Future<void> Function(Transaction txn)? beforeMerge,
  }) async {
    final historyMatch =
        'EXISTS (${sqlite.matchingDownloadSql('s.id', keys: stage.keys)})';
    final skippedRows = await db.rawQuery(
      'SELECT COUNT(*) AS count FROM ${stage.rows} s '
      'WHERE $historyMatch',
    );
    final skipped = Sqflite.firstIntValue(skippedRows) ?? 0;
    final stagedRows = await db.rawQuery(
      'SELECT COUNT(*) AS count FROM ${stage.rows}',
    );
    final staged = Sqflite.firstIntValue(stagedRows) ?? 0;
    final columns = (await db.rawQuery(
      'PRAGMA table_info(library)',
    )).map((row) => row['name'] as String).toList(growable: false);
    final columnList = columns.join(', ');
    final selectedColumns = columns
        .map((column) => libraryStageColumn(column, 's.$column'))
        .join(', ');

    await sqlite.transactionWithBusyRetry(db, (txn) async {
      // The rows a full scan replaces still tell when their files came in.
      await stampLibraryAddedDates(txn, stage.rows, firstScanOf: firstScanOf);
      if (beforeMerge != null) await beforeMerge(txn);
      await txn.rawDelete('''
        DELETE FROM library_path_keys
        WHERE item_id IN (
          SELECT s.id FROM ${stage.rows} s WHERE NOT $historyMatch
        )
      ''');
      await txn.rawInsert('''
        INSERT OR REPLACE INTO library ($columnList)
        SELECT $selectedColumns FROM ${stage.rows} s
        WHERE NOT $historyMatch
      ''');
      await txn.rawInsert('''
        INSERT OR IGNORE INTO library_path_keys(item_id, path_key)
        SELECT sk.item_id, sk.path_key
        FROM ${stage.keys} sk
        JOIN ${stage.rows} s ON s.id = sk.item_id
        WHERE NOT $historyMatch
      ''');
      await dropLibraryAddedDates(txn);
    });
    return (staged: staged, skipped: skipped);
  }

  /// Stages scan rows in bounded, independently committed batches, then swaps
  /// only this source in one short transaction. Download-history exclusion is
  /// an indexed SQLite anti-join, avoiding a full History path set in Dart.
  Future<({int inserted, int skipped})> replaceSourceStream(
    String sourceId,
    Stream<Map<String, dynamic>> items, {
    int batchSize = 300,
    bool firstScan = false,
    bool preserveMissing = false,
    List<String>? preserveMissingPaths,
  }) async {
    if (batchSize <= 0) {
      throw ArgumentError.value(batchSize, 'batchSize', 'Must be positive');
    }
    final db = await database;
    await _ensureHistoryAttached(db);
    await _createScanStage(db, _scanStage);
    var streamed = 0;
    try {
      final pending = <Map<String, dynamic>>[];
      final stagedIds = <String, String?>{};
      Future<void> flush() async {
        if (pending.isEmpty) return;
        await _stageScanRows(db, _scanStage, pending, sourceId, stagedIds);
        pending.clear();
      }

      await for (final json in items) {
        pending.add(json);
        streamed++;
        if (pending.length >= batchSize) await flush();
      }
      await flush();
      final (:staged, :skipped) = await _mergeStageExcludingHistory(
        db,
        _scanStage,
        firstScanOf: firstScan ? sourceId : null,
        beforeMerge: (txn) => deleteReplacedLibraryScanRows(
          txn,
          sourceId,
          stageTable: _scanStage.rows,
          preserveMissing: preserveMissing,
          preserveMissingPaths: preserveMissingPaths,
        ),
      );
      final inserted = staged - skipped;
      _log.i(
        'Streamed $streamed rows, staged $staged unique rows, and swapped '
        '$inserted into Library source '
        '$sourceId ($skipped downloads excluded)',
      );
      return (inserted: inserted, skipped: skipped);
    } finally {
      await db.execute('DROP TABLE IF EXISTS ${_scanStage.keys}');
      await db.execute('DROP TABLE IF EXISTS ${_scanStage.rows}');
    }
  }
}
