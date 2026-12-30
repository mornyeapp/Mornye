import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:mornye/services/playback_normalization.dart';
import 'package:mornye/services/sqlite_helpers.dart' as sqlite;
import 'package:mornye/utils/audio_format_utils.dart'
    show replayGainMetadataWasRead;
import 'package:mornye/utils/file_access.dart';
import 'package:mornye/utils/logger.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite/sqflite.dart';

final _log = AppLogger('AutomaticPreamp');

/// What the gain tags of the Library ask of volume normalization.
@immutable
class LibraryGain {
  const LibraryGain({
    required this.songs,
    required this.highest,
    required this.typical,
    this.title = '',
    this.artist = '',
  });

  /// No song has gain tags.
  static const none = LibraryGain(songs: 0, highest: 0, typical: 0);

  /// The lowest pre-amp, as on its slider.
  static const lowestPreampDb = -15.0;

  /// How many songs have a gain.
  final int songs;

  /// The highest gain, in dB, and the song that asks for it.
  final double highest;
  final String title, artist;

  /// The middle one of all gains.
  final double typical;

  /// The highest pre-amp at which no song has to be turned up, never above 0.
  double get preampDb {
    if (highest <= 0) return 0;
    // The small step keeps 6.3 from becoming 6.4 through rounding errors.
    final needed = (highest * 10 - 1e-6).ceil() / 10;
    return needed == 0 ? 0 : max(-needed, lowestPreampDb);
  }

  /// Whether the quietest songs need more than the lowest pre-amp.
  bool get atLimit => highest > -lowestPreampDb;

  /// What a song without tags is turned down by: as much as most songs.
  double get untaggedGainDb => min(typical, 0);

  Map<String, Object> toJson() => {
    'songs': songs,
    'highest': highest,
    'typical': typical,
    'title': title,
    'artist': artist,
  };

  static LibraryGain? fromJson(Object? json) => switch (json) {
    {
      'songs': final int songs,
      'highest': final num highest,
      'typical': final num typical,
      'title': final String title,
      'artist': final String artist,
    } =>
      LibraryGain(
        songs: songs,
        highest: highest.toDouble(),
        typical: typical.toDouble(),
        title: title,
        artist: artist,
      ),
    _ => null,
  };

  @override
  bool operator ==(Object other) =>
      other is LibraryGain &&
      other.songs == songs &&
      other.highest == highest &&
      other.typical == typical &&
      other.title == title &&
      other.artist == artist;

  @override
  int get hashCode => Object.hash(songs, highest, typical, title, artist);
}

/// The Library's gain in each gain mode.
typedef LibraryGains = ({LibraryGain track, LibraryGain album});

/// [gains] is null until the tags were read once; [reading] counts the files
/// while they are.
typedef AutomaticPreampState = ({
  LibraryGains? gains,
  ({int done, int total})? reading,
});

/// The pre-amp that the Library's quietest song decides, shared by the player
/// and Settings and kept across runs, so the first song starts at it.
class AutomaticPreamp extends ValueNotifier<AutomaticPreampState> {
  AutomaticPreamp({Future<SharedPreferences> Function()? preferences})
    : _preferences = preferences ?? SharedPreferences.getInstance,
      super((gains: null, reading: null));

  static final instance = AutomaticPreamp();
  static const preferencesKey = 'automatic_preamp';

  final Future<SharedPreferences> Function() _preferences;
  Future<void>? _loading;

  /// Tells that the gain tags of a file changed.
  final edits = ValueNotifier<String?>(null);

  Future<void> load() => _loading ??= _load();

  Future<void> _load() async {
    try {
      final stored = (await _preferences()).getString(preferencesKey);
      final json = stored == null ? null : jsonDecode(stored);
      if (json is! Map || value.gains != null) return;
      final track = LibraryGain.fromJson(json['track']);
      final album = LibraryGain.fromJson(json['album']);
      if (track == null || album == null) return;
      value = (gains: (track: track, album: album), reading: value.reading);
    } catch (error) {
      _log.w('Could not read the automatic pre-amp: $error');
    }
  }

  void showReading(int done, int total) =>
      value = (gains: value.gains, reading: (done: done, total: total));

  void stopReading() {
    if (value.reading != null) value = (gains: value.gains, reading: null);
  }

  Future<void> save(LibraryGains gains) async {
    await load();
    final changed = value.gains != gains;
    value = (gains: gains, reading: null);
    if (!changed) return;
    await _store(
      (preferences) => preferences.setString(
        preferencesKey,
        jsonEncode({
          'track': gains.track.toJson(),
          'album': gains.album.toJson(),
        }),
      ),
    );
  }

  /// Forgets the gains, so turning it on again waits for current ones.
  Future<void> clear() async {
    await load();
    value = (gains: null, reading: null);
    await _store((preferences) => preferences.remove(preferencesKey));
  }

  Future<void> _store(Future<bool> Function(SharedPreferences) write) async {
    try {
      await write(await _preferences());
    } catch (error) {
      _log.w('Could not keep the automatic pre-amp: $error');
    }
  }

  void noteEdit(String path) {
    edits.value = null;
    edits.value = path;
  }
}

/// The gain tags of the Library's songs and downloads on this device, read
/// once per file. The scan and the native writers only note that a song has
/// such tags, so only those files are read, and only for the automatic
/// pre-amp. Songs from the network are left out.
class SongGainIndex {
  SongGainIndex({
    required Future<Database> Function() openDatabase,
    required this.readMetadata,
    DateTime Function()? now,
  }) : _openDatabase = openDatabase,
       _now = now ?? DateTime.now;

  static const _table = 'song_gains';
  static const _batch = 32;
  static const _parallel = 2;

  /// A file that could not be read is tried again after this long.
  static const _retry = Duration(days: 1);

  /// Silent tracks carry gains above this, in dB; they are no quiet songs.
  static const _silence = 30;

  /// A connection with the download history attached as `history_db`.
  final Future<Database> Function() _openDatabase;
  final Future<Map<String, dynamic>> Function(String path) readMetadata;
  final DateTime Function() _now;
  final _edited = <String>{};
  Database? _ready;

  Future<Database> _database() async {
    final db = await _openDatabase();
    if (identical(db, _ready)) return db;
    await db.execute('''
      CREATE TABLE IF NOT EXISTS $_table (
        file_path TEXT PRIMARY KEY,
        file_mod_time INTEGER,
        track_gain REAL,
        album_gain REAL,
        checked_at INTEGER NOT NULL
      )
    ''');
    return _ready = db;
  }

  static String _songs(bool includeLocal, String columns, String localTime) => [
    if (includeLocal)
      'SELECT $columns, $localTime AS stamp FROM library_visible '
          'WHERE has_replaygain = 1',
    'SELECT $columns, NULL AS stamp FROM history_db.history '
        'WHERE has_replaygain = 1',
  ].join(' UNION ALL ');

  /// Reads the files whose gain is not known yet. False when [isCancelled]
  /// stopped it; the next call goes on from there.
  Future<bool> refresh({
    required bool includeLocal,
    required bool Function() isCancelled,
    void Function(int done, int total)? onProgress,
  }) async {
    final db = await _database();
    final pending = await db.rawQuery(
      '''
      SELECT s.file_path, s.stamp FROM (
        SELECT file_path, MAX(stamp) AS stamp
        FROM (${_songs(includeLocal, 'file_path', 'file_mod_time')})
        WHERE file_path != '' AND file_path NOT LIKE 'network://%'
        GROUP BY file_path
      ) s LEFT JOIN $_table g ON g.file_path = s.file_path
      WHERE g.file_path IS NULL
        OR (s.stamp IS NOT NULL AND g.file_mod_time IS NOT s.stamp)
        OR (g.track_gain IS NULL AND g.album_gain IS NULL
          AND g.checked_at <= ?)
      ORDER BY s.file_path
      ''',
      [_now().subtract(_retry).millisecondsSinceEpoch],
    );
    for (var start = 0; start < pending.length; start += _batch) {
      if (isCancelled()) return false;
      onProgress?.call(start, pending.length);
      await _readBatch(db, pending.skip(start).take(_batch).toList());
    }
    return !isCancelled();
  }

  Future<void> _readBatch(Database db, List<Map<String, Object?>> rows) async {
    _edited.clear();
    final gains = <({double? track, double? album})>[];
    for (var start = 0; start < rows.length; start += _parallel) {
      gains.addAll(
        await Future.wait([
          for (final row in rows.skip(start).take(_parallel))
            _read(row['file_path']! as String),
        ]),
      );
    }
    final checked = _now().millisecondsSinceEpoch;
    await sqlite.transactionWithBusyRetry(db, (txn) async {
      final batch = txn.batch();
      for (final (i, row) in rows.indexed) {
        // Its tags changed after they were read here.
        if (_edited.contains(row['file_path'])) continue;
        batch.insert(_table, {
          'file_path': row['file_path'],
          'file_mod_time': row['stamp'],
          'track_gain': gains[i].track,
          'album_gain': gains[i].album,
          'checked_at': checked,
        }, conflictAlgorithm: ConflictAlgorithm.replace);
      }
      await batch.commit(noResult: true);
    });
  }

  Future<({double? track, double? album})> _read(String path) async {
    const unknown = (track: null, album: null);
    // A CUE track has no file, and no gain, of its own.
    if (isCueVirtualPath(path)) return unknown;
    try {
      final metadata = await readMetadata(path);
      if (metadata['error'] != null || !replayGainMetadataWasRead(metadata)) {
        return unknown;
      }
      return (
        track: replayGainDb(metadata['replaygain_track_gain']),
        album: replayGainDb(metadata['replaygain_album_gain']),
      );
    } catch (_) {
      return unknown;
    }
  }

  /// Reads the file at [path] again next time: its tags changed.
  Future<void> forget(String path) async {
    _edited.add(path);
    final db = await _database();
    await sqlite.transactionWithBusyRetry(
      db,
      (txn) => txn.delete(_table, where: 'file_path = ?', whereArgs: [path]),
    );
  }

  /// What the gains read so far ask for.
  Future<LibraryGains> gains({required bool includeLocal}) async {
    final db = await _database();
    return (
      track: await _gain(db, includeLocal, 'track_gain', 'album_gain'),
      album: await _gain(db, includeLocal, 'album_gain', 'track_gain'),
    );
  }

  /// As in playback, a song without the gain of one mode uses the other's.
  Future<LibraryGain> _gain(
    Database db,
    bool includeLocal,
    String wanted,
    String other,
  ) async {
    final songs =
        '''
      SELECT s.track_name, s.artist_name,
        COALESCE(g.$wanted, g.$other) AS gain
      FROM (${_songs(includeLocal, 'file_path, track_name, artist_name', 'NULL')}) s
      JOIN $_table g ON g.file_path = s.file_path
      WHERE COALESCE(g.$wanted, g.$other) <= $_silence
    ''';
    final count =
        (await db.rawQuery(
              'SELECT COUNT(*) AS songs FROM ($songs)',
            )).single['songs']!
            as int;
    if (count == 0) return LibraryGain.none;
    final highest = (await db.rawQuery(
      '$songs ORDER BY gain DESC, s.track_name LIMIT 1',
    )).single;
    final middle = (await db.rawQuery(
      '$songs ORDER BY gain LIMIT 1 OFFSET ${count ~/ 2}',
    )).single;
    return LibraryGain(
      songs: count,
      highest: (highest['gain']! as num).toDouble(),
      typical: (middle['gain']! as num).toDouble(),
      title: highest['track_name'] as String? ?? '',
      artist: highest['artist_name'] as String? ?? '',
    );
  }
}
