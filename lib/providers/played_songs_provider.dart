import 'package:flutter/foundation.dart' show immutable, listEquals;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mornye/models/unified_library_item.dart';
import 'package:mornye/providers/download_history_provider.dart';
import 'package:mornye/providers/library_song_reads.dart';
import 'package:mornye/services/library_database.dart';
import 'package:mornye/services/listening_statistics.dart';
import 'package:mornye/utils/file_access.dart';

/// A song of the listening record with its Library entry, or none for a file
/// played from outside the Library.
typedef PlayedSong = ({ListeningTrack track, UnifiedLibraryItem? item});

/// A played key's Library entry: a download or a scanned file, or none.
/// [hidden] is a scanned file while Local Library is off.
typedef PlayedSongMatch = ({UnifiedLibraryItem? item, bool hidden});

/// [totals] that can still play, in order, matched to their Library entry
/// as a download first, then as a scanned file. All lookups of a round run
/// together; [matches] keeps them while the Library stays the same.
Future<List<PlayedSong>> matchPlayedSongs(
  List<ListeningTotal> totals, {
  required DownloadHistoryNotifier history,
  required bool includeLocal,
  required Map<String, PlayedSongMatch> matches,
}) async {
  final missing = [
    for (final total in totals)
      if (!matches.containsKey(total.track.key)) total.track.key,
  ];
  if (missing.isNotEmpty) {
    final database = LibraryDatabase.instance;
    final downloads = await history.getByFilePathsAsync(missing);
    final scannedKeys = [
      for (final key in missing)
        if (!downloads.containsKey(key)) key,
    ];
    final scannedIds = scannedKeys.isEmpty
        ? const <String, String>{}
        : await database.getPhysicalFileIdsByPath(scannedKeys);
    // With Local Library off its songs stay off Home as well.
    final rows = includeLocal && scannedIds.isNotEmpty
        ? {
            for (final row in await database.getByIds(
              scannedIds.values.toSet().toList(growable: false),
            ))
              row['id']: row,
          }
        : const <Object?, Map<String, dynamic>>{};
    for (final key in missing) {
      if (downloads[key] case final downloaded?) {
        matches[key] = (
          item: UnifiedLibraryItem.fromDownloadHistory(downloaded),
          hidden: false,
        );
      }
    }
    for (final key in scannedKeys) {
      final id = scannedIds[key];
      final row = id == null ? null : rows[id];
      matches[key] = (
        item: row == null
            ? null
            : UnifiedLibraryItem.fromLocalLibrary(
                LocalLibraryItem.fromJson(row),
              ),
        hidden: id != null && !includeLocal,
      );
    }
  }
  // Files played from outside the Library stay while they still exist,
  // checked each time since they can go at any moment.
  final outside = [
    for (final total in totals)
      if (matches[total.track.key] case (item: null, hidden: false))
        total.track.key,
  ];
  final present = await Future.wait(outside.map(fileExists));
  final exists = {
    for (final (index, key) in outside.indexed) key: present[index],
  };
  return [
    for (final total in totals)
      if (matches[total.track.key]! case (
        :final item,
        :final hidden,
      ) when !hidden && (item != null || exists[total.track.key]!))
        (track: total.track, item: item),
  ];
}

/// The songs a list of the listening record shows. Two are equal while they
/// name the same songs, whatever their figures.
@immutable
class ShownSongs {
  ShownSongs(this.totals) : _keys = [for (final t in totals) t.track.key];

  final List<ListeningTotal> totals;
  final List<String> _keys;

  @override
  bool operator ==(Object other) =>
      other is ShownSongs && listEquals(other._keys, _keys);

  @override
  int get hashCode => Object.hashAll(_keys);
}

/// Those of the shown songs that are in the Library, in order.
final shownSongsInLibraryProvider = FutureProvider.autoDispose
    .family<List<PlayedSong>, ShownSongs>((ref, shown) async {
      final includeLocal = watchLibrarySongs(ref);
      final songs = await matchPlayedSongs(
        shown.totals,
        history: ref.read(downloadHistoryProvider.notifier),
        includeLocal: includeLocal,
        matches: {},
      );
      return [
        for (final song in songs)
          if (song.item != null) song,
      ];
    });
