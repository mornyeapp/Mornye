import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:sqflite/sqflite.dart';
import 'package:mornye/services/sqlite_helpers.dart' as sqlite;
import 'package:mornye/utils/file_access.dart';
import 'package:mornye/utils/logger.dart';

final _log = AppLogger('LibraryFileSizes');

bool isLibrarySizeSort(String mode) =>
    mode == 'size-desc' || mode == 'size-asc';

bool isLibraryModifiedSort(String mode) =>
    mode == 'modified-newest' || mode == 'modified-oldest';

typedef LibraryFileFacts = ({int? size, int? modified});

/// A derived index of file sizes and dates shared by paged Library reads.
/// Native writers keep owning their existing row schemas; triggers invalidate
/// it after replacement, conversion or metadata changes, including writes
/// from another connection.
class LibraryFileSizes {
  LibraryFileSizes(
    this.db, {
    Future<LibraryFileFacts> Function(String)? readFile,
  }) : _readFile = readFile ?? _fileFacts;

  final Database db;
  final Future<LibraryFileFacts> Function(String) _readFile;
  final _initialized = <String>{};
  final _preparing = <String, Future<void>>{};
  final _pending = <(String, bool), Future<void>>{};
  bool _datesIndexed = false;
  Future<void>? _downloadBatch;
  int _completedBatches = 0;

  /// The background check of [refreshDownloadDates].
  @visibleForTesting
  Future<void>? recheck;

  static const _unknown = (size: null, modified: null);

  static Future<LibraryFileFacts> _fileFacts(String path) async {
    // A virtual CUE track has no file of its own.
    if (isCueVirtualPath(path)) return _unknown;
    final stat = await fileStat(path);
    return (size: stat?.size, modified: stat?.modified?.millisecondsSinceEpoch);
  }

  Future<void> refresh({
    required bool includeLocal,
    required bool includeHistory,
  }) async {
    if (includeHistory) await _refresh('history_db', 'history');
    if (includeLocal) await _refresh('main', 'library');
  }

  /// Reads when each download's file last changed. Later changes by other
  /// apps are picked up in the background, once per run of the app.
  Future<void> refreshDownloadDates() async {
    await _refresh('history_db', 'history', dates: true);
    recheck ??= _fill('history_db', 'history', missing: null).catchError((
      Object error,
    ) {
      _log.w('Could not check the dates of downloads again: $error');
    });
  }

  Future<void> _refresh(String schema, String table, {bool dates = false}) {
    final key = (schema, dates);
    return _pending[key] ??=
        _fill(
          schema,
          table,
          missing: dates ? 'modified_at' : 'size_bytes',
        ).whenComplete(() {
          _pending.remove(key);
        });
  }

  Future<void> _initialize(String schema, String table) async {
    if (_initialized.contains(schema)) return;
    await (_preparing[schema] ??= _createTable(schema, table).whenComplete(() {
      _preparing.remove(schema);
    }));
    _initialized.add(schema);
  }

  Future<void> _createTable(String schema, String table) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS $schema.track_file_sizes (
        item_id TEXT PRIMARY KEY,
        file_path TEXT NOT NULL,
        generation INTEGER NOT NULL,
        size_bytes INTEGER,
        checked_at INTEGER NOT NULL DEFAULT 0,
        modified_at INTEGER
      )
    ''');
    final columns = await db.rawQuery(
      'PRAGMA $schema.table_info(track_file_sizes)',
    );
    if (columns.every((column) => column['name'] != 'modified_at')) {
      await db.execute(
        'ALTER TABLE $schema.track_file_sizes ADD COLUMN modified_at INTEGER',
      );
    }
    await db.execute('''
      CREATE INDEX IF NOT EXISTS $schema.idx_track_file_sizes_pending
      ON track_file_sizes(item_id, checked_at) WHERE size_bytes IS NULL
    ''');
    await db.execute('''
      CREATE INDEX IF NOT EXISTS $schema.idx_track_file_sizes_sort
      ON track_file_sizes(size_bytes, item_id)
    ''');
    for (final event in ['INSERT', 'UPDATE']) {
      await db.execute('''
        CREATE TRIGGER IF NOT EXISTS $schema.track_file_sizes_${event.toLowerCase()}
        AFTER $event ON $table BEGIN
          INSERT OR REPLACE INTO track_file_sizes(item_id, file_path, generation)
          VALUES(NEW.id, NEW.file_path, random());
        END
      ''');
    }
    await db.execute('''
      CREATE TRIGGER IF NOT EXISTS $schema.track_file_sizes_delete
      AFTER DELETE ON $table BEGIN
        DELETE FROM track_file_sizes WHERE item_id = OLD.id;
      END
    ''');
    // Existing installations get placeholders without reading audio or
    // materializing their entire Library in Dart.
    await db.execute('''
      INSERT OR IGNORE INTO $schema.track_file_sizes(item_id, file_path, generation)
      SELECT id, file_path, random() FROM $schema.$table
    ''');
  }

  /// Reads the files without a value in [missing], or, for null, every file
  /// not read in the last hour.
  Future<void> _fill(
    String schema,
    String table, {
    required String? missing,
  }) async {
    await _initialize(schema, table);
    final dates = missing == 'modified_at';
    if (dates && !_datesIndexed) {
      // Reopening a page should skip both known dates and documents a
      // provider did not report a date for on the last check.
      await db.execute('''
        CREATE INDEX IF NOT EXISTS $schema.idx_track_file_dates_pending
        ON track_file_sizes(checked_at, item_id) WHERE modified_at IS NULL
      ''');
      _datesIndexed = true;
    }
    final now = DateTime.now().millisecondsSinceEpoch;
    final retryBefore =
        now - Duration(minutes: missing == null ? 60 : 5).inMilliseconds;
    String? after;
    var checked = 0;
    while (true) {
      final completed = _completedBatches;
      final cursor = dates
          ? 'AND checked_at >= ? AND (checked_at > ? OR item_id > ?)'
          : 'AND item_id > ?';
      final rows = await db.rawQuery(
        '''
        SELECT item_id, file_path, generation, checked_at FROM $schema.track_file_sizes
        WHERE ${missing == null ? '' : '$missing IS NULL AND '}checked_at <= ?
          ${after == null ? '' : cursor}
          ${table == 'library' ? '''AND EXISTS (
            SELECT 1 FROM library_visible l WHERE l.id = item_id
          )''' : ''}
        ORDER BY ${dates ? 'checked_at, ' : ''}item_id LIMIT 64
      ''',
        [
          retryBefore,
          if (dates && after != null) ...[checked, checked],
          ?after,
        ],
      );
      if (rows.isEmpty) break;
      if (schema == 'history_db') {
        // One stat supplies both fields. Only a page still missing data
        // waits for a concurrent size, date or background batch. Ask SQLite
        // again if that batch finished while our query was in flight.
        final active = _downloadBatch;
        if (active != null) {
          await active;
          continue;
        }
        if (completed != _completedBatches) continue;
        try {
          await (_downloadBatch = _measure(schema, rows, now));
        } finally {
          _completedBatches++;
          _downloadBatch = null;
        }
      } else {
        await _measure(schema, rows, now);
      }
      after = rows.last['item_id'] as String;
      checked = rows.last['checked_at'] as int;
      if (rows.length < 64) break;
    }
  }

  Future<LibraryFileFacts> _read(String path) async {
    try {
      return await _readFile(path);
    } catch (_) {
      return _unknown;
    }
  }

  Future<void> _measure(
    String schema,
    List<Map<String, Object?>> rows,
    int now,
  ) async {
    final files = <LibraryFileFacts>[];
    for (var start = 0; start < rows.length; start += 4) {
      files.addAll(
        await Future.wait([
          for (final row in rows.skip(start).take(4))
            _read(row['file_path'] as String),
        ]),
      );
    }
    await sqlite.transactionWithBusyRetry(db, (txn) async {
      final batch = txn.batch();
      for (var i = 0; i < rows.length; i++) {
        final row = rows[i];
        batch.update(
          '$schema.track_file_sizes',
          {
            // An unreachable file keeps what was read before.
            if (files[i].size case final size? when size >= 0)
              'size_bytes': size,
            'modified_at': ?files[i].modified,
            'checked_at': now,
          },
          where: 'item_id = ? AND generation = ?',
          whereArgs: [row['item_id'], row['generation']],
        );
      }
      await batch.commit(noResult: true);
    });
  }
}
