import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:mornye/services/preference_blob_store.dart';
import 'package:mornye/utils/logger.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// A value of type [T] some songs keep for themselves, newest last. Only
/// fingerprints of song sources are stored, never paths or addresses.
abstract class SongValueStore<T extends Object> extends ChangeNotifier {
  /// [name] is the stored blob's name and its entry in the app's backup.
  SongValueStore(
    this.name, {
    Future<String?> Function()? read,
    Future<void> Function(String)? write,
  }) : _read = read,
       _write = write;

  /// The most songs kept; saving another forgets the oldest.
  static const limit = 500;

  final String name;
  final Future<String?> Function()? _read;
  final Future<void> Function(String)? _write;
  late final _log = AppLogger('SongValueStore:$name');
  late final _store = PreferenceBlobStore(name, {name: String});
  final Map<String, T> _entries = {};

  /// Keys saved or removed while the stored entries load, which win.
  final Set<String> _touched = {};
  Future<void>? _loading, _saving;
  bool _loaded = false;
  int _revision = 0, _savedRevision = 0;

  @protected
  Object encodeValue(T value);

  /// Null for anything that is not a stored value.
  @protected
  T? decodeValue(Object? json);

  Future<String?> _readStored() async => switch (_read) {
    final read? => await read(),
    null =>
      (await _store.read(await SharedPreferences.getInstance())).values[name]
          as String?,
  };

  Future<void> _writeStored(String encoded) async => switch (_write) {
    final write? => await write(encoded),
    null => await _store.write(await SharedPreferences.getInstance(), {
      name: encoded,
    }),
  };

  bool get loaded => _loaded;

  int get length => _entries.length;

  /// The value the song [key] keeps, or null when it keeps none.
  T? valueFor(String key) => _entries[key];

  Future<void> load() => _loading ??= _load();

  Future<void> _load() async {
    try {
      final stored = await _readStored();
      if (stored != null) {
        final decoded = jsonDecode(stored);
        if (decoded is Map<String, dynamic>) {
          final pending = Map.of(_entries);
          _entries.clear();
          for (final entry in decoded.entries) {
            if (_touched.contains(entry.key)) continue;
            final value = decodeValue(entry.value);
            if (value != null) _entries[entry.key] = value;
          }
          // Saves made while reading are newer than the stored ones.
          _entries.addAll(pending);
          _trim();
        }
      }
    } catch (error) {
      _log.w('Could not read the values songs keep: $error');
    } finally {
      _loaded = true;
      _touched.clear();
      notifyListeners();
    }
  }

  /// Keeps [value] for the song [key], as its newest entry.
  Future<void> save(String key, T value) {
    if (!_loaded) _touched.add(key);
    _entries.remove(key);
    _entries[key] = value;
    _trim();
    _changed();
    return flush();
  }

  /// Forgets the song [key]'s value, so it follows the settings again.
  Future<void> remove(String key) {
    if (!_loaded) _touched.add(key);
    if (_entries.remove(key) == null) return Future.value();
    _changed();
    return flush();
  }

  /// The songs that keep a value for the app's backup, or null when there
  /// are none.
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
      final value = decodeValue(entry.value);
      if (value == null) continue;
      _entries.remove(entry.key);
      _entries[entry.key] = value;
    }
    _trim();
    _changed();
    await flush();
  }

  String _encode() => jsonEncode({
    for (final entry in _entries.entries) entry.key: encodeValue(entry.value),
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
        await _writeStored(_encode());
        _savedRevision = revision;
      }
    } catch (error) {
      _log.w('Could not save the values songs keep: $error');
    }
  }
}
