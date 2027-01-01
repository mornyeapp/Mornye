import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/utils/logger.dart';
import 'package:mornye/services/direct_usb_handover.dart';
import 'package:mornye/services/playback_deck.dart';
import 'package:mornye/services/playback_equalizer.dart';
import 'package:mornye/services/song_parts.dart';

final _log = AppLogger('AudioOutput');

/// [url] marked for the Darwin audioplayers fork as a file still arriving.
/// The fork then prepares it without indexing its timing first, which would
/// read to the end of a file still being written and time out (see
/// third_party/audioplayers_darwin/MORNYE_PATCHES.md).
@visibleForTesting
String darwinArrivingUrl(String url) => '$url#mornye-arriving';

/// Only verified native playback reports active. File metadata alone never does.
final usbAudioStatus = ValueNotifier<UsbAudioStatus>(const UsbAudioStatus());

class UsbOutputUnavailable extends StateError {
  UsbOutputUnavailable(super.message);
}

class UsbDsdUnavailable extends UsbOutputUnavailable {
  UsbDsdUnavailable() : super('DSD requires a compatible direct USB output');
}

/// A failed AAudio PCM source that the handler can reopen on the mixer.
/// A lost audio route must instead leave playback paused.
class HiResPlaybackFailure implements Exception {
  const HiResPlaybackFailure();
}

/// Null outside direct USB; an unavailable control must not change phone volume.
final usbHardwareVolume = ValueNotifier<UsbVolumeState?>(null);

class UsbVolumeState {
  UsbVolumeState(Map<dynamic, dynamic> data)
    : available = data['available'] == true,
      deviceId = data['deviceId'] as int?,
      software = data['software'] == true,
      blocked = data['blocked'] as bool?,
      minDb = (data['minDb'] as num?)?.toDouble() ?? -90,
      maxDb = (data['maxDb'] as num?)?.toDouble() ?? 0,
      currentDb = (data['currentDb'] as num?)?.toDouble() ?? 0,
      stepDb = (data['stepDb'] as num?)?.toDouble(),
      token = (data['token'] as num?)?.toInt() ?? 0;
  final bool available;
  final int? deviceId;
  final bool software;
  final bool? blocked;
  final double minDb, maxDb, currentDb;
  final double? stepDb;
  int? get intervals {
    final step = stepDb;
    if (!available ||
        step == null ||
        !step.isFinite ||
        step <= 0 ||
        maxDb <= minDb) {
      return null;
    }
    final count = ((maxDb - minDb) / step).round();
    return count > 0 ? count : null;
  }

  double snap(double fraction) {
    final count = intervals;
    final value = fraction.clamp(0.0, 1.0);
    return count == null ? value : (value * count).round() / count;
  }

  final int token;
  String dbLabel(double value) => software && value <= minDb
      ? '−∞ dB'
      : '${value.toStringAsFixed(software ? 1 : 2)} dB';

  double get fraction => available && maxDb > minDb
      ? ((currentDb - minDb) / (maxDb - minDb)).clamp(0, 1)
      : 0;
}

/// Settings may configure a dongle before the first song. The device ID
/// identifies this attachment only. Android keeps the saved level private.
class UsbVolumeProfile {
  const UsbVolumeProfile({
    required this.deviceId,
    required this.access,
    required this.software,
    this.token,
    this.savedLevel,
  });

  final int deviceId;
  final bool access;
  final bool software;
  final int? token;
  final UsbVolumeState? savedLevel;

  /// Some inputs, such as live streams and surround, skip the USB decoder.
  /// The system mixer cannot carry over a Direct USB PCM level.
  static Future<void> checkMixerFallback() async {
    try {
      if ((await read())?.software != true) return;
    } on MissingPluginException {
      // Older runtimes have no per-DAC levels.
      return;
    } on PlatformException {
      // The selected level could not be checked. Keep the output quiet.
    }
    throw UsbOutputUnavailable('software_volume_failed');
  }

  static Future<UsbVolumeProfile?> read({int? requestFor}) async {
    final reply = await AudioplayersPlaybackDeck._channel
        .invokeMapMethod<String, dynamic>('volumeProfile', {
          if (requestFor != null) ...{'deviceId': requestFor, 'request': true},
        });
    return _parse(reply, requestFor);
  }

  static UsbVolumeProfile? _parse(
    Map<String, dynamic>? reply,
    int? requestFor,
  ) {
    final id = reply?['deviceId'];
    if (id is! int || (requestFor != null && requestFor != id)) return null;
    final volume = reply?['volume'];
    final token = volume is Map ? volume['token'] as int? : null;
    return UsbVolumeProfile(
      deviceId: id,
      access: reply?['access'] == true,
      software: reply?['software'] == true,
      token: token,
      savedLevel:
          token == null &&
              volume is Map &&
              volume['deviceId'] == id &&
              volume['software'] == true &&
              reply?['software'] == true
          ? UsbVolumeState(volume)
          : null,
    );
  }

  /// Adjust the level for the next start without changing Android's route.
  Future<UsbVolumeProfile?> setSavedLevel(double fraction) async {
    final level = savedLevel;
    if (level == null ||
        !fraction.isFinite ||
        usbHardwareVolume.value != null) {
      return null;
    }
    final db = level.minDb + level.snap(fraction) * (level.maxDb - level.minDb);
    if (db == level.currentDb) return this;
    final reply = await AudioplayersPlaybackDeck._channel
        .invokeMapMethod<String, dynamic>('setSoftwareVolume', {
          'deviceId': deviceId,
          'db': db,
        });
    return _parse(reply, deviceId);
  }

  /// Returns a refusal reason, or null when the selected DAC accepted the change.
  Future<String?> select(bool enabled) async {
    if (!access || token != usbHardwareVolume.value?.token) {
      return 'route_changed';
    }
    final reply = await AudioplayersPlaybackDeck._channel
        .invokeMapMethod<String, dynamic>('setSoftwareVolume', {
          'deviceId': deviceId,
          'token': ?token,
          'enabled': enabled,
        });
    if (reply?['reason'] case final String reason) return reason;
    if (reply?['deviceId'] != deviceId ||
        reply?['software'] != enabled ||
        token != usbHardwareVolume.value?.token) {
      return 'route_changed';
    }
    if (token != null) {
      final result = reply?['volume'];
      if (result is! Map ||
          result['token'] != token ||
          result['deviceId'] != deviceId ||
          result['software'] != enabled) {
        return 'route_changed';
      }
      _requestedUsbVolume = null;
      final volume = UsbVolumeState(result);
      usbHardwareVolume.value = volume;
      if (volume.blocked == true) {
        usbAudioStatus.value = const UsbAudioStatus(
          reason: 'volume_unavailable',
        );
      } else if (usbAudioStatus.value.reason == 'volume_unavailable') {
        usbAudioStatus.value = const UsbAudioStatus(reason: 'ready');
      }
    }
    return null;
  }
}

// A held key can repeat before the DAC replies. Keep its target in dB so
// several presses can also cross a step on a coarsely quantized DAC.
({int token, double db, bool software})? _requestedUsbVolume;

Future<void> adjustUsbHardwareVolume(int direction) async {
  final state = usbHardwareVolume.value;
  if (state == null || !state.available || direction == 0) return;
  final previous = _requestedUsbVolume;
  final db =
      previous != null &&
          previous.token == state.token &&
          previous.software == state.software
      ? previous.db
      : state.currentDb;
  final target = (db + direction.sign * (state.stepDb ?? 2)).clamp(
    state.minDb,
    state.maxDb,
  );
  if (target != db) await _writeUsbVolume(state, target.toDouble());
}

Future<void> setUsbHardwareVolume(double fraction) async {
  final state = usbHardwareVolume.value;
  if (state == null || !state.available || !fraction.isFinite) return;
  await _writeUsbVolume(
    state,
    state.minDb + state.snap(fraction) * (state.maxDb - state.minDb),
  );
}

Future<void> _writeUsbVolume(UsbVolumeState state, double db) async {
  final request = (token: state.token, db: db, software: state.software);
  _requestedUsbVolume = request;
  try {
    final result = await AudioplayersPlaybackDeck._channel
        .invokeMapMethod<String, dynamic>('volume', {
          'token': state.token,
          'db': db,
          if (state.software) 'software': true,
        });
    if (usbHardwareVolume.value?.token != state.token ||
        usbHardwareVolume.value?.software != state.software) {
      return;
    }
    if (_requestedUsbVolume == request &&
        result != null &&
        (result['software'] == true) == state.software &&
        result['token'] == state.token) {
      usbHardwareVolume.value = UsbVolumeState(result);
    }
  } on PlatformException {
    if (usbHardwareVolume.value?.token != state.token ||
        usbHardwareVolume.value?.software != state.software) {
      return;
    }
    if (_requestedUsbVolume == request) _requestedUsbVolume = null;
    rethrow;
  }
}

class UsbAudioStatus {
  const UsbAudioStatus({
    this.reason = 'idle',
    this.device,
    this.sampleRate,
    this.bitDepth,
    this.transport = 'pcm',
    this.driver = 'android',
    this.codec,
    this.lossy = false,
    this.sourceBitDepth,
    this.channels,
    this.outputSampleRate,
    this.detail,
  });

  /// A native reply that did not start the output. Keeps the specific
  /// reason and the source or DAC format the label names.
  factory UsbAudioStatus.failure(Map<String, dynamic>? reply) => UsbAudioStatus(
    reason: reply?['reason'] as String? ?? 'unsupported',
    sampleRate: (reply?['sampleRate'] as num?)?.toInt(),
    bitDepth: (reply?['bitDepth'] as num?)?.toInt(),
    codec: reply?['codec'] as String?,
    lossy: reply?['lossy'] == true,
    sourceBitDepth: (reply?['sourceBitDepth'] as num?)?.toInt(),
    channels: (reply?['channels'] as num?)?.toInt(),
  );

  final String reason;
  final String? device;
  final int? sampleRate;

  /// The depth sent to the DAC; for a refused format, the depth asked for.
  final int? bitDepth;
  final String transport;
  final String driver;

  /// The source codec, such as FLAC, ALAC or AAC, when native reports it.
  final String? codec;

  /// A lossy source decoded by the phone: the transport may be direct, but
  /// the chain is not bit-perfect to a lossless original.
  final bool lossy;
  final int? sourceBitDepth;
  final int? channels;

  /// Whether the output took no part in the song, which played the ordinary
  /// way instead. A missing DAC is not among them: it may be back by now.
  bool get isRefused => !const {
    'idle',
    'ready',
    'preparing',
    'active',
    'cancelled',
    'no_usb',
    'dsd_unsupported',
    'volume_unavailable',
    'software_volume_dsd',
    'software_volume_failed',
    'route_changed',
    'decode_failed',
  }.contains(reason);

  /// The rate sent to the DAC when it refused the song's own [sampleRate]
  /// and the song is converted: the chain is not bit-perfect. Null otherwise.
  final int? outputSampleRate;

  /// What the driver said when it ended the song, in English, so that a
  /// screenshot already tells what happened.
  final String? detail;
}

final AudioContext _musicAudioContext = AudioContext(
  android: const AudioContextAndroid(
    audioFocus: AndroidAudioFocus.none,
    contentType: AndroidContentType.music,
    usageType: AndroidUsageType.media,
    stayAwake: true,
  ),
);

/// audioplayers' [TimerPositionUpdater], except that a tick [wanted] answers
/// false for asks the platform nothing. The updates the plugin requests
/// itself, after a load, seek, pause or stop, always read the position.
class _PositionTicker extends PositionUpdater {
  _PositionTicker({
    required super.getPosition,
    required this.interval,
    this.wanted,
  });

  final Duration interval;
  final bool Function()? wanted;
  final _positions = StreamController<Duration>.broadcast();
  Timer? _timer;
  bool _polling = false;
  bool _disposed = false;

  @override
  Stream<Duration> get positionStream => _positions.stream;

  @override
  Future<void> update() async {
    final position = await getPosition();
    // A retired updater has already closed its stream when a slow reply
    // arrives. Check immediately before publishing it.
    if (!_disposed && position != null) _positions.add(position);
  }

  @override
  void start() {
    _timer?.cancel();
    _timer = Timer.periodic(interval, (_) async {
      if (_polling || !(wanted?.call() ?? true)) return;
      _polling = true;
      try {
        await update();
      } finally {
        _polling = false;
      }
    });
  }

  @override
  void stop() {
    _timer?.cancel();
    _timer = null;
  }

  @override
  Future<void> dispose() async {
    _disposed = true;
    await super.dispose();
    await _positions.close();
  }
}

PlaybackDeckState _deckState(PlayerState state) => switch (state) {
  PlayerState.stopped => PlaybackDeckState.stopped,
  PlayerState.playing => PlaybackDeckState.playing,
  PlayerState.paused => PlaybackDeckState.paused,
  PlayerState.completed => PlaybackDeckState.completed,
  PlayerState.disposed => PlaybackDeckState.disposed,
};

/// The audioplayers deck (Android, iOS, macOS), with Android's native USB
/// path. Each prepare owns a token so delayed native events cannot affect a
/// new song.
class AudioplayersPlaybackDeck implements PlaybackDeck, SongPartsDeck {
  AudioplayersPlaybackDeck({
    required String playerId,
    bool? nativeAvailable,
    bool? equalizerAvailable,
    bool? spatialAudioAvailable,
    bool? pitchAvailable,
    bool? songPartsAvailable,
  }) : _ordinary = AudioPlayer(playerId: playerId),
       // The Darwin fork's tap is shared source, so macOS has it as well.
       // isDesktopPlatform keeps host-run tests on the mobile default.
       _equalizerAvailable =
           equalizerAvailable ??
           (Platform.isAndroid ||
               Platform.isIOS ||
               (isDesktopPlatform && Platform.isMacOS)),
       _platformChainsPlayers =
           Platform.isAndroid ||
           Platform.isIOS ||
           (isDesktopPlatform && Platform.isMacOS),
       // Both forks carry `setSpatialAudio`.
       _spatialAudioAvailable =
           spatialAudioAvailable ??
           (Platform.isAndroid ||
               Platform.isIOS ||
               (isDesktopPlatform && Platform.isMacOS)),
       // Both forks carry `setPitch`; the Windows and Linux plugins (the
       // fallback without libmpv) change only the speed.
       _pitchAvailable =
           pitchAvailable ??
           (Platform.isAndroid ||
               Platform.isIOS ||
               (isDesktopPlatform && Platform.isMacOS)),
       // Only the Darwin fork takes songs apart.
       _songPartsAvailable =
           songPartsAvailable ??
           (Platform.isIOS || (isDesktopPlatform && Platform.isMacOS)),
       _nativeAvailable = nativeAvailable ?? Platform.isAndroid {
    playbackEqualizer.addListener(_equalizerChanged);
    playbackMixGainChanges.addListener(_outputVolumeChanged);
    playbackSpatialAudio.addListener(_spatialAudioChanged);
    playbackSpeed.addListener(_speedChanged);
    playbackPitch.addListener(_pitchChanged);
    playbackSongLevels.addListener(_songLevelsChanged);
    playbackSongLevelsArmed.addListener(_songLevelsChanged);
    playbackSongPartsModel.addListener(_songLevelsChanged);
    _subscriptions.addAll([
      _ordinary.onPlayerStateChanged.listen((value) {
        if (!_direct) _states.add(_deckState(value));
      }),
      _ordinary.eventStream.listen(
        (event) {
          if (_direct || _disposed) return;
          switch (event.eventType) {
            case AudioEventType.duration:
              _durations.add(event.duration!);
            case AudioEventType.complete:
              _completions.add(null);
            case AudioEventType.log:
              // The Android fork can only attach its effect once playback
              // has a route. A delayed rejection must not fail the song.
              final message = event.logMessage;
              if (message == 'mornye.equalizerFailed:$_equalizerRevision') {
                final revision = _equalizerRevision;
                _equalizerWrite = _equalizerWrite.then((_) async {
                  if (_direct || revision != _equalizerRevision) return;
                  await _equalizerUnavailable();
                });
              }
            default:
              break;
          }
        },
        onError: (Object error, StackTrace stackTrace) {
          if (_direct || _disposed) return;
          _ordinaryError = AsyncError(error, stackTrace);
          _states.addError(error, stackTrace);
        },
      ),
    ]);
  }

  /// Forces [setNextDeck] support, for tests on any host.
  @visibleForTesting
  static bool? debugChainsPlayers;

  static const _channel = MethodChannel('com.zarz.mornye/usb_pcm');
  static const _events = EventChannel('com.zarz.mornye/usb_pcm/events');

  /// Lets the next Direct USB song ask for USB access again after the user
  /// declined it this session.
  static Future<void> forgetUsbPermissionDenial() async {
    if (!Platform.isAndroid) return;
    try {
      await _channel.invokeMethod<void>('forgetPermissionDenial');
    } on PlatformException catch (_) {
      // No USB plugin; nothing was remembered.
    } on MissingPluginException catch (_) {}
  }

  /// Hands a Direct USB DAC back at the level it connected with and lets go
  /// of it. Only while nothing plays (playback ended, or sat paused): Direct
  /// USB lowers that level, and no song may run on at the higher one.
  static Future<void> endUsbSession() async {
    try {
      await _channel.invokeMethod<void>('endSession');
    } on PlatformException catch (_) {
      // The level stays where playback left it.
    } on MissingPluginException catch (_) {}
  }

  /// Whether the phone rings or a call is under way, in any app. False when
  /// the platform cannot say.
  static Future<bool> callActive() async {
    try {
      return await _channel.invokeMethod<bool>('callActive') ?? false;
    } on PlatformException catch (_) {
      return false;
    } on MissingPluginException catch (_) {
      return false;
    }
  }

  /// Whether the output a bit-perfect song would open is connected. True
  /// when the platform cannot say.
  static Future<bool> bitPerfectOutputPresent({
    required bool directUsb,
    required bool dapExclusive,
  }) async {
    try {
      return await _channel.invokeMethod<bool>('outputPresent', {
            'direct': directUsb,
            'dapExclusive': dapExclusive,
          }) ??
          true;
    } on PlatformException catch (_) {
      return true;
    } on MissingPluginException catch (_) {
      return true;
    }
  }

  static Stream<dynamic>? _nativeEvents;
  static int _nextToken = 0;
  final AudioPlayer _ordinary;

  /// The native player this deck owns, also used by the macOS route picker.
  String get playerId => _ordinary.playerId;

  final bool _equalizerAvailable;
  final bool _platformChainsPlayers;
  bool get _chainsPlayers => debugChainsPlayers ?? _platformChainsPlayers;
  bool _equalizerDisposed = false;

  // Effects use getDuration() to wait for native player creation without
  // changing playback.
  static const _effects = MethodChannel('xyz.luan/audioplayers');
  bool _equalizerSent = false;
  int _equalizerRevision = 0;
  bool get appliesEqualizer => !_direct && equalizerApplied(_ordinary.playerId);
  Timer? _equalizerTimer;
  Future<void> _equalizerWrite = Future.value();

  void _equalizerChanged() {
    _equalizerTimer ??= Timer(const Duration(milliseconds: 32), () {
      _equalizerTimer = null;
      _equalizerWrite = _equalizerWrite.then((_) => _syncEqualizer());
    });
  }

  Future<void> _syncEqualizer() async {
    if (_disposed || _equalizerDisposed) return;
    final settings = playbackEqualizer.value;
    if (!_equalizerAvailable) {
      // Windows and Linux get the equalizer with their own deck. Until then
      // the editor must not claim it is active.
      if (isDesktopPlatform) {
        reportEqualizerError(
          _ordinary.playerId,
          settings.enabled ? 'Equalizer is not available on this system' : null,
        );
      }
      return;
    }
    final own = settings.copyWith(
      enabled:
          settings.enabled &&
          !_direct &&
          // Android's own equalizer is a bank of fixed bands:
          // the filters need the media3 deck's DSP.
          !(settings.parametric &&
              defaultTargetPlatform == TargetPlatform.android),
    );
    final asked = _boostWanted;
    _boostAsked = asked;
    final boosted = boostEqualizer(own, asked);
    final revision = ++_equalizerRevision;
    if (!boosted.settings.enabled && !_equalizerSent) {
      reportEqualizerError(_ordinary.playerId, null);
      await _setBoost(0);
      return;
    }
    try {
      if (!_equalizerSent) await _ordinary.getDuration();
      if (_disposed || _equalizerDisposed) return;
      // A higher raise lowers the player first and a lower one waits for the
      // equalizer, so the song never plays louder than asked.
      if (boosted.boostDb > _boostDb) await _setBoost(boosted.boostDb);
      await _effects
          .invokeMethod<void>('setEqualizer', {
            'playerId': _ordinary.playerId,
            // Android's own equalizer has bands alone.
            'configuration': {
              ...boosted.settings.toNative(
                bandsOnly: defaultTargetPlatform == TargetPlatform.android,
              ),
              if (defaultTargetPlatform == TargetPlatform.android)
                'revision': revision,
            },
          })
          .timeout(const Duration(seconds: 3));
      if (_disposed || _equalizerDisposed || revision != _equalizerRevision) {
        return;
      }
      _equalizerSent = true;
      reportAppliedEqualizer(_ordinary.playerId, own.enabled ? settings : null);
      reportEqualizerError(_ordinary.playerId, null);
      await _setBoost(boosted.boostDb);
    } catch (error) {
      if (revision == _equalizerRevision) await _equalizerUnavailable(error);
    }
  }

  Future<void> _equalizerUnavailable([Object? error]) async {
    if (_disposed || _equalizerDisposed) return;
    final enabled = playbackEqualizer.value.enabled;
    if (_boostAsked > 0 && !enabled) _boostRefused = true;
    reportAppliedEqualizer(_ordinary.playerId, null);
    if (enabled) {
      reportEqualizerError(
        _ordinary.playerId,
        'Equalizer is unavailable on this output${error == null ? '.' : ': $error'}',
      );
    }
    try {
      await _setBoost(0);
    } catch (error) {
      _log.w('Output volume: $error');
    }
  }

  /// The raise above full volume [setVolume] asks for, in dB, that the
  /// equalizer stage may carry.
  double get _boostWanted => _equalizerAvailable && !_direct && !_boostRefused
      ? normalizationBoostDb(_gain)
      : 0;

  /// The raise last sent, and the one the equalizer stage carries.
  double _boostAsked = 0;
  double _boostDb = 0;
  double get maximumAppliedGain => math.pow(10, _boostDb / 20).toDouble();
  bool get canRaiseVolume => _equalizerAvailable && !_boostRefused;
  bool _boostRefused = false;

  Future<void> _setBoost(double db) async {
    if (db == _boostDb) return;
    _boostDb = db;
    if (!_direct && !_disposed) await _ordinary.setVolume(_playerVolume);
  }

  /// The player's own volume: what [setVolume] asks for below the raise.
  double get _playerVolume =>
      (_gain / math.pow(10, _boostDb / 20)).clamp(0.0, 1.0) * playbackMixGain;

  final bool _spatialAudioAvailable;

  /// Both forks start with spatialization allowed. A failed write leaves
  /// the native value unknown, even if the preference returns to its default.
  bool? _spatialAudioSent = true;
  Future<void> _spatialAudioWrite = Future.value();

  void _spatialAudioChanged() {
    _spatialAudioWrite = _spatialAudioWrite.then((_) => _syncSpatialAudio());
  }

  /// Android's MediaPlayer takes it from the next source; the Darwin fork
  /// also sets it on the current item.
  Future<void> _syncSpatialAudio() async {
    if (!_spatialAudioAvailable || _disposed) return;
    final enabled = playbackSpatialAudio.value;
    if (enabled == _spatialAudioSent) return;
    try {
      await _ordinary.getDuration().timeout(const Duration(seconds: 3));
      if (_disposed) return;
      await _effects
          .invokeMethod<void>('setSpatialAudio', {
            'playerId': _ordinary.playerId,
            'enabled': enabled,
          })
          .timeout(const Duration(seconds: 3));
      _spatialAudioSent = enabled;
    } catch (error) {
      _spatialAudioSent = null;
      _log.w('Spatial audio setting unavailable: $error');
    }
  }

  final bool _pitchAvailable;

  /// Both forks start a player without a shift, its pitch kept while the
  /// speed changes; only a change from that is sent. Null when unknown
  /// after a failed send.
  PlaybackPitch? _pitchSent = PlaybackPitch.none;
  Future<void> _pitchWrite = Future.value();

  /// True while the fork refused [playbackPitch] for the current source.
  bool _pitchFailed = false;

  void _pitchChanged() {
    _pitchWrite = _pitchWrite.then((_) => _syncPitch());
  }

  /// The fork keeps the values for this player and applies them to the
  /// current source and every later one, also when the rate changes.
  Future<void> _syncPitch() async {
    if (!_pitchAvailable || _disposed) return;
    final pitch = playbackPitch.value;
    if (pitch == _pitchSent) return;
    _pitchSent = pitch;
    try {
      await _ordinary.getDuration();
      if (_disposed) return;
      await _effects
          .invokeMethod<void>('setPitch', {
            'playerId': _ordinary.playerId,
            'semitones': pitch.semitones,
            'followsRate': pitch.followsRate,
          })
          .timeout(const Duration(seconds: 3));
      _setPitchFailed(false);
    } catch (error) {
      _log.w('Pitch unavailable for this source: $error');
      // Sent again with the next change or source.
      _pitchSent = null;
      if (!_disposed) _setPitchFailed(true);
    }
  }

  void _setPitchFailed(bool failed) {
    if (failed == _pitchFailed) return;
    _pitchFailed = failed;
    if (!_direct) notifyPlaybackTempoSupportChanged();
  }

  static Future<bool>? _songPartsBuiltIn;

  /// Whether this system can take the singer out of a song by itself (iOS
  /// 18, macOS 15). Asked once: the first answer takes a moment.
  static Future<bool> songPartsBuiltIn() => _songPartsBuiltIn ??= () async {
    if (!Platform.isIOS && !(isDesktopPlatform && Platform.isMacOS)) {
      return false;
    }
    try {
      final reply = await const MethodChannel('xyz.luan/audioplayers.global')
          .invokeMapMethod<String, bool>(
            'songPartsSupported',
            const <String, Object?>{},
          );
      return reply?['builtIn'] ?? false;
    } catch (error) {
      _log.w('Song parts unavailable: $error');
      return false;
    }
  }();

  final bool _songPartsAvailable;

  /// The levels last sent; the fork starts with the whole song and keeps
  /// them for later sources.
  SongPartsOrder _songPartsSent = (
    levels: SongLevels.whole,
    armed: false,
    model: null,
  );
  bool _songLevelsWriting = false;

  @override
  bool get takesSongsApart => _songPartsAvailable && !_direct;

  void _songLevelsChanged() => unawaited(_syncSongLevels());

  /// A slider moves faster than the fork answers: only the latest levels are
  /// sent once it has.
  Future<void> _syncSongLevels() async {
    if (!_songPartsAvailable || _songLevelsWriting) return;
    _songLevelsWriting = true;
    try {
      while (!_disposed) {
        final order = currentSongPartsOrder();
        if (order == _songPartsSent) return;
        // A model alone changes nothing that plays.
        if (order.levels == SongLevels.whole &&
            !order.armed &&
            _songPartsSent.levels == SongLevels.whole &&
            !_songPartsSent.armed) {
          return;
        }
        _songPartsSent = order;
        await _ordinary.getDuration();
        if (_disposed) return;
        await _effects
            .invokeMethod<void>('setSongParts', {
              'playerId': _ordinary.playerId,
              ...songPartsArguments(order),
            })
            .timeout(const Duration(seconds: 5));
      }
    } catch (error) {
      // The fork says so itself in its next reading.
      _log.w('Song parts unavailable for this source: $error');
    } finally {
      _songLevelsWriting = false;
    }
  }

  @override
  Future<SongPartsReading> readSongParts() async {
    if (!takesSongsApart) return SongPartsReading.off;
    try {
      return SongPartsReading.fromReply(
        await _effects.invokeMapMethod('getSongParts', {
          'playerId': _ordinary.playerId,
        }),
      );
    } catch (_) {
      return const SongPartsReading(SongPartsState.unavailable);
    }
  }

  /// The rate [setPlaybackRate] gave, before [playbackSpeed].
  double _rate = 1;

  /// The rate the ordinary player was given last.
  double _rateSent = 1;

  double get _effectiveRate => _rate * playbackSpeed.value;

  Future<void> _syncRate() async {
    if (_direct || _disposed) return;
    final rate = _effectiveRate;
    _rateSent = rate;
    // The forks apply it once playing; a paused player stays paused.
    await _ordinary.setPlaybackRate(rate);
  }

  void _speedChanged() {
    if (_direct || _disposed) return;
    unawaited(
      _syncRate().catchError((Object error) => _log.w('Speed: $error')),
    );
  }

  final bool _nativeAvailable;
  final _states = StreamController<PlaybackDeckState>.broadcast();
  final _durations = StreamController<Duration>.broadcast();
  final _positions = StreamController<Duration>.broadcast();
  final _completions = StreamController<void>.broadcast();
  final _subscriptions = <StreamSubscription<dynamic>>[];
  AsyncError? _ordinaryError;
  StreamSubscription<dynamic>? _nativeSubscription;
  StreamSubscription<Duration>? _positionSubscription;
  Duration _positionInterval = const Duration(milliseconds: 200);
  bool Function()? _positionWanted;
  Timer? _timer;
  bool _polling = false;
  bool _direct = false;
  bool _preparing = false;
  Completer<void>? _ordinaryPreparation;
  bool _disposed = false;
  int _token = 0;
  Duration? _duration;
  DeviceFileSource? _source;
  bool _routeLost = false;
  bool _nativeStarted = false;
  bool _volumeBlocked = false;
  double _gain = 1;
  PlaybackDeckState _directState = PlaybackDeckState.stopped;
  UsbAudioStatus _preparedStatus = const UsbAudioStatus();

  bool get _hiResPcm =>
      _preparedStatus.driver.startsWith('aaudio_') &&
      _preparedStatus.transport == 'pcm' &&
      !_routeLost;

  HiResPlaybackFailure _hiResFailure() {
    _timer?.cancel();
    _directState = PlaybackDeckState.paused;
    usbAudioStatus.value = const UsbAudioStatus(reason: 'decode_failed');
    return const HiResPlaybackFailure();
  }

  /// How long a Direct USB song that is not playing keeps the DAC. Holding
  /// it leaves every other app without sound through that DAC.
  @visibleForTesting
  static Duration usbIdleRelease = const Duration(seconds: 5);
  Timer? _idleTimer;
  int _idleEpoch = 0;

  /// Where the song stood when the idle DAC was let go; play reloads there.
  Duration? _releasedAt;

  @override
  bool get isDirect => _direct;
  @override
  PlaybackTempoSupport get tempoSupport => _direct
      ? PlaybackTempoSupport.none
      : !_pitchAvailable || _pitchFailed
      ? PlaybackTempoSupport.speedOnly
      : PlaybackTempoSupport.full;
  @override
  bool get needsSourceReload => _direct && _routeLost;
  @override
  Future<void> cancelPreparation() async {
    if (_preparing) await stop();
    final preparation = _ordinaryPreparation;
    if (preparation == null) return;
    _ordinaryPreparation = null;
    preparation.complete();
    await _ordinary.release();
  }

  @override
  PlaybackDeckState get state =>
      _direct ? _directState : _deckState(_ordinary.state);
  @override
  Stream<PlaybackDeckState> get onPlayerStateChanged => _states.stream;
  @override
  Stream<Duration> get onDurationChanged => _durations.stream;
  @override
  Stream<Duration> get onPositionChanged => _positions.stream;
  @override
  Stream<void> get onPlayerComplete => _completions.stream;

  @override
  void startPositionUpdates(Duration interval, {bool Function()? wanted}) {
    _positionInterval = interval;
    _positionWanted = wanted;
    _ordinary.positionUpdater = _PositionTicker(
      interval: interval,
      wanted: wanted,
      getPosition: getCurrentPosition,
    );
    unawaited(_positionSubscription?.cancel());
    _positionSubscription = _ordinary.onPositionChanged.listen((value) {
      if (!_direct) _positions.add(value);
    });
  }

  @override
  Future<void> configureOutput() async {
    await _ordinary.setReleaseMode(ReleaseMode.stop);
    // audioplayers has no audio context outside Android and iOS.
    if (Platform.isAndroid || Platform.isIOS) {
      await _ordinary.setAudioContext(_musicAudioContext);
    }
  }

  @override
  Future<void> setVolume(double volume) async {
    if (_direct) return;
    _gain = volume;
    // Until the equalizer takes a new raise the song stays at or below what
    // is asked.
    if (_boostWanted != _boostAsked) _equalizerChanged();
    await _ordinary.setVolume(_playerVolume);
  }

  void _outputVolumeChanged() {
    if (_direct || _disposed) return;
    unawaited(
      _ordinary
          .setVolume(_playerVolume)
          .catchError((Object error) => _log.w('Output volume: $error')),
    );
  }

  /// Direct (USB) output plays at the source's own rate.
  @override
  Future<void> setPlaybackRate(double rate) async {
    _rate = rate;
    await _syncRate();
  }

  @override
  Future<void> setNetworkSource(String url, {bool arriving = false}) async {
    await stop();
    _source = null;
    _routeLost = false;
    _nativeStarted = false;
    await _setOrdinarySource(
      UrlSource(
        arriving && (Platform.isMacOS || Platform.isIOS)
            ? darwinArrivingUrl(url)
            : url,
      ),
    );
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
    await stop();
    final source = DeviceFileSource(path);
    _source = source;
    _routeLost = false;
    _nativeStarted = false;
    if (preferBitPerfect && _nativeAvailable) {
      _token = ++_nextToken;
      final preparingToken = _token;
      _preparing = true;
      if (directUsb) directUsbHandover.claim(this);
      usbAudioStatus.value = const UsbAudioStatus(reason: 'preparing');
      _nativeSubscription ??=
          (_nativeEvents ??= _events.receiveBroadcastStream()).listen(
            _onNativeEvent,
            onError: (Object error) {
              if (_direct && !_disposed) {
                directUsbHandover.release(this);
                _releaseUsbVolume();
                _routeLost = true;
                unawaited(pause().catchError((Object _) {}));
                usbAudioStatus.value = const UsbAudioStatus(
                  reason: 'route_changed',
                );
              }
            },
          );
      try {
        final response = await _channel
            .invokeMapMethod<String, dynamic>('prepare', {
              'path': source.path,
              'token': _token,
              'direct': directUsb,
              'allowDop': allowDop,
              'allowFixedVolume': allowFixedVolume,
              'dapExclusive': dapExclusive,
              'requiresDsd': requiresDsd,
              'maxSampleRate': usbMaxSampleRate,
              'ditherHighPass': usbDitherHighPass,
              'tuning': playbackOutputTuning.value.toJson(),
            });
        if (_disposed || preparingToken != _token) {
          _log.i('Native output preparation cancelled');
          return;
        }
        if (response?['ready'] == true) {
          _volumeBlocked = response?['volumeBlocked'] == true;
          final volume = response?['volume'];
          usbHardwareVolume.value = volume is Map
              ? UsbVolumeState(volume)
              : null;
          _direct = true;
          _directState = PlaybackDeckState.stopped;
          _duration = Duration(
            milliseconds: (response?['duration'] as num?)?.toInt() ?? 0,
          );
          _preparedStatus = UsbAudioStatus(
            reason: 'active',
            device: response?['device'] as String?,
            sampleRate: (response?['sampleRate'] as num?)?.toInt(),
            bitDepth: (response?['bitDepth'] as num?)?.toInt(),
            transport: response?['transport'] as String? ?? 'pcm',
            driver: response?['driver'] as String? ?? 'android',
            codec: response?['codec'] as String?,
            lossy: response?['lossy'] == true,
            sourceBitDepth: (response?['sourceBitDepth'] as num?)?.toInt(),
            outputSampleRate: response?['resampled'] == true
                ? (response?['carrierRate'] as num?)?.toInt()
                : null,
          );
          final codec = _preparedStatus.codec;
          final outputRate = _preparedStatus.outputSampleRate;
          _log.i(
            'Native output prepared: ${_preparedStatus.driver}, '
            '${_preparedStatus.sampleRate} Hz, ${_preparedStatus.bitDepth}-bit'
            '${codec == null ? '' : ', $codec'}'
            '${_preparedStatus.lossy ? ' (lossy source)' : ''}'
            '${outputRate == null ? '' : ', resampled to $outputRate Hz'}',
          );
          // A DAC level that falls from one song to the next shows here:
          // what the DAC read when opened against what the app set last.
          if (response?['volumeTrace'] case final Map<Object?, Object?> trace
              when volume is Map && volume['software'] != true) {
            _log.i(
              'DAC volume: connected at ${trace['connectedDb']} dB, '
              'remembered ${trace['rememberedDb']} dB, '
              'released ${trace['sinceReleaseMs']} ms ago, '
              'playing at ${volume['currentDb']} dB '
              '(${volume['minDb']} to ${volume['maxDb']} dB)',
            );
          }
          usbAudioStatus.value = _volumeBlocked
              ? const UsbAudioStatus(reason: 'volume_unavailable')
              : const UsbAudioStatus(reason: 'ready');
          _durations.add(_duration!);
          // A song prepared and never started holds the DAC as well.
          _armIdleRelease();
          return;
        }
        usbAudioStatus.value = UsbAudioStatus.failure(response);
        // Every refusal is logged, also the ones without a detail (no DAC,
        // permission declined): the song then plays through Android's mixer.
        final detail = response?['detail'] as String?;
        _log.w(
          'Native output ${usbAudioStatus.value.reason}'
          '${detail == null || detail.isEmpty ? '' : ': $detail'}',
        );
        if (response?['fatal'] == true) {
          if (usbAudioStatus.value.reason == 'software_volume_dsd' ||
              usbAudioStatus.value.reason == 'software_volume_failed') {
            throw UsbOutputUnavailable(usbAudioStatus.value.reason);
          }
          throw UsbDsdUnavailable();
        }
      } on PlatformException catch (error) {
        if (_disposed || preparingToken != _token) return;
        _log.w('Native output unsupported: ${error.message ?? error.code}');
        usbAudioStatus.value = const UsbAudioStatus(reason: 'unsupported');
      } on MissingPluginException {
        if (_disposed || preparingToken != _token) return;
        usbAudioStatus.value = const UsbAudioStatus(reason: 'unsupported');
      } finally {
        if (preparingToken == _token) {
          _preparing = false;
          // No Direct USB output is open, so Android has the DAC.
          if (!_direct || _preparedStatus.driver != 'usb_direct') {
            directUsbHandover.release(this);
          }
        }
      }
    }
    if (requiresDsd) {
      usbAudioStatus.value = const UsbAudioStatus(reason: 'dsd_unsupported');
      throw UsbDsdUnavailable();
    }
    await _setOrdinarySource(source);
  }

  Future<void> _setOrdinarySource(Source source) async {
    ++_equalizerRevision;
    // stop mode retains the native source. Android can reuse the same
    // /proc/self/fd number for a different SAF file, so URL equality must not
    // reuse the previous MediaPlayer or its pending preparation callbacks.
    await _ordinary.release();
    // Android's MediaPlayer reads its audio attributes as the source loads.
    _spatialAudioChanged();
    await _spatialAudioWrite;
    // Gapless playback and AutoMix give the next song a player of its own.
    _songLevelsChanged();
    // A speed change while the direct output played did not reach it.
    if (_rateSent != _effectiveRate) await _syncRate();
    _ordinaryError = null;
    final abandoned = _ordinaryPreparation = Completer<void>();
    try {
      // A network source waits for its server, up to the plugin's prepare
      // timeout; a newer song abandons it instead of queueing behind it.
      await Future.any([_ordinary.setSource(source), abandoned.future]);
    } finally {
      if (identical(_ordinaryPreparation, abandoned)) {
        _ordinaryPreparation = null;
      }
    }
    if (abandoned.isCompleted) return;
    // A refused raise is tried again once per song.
    _boostRefused = false;
    _equalizerWrite = _equalizerWrite.then((_) => _syncEqualizer());
    await _equalizerWrite;
    // Sent again for each source with a shift: the fork answers whether
    // this one takes it (Darwin cannot shift protected audio or HLS).
    if (_pitchFailed || playbackPitch.value != PlaybackPitch.none) {
      _pitchSent = null;
    }
    _pitchChanged();
    await _pitchWrite;
  }

  /// Reconcile the display with the current native session without reopening it.
  Future<void> refreshNativeStatus() async {
    if (!_direct || _disposed || _preparing) return;
    final token = _token;
    try {
      final status = await _channel.invokeMapMethod<String, dynamic>('status');
      if (_disposed ||
          !_direct ||
          token != _token ||
          status?['token'] != token) {
        return;
      }
      final reason = status?['reason'];
      if (reason == 'active') {
        if (usbAudioStatus.value.reason != 'active') {
          _log.i(
            'Native output status reconciled: ${_preparedStatus.driver} active',
          );
        }
        usbAudioStatus.value = _preparedStatus;
      } else if (reason == 'ready' || reason == 'volume_unavailable') {
        if (usbAudioStatus.value.reason != reason) {
          usbAudioStatus.value = UsbAudioStatus(reason: reason as String);
        }
      } else if (reason == 'decode_failed' && _hiResPcm) {
        // The event stream or the next transport command owns recovery.
        // Opening Audio info must never start a second attempt.
        usbAudioStatus.value = const UsbAudioStatus(reason: 'decode_failed');
      } else if (reason == 'route_changed' || reason == 'idle') {
        if (!_routeLost) {
          _log.w('Native output paused: status read back as $reason');
          _pauseLostRoute(const UsbAudioStatus(reason: 'route_changed'));
        }
      }
    } on MissingPluginException {
      // An older native build has no read-only status query.
    } on PlatformException catch (error) {
      _log.w('Cannot refresh native output status: ${error.code}');
    }
  }

  void _onNativeEvent(dynamic event) {
    if (_disposed || !_direct || event is! Map || event['token'] != _token) {
      return;
    }
    switch (event['event']) {
      case 'active':
        usbAudioStatus.value = _preparedStatus;
      case 'paused':
        // Why the output stopped on its own, for a tester's exported log.
        _log.w(
          'Native output paused: ${event['reason']}'
          '${event['detail'] is String ? ': ${event['detail']}' : ''}',
        );
        // A failed Direct USB output has closed and handed the DAC back.
        directUsbHandover.release(this);
        _timer?.cancel();
        if (event['reason'] == 'decode_failed' && _hiResPcm) {
          _states.addError(_hiResFailure());
          return;
        }
        // A source that stopped decoding is not a lost USB route.
        _pauseLostRoute(
          event['reason'] == 'decode_failed'
              ? const UsbAudioStatus(reason: 'decode_failed')
              : UsbAudioStatus(
                  reason: 'route_changed',
                  detail: event['detail'] as String?,
                ),
        );
      case 'dropouts':
        // A late refill can leave the bus empty even if every packet arrived.
        final drains = event['queueDrains'];
        final restarts = event['restarts'];
        final queueMs = event['queueMs'];
        final trouble = event['trouble'];
        _log.w(
          'Native output: ${event['count'] ?? 0} USB transfers lost so far'
          '${drains is int ? ', USB queue drains=$drains' : ''}'
          '${restarts is int ? ', restarts=$restarts' : ''}'
          '${queueMs is int ? ', queue=$queueMs ms' : ''}'
          '${trouble is String ? ' ($trouble)' : ''}',
        );
      case 'complete':
        _timer?.cancel();
        _setState(PlaybackDeckState.completed);
        _armIdleRelease();
        _completions.add(null);
    }
  }

  void _setState(PlaybackDeckState value) {
    _directState = value;
    if (!_disposed) _states.add(value);
  }

  void _cancelIdleRelease() {
    _idleEpoch++;
    _idleTimer?.cancel();
    _idleTimer = null;
  }

  void _armIdleRelease() {
    _idleTimer?.cancel();
    if (!_direct || _routeLost || _preparedStatus.driver != 'usb_direct') {
      return;
    }
    _idleTimer = Timer(usbIdleRelease, () => unawaited(_releaseIdle()));
  }

  /// Lets go of a Direct USB DAC that is not playing, at the level it
  /// connected with, so other apps play through it. Play reloads the song.
  Future<void> _releaseIdle() async {
    if (_disposed ||
        !_direct ||
        _routeLost ||
        _directState == PlaybackDeckState.playing) {
      return;
    }
    final token = _token;
    final epoch = _idleEpoch;
    final ended = _directState == PlaybackDeckState.completed;
    try {
      final position = ended ? Duration.zero : await getCurrentPosition();
      if (_disposed ||
          token != _token ||
          epoch != _idleEpoch ||
          !_direct ||
          _routeLost ||
          _directState == PlaybackDeckState.playing) {
        return;
      }
      // Set first: a play that arrives now reloads instead of resuming.
      _routeLost = true;
      _releasedAt = position ?? Duration.zero;
      await _channel.invokeMethod<void>('endSession');
      directUsbHandover.release(this);
      if (_disposed || token != _token || !_direct) return;
      _releaseUsbVolume();
      usbAudioStatus.value = const UsbAudioStatus(reason: 'ready');
      _log.i('Native output released while idle: usb_direct');
    } on PlatformException catch (error) {
      _log.w('Idle USB output not released: ${error.message ?? error.code}');
    } on MissingPluginException {
      // An older native build keeps the DAC until the song stops.
    }
  }

  void _releaseUsbVolume() {
    if (usbHardwareVolume.value?.token != _token) return;
    _requestedUsbVolume = null;
    usbHardwareVolume.value = null;
  }

  void _pauseLostRoute(UsbAudioStatus status) {
    _releaseUsbVolume();
    // A repeated report keeps the first one, which knows the cause.
    final known = _routeLost && usbAudioStatus.value.reason == status.reason;
    _routeLost = true;
    _setState(PlaybackDeckState.paused);
    if (!known) usbAudioStatus.value = status;
  }

  @override
  Future<void> resume() async {
    if (!_direct) {
      void checkError() {
        final failure = _ordinaryError;
        if (failure != null) {
          Error.throwWithStackTrace(failure.error, failure.stackTrace);
        }
      }

      checkError();
      await _ordinary.resume();
      checkError();
      return;
    }
    _cancelIdleRelease();
    final control = usbHardwareVolume.value;
    if (control?.token == _token
        ? control?.blocked ?? _volumeBlocked
        : _volumeBlocked) {
      usbAudioStatus.value = const UsbAudioStatus(reason: 'volume_unavailable');
      throw UsbOutputUnavailable(
        'DAC hardware volume unavailable; check audio output settings',
      );
    }
    final token = _token;
    try {
      if (_routeLost) throw PlatformException(code: 'route_changed');
      await _channel.invokeMethod<void>('resume');
    } on PlatformException catch (error) {
      if (token != _token || !_direct || _disposed) return;
      if (_hiResPcm && error.details == 'decode_failed') {
        throw _hiResFailure();
      }
      if (_preparedStatus.driver == 'usb_direct') {
        _pauseLostRoute(const UsbAudioStatus(reason: 'route_changed'));
        throw UsbOutputUnavailable(
          'Direct USB output changed; reconnect before playing',
        );
      }
      if (_nativeStarted || _routeLost || error.details == 'route_changed') {
        _pauseLostRoute(const UsbAudioStatus(reason: 'route_changed'));
        rethrow;
      }
      if (_preparedStatus.transport != 'pcm') {
        _pauseLostRoute(const UsbAudioStatus(reason: 'dsd_unsupported'));
        throw UsbDsdUnavailable();
      }
      final source = _source;
      // Even a first resume can come after a paused load released the
      // descriptor. Let the handler resolve it again instead of reusing it.
      if (_hiResPcm &&
          source != null &&
          source.path.startsWith('/proc/self/fd/')) {
        throw const HiResPlaybackFailure();
      }
      final position = await getCurrentPosition() ?? Duration.zero;
      if (_disposed || token != _token || !_direct || _routeLost) return;
      await stop();
      usbAudioStatus.value = const UsbAudioStatus(reason: 'unsupported');
      if (source == null || _disposed) return;
      await _ordinary.setVolume(_playerVolume);
      await _setOrdinarySource(source);
      if (position > Duration.zero) await _ordinary.seek(position);
      return _ordinary.resume();
    }
    if (_disposed || token != _token || !_direct) return;
    if (!_nativeStarted) {
      _log.i('Native output active: ${_preparedStatus.driver}');
    }
    _nativeStarted = true;
    _setState(PlaybackDeckState.playing);
    usbAudioStatus.value = _preparedStatus;
    _timer?.cancel();
    _timer = Timer.periodic(_positionInterval, (_) async {
      if (_polling || _disposed || !(_positionWanted?.call() ?? true)) return;
      _polling = true;
      final token = _token;
      try {
        final position = await getCurrentPosition();
        if (!_disposed && _direct && token == _token && position != null) {
          _positions.add(position);
        }
      } on PlatformException {
        // Route failures arrive through the native event stream.
      } finally {
        _polling = false;
      }
    });
  }

  @override
  Future<void> pause() async {
    if (!_direct) return _ordinary.pause();
    final token = _token;
    _timer?.cancel();
    await _channel.invokeMethod<void>('pause');
    if (token == _token && _direct) {
      _setState(PlaybackDeckState.paused);
      _armIdleRelease();
    }
  }

  @override
  Future<void> seek(Duration position) async {
    if (!_direct) return _ordinary.seek(position);
    if (_releasedAt != null) {
      // The DAC was let go while idle: play reloads the song from here.
      _releasedAt = position;
      _positions.add(position);
      return;
    }
    final token = _token;
    try {
      await _channel.invokeMethod<void>('seek', {
        'position': position.inMilliseconds,
      });
    } on PlatformException catch (error) {
      if (_disposed || token != _token || !_direct) return;
      if (_hiResPcm && error.details == 'decode_failed') {
        throw _hiResFailure();
      }
      if (_hiResPcm && error.details == 'route_changed') {
        _pauseLostRoute(const UsbAudioStatus(reason: 'route_changed'));
      }
      rethrow;
    }
    if (!_disposed && token == _token && _direct) _positions.add(position);
  }

  @override
  Future<bool> setNextDeck(PlaybackDeck? next) async {
    // The forks chain their own players: Android with
    // MediaPlayer.setNextMediaPlayer, Darwin from the end notification.
    if (_direct || !_chainsPlayers) return false;
    final player = next is AudioplayersPlaybackDeck && !next._direct
        ? next._ordinary
        : null;
    if (next != null && player == null) return false;
    try {
      await _effects.invokeMethod<void>('setNextPlayer', {
        'playerId': _ordinary.playerId,
        'nextPlayerId': ?player?.playerId,
      });
      return player != null;
    } on PlatformException catch (error) {
      _log.w('Next player link unavailable: $error');
      return false;
    } on MissingPluginException {
      return false;
    }
  }

  @override
  Future<Duration?> getCurrentPosition() async {
    if (!_direct) return _ordinary.getCurrentPosition();
    if (_releasedAt case final released?) return released;
    final milliseconds = await _channel.invokeMethod<int>('position');
    return milliseconds == null ? null : Duration(milliseconds: milliseconds);
  }

  @override
  Future<Duration?> getDuration() =>
      _direct ? Future.value(_duration) : _ordinary.getDuration();

  @override
  Future<void> stop() async {
    _timer?.cancel();
    _cancelIdleRelease();
    _releasedAt = null;
    if (_direct || _preparing) {
      _releaseUsbVolume();
      _token = ++_nextToken;
      _preparing = false;
      try {
        await _channel.invokeMethod<void>('stop');
      } finally {
        directUsbHandover.release(this);
      }
      _setState(PlaybackDeckState.stopped);
      _direct = false;
      _volumeBlocked = false;
      usbAudioStatus.value = const UsbAudioStatus();
    }
    await _ordinary.stop();
  }

  @override
  Future<void> dispose() async {
    _equalizerDisposed = true;
    reportAppliedEqualizer(_ordinary.playerId, null);
    playbackEqualizer.removeListener(_equalizerChanged);
    playbackMixGainChanges.removeListener(_outputVolumeChanged);
    playbackSpatialAudio.removeListener(_spatialAudioChanged);
    playbackSpeed.removeListener(_speedChanged);
    playbackPitch.removeListener(_pitchChanged);
    playbackSongLevels.removeListener(_songLevelsChanged);
    playbackSongLevelsArmed.removeListener(_songLevelsChanged);
    playbackSongPartsModel.removeListener(_songLevelsChanged);
    _equalizerTimer?.cancel();
    reportEqualizerError(_ordinary.playerId, null);
    await stop();
    _disposed = true;
    await _nativeSubscription?.cancel();
    await _positionSubscription?.cancel();
    for (final subscription in _subscriptions) {
      await subscription.cancel();
    }
    await _ordinary.dispose();
    await _states.close();
    await _durations.close();
    await _positions.close();
    await _completions.close();
  }
}
