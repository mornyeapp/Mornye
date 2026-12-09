import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:mornye/services/dolby_audio_file.dart';
import 'package:mornye/services/playback_deck.dart';
import 'package:mornye/services/playback_equalizer.dart';
import 'package:mornye/services/switching_playback_deck.dart';
import 'package:mornye/utils/logger.dart';

export 'package:mornye/services/dolby_audio_file.dart'
    show DolbyCodec, dolbyCodecOf, isDolbyAudioFile, mayHoldDolbyAudio;

final _log = AppLogger('WindowsMediaDeck');

/// Windows: whether Dolby songs (E-AC-3, AC-4) play through Windows' own
/// media engine, which keeps Dolby Atmos, instead of libmpv, which decodes
/// them to plain channels. On by default; a change applies from the next
/// song.
final playbackWindowsDolbyEngine = ValueNotifier<bool>(true);

/// Windows: how loud the Dolby decoders play, 'match' (near -14 LUFS, like
/// most music) or 'homeTheater' (Dolby's -31 LUFS reference). Windows
/// applies it as songs load and reloads the Dolby song that is playing.
final playbackWindowsDolbyLoudness = ValueNotifier<String>('match')
  ..addListener(_sendWindowsDolbyLoudness);

void _sendWindowsDolbyLoudness() {
  if (defaultTargetPlatform != TargetPlatform.windows) return;
  unawaited(
    WindowsMediaPlaybackDeck._channel
        .invokeMethod<void>('setLoudness', {
          'loudness': playbackWindowsDolbyLoudness.value,
        })
        .catchError((Object error) => _log.w('Dolby loudness: $error')),
  );
}

/// What this PC offers [WindowsMediaPlaybackDeck] for Dolby songs.
@immutable
class WindowsDolbySupport {
  const WindowsDolbySupport({
    required this.dolbyDigitalPlus,
    required this.ac4,
    required this.spatialSound,
    this.dolbyDigitalPlusLoudness = false,
    this.ac4Loudness = false,
  });

  /// A Dolby Digital Plus (E-AC-3) decoder, which Windows includes.
  final bool dolbyDigitalPlus;

  /// An AC-4 decoder, which only PC makers install.
  final bool ac4;

  /// A spatial sound format is on for the default output, so Atmos is
  /// rendered rather than only the channel mix.
  final bool spatialSound;

  /// Mornye sets how loud the E-AC-3 decoder plays (Dolby loudness).
  final bool dolbyDigitalPlusLoudness;

  /// Mornye sets how loud the AC-4 decoder plays (Dolby loudness).
  final bool ac4Loudness;

  /// Dolby loudness applies to at least one format.
  bool get loudness => dolbyDigitalPlusLoudness || ac4Loudness;

  /// Whether songs in [codec] play at the Dolby loudness level: this PC has
  /// the decoder and Mornye sets its level. Otherwise the decoder plays at
  /// its own level.
  bool levelled(DolbyCodec codec) => switch (codec) {
    DolbyCodec.eac3 => dolbyDigitalPlus && dolbyDigitalPlusLoudness,
    DolbyCodec.ac4 => ac4 && ac4Loudness,
  };
}

/// Asks Windows which Dolby decoders it has and whether spatial sound is on.
/// Null where the Windows engine is missing (Linux, macOS, Windows without
/// Media Foundation).
Future<WindowsDolbySupport?> windowsDolbySupport() async {
  try {
    final reply = await WindowsMediaPlaybackDeck._channel
        .invokeMapMethod<String, Object?>('getCapabilities');
    if (reply == null || reply['available'] != true) return null;
    return WindowsDolbySupport(
      dolbyDigitalPlus: reply['dolbyDigitalPlus'] == true,
      ac4: reply['ac4'] == true,
      spatialSound: reply['spatialSound'] == true,
      dolbyDigitalPlusLoudness: reply['dolbyDigitalPlusLoudness'] == true,
      ac4Loudness: reply['ac4Loudness'] == true,
    );
  } on MissingPluginException {
    return null;
  } on PlatformException catch (error) {
    _log.w('Dolby support unavailable: ${error.code}');
    return null;
  }
}

/// Asks Windows how loud it plays the Dolby song at [path] ([codec] tells
/// its decoder): it decodes the song at the decoders' level and measures it
/// (BS.1770 integrated loudness, in LUFS). Takes a few seconds; one song at
/// a time. Null when Windows could not measure it.
Future<double?> measureWindowsDolbyLoudness(
  String path,
  DolbyCodec codec,
) async {
  try {
    return await WindowsMediaPlaybackDeck._channel.invokeMethod<double>(
      'measureLoudness',
      {'path': path, 'codec': codec.name},
    );
  } on MissingPluginException {
    return null;
  } on PlatformException catch (error) {
    _log.w('Measuring the Dolby loudness failed: ${error.code}');
    return null;
  }
}

bool _watchingOutput = false;
bool? _hardwareVolume;

/// Windows: keeps [playbackOutputDevice] and [playbackSoftwareOutputGain]
/// current, as the runner reports each change of the default output and of
/// its volume, and lets [playbackOutputDeviceQuery] ask for the device.
/// Once per process.
void watchWindowsOutputDevice() {
  if (_watchingOutput || defaultTargetPlatform != TargetPlatform.windows) {
    return;
  }
  _watchingOutput = true;
  playbackSoftwareOutputGain.value = null;
  playbackOutputDeviceQuery = currentWindowsOutputDevice;
  var receivedDeviceChange = false;
  void followDevice(Map<Object?, Object?> state) {
    final id = state['deviceId'];
    if (id is! String) return;
    _followOutputVolume(state);
    playbackOutputDeviceName.value = state['deviceName'] as String? ?? '';
    playbackOutputDevice.value = id;
  }

  WindowsMediaPlaybackDeck._channel.setMethodCallHandler((call) async {
    final arguments = call.arguments;
    if (arguments is! Map) return null;
    switch (call.method) {
      case 'outputChanged':
        receivedDeviceChange = true;
        followDevice(arguments);
      case 'outputVolume':
        if (arguments['deviceId'] == playbackOutputDevice.value) {
          _followOutputVolume(arguments);
        }
      case 'outputSettled':
        _log.i(
          'Output settled: ${arguments['reloaded']} Dolby songs reloaded, '
          '${arguments['levelled']} Dolby decoders levelled so far',
        );
    }
    return null;
  });
  unawaited(
    _readOutput().then((reply) {
      if (reply != null && !receivedDeviceChange) followDevice(reply);
    }),
  );
}

/// The gain of the default output's volume, 0 when muted or at 0 %. Where
/// the device reports a software volume, Windows would apply its level in
/// decibels in the mixer, so the gain is that level. Where it reports a
/// hardware volume, the device may apply it to an exclusive stream as well
/// or not at all: laptop speakers can report one and still play at full
/// volume whatever the slider says, while a headphone jack can lower the
/// stream itself, and the full level on top left the bottom of the slider
/// silent. There the gain is half the level in decibels, so either way the
/// song plays within half the level of what Windows would play.
void _followOutputVolume(Map<Object?, Object?> state) {
  final decibels = state['volumeDb'];
  if (decibels is! num) {
    playbackSoftwareOutputGain.value = null;
    return;
  }
  final hardware = state['hardwareVolume'] == true;
  if (hardware != _hardwareVolume) {
    _hardwareVolume = hardware;
    final kind = hardware ? 'hardware' : 'software';
    final share = hardware ? 'half of the' : 'the';
    _log.i(
      'The output reports a $kind volume; exclusive mode applies $share '
      'Windows volume in Mornye',
    );
  }
  final slider = state['volumeScalar'];
  final silent = state['muted'] == true || (slider is num && slider <= 0);
  final level = hardware ? decibels / 2 : decibels;
  playbackSoftwareOutputGain.value = silent
      ? 0
      : math.pow(10, level / 20).toDouble().clamp(0.0, 1.0);
}

Future<Map<Object?, Object?>?> _readOutput() async {
  if (defaultTargetPlatform != TargetPlatform.windows) return null;
  try {
    return await WindowsMediaPlaybackDeck._channel
        .invokeMapMethod<Object?, Object?>('getOutputDevice');
  } on MissingPluginException {
    return null;
  } on PlatformException catch (error) {
    _log.w('Default output unavailable: ${error.code}');
    return null;
  }
}

/// Windows' id of the default output device now; null where it cannot
/// tell.
Future<String?> currentWindowsOutputDevice() async {
  final id = (await _readOutput())?['deviceId'];
  return id is String ? id : null;
}

/// A Dolby song this PC has no decoder for: AC-4 without the decoder that
/// only some PC makers install. libmpv cannot decode AC-4 either, as FFmpeg
/// has no AC-4 decoder.
class DolbyDecoderMissing implements Exception {
  const DolbyDecoderMissing();

  @override
  String toString() =>
      'This PC has no Dolby AC-4 decoder, so it cannot play this song. '
      'Only some PC makers install one with their Dolby software.';
}

/// libmpv still held the output in exclusive mode when the Windows engine
/// was to take it, so the song plays through libmpv this time.
class WindowsOutputBusy implements Exception {
  const WindowsOutputBusy();

  @override
  String toString() => 'libmpv still holds the output device.';
}

/// A failure the Windows media engine reported after its source loaded.
class WindowsMediaPlaybackException implements Exception {
  const WindowsMediaPlaybackException(this.message, {this.errorCode});

  final String message;
  final String? errorCode;

  @override
  String toString() =>
      'WindowsMediaPlaybackException: $message'
      '${errorCode == null ? '' : ' ($errorCode)'}';
}

PlaybackDeckState? _eventState(Object? state) => switch (state) {
  'playing' => PlaybackDeckState.playing,
  'paused' => PlaybackDeckState.paused,
  _ => null,
};

/// Windows: one Media Foundation media engine in the runner
/// (`windows/runner/dolby_media_player.cpp`, channel
/// `com.zarz.mornye/windows_media_player`). Windows decodes the song with
/// its own Dolby decoders and renders Dolby Atmos through the spatial sound
/// format chosen in the sound settings (Dolby Atmos for headphones, for
/// speakers, or for home theater).
///
/// The audio never passes through the app, so the equalizer, speed and
/// pitch do not apply; volume does. No gapless queue: the next song starts
/// through the ordinary handoff.
class WindowsMediaPlaybackDeck implements PlaybackDeck {
  WindowsMediaPlaybackDeck({required this.playerId, this.beforeOutput}) {
    playbackEqualizer.addListener(_equalizerChanged);
    playbackOutputVolume.addListener(_outputVolumeChanged);
    _equalizerChanged();
  }

  static const _channel = MethodChannel('com.zarz.mornye/windows_media_player');

  /// False once the native player turned out to be missing or unusable.
  static bool _missing = false;

  @visibleForTesting
  static bool? debugAvailableOverride;

  @visibleForTesting
  static void debugResetAvailability() => _missing = false;

  static bool get isAvailable => debugAvailableOverride ?? !_missing;

  /// Marks the native player unusable for the rest of this run.
  static void markUnavailable() => _missing = true;

  final String playerId;

  /// Runs before this deck takes the output while exclusive output is on:
  /// libmpv closes the device only once idle after it stops. False when it
  /// still held it at the deadline.
  final Future<bool> Function()? beforeOutput;

  /// libmpv still held the device when [configureOutput] stopped waiting, so
  /// the next source fails with [WindowsOutputBusy].
  bool _outputBusy = false;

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
  double _gain = 1;
  Duration? _positionInterval;
  bool Function()? _positionWanted;
  Timer? _positionTimer;
  bool _polling = false;
  bool _disposed = false;

  @override
  PlaybackDeckState get state => _state;
  @override
  bool get isDirect => false;
  @override
  PlaybackTempoSupport get tempoSupport => PlaybackTempoSupport.none;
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

  void _equalizerChanged() {
    if (_disposed) return;
    reportEqualizerError(
      playerId,
      playbackEqualizer.value.enabled
          ? 'The equalizer does not apply to Dolby Atmos playback.'
          : null,
    );
  }

  Future<void> _ensureCreated() => _created ??= _create();

  Future<void> _create() async {
    try {
      await _channel.invokeMethod<void>('create', {'playerId': playerId});
    } catch (error) {
      _created = null;
      if (error is MissingPluginException ||
          (error is PlatformException && error.code == 'unavailable')) {
        _missing = true;
      }
      rethrow;
    }
    if (_disposed) return;
    // The native side registers this stream before create replies.
    _events =
        EventChannel(
          'com.zarz.mornye/windows_media_player/events/$playerId',
        ).receiveBroadcastStream().listen(
          _onEvent,
          onError: (Object error) => _log.w('Player events: $error'),
        );
  }

  Future<T?> _invoke<T>(
    String method, [
    Map<String, Object?> arguments = const {},
  ]) async {
    if (_disposed) return null;
    await _ensureCreated();
    if (_disposed) return null;
    return _channel.invokeMethod<T>(method, {
      'playerId': playerId,
      ...arguments,
    });
  }

  void _setState(PlaybackDeckState value) {
    if (_state == value || _disposed) return;
    _state = value;
    _syncPositionTimer();
    _states.add(value);
  }

  void _onEvent(dynamic event) {
    if (_disposed || event is! Map) return;
    switch (event['event']) {
      case 'state':
        final state = _eventState(event['state']);
        if (state != null && _preparation == null && _loaded) _setState(state);
      case 'duration':
        final milliseconds = event['durationMs'];
        if (milliseconds is num && milliseconds > 0) {
          _duration = Duration(milliseconds: milliseconds.toInt());
          _durations.add(_duration!);
        }
      case 'completed':
        if (!_loaded) return;
        _setState(PlaybackDeckState.completed);
        _completions.add(null);
      case 'error':
        if (_preparation != null) return;
        final failure = WindowsMediaPlaybackException(
          event['message'] as String? ?? 'Windows could not play this audio.',
          errorCode: event['errorCode'] as String?,
        );
        final stack = StackTrace.current;
        _failure = AsyncError(failure, stack);
        _loaded = false;
        _state = PlaybackDeckState.paused;
        _syncPositionTimer();
        _states.addError(failure, stack);
    }
  }

  @override
  void startPositionUpdates(Duration interval, {bool Function()? wanted}) {
    _positionInterval = interval;
    _positionWanted = wanted;
    _positionTimer?.cancel();
    _positionTimer = null;
    _syncPositionTimer();
  }

  void _syncPositionTimer() {
    final interval = _positionInterval;
    if (_disposed || interval == null || _state != PlaybackDeckState.playing) {
      _positionTimer?.cancel();
      _positionTimer = null;
      return;
    }
    _positionTimer ??= Timer.periodic(interval, (_) async {
      if (_polling || _disposed || !(_positionWanted?.call() ?? true)) return;
      _polling = true;
      final token = _token;
      try {
        final position = await getCurrentPosition();
        if (!_disposed && token == _token && position != null) {
          _positions.add(position);
        }
      } on PlatformException catch (error) {
        _log.w('Position unavailable: ${error.code}');
      } finally {
        _polling = false;
      }
    });
  }

  @override
  Future<void> configureOutput() async {
    if (_disposed) return;
    _outputBusy = false;
    // Dolby songs play through the Windows mixer, never in exclusive mode.
    if (playbackExclusiveOutput.value) {
      playbackExclusiveStatus.value = ExclusiveOutputStatus.pending;
      final closed = await beforeOutput?.call() ?? true;
      if (_disposed) return;
      _outputBusy = !closed;
      if (_outputBusy) return;
    }
    await _ensureCreated();
  }

  double get _volume =>
      (_gain.clamp(0.0, 1.0) * playbackOutputVolume.value).clamp(0.0, 1.0);

  @override
  Future<void> setVolume(double volume) async {
    _gain = volume;
    await _invoke<void>('setVolume', {'volume': _volume});
  }

  void _outputVolumeChanged() {
    if (_disposed || _created == null) return;
    unawaited(
      _invoke<void>('setVolume', {
        'volume': _volume,
      }).catchError((Object error) => _log.w('Output volume: $error')),
    );
  }

  /// Speed and pitch do not apply ([tempoSupport] is none).
  @override
  Future<void> setPlaybackRate(double rate) async {}

  @override
  Future<void> setNetworkSource(String url, {bool arriving = false}) =>
      _load(url, isLocal: false);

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
  }) => _load(path, isLocal: true);

  Future<void> _load(String uri, {required bool isLocal}) async {
    if (_outputBusy) {
      _outputBusy = false;
      throw const WindowsOutputBusy();
    }
    await stop();
    if (_disposed) return;
    final token = ++_token;
    _failure = null;
    _loaded = false;
    _duration = null;
    final abandoned = _preparation = Completer<void>();
    Map<Object?, Object?>? reply;
    try {
      reply = await Future.any([
        _invoke<Map<Object?, Object?>>('setSource', {
          'uri': uri,
          'isLocal': isLocal,
        }),
        abandoned.future.then((_) => null),
      ]);
    } on PlatformException catch (error, stack) {
      if (_disposed || token != _token || error.code == 'superseded') return;
      _failure = AsyncError(error, stack);
      rethrow;
    } finally {
      if (identical(_preparation, abandoned)) _preparation = null;
    }
    if (_disposed || token != _token || abandoned.isCompleted) return;
    _loaded = true;
    final milliseconds = reply?['durationMs'];
    if (milliseconds is num && milliseconds > 0) {
      _duration = Duration(milliseconds: milliseconds.toInt());
      _durations.add(_duration!);
    }
    // The volume set before the source applies to it as well.
    await _invoke<void>('setVolume', {'volume': _volume});
  }

  @override
  Future<void> cancelPreparation() async {
    final preparation = _preparation;
    if (preparation == null) return;
    _token++;
    _preparation = null;
    preparation.complete();
    try {
      await _invoke<void>('clearSource');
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
    if (_disposed || !_loaded) return;
    final token = _token;
    await _invoke<void>('play');
    _throwFailure();
    if (token == _token && _loaded) _setState(PlaybackDeckState.playing);
  }

  @override
  Future<void> pause() async {
    if (_disposed || _created == null) return;
    final token = _token;
    await _invoke<void>('pause');
    if (_disposed || token != _token) return;
    if (_state == PlaybackDeckState.playing) {
      _setState(PlaybackDeckState.paused);
    }
    final position = await getCurrentPosition();
    if (!_disposed && token == _token && position != null) {
      _positions.add(position);
    }
  }

  @override
  Future<void> seek(Duration position) async {
    if (_disposed) return;
    await _invoke<void>('seek', {'positionMs': position.inMilliseconds});
    if (!_disposed) _positions.add(position);
  }

  @override
  Future<void> stop() async {
    _token++;
    final preparation = _preparation;
    _preparation = null;
    preparation?.complete();
    if (_disposed || _created == null) return;
    await _invoke<void>('stop');
    _setState(PlaybackDeckState.stopped);
  }

  /// The engine cannot hand its output to another deck.
  @override
  Future<bool> setNextDeck(PlaybackDeck? next) async => false;

  @override
  Future<Duration?> getCurrentPosition() async {
    if (_disposed) return null;
    if (_created == null) return Duration.zero;
    final milliseconds = await _invoke<num>('getPosition');
    return milliseconds == null
        ? null
        : Duration(milliseconds: milliseconds.toInt());
  }

  @override
  Future<Duration?> getDuration() async {
    if (_disposed || _created == null) return _duration;
    final milliseconds = await _invoke<num>('getDuration');
    return milliseconds == null || milliseconds <= 0
        ? _duration
        : Duration(milliseconds: milliseconds.toInt());
  }

  @override
  Future<void> dispose() async {
    if (_disposed) return;
    playbackEqualizer.removeListener(_equalizerChanged);
    playbackOutputVolume.removeListener(_outputVolumeChanged);
    reportEqualizerError(playerId, null);
    _disposed = true;
    _token++;
    final preparation = _preparation;
    _preparation = null;
    preparation?.complete();
    _positionTimer?.cancel();
    _positionTimer = null;
    _state = PlaybackDeckState.disposed;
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

enum _WindowsAudioRoute { mpv, windows, unsupported }

/// Windows' music deck: libmpv, with Dolby songs (E-AC-3 and AC-4, see
/// [isDolbyAudioFile]) moved to [WindowsMediaPlaybackDeck] so Windows keeps
/// their Dolby Atmos. Each source picks its engine as it loads. With
/// exclusive output on, libmpv holds the device for every other song and
/// lets go of it while a Dolby song plays through the Windows mixer, where
/// spatial sound renders Atmos. A song goes to Windows only when this PC has
/// the decoder for its format ([windowsDolbySupport]): E-AC-3 without one
/// plays through libmpv, without Atmos, and AC-4 without one cannot play at
/// all ([DolbyDecoderMissing]). A song Windows cannot open still falls back to
/// libmpv.
class WindowsDolbyEngineDeck extends SwitchingPlaybackDeck {
  WindowsDolbyEngineDeck({
    required PlaybackDeck mpv,
    required PlaybackDeck Function() createWindowsMedia,
    Future<DolbyCodec?> Function(String path)? dolbyCodec,
    Future<WindowsDolbySupport?> Function()? loadSupport,
  }) : _dolbyCodec = dolbyCodec ?? dolbyCodecOf,
       _loadSupport = loadSupport ?? windowsDolbySupport,
       super(primary: mpv, createAlternate: createWindowsMedia);

  final Future<DolbyCodec?> Function(String path) _dolbyCodec;
  final Future<WindowsDolbySupport?> Function() _loadSupport;

  /// This PC's Dolby decoders, asked once: they rarely change while the app
  /// runs. Null where Windows does not tell, and every Dolby song is then
  /// offered to Windows.
  Future<WindowsDolbySupport?>? _support;

  final _routes = <String, _WindowsAudioRoute>{};

  /// The source loading now, for [alternateUnavailable].
  String? _loading;

  /// The source loading now whose device libmpv still held: it plays
  /// through libmpv this time and is offered to Windows again later.
  String? _outputBusy;

  Future<_WindowsAudioRoute> _classify(
    String location, {
    required bool network,
  }) async {
    final known = _routes[location];
    if (known != null) return known;
    final codec = network
        ? dolbyCodecOfExtension(location)
        : await _dolbyCodec(location);
    var route = _WindowsAudioRoute.mpv;
    if (codec != null) {
      final support = await (_support ??= _askSupport());
      route = _WindowsAudioRoute.windows;
      if (support != null) {
        final supported = switch (codec) {
          DolbyCodec.eac3 => support.dolbyDigitalPlus,
          DolbyCodec.ac4 => support.ac4,
        };
        if (!supported) {
          final ac4 = codec == DolbyCodec.ac4;
          _log.w(
            'This PC has no Windows decoder for ${codec.name}: '
            '${ac4 ? 'the song cannot play' : 'playing it through libmpv'}',
          );
          route = ac4 ? _WindowsAudioRoute.unsupported : _WindowsAudioRoute.mpv;
        }
      }
    }
    if (_routes.length >= 512) {
      _routes.remove(_routes.keys.first);
    }
    return _routes[location] = route;
  }

  Future<WindowsDolbySupport?> _askSupport() async {
    try {
      return await _loadSupport();
    } catch (error) {
      _log.w('Dolby decoders unknown: $error');
      return null;
    }
  }

  /// libmpv cannot decode AC-4, so a song this PC has no decoder for fails
  /// at once with the reason rather than as an unknown error.
  Future<void> _checkDecodable(String location, {required bool network}) async {
    if (_engineWanted &&
        await _classify(location, network: network) ==
            _WindowsAudioRoute.unsupported) {
      throw const DolbyDecoderMissing();
    }
  }

  bool get _engineWanted =>
      playbackWindowsDolbyEngine.value && WindowsMediaPlaybackDeck.isAvailable;

  @override
  String get switchName => 'Windows Dolby engine';

  @override
  bool get reloadsOnChange => false;

  @override
  bool get routesEachSource => true;

  @override
  bool wantsAlternate(DeckSource? source) =>
      source != null &&
      _engineWanted &&
      source.location != _outputBusy &&
      _routes[source.location] == _WindowsAudioRoute.windows;

  @override
  bool alternateUnavailable(Object error) {
    if (error is WindowsOutputBusy) {
      _outputBusy = _loading;
      _log.w('libmpv still held the output; playing this song through it');
      return true;
    }
    if (error is MissingPluginException) {
      WindowsMediaPlaybackDeck.markUnavailable();
      return true;
    }
    if (error is! PlatformException) return false;
    if (error.code == 'unavailable') {
      WindowsMediaPlaybackDeck.markUnavailable();
      return true;
    }
    // Whatever kept Windows from opening it (no decoder, a read error, a
    // lost player), libmpv played this song before and plays it now.
    final loading = _loading;
    if (loading != null) _routes[loading] = _WindowsAudioRoute.mpv;
    _log.w(
      'Windows could not open this song (${error.code}); playing it '
      'through libmpv',
    );
    return true;
  }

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
  }) async {
    await _checkDecodable(path, network: false);
    _loading = path;
    _outputBusy = null;
    return super.setFileSource(
      path,
      preferBitPerfect: preferBitPerfect,
      directUsb: directUsb,
      allowDop: allowDop,
      requiresDsd: requiresDsd,
      allowFixedVolume: allowFixedVolume,
      dapExclusive: dapExclusive,
      usbMaxSampleRate: usbMaxSampleRate,
      usbDitherHighPass: usbDitherHighPass,
    );
  }

  @override
  Future<void> setNetworkSource(String url, {bool arriving = false}) async {
    await _checkDecodable(url, network: true);
    _loading = url;
    _outputBusy = null;
    return super.setNetworkSource(url, arriving: arriving);
  }

  /// libmpv queues the next song on its own output; a Dolby song must not
  /// go there, so it is left to the ordinary handoff, which routes it.
  @override
  Future<bool> queueNextSource(
    String source, {
    required double volume,
    required void Function() onStarted,
  }) async {
    if (_engineWanted) {
      final network = const {
        'http',
        'https',
      }.contains(Uri.tryParse(source)?.scheme);
      if (await _classify(source, network: network) != _WindowsAudioRoute.mpv) {
        return false;
      }
    }
    return super.queueNextSource(source, volume: volume, onStarted: onStarted);
  }
}
