import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:mornye/services/playback_deck.dart';
import 'package:mornye/utils/logger.dart';

/// Transport shared by the Android and Windows players that use a method
/// channel per engine and an event channel per player. The engine owns its
/// output settings, source restrictions and interpretation of native events.
abstract class ChannelPlaybackDeck implements PlaybackDeck {
  ChannelPlaybackDeck({
    required this.playerId,
    required MethodChannel channel,
    required AppLogger log,
  }) : _channel = channel,
       _log = log;

  final String playerId;
  final MethodChannel _channel;
  final AppLogger _log;
  final _states = StreamController<PlaybackDeckState>.broadcast();
  final _durations = StreamController<Duration>.broadcast();
  final _positions = StreamController<Duration>.broadcast();
  final _completions = StreamController<void>.broadcast();
  Future<void>? _created;
  StreamSubscription<dynamic>? _events;
  PlaybackDeckState _state = PlaybackDeckState.stopped;
  AsyncError? _failure;
  Duration? _duration;
  bool _loaded = false;
  Completer<void>? _preparation;
  int _token = 0;
  int _seekRevision = 0;
  Duration? _positionInterval;
  bool Function()? _positionWanted;
  Timer? _positionTimer;
  bool _polling = false;

  @override
  PlaybackDeckState get state => _state;
  @override
  bool get isDirect => false;
  @override
  bool get needsSourceReload => false;
  @override
  Stream<PlaybackDeckState> get onPlayerStateChanged => _states.stream;
  @override
  Stream<Duration> get onDurationChanged => _durations.stream;
  @override
  Stream<Duration> get onPositionChanged => _positions.stream;
  @override
  Stream<void> get onPlayerComplete => _completions.stream;

  @protected
  bool get disposed => _state == PlaybackDeckState.disposed;
  @protected
  bool get sourceReady => !disposed && _loaded && _preparation == null;
  @protected
  int get sourceToken => _token;
  @protected
  Future<void>? get creation => _created;

  @protected
  void onCreateFailure(Object error);
  @protected
  Future<void> onCreated() async {}

  @override
  Future<void> configureOutput() =>
      disposed ? Future.value() : _created ??= _create();

  Future<void> _create() async {
    try {
      await _channel.invokeMethod<Object?>('create', {'playerId': playerId});
    } catch (error) {
      _created = null;
      onCreateFailure(error);
      rethrow;
    }
    if (disposed) return;
    // The native side registers this stream before create replies.
    _events = EventChannel('${_channel.name}/events/$playerId')
        .receiveBroadcastStream()
        .listen(
          _onEvent,
          onError: (Object error) => _log.w('Player events: $error'),
        );
    await onCreated();
  }

  /// Create lazily, even when a command arrives before configureOutput.
  /// Pass the source token for commands that only apply to one song.
  @protected
  Future<T?> invoke<T>(
    String method, [
    Map<String, Object?> arguments = const {},
    int? token,
  ]) async {
    if (disposed) return null;
    await (_created ??= _create());
    if (disposed || (token != null && token != _token)) return null;
    return _channel.invokeMethod<T>(method, {
      'playerId': playerId,
      ...arguments,
    });
  }

  void _onEvent(dynamic event) {
    if (disposed || event is! Map<Object?, Object?>) return;
    final type = event['event'];
    if (type == 'duration') {
      _recordDuration(event['durationMs']);
      return;
    }
    // setSource reports the result of preparation itself.
    if (_preparation != null && (type == 'state' || type == 'error')) return;
    handlePlayerEvent(event);
  }

  @protected
  void handlePlayerEvent(Map<Object?, Object?> event);

  void _recordDuration(Object? milliseconds) {
    if (milliseconds is num && milliseconds > 0) {
      _duration = Duration(milliseconds: milliseconds.toInt());
      _durations.add(_duration!);
    }
  }

  @protected
  void updateState(PlaybackDeckState value) {
    if (_state == value || disposed) return;
    _state = value;
    _syncPositionTimer();
    _states.add(value);
  }

  @protected
  void completePlayback() {
    updateState(PlaybackDeckState.completed);
    _completions.add(null);
  }

  @protected
  void failPlayback(Exception failure) {
    final stack = StackTrace.current;
    _failure = AsyncError(failure, stack);
    _loaded = false;
    // The engine is paused. A single error tells the runtime why.
    _state = PlaybackDeckState.paused;
    _syncPositionTimer();
    _states.addError(failure, stack);
  }

  @override
  void startPositionUpdates(Duration interval, {bool Function()? wanted}) {
    _positionInterval = interval;
    _positionWanted = wanted;
    _positionTimer?.cancel();
    _positionTimer = null;
    _syncPositionTimer();
  }

  // AutoMix still needs positions with the display asleep.
  void _syncPositionTimer() {
    final interval = _positionInterval;
    if (interval == null || _state != PlaybackDeckState.playing) {
      _positionTimer?.cancel();
      _positionTimer = null;
      return;
    }
    _positionTimer ??= Timer.periodic(interval, (_) async {
      if (_polling || disposed || !(_positionWanted?.call() ?? true)) return;
      _polling = true;
      try {
        await _publishPosition();
      } on PlatformException catch (error) {
        _log.w('Position unavailable: ${error.code}');
      } finally {
        _polling = false;
      }
    });
  }

  Future<void> _publishPosition() async {
    final token = _token;
    final revision = _seekRevision;
    final position = await getCurrentPosition();
    if (token == _token && revision == _seekRevision && position != null) {
      _positions.add(position);
    }
  }

  /// A gapless transition also invalidates replies for the previous song.
  @protected
  void advanceSource() {
    _token++;
    _duration = null;
  }

  @override
  Future<void> setNetworkSource(String url, {bool arriving = false}) =>
      loadSource(url, isLocal: false);

  @override
  Future<void> setFileSource(
    String path, {
    bool preferBitPerfect = false,
    bool directUsb = false,
    bool allowDop = false,
    bool requiresDsd = false,
    bool allowFixedVolume = false,
    bool dapExclusive = false,
    int usbMaxSampleRate = 0,
    bool usbDitherHighPass = false,
  }) => loadSource(path, isLocal: true, requiresDsd: requiresDsd);

  @protected
  Future<void> loadSource(
    String uri, {
    required bool isLocal,
    bool requiresDsd = false,
  });

  /// Claim this source before waiting for stop. A later request can win
  /// while the engine is still releasing the previous song.
  @protected
  Future<bool> prepareSource(
    String uri, {
    required bool isLocal,
    VoidCallback? beforeLoad,
    Map<String, Object>? options,
  }) async {
    if (disposed) return false;
    final token = _abandonSource();
    _failure = null;
    _loaded = false;
    _duration = null;
    final abandoned = _preparation = Completer<void>();

    Future<Map<Object?, Object?>?> open() async {
      await _stop(token);
      if (token != _token) return null;
      beforeLoad?.call();
      return invoke<Map<Object?, Object?>>('setSource', {
        ...?options,
        'uri': uri,
        'isLocal': isLocal,
      }, token);
    }

    Map<Object?, Object?>? reply;
    try {
      reply = await Future.any([open(), abandoned.future.then((_) => null)]);
    } on PlatformException catch (error, stack) {
      if (token != _token || error.code == 'superseded') return false;
      _failure = AsyncError(error, stack);
      rethrow;
    } finally {
      if (identical(_preparation, abandoned)) _preparation = null;
    }
    if (token != _token) return false;
    _loaded = true;
    _recordDuration(reply?['durationMs']);
    return true;
  }

  int _abandonSource() {
    _preparation?.complete();
    _preparation = null;
    return ++_token;
  }

  @override
  Future<void> cancelPreparation() async {
    if (_preparation == null) return;
    final token = _abandonSource();
    // The pending stop can no longer update the state. Some engines clear
    // a source without sending another event.
    updateState(PlaybackDeckState.stopped);
    if (_created == null) return;
    try {
      await invoke<void>('clearSource', const {}, token);
    } on PlatformException catch (error) {
      _log.w('Could not abandon the source: ${error.code}');
    }
  }

  void _throwFailure() {
    final failure = _failure;
    if (failure != null) {
      Error.throwWithStackTrace(failure.error, failure.stackTrace);
    }
  }

  @override
  Future<void> resume() async {
    _throwFailure();
    if (!sourceReady) return;
    final token = _token;
    await invoke<void>('play', const {}, token);
    if (token != _token) return;
    _throwFailure();
    if (_loaded) updateState(PlaybackDeckState.playing);
  }

  @override
  Future<void> pause() async {
    if (disposed || _created == null) return;
    _seekRevision++;
    final token = _token;
    await invoke<void>('pause', const {}, token);
    if (token != _token) return;
    if (_state == PlaybackDeckState.playing) {
      updateState(PlaybackDeckState.paused);
    }
    await _publishPosition();
  }

  @override
  Future<void> seek(Duration position) async {
    if (disposed) return;
    final token = _token;
    // An earlier seek can still reply after a newer scrub on the same song.
    final revision = ++_seekRevision;
    await invoke<void>('seek', {'positionMs': position.inMilliseconds}, token);
    if (token == _token && revision == _seekRevision) _positions.add(position);
  }

  @override
  Future<void> stop() => _stop(_abandonSource());

  Future<void> _stop(int token) async {
    if (disposed || _created == null) return;
    await stopPlayer();
    if (token == _token) updateState(PlaybackDeckState.stopped);
  }

  @protected
  Future<void> stopPlayer() => invoke<void>('stop');

  @override
  Future<bool> setNextDeck(PlaybackDeck? next) async => false;

  @override
  Future<Duration?> getCurrentPosition() async {
    if (disposed) return null;
    if (_created == null) return Duration.zero;
    final token = _token;
    final milliseconds = await invoke<num>('getPosition', const {}, token);
    if (token != _token || milliseconds == null) return null;
    return Duration(milliseconds: milliseconds.toInt());
  }

  @override
  Future<Duration?> getDuration() async {
    if (disposed || _created == null) return _duration;
    final token = _token;
    final milliseconds = await invoke<num>('getDuration', const {}, token);
    if (token != _token) return null;
    return milliseconds == null || milliseconds <= 0
        ? _duration
        : Duration(milliseconds: milliseconds.toInt());
  }

  @override
  @mustCallSuper
  Future<void> dispose() async {
    if (disposed) return;
    _abandonSource();
    _state = PlaybackDeckState.disposed;
    _syncPositionTimer();
    await _events?.cancel();
    final created = _created;
    if (created != null) {
      try {
        await created;
        await _channel.invokeMethod<void>('dispose', {'playerId': playerId});
      } on MissingPluginException {
        // Nothing was created.
      } on PlatformException catch (error) {
        _log.w('Could not release the player: ${error.code}');
      }
    }
    await _states.close();
    await _durations.close();
    await _positions.close();
    await _completions.close();
  }
}
