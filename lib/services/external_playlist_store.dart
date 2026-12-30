import 'package:sqflite/sqflite.dart';
import 'package:mornye/models/external_playlist.dart';

const _table = 'external_playlist_links';

/// Only the live database owns this table. Backups carry optional link
/// metadata on each playlist. Mornye Link and native snapshots omit it.
Future<void> createExternalPlaylistSchema(Database db) => db.execute('''
  CREATE TABLE $_table (
    playlist_id TEXT PRIMARY KEY NOT NULL REFERENCES playlists(id) ON DELETE CASCADE,
    provider_id TEXT NOT NULL,
    provider_name TEXT NOT NULL,
    remote_id TEXT NOT NULL,
    name TEXT NOT NULL,
    last_sync TEXT NOT NULL,
    complete INTEGER NOT NULL DEFAULT 1,
    revision TEXT NOT NULL DEFAULT (hex(randomblob(16)))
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
      'complete',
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
        complete: row['complete'] != 0,
        revision: row['revision'] as String,
      ),
  };
}

/// Called after replacing the parent rows in the same transaction. Old
/// backups have no links. Ignore malformed optional metadata without
/// dropping a valid playlist or requiring the extension to be installed.
Future<void> restoreExternalPlaylistLinks(
  Transaction txn,
  Map<String, dynamic> collections,
) async {
  final playlists = collections['playlists'];
  if (playlists is! List) return;
  final batch = txn.batch();
  var pending = false;
  for (final playlist in playlists) {
    if (playlist case {
      'id': String id,
      'externalPlaylistLink': {
        'providerId': String providerId,
        'providerName': String providerName,
        'remoteId': String remoteId,
        'name': String name,
        'lastSync': String timestamp,
      },
    }) {
      final lastSync = DateTime.tryParse(timestamp);
      if (id.isEmpty ||
          providerId.trim().isEmpty ||
          providerName.trim().isEmpty ||
          !externalPlaylistResourceId.hasMatch(remoteId) ||
          name.trim().isEmpty ||
          lastSync == null) {
        continue;
      }
      batch.insert(_table, {
        'playlist_id': id,
        'provider_id': providerId,
        'provider_name': providerName,
        'remote_id': remoteId,
        'name': name,
        'last_sync': lastSync.toUtc().toIso8601String(),
      });
      pending = true;
    }
  }
  if (pending) await batch.commit(noResult: true);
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
      'complete': remote.complete ? 1 : 0,
    });
    return;
  }
  final changed = await txn.rawUpdate(
    '''
    UPDATE $_table SET provider_name = ?, name = ?, last_sync = ?,
      complete = ?, revision = hex(randomblob(16))
    WHERE playlist_id = ? AND provider_id = ? AND remote_id = ? AND revision = ?
  ''',
    [
      remote.providerName,
      remote.name,
      now.toUtc().toIso8601String(),
      remote.complete ? 1 : 0,
      playlistId,
      remote.providerId,
      remote.remoteId,
      previous.revision,
    ],
  );
  if (changed != 1) throw PlaylistSyncFailure.changed;
}
