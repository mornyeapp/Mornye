import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mornye/models/library_artist_grouping.dart';
import 'package:mornye/models/library_source.dart';
import 'package:mornye/providers/download_history_provider.dart';
import 'package:mornye/providers/local_library_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/services/album_completeness.dart';
import 'package:mornye/services/library_database.dart';

/// [source] is the part of the Library listed, a [LibrarySource] value.
typedef LibraryBrowseRequest = ({
  bool artists,
  String? artist,
  String search,
  String sort,
  int limit,
  String? completeness,
  String? source,
});

class LibraryBrowseEntry {
  final String source;
  final String key;
  final String name;
  final String artist;
  final String? cover;

  /// A few different covers of a genre, [cover] among them.
  final List<String> covers;

  /// Songs of a genre without [covers], one for each of a few albums: their
  /// covers are only inside the files.
  final List<String> coverFiles;
  final String samplePath;
  final int trackCount;
  final AlbumCompleteness? completeness;

  /// An album's release year when its songs carry one.
  final int? year;

  /// When the newest song of an album or an artist was added, as the
  /// Recently Added sort reads it.
  final DateTime? addedAt;

  /// How many albums an artist has here.
  final int? albumCount;

  const LibraryBrowseEntry({
    required this.source,
    required this.key,
    required this.name,
    required this.artist,
    this.cover,
    this.covers = const [],
    this.coverFiles = const [],
    required this.samplePath,
    required this.trackCount,
    this.completeness,
    this.year,
    this.addedAt,
    this.albumCount,
  });

  factory LibraryBrowseEntry.fromRow(
    Map<String, dynamic> row, {
    required bool isArtist,
  }) {
    final artist = row['artist_name'] as String? ?? '';
    final localCover = row['cover_path'] as String?;
    return LibraryBrowseEntry(
      source: row['queue_source'] as String? ?? '',
      key: (row[isArtist ? 'artist_key' : 'album_key'] as String?) ?? '',
      name: isArtist ? artist : row['album_name'] as String? ?? '',
      artist: artist,
      cover: localCover?.isNotEmpty == true
          ? localCover
          : row['cover_url'] as String?,
      samplePath: row['sample_file_path'] as String? ?? '',
      trackCount: (row['track_count'] as num?)?.toInt() ?? 0,
      completeness: AlbumCompleteness.fromRow(row),
      year: isArtist ? null : _releaseYear(row['sort_release']),
      addedAt: _addedAt(row['sort_added']),
      albumCount: isArtist ? (row['album_count'] as num?)?.toInt() : null,
    );
  }

  /// Milliseconds since the epoch; 0 marks an unknown time.
  static DateTime? _addedAt(Object? value) => switch (value) {
    final num ms when ms > 0 => DateTime.fromMillisecondsSinceEpoch(ms.toInt()),
    _ => null,
  };

  /// The year sorts write as a number, the others as the newest date.
  static int? _releaseYear(Object? value) {
    final year = switch (value) {
      num() => value.toInt(),
      String() when value.length >= 4 => int.tryParse(value.substring(0, 4)),
      _ => null,
    };
    return year != null && year > 0 && year < 10000 ? year : null;
  }
}

typedef LibraryBrowsePageRequest = ({
  LibraryBrowseRequest browse,
  int offset,
  QueueLibraryDbCursor? cursor,
  bool includeLocal,
});

class LibraryBrowsePage {
  final List<LibraryBrowseEntry> entries;
  final QueueLibraryDbCursor? nextCursor;

  const LibraryBrowsePage(this.entries, {this.nextCursor});

  factory LibraryBrowsePage.fromRows(
    List<Map<String, dynamic>> rows, {
    required bool artists,
    QueueLibraryDbCursor? nextCursor,
  }) => LibraryBrowsePage(
    rows
        .map((row) => LibraryBrowseEntry.fromRow(row, isArtist: artists))
        .toList(growable: false),
    nextCursor: nextCursor,
  );
}

class LibraryBrowseState {
  final List<LibraryBrowseEntry> entries;
  final bool hasMore;
  final bool isLoadingMore;
  final Object? loadMoreError;

  const LibraryBrowseState(
    this.entries, {
    required this.hasMore,
    this.isLoadingMore = false,
    this.loadMoreError,
  });
}

QueueLibraryDbQuery libraryBrowseQuery(
  LibraryBrowsePageRequest request, {
  LibraryArtistGrouping artistGrouping = LibraryArtistGrouping.album,
}) => QueueLibraryDbQuery(
  combineAlbumSources: true,
  limit: request.browse.limit,
  offset: request.offset,
  cursor: request.cursor,
  includeSingleTrackAlbums: true,
  albumArtist: request.browse.artist,
  artistGrouping: artistGrouping,
  searchQuery: request.browse.search,
  source: LibrarySource.kind(request.browse.source),
  sourceId: LibrarySource.folderId(request.browse.source),
  sortMode: request.browse.sort,
  includeLocal: request.includeLocal,
  metadata: request.browse.completeness,
);

/// One bounded read; callers retain earlier pages instead of querying a prefix.
final libraryBrowsePageLoaderProvider =
    Provider<Future<LibraryBrowsePage> Function(LibraryBrowsePageRequest)>((
      ref,
    ) {
      final grouping = ref.watch(
        settingsProvider.select((s) => s.libraryArtistGrouping),
      );
      return (request) async {
        final query = libraryBrowseQuery(request, artistGrouping: grouping);
        if (request.browse.artists) {
          return LibraryBrowsePage.fromRows(
            await LibraryDatabase.instance.getQueueArtistPage(query),
            artists: true,
          );
        }
        final page = await LibraryDatabase.instance.getQueueAlbumPageResult(
          query,
        );
        return LibraryBrowsePage.fromRows(
          page.rows,
          artists: false,
          nextCursor: page.nextCursor,
        );
      };
    });

/// The same album as the Library grid, including single songs and albums
/// split across downloads and scanned folders. Only read its summary here.
final libraryAlbumLookupProvider =
    Provider<Future<LibraryBrowseEntry?> Function(String)>((ref) {
      final includeLocal = ref.watch(
        settingsProvider.select((s) => s.localLibraryEnabled),
      );
      return (key) async {
        final page = await LibraryDatabase.instance.getQueueAlbumPageResult(
          QueueLibraryDbQuery(
            albumKey: key,
            includeLocal: includeLocal,
            includeSingleTrackAlbums: true,
            combineAlbumSources: true,
            limit: 1,
          ),
        );
        if (page.rows.isEmpty) return null;
        return LibraryBrowseEntry.fromRow(page.rows.first, isArtist: false);
      };
    });

final libraryBrowseProvider = AsyncNotifierProvider.autoDispose
    .family<LibraryBrowseNotifier, LibraryBrowseState, LibraryBrowseRequest>(
      LibraryBrowseNotifier.new,
    );

class LibraryBrowseNotifier extends AsyncNotifier<LibraryBrowseState> {
  LibraryBrowseNotifier(this.request);

  static const _refreshPageLimit = 200;

  final LibraryBrowseRequest request;
  List<LibraryBrowseEntry> _rows = const [];
  QueueLibraryDbCursor? _cursor;
  bool _hasMore = false;
  bool _loadingMore = false;
  bool _includeLocal = true;
  int _generation = 0;

  LibraryBrowsePageRequest _pageRequest(
    int offset,
    QueueLibraryDbCursor? cursor, {
    int? limit,
  }) => (
    browse: limit == null || limit == request.limit
        ? request
        : (
            artists: request.artists,
            artist: request.artist,
            search: request.search,
            sort: request.sort,
            limit: limit,
            completeness: request.completeness,
            source: request.source,
          ),
    offset: offset,
    cursor: request.artists ? null : cursor,
    includeLocal: _includeLocal,
  );

  @override
  Future<LibraryBrowseState> build() async {
    assert(request.limit > 0);
    _includeLocal = ref.watch(
      settingsProvider.select((s) => s.localLibraryEnabled),
    );
    ref.watch(downloadHistoryProvider.select((s) => s.loadedIndexVersion));
    if (_includeLocal) {
      ref.watch(localLibraryProvider.select((s) => s.loadedIndexVersion));
    }
    final loadPage = ref.watch(libraryBrowsePageLoaderProvider);
    final generation = ++_generation;
    _loadingMore = false;
    // Refresh the loaded range in bounded reads. Keep the old range visible
    // until its replacement is ready, preserving the user's scroll position.
    final target = math.max(request.limit, _rows.length);
    // Replaying tiny scroll pages repeatedly recomputes album grouping after
    // an index revision. Larger refresh pages still cap each SQL transfer.
    final refreshLimit = _rows.length >= _refreshPageLimit
        ? math.max(1, _refreshPageLimit ~/ request.limit) * request.limit
        : request.limit;
    final rows = <LibraryBrowseEntry>[];
    QueueLibraryDbCursor? cursor;
    late LibraryBrowsePage page;
    late int pageLimit;
    do {
      pageLimit = math.min(
        refreshLimit,
        ((target - rows.length + request.limit - 1) ~/ request.limit) *
            request.limit,
      );
      page = await loadPage(
        _pageRequest(rows.length, cursor, limit: pageLimit),
      );
      if (!ref.mounted || generation != _generation) {
        return LibraryBrowseState(rows, hasMore: false);
      }
      rows.addAll(page.entries);
      cursor = page.nextCursor;
    } while (page.entries.length == pageLimit && rows.length < target);
    _rows = List.unmodifiable(rows);
    _cursor = cursor;
    _hasMore = page.entries.length == pageLimit;
    return LibraryBrowseState(_rows, hasMore: _hasMore);
  }

  Future<void> loadMore() async {
    final current = state;
    if (current.isLoading || current.hasError || _loadingMore || !_hasMore) {
      return;
    }
    final generation = _generation;
    _loadingMore = true;
    state = AsyncData(
      LibraryBrowseState(_rows, hasMore: _hasMore, isLoadingMore: true),
    );
    try {
      final page = await ref.read(libraryBrowsePageLoaderProvider)(
        _pageRequest(_rows.length, _cursor),
      );
      if (!ref.mounted || generation != _generation) return;
      _rows = List.unmodifiable([..._rows, ...page.entries]);
      _cursor = page.nextCursor;
      _hasMore = page.entries.length == request.limit;
      state = AsyncData(LibraryBrowseState(_rows, hasMore: _hasMore));
    } catch (error) {
      if (!ref.mounted || generation != _generation) return;
      state = AsyncData(
        LibraryBrowseState(_rows, hasMore: _hasMore, loadMoreError: error),
      );
    } finally {
      if (ref.mounted && generation == _generation) _loadingMore = false;
    }
  }
}
