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
