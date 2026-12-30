import 'dart:async';

import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:mornye/services/cover_store.dart';
import 'package:mornye/services/link/sync/link_history_sync_schema.dart';
import 'package:mornye/services/listening_cover_store.dart';
import 'package:mornye/services/sqlite_helpers.dart' as sqlite;
import 'package:mornye/utils/artist_utils.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/utils/library_artist_name.dart';
import 'package:mornye/utils/logger.dart';
import 'package:mornye/utils/string_utils.dart';
import 'package:sqflite/sqflite.dart';

final _log = AppLogger('ListeningStatistics');

String listeningDay(DateTime date) =>
    '${date.year.toString().padLeft(4, '0')}-'
    '${date.month.toString().padLeft(2, '0')}-'
    '${date.day.toString().padLeft(2, '0')}';

class ListeningTrack {
  const ListeningTrack({
    required this.key,
    required this.title,
    required this.artist,
    required this.album,
    this.artwork,
    this.displayedArtwork,
  });

  /// The track of a `listening` row, with [fallbackArtwork] when the row has
  /// no cover. Older builds recorded loopback URLs and temporary files,
  /// which read as no artwork, so the fallback shows instead of a broken
  /// image until the song plays again.
  factory ListeningTrack.fromRow(
    Map<String, Object?> row, {
    String? fallbackArtwork,
  }) => ListeningTrack(
    key: row['track_key'] as String,
    title: row['title'] as String,
    artist: row['artist'] as String,
    album: row['album'] as String,
    artwork:
        durableCoverReference(
          normalizeStoredCoverReference(row['artwork'] as String?),
        ) ??
        fallbackArtwork,
  );

  final String key;
  final String title;
  final String artist;
  final String album;
  final String? artwork;

  /// A temporary cover visible to the player. Never written or synced.
  final Uri? displayedArtwork;
}

class ListeningTotal {
  const ListeningTotal(this.track, this.milliseconds, this.plays);

  final ListeningTrack track;
  final int milliseconds;
  final int plays;
}

class ListeningSummary {
  const ListeningSummary({
    this.milliseconds = 0,
    this.plays = 0,
    this.tracks = const [],
    this.artists = const {},
    this.days = const {},
  });

  final int milliseconds;
  final int plays;
  final List<ListeningTotal> tracks;
  final Map<String, int> artists;
  final Map<String, int> days;

  static final Expando<Map<String, String>> _artistArtworkCache =
      Expando<Map<String, String>>('ListeningSummary.artistArtwork');

  Map<String, String> get artistArtwork {
    final cached = _artistArtworkCache[this];
    if (cached != null) return cached;
    final artwork = <String, String>{};
    final listeningTime = <String, int>{};
    for (final total in tracks) {
      final cover = total.track.artwork;
      if (cover == null) continue;
      for (final artist in splitArtistTagValues(total.track.artist)) {
        if (listeningTime.containsKey(artist) &&
            total.milliseconds <= listeningTime[artist]!) {
          continue;
        }
        artwork[artist] = cover;
        listeningTime[artist] = total.milliseconds;
      }
    }
    _artistArtworkCache[this] = artwork;
    return artwork;
  }

  /// A summary of daily [rows]; each song keeps its last row's details.
  /// [readListeningSummary] is the reader the app uses.
  @visibleForTesting
  factory ListeningSummary.fromRows(List<Map<String, Object?>> rows) {
    final tracks = <String, ListeningTotal>{};
    final artists = <String, int>{};
    final days = <String, int>{};
    var milliseconds = 0;
    var plays = 0;
    for (final row in rows) {
      final time = row['milliseconds'] as int;
      final count = row['plays'] as int;
      final key = row['track_key'] as String;
      final artist = row['artist'] as String;
      final day = row['day'] as String;
      milliseconds += time;
      plays += count;
      tracks[key] = ListeningTotal(
        ListeningTrack.fromRow(row),
        (tracks[key]?.milliseconds ?? 0) + time,
        (tracks[key]?.plays ?? 0) + count,
      );
      for (final name in splitArtistTagValues(artist)) {
        artists[name] = (artists[name] ?? 0) + time;
      }
      days[day] = (days[day] ?? 0) + time;
    }
    final ranked = tracks.values.toList()
      ..sort((a, b) => b.milliseconds.compareTo(a.milliseconds));
    return ListeningSummary(
      milliseconds: milliseconds,
      plays: plays,
      tracks: ranked,
      artists: artists,
      days: days,
    );
  }
}

class ListeningDelta {
  ListeningDelta(this.day, this.track, this.milliseconds, this.plays);

  final String day;
  ListeningTrack track;
  Future<String?>? _thumbnail;
  int milliseconds;
  int plays;
}

/// Uses elapsed time, never a change in seek position. Pauses and buffering
/// stop accrual; a play is counted once after 30 seconds in that session.
class ListeningRecorder {
  ListeningRecorder({
    required this.write,
    required this.elapsed,
    required this.now,
    this.covers,
    this.longestGap,
  });

  final Future<void> Function(List<ListeningDelta>) write;
  final Duration Function() elapsed;
  final DateTime Function() now;
  final ListeningCoverStore? covers;

  /// The player calls [flush] every 10 seconds, so with a longer gap than
  /// this the computer slept with the song still playing, and none of the
  /// gap counts. Windows runs [elapsed] on through sleep and hibernation.
  final Duration? longestGap;

  (String, String?, Uri?)? _coverFor;
  Future<String?>? _thumbnail;
  bool _retryCover = false;
  final Map<(String, String), ListeningDelta> _pending = {};
  Future<void> _writeTail = Future<void>.value();
  int _writing = 0;
  ListeningTrack? _track;
  Duration? _lastElapsed;
  DateTime? _lastDate;
  bool _playing = false;
  bool _enabled = true;
  bool _clearing = false;
  int _sessionMilliseconds = 0;
  bool _counted = false;

  /// Nothing plays, nothing waits to be written and no write can still fail
  /// and return its time: [flush] has no work.
  bool get idle => !_playing && _pending.isEmpty && _writing == 0;

  void update(
    ListeningTrack? track, {
    required bool playing,
    bool ended = false,
  }) {
    checkpoint();
    if (_track?.key != track?.key || ended) {
      _sessionMilliseconds = 0;
      _counted = false;
      _coverFor = null;
      _thumbnail = null;
    }
    _track = track;
    _playing = playing && !ended;
    _lastElapsed = elapsed();
    _lastDate = now();
    if (track != null && _enabled && !_clearing) {
      // Artwork can arrive after the first playback event, even as a
      // track is paused. Refresh an already buffered row without counting
      // the same listening time twice.
      final pending = _pending[(listeningDay(_lastDate!), track.key)];
      if (_playing || pending != null) _remember(track, pending);
    }
  }

  void _remember(ListeningTrack track, ListeningDelta? pending) {
    if (track.artwork == null && track.displayedArtwork == null) return;
    if (pending != null &&
        (track.artwork != null || pending.track.artwork == null)) {
      pending.track = track;
    }
    if (covers == null) return;
    final key = (track.key, track.artwork, track.displayedArtwork);
    final first = _coverFor != key;
    if (first || _retryCover) {
      _coverFor = key;
      _retryCover = false;
      _thumbnail = covers!
          .keep(track.artwork, track.displayedArtwork?.toString())
          .then((name) {
            // A network image may still be entering the normal cover cache.
            // Check once more on a later playback event, without a new fetch.
            if (first && name == null && _coverFor == key) _retryCover = true;
            return name;
          });
    }
    final thumbnail = _thumbnail;
    if (pending != null && thumbnail != null) {
      final earlier = pending._thumbnail;
      pending._thumbnail = earlier == null
          ? thumbnail
          : thumbnail.then((name) async => name ?? await earlier);
      _thumbnail = null;
    }
  }

  void setEnabled(bool enabled) {
    checkpoint();
    _enabled = enabled;
    _lastElapsed = elapsed();
    _lastDate = now();
  }

  void checkpoint() {
    final end = elapsed();
    final date = now();
    final previous = _lastElapsed;
    final startDate = _lastDate;
    _lastElapsed = end;
    _lastDate = date;
    final track = _track;
    if (!_enabled ||
        _clearing ||
        !_playing ||
        track == null ||
        previous == null) {
      return;
    }
    var time = (end - previous).inMilliseconds;
    final longest = longestGap;
    if (time <= 0 || longest != null && end - previous > longest) return;
    // Keep a midnight boundary in the correct day without letting wall-clock
    // adjustments manufacture extra listening time.
    var cursor = startDate ?? date;
    while (time > 0) {
      final midnight = DateTime(cursor.year, cursor.month, cursor.day + 1);
      final remaining = midnight.difference(cursor).inMilliseconds;
      final chunk = remaining > 0 && remaining < time ? remaining : time;
      final day = listeningDay(cursor);
      final delta = _pending.putIfAbsent((
        day,
        track.key,
      ), () => ListeningDelta(day, track, 0, 0));
      _remember(track, delta);
      delta.milliseconds += chunk;
      _sessionMilliseconds += chunk;
      if (!_counted && _sessionMilliseconds >= 30000) {
        delta.plays++;
        _counted = true;
      }
      time -= chunk;
      cursor = midnight;
    }
  }

  Future<void> flush() {
    if (_clearing) return _writeTail;
    checkpoint();
    final batch = _pending.values.toList(growable: false);
    _pending.clear();
    if (batch.isNotEmpty) _writing++;
    _writeTail = _writeTail.then((_) async {
      if (batch.isEmpty) return;
      try {
        await write(batch);
      } catch (error) {
        // A transient database failure must neither crash playback nor lose
        // the buffered time. Retry with the next normal checkpoint.
        for (final delta in _clearing ? <ListeningDelta>[] : batch) {
          final existing = _pending[(delta.day, delta.track.key)];
          if (existing == null) {
            _pending[(delta.day, delta.track.key)] = delta;
          } else {
            existing.milliseconds += delta.milliseconds;
            existing.plays += delta.plays;
            existing._thumbnail ??= delta._thumbnail;
          }
        }
        _log.w('Could not persist listening statistics: $error');
      } finally {
        _writing--;
      }
    });
    return _writeTail;
  }

  Future<void> clear(Future<void> Function() clearStore) async {
    if (_clearing) return;
    _clearing = true;
    _pending.clear();
    _coverFor = null;
    _thumbnail = null;
    final operation = _writeTail.then((_) => clearStore());
    _writeTail = operation.catchError((Object error) {
      _log.w('Could not clear listening statistics: $error');
    });
    try {
      await operation;
      _sessionMilliseconds = 0;
      _counted = false;
    } finally {
      _lastElapsed = elapsed();
      _lastDate = now();
      _clearing = false;
    }
  }
}

class ListeningStatisticsStore {
  static final instance = ListeningStatisticsStore._();
  ListeningStatisticsStore._();

  final _database = sqlite.SingleFlightInitializer<Database>();

  /// v2 adds Mornye Link change tracking beside the `listening` table.
  static const _version = 2;

  Future<Database> _open() => _database.getOrCreate(
    () => sqlite.openAppDatabase(
      'listening_statistics.db',
      version: _version,
      onCreate: _create,
      onUpgrade: _upgrade,
      onOpen: _onOpen,
    ),
  );

  static Future<void> _create(Database db, int version) async {
    await db.execute('''
      CREATE TABLE listening (
        day TEXT NOT NULL,
        track_key TEXT NOT NULL,
        title TEXT NOT NULL,
        artist TEXT NOT NULL,
        album TEXT NOT NULL,
        artwork TEXT,
        milliseconds INTEGER NOT NULL DEFAULT 0,
        plays INTEGER NOT NULL DEFAULT 0,
        PRIMARY KEY (day, track_key)
      )
    ''');
    await _ensureIndexes(db);
    await createLinkHistorySyncSchema(db);
  }

  static Future<void> _onOpen(Database db) => _ensureIndexes(db);

  static Future<void> _ensureIndexes(Database db) async {
    await db.execute(
      'CREATE INDEX IF NOT EXISTS idx_listening_album '
      'ON listening(album COLLATE NOCASE, track_key)',
    );
    // Local cache only. Keep the full resolution reference in listening
    // and keep private filenames out of backups and Link counters.
    await db.execute(
      'CREATE TABLE IF NOT EXISTS listening_thumbnails ('
      'track_key TEXT PRIMARY KEY, name TEXT NOT NULL)',
    );
  }

  static Future<void> _upgrade(Database db, int oldVersion, int _) async {
    if (oldVersion < 2) await createLinkHistorySyncSchema(db);
  }

  /// Opens [path] with the statistics schema through [factory], for host
  /// tests that use FFI.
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
      onOpen: _onOpen,
    ),
  );

  /// The statistics database (Mornye Link history sync).
  Future<Database> get database => _open();

  Future<void> add(List<ListeningDelta> deltas) async =>
      writeListeningDeltas(await _open(), deltas);

  Future<ListeningSummary> load(DateTime start, DateTime end) async {
    final db = await _open();
    return readListeningSummary(db, start, end);
  }

  Future<List<ListeningTotal>> loadReplayableTracks(
    DateTime start,
    DateTime end, {
    required int limit,
    int offset = 0,
    bool latestFirst = false,
  }) async => readReplayableListeningTracks(
    await _open(),
    start,
    end,
    limit: limit,
    offset: offset,
    latestFirst: latestFirst,
  );

  Future<Map<String, int>> loadAlbumPlays(String album) async =>
      readAlbumPlays(await _open(), album);

  Future<ArtistPlays> loadArtistPlays(String artist) async =>
      readArtistPlays(await _open(), artist);

  Future<T> read<T>(Future<T> Function(DatabaseExecutor db) query) async =>
      query(await _open());

  /// Link can play directly from a paired Library without indexing that
  /// Library here. Only reuse sources this device itself has played. A key
  /// received through history sync belongs to the sending device.
  Future<Set<String>> locallyPlayedKeys(Iterable<String> keys) async {
    final wanted = keys.toSet();
    final own = <String>{};
    if (wanted.isEmpty) return own;
    final db = await _open();
    const limit = 400;
    for (var i = 0; i < wanted.length; i += limit) {
      final chunk = wanted.skip(i).take(limit).toList();
      final rows = await db.rawQuery(
        'SELECT DISTINCT track_key FROM $listeningSyncTable '
        'WHERE origin = (SELECT device_id FROM $listeningSyncStateTable WHERE id = 1) '
        'AND track_key IN (${List.filled(chunk.length, '?').join(',')}) '
        'AND (milliseconds > 0 OR plays > 0)',
        chunk,
      );
      own.addAll(rows.map((row) => row['track_key']! as String));
    }
    return own;
  }

  Future<void> removeSong(String key, DateTime start, DateTime end) async =>
      deleteListeningSong(await _open(), key, start, end);

  Future<void> clear() async {
    await (await _open()).transaction((txn) async {
      await txn.delete('listening');
      await txn.delete('listening_thumbnails');
    });
    try {
      await ListeningCoverStore.instance.clear();
    } on Object {
      _log.w('Could not clear listening thumbnails');
    }
  }

  /// The totals and every author's synced totals by table, for a backup.
  Future<Map<String, List<Map<String, Object?>>>> backupTables() async =>
      readListeningBackup(await _open());

  /// Replaces the totals with [tables] from a backup.
  Future<void> restoreTables(
    Map<String, List<Map<String, Object?>>> tables,
  ) async => restoreListeningBackup(await _open(), tables);
}

/// Deletes what was heard of the song [key] from [start] up to [end]. The
/// synced totals stay, so a paired device does not bring it back.
Future<void> deleteListeningSong(
  DatabaseExecutor db,
  String key,
  DateTime start,
  DateTime end,
) => db.delete(
  'listening',
  where: 'track_key = ? AND day >= ? AND day < ?',
  whereArgs: [key, listeningDay(start), listeningDay(end)],
);

const _backupTables = ['listening', listeningSyncTable];

/// The tables [restoreListeningBackup] puts back, by name.
Future<Map<String, List<Map<String, Object?>>>> readListeningBackup(
  DatabaseExecutor db,
) async => {
  for (final table in _backupTables)
    table: await db.query(table, orderBy: 'rowid'),
};

/// Replaces the totals with [tables]. Link's triggers stay quiet, since
/// restored totals are not new playback, and its sequence never goes back,
/// so a paired device still receives later growth.
Future<void> restoreListeningBackup(
  Database db,
  Map<String, List<Map<String, Object?>>> tables,
) => db.transaction((transaction) async {
  await transaction.rawUpdate(
    'UPDATE $listeningSyncStateTable SET applying = 1 WHERE id = 1',
  );
  for (final table in _backupTables) {
    await sqlite.replaceRowsFromBackup(
      transaction,
      table,
      tables[table] ?? const [],
    );
  }
  await transaction.delete(
    'listening_thumbnails',
    where: 'track_key NOT IN (SELECT track_key FROM listening)',
  );
  await transaction.rawUpdate(
    'UPDATE $listeningSyncStateTable SET applying = 0, '
    'seq = MAX(seq, COALESCE((SELECT MAX(seq) FROM $listeningSyncTable), 0)) '
    'WHERE id = 1',
  );
});

/// How long a write of listening time waits for its small covers.
const _thumbnailPatience = Duration(seconds: 2);

/// Adds [deltas] to the per-day totals in one transaction, then the names of
/// their covers. On iOS a cover cannot be drawn before the app is in front
/// again, so a late one is stored when it comes.
Future<void> writeListeningDeltas(
  Database db,
  List<ListeningDelta> deltas,
) async {
  await db.transaction((transaction) async {
    final batch = transaction.batch();
    for (final delta in deltas) {
      final artwork = durableCoverReference(delta.track.artwork);
      batch.rawInsert(
        '''
        INSERT OR IGNORE INTO listening
          (day, track_key, title, artist, album, artwork, milliseconds, plays)
        VALUES (?, ?, ?, ?, ?, ?, 0, 0)
      ''',
        [
          delta.day,
          delta.track.key,
          delta.track.title,
          delta.track.artist,
          delta.track.album,
          artwork,
        ],
      );
      // Avoid UPSERT syntax unavailable in older Android SQLite versions.
      // A play whose cover is not known yet keeps the one stored.
      batch.rawUpdate(
        '''
        UPDATE listening SET title = ?, artist = ?, album = ?,
          artwork = COALESCE(?, artwork),
          milliseconds = milliseconds + ?, plays = plays + ?
        WHERE day = ? AND track_key = ?
      ''',
        [
          delta.track.title,
          delta.track.artist,
          delta.track.album,
          artwork,
          delta.milliseconds,
          delta.plays,
          delta.day,
          delta.track.key,
        ],
      );
    }
    await batch.commit(noResult: true);
  });
  final covers = [
    for (final delta in deltas)
      if (delta._thumbnail case final pending?)
        _writeThumbnail(db, delta.track.key, pending),
  ];
  if (covers.isEmpty) return;
  await Future.wait(
    covers,
  ).timeout(_thumbnailPatience, onTimeout: () => const []);
}

/// The time is already stored: a cover that fails must not count it twice.
Future<void> _writeThumbnail(
  Database db,
  String trackKey,
  Future<String?> pending,
) async {
  try {
    final name = await pending;
    if (name == null) return;
    // The history may have been cleared since.
    await db.rawInsert(
      'INSERT OR REPLACE INTO listening_thumbnails (track_key, name) '
      'SELECT ?, ? WHERE EXISTS (SELECT 1 FROM listening WHERE track_key = ?)',
      [trackKey, name, trackKey],
    );
  } catch (error) {
    _log.w('Could not keep a cover for the statistics: $error');
  }
}

/// Builds one row per song in the date range, ordered by listening time unless
/// [order] overrides it. Uses the latest day's details and falls back to the
/// latest cover in the range when that day has none.
String _listeningTracksSql({
  String where = '',
  String having = '',
  String order = 'totals.milliseconds DESC',
  String tail = '',
}) =>
    '''
    SELECT totals.track_key, details.title, details.artist, details.album,
      COALESCE(details.artwork, covered.artwork) AS artwork,
      totals.milliseconds, totals.plays
    FROM (
      SELECT track_key, SUM(milliseconds) AS milliseconds, SUM(plays) AS plays,
        MAX(day) AS last_day,
        MAX(CASE WHEN artwork IS NOT NULL THEN day END) AS cover_day
      FROM listening WHERE day >= ? AND day < ?$where GROUP BY track_key$having
    ) AS totals
    JOIN listening AS details ON details.track_key = totals.track_key
      AND details.day = totals.last_day
    LEFT JOIN listening AS covered ON covered.track_key = totals.track_key
      AND covered.day = totals.cover_day
    ORDER BY $order$tail
  ''';

/// Aggregate in SQLite so an annual recap transfers one row per song, artist
/// and day, rather than every daily song record into the Flutter heap.
/// A song shows its latest day's details, and the latest cover recorded in
/// the window when that day has none.
Future<ListeningSummary> readListeningSummary(
  DatabaseExecutor db,
  DateTime start,
  DateTime end,
) async {
  final arguments = [listeningDay(start), listeningDay(end)];
  final rows = await db.rawQuery(_listeningTracksSql(), arguments);
  final artistRows = await db.rawQuery('''
    SELECT artist, SUM(milliseconds) AS milliseconds
    FROM listening WHERE day >= ? AND day < ? GROUP BY artist
  ''', arguments);
  final dayRows = await db.rawQuery('''
    SELECT day, SUM(milliseconds) AS milliseconds
    FROM listening WHERE day >= ? AND day < ? GROUP BY day ORDER BY day
  ''', arguments);
  final tracks = [
    for (final row in rows)
      ListeningTotal(
        ListeningTrack.fromRow(row),
        row['milliseconds'] as int,
        row['plays'] as int,
      ),
  ];
  // Split stored credits on read so existing history also credits each artist.
  // Each collaborator gets the track's time; overall totals still count once.
  final artists = <String, int>{};
  for (final row in artistRows) {
    for (final artist in splitArtistTagValues(row['artist'] as String)) {
      artists[artist] = (artists[artist] ?? 0) + (row['milliseconds'] as int);
    }
  }
  return ListeningSummary(
    milliseconds: tracks.fold(0, (sum, track) => sum + track.milliseconds),
    plays: tracks.fold(0, (sum, track) => sum + track.plays),
    tracks: tracks,
    artists: artists,
    days: {
      for (final row in dayRows)
        row['day'] as String: row['milliseconds'] as int,
    },
  );
}

/// Returns [limit] tracks from [offset] with at least one recorded play,
/// excluding keys beginning with `http://` or `https://`.
///
/// Orders by listening time, or last played day then listening time when
/// [latestFirst] is true. Track keys break ties for stable pagination.
/// Statistics record days, so playback order within a day is unavailable.
Future<List<ListeningTotal>> readReplayableListeningTracks(
  DatabaseExecutor db,
  DateTime start,
  DateTime end, {
  required int limit,
  int offset = 0,
  bool latestFirst = false,
}) async {
  final rows = await db.rawQuery(
    _listeningTracksSql(
      where:
          " AND track_key NOT GLOB 'http://*'"
          " AND track_key NOT GLOB 'https://*'",
      having: ' HAVING SUM(plays) > 0',
      order: latestFirst
          ? 'totals.last_day DESC, totals.milliseconds DESC'
          : 'totals.milliseconds DESC',
      tail: ', totals.track_key LIMIT ? OFFSET ?',
    ),
    [listeningDay(start), listeningDay(end), limit, offset],
  );
  return [
    for (final row in rows)
      ListeningTotal(
        ListeningTrack.fromRow(row),
        row['milliseconds'] as int,
        row['plays'] as int,
      ),
  ];
}

/// Plays of each song recorded under [album], by title. Titles and albums
/// match without case, since tags and catalogs differ in it.
Future<Map<String, int>> readAlbumPlays(
  DatabaseExecutor db,
  String album,
) async {
  final rows = await db.rawQuery(
    '''
    SELECT MIN(title) AS title, SUM(plays) AS plays FROM listening
    WHERE album = ? COLLATE NOCASE
    GROUP BY title COLLATE NOCASE
    HAVING SUM(plays) > 0
    ''',
    [album],
  );
  return {for (final row in rows) row['title'] as String: row['plays'] as int};
}

/// Plays by title and album, both trimmed and in lower case.
typedef ArtistPlays = Map<(String title, String album), int>;

/// Plays of each song that credits [artist], whose spelling and case may
/// differ between tags and catalogs.
Future<ArtistPlays> readArtistPlays(DatabaseExecutor db, String artist) async {
  final key = libraryArtistKey(artist);
  if (key.isEmpty) return const {};
  final labels = [
    for (final row in await db.rawQuery(
      'SELECT DISTINCT artist FROM listening WHERE plays > 0',
    ))
      if (row['artist'] case final String label
          when libraryArtistCredits(null, label).containsKey(key))
        label,
  ];
  if (labels.isEmpty) return const {};
  final rows = await db.rawQuery('''
    SELECT title, album, SUM(plays) AS plays FROM listening
    WHERE plays > 0 AND artist IN (${sqlite.sqlTextList(labels)})
    GROUP BY title, album
    ''');
  final plays = <(String, String), int>{};
  for (final row in rows) {
    final song = (
      (row['title'] as String).trim().toLowerCase(),
      (row['album'] as String).trim().toLowerCase(),
    );
    plays[song] = (plays[song] ?? 0) + (row['plays'] as int);
  }
  return plays;
}

final _listeningClock = Stopwatch()..start();
final listeningRecorder = ListeningRecorder(
  write: ListeningStatisticsStore.instance.add,
  covers: ListeningCoverStore.instance,
  elapsed: () => _listeningClock.elapsed,
  now: DateTime.now,
  longestGap: isDesktopPlatform ? const Duration(minutes: 1) : null,
);
