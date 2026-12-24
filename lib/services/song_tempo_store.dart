import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:mornye/models/settings.dart';
import 'package:mornye/services/playable_media.dart';
import 'package:mornye/services/preference_blob_store.dart';
import 'package:mornye/utils/logger.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _key = 'song_tempo_v1';
const _store = PreferenceBlobStore(_key, {_key: String});
final _log = AppLogger('SongTempoStore');

/// The speed, Keep pitch and pitch one song plays at in place of the
/// app's settings.
@immutable
class SongTempo {
  const SongTempo({this.speed = 1, this.keepPitch = true, this.pitch = 0});

  SongTempo.of(AppSettings settings)
    : speed = settings.playbackSpeed,
      keepPitch = settings.playbackKeepPitch,
      pitch = settings.playbackPitch;

  final double speed;
  final bool keepPitch;
  final double pitch;

  SongTempo copyWith({double? speed, bool? keepPitch, double? pitch}) =>
      SongTempo(
        speed: speed ?? this.speed,
        keepPitch: keepPitch ?? this.keepPitch,
        pitch: pitch ?? this.pitch,
      );

  Map<String, Object> toJson() => {'s': speed, 'k': keepPitch, 'p': pitch};

  /// Null for anything that is not a stored tempo.
  static SongTempo? fromJson(Object? json) {
    if (json is! Map) return null;
    final speed = json['s'], keepPitch = json['k'], pitch = json['p'];
    if (speed is! num || keepPitch is! bool || pitch is! num) return null;
    return SongTempo(
      speed: playbackSpeedFromJson(speed),
      keepPitch: keepPitch,
      pitch: playbackPitchFromJson(pitch),
    );
  }

  @override
  bool operator ==(Object other) =>
      other is SongTempo &&
      other.speed == speed &&
      other.keepPitch == keepPitch &&
      other.pitch == pitch;

  @override
  int get hashCode => Object.hash(speed, keepPitch, pitch);

  @override
  String toString() => 'SongTempo($speed, keepPitch: $keepPitch, $pitch)';
}

/// The songs that keep their own speed and pitch, newest last. Only
/// fingerprints of song sources are stored, never paths or addresses.
class SongTempoStore extends ChangeNotifier {
  SongTempoStore({
    Future<String?> Function()? read,
    Future<void> Function(String)? write,
  }) : _read = read ?? _readStore,
       _write = write ?? _writeStore;

  static final instance = SongTempoStore();

  /// The most songs kept; saving another forgets the oldest.
  static const limit = 500;

  final Future<String?> Function() _read;
  final Future<void> Function(String) _write;
  final Map<String, SongTempo> _entries = {};

  /// Keys saved or removed while the stored entries load, which win.
  final Set<String> _touched = {};
  Future<void>? _loading, _saving;
  bool _loaded = false;
  int _revision = 0, _savedRevision = 0;

  /// The key of [media]: its source, as listening statistics count it,
  /// or the network address it came from once a local copy plays.
  static String keyFor(PlayableMedia media) => sha256
      .convert(utf8.encode('song:${media.originSource ?? media.source}'))
      .toString();

  static Future<String?> _readStore() async =>
      (await _store.read(await SharedPreferences.getInstance())).values[_key]
          as String?;

  static Future<void> _writeStore(String encoded) async =>
      _store.write(await SharedPreferences.getInstance(), {_key: encoded});

  bool get loaded => _loaded;

  int get length => _entries.length;

  /// The tempo the song [key] keeps, or null when it follows the settings.
  SongTempo? tempoFor(String key) => _entries[key];

  Future<void> load() => _loading ??= _load();

  Future<void> _load() async {
    try {
      final stored = await _read();
      if (stored != null) {
        final decoded = jsonDecode(stored);
        if (decoded is Map<String, dynamic>) {
          final pending = Map.of(_entries);
          _entries.clear();
          for (final entry in decoded.entries) {
            if (_touched.contains(entry.key)) continue;
            final tempo = SongTempo.fromJson(entry.value);
            if (tempo != null) _entries[entry.key] = tempo;
          }
          // Saves made while reading are newer than the stored ones.
          _entries.addAll(pending);
          _trim();
        }
      }
    } catch (error) {
      _log.w('Could not read the songs that keep their own speed: $error');
    } finally {
      _loaded = true;
      _touched.clear();
      notifyListeners();
    }
  }

  /// Keeps [tempo] for the song [key], as its newest entry.
  Future<void> save(String key, SongTempo tempo) {
    if (!_loaded) _touched.add(key);
    _entries.remove(key);
    _entries[key] = tempo;
    _trim();
    _changed();
    return flush();
  }

  /// Forgets the song [key]'s tempo, so it follows the settings again.
  Future<void> remove(String key) {
    if (!_loaded) _touched.add(key);
    if (_entries.remove(key) == null) return Future.value();
    _changed();
    return flush();
  }

  /// The name of [exportJson]'s entry in the app's backup.
  static const backupKey = _key;

  /// The songs that keep their own tempo for the app's backup, or null when
  /// there are none.
  Future<String?> exportJson() async {
    await load();
    return _entries.isEmpty ? null : _encode();
  }

  /// Adds the songs of a backup made by [exportJson]. They match here when
  /// their files are in the same place.
  Future<void> restoreFromBackup(String saved) async {
    final Object? decoded;
    try {
      decoded = jsonDecode(saved);
    } on FormatException {
      return;
    }
    if (decoded is! Map<String, dynamic>) return;
    await load();
    for (final entry in decoded.entries) {
      final tempo = SongTempo.fromJson(entry.value);
      if (tempo == null) continue;
      _entries.remove(entry.key);
      _entries[entry.key] = tempo;
    }
    _trim();
    _changed();
    await flush();
  }

  String _encode() => jsonEncode({
    for (final entry in _entries.entries) entry.key: entry.value.toJson(),
  });

  void _changed() {
    _revision++;
    notifyListeners();
  }

  void _trim() {
    while (_entries.length > limit) {
      _entries.remove(_entries.keys.first);
    }
  }

  Future<void> flush() =>
      _saving ??= _flush().whenComplete(() => _saving = null);

  Future<void> _flush() async {
    await load();
    try {
      while (_savedRevision != _revision) {
        final revision = _revision;
        await _write(_encode());
        _savedRevision = revision;
      }
    } catch (error) {
      _log.w('Could not save the songs that keep their own speed: $error');
    }
  }
}
