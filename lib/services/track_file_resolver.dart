import 'package:mornye/models/track.dart';
import 'package:mornye/services/history_database.dart';
import 'package:mornye/services/download_file_recovery.dart';
import 'package:mornye/services/downloaded_embedded_cover_resolver.dart';
import 'package:mornye/services/library_database.dart';
import 'package:mornye/utils/file_access.dart';

typedef _FileMatches = List<Map<String, dynamic>?>;

Future<_FileMatches> _downloads(HistoryDatabase history, List<Track> tracks) =>
    history.findExistingTracks([
      for (final track in tracks)
        HistoryLookupRequest(
          spotifyId: track.id,
          isrc: track.isrc,
          trackName: track.name,
          artistName: track.artistName,
        ),
    ]);

Future<_FileMatches> _scanned(LibraryDatabase library, List<Track> tracks) =>
    library.findExistingBatch([
      for (final track in tracks)
        LocalLibraryBatchLookupRequest(
          id: (track.source ?? '').toLowerCase() == 'local' ? track.id : null,
          isrc: track.isrc,
          trackName: track.name,
          artistName: track.artistName,
        ),
    ]);

/// The first song file on this device that one of [tracks] has, a download
/// before a scanned file, without checking it still exists. A cover that
/// cannot load shows the artwork inside it.
Future<String?> firstTrackSongFile(
  List<Track> tracks, {
  required LibraryDatabase library,
  required HistoryDatabase history,
}) async {
  if (tracks.isEmpty) return null;
  final downloads = await _downloads(history, tracks);
  final first = downloads.first?['filePath']?.toString();
  if (DownloadedEmbeddedCoverResolver.isLocalSource(first)) return first;
  final scanned = await _scanned(library, tracks);
  for (var index = 0; index < tracks.length; index++) {
    for (final row in [if (index != 0) downloads[index], scanned[index]]) {
      final path = row?['filePath']?.toString();
      if (DownloadedEmbeddedCoverResolver.isLocalSource(path)) return path;
    }
  }
  return null;
}

/// The file each of [tracks] plays from, or null when it has none: a scanned
/// Library file first when [includeLocal] (Local Library is on), then a
/// download. [missingHistoryIds] names downloads whose file is gone, which
/// callers may remove from History. A cancelled read never reports removals.
Future<({List<String?> paths, Set<String> missingHistoryIds})>
resolveTrackFiles(
  List<Track> tracks, {
  required LibraryDatabase library,
  required HistoryDatabase history,
  required bool includeLocal,
  bool Function()? isCancelled,
  Future<String?> Function(String source, String? historyId)? recoverDownload,
}) async {
  if (tracks.isEmpty) {
    return (paths: const <String?>[], missingHistoryIds: const <String>{});
  }
  final [historyMatches, localMatches] = await Future.wait<_FileMatches>([
    _downloads(history, tracks),
    if (includeLocal) _scanned(library, tracks) else Future.value(const []),
  ]);

  final results = List<String?>.filled(tracks.length, null);
  final safPaths = <String>{};
  for (final row in localMatches.followedBy(historyMatches)) {
    final path = row?['filePath']?.toString();
    if (path != null && isContentUri(path)) {
      safPaths.add(stripCueTrackSuffix(path));
    }
  }
  final saf = safPaths.isEmpty
      ? const <String, bool?>{}
      : await safFileStates(
          safPaths.toList(growable: false),
          isCancelled: isCancelled,
        );
  final existsChecks = <String, Future<bool>>{};
  final invalidHistoryIds = <String>{};
  late final recovery = DownloadFileRecovery(history: history);
  var next = 0;
  final workerCount = tracks.length < 8 ? tracks.length : 8;

  // Older bindings may lack a batch answer. A single check can still
  // enable playback, but cannot prove that a SAF download was deleted.
  Future<bool> probe(String path) => existsChecks.putIfAbsent(
    path,
    () => backingFileExists(path).catchError((Object _) => false),
  );

  Future<void> worker() async {
    while (isCancelled?.call() != true) {
      final index = next++;
      if (index >= tracks.length) return;
      if (includeLocal) {
        final localPath = localMatches[index]?['filePath']?.toString() ?? '';
        final local = stripCueTrackSuffix(localPath);
        if (local.isNotEmpty && (saf[local] ?? await probe(local))) {
          results[index] = localPath;
          continue;
        }
      }

      final historyMatch = historyMatches[index];
      final historyPath = historyMatch?['filePath']?.toString() ?? '';
      final source = stripCueTrackSuffix(historyPath);
      if (source.isEmpty) continue;
      if (saf[source] ?? await probe(source)) {
        results[index] = historyPath;
        continue;
      }
      if (isCancelled?.call() == true) return;
      final historyId = historyMatch?['id']?.toString() ?? '';
      try {
        final moved = recoverDownload != null
            ? await recoverDownload(historyPath, historyId)
            : await recovery.recover(
                historyPath,
                historyId: historyId,
                knownMissing: true,
              );
        if (moved != null) {
          results[index] = moved;
          continue;
        }
      } catch (_) {
        // Failed access or a concurrent edit cannot establish an orphan.
        continue;
      }
      final stored = isContentUri(source)
          ? saf[source]
          : await storedFileState(historyPath);
      if (historyId.isNotEmpty && stored == false) {
        invalidHistoryIds.add(historyId);
      }
    }
  }

  await Future.wait(List.generate(workerCount, (_) => worker()));
  return (
    paths: results,
    missingHistoryIds: isCancelled?.call() == true
        ? const <String>{}
        : invalidHistoryIds,
  );
}
