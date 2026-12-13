part of 'library_collections_provider.dart';

final libraryCollectionsDatabaseProvider = Provider<LibraryCollectionsDatabase>(
  (_) => LibraryCollectionsDatabase.instance,
);

/// Read just the link headers. On an unlinked installation a foreground
/// check doesn't need to initialize collections, extensions or the player.
final externalPlaylistLinksProvider =
    FutureProvider.autoDispose<Map<String, ExternalPlaylistLink>>(
      (ref) async => readExternalPlaylistLinks(
        await ref.watch(libraryCollectionsDatabaseProvider).database,
      ),
    );

extension _ExternalPlaylists on LibraryCollectionsNotifier {
  Future<void> _commitExternalPlaylist(
    String playlistId,
    ExternalPlaylist remote,
    ExternalPlaylistLink? previous,
    PreparedCollectionTrackBatch prepared,
    DateTime now,
  ) async {
    final db = await _db.database;
    Future<void> commitLink(Transaction txn) => saveExternalPlaylistLink(
      txn,
      playlistId: playlistId,
      remote: remote,
      previous: previous,
      observed: prepared.observed!,
      now: now,
    );
    final path = prepared.rowsPath;
    if (path == null) {
      await LibraryCollectionsDatabase.writeDatabasePlaylistTracks(
        db,
        playlistId: playlistId,
        playlistUpdatedAt: now.toIso8601String(),
        tracks: prepared.rows,
        beforeWrite: commitLink,
      );
    } else {
      await publishPlaylistBatch(
        database: db,
        playlistId: playlistId,
        updatedAt: now.toIso8601String(),
        rowsPath: path,
        expectedCount: prepared.entries.length,
        beforeWrite: commitLink,
      );
    }
  }
}
