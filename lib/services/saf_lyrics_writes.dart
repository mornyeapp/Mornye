import 'dart:async';

import 'package:mornye/utils/logger.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _LyricsEdit {
  _LyricsEdit(this.source, this.lyrics);

  final String source;
  final String lyrics;
  bool staged = false;
}

/// A SAF tag edit truncates the document before copying the tagged audio
/// back. Keep it out of the interval in which a decoder can read that file.
class SafLyricsWrites {
  SafLyricsWrites(this._write);

  static const _prefix = 'pending_saf_lyrics:';
  final Future<void> Function(String, String) _write;
  final _readers = <Object, String>{};
  final _writing = <String, Completer<void>>{};
  final _pending = <String, _LyricsEdit>{};
  Future<SharedPreferences>? _loading;

  // Android can grant the same document directly or through a folder tree.
  String _key(String source) {
    final uri = Uri.tryParse(source);
    final parts = uri?.pathSegments;
    if (uri != null &&
        parts != null &&
        parts.length == 4 &&
        parts.first == 'tree' &&
        parts[2] == 'document') {
      return uri.replace(pathSegments: parts.skip(2)).toString();
    }
    return source;
  }

  String? pendingLyrics(String source) =>
      source.startsWith('content://') ? _pending[_key(source)]?.lyrics : null;

  /// Whether a decoder reads [source], or lyrics for it still wait.
  bool isRead(String source) {
    if (!source.startsWith('content://')) return false;
    final key = _key(source);
    return _readers.containsValue(key) || _pending.containsKey(key);
  }

  Future<void> hold(Object owner, String source) async {
    final key = _key(source);
    var writing = _writing[key];
    while (writing != null) {
      await writing.future;
      writing = _writing[key];
    }
    if (_readers[owner] != key) {
      release(owner);
      _readers[owner] = key;
    }
  }

  bool release(Object owner) {
    final key = _readers.remove(owner);
    if (key == null) return false;
    if (_pending.containsKey(key)) _flushLater(key);
    return true;
  }

  void retain(Object from, Object to) {
    final key = _readers[from];
    if (_readers[to] != key) {
      release(to);
      if (key != null) _readers[to] = key;
    }
  }

  /// A queued source now belongs to a deck. Its read stays held throughout
  /// the handoff, including when both queue entries use the same document.
  void transfer(Object from, Object to) {
    retain(from, to);
    release(from);
  }

  Future<void> restore() async {
    await (_loading ??= _load());
  }

  Future<SharedPreferences> _load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      for (final name in prefs.getKeys().where((k) => k.startsWith(_prefix))) {
        final key = name.substring(_prefix.length);
        final saved = prefs.getStringList(name);
        if (saved == null ||
            saved.length != 2 ||
            !saved.first.startsWith('content://') ||
            _key(saved.first) != key) {
          continue;
        }
        _pending[key] = _LyricsEdit(saved.first, saved.last)..staged = true;
        _flushLater(key);
      }
      return prefs;
    } catch (_) {
      _loading = null;
      rethrow;
    }
  }

  /// Staging makes a paused song's lyrics available even after an app restart.
  Future<void> save(String source, String lyrics) async {
    final prefs = await (_loading ??= _load());
    final key = _key(source);
    final edit = _LyricsEdit(source, lyrics);
    final previous = _pending[key];
    _pending[key] = edit;
    try {
      if (!await prefs.setStringList('$_prefix$key', [source, lyrics])) {
        throw StateError('Could not store pending lyrics');
      }
    } catch (_) {
      if (identical(_pending[key], edit)) {
        if (previous == null) {
          _pending.remove(key);
        } else {
          _pending[key] = previous;
          _flushLater(key);
        }
      }
      rethrow;
    }
    edit.staged = true;
    await _flush(key);
  }

  void _flushLater(String key) {
    unawaited(
      _flush(key).catchError((Object error) {
        AppLogger('PlayerLyrics').w('Could not embed pending lyrics: $error');
      }),
    );
  }

  Future<void> _flush(String key) async {
    final edit = _pending[key];
    if (edit == null ||
        !edit.staged ||
        _writing.containsKey(key) ||
        _readers.containsValue(key)) {
      return;
    }
    final done = _writing[key] = Completer<void>();
    try {
      await _write(edit.source, edit.lyrics);
      final prefs = await _loading!;
      if (identical(_pending[key], edit)) {
        if (!await prefs.remove('$_prefix$key')) {
          throw StateError(
            'Could not clear embedded lyrics from pending edits',
          );
        }
        if (identical(_pending[key], edit)) _pending.remove(key);
      }
    } finally {
      _writing.remove(key);
      done.complete();
      if (_pending.containsKey(key) && !identical(_pending[key], edit)) {
        _flushLater(key);
      }
    }
  }
}
