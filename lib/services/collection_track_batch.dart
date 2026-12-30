import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:path_provider/path_provider.dart';
import 'package:sqflite/sqflite.dart';
import 'package:mornye/utils/album_artwork_match.dart';
import 'package:mornye/utils/artist_utils.dart';
import 'package:mornye/utils/isrc_utils.dart';
import 'package:mornye/models/library_collections.dart';
import 'package:mornye/models/track.dart';
import 'package:mornye/services/platform_bridge.dart';
import 'package:mornye/services/sqlite_helpers.dart' as sqlite;
import 'package:mornye/services/sqlite_native_snapshot.dart';
import 'package:mornye/utils/logger.dart';

// Small selections cost less inline; reserve worker setup for larger lists.
const _workerThreshold = 1024;
const _nativeThreshold = 2048;
var _attachmentSequence = 0;
final _log = AppLogger('CollectionTrackBatch');

class PreparedCollectionTrackBatch {
  const PreparedCollectionTrackBatch({
    required this.entries,
    required this.duplicates,
    required this.rows,
    this.rowsPath,
    this.inputDirectory,
  });

  final List<CollectionTrackEntry> entries;
  final int duplicates;
  final List<Map<String, String>> rows;
  final String? rowsPath;
  final String? inputDirectory;

  Future<void> dispose() async {
    final directory = inputDirectory;
    if (directory != null) await _removeDirectory(directory);
  }
}

/// Reserve provider IDs before assigning interchangeable ISRC copies.
/// Otherwise a shared ISRC can take the only match for a track with no code.
class PlaylistOccurrenceMatch {
  final _remaining = <String, int>{};
  final _positions = <String, List<int>>{};
  final _matched = <int>{};
  final _inspect = <String>{};

  bool get needsProviderIds => _inspect.isNotEmpty;
  bool needsProviderId(String key) =>
      _inspect.contains(playlistEntrySongKey(key));

  void matchLocal(Track track) =>
      _match(trackCollectionKey(track), _providerId(track));

  static String _providerId(Track track) =>
      libraryTrackCollectionKey(id: track.id, source: track.source);

  void _match(String identity, String providerId) {
    final positions = _positions[providerId];
    final remaining = _remaining[identity] ?? 0;
    if (remaining == 0 || positions == null || positions.isEmpty) return;
    _matched.add(positions.removeLast());
    _remaining[identity] = remaining - 1;
  }

  Set<int> finish(List<Track> tracks) {
    for (var i = 0; i < tracks.length; i++) {
      if (_matched.contains(i)) continue;
      final base = trackCollectionKey(tracks[i]);
      final count = _remaining[base] ?? 0;
      if (count > 0) {
        _matched.add(i);
        _remaining[base] = count - 1;
      }
    }
    return _matched;
  }

  /// Whether a local copy of [key] is still unmatched after [finish].
  bool isSpare(String key) => (_remaining[playlistEntrySongKey(key)] ?? 0) > 0;

  /// Match a spare copy from another provider by its tags, for songs without
  /// an ISRC on both sides. Call after [finish], whose result this extends.
  Future<void> matchTags(List<Track> tracks, Stream<Track> spares) async {
    final byTitle = <String, List<int>>{};
    for (var i = 0; i < tracks.length; i++) {
      if (_matched.contains(i)) continue;
      final title = artworkMatchText(tracks[i].name);
      if (title.isNotEmpty) (byTitle[title] ??= []).add(i);
    }
    await for (final local in spares) {
      final identity = trackCollectionKey(local);
      final count = _remaining[identity] ?? 0;
      if (count == 0) continue;
      final position = byTitle[artworkMatchText(local.name)]
          ?.where((i) => !_matched.contains(i) && _sameTags(local, tracks[i]))
          .firstOrNull;
      if (position == null) continue;
      _matched.add(position);
      _remaining[identity] = count - 1;
    }
  }

  /// Titles already match. A wrong match would hide a song for good, so an
  /// unknown length is no match.
  static bool _sameTags(Track a, Track b) {
    if (a.source == b.source ||
        normalizeIsrc(a.isrc).isNotEmpty && normalizeIsrc(b.isrc).isNotEmpty) {
      return false;
    }
    final artist = _firstArtist(a);
    return artist.isNotEmpty &&
        artist == _firstArtist(b) &&
        a.duration > 0 &&
        b.duration > 0 &&
        (a.duration - b.duration).abs() <= 3;
  }

  static String _firstArtist(Track track) => artworkMatchText(
    splitArtistNames(track.artistName).firstOrNull ?? track.artistName,
  );
}

/// A null result means membership alone already covers the entire source.
Future<PlaylistOccurrenceMatch?> matchPlaylistOccurrences(
  Set<String> keys,
  List<Track> tracks,
) async {
  PlaylistOccurrenceMatch? compare() {
    final result = PlaylistOccurrenceMatch();
    final local = result._remaining;
    for (final key in keys) {
      final base = playlistEntrySongKey(key);
      local[base] = (local[base] ?? 0) + 1;
    }
    final demand = <String, int>{};
    for (final track in tracks) {
      final base = trackCollectionKey(track);
      demand[base] = (demand[base] ?? 0) + 1;
    }
    final missing = demand.keys.where(
      (key) => demand[key]! > (local[key] ?? 0),
    );
    if (missing.isEmpty) return null;

    // Only an unrecognised provider key can require looking inside an
    // otherwise fully matched ISRC group. Keep ordinary lazy checks cheap.
    final missingId = missing.any((key) => !key.startsWith('isrc:'));
    for (final entry in local.entries) {
      if (entry.key.startsWith('isrc:') &&
          (missingId || entry.value > (demand[entry.key] ?? 0))) {
        result._inspect.add(entry.key);
      }
    }
    // Pop uncoded occurrences first: unlike coded copies they cannot
    // match a second provider ID via ISRC. Preserve order within each set.
    for (final coded in [true, false]) {
      for (var i = tracks.length - 1; i >= 0; i--) {
        final track = tracks[i];
        final hasCode = track.isrc?.trim().isNotEmpty == true;
        if (hasCode != coded) continue;
        final id = PlaylistOccurrenceMatch._providerId(track);
        (result._positions[id] ??= []).add(i);
      }
    }
    for (final key in keys) {
      final base = playlistEntrySongKey(key);
      if (!base.startsWith('isrc:')) result._match(base, base);
    }
    return result;
  }

  if (keys.length + tracks.length < _workerThreshold) return compare();
  return Isolate.run(compare);
}

/// Deduplication and encoding share one worker. Large native batches return a
/// file path instead of transferring thousands of JSON maps back through UI.
Future<PreparedCollectionTrackBatch> prepareCollectionTrackBatch({
  required Iterable<Track> tracks,
  required Set<String> existingKeys,
  required DateTime addedAt,
  bool preserveOccurrences = false,
  Set<int>? matchedPositions,
  bool? useNative,
  Directory? temporaryDirectory,
}) async {
  final snapshot = tracks.toList(growable: false);
  String? inputDirectory;
  if (snapshot.length >= _nativeThreshold &&
      (useNative ?? PlatformBridge.supportsCoreBackend)) {
    inputDirectory =
        (await (temporaryDirectory ?? await getTemporaryDirectory()).createTemp(
          'playlist-input-',
        )).path;
  }
  try {
    if (snapshot.length < _workerThreshold) {
      return _prepare(
        snapshot,
        existingKeys,
        addedAt,
        inputDirectory,
        preserveOccurrences,
        matchedPositions,
      );
    }
    return await Isolate.run(
      () => _prepare(
        snapshot,
        existingKeys,
        addedAt,
        inputDirectory,
        preserveOccurrences,
        matchedPositions,
      ),
    );
  } catch (_) {
    if (inputDirectory != null) await _removeDirectory(inputDirectory);
    rethrow;
  }
}

PreparedCollectionTrackBatch _prepare(
  List<Track> tracks,
  Set<String> existingKeys,
  DateTime addedAt,
  String? inputDirectory,
  bool preserveOccurrences,
  Set<int>? matchedPositions,
) {
  final keys = <String>{};
  final entries = <CollectionTrackEntry>[];
  var duplicates = 0;
  final importKeys = preserveOccurrences
      ? playlistImportKeys(
          tracks,
          occupied: existingKeys,
          matchedPositions: matchedPositions,
        ).iterator
      : null;
  for (final (index, track) in tracks.indexed) {
    importKeys?.moveNext();
    if (matchedPositions?.contains(index) == true) {
      duplicates++;
      continue;
    }
    final key = importKeys?.current ?? trackCollectionKey(track);
    if (existingKeys.contains(key) || !keys.add(key)) {
      duplicates++;
    } else {
      entries.add(
        CollectionTrackEntry(key: key, track: track, addedAt: addedAt),
      );
    }
  }
  final rows = <Map<String, String>>[];
  String? rowsPath;
  if (inputDirectory != null && entries.length >= _nativeThreshold) {
    rowsPath = '$inputDirectory/rows.ndjson';
    final file = File(rowsPath).openSync(mode: FileMode.write);
    try {
      var buffer = StringBuffer();
      for (final entry in entries) {
        buffer.writeln(
          jsonEncode({'key': entry.key, 'track': entry.track.toJson()}),
        );
        if (buffer.length >= 64 * 1024) {
          file.writeStringSync(buffer.toString());
          buffer = StringBuffer();
        }
      }
      if (buffer.isNotEmpty) file.writeStringSync(buffer.toString());
    } finally {
      file.closeSync();
    }
  } else {
    final timestamp = addedAt.toIso8601String();
    for (final entry in entries) {
      rows.add({
        'track_key': entry.key,
        'track_json': jsonEncode(entry.track.toJson()),
        'added_at': timestamp,
      });
    }
  }
  return PreparedCollectionTrackBatch(
    entries: entries,
    duplicates: duplicates,
    rows: rows,
    rowsPath: rowsPath,
    inputDirectory: inputDirectory,
  );
}

/// Rust exclusively builds a new private database. Publication and the
/// playlist timestamp stay in one transaction on the existing sqflite owner.
Future<void> publishPlaylistBatch({
  required Database database,
  required String playlistId,
  required String updatedAt,
  required String rowsPath,
  required int expectedCount,
  Future<void> Function(Transaction)? beforeWrite,
  Future<Map<String, dynamic>> Function(Map<String, dynamic>)? nativeJobRunner,
  Directory? temporaryDirectory,
}) => _publishTrackBatch(
  database: database,
  playlistId: playlistId,
  beforeWrite: beforeWrite,
  updatedAt: updatedAt,
  rowsPath: rowsPath,
  expectedCount: expectedCount,
  nativeJobRunner: nativeJobRunner,
  temporaryDirectory: temporaryDirectory,
);

Future<void> publishLovedBatch({
  required Database database,
  required String addedAt,
  required String rowsPath,
  required int expectedCount,
  Future<Map<String, dynamic>> Function(Map<String, dynamic>)? nativeJobRunner,
  Directory? temporaryDirectory,
}) => _publishTrackBatch(
  database: database,
  playlistId: null,
  updatedAt: addedAt,
  rowsPath: rowsPath,
  expectedCount: expectedCount,
  nativeJobRunner: nativeJobRunner,
  temporaryDirectory: temporaryDirectory,
);

Future<void> _publishTrackBatch({
  required Database database,
  required String? playlistId,
  required String updatedAt,
  required String rowsPath,
  required int expectedCount,
  Future<void> Function(Transaction)? beforeWrite,
  required Future<Map<String, dynamic>> Function(Map<String, dynamic>)?
  nativeJobRunner,
  required Directory? temporaryDirectory,
}) async {
  // The native staging format contains only ordered keys and track JSON.
  // Both destinations share it; only this owner chooses the live table.
  final directory = await (temporaryDirectory ?? await getTemporaryDirectory())
      .createTemp('playlist-stage-');
  final stagedPath = '${directory.path}/playlist_additions.db';
  var detached = true;
  try {
    final result = await (nativeJobRunner ?? PlatformBridge.runNativeDataJob)({
      'operation': 'collections_stage_playlist_additions',
      'rows_path': rowsPath,
      'output_path': stagedPath,
      'expected_count': expectedCount,
    });
    if (result['committed'] != true ||
        result['published'] != true ||
        result['count'] != expectedCount ||
        result['path'] != stagedPath) {
      throw const FormatException('Incomplete collection track staging');
    }
    final alias = 'playlist_additions_${_attachmentSequence++}';
    await database.execute('ATTACH DATABASE ? AS $alias', [stagedPath]);
    detached = false;
    var committed = false;
    try {
      await sqlite.transactionWithBusyRetry(database, (txn) async {
        await beforeWrite?.call(txn);
        if (playlistId == null) {
          await txn.execute(
            'INSERT OR REPLACE INTO main.loved_tracks '
            '(track_key,track_json,added_at) '
            'SELECT track_key,track_json,? FROM $alias.playlist_additions '
            'ORDER BY position',
            [updatedAt],
          );
          return;
        }
        // Sync must roll back on a conflicting external writer.
        final insert = beforeWrite == null ? 'INSERT OR REPLACE' : 'INSERT';
        await txn.execute(
          '$insert INTO main.playlist_tracks '
          '(playlist_id,track_key,track_json,added_at) '
          'SELECT ?,track_key,track_json,? FROM $alias.playlist_additions '
          'ORDER BY position',
          [playlistId, updatedAt],
        );
        await txn.update(
          'playlists',
          {'updated_at': updatedAt},
          where: 'id = ?',
          whereArgs: [playlistId],
        );
      });
      committed = true;
    } finally {
      try {
        await detachNativeSqliteSnapshot(database, alias, stagedPath);
        detached = true;
      } on NativeSqliteSnapshotDetachException {
        if (!committed) rethrow;
        _log.w('Collection saved; retaining staging after failed DETACH');
      }
    }
  } finally {
    // This output directory is separate from the input batch so its owner can
    // always remove the input even if a failed DETACH retains the SQLite file.
    if (detached) await _removeDirectory(directory.path);
  }
}

Future<void> _removeDirectory(String path) async {
  try {
    await Directory(path).delete(recursive: true);
  } on FileSystemException catch (error) {
    _log.w('Could not remove playlist staging: $error');
  }
}
