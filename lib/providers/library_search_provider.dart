import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mornye/models/library_source.dart';
import 'package:mornye/models/unified_library_item.dart';
import 'package:mornye/providers/download_history_provider.dart';
import 'package:mornye/providers/library_collections_provider.dart';
import 'package:mornye/providers/local_library_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/services/library_database.dart';
import 'package:mornye/services/history_database.dart';
import 'package:mornye/services/library_playlist_search.dart';
import 'package:mornye/services/library_search.dart';
import 'package:mornye/services/playable_media.dart';

/// [source] is the part of the Library searched, a [LibrarySource] value.
/// Playlists belong to no source and are searched whole.
typedef LibrarySearchRequest = ({
  String query,
  LibrarySearchKind kind,
  int limit,
  int offset,
  String? source,
});

/// Resolve the selected record by its source and ID, without matching titles
/// that may also belong to another edition or remix.
final librarySearchTrackProvider = FutureProvider.autoDispose
    .family<UnifiedLibraryItem?, ({String source, String id})>((
      ref,
      key,
    ) async {
      if (key.source == 'local') {
        final row = await LibraryDatabase.instance.getById(key.id);
        return row == null
            ? null
            : UnifiedLibraryItem.fromLocalLibrary(
                LocalLibraryItem.fromJson(row),
              );
      }
      final row = await HistoryDatabase.instance.getById(key.id);
      return row == null
          ? null
          : UnifiedLibraryItem.fromDownloadHistory(
              DownloadHistoryItem.fromJson(row),
            );
    });

final librarySearchProvider = FutureProvider.autoDispose
    .family<List<LibrarySearchHit>, LibrarySearchRequest>((ref, request) async {
      final query = LibrarySearchQuery(request.query);
      if (query.terms.isEmpty) return const [];
      if (request.kind == LibrarySearchKind.playlists) {
        final playlists = ref.watch(
          libraryCollectionsProvider.select((state) => state.playlists),
        );
        return searchLibraryPlaylists(
          playlists: playlists,
          query: request.query,
          limit: request.limit,
          offset: request.offset,
        );
      }
      return _searchMetadata(ref, request);
    });

final libraryTypoSearchProvider = FutureProvider.autoDispose
    .family<List<LibrarySearchHit>, LibrarySearchRequest>(
      (ref, request) => _searchMetadata(ref, request, typosOnly: true),
    );

Future<List<LibrarySearchHit>> _searchMetadata(
  Ref ref,
  LibrarySearchRequest request, {
  bool typosOnly = false,
}) {
  final includeLocal = ref.watch(
    settingsProvider.select((s) => s.localLibraryEnabled),
  );
  ref.watch(downloadHistoryProvider.select((s) => s.loadedIndexVersion));
  if (includeLocal) {
    ref.watch(localLibraryProvider.select((s) => s.loadedIndexVersion));
  }
  return LibraryDatabase.instance.searchLibrary(
    query: request.query,
    kind: request.kind,
    includeLocal: includeLocal,
    source: LibrarySource.kind(request.source),
    sourceId: LibrarySource.folderId(request.source),
    limit: request.limit,
    offset: request.offset,
    typosOnly: typosOnly,
    isCancelled: typosOnly || request.kind == LibrarySearchKind.artists
        ? () => !ref.mounted
        : null,
  );
}

/// The Library list a song played from a Library search continues into:
/// the list's mode, sort and filters, without the search text.
typedef LibrarySongListRequest = ({
  String filterMode,
  String sortMode,
  String? source,
  String? quality,
  String? format,
  String? metadata,
  bool includeLocal,
});

/// The source-qualified Library ID distinguishes a scanned song from a
/// download with the same player ID.
typedef LibraryPlaybackSong = ({String id, PlayableMedia media});

LibraryPlaybackSong libraryPlaybackSong(UnifiedLibraryItem item) =>
    (id: item.id, media: playableFromLibrary(item));

/// Every playable song in the list's order. Read once when a search result
/// plays, never while the search is typed.
final librarySongListProvider = FutureProvider.autoDispose
    .family<List<LibraryPlaybackSong>, LibrarySongListRequest>(
      _readSongList,
      retry: (_, _) => null,
    );

Future<List<LibraryPlaybackSong>> _readSongList(
  Ref ref,
  LibrarySongListRequest request,
) => LibraryDatabase.instance.readPlaybackTracks(
  QueueLibraryDbQuery(
    combineAlbumSources: true,
    filterMode: request.filterMode,
    source: LibrarySource.kind(request.source),
    sourceId: LibrarySource.folderId(request.source),
    quality: request.quality,
    format: request.format,
    metadata: request.metadata,
    sortMode: request.sortMode,
    favoriteKeysJson: request.sortMode.startsWith('favorite-')
        ? ref.watch(libraryFavoriteSortKeysProvider)
        : '[]',
    includeLocal: request.includeLocal,
  ),
  (row) {
    final media = playableFromQueueRow(row);
    final source = row['queue_source'] == 'local'
        ? LibraryItemSource.local
        : LibraryItemSource.downloaded;
    return (id: source.qualifyId(media.id), media: media);
  },
  isCancelled: () => !ref.mounted,
);

/// Hold a single subscription per caller. Concurrent requests share one
/// read, and the last cancellation lets the reader stop fetching batches.
Future<List<LibraryPlaybackSong>?> readLibrarySongList(
  ProviderContainer container,
  LibrarySongListRequest request, {
  Future<void>? cancelled,
}) async {
  final read = container.listen(
    librarySongListProvider(request).future,
    (_, _) {},
  );
  try {
    final songs = read.read();
    if (cancelled == null) return await songs;
    return await Future.any([songs, cancelled.then((_) => null)]);
  } finally {
    read.close();
  }
}

/// [item] in [request]'s list: the list's songs and the entry that is
/// [item], matched by record and then by file. A song the list's filters
/// leave out is placed in the whole Songs list in the same sort. Null when
/// the Library has no place for it.
Future<({List<LibraryPlaybackSong> songs, LibraryPlaybackSong item})?>
placeInLibrarySongList(
  Ref ref,
  UnifiedLibraryItem item,
  LibrarySongListRequest request, {
  required Future<void> cancelled,
}) async {
  final LibrarySongListRequest whole = (
    filterMode: 'all',
    sortMode: request.sortMode,
    source: null,
    quality: null,
    format: null,
    metadata: null,
    includeLocal: request.includeLocal,
  );
  for (final list in {request, whole}) {
    final songs = await readLibrarySongList(
      ref.container,
      list,
      cancelled: cancelled,
    );
    if (songs == null || !ref.mounted) return null;
    final path = item.filePath.trim();
    final match =
        songs.where((song) => song.id == item.id).firstOrNull ??
        (path.isEmpty
            ? null
            : songs
                  .where((song) => song.media.source.trim() == path)
                  .firstOrNull);
    if (match != null) return (songs: songs, item: match);
  }
  return null;
}
