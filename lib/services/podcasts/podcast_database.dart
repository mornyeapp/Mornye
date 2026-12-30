import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:mornye/services/podcasts/podcast_models.dart';
import 'package:mornye/services/sqlite_helpers.dart' as sqlite;
import 'package:sqflite/sqflite.dart';

/// What the app knows about a stored episode besides its feed data.
@immutable
class PodcastEpisodeRecord {
  const PodcastEpisodeRecord({
    required this.episode,
    this.isNew = false,
    this.downloadedPath,
    this.downloadState,
  });

  final PodcastEpisode episode;

  /// Found by a refresh and not yet seen.
  final bool isNew;

  /// The finished download, when there is one.
  final String? downloadedPath;

  /// The download phase saved across restarts: `queued`, `done` or `failed`.
  final String? downloadState;

  String get id => episode.id;
}

@immutable
class PodcastShowCounts {
  const PodcastShowCounts({this.episodes = 0, this.newEpisodes = 0});

  final int episodes;
  final int newEpisodes;
}

/// Followed shows and their episodes (`podcasts.db`). A show that is only
/// previewed is never written here.
class PodcastDatabase {
  PodcastDatabase._() : _given = null;

  @visibleForTesting
  PodcastDatabase.withDatabase(Database database) : _given = database;

  static final instance = PodcastDatabase._();

  static const _version = 1;
  final Database? _given;
  final _database = sqlite.SingleFlightInitializer<Database>();

  Future<Database> _open() async =>
      _given ??
      await _database.getOrCreate(
        () => sqlite.openAppDatabase(
          'podcasts.db',
          version: _version,
          onCreate: _create,
          onUpgrade: _upgrade,
          onOpen: _onOpen,
        ),
      );

  static Future<void> _onOpen(Database db) async {
    await db.execute(
      'CREATE INDEX IF NOT EXISTS idx_episodes_show_new '
      'ON episodes(show_id, is_new)',
    );
  }

  static Future<void> _create(Database db, int version) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS shows (
        id TEXT PRIMARY KEY,
        show_json TEXT NOT NULL,
        subscribed_at INTEGER NOT NULL
      )
    ''');
    await db.execute(
      'CREATE INDEX IF NOT EXISTS idx_shows_subscribed '
      'ON shows(subscribed_at DESC)',
    );
    await db.execute('''
      CREATE TABLE IF NOT EXISTS episodes (
        id TEXT PRIMARY KEY,
        show_id TEXT NOT NULL,
        published_at INTEGER NOT NULL DEFAULT 0,
        is_new INTEGER NOT NULL DEFAULT 0,
        downloaded_path TEXT,
        download_state TEXT,
        episode_json TEXT NOT NULL
      )
    ''');
    await db.execute(
      'CREATE INDEX IF NOT EXISTS idx_episodes_show_date '
      'ON episodes(show_id, published_at DESC)',
    );
    await db.execute(
      'CREATE INDEX IF NOT EXISTS idx_episodes_date '
      'ON episodes(published_at DESC)',
    );
    await db.execute(
      'CREATE INDEX IF NOT EXISTS idx_episodes_download '
      'ON episodes(download_state) WHERE download_state IS NOT NULL',
    );
    await _onOpen(db);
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
      // Keeps an in-memory test database apart from others in the run.
      singleInstance: false,
    ),
  );

  /// Followed shows, the latest followed first.
  Future<List<PodcastShow>> shows() async {
    final db = await _open();
    final rows = await db.query('shows', orderBy: 'subscribed_at DESC');
    return [
      for (final row in rows) ?PodcastShow.fromJson(_json(row['show_json'])),
    ];
  }

  Future<PodcastShow?> show(String id) async {
    final db = await _open();
    final rows = await db.query(
      'shows',
      where: 'id = ?',
      whereArgs: [id],
      limit: 1,
    );
    return rows.isEmpty
        ? null
        : PodcastShow.fromJson(_json(rows.first['show_json']));
  }

  /// Saves a followed [show]; one without a follow date gets now.
  Future<void> putShow(PodcastShow show) async {
    final db = await _open();
    await _putShow(db, show);
  }

  /// Saves [show] only while it is still followed.
  Future<bool> updateShow(PodcastShow show) async =>
      _updateShow(await _open(), show);

  static Map<String, Object?> _row(PodcastShow show) {
    final followed = show.subscribedAt ?? DateTime.now();
    final stored = show.copyWith(subscribedAt: followed);
    return {
      'id': show.id,
      'show_json': jsonEncode(stored.toJson()),
      'subscribed_at': followed.millisecondsSinceEpoch,
    };
  }

  static Future<void> _putShow(DatabaseExecutor db, PodcastShow show) =>
      db.insert(
        'shows',
        _row(show),
        conflictAlgorithm: ConflictAlgorithm.replace,
      );

  static Future<bool> _updateShow(DatabaseExecutor db, PodcastShow show) async {
    final changed = await db.update(
      'shows',
      _row(show),
      where: 'id = ?',
      whereArgs: [show.id],
    );
    return changed > 0;
  }

  /// Saves [show] and merges [episodes] in one transaction. Episodes not
  /// stored yet are added, marked new when [markNew]; stored ones get the
  /// feed's latest data and keep their new mark and download. Episodes the
  /// feed no longer lists stay. Returns the added episodes. With
  /// [onlyFollowed], a show unfollowed in the meantime stays away.
  Future<List<PodcastEpisode>> saveFeed(
    PodcastShow show,
    List<PodcastEpisode> episodes, {
    required bool markNew,
    bool onlyFollowed = false,
  }) async {
    final db = await _open();
    // A feed can hold hundreds of episodes with their notes.
    final encoded = episodes.length < 50
        ? _encode(episodes)
        : await compute(_encode, episodes);
    return db.transaction((txn) async {
      if (!onlyFollowed) {
        await _putShow(txn, show);
      } else if (!await _updateShow(txn, show)) {
        return const [];
      }
      final known = <String>{
        for (final row in await txn.query(
          'episodes',
          columns: ['id'],
          where: 'show_id = ?',
          whereArgs: [show.id],
        ))
          row['id']! as String,
      };
      final added = <PodcastEpisode>[];
      final batch = txn.batch();
      for (final (index, episode) in episodes.indexed) {
        final published = episode.published?.millisecondsSinceEpoch ?? 0;
        final json = encoded[index];
        if (known.contains(episode.id)) {
          // Most feeds change in one episode; leave the others unwritten.
          batch.rawUpdate(
            'UPDATE episodes SET published_at = ?1, episode_json = ?2 '
            'WHERE id = ?3 AND (published_at != ?1 OR episode_json != ?2)',
            [published, json, episode.id],
          );
        } else {
          batch.insert('episodes', {
            'id': episode.id,
            'show_id': show.id,
            'published_at': published,
            'is_new': markNew ? 1 : 0,
            'episode_json': json,
          }, conflictAlgorithm: ConflictAlgorithm.ignore);
          known.add(episode.id);
          added.add(episode);
        }
      }
      await batch.commit(noResult: true);
      return added;
    });
  }

  static List<String> _encode(List<PodcastEpisode> episodes) => [
    for (final episode in episodes) jsonEncode(episode.toJson()),
  ];

  /// Forgets a show and all its episodes.
  Future<void> deleteShow(String showId) async {
    final db = await _open();
    await db.transaction((txn) async {
      await txn.delete('episodes', where: 'show_id = ?', whereArgs: [showId]);
      await txn.delete('shows', where: 'id = ?', whereArgs: [showId]);
    });
  }

  /// Episodes of [showId] by date.
  Future<List<PodcastEpisodeRecord>> episodesOf(
    String showId, {
    bool newestFirst = true,
    int? limit,
    int? offset,
  }) async {
    final db = await _open();
    final rows = await db.query(
      'episodes',
      where: 'show_id = ?',
      whereArgs: [showId],
      orderBy: newestFirst
          ? 'published_at DESC, rowid ASC'
          : 'published_at ASC, rowid DESC',
      limit: limit,
      offset: offset,
    );
    return _records(rows);
  }

  /// The newest episodes across followed shows.
  Future<List<PodcastEpisodeRecord>> latest({int limit = 50}) async {
    final db = await _open();
    final rows = await db.query(
      'episodes',
      orderBy: 'published_at DESC, rowid ASC',
      limit: limit,
    );
    return _records(rows);
  }

  Future<PodcastEpisodeRecord?> episode(String id) async {
    final db = await _open();
    final rows = await db.query(
      'episodes',
      where: 'id = ?',
      whereArgs: [id],
      limit: 1,
    );
    final records = _records(rows);
    return records.isEmpty ? null : records.first;
  }

  /// The stored episodes among [ids], in the order of [ids].
  Future<List<PodcastEpisodeRecord>> episodesByIds(List<String> ids) async {
    if (ids.isEmpty) return const [];
    final db = await _open();
    final byId = <String, PodcastEpisodeRecord>{};
    for (var start = 0; start < ids.length; start += 500) {
      final chunk = ids.sublist(start, (start + 500).clamp(0, ids.length));
      final rows = await db.query(
        'episodes',
        where: 'id IN (${List.filled(chunk.length, '?').join(',')})',
        whereArgs: chunk,
      );
      for (final record in _records(rows)) {
        byId[record.id] = record;
      }
    }
    return [for (final id in ids) ?byId[id]];
  }

  /// Episode and new counts of every followed show.
  Future<Map<String, PodcastShowCounts>> counts() async {
    final db = await _open();
    final rows = await db.rawQuery(
      'SELECT show_id, COUNT(*) AS total, SUM(is_new) AS fresh '
      'FROM episodes GROUP BY show_id',
    );
    return {
      for (final row in rows)
        row['show_id']! as String: PodcastShowCounts(
          episodes: (row['total'] as num?)?.toInt() ?? 0,
          newEpisodes: (row['fresh'] as num?)?.toInt() ?? 0,
        ),
    };
  }

  /// Clears the new mark of every episode of [showId]. Returns whether any
  /// was new.
  Future<bool> clearNewOfShow(String showId) async {
    final db = await _open();
    final changed = await db.update(
      'episodes',
      {'is_new': 0},
      where: 'show_id = ? AND is_new = 1',
      whereArgs: [showId],
    );
    return changed > 0;
  }

  Future<bool> clearNew(String episodeId) async {
    final db = await _open();
    final changed = await db.update(
      'episodes',
      {'is_new': 0},
      where: 'id = ? AND is_new = 1',
      whereArgs: [episodeId],
    );
    return changed > 0;
  }

  /// Records the download of [episodeId]: [state] null forgets it.
  Future<void> setDownload(
    String episodeId, {
    String? state,
    String? path,
  }) async {
    final db = await _open();
    await db.update(
      'episodes',
      {'download_state': state, 'downloaded_path': path},
      where: 'id = ?',
      whereArgs: [episodeId],
    );
  }

  /// Finished download paths of [showId], keyed by episode id.
  Future<Map<String, String>> downloadedPathsOfShow(String showId) async {
    final db = await _open();
    final rows = await db.query(
      'episodes',
      columns: ['id', 'downloaded_path'],
      where:
          'show_id = ? AND download_state = ? AND downloaded_path IS NOT NULL',
      whereArgs: [showId, 'done'],
    );
    return {
      for (final row in rows)
        if (row['downloaded_path'] case final String path when path.isNotEmpty)
          row['id']! as String: path,
    };
  }

  /// Episodes with a saved download phase, optionally of one [state].
  Future<List<PodcastEpisodeRecord>> downloads({String? state}) async {
    final db = await _open();
    final rows = await db.query(
      'episodes',
      where: state == null
          ? 'download_state IS NOT NULL'
          : 'download_state = ?',
      whereArgs: state == null ? null : [state],
      orderBy: 'published_at DESC',
    );
    return _records(rows);
  }

  static List<PodcastEpisodeRecord> _records(List<Map<String, Object?>> rows) =>
      [
        for (final row in rows)
          if (PodcastEpisode.fromJson(_json(row['episode_json']))
              case final episode?)
            PodcastEpisodeRecord(
              episode: episode,
              isNew: row['is_new'] == 1,
              downloadedPath: row['downloaded_path'] as String?,
              downloadState: row['download_state'] as String?,
            ),
      ];

  static Object? _json(Object? value) {
    if (value is! String) return null;
    try {
      return jsonDecode(value);
    } on FormatException {
      return null;
    }
  }
}
