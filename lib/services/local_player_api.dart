import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:audio_service/audio_service.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:mornye/services/cover_cache_manager.dart';
import 'package:mornye/services/link/link_cover_shrink.dart';
import 'package:mornye/services/platform_bridge.dart';
import 'package:mornye/services/secure_storage_options.dart';
import 'package:shared_preferences/shared_preferences.dart';

final localPlayerApi = LocalPlayerApi();

enum LocalPlayerStatus { off, starting, running, unavailable }

/// A single listener across rebuilds. The preference contains only the opt-in.
/// Rust receives a digest, and events from a retired listener are ignored.
class LocalPlayerApi extends ValueNotifier<LocalPlayerStatus> {
  LocalPlayerApi() : super(LocalPlayerStatus.off);

  static const _enabledKey = 'local_player_api_enabled';
  static const _tokenKey = 'local_player_api_token';
  static const _store = FlutterSecureStorage(
    mOptions: secureStorageMacOsOptions,
  );
  static const address = 'http://127.0.0.1:47821/v1';
  Future<Object?> Function(String)? _handle;
  StreamSubscription<Map<String, dynamic>>? _requests;
  String? _session;
  Future<void> _work = Future.value();

  void attach(Future<Object?> Function(String)? handler) {
    _handle = handler;
    if (handler == null) _session = null;
    unawaited(_configure());
  }

  Future<void> enable(bool enabled) => _configure(enabled: enabled);
  Future<void> rotate() => _configure(enabled: true, rotate: true);

  Future<bool> copyToken() async {
    try {
      final token = await _store.read(key: _tokenKey);
      if (token == null || value != LocalPlayerStatus.running) return false;
      await Clipboard.setData(ClipboardData(text: token));
      return true;
    } on Object {
      return false;
    }
  }

  static String _secret() {
    final random = Random.secure();
    return base64UrlEncode(List.generate(32, (_) => random.nextInt(256)));
  }

  Future<void> _configure({bool? enabled, bool rotate = false}) {
    // Serialize a mode change, window teardown and token rotation.
    return _work = _work.then((_) async {
      try {
        _session = null;
        if (_requests != null) {
          await PlatformBridge.stopLocalPlayer();
          await _requests?.cancel();
          _requests = null;
        }
        final prefs = await SharedPreferences.getInstance();
        if (enabled != null) await prefs.setBool(_enabledKey, enabled);
        if (_handle == null || prefs.getBool(_enabledKey) != true) {
          value = LocalPlayerStatus.off;
          return;
        }
        value = LocalPlayerStatus.starting;
        var token = rotate ? null : await _store.read(key: _tokenKey);
        if (token == null || token.length != 44) {
          token = _secret();
          await _store.write(key: _tokenKey, value: token);
        }
        final session = _secret();
        _requests = PlatformBridge.localPlayerRequests().listen(_request);
        await PlatformBridge.startLocalPlayer(
          sha256.convert(utf8.encode(token)).toString(),
          session,
        );
        _session = session;
        value = LocalPlayerStatus.running;
      } on Object {
        value = LocalPlayerStatus.unavailable;
      }
    });
  }

  Future<void> _request(Map<String, dynamic> request) async {
    final session = _session;
    final id = request['id'];
    final op = request['op'];
    if (session == null ||
        request['session'] != session ||
        id is! int ||
        op is! String) {
      return;
    }
    Object? result;
    try {
      result = await _handle?.call(op);
    } on Object {
      // The server returns 503 without exposing player errors or file paths.
    }
    if (_session != session) return;
    try {
      await PlatformBridge.replyLocalPlayer(id, result);
    } on Object {
      // The desktop backend may already be shutting down.
    }
  }
}

/// Only the current item's presentation data, never its id, URL or extras.
Map<String, Object?> localPlayerSnapshot(
  MediaItem? item,
  PlaybackState? state, {
  required double? volume,
  required bool lyrics,
}) => {
  'title': item?.title,
  'artist': item?.artist,
  'album': item?.album,
  'playing': state?.playing ?? false,
  'durationMs': item?.duration?.inMilliseconds,
  'positionMs': state?.position.inMilliseconds ?? 0,
  'volume': volume,
  'lyrics': lyrics,
  'shuffle': state?.shuffleMode == AudioServiceShuffleMode.all,
  'repeat': state?.repeatMode.name ?? 'none',
  'artwork': _supportedArtwork(item?.artUri)
      ? sha256.convert(utf8.encode(item!.artUri.toString())).toString()
      : null,
};

bool _supportedArtwork(Uri? uri) =>
    uri != null &&
    (uri.isScheme('file') && uri.host.isEmpty ||
        uri.isScheme('https') ||
        uri.isScheme('http'));

/// Read only the player-selected local image. No client-supplied paths or
/// remote requests. Share a single thumbnail decode across visible buttons.
class LocalPlayerArtwork {
  Uri? _uri;
  Future<String?>? _pending;

  Future<String?> read(Uri? uri) async {
    if (uri == null || !_supportedArtwork(uri)) {
      return null;
    }
    if (uri != _uri) {
      _uri = uri;
      _pending = null;
    }
    final pending = _pending ??= _load(uri);
    final result = await pending;
    if (result == null && _pending == pending) _pending = null;
    return result;
  }

  Future<String?> _load(Uri uri) async {
    try {
      final file = uri.isScheme('file')
          ? File.fromUri(uri)
          : (await CoverCacheManager.instance.getFileFromCache(
              uri.toString(),
            ))?.file;
      if (file == null) return null;
      if (await file.length() > 16 * 1024 * 1024) return null;
      final bytes = await shrinkLinkCover(
        await file.readAsBytes(),
        maxSize: 144,
      );
      if (bytes != null) return 'data:image/png;base64,${base64Encode(bytes)}';
    } on Object {
      // Artwork can disappear between playback and a request.
    }
    return null;
  }
}
