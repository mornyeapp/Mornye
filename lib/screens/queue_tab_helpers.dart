part of 'queue_tab.dart';

sealed class _LibraryAlbumGroup {}

class _GroupedAlbum extends _LibraryAlbumGroup {
  final String? mixedAlbumKey;
  final String albumName;
  final String artistName;
  final String? coverUrl;
  final String sampleFilePath;
  final List<DownloadHistoryItem> tracks;
  final int? trackCount;
  final AlbumCompleteness? completeness;
  final DateTime latestDownload;
  final String searchKey;

  _GroupedAlbum({
    this.mixedAlbumKey,
    required this.albumName,
    required this.artistName,
    this.coverUrl,
    required this.sampleFilePath,
    required this.tracks,
    this.trackCount,
    this.completeness,
    required this.latestDownload,
  }) : searchKey = '${albumName.toLowerCase()}|${artistName.toLowerCase()}';

  String get key => '$albumName|$artistName';

  int get displayTrackCount => trackCount ?? tracks.length;
}

class _GroupedLocalAlbum extends _LibraryAlbumGroup {
  final String albumKey;
  final String albumName;
  final String artistName;
  final String? coverPath;
  final String sampleFilePath;
  final List<LocalLibraryItem> tracks;
  final int? trackCount;
  final AlbumCompleteness? completeness;
  final DateTime latestScanned;
  final String searchKey;

  _GroupedLocalAlbum({
    required this.albumKey,
    required this.albumName,
    required this.artistName,
    this.coverPath,
    required this.sampleFilePath,
    required this.tracks,
    this.trackCount,
    this.completeness,
    required this.latestScanned,
  }) : searchKey = '${albumName.toLowerCase()}|${artistName.toLowerCase()}';

  String get key => albumKey;

  int get displayTrackCount => trackCount ?? tracks.length;
}

class _QueueLibraryPageRequest implements QueueLibraryPageKey {
  final String filterMode;
  final int limit;
  @override
  final int offset;
  final String searchQuery;
  final String? filterSource;
  final String? filterQuality;
  final String? filterFormat;
  final String? filterMetadata;
  final String sortMode;
  final String favoriteKeysJson;
  final bool localLibraryEnabled;
  final QueueLibraryDbCursor? cursor;

  const _QueueLibraryPageRequest({
    required this.filterMode,
    required this.limit,
    required this.offset,
    required this.searchQuery,
    required this.filterSource,
    required this.filterQuality,
    required this.filterFormat,
    required this.filterMetadata,
    required this.sortMode,
    required this.favoriteKeysJson,
    required this.localLibraryEnabled,
    this.cursor,
  });

  QueueLibraryDbQuery toDbQuery() => QueueLibraryDbQuery(
    combineAlbumSources: true,
    limit: limit,
    offset: offset,
    filterMode: filterMode,
    searchQuery: searchQuery,
    source: LibrarySource.kind(filterSource),
    sourceId: LibrarySource.folderId(filterSource),
    quality: filterQuality,
    format: filterFormat,
    metadata: filterMetadata,
    sortMode: sortMode,
    favoriteKeysJson: favoriteKeysJson,
    includeLocal: localLibraryEnabled,
    cursor: cursor,
  );

  bool get allowsInMemoryHistoryFallback =>
      offset == 0 &&
      searchQuery.trim().isEmpty &&
      LibrarySource.kind(filterSource) != LibrarySource.local &&
      filterQuality == null &&
      filterFormat == null &&
      filterMetadata == null &&
      sortMode == 'latest' &&
      (filterMode == 'all' ||
          filterMode == 'albums' ||
          filterMode == 'singles');

  @override
  QueueLibraryPageScope get pageScope => (
    filterMode: filterMode,
    filters: (
      limit,
      searchQuery,
      filterSource,
      filterQuality,
      filterFormat,
      filterMetadata,
      sortMode,
      favoriteKeysJson,
      localLibraryEnabled,
    ),
  );

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is _QueueLibraryPageRequest &&
          offset == other.offset &&
          pageScope == other.pageScope &&
          cursor == other.cursor;

  @override
  int get hashCode => Object.hash(pageScope, offset, cursor);
}

class _QueueLibraryPageData implements QueueLibraryPageContent {
  final List<UnifiedLibraryItem> items;
  final List<_LibraryAlbumGroup> orderedAlbums;
  final QueueLibraryDbCursor? nextCursor;

  const _QueueLibraryPageData({
    this.items = const [],
    this.orderedAlbums = const [],
    this.nextCursor,
  });

  @override
  bool get isEmpty => items.isEmpty && orderedAlbums.isEmpty;

  factory _QueueLibraryPageData.fromHistorySnapshot(
    List<DownloadHistoryItem> historyItems, {
    required String filterMode,
    required int limit,
  }) {
    String albumKey(DownloadHistoryItem item) => LibraryDatabase.albumKeyFor(
      item.albumName,
      item.albumArtist,
      item.artistName,
    );
    // The Songs page only needs the first page of the history snapshot.
    // Albums and Singles need the whole snapshot to group by credit.
    final albumTracks = <String, List<DownloadHistoryItem>>{};
    if (filterMode == 'albums' || filterMode == 'singles') {
      for (final item in historyItems) {
        albumTracks.putIfAbsent(albumKey(item), () => []).add(item);
      }
    }
    if (filterMode == 'albums') {
      final albums = <_GroupedAlbum>[];
      for (final tracks in albumTracks.values) {
        if (tracks.length <= 1) continue;
        final latest = tracks
            .map((item) => item.downloadedAt)
            .reduce((a, b) => a.isAfter(b) ? a : b);
        final sample = tracks.first;
        String? coverUrl;
        for (final track in tracks) {
          final candidate = track.coverUrl?.trim();
          if (candidate != null && candidate.isNotEmpty) {
            coverUrl = candidate;
            break;
          }
        }
        albums.add(
          _GroupedAlbum(
            albumName: sample.albumName,
            artistName: sample.albumArtist?.trim().isNotEmpty == true
                ? sample.albumArtist!
                : sample.artistName,
            coverUrl: coverUrl,
            sampleFilePath: sample.filePath,
            tracks: List.unmodifiable(tracks),
            trackCount: tracks.length,
            latestDownload: latest,
          ),
        );
      }
      albums.sort((a, b) => b.latestDownload.compareTo(a.latestDownload));
      return _QueueLibraryPageData(
        orderedAlbums: albums.take(limit).toList(growable: false),
      );
    }

    final selectedHistory = filterMode == 'singles'
        ? historyItems.where((item) => albumTracks[albumKey(item)]?.length == 1)
        : historyItems;
    return _QueueLibraryPageData(
      items: selectedHistory
          .take(limit)
          .map(UnifiedLibraryItem.fromDownloadHistory)
          .toList(growable: false),
    );
  }

  factory _QueueLibraryPageData.combine(List<_QueueLibraryPageData> pages) {
    if (pages.isEmpty) return const _QueueLibraryPageData();
    if (pages.length == 1) return pages.first;

    final items = <UnifiedLibraryItem>[];
    final orderedAlbums = <_LibraryAlbumGroup>[];

    for (final page in pages) {
      items.addAll(page.items);
      orderedAlbums.addAll(page.orderedAlbums);
    }

    return _QueueLibraryPageData(
      items: items,
      orderedAlbums: orderedAlbums,
      nextCursor: pages.last.nextCursor,
    );
  }
}

QueueLibraryCounts _historySnapshotCounts(
  List<DownloadHistoryItem> items, {
  required int persistedTotalCount,
}) {
  final albumCounts = <String, int>{};
  for (final item in items) {
    final key = LibraryDatabase.albumKeyFor(
      item.albumName,
      item.albumArtist,
      item.artistName,
    );
    albumCounts[key] = (albumCounts[key] ?? 0) + 1;
  }
  final singleTrackCount = albumCounts.values
      .where((count) => count == 1)
      .length;
  return QueueLibraryCounts(
    allTrackCount: persistedTotalCount > items.length
        ? persistedTotalCount
        : items.length,
    albumCount: albumCounts.length - singleTrackCount,
    singleTrackCount: singleTrackCount,
  );
}

/// Downloads are running, each of which changes the Library.
final _batchRunsProvider = Provider.autoDispose<bool>(
  (ref) => ref.watch(
    downloadQueueProvider.select((s) => s.isProcessing && !s.isPaused),
  ),
);

final _queueLibraryPageProvider = FutureProvider.autoDispose
    .family<_QueueLibraryPageData, _QueueLibraryPageRequest>((
      ref,
      request,
    ) async {
      ref.watch(
        downloadHistoryProvider.select((state) => state.loadedIndexVersion),
      );
      if (request.localLibraryEnabled) {
        ref.watch(
          localLibraryProvider.select((state) => state.loadedIndexVersion),
        );
      }
      return _readQueueLibraryPage(request);
    });

/// One page of Library rows, read from the database.
Future<_QueueLibraryPageData> _readQueueLibraryPage(
  _QueueLibraryPageRequest request,
) async {
  // Playlists render from libraryCollectionsProvider, not the DB.
  if (request.filterMode == 'playlists') {
    return const _QueueLibraryPageData();
  }
  final dbQuery = request.toDbQuery();
  if (request.filterMode == 'albums') {
    final page = await LibraryDatabase.instance.getQueueAlbumPageResult(
      dbQuery,
    );
    final rows = page.rows;
    final orderedAlbums = <_LibraryAlbumGroup>[];
    for (final row in rows) {
      final source = row['queue_source'] as String? ?? '';
      final date = (row['sort_modified'] ?? row['sort_added']) as num?;
      final latestMillis = date?.toInt() ?? 0;
      final latest = DateTime.fromMillisecondsSinceEpoch(latestMillis);
      if (source == 'local') {
        final album = _GroupedLocalAlbum(
          albumKey: row['album_key'] as String? ?? '',
          albumName: row['album_name'] as String? ?? '',
          artistName: row['artist_name'] as String? ?? '',
          coverPath: row['cover_path'] as String?,
          sampleFilePath: row['sample_file_path'] as String? ?? '',
          tracks: const [],
          trackCount: (row['track_count'] as num?)?.toInt() ?? 0,
          completeness: AlbumCompleteness.fromRow(row),
          latestScanned: latest,
        );
        orderedAlbums.add(album);
      } else if (source == 'downloaded' || source == 'mixed') {
        final album = _GroupedAlbum(
          mixedAlbumKey: source == 'mixed' ? row['album_key'] as String : null,
          albumName: row['album_name'] as String? ?? '',
          artistName: row['artist_name'] as String? ?? '',
          coverUrl: row['cover_url'] as String?,
          sampleFilePath: row['sample_file_path'] as String? ?? '',
          tracks: const [],
          trackCount: (row['track_count'] as num?)?.toInt() ?? 0,
          completeness: AlbumCompleteness.fromRow(row),
          latestDownload: latest,
        );
        orderedAlbums.add(album);
      }
    }
    return _QueueLibraryPageData(
      orderedAlbums: orderedAlbums,
      nextCursor: page.nextCursor,
    );
  }

  final page = await LibraryDatabase.instance.getQueueTrackPageResult(dbQuery);
  return _QueueLibraryPageData(
    items: [for (final row in page.rows) ?UnifiedLibraryItem.fromQueueRow(row)],
    nextCursor: page.nextCursor,
  );
}
