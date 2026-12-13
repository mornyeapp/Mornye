import 'package:sqflite/sqflite.dart';
import 'package:mornye/models/external_playlist.dart';

const _table = 'external_playlist_links';

/// Lives only in the owning database. Collection backups and Mornye Link
/// transfer ordinary playlist entries, never this table. A replacement restore
/// deletes the old parent rows, cascading even if it reuses playlist IDs.
Future<void> createExternalPlaylistSchema(Database db) => db.execute('''
  CREATE TABLE $_table (
    playlist_id TEXT PRIMARY KEY NOT NULL REFERENCES playlists(id) ON DELETE CASCADE,
    provider_id TEXT NOT NULL,
    provider_name TEXT NOT NULL,
    remote_id TEXT NOT NULL,
    name TEXT NOT NULL,
    last_sync TEXT NOT NULL,
    revision TEXT NOT NULL DEFAULT (hex(randomblob(16))),
    observed TEXT NOT NULL
  )
''');

Future<Map<String, ExternalPlaylistLink>> readExternalPlaylistLinks(
  Database db,
) async {
  final rows = await db.query(
    _table,
    columns: const [
      'playlist_id',
      'provider_id',
      'provider_name',
      'remote_id',
      'name',
      'last_sync',
      'revision',
    ],
  );
  return {
    for (final row in rows)
      row['playlist_id'] as String: ExternalPlaylistLink(
        playlistId: row['playlist_id'] as String,
        providerId: row['provider_id'] as String,
        providerName: row['provider_name'] as String,
        remoteId: row['remote_id'] as String,
        name: row['name'] as String,
        lastSync: DateTime.parse(row['last_sync'] as String),
        revision: row['revision'] as String,
      ),
  };
}

Future<bool> isCurrentExternalPlaylist(
  Database db,
  ExternalPlaylistLink link,
) async => (await db.query(
  _table,
  columns: ['revision'],
  where: 'playlist_id = ? AND revision = ?',
  whereArgs: [link.playlistId, link.revision],
)).isNotEmpty;

Future<String> readExternalPlaylistHistory(
  Database db,
  ExternalPlaylistLink link,
) async {
  final rows = await db.query(
    _table,
    columns: ['observed'],
    where: 'playlist_id = ? AND revision = ?',
    whereArgs: [link.playlistId, link.revision],
  );
  if (rows.isEmpty) throw PlaylistSyncFailure.changed;
  return rows.single['observed'] as String;
}

Future<void> deleteExternalPlaylistLink(
  Database db,
  ExternalPlaylistLink link,
) async {
  final deleted = await db.delete(
    _table,
    where: 'playlist_id = ? AND revision = ?',
    whereArgs: [link.playlistId, link.revision],
  );
  if (deleted != 1) throw PlaylistSyncFailure.changed;
}

/// The compare-and-swap runs inside the same transaction as both batch
/// publication paths. It also covers an empty or unchanged playlist.
Future<void> saveExternalPlaylistLink(
  Transaction txn, {
  required String playlistId,
  required ExternalPlaylist remote,
  required ExternalPlaylistLink? previous,
  required String observed,
  required DateTime now,
}) async {
  if (previous == null) {
    // INSERT, never REPLACE: reject a competing link or a deleted parent.
    await txn.insert(_table, {
      'playlist_id': playlistId,
      'provider_id': remote.providerId,
      'provider_name': remote.providerName,
      'remote_id': remote.remoteId,
      'name': remote.name,
      'last_sync': now.toUtc().toIso8601String(),
      'observed': observed,
    });
    return;
  }
  final changed = await txn.rawUpdate(
    '''
    UPDATE $_table SET provider_name = ?, name = ?, last_sync = ?,
      observed = ?, revision = hex(randomblob(16))
    WHERE playlist_id = ? AND provider_id = ? AND remote_id = ? AND revision = ?
  ''',
    [
      remote.providerName,
      remote.name,
      now.toUtc().toIso8601String(),
      observed,
      playlistId,
      remote.providerId,
      remote.remoteId,
      previous.revision,
    ],
  );
  if (changed != 1) throw PlaylistSyncFailure.changed;
}
