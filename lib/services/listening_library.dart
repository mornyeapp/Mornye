import 'package:mornye/models/download_history.dart';
import 'package:mornye/models/unified_library_item.dart';
import 'package:mornye/services/history_database.dart';
import 'package:mornye/services/library_database.dart';
import 'package:mornye/services/listening_statistics.dart';
import 'package:mornye/utils/string_utils.dart';

String _fold(String text) => composeUnicode(text.trim()).toLowerCase();

/// A synced listening key can name a file on another device. Use the
/// Library's indexes, then check all three tags before playing a substitute.
/// The looser matches used to detect duplicate downloads can change editions.
Future<Map<String, UnifiedLibraryItem>> findListeningCopies(
  Iterable<ListeningTrack> tracks, {
  required bool includeLocal,
}) async {
  final wanted = [
    for (final track in tracks)
      if (track.title.trim().isNotEmpty && track.artist.trim().isNotEmpty)
        track,
  ];
  if (wanted.isEmpty) return const {};
  final history = HistoryDatabase.instance;
  final downloads = await history.findExistingTracks([
    for (final track in wanted)
      HistoryLookupRequest(
        spotifyId: '',
        trackName: track.title,
        artistName: track.artist,
        albumName: track.album,
      ),
  ]);
  final ids = {
    for (final row in downloads)
      if (row != null) row['id'] as String,
  };
  final rows = await history.getByIds(ids);
  final matches = <String, UnifiedLibraryItem>{};
  void consider(ListeningTrack track, UnifiedLibraryItem item) {
    if (_fold(track.title) == _fold(item.trackName) &&
        _fold(track.artist) == _fold(item.artistName) &&
        _fold(track.album) == _fold(item.albumName)) {
      matches[track.key] = item;
    }
  }

  for (final (i, track) in wanted.indexed) {
    if (rows[downloads[i]?['id']] case final row?) {
      consider(
        track,
        UnifiedLibraryItem.fromDownloadHistory(
          DownloadHistoryItem.fromJson(row),
        ),
      );
    }
  }
  if (includeLocal) {
    final missing = wanted.where((t) => !matches.containsKey(t.key)).toList();
    final local = await LibraryDatabase.instance.findExistingBatch([
      for (final track in missing)
        LocalLibraryBatchLookupRequest(
          trackName: track.title,
          artistName: track.artist,
          albumName: track.album,
        ),
    ]);
    for (final (i, track) in missing.indexed) {
      if (local[i] case final row?) {
        consider(
          track,
          UnifiedLibraryItem.fromLocalLibrary(LocalLibraryItem.fromJson(row)),
        );
      }
    }
  }
  return matches;
}
