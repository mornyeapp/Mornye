import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mornye/models/album_track_order.dart';
import 'package:mornye/models/track.dart';
import 'package:mornye/models/unified_library_item.dart';
import 'package:mornye/providers/collection_track_sort_provider.dart';
import 'package:mornye/providers/download_history_provider.dart';
import 'package:mornye/providers/library_collections_provider.dart';
import 'package:mornye/providers/local_library_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/services/history_database.dart';
import 'package:mornye/services/library_database.dart';
import 'package:mornye/services/track_file_resolver.dart';

/// Whether the scanned Library is included, watching what changes the
/// Library's songs: downloads, the scanned Library and its switch.
bool watchLibrarySongs(Ref ref) {
  ref.watch(
    downloadHistoryProvider.select((state) => state.loadedIndexVersion),
  );
  final includeLocal = ref.watch(
    settingsProvider.select((s) => s.localLibraryEnabled),
  );
  if (includeLocal) {
    ref.watch(localLibraryProvider.select((state) => state.loadedIndexVersion));
  }
  return includeLocal;
}

/// Every song the Songs list's query finds with one filter, by title, read
/// in bounded pages.
Future<List<UnifiedLibraryItem>> readLibrarySongs({
  required bool includeLocal,
  List<String>? genreTags,
  String? creditedArtist,
  String? albumKey,
}) async {
  const pageSize = 1000;
  final songs = <UnifiedLibraryItem>[];
  QueueLibraryDbCursor? cursor;
  for (var offset = 0; ; offset += pageSize) {
    final page = await LibraryDatabase.instance.getQueueTrackPageResult(
      QueueLibraryDbQuery(
        genreTags: genreTags,
        albumKey: albumKey,
        creditedArtist: creditedArtist,
        sortMode: 'a-z',
        includeLocal: includeLocal,
        limit: pageSize,
        offset: offset,
        cursor: cursor,
      ),
    );
    for (final row in page.rows) {
      final song = UnifiedLibraryItem.fromQueueRow(row);
      if (song != null) songs.add(song);
    }
    if (page.rows.length < pageSize || page.nextCursor == null) break;
    cursor = page.nextCursor;
  }
  if (albumKey == null) return songs;
  return AlbumTrackOrder(
    songs,
    discNumber: (song) =>
        song.localItem?.discNumber ?? song.historyItem?.discNumber,
    trackNumber: (song) =>
        song.localItem?.trackNumber ?? song.historyItem?.trackNumber,
    trackName: (song) => song.trackName,
  ).tracks;
}

/// The songs Loved starts with: the first few in its order that have a file
/// here.
final lovedOpeningProvider = FutureProvider.autoDispose<List<Track>>((
  ref,
) async {
  const most = 3;
  const batch = 24;
  // The start of a long list says enough about it.
  const read = 400;
  final includeLocal = watchLibrarySongs(ref);
  final loved = ref.watch(libraryCollectionsProvider.select((s) => s.loved));
  final sort =
      ref.watch(collectionTrackSortsProvider.select((s) => s['loved'])) ??
      CollectionTrackSort.custom;
  final tracks = [
    for (final entry in sortCollectionEntries(loved, sort).take(read))
      entry.track,
  ];
  final found = <Track>[];
  for (var at = 0; at < tracks.length && found.length < most; at += batch) {
    final part = tracks.skip(at).take(batch).toList();
    final (:paths, missingHistoryIds: _) = await resolveTrackFiles(
      part,
      library: LibraryDatabase.instance,
      history: HistoryDatabase.instance,
      includeLocal: includeLocal,
    );
    found.addAll([
      for (final (index, track) in part.indexed)
        if (paths[index] != null) track,
    ]);
  }
  return found.take(most).toList();
});

final libraryAlbumSongsProvider = FutureProvider.autoDispose
    .family<List<UnifiedLibraryItem>, String>(
      (ref, key) =>
          readLibrarySongs(includeLocal: watchLibrarySongs(ref), albumKey: key),
    );
