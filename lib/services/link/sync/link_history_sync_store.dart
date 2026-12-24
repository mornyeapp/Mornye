import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sqflite/sqflite.dart';
import 'package:mornye/services/link/link_protocol.dart';
import 'package:mornye/services/link/sync/link_history_sync_schema.dart';
import 'package:mornye/services/link/sync/link_sync_protocol.dart';
import 'package:mornye/services/link/sync/link_sync_store.dart';
import 'package:mornye/services/listening_statistics.dart';
import 'package:mornye/services/sqlite_helpers.dart' as sqlite;

typedef _EventIdentity = (String origin, String day, String trackKey);

/// Reads and writes listening totals for Mornye Link history sync.
class LinkHistorySyncStore extends LinkSyncStore<LinkHistoryEvent> {
  LinkHistorySyncStore(super.open)
    : super(
        op: LinkOps.history,
        listName: 'events',
        decode: LinkHistoryEvent.fromJson,
        stateTable: listeningSyncStateTable,
        changesTable: listeningSyncTable,
        columns:
            'origin, day, track_key, title, artist, album, artwork, '
            'milliseconds, plays, seq',
      );

  /// Adds listening time as this device's own playback (a Subsonic
  /// scrobble on the desktop).
  Future<void> record(List<ListeningDelta> deltas) async {
    if (deltas.isEmpty) return;
    await writeListeningDeltas(await database, deltas);
  }

  @override
  List<LinkHistoryEvent> readItems(
    Transaction txn,
    List<Map<String, Object?>> rows,
  ) => [
    for (final row in rows)
      LinkHistoryEvent(
        origin: row['origin']! as String,
        day: row['day']! as String,
        trackKey: row['track_key']! as String,
        title: row['title']! as String,
        artist: row['artist']! as String,
        album: row['album']! as String,
        artwork: linkSyncRemoteArtwork(row['artwork']),
        milliseconds: row['milliseconds']! as int,
        plays: row['plays']! as int,
      ),
  ];

  /// Adds the growth of each peer total since the last value seen. A song
  /// is counted under the key this device already uses for it: the key an
  /// earlier day of the same total mapped to, else a song with the same
  /// title and artist, else the author's key.
  @override
  Future<LinkSyncApplyResult> apply(Iterable<LinkHistoryEvent> events) async {
    final own = await deviceId();
    final incoming = <_EventIdentity, LinkHistoryEvent>{};
    for (final event in events) {
      if (event.origin == own) continue;
      final identity = (event.origin, event.day, event.trackKey);
      final previous = incoming[identity];
      if (previous == null ||
          event.milliseconds > previous.milliseconds ||
          event.plays > previous.plays) {
        incoming[identity] = previous == null
            ? event
            : LinkHistoryEvent(
                origin: event.origin,
                day: event.day,
                trackKey: event.trackKey,
                title: event.title,
                artist: event.artist,
                album: event.album,
                artwork: event.artwork ?? previous.artwork,
                milliseconds: event.milliseconds > previous.milliseconds
                    ? event.milliseconds
                    : previous.milliseconds,
                plays: event.plays > previous.plays
                    ? event.plays
                    : previous.plays,
              );
      }
    }
    final db = await database;
    return sqlite.transactionWithBusyRetry(db, (txn) async {
      final seen = <_EventIdentity, (String, int, int)>{};
      final mapped = <(String, String), String>{};
      // Match each day's total. A new day only needs one prior row for
      // the local key, even if the song has years of listening history.
      for (final chunk in linkSyncChunks(incoming.keys, bindings: 3)) {
        final rows = await txn.rawQuery(
          '''
          WITH wanted(origin, day, track_key) AS
            (VALUES ${List.filled(chunk.length, '(?, ?, ?)').join(',')})
          SELECT origin, day, track_key, local_key, milliseconds, plays
          FROM $listeningSyncTable WHERE rowid IN (
            SELECT COALESCE(
              (SELECT rowid FROM $listeningSyncTable
               WHERE origin = w.origin AND day = w.day AND track_key = w.track_key),
              (SELECT rowid FROM $listeningSyncTable
               WHERE origin = w.origin AND track_key = w.track_key
               ORDER BY rowid DESC LIMIT 1)
            ) FROM wanted w
          )
        ''',
          [
            for (final (origin, day, key) in chunk) ...[origin, day, key],
          ],
        );
        for (final row in rows) {
          final origin = row['origin']! as String;
          final trackKey = row['track_key']! as String;
          final localKey = row['local_key']! as String;
          seen[(origin, row['day']! as String, trackKey)] = (
            localKey,
            row['milliseconds']! as int,
            row['plays']! as int,
          );
          mapped[(origin, trackKey)] = localKey;
        }
      }
      // The batch below writes at the end, so songs are matched against the
      // totals as they were before these events.
      final matches = await _songKeys(txn, {
        for (final MapEntry(key: identity, value: event) in incoming.entries)
          if (event.title.isNotEmpty &&
              seen[identity] == null &&
              !mapped.containsKey((event.origin, event.trackKey)) &&
              (event.milliseconds > 0 || event.plays > 0))
            (event.title, event.artist),
      });
      final batch = txn.batch();
      var applied = 0;
      for (final MapEntry(key: identity, value: event) in incoming.entries) {
        final previous = seen[identity];
        final milliseconds = event.milliseconds - (previous?.$2 ?? 0);
        final plays = event.plays - (previous?.$3 ?? 0);
        if (milliseconds <= 0 && plays <= 0) continue;
        var localKey = previous?.$1 ?? mapped[(event.origin, event.trackKey)];
        if (localKey == null) {
          localKey = event.title.isEmpty
              ? event.trackKey
              : matches[(event.title, event.artist)] ?? event.trackKey;
          mapped[(event.origin, event.trackKey)] = localKey;
        }
        if (applied++ == 0) {
          batch.rawUpdate(
            'UPDATE $listeningSyncStateTable SET applying = 1 WHERE id = 1',
          );
        }
        final growth = (
          milliseconds < 0 ? 0 : milliseconds,
          plays < 0 ? 0 : plays,
        );
        batch.rawInsert(
          'INSERT OR IGNORE INTO listening '
          '(day, track_key, title, artist, album, artwork, milliseconds, plays) '
          'VALUES (?, ?, ?, ?, ?, ?, 0, 0)',
          [
            event.day,
            localKey,
            event.title,
            event.artist,
            event.album,
            event.artwork,
          ],
        );
        batch.rawUpdate(
          'UPDATE listening SET milliseconds = milliseconds + ?, '
          'plays = plays + ?, artwork = COALESCE(artwork, ?) '
          'WHERE day = ? AND track_key = ?',
          [growth.$1, growth.$2, event.artwork, event.day, localKey],
        );
        batch.rawUpdate(
          'UPDATE $listeningSyncStateTable SET seq = seq + 1 WHERE id = 1',
        );
        batch.rawInsert(
          'INSERT OR REPLACE INTO $listeningSyncTable '
          '(origin, day, track_key, local_key, title, artist, album, artwork, '
          'milliseconds, plays, seq) '
          'SELECT ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, seq '
          'FROM $listeningSyncStateTable WHERE id = 1',
          [
            event.origin,
            event.day,
            event.trackKey,
            localKey,
            event.title,
            event.artist,
            event.album,
            event.artwork,
            (previous?.$2 ?? 0) + growth.$1,
            (previous?.$3 ?? 0) + growth.$2,
          ],
        );
      }
      if (applied > 0) {
        batch.rawUpdate(
          'UPDATE $listeningSyncStateTable SET applying = 0 WHERE id = 1',
        );
        await batch.commit(noResult: true);
      }
      return (applied: applied, latest: await latestSeq(txn));
    });
  }

  /// The key of each of [songs] (title and artist, either case) on its
  /// newest listening day, for those this device has heard.
  static Future<Map<(String, String), String>> _songKeys(
    Transaction txn,
    Set<(String, String)> songs,
  ) async {
    final keys = <(String, String), String>{};
    for (final chunk in linkSyncChunks(songs, bindings: 2)) {
      final rows = await txn.rawQuery(
        'WITH wanted(title, artist) AS '
        '(VALUES ${List.filled(chunk.length, '(?, ?)').join(', ')}) '
        'SELECT title, artist, (SELECT l.track_key FROM listening l '
        'WHERE l.title = wanted.title COLLATE NOCASE '
        'AND l.artist = wanted.artist COLLATE NOCASE '
        'ORDER BY l.day DESC LIMIT 1) AS track_key FROM wanted',
        [
          for (final (title, artist) in chunk) ...[title, artist],
        ],
      );
      for (final row in rows) {
        if (row['track_key'] case final String key) {
          keys[(row['title']! as String, row['artist']! as String)] = key;
        }
      }
    }
    return keys;
  }
}

/// The listening statistics store of this app. Tests override it.
final linkHistorySyncStoreProvider = Provider<LinkHistorySyncStore>(
  (ref) =>
      LinkHistorySyncStore(() => ListeningStatisticsStore.instance.database),
);
