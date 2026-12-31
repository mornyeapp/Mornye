import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/services/music_playback_deck.dart';
import 'package:mornye/services/playback_deck.dart';
import 'package:mornye/services/usb_output.dart';

/// A [ValueNotifier] of the player as a provider.
NotifierProvider<_Mirror<T>, T> _mirror<T>(ValueNotifier<T> Function() of) =>
    NotifierProvider<_Mirror<T>, T>(() => _Mirror(of));

class _Mirror<T> extends Notifier<T> {
  _Mirror(this._of);

  final ValueNotifier<T> Function() _of;

  @override
  T build() {
    final source = _of();
    void changed() => state = source.value;
    source.addListener(changed);
    ref.onDispose(() => source.removeListener(changed));
    return source.value;
  }
}

/// How the last song left over USB or AAudio.
final usbStatusProvider = _mirror(() => usbAudioStatus);

/// The volume control of the DAC that Direct USB runs.
final usbVolumeProvider = _mirror(() => usbHardwareVolume);

/// Opening the output page only reads the choice. Android asks for USB
/// permission from an explicit tap or the ordinary playback flow.
final usbVolumeProfileProvider =
    AsyncNotifierProvider.autoDispose<
      UsbVolumeProfileController,
      UsbVolumeProfile?
    >(UsbVolumeProfileController.new);

class UsbVolumeProfileController extends AsyncNotifier<UsbVolumeProfile?> {
  @override
  Future<UsbVolumeProfile?> build() async {
    final (deviceId, token, software) = ref.watch(
      usbVolumeProvider.select(
        (value) => (value?.deviceId, value?.token, value?.software),
      ),
    );
    if (deviceId != null) {
      return UsbVolumeProfile(
        deviceId: deviceId,
        token: token,
        access: true,
        software: software == true,
      );
    }
    if (ref.watch(usbOutputProvider)?.connected != true) return null;
    return UsbVolumeProfile.read();
  }

  Future<void> setSavedLevel(int deviceId, double fraction) async {
    final profile = state.value;
    if (profile == null || profile.deviceId != deviceId || state.isLoading) {
      return;
    }
    try {
      final next = await profile.setSavedLevel(fraction);
      if (!ref.mounted || !identical(state.value, profile)) return;
      if (next?.savedLevel == null) {
        ref.invalidateSelf();
      } else {
        state = AsyncData(next);
      }
    } on Exception {
      if (ref.mounted && identical(state.value, profile)) ref.invalidateSelf();
      rethrow;
    }
  }
}

/// How the last song left on a computer that holds its output.
final exclusiveOutputStatusProvider = _mirror(() => playbackExclusiveStatus);

/// The USB output now, followed from the first time anything asks.
final usbOutputProvider = _mirror(() {
  watchUsbOutput();
  return usbOutput;
});

/// [songsLeaveUnchanged] for the settings and the DAC of this moment.
final songsUnchangedProvider = Provider<bool>((ref) {
  final output = ref.watch(usbOutputProvider);
  return ref.watch(
    settingsProvider.select((s) => songsLeaveUnchanged(s, output)),
  );
});
