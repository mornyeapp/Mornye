import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mornye/models/recognized_song.dart';
import 'package:mornye/providers/download_queue_provider.dart';
import 'package:mornye/providers/library_collections_provider.dart';
import 'package:mornye/providers/library_counts_provider.dart';
import 'package:mornye/providers/library_mixes_provider.dart';
import 'package:mornye/providers/local_library_provider.dart';
import 'package:mornye/providers/music_recognition_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/services/album_completeness.dart';
import 'package:mornye/services/library_database.dart';
import 'package:mornye/services/music_recognition_library.dart';

/// The rows of Home's "Finish your collection", in their order.
enum HomeUnfinishedRow {
  wishlist,
  incompleteAlbums,
  recognized,
  failedDownloads,
}

/// Loose ends of the collection, as counts.
@immutable
class HomeUnfinished {
  const HomeUnfinished({
    this.wishlist = 0,
    this.incompleteAlbums = 0,
    this.recognized = 0,
    this.failedDownloads = 0,
  });

  final int wishlist;
  final int incompleteAlbums;

  /// Recognized songs with no Library entry.
  final int recognized;
  final int failedDownloads;

  int countOf(HomeUnfinishedRow row) => switch (row) {
    HomeUnfinishedRow.wishlist => wishlist,
    HomeUnfinishedRow.incompleteAlbums => incompleteAlbums,
    HomeUnfinishedRow.recognized => recognized,
    HomeUnfinishedRow.failedDownloads => failedDownloads,
  };

  /// The rows with something to show.
  List<HomeUnfinishedRow> get rows => [
    for (final row in HomeUnfinishedRow.values)
      if (countOf(row) > 0) row,
  ];

  bool get isEmpty => rows.isEmpty;

  @override
  bool operator ==(Object other) =>
      other is HomeUnfinished &&
      wishlist == other.wishlist &&
      incompleteAlbums == other.incompleteAlbums &&
      recognized == other.recognized &&
      failedDownloads == other.failedDownloads;

  @override
  int get hashCode =>
      Object.hash(wishlist, incompleteAlbums, recognized, failedDownloads);
}

/// The Library count under its Incomplete albums filter, shared with the
/// Library tab when that filter is on.
LibraryCountsRequest incompleteAlbumsCountRequest({
  required bool localLibraryEnabled,
}) => LibraryCountsRequest(
  searchQuery: '',
  filterSource: null,
  filterQuality: null,
  filterFormat: null,
  filterMetadata: incompleteAlbumFilter,
  localLibraryEnabled: localLibraryEnabled,
);

/// Assessing every album waits, as the mixes do, until startup settles.
final homeIncompleteAlbumCountProvider = FutureProvider.autoDispose<int>((
  ref,
) async {
  if (!ref.watch(libraryMixesStartupProvider)) return 0;
  final includeLocal = ref.watch(
    settingsProvider.select((s) => s.localLibraryEnabled),
  );
  final counts = await ref.watch(
    libraryCountsProvider(
      incompleteAlbumsCountRequest(localLibraryEnabled: includeLocal),
    ).future,
  );
  return counts.albumCount;
});

/// How many of [history] [library] has no entry for, matched as the
/// recognition screen matches a result.
Future<int> countRecognizedNotInLibrary(
  List<RecognizedSong> history,
  RecognitionLibrary library,
) async {
  if (history.isEmpty) return 0;
  if (library is BatchRecognitionLibrary) {
    return library.countMissing(history);
  }
  var missing = 0;
  for (final song in history) {
    if (await findRecognizedSong(song, library) == null) missing++;
  }
  return missing;
}

/// Library lookups for recognized songs that read only the index: Home
/// counts at startup, so no file is checked.
final homeRecognitionLookupProvider = Provider<RecognitionLibrary>(
  _IndexedRecognitionLibrary.new,
);

class _IndexedRecognitionLibrary implements BatchRecognitionLibrary {
  _IndexedRecognitionLibrary(this.ref);

  final Ref ref;

  bool get _includeLocal => ref.read(settingsProvider).localLibraryEnabled;

  @override
  Future<int> countMissing(List<RecognizedSong> history) async {
    if (history.isEmpty) return 0;
    final requests = <HistoryLookupRequest>[];
    final owners = <int>[];
    for (var i = 0; i < history.length; i++) {
      final song = history[i];
      final isrc = song.isrc?.trim().toUpperCase() ?? '';
      final pairs = recognitionLookupPairs(song.title, song.artist);
      if (pairs.isEmpty) {
        if (isrc.isNotEmpty) {
          requests.add(
            HistoryLookupRequest(
              spotifyId: '',
              isrc: isrc,
              trackName: '',
              artistName: '',
            ),
          );
          owners.add(i);
        }
      } else {
        for (var p = 0; p < pairs.length; p++) {
          final (title, artist) = pairs[p];
          requests.add(
            HistoryLookupRequest(
              spotifyId: '',
              isrc: p == 0 && isrc.isNotEmpty ? isrc : null,
              trackName: title,
              artistName: artist,
            ),
          );
          owners.add(i);
        }
      }
    }
    final matched = List<bool>.filled(history.length, false);
    if (requests.isNotEmpty) {
      final historyHits = await ref
          .read(downloadHistoryProvider.notifier)
          .hasExistingBatchAsync(requests);
      for (var i = 0; i < historyHits.length; i++) {
        if (historyHits[i]) matched[owners[i]] = true;
      }
    }
    if (_includeLocal) {
      final localRequests = <LocalLibraryBatchLookupRequest>[];
      final localOwners = <int>[];
      for (var i = 0; i < requests.length; i++) {
        if (matched[owners[i]]) continue;
        final request = requests[i];
        localRequests.add(
          LocalLibraryBatchLookupRequest(
            isrc: request.isrc,
            trackName: request.trackName,
            artistName: request.artistName,
          ),
        );
        localOwners.add(owners[i]);
      }
      if (localRequests.isNotEmpty) {
        final localHits = await LibraryDatabase.instance.findExistingBatch(
          localRequests,
        );
        for (var i = 0; i < localHits.length; i++) {
          final hit = localHits[i];
          if (hit == null) continue;
          // A song known by its ISRC alone is found by that, never by the
          // empty title it shares with an untagged file.
          final request = localRequests[i];
          if (request.trackName.isEmpty &&
              request.artistName.isEmpty &&
              '${hit['isrc'] ?? ''}'.trim().toUpperCase() != request.isrc) {
            continue;
          }
          matched[localOwners[i]] = true;
        }
      }
    }
    var missing = 0;
    for (final hit in matched) {
      if (!hit) missing++;
    }
    return missing;
  }

  @override
  Future<RecognitionLibraryMatch?> byIsrc(String isrc) async {
    final downloaded = await ref
        .read(downloadHistoryProvider.notifier)
        .getByIsrcAsync(isrc);
    if (downloaded != null) return _match(downloaded.filePath);
    if (!_includeLocal) return null;
    return _row(await LibraryDatabase.instance.getByIsrc(isrc));
  }

  @override
  Future<RecognitionLibraryMatch?> byTitleArtist(
    String title,
    String artist,
  ) async {
    final downloaded = await ref
        .read(downloadHistoryProvider.notifier)
        .findByTrackAndArtistAsync(title, artist);
    if (downloaded != null) return _match(downloaded.filePath);
    if (!_includeLocal) return null;
    return _row(
      await LibraryDatabase.instance.findFirstByTrackAndArtist(title, artist),
    );
  }

  static RecognitionLibraryMatch? _row(Map<String, dynamic>? row) =>
      row == null ? null : _match(row['filePath'] as String? ?? '');

  static RecognitionLibraryMatch _match(String path) =>
      RecognitionLibraryMatch(path: path, title: '', artist: '');
}

final homeRecognizedMissingProvider = FutureProvider.autoDispose<int>((
  ref,
) async {
  final history = ref.watch(recognitionHistoryProvider);
  if (history.isEmpty || !ref.watch(libraryMixesStartupProvider)) return 0;
  ref.watch(downloadHistoryProvider.select((s) => s.loadedIndexVersion));
  final includeLocal = ref.watch(
    settingsProvider.select((s) => s.localLibraryEnabled),
  );
  if (includeLocal) ref.watch(localLibraryIndexRevisionProvider);
  return countRecognizedNotInLibrary(
    history,
    ref.watch(homeRecognitionLookupProvider),
  );
});

/// Every row's count. A count still loading reads as nothing, so its row
/// appears once known instead of showing a placeholder.
final homeUnfinishedProvider = Provider.autoDispose<HomeUnfinished>(
  (ref) => HomeUnfinished(
    wishlist: ref.watch(
      libraryCollectionsProvider.select((s) => s.wishlist.length),
    ),
    incompleteAlbums: ref.watch(
      homeIncompleteAlbumCountProvider.select((s) => s.value ?? 0),
    ),
    recognized: ref.watch(
      homeRecognizedMissingProvider.select((s) => s.value ?? 0),
    ),
    failedDownloads: ref.watch(
      downloadQueueProvider.select((s) => s.failedCount),
    ),
  ),
);
