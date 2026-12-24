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
  Future<PreparedCollectionTrackBatch> _prepareSyncBatch(
    UserPlaylistCollection playlist,
    List<Track> tracks,
    DateTime now,
  ) async {
    final keys = playlist.trackKeys;
    Set<int>? matched;
    if (keys.isNotEmpty && tracks.isNotEmpty) {
      final match = await matchPlaylistOccurrences(keys, tracks);
      if (match != null && match.needsProviderIds) {
        await _matchProviderIds(playlist, match);
      }
      matched = match?.finish(tracks);
      // A routine check should not stage or encode a second large batch.
      if (matched == null || matched.length == tracks.length) {
        return PreparedCollectionTrackBatch(
          entries: const [],
          duplicates: tracks.length,
          rows: const [],
        );
      }
    }
    return prepareCollectionTrackBatch(
      tracks: tracks,
      existingKeys: keys,
      matchedPositions: matched,
      addedAt: now,
      preserveOccurrences: true,
    );
  }

  // Only ISRC keys hide provider IDs. Read their metadata in bounded batches.
  Future<void> _matchProviderIds(
    UserPlaylistCollection playlist,
    PlaylistOccurrenceMatch match,
  ) async {
    if (playlist.tracksLoaded) {
      for (final entry in playlist.tracks) {
        if (match.needsProviderId(entry.key)) match.matchLocal(entry.track);
      }
    } else {
      final keys = playlist.trackKeys.where(match.needsProviderId).toList();
      await for (final track in _db.playlistTracksByKeys(playlist.id, keys)) {
        match.matchLocal(track);
      }
    }
  }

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
