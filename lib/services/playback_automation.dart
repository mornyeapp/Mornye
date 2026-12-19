// Device types are experimental in audio_session. Keep their interpretation
// here so platform route changes do not leak into transport or settings code.
// ignore_for_file: experimental_member_use

import 'package:audio_session/audio_session.dart';
import 'package:flutter/foundation.dart' show setEquals;
import 'package:mornye/services/autoplay_personalization.dart'
    show AutoplayOutput;

/// The kind of output music plays on. Another device playing comes first,
/// then a DAC the player holds, then the connected [devices] (null where
/// the platform cannot list them). Two possible routes leave it unknown.
AutoplayOutput playbackOutputKind({
  Set<AudioDevice>? devices,
  bool dac = false,
  bool elsewhere = false,
}) {
  if (elsewhere) return AutoplayOutput.remote;
  if (dac) return AutoplayOutput.dac;
  if (devices == null) return AutoplayOutput.unknown;
  final routes = <AutoplayOutput>{};
  var speaker = false;
  for (final device in devices) {
    if (!device.isOutput) continue;
    switch (device.type) {
      case AudioDeviceType.builtInSpeaker:
        speaker = true;
      // Call and system routes, never music's.
      case AudioDeviceType.builtInEarpiece ||
          AudioDeviceType.builtInSpeakerSafe ||
          AudioDeviceType.bluetoothSco ||
          AudioDeviceType.telephony ||
          AudioDeviceType.remoteSubmix ||
          AudioDeviceType.fm:
        break;
      case AudioDeviceType.wiredHeadset || AudioDeviceType.wiredHeadphones:
        routes.add(AutoplayOutput.wired);
      case AudioDeviceType.bluetoothA2dp ||
          AudioDeviceType.bluetoothLe ||
          AudioDeviceType.hearingAid:
        routes.add(AutoplayOutput.bluetooth);
      case AudioDeviceType.usbAudio:
        routes.add(AutoplayOutput.dac);
      case AudioDeviceType.carAudio:
        routes.add(AutoplayOutput.car);
      case AudioDeviceType.airPlay:
        routes.add(AutoplayOutput.remote);
      default:
        routes.add(AutoplayOutput.unknown);
    }
  }
  if (routes.length == 1) return routes.single;
  return routes.isEmpty && speaker
      ? AutoplayOutput.speaker
      : AutoplayOutput.unknown;
}

/// audio_session's output types in the native audio route's words
/// (`AudioRouteDevice.type`), in the order Android's audio policy picks a
/// media output: a hearing aid, then Bluetooth, then a wire, then the
/// speaker.
const _mediaOutputTypes = {
  AudioDeviceType.hearingAid: 'hearing_aid',
  AudioDeviceType.bluetoothA2dp: 'bluetooth',
  AudioDeviceType.bluetoothLe: 'bluetooth_le',
  AudioDeviceType.carAudio: 'car',
  AudioDeviceType.airPlay: 'airplay',
  AudioDeviceType.wiredHeadphones: 'wired_headphones',
  AudioDeviceType.wiredHeadset: 'wired_headset',
  AudioDeviceType.lineAnalog: 'line',
  AudioDeviceType.lineDigital: 'line',
  AudioDeviceType.auxLine: 'line',
  AudioDeviceType.usbAudio: 'usb',
  AudioDeviceType.hdmi: 'hdmi',
  AudioDeviceType.hdmiArc: 'hdmi',
  AudioDeviceType.dock: 'dock',
  AudioDeviceType.builtInSpeaker: 'speaker',
};

/// The output music most likely plays on among the connected [devices], in
/// the native route's words, for Android before 13, which lists them
/// without saying which one is used. Null without any known output.
({String type, String name})? likelyMediaOutput(Iterable<AudioDevice> devices) {
  final ranks = _mediaOutputTypes.keys.toList();
  AudioDevice? best;
  var bestRank = ranks.length;
  for (final device in devices) {
    if (!device.isOutput) continue;
    final rank = ranks.indexOf(device.type);
    if (rank < 0 || rank >= bestRank) continue;
    bestRank = rank;
    best = device;
  }
  if (best == null) return null;
  return (type: _mediaOutputTypes[best.type]!, name: best.name.trim());
}

/// The name of the wireless device among [devices] that music plays on, as
/// its owner named it: Bluetooth or AirPlay. Null on this device's own
/// speaker, on a wire, and for a device without a name.
String? wirelessOutputName(Set<AudioDevice> devices) {
  for (final device in devices) {
    if (!device.isOutput) continue;
    switch (device.type) {
      case AudioDeviceType.bluetoothA2dp ||
          AudioDeviceType.bluetoothLe ||
          AudioDeviceType.hearingAid ||
          AudioDeviceType.airPlay:
        final name = device.name.trim();
        if (name.isNotEmpty) return name;
      default:
        break;
    }
  }
  return null;
}

/// [wirelessOutputName] of the audio session's devices, now and after every
/// change. Ends without a value where the platform cannot list them.
Stream<String?> wirelessOutputNames() async* {
  try {
    final session = await AudioSession.instance;
    yield wirelessOutputName(await session.getDevices());
    yield* session.devicesStream.map(wirelessOutputName);
  } on Object {
    return;
  }
}

/// How long a pause from a lost headphone or Bluetooth route stays resumable
/// when an output connects again. Long enough for a car or a charging case,
/// short enough that music does not start hours later.
const noisyPauseResumeWindow = Duration(minutes: 30);

/// Whether a connection at [now] resumes the route-loss pause made at
/// [pausedAt]. A clock that went back counts as too old.
bool resumesNoisyPause(
  DateTime? pausedAt,
  DateTime now, {
  Duration window = noisyPauseResumeWindow,
}) {
  if (pausedAt == null) return false;
  final elapsed = now.difference(pausedAt);
  return !elapsed.isNegative && elapsed <= window;
}

/// Serializes automatic transport requests and remembers who paused playback.
/// A volume change must never undo an explicit pause or a lost output route.
class PlaybackAutomation {
  PlaybackAutomation({
    required bool Function() isPlaying,
    required bool Function() canResume,
    required Future<void> Function() pause,
    required Future<void> Function() play,
    required void Function(Object) onError,
    void Function()? onMutedPause,
    bool Function()? usbHandover,
    void Function(String message)? log,
    DateTime Function()? now,
  }) : _isPlaying = isPlaying,
       _canResume = canResume,
       _pause = pause,
       _play = play,
       _onError = onError,
       _onMutedPause = onMutedPause,
       _usbHandover = usbHandover ?? _never,
       _log = log,
       _now = now ?? DateTime.now;

  static bool _never() => false;

  final bool Function() _isPlaying;
  final bool Function() _canResume;
  final Future<void> Function() _pause;
  final Future<void> Function() _play;
  final void Function(Object) _onError;
  final void Function()? _onMutedPause;

  /// Whether the player's own Direct USB output is taking or handing back
  /// a DAC, so a USB output leaving or arriving is not a plug.
  final bool Function() _usbHandover;
  final void Function(String message)? _log;
  final DateTime Function() _now;
  bool _pauseOnMute = false;
  bool _playOnHeadphonesConnected = false;
  bool _resumeAfterNoisyPause = false;
  bool? _muted;
  bool _pausedByMute = false;
  bool _allowMutedPlayback = false;
  bool _disposed = false;
  int _intentRevision = 0;
  Set<String>? _headphones;
  Set<String> _usbOutputs = const {};

  /// When playing music was paused because its output route went away.
  /// Kept in memory only, so a pause from before the app was killed is
  /// never resumed.
  DateTime? _noisyPauseAt;
  Future<void> _tail = Future<void>.value();

  bool get blocksPlayback =>
      _pauseOnMute && _muted != false && !_allowMutedPlayback;

  bool get _watchesDevices =>
      _playOnHeadphonesConnected || _resumeAfterNoisyPause;

  Future<void> configure({
    required bool pauseOnMute,
    required bool playOnHeadphonesConnected,
    bool resumeAfterNoisyPause = false,
  }) {
    if (_pauseOnMute == pauseOnMute &&
        _playOnHeadphonesConnected == playOnHeadphonesConnected &&
        _resumeAfterNoisyPause == resumeAfterNoisyPause) {
      return _tail;
    }
    final watchedDevices = _watchesDevices;
    cancelPendingActions();
    if (_pauseOnMute != pauseOnMute) {
      _muted = null;
      _allowMutedPlayback = false;
    }
    _pauseOnMute = pauseOnMute;
    _playOnHeadphonesConnected = playOnHeadphonesConnected;
    _resumeAfterNoisyPause = resumeAfterNoisyPause;
    if (watchedDevices != _watchesDevices) _headphones = null;
    return _enqueue(_applyVolume);
  }

  /// Any explicit transport change, track change or other pause supersedes
  /// automatic work, including a resumable route-loss pause.
  void cancelPendingActions() {
    _cancelQueued();
    _noisyPauseAt = null;
  }

  void _cancelQueued() {
    _intentRevision++;
    _pausedByMute = false;
  }

  /// Playing music was paused because headphones or a Bluetooth output went
  /// away. Call after the pause request supersedes pending actions.
  void noisyPause() => _noisyPauseAt = _now();

  /// A second, explicit Play accepts silent playback until volume is raised.
  /// Keep this choice across source reloads and duplicate zero-volume events.
  void manualPlaybackRequested() {
    if (_pausedByMute && _muted == true) _allowMutedPlayback = true;
    cancelPendingActions();
  }

  Future<void> volumeChanged(double volume) {
    if (!volume.isFinite) return _tail;
    _muted = volume <= 0;
    if (!_muted!) _allowMutedPlayback = false;
    return _enqueue(_applyVolume);
  }

  Future<void> playbackStarted() => _enqueue(_applyVolume);

  Future<void> _applyVolume() async {
    if (!_pauseOnMute) return;
    if (_muted == true && !_allowMutedPlayback) {
      if (_isPlaying() && _canResume()) {
        _pausedByMute = true;
        _log?.call('Automatic pause: media volume muted');
        await _pause();
        if (_pausedByMute && _muted == true && !_allowMutedPlayback) {
          _onMutedPause?.call();
        }
      }
    } else if (_muted == false && _pausedByMute) {
      _pausedByMute = false;
      if (!_isPlaying() && _canResume()) {
        _log?.call('Automatic play: media volume raised after a mute pause');
        await _play();
      }
    }
  }

  Future<void> devicesChanged(Set<AudioDevice> devices) {
    final outputs = devices.where(_isHeadphoneOutput).toList();
    final headphones = {for (final device in outputs) device.id};
    final usbOutputs = {
      for (final device in outputs)
        if (device.type == AudioDeviceType.usbAudio) device.id,
    };
    final previous = _headphones;
    final previousUsb = _usbOutputs;
    _headphones = headphones;
    _usbOutputs = usbOutputs;
    // The initial device inventory is not a connection gesture.
    if (previous == null || !_watchesDevices) return _tail;
    var before = previous;
    var after = headphones;
    if ((previousUsb.isNotEmpty || usbOutputs.isNotEmpty) && _usbHandover()) {
      // The DAC counts as connected on both sides while Direct USB moves it.
      const heldDac = '\u0000direct-usb';
      before = {...previous.difference(previousUsb), heldDac};
      after = {...headphones.difference(usbOutputs), heldDac};
      if (!setEquals(previousUsb, usbOutputs)) {
        _log?.call(
          'USB output change ignored: Direct USB takes or hands back the DAC',
        );
      }
    }
    if (before.isNotEmpty && after.isEmpty) {
      if (!_playOnHeadphonesConnected) return _tail;
      // The route-loss pause stays resumable; this pause is the same one.
      _cancelQueued();
      return _enqueue(() async {
        if (!_isPlaying()) return;
        _log?.call('Automatic pause: headphones disconnected');
        await _pause();
      });
    }
    final added = after.difference(before);
    if (added.isEmpty) return _tail;
    final types = {
      for (final device in outputs)
        if (added.contains(device.id)) device.type.name,
    }.join(', ');
    return _enqueue(() async {
      final resumesNoisy =
          _resumeAfterNoisyPause && resumesNoisyPause(_noisyPauseAt, _now());
      _noisyPauseAt = null;
      if ((_playOnHeadphonesConnected || resumesNoisy) &&
          !blocksPlayback &&
          !_isPlaying() &&
          _canResume()) {
        _log?.call(
          _playOnHeadphonesConnected
              ? 'Automatic play: headphones connected ($types)'
              : 'Automatic play: output back after a route-loss pause '
                    '($types)',
        );
        await _play();
      }
    });
  }

  static bool _isHeadphoneOutput(AudioDevice device) =>
      device.isOutput &&
      const {
        AudioDeviceType.wiredHeadset,
        AudioDeviceType.wiredHeadphones,
        AudioDeviceType.usbAudio,
        AudioDeviceType.bluetoothA2dp,
        AudioDeviceType.bluetoothLe,
        AudioDeviceType.hearingAid,
      }.contains(device.type);

  Future<void> _enqueue(Future<void> Function() action) {
    final revision = _intentRevision;
    _tail = _tail.then((_) async {
      if (_disposed || revision != _intentRevision) return;
      try {
        await action();
      } catch (error) {
        _pausedByMute = false;
        _onError(error);
      }
    });
    return _tail;
  }

  Future<void> dispose() async {
    _disposed = true;
    cancelPendingActions();
    await _tail;
  }
}
