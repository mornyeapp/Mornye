import 'dart:async';
import 'dart:convert';

import 'package:audio_service/audio_service.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;
import 'package:mornye/constants/app_info.dart';
import 'package:mornye/services/secure_storage_options.dart';
import 'package:mornye/utils/logger.dart';
import 'package:shared_preferences/shared_preferences.dart';

final _log = AppLogger('PlaybackWebhook');

/// A redirect must never forward the bearer token to a different endpoint.
class _NoRedirectClient extends http.BaseClient {
  _NoRedirectClient() : _inner = http.Client();

  final http.Client _inner;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) {
    request.followRedirects = false;
    request.maxRedirects = 0;
    return _inner.send(request);
  }

  @override
  void close() => _inner.close();
}

/// Accepts only an HTTPS origin with an optional path and query. Credentials
/// belong in the separately stored bearer token, never in the URL.
String? normalizePlaybackWebhookUrl(Object? value) {
  if (value is! String || value.trim().isEmpty || value.length > 2048) {
    return null;
  }
  final uri = Uri.tryParse(value.trim());
  if (uri == null ||
      uri.scheme != 'https' ||
      !uri.hasAuthority ||
      uri.host.isEmpty ||
      uri.userInfo.isNotEmpty ||
      uri.hasFragment) {
    return null;
  }
  return uri.toString();
}

/// The deliberately small, public playback contract. Local media identifiers,
/// artwork, source paths and extras never leave the device through this hook.
Map<String, dynamic>? playbackWebhookPayload(
  MediaItem? item,
  PlaybackState state,
  DateTime now,
) {
  if (item == null) return null;
  final durationMs = item.duration?.inMilliseconds;
  final elapsed = now.difference(state.updateTime).inMilliseconds;
  final position =
      state.playing && state.processingState == AudioProcessingState.ready
      ? state.updatePosition.inMilliseconds +
            elapsed.clamp(0, 1 << 50) * state.speed
      : state.updatePosition.inMilliseconds.toDouble();
  final positionMs = position.clamp(0, durationMs ?? (1 << 50)).round();
  return {
    'type': 'player.state',
    'track': {
      'title': item.title,
      'artist': item.artist ?? '',
      'album': item.album ?? '',
      'durationMs': ?durationMs,
    },
    'playing': state.playing,
    'positionMs': positionMs,
    'durationMs': ?durationMs,
    'updatedMs': now.millisecondsSinceEpoch,
  };
}

/// Whether a new state represents a transport change or a discontinuity in
/// the position, rather than one of the player's regular position ticks.
@visibleForTesting
bool playbackWebhookStateChanged(PlaybackState? previous, PlaybackState next) {
  if (previous == null ||
      previous.playing != next.playing ||
      previous.processingState != next.processingState ||
      previous.speed != next.speed ||
      previous.queueIndex != next.queueIndex) {
    return true;
  }
  if (!next.playing || next.processingState != AudioProcessingState.ready) {
    return previous.updatePosition != next.updatePosition;
  }
  final expected =
      previous.updatePosition +
      next.updateTime.difference(previous.updateTime) * previous.speed;
  return (next.updatePosition - expected).abs() > const Duration(seconds: 1);
}

/// Publishes the built-in player's state to a user-configured HTTPS endpoint.
/// Disabled by default; the optional bearer token stays in secure storage.
class PlaybackWebhookService {
  PlaybackWebhookService({
    http.Client? client,
    FlutterSecureStorage? storage,
    Future<SharedPreferences> Function()? preferences,
    DateTime Function()? now,
    this.interval = const Duration(seconds: 5),
    this.timeout = const Duration(seconds: 10),
  }) : _client = client ?? _NoRedirectClient(),
       _storage =
           storage ??
           const FlutterSecureStorage(
             aOptions: secureStorageAndroidOptions,
             mOptions: secureStorageMacOsOptions,
           ),
       _preferences = preferences ?? SharedPreferences.getInstance,
       _now = now ?? DateTime.now;

  static const enabledKey = 'playback_webhook_enabled';
  static const urlKey = 'playback_webhook_url';
  static const tokenKey = 'playback_webhook_token';

  final http.Client _client;
  final FlutterSecureStorage _storage;
  final Future<SharedPreferences> Function() _preferences;
  final DateTime Function() _now;
  final Duration interval;
  final Duration timeout;

  final enabled = ValueNotifier(false);
  final url = ValueNotifier('');
  final hasToken = ValueNotifier(false);
  final connected = ValueNotifier(false);

  StreamSubscription<PlaybackState>? _stateSubscription;
  StreamSubscription<MediaItem?>? _itemSubscription;
  PlaybackState? _state;
  MediaItem? _item;
  Timer? _timer;
  Timer? _debounce;
  Future<void>? _sending;
  bool _sendAgain = false;
  bool _disposed = false;
  int _generation = 0;
  String _token = '';
  String? _lastTrackKey;
  bool? _lastPlaying;
  int? _lastPositionMs;
  bool _periodic = false;
  bool _force = false;

  Future<void> restore() async {
    final prefs = await _preferences();
    if (_disposed) return;
    url.value = normalizePlaybackWebhookUrl(prefs.getString(urlKey)) ?? '';
    enabled.value = prefs.getBool(enabledKey) ?? false;
    try {
      _token = await _storage.read(key: tokenKey) ?? '';
    } on Object catch (error) {
      _log.w('Could not restore playback webhook token: $error');
    }
    if (_disposed) return;
    hasToken.value = _token.isNotEmpty;
    _sync();
  }

  void bind(BaseAudioHandler player) {
    bindStreams(player.playbackState, player.mediaItem);
    _state = player.playbackState.value;
    _item = player.mediaItem.value;
    _sync();
  }

  @visibleForTesting
  void bindStreams(Stream<PlaybackState>? states, Stream<MediaItem?>? items) {
    _generation++;
    _state = null;
    _item = null;
    _lastTrackKey = null;
    _lastPlaying = null;
    _lastPositionMs = null;
    unawaited(_stateSubscription?.cancel());
    unawaited(_itemSubscription?.cancel());
    _stateSubscription = states?.listen((state) {
      final previous = _state;
      _state = state;
      _syncTimer();
      if (playbackWebhookStateChanged(previous, state)) _schedule();
    });
    _itemSubscription = items?.listen((item) {
      _item = item;
      _schedule();
    });
    _sync();
  }

  Future<void> save({required String endpoint, String? token}) async {
    await configure(isEnabled: enabled.value, endpoint: endpoint, token: token);
  }

  Future<void> setEnabled(bool value) async {
    final endpoint = url.value;
    if (endpoint.isEmpty) return;
    await configure(isEnabled: value, endpoint: endpoint);
  }

  Future<void> configure({
    required bool isEnabled,
    required String endpoint,
    String? token,
  }) async {
    if (_disposed) return;
    final normalized = normalizePlaybackWebhookUrl(endpoint);
    if (normalized == null) {
      throw const FormatException('A valid HTTPS endpoint is required');
    }
    if (token != null) {
      if (token.isEmpty) {
        await _storage.delete(key: tokenKey);
      } else {
        await _storage.write(key: tokenKey, value: token);
      }
      if (_disposed) return;
      _token = token;
      hasToken.value = token.isNotEmpty;
    }
    final prefs = await _preferences();
    await prefs.setString(urlKey, normalized);
    await prefs.setBool(enabledKey, isEnabled);
    if (_disposed) return;
    url.value = normalized;
    enabled.value = isEnabled;
    _sync();
  }

  void _sync() {
    _generation++;
    _debounce?.cancel();
    connected.value = false;
    _lastTrackKey = null;
    _lastPlaying = null;
    _lastPositionMs = null;
    _periodic = false;
    _force = true;
    _syncTimer();
    if (_disposed || !enabled.value || url.value.isEmpty) {
      _sendAgain = false;
      return;
    }
    _schedule();
  }

  void _syncTimer() {
    _timer?.cancel();
    _timer = null;
    if (_disposed ||
        !enabled.value ||
        url.value.isEmpty ||
        _state?.playing != true) {
      return;
    }
    _timer = Timer.periodic(interval, (_) {
      _periodic = true;
      _schedule();
    });
  }

  void _schedule() {
    if (_disposed || !enabled.value || url.value.isEmpty) return;
    _debounce?.cancel();
    _debounce = Timer(Duration.zero, _send);
  }

  void _send() {
    if (_disposed || !enabled.value || url.value.isEmpty) return;
    if (_sending != null) {
      _sendAgain = true;
      return;
    }
    final payload = playbackWebhookPayload(
      _item,
      _state ?? PlaybackState(),
      _now(),
    );
    if (payload == null) return;
    final track = payload['track']! as Map<String, dynamic>;
    final trackKey = jsonEncode(track);
    final playing = payload['playing']! as bool;
    final positionMs = payload['positionMs']! as int;
    final periodic = _periodic;
    final force = _force;
    _periodic = false;
    _force = false;
    if (!force &&
        !periodic &&
        trackKey == _lastTrackKey &&
        playing == _lastPlaying &&
        positionMs == _lastPositionMs) {
      return;
    }
    _lastTrackKey = trackKey;
    _lastPlaying = playing;
    _lastPositionMs = positionMs;
    final generation = _generation;
    final endpoint = url.value;
    final token = _token;
    _sending = _post(payload, endpoint, token, generation).whenComplete(() {
      _sending = null;
      if (_sendAgain || generation != _generation) {
        _sendAgain = false;
        _send();
      }
    });
  }

  Future<void> _post(
    Map<String, dynamic> payload,
    String endpoint,
    String token,
    int generation,
  ) async {
    try {
      final response = await _client
          .post(
            Uri.parse(endpoint),
            headers: {
              'content-type': 'application/json',
              'user-agent': '${AppInfo.appName}/${AppInfo.version}',
              if (token.isNotEmpty) 'authorization': 'Bearer $token',
            },
            body: jsonEncode(payload),
          )
          .timeout(timeout);
      if (_disposed || generation != _generation) return;
      connected.value = response.statusCode >= 200 && response.statusCode < 300;
      if (!connected.value) {
        _log.w('Playback webhook answered HTTP ${response.statusCode}');
      }
    } on Object catch (error) {
      if (_disposed || generation != _generation) return;
      connected.value = false;
      _log.w('Playback webhook failed: $error');
    }
  }

  @visibleForTesting
  http.Client get clientForTest => _client;

  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    _generation++;
    _timer?.cancel();
    _debounce?.cancel();
    await _stateSubscription?.cancel();
    await _itemSubscription?.cancel();
    enabled.dispose();
    url.dispose();
    hasToken.dispose();
    connected.dispose();
    _client.close();
  }
}
