import 'package:mornye/models/settings.dart';

/// What songs play through. The settings keep it as switches from before it
/// was one choice, so saved ones and backups still mean the same.
enum PlaybackOutput {
  /// The system's own way, for every speaker and headphone.
  automatic,

  /// Android passes songs on to a USB DAC unchanged.
  usbDac,

  /// The app runs the USB DAC itself.
  usbDirect,

  /// The headphone jack of a hi-res player, over AAudio.
  hiResPlayer,

  /// A computer's output, held for the app alone.
  exclusive;

  /// The way out on Android. Two ways can be saved at once in an old backup;
  /// the direct one then plays.
  static PlaybackOutput onAndroid(AppSettings settings) => switch (settings) {
    _ when !settings.usbBitPerfect => automatic,
    _ when settings.usbDirect => usbDirect,
    _ when settings.dapExclusive => hiResPlayer,
    _ => usbDac,
  };

  static PlaybackOutput onComputer(AppSettings settings) =>
      settings.exclusiveOutput ? exclusive : automatic;

  /// Whether it needs a USB DAC.
  bool get isUsb => this == usbDac || this == usbDirect;
}
