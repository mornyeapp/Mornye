import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:mornye/models/settings.dart' show playbackSpeedFromJson;
import 'package:mornye/services/media_kind.dart';
import 'package:mornye/services/sqlite_helpers.dart' as sqlite;
import 'package:sqflite/sqflite.dart';

/// How far the listener got in one episode or audiobook file.
@immutable
class MediaProgress {
  const MediaProgress({
    required this.mediaId,
    required this.kind,
    required this.collectionId,
    required this.position,
    required this.duration,
    required this.finished,
    required this.updatedAt,
  });

  final String mediaId;
  final MediaKind kind;

  /// The show or book the item belongs to; empty for a loose item.
  final String collectionId;
  final Duration position;

  /// Zero while the length is unknown.
  final Duration duration;
  final bool finished;
  final DateTime updatedAt;

  bool get started => finished || position > Duration.zero;

  /// From 0 to 1; a finished item counts as 1.
  double get fraction {
    if (finished) return 1;
    if (duration <= Duration.zero) return 0;
    return (position.inMilliseconds / duration.inMilliseconds).clamp(0.0, 1.0);
  }

  Duration get remaining =>
      duration > position ? duration - position : Duration.zero;

  /// Whether [position] of [duration] is close enough to the end to count
  /// as heard: the last 30 seconds, or the last 3% of a shorter item.
  static bool reachesEnd(Duration position, Duration duration) {
    if (duration <= Duration.zero) return false;
    final tail = math.min(30000, duration.inMilliseconds * 3 ~/ 100);
    return position.inMilliseconds >= duration.inMilliseconds - tail;
  }

  /// Where playback picks up at [now]: a little before [position] after a
  /// break, so the listener hears the thread again. A finished item
  /// starts over.
  Duration resumeAt(DateTime now, {bool rewind = true}) {
    if (finished) return Duration.zero;
    if (!rewind) return position;
    final away = now.difference(updatedAt);
    final back = away < const Duration(minutes: 1)
        ? Duration.zero
        : away < const Duration(hours: 1)
        ? const Duration(seconds: 3)
        : away < const Duration(days: 1)
        ? const Duration(seconds: 10)
        : const Duration(seconds: 20);
    return position > back ? position - back : Duration.zero;
  }

  static MediaProgress _fromRow(Map<String, Object?> row) => MediaProgress(
    mediaId: row['media_id']! as String,
    kind: MediaKind.parse(row['kind']),
    collectionId: row['collection_id'] as String? ?? '',
    position: Duration(
      milliseconds: (row['position_ms'] as num?)?.toInt() ?? 0,
    ),
    duration: Duration(
      milliseconds: (row['duration_ms'] as num?)?.toInt() ?? 0,
    ),
    finished: row['finished'] == 1,
    updatedAt: DateTime.fromMillisecondsSinceEpoch(
      (row['updated_at'] as num?)?.toInt() ?? 0,
    ),
  );
}

/// Describes the scope of the latest [MediaProgressStore] write so listeners
/// can ignore unrelated media kinds, collections, or non-finishing ticks.
typedef MediaProgressChange = ({
  MediaKind? kind,
  String? collectionId,
  bool finishedChanged,
  bool speedChanged,
});

/// Positions of episodes and audiobook files, and the speed each show or
/// book plays at. Songs are never stored here.
class MediaProgressStore {
  MediaProgressStore._() : _given = null;

  @visibleForTesting
  MediaProgressStore.withDatabase(Database database) : _given = database;

  static final instance = MediaProgressStore._();

  static const _version = 1;
  static const _queryChunk = 400;
  final Database? _given;
  final _database = sqlite.SingleFlightInitializer<Database>();
  final _revision = ValueNotifier<int>(0);
  final Map<String, bool> _knownFinished = <String, bool>{};
  MediaProgressChange? _lastChange;

  /// Rises after every write, for views that show progress.
  ValueListenable<int> get revision => _revision;

  /// Metadata about the most recent revision bump, when known.
  MediaProgressChange? get lastChange => _lastChange;

  void _notifyChange({
    MediaKind? kind,
    String? collectionId,
    bool finishedChanged = true,
    bool speedChanged = false,
  }) {
    _lastChange = (
      kind: kind,
      collectionId: collectionId,
      finishedChanged: finishedChanged,
      speedChanged: speedChanged,
    );
    _revision.value++;
  }

  Future<Database> _open() async =>
      _given ??
      await _database.getOrCreate(
        () => sqlite.openAppDatabase(
          'media_progress.db',
          version: _version,
          onCreate: _create,
          onUpgrade: _upgrade,
          onOpen: _onOpen,
        ),
      );

  static Future<void> _onOpen(Database db) async {
    await db.execute(
      'CREATE INDEX IF NOT EXISTS idx_progress_kind_finished '
      'ON progress(kind, finished, collection_id)',
    );
  }

  static Future<void> _create(Database db, int version) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS progress (
        media_id TEXT PRIMARY KEY,
        kind TEXT NOT NULL,
        collection_id TEXT NOT NULL DEFAULT '',
        position_ms INTEGER NOT NULL DEFAULT 0,
        duration_ms INTEGER NOT NULL DEFAULT 0,
        finished INTEGER NOT NULL DEFAULT 0,
        updated_at INTEGER NOT NULL
      )
    ''');
    await db.execute(
      'CREATE INDEX IF NOT EXISTS idx_progress_collection '
      'ON progress(collection_id, updated_at DESC)',
    );
    await db.execute(
      'CREATE INDEX IF NOT EXISTS idx_progress_recent '
      'ON progress(finished, updated_at DESC)',
    );
    await _onOpen(db);
    await db.execute('''
      CREATE TABLE IF NOT EXISTS collection_prefs (
        collection_id TEXT PRIMARY KEY,
        speed REAL
      )
    ''');
  }

  static Future<void> _upgrade(Database db, int oldVersion, int _) =>
      _create(db, _version);

  /// Opens [path] with this schema through [factory], for host tests.
  @visibleForTesting
  static Future<Database> openWithFactory(
    DatabaseFactory factory,
    String path,
  ) => factory.openDatabase(
    path,
    options: OpenDatabaseOptions(
      version: _version,
      onCreate: _create,
      onUpgrade: _upgrade,
    ),
  );

  Future<MediaProgress?> read(String mediaId) async {
    final db = await _open();
    final rows = await db.query(
      'progress',
      where: 'media_id = ?',
      whereArgs: [mediaId],
      limit: 1,
    );
    return rows.isEmpty ? null : MediaProgress._fromRow(rows.first);
  }

  /// Records that [mediaId] plays at [position]. Reaching the end marks it
  /// finished; playing a finished item again from earlier reopens it.
  Future<void> save({
    required String mediaId,
    required MediaKind kind,
    String collectionId = '',
    required Duration position,
    Duration? duration,
    DateTime? now,
  }) async {
    if (kind.isSong || kind.isLive) return;
    final length = duration ?? Duration.zero;
    final isFinished = MediaProgress.reachesEnd(position, length);
    final previousFinished = _knownFinished[mediaId];
    final db = await _open();
    await db.insert('progress', {
      'media_id': mediaId,
      'kind': kind.name,
      'collection_id': collectionId,
      'position_ms': math.max(0, position.inMilliseconds),
      'duration_ms': math.max(0, length.inMilliseconds),
      'finished': isFinished ? 1 : 0,
      'updated_at': (now ?? DateTime.now()).millisecondsSinceEpoch,
    }, conflictAlgorithm: ConflictAlgorithm.replace);
    _knownFinished[mediaId] = isFinished;
    _notifyChange(
      kind: kind,
      collectionId: collectionId,
      finishedChanged:
          previousFinished == null || previousFinished != isFinished,
    );
  }

  /// Marks [mediaId] heard or not heard by hand. Not heard also forgets
  /// its position.
  Future<void> setFinished({
    required String mediaId,
    required MediaKind kind,
    String collectionId = '',
    required bool finished,
    Duration? duration,
    DateTime? now,
  }) async {
    if (kind.isSong || kind.isLive) return;
    final db = await _open();
    final known = await read(mediaId);
    final length = duration ?? known?.duration ?? Duration.zero;
    await db.insert('progress', {
      'media_id': mediaId,
      'kind': kind.name,
      'collection_id': collectionId,
      'position_ms': finished ? known?.position.inMilliseconds ?? 0 : 0,
      'duration_ms': length.inMilliseconds,
      'finished': finished ? 1 : 0,
      'updated_at': (now ?? DateTime.now()).millisecondsSinceEpoch,
    }, conflictAlgorithm: ConflictAlgorithm.replace);
    final previousFinished = _knownFinished[mediaId] ?? known?.finished;
    _knownFinished[mediaId] = finished;
    _notifyChange(
      kind: kind,
      collectionId: collectionId,
      finishedChanged: previousFinished == null || previousFinished != finished,
    );
  }

  /// Marks many items of one collection heard or not heard in one SQLite
  /// transaction and a single revision notification.
  Future<void> setFinishedBatch({
    required List<({String mediaId, Duration? duration})> items,
    required MediaKind kind,
    String collectionId = '',
    required bool finished,
    DateTime? now,
  }) async {
    if (kind.isSong || kind.isLive || items.isEmpty) return;
    final db = await _open();
    final existing = collectionId.isNotEmpty
        ? await forCollection(collectionId)
        : const <String, MediaProgress>{};
    final timestamp = (now ?? DateTime.now()).millisecondsSinceEpoch;
    await db.transaction((txn) async {
      final batch = txn.batch();
      for (final item in items) {
        final known = existing[item.mediaId];
        final length = item.duration ?? known?.duration ?? Duration.zero;
        batch.insert('progress', {
          'media_id': item.mediaId,
          'kind': kind.name,
          'collection_id': collectionId,
          'position_ms': finished ? known?.position.inMilliseconds ?? 0 : 0,
          'duration_ms': length.inMilliseconds,
          'finished': finished ? 1 : 0,
          'updated_at': timestamp,
        }, conflictAlgorithm: ConflictAlgorithm.replace);
      }
      await batch.commit(noResult: true);
    });
    for (final item in items) {
      _knownFinished[item.mediaId] = finished;
    }
    _notifyChange(
      kind: kind,
      collectionId: collectionId,
      finishedChanged: true,
    );
  }

  /// Every stored item of [collectionId], by media id.
  Future<Map<String, MediaProgress>> forCollection(String collectionId) async {
    final db = await _open();
    final rows = await db.query(
      'progress',
      where: 'collection_id = ?',
      whereArgs: [collectionId],
    );
    final result = <String, MediaProgress>{};
    for (final row in rows) {
      final progress = MediaProgress._fromRow(row);
      result[progress.mediaId] = progress;
      _knownFinished[progress.mediaId] = progress.finished;
    }
    return result;
  }

  /// Every stored item across [collectionIds], grouped by collection id in
  /// chunked SQLite queries.
  Future<Map<String, Map<String, MediaProgress>>> forCollections(
    Iterable<String> collectionIds,
  ) async {
    final ids = collectionIds.toSet().toList(growable: false);
    if (ids.isEmpty) return const {};
    final db = await _open();
    final grouped = <String, Map<String, MediaProgress>>{};
    for (var start = 0; start < ids.length; start += _queryChunk) {
      final chunk = ids.sublist(
        start,
        math.min(start + _queryChunk, ids.length),
      );
      final placeholders = List.filled(chunk.length, '?').join(',');
      final rows = await db.query(
        'progress',
        where: 'collection_id IN ($placeholders)',
        whereArgs: chunk,
      );
      for (final row in rows) {
        final progress = MediaProgress._fromRow(row);
        (grouped[progress.collectionId] ??=
                <String, MediaProgress>{})[progress.mediaId] =
            progress;
        _knownFinished[progress.mediaId] = progress.finished;
      }
    }
    return grouped;
  }

  /// Number of finished items per collection id, optionally limited to [kind].
  Future<Map<String, int>> finishedCountsByCollection({MediaKind? kind}) async {
    final db = await _open();
    final rows = await db.rawQuery(
      kind == null
          ? 'SELECT collection_id, COUNT(*) AS total FROM progress '
                'WHERE finished = 1 GROUP BY collection_id'
          : 'SELECT collection_id, COUNT(*) AS total FROM progress '
                'WHERE kind = ? AND finished = 1 GROUP BY collection_id',
      kind == null ? null : [kind.name],
    );
    return {
      for (final row in rows)
        row['collection_id']! as String: (row['total'] as num?)?.toInt() ?? 0,
    };
  }

  /// The item of [collectionId] the listener touched last.
  Future<MediaProgress?> latestInCollection(String collectionId) async {
    final db = await _open();
    final rows = await db.query(
      'progress',
      where: 'collection_id = ?',
      whereArgs: [collectionId],
      orderBy: 'updated_at DESC',
      limit: 1,
    );
    return rows.isEmpty ? null : MediaProgress._fromRow(rows.first);
  }

  /// Started and not finished, newest first: what there is to continue.
  Future<List<MediaProgress>> unfinished({
    MediaKind? kind,
    int limit = 20,
  }) async {
    final db = await _open();
    final rows = await db.query(
      'progress',
      where: kind == null
          ? 'finished = 0 AND position_ms > 0'
          : 'finished = 0 AND position_ms > 0 AND kind = ?',
      whereArgs: kind == null ? null : [kind.name],
      orderBy: 'updated_at DESC',
      limit: limit,
    );
    return [for (final row in rows) MediaProgress._fromRow(row)];
  }

  Future<void> remove(String mediaId) async {
    final db = await _open();
    final removed = await db.delete(
      'progress',
      where: 'media_id = ?',
      whereArgs: [mediaId],
    );
    if (removed > 0) {
      _knownFinished.remove(mediaId);
      _notifyChange(finishedChanged: true);
    }
  }

  /// Forgets a show or book: its items and its speed.
  Future<void> removeCollection(String collectionId) async {
    final db = await _open();
    await db.transaction((txn) async {
      await txn.delete(
        'progress',
        where: 'collection_id = ?',
        whereArgs: [collectionId],
      );
      await txn.delete(
        'collection_prefs',
        where: 'collection_id = ?',
        whereArgs: [collectionId],
      );
    });
    _knownFinished.clear();
    _notifyChange(collectionId: collectionId, finishedChanged: true);
  }

  /// The speed [collectionId] plays at; null follows the app's speed.
  Future<double?> speedFor(String collectionId) async {
    if (collectionId.isEmpty) return null;
    final db = await _open();
    final rows = await db.query(
      'collection_prefs',
      columns: ['speed'],
      where: 'collection_id = ?',
      whereArgs: [collectionId],
      limit: 1,
    );
    return rows.isEmpty ? null : (rows.first['speed'] as num?)?.toDouble();
  }

  Future<void> setSpeed(String collectionId, double? speed) async {
    if (collectionId.isEmpty) return;
    final db = await _open();
    await db.insert('collection_prefs', {
      'collection_id': collectionId,
      'speed': speed,
    }, conflictAlgorithm: ConflictAlgorithm.replace);
    _notifyChange(
      collectionId: collectionId,
      finishedChanged: false,
      speedChanged: true,
    );
  }

  /// Every stored item of [kind] and the speeds of its shows or books, for
  /// the app's backup. Empty when there are none.
  Future<Map<String, Object?>> exportJson(MediaKind kind) async {
    final db = await _open();
    final rows = await db.query(
      'progress',
      columns: _backupColumns,
      where: 'kind = ?',
      whereArgs: [kind.name],
    );
    final speeds = await db.query(
      'collection_prefs',
      where: 'speed IS NOT NULL AND collection_id LIKE ?',
      whereArgs: [kind == MediaKind.episode ? 'podcast:%' : 'book:%'],
    );
    return {
      if (rows.isNotEmpty) 'progress': rows,
      if (speeds.isNotEmpty)
        'speeds': {
          for (final row in speeds)
            row['collection_id']! as String: row['speed'],
        },
    };
  }

  static const _backupColumns = [
    'media_id',
    'collection_id',
    'position_ms',
    'duration_ms',
    'finished',
    'updated_at',
  ];

  /// Puts back what [exportJson] saved for [kind]. An item played here later
  /// than in the backup keeps its place.
  Future<void> restoreFromBackup(
    MediaKind kind,
    Map<Object?, Object?> json,
  ) async {
    final progress = json['progress'];
    final speeds = json['speeds'];
    final rows = [
      if (progress is List)
        for (final entry in progress) ?_rowFromBackup(kind, entry),
    ];
    final speedRows = [
      if (speeds is Map)
        for (final MapEntry(:key, :value) in speeds.entries)
          if (key is String && key.isNotEmpty && value is num)
            {'collection_id': key, 'speed': playbackSpeedFromJson(value)},
    ];
    if (rows.isEmpty && speedRows.isEmpty) return;
    final db = await _open();
    await db.transaction((txn) async {
      final batch = txn.batch();
      for (final row in rows) {
        batch.update(
          'progress',
          row,
          where: 'media_id = ? AND updated_at < ?',
          whereArgs: [row['media_id'], row['updated_at']],
        );
        batch.insert(
          'progress',
          row,
          conflictAlgorithm: ConflictAlgorithm.ignore,
        );
      }
      for (final row in speedRows) {
        batch.insert(
          'collection_prefs',
          row,
          conflictAlgorithm: ConflictAlgorithm.replace,
        );
      }
      await batch.commit(noResult: true);
    });
    _knownFinished.clear();
    if (rows.isNotEmpty) _notifyChange(kind: kind);
    if (speedRows.isNotEmpty) {
      _notifyChange(kind: kind, finishedChanged: false, speedChanged: true);
    }
  }

  /// A stored row from a backup's [entry], or null when it is damaged.
  static Map<String, Object?>? _rowFromBackup(MediaKind kind, Object? entry) {
    if (entry is! Map) return null;
    final id = entry['media_id'], collection = entry['collection_id'];
    final updated = entry['updated_at'];
    if (id is! String || id.isEmpty || updated is! int) return null;
    int milliseconds(String key) {
      final value = entry[key];
      return value is int && value > 0 ? value : 0;
    }

    return {
      'media_id': id,
      'kind': kind.name,
      'collection_id': collection is String ? collection : '',
      'position_ms': milliseconds('position_ms'),
      'duration_ms': milliseconds('duration_ms'),
      'finished': entry['finished'] == 1 ? 1 : 0,
      'updated_at': updated,
    };
  }
}
