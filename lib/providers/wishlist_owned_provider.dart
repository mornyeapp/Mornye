import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mornye/providers/download_queue_provider.dart';
import 'package:mornye/providers/library_collections_provider.dart';
import 'package:mornye/providers/local_library_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/services/library_database.dart';

/// Whether the Library's index has each requested song, in one batch. It
/// checks no file.
typedef LibrarySongLookup =
    Future<List<bool>> Function(List<HistoryLookupRequest> songs);

final librarySongLookupProvider = Provider<LibrarySongLookup>(
  (ref) => (songs) async {
    if (songs.isEmpty) return const [];
    final found = [
      ...await ref
          .read(downloadHistoryProvider.notifier)
          .hasExistingBatchAsync(songs),
    ];
    if (!ref.read(settingsProvider).localLibraryEnabled) return found;
    final open = [
      for (var i = 0; i < songs.length; i++)
        if (!found[i]) i,
    ];
    if (open.isEmpty) return found;
    final rows = await LibraryDatabase.instance.findExistingBatch([
      for (final i in open)
        LocalLibraryBatchLookupRequest(
          isrc: songs[i].isrc,
          trackName: songs[i].trackName,
          artistName: songs[i].artistName,
        ),
    ]);
    for (final (index, row) in rows.indexed) {
      if (row == null) continue;
      final song = songs[open[index]];
      // A song known by its ISRC alone is found by that, never by the empty
      // title it shares with an untagged file.
      found[open[index]] =
          song.trackName.isNotEmpty ||
          song.artistName.isNotEmpty ||
          '${row['isrc'] ?? ''}'.trim().toUpperCase() == song.isrc;
    }
    return found;
  },
);

/// The keys of the Wishlist songs that are in the Library, matched as the
/// In Library mark on their rows.
final wishlistOwnedKeysProvider = FutureProvider.autoDispose<Set<String>>((
  ref,
) async {
  final wishlist = ref.watch(
    libraryCollectionsProvider.select((state) => state.wishlist),
  );
  if (wishlist.isEmpty) return const {};
  ref.watch(downloadHistoryProvider.select((s) => s.loadedIndexVersion));
  final includeLocal = ref.watch(
    settingsProvider.select((s) => s.localLibraryEnabled),
  );
  if (includeLocal) ref.watch(localLibraryIndexRevisionProvider);
  final owned = await ref.watch(librarySongLookupProvider)([
    for (final CollectionTrackEntry(:track) in wishlist)
      HistoryLookupRequest(
        spotifyId: track.id,
        isrc: track.isrc,
        trackName: track.name,
        artistName: track.artistName,
      ),
  ]);
  return {
    for (final (index, entry) in wishlist.indexed)
      if (owned[index]) entry.key,
  };
});
