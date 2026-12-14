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
    Set<String> existing = keys;
    if (keys.isNotEmpty && tracks.isNotEmpty) {
      final match = await matchPlaylistOccurrences(keys, tracks);
      if (match.unmatchedLocal.isNotEmpty && match.missingByKey.isNotEmpty) {
        await _matchProviderIds(playlist, match);
      }
      // A routine check should not stage or encode a second large batch.
      if (match.missingByKey.isEmpty) {
        return PreparedCollectionTrackBatch(
          entries: const [],
          duplicates: tracks.length,
          rows: const [],
        );
      }
      if (match.covered.isNotEmpty) existing = {...keys, ...match.covered};
    }
    return prepareCollectionTrackBatch(
      tracks: tracks,
      existingKeys: existing,
      addedAt: now,
      preserveOccurrences: true,
    );
  }

  /// Extensions may start or stop supplying an ISRC. Count each unmatched
  /// provider ID once, without writing alternate keys to the playlist.
  Future<void> _matchProviderIds(
    UserPlaylistCollection playlist,
    PlaylistOccurrenceMatch match,
  ) async {
    final aliases = <String, int>{};
    void count(String key) => aliases[key] = (aliases[key] ?? 0) + 1;
    final ambiguous = <String>{};
    for (final key in match.unmatchedLocal) {
      final base = playlistOccurrenceIdentity(key);
      if (base.startsWith('isrc:')) {
        ambiguous.add(key);
      } else {
        count(base);
      }
    }

    // Only ISRC keys hide the provider ID. Keep lazy reads bounded even
    // when most local tracks aren't in the external playlist.
    void countTrack(Track track) =>
        count(libraryTrackCollectionKey(id: track.id, source: track.source));
    if (ambiguous.isNotEmpty) {
      if (playlist.tracksLoaded) {
        for (final entry in playlist.tracks) {
          if (ambiguous.contains(entry.key)) countTrack(entry.track);
        }
      } else {
        await _db
            .playlistTracksByKeys(playlist.id, ambiguous.toList())
            .forEach(countTrack);
      }
    }
    match.missingByKey.removeWhere((key, providerId) {
      final remaining = aliases[providerId] ?? 0;
      if (remaining == 0) return false;
      aliases[providerId] = remaining - 1;
      match.covered.add(key);
      return true;
    });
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
