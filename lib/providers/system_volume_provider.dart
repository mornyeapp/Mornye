import 'dart:async';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mornye/providers/music_player_provider.dart';
import 'package:mornye/services/audio_route_info.dart';
import 'package:mornye/services/music_playback_deck.dart';
import 'package:mornye/services/playback_deck.dart';
import 'package:mornye/services/playback_output_volume.dart';
import 'package:mornye/services/cast_output.dart';
import 'package:mornye/services/remote_playback.dart';
import 'package:mornye/services/system_volume_service.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:volume_controller/volume_controller.dart';

final usbVolumeProvider = StreamProvider.autoDispose<UsbVolumeState?>((ref) {
  final events = StreamController<UsbVolumeState?>();
  void changed() => events.add(usbHardwareVolume.value);
  usbHardwareVolume.addListener(changed);
  changed();
  ref.onDispose(() {
    usbHardwareVolume.removeListener(changed);
    unawaited(events.close());
  });
  return events.stream;
});

bool get fineVolumeAvailable => Platform.isAndroid || Platform.isIOS;

bool get useFineVolume =>
    FinePlayerVolume.instance.value != null &&
    !CastOutput.instance.connected &&
    usbHardwareVolume.value == null &&
    !const {
      'ready',
      'active',
      'volume_unavailable',
      'preparing',
    }.contains(usbAudioStatus.value.reason);

final fineVolumeProvider = StreamProvider.autoDispose<int?>((ref) {
  final control = FinePlayerVolume.instance;
  if (fineVolumeAvailable) unawaited(control.restore());
  return Stream<int?>.multi((listener) {
    void changed() => listener.add(useFineVolume ? control.value : null);
    control.addListener(changed);
    usbAudioStatus.addListener(changed);
    usbHardwareVolume.addListener(changed);
    CastOutput.instance.addListener(changed);
    changed();
    listener.onCancel = () {
      control.removeListener(changed);
      usbAudioStatus.removeListener(changed);
      usbHardwareVolume.removeListener(changed);
      CastOutput.instance.removeListener(changed);
    };
  });
});

/// A single shared subscription for the visible player, including hardware
/// volume-button changes. This controls system volume, not ReplayGain gain.
/// Desktop controls the in-app output gain of every deck instead.
final systemVolumeProvider = StreamProvider.autoDispose<double>(
  (ref) => SystemVolumeService.instance.changes,
);

final systemVolumeWriterProvider = Provider<Future<void> Function(double)>((
  ref,
) {
  return (value) {
    if (isDesktopPlatform) {
      playbackOutputVolume.value = value.clamp(0, 1).toDouble();
      return Future.value();
    }
    if (usbHardwareVolume.value != null) return setUsbHardwareVolume(value);
    if (Platform.isAndroid) return setAndroidMusicVolume(value);
    final volume = VolumeController.instance;
    volume.showSystemUI = false;
    return volume.setVolume(value.clamp(0, 1));
  };
});

/// The volume the computer's speaker button, wheel and keys change, as its
/// slider does: a paired device's while that plays in this one's place,
/// else the app's own.
class DesktopVolume {
  DesktopVolume(this._ref, this.remote);

  final Ref _ref;
  final RemotePlayback? remote;

  /// Asked of [remote] and not reported back yet, so quick steps add up.
  double? _asked;

  double? get level => remote == null
      ? playbackOutputVolume.value
      : _asked ?? _ref.read(activeRemoteVolumeProvider).value;

  Future<void> set(double value) {
    final remote = this.remote;
    if (remote == null) return _ref.read(systemVolumeWriterProvider)(value);
    return remote.setVolume(_asked = value);
  }
}

final desktopVolumeProvider = Provider<DesktopVolume>((ref) {
  final remote = ref.watch(soundsBesideRemoteProvider)
      ? null
      : ref.watch(activeRemotePlaybackProvider);
  final volume = DesktopVolume(ref, remote);
  if (remote != null) {
    ref.listen(activeRemoteVolumeProvider, (_, _) => volume._asked = null);
  }
  return volume;
});
