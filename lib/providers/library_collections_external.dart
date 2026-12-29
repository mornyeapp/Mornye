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
      if (match != null) {
        // Only ISRC keys hide provider IDs.
        if (match.needsProviderIds) {
          await _localTracks(
            playlist,
            match.needsProviderId,
          ).forEach(match.matchLocal);
        }
        matched = match.finish(tracks);
        if (matched.length < tracks.length) {
          final own = '${tracks.first.source}:';
          await match.matchTags(
            tracks,
            _localTracks(
              playlist,
              (key) =>
                  match.isSpare(key) &&
                  !playlistEntrySongKey(key).startsWith(own),
            ),
          );
        }
      }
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

  // Read only the wanted tracks of a lazy playlist, in bounded batches.
  Stream<Track> _localTracks(
    UserPlaylistCollection playlist,
    bool Function(String key) wanted,
  ) => playlist.tracksLoaded
      ? Stream.fromIterable([
          for (final entry in playlist.tracks)
            if (wanted(entry.key)) entry.track,
        ])
      : _db.playlistTracksByKeys(
          playlist.id,
          playlist.trackKeys.where(wanted).toList(),
        );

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
