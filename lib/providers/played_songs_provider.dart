import 'package:flutter/foundation.dart' show immutable, listEquals;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mornye/models/unified_library_item.dart';
import 'package:mornye/providers/download_history_provider.dart';
import 'package:mornye/providers/library_song_reads.dart';
import 'package:mornye/services/library_database.dart';
import 'package:mornye/services/listening_library.dart';
import 'package:mornye/services/listening_statistics.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/utils/file_access.dart';

/// A song of the listening record with its Library entry, or none for a file
/// played from outside the Library.
typedef PlayedSong = ({ListeningTrack track, UnifiedLibraryItem? item});

/// A played key's Library entry: a download or a scanned file, or none.
/// [hidden] is a scanned file while Local Library is off.
typedef PlayedSongMatch = ({UnifiedLibraryItem? item, bool hidden});

/// [totals] that can still play, in order, matched to their Library entry
/// as a download first, then as a scanned file. Home also shows playable
/// files outside the Library. Statistics only offers Library actions.
Future<List<PlayedSong>> matchPlayedSongs(
  List<ListeningTotal> totals, {
  required DownloadHistoryNotifier history,
  required bool includeLocal,
  required Map<String, PlayedSongMatch> matches,
  bool libraryOnly = false,
}) async {
  final missing = [
    for (final total in totals)
      if (!matches.containsKey(total.track.key)) total.track.key,
  ];
  if (missing.isNotEmpty) {
    final database = LibraryDatabase.instance;
    final downloads = await history.getByFilePathsAsync(missing);
    final scannedKeys = [
      if (includeLocal || !libraryOnly)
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
    if (libraryOnly) {
      final copies = await findListeningCopies(
        totals.map((t) => t.track).where((t) => matches[t.key]?.item == null),
        includeLocal: includeLocal,
      );
      for (final entry in copies.entries) {
        matches[entry.key] = (item: entry.value, hidden: false);
      }
    }
  }
  // Only the Library matches are cached. A file opened directly may have
  // gone since the last refresh, and several CUE tracks may share it.
  final outside = {
    if (!libraryOnly)
      for (final total in totals)
        if (matches[total.track.key] case (item: null, hidden: false))
          total.track.key: stripCueTrackSuffix(total.track.key),
  };
  final present = outside.isEmpty
      ? const <String, bool?>{}
      : await _presentFiles(outside.values.toSet());
  return [
    for (final total in totals)
      if (matches[total.track.key] case (
        item: final item,
        hidden: false,
      ) when item != null || present[outside[total.track.key]] == true)
        (track: total.track, item: item),
  ];
}

/// A page of listening history can contain hundreds of unavailable files.
/// Retry inconclusive document checks individually on older bindings.
Future<Map<String, bool?>> _presentFiles(Set<String> files) async {
  final documents = files.where(isContentUri).toList(growable: false);
  final results = documents.isEmpty || isDesktopPlatform
      ? <String, bool?>{}
      : await safFileStates(documents);
  final rest = files.where((path) => results[path] == null).toList();
  const limit = 16;
  for (var i = 0; i < rest.length; i += limit) {
    await Future.wait(
      rest.skip(i).take(limit).map((path) async {
        results[path] = await backingFileExists(
          path,
        ).catchError((Object _) => false);
      }),
    );
  }
  return results;
}

/// The songs a list of the listening record shows. Two are equal while they
/// name the same songs, whatever their figures.
@immutable
class ShownSongs {
  ShownSongs(this.totals)
    : _keys = [
        for (final t in totals)
          (t.track.key, t.track.title, t.track.artist, t.track.album),
      ];

  final List<ListeningTotal> totals;
  final List<(String, String, String, String)> _keys;

  @override
  bool operator ==(Object other) =>
      other is ShownSongs && listEquals(other._keys, _keys);

  @override
  int get hashCode => Object.hashAll(_keys);
}

/// Those of the shown songs that are in the Library, in order.
final shownSongsInLibraryProvider = FutureProvider.autoDispose
    .family<List<PlayedSong>, ShownSongs>(
      (ref, shown) => matchPlayedSongs(
        shown.totals,
        history: ref.read(downloadHistoryProvider.notifier),
        includeLocal: watchLibrarySongs(ref),
        libraryOnly: true,
        matches: {},
      ),
    );
