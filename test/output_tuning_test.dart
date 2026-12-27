import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/models/output_tuning.dart';
import 'package:mornye/models/playback_output.dart';
import 'package:mornye/models/settings.dart';
import 'package:mornye/services/media_kit_playback_deck.dart';
import 'package:mornye/services/usb_output.dart';

void main() {
  test('nothing is set by hand by default, also in older settings', () {
    expect(const AppSettings().outputTuning, const OutputTuning());
    expect(AppSettings.fromJson(const {}).outputTuning, const OutputTuning());
    expect(mpvOutputOptions(const OutputTuning()), isEmpty);
  });

  test('every value comes back from the saved settings', () {
    const tuning = OutputTuning(
      trackFormat: OutputSampleFormat.float32,
      trackBufferMs: 500,
      usbBits: 32,
      usbBufferMs: 1000,
      usbQueueMs: 5000,
      usbTransferMs: 64,
      usbGentleFilter: true,
      aaudioSharing: AAudioSharing.shared,
      aaudioPerformance: AAudioPerformance.powerSaving,
      aaudioFormat: OutputSampleFormat.pcm24,
      aaudioBursts: 4,
      computerFormat: OutputSampleFormat.pcm32,
      computerRate: 96000,
      computerBufferMs: 400,
      computerDeviceBufferMs: 20,
      computerFilterTaps: 32,
    );
    final settings = const AppSettings().copyWith(outputTuning: tuning);
    expect(AppSettings.fromJson(settings.toJson()).outputTuning, tuning);
  });

  test('a saved value this version does not know becomes automatic', () {
    final tuning = OutputTuning.fromJson(const {
      'aaudioFormat': 'pcm64',
      'aaudioSharing': 7,
      'usbBufferMs': 'long',
      'usbBits': 24,
    });
    expect(tuning, const OutputTuning(usbBits: 24));
    expect(OutputTuning.fromJson('broken'), const OutputTuning());
  });

  group('for mpv', () {
    tearDown(() => debugDefaultTargetPlatformOverride = null);

    test('the values are in its own units', () {
      debugDefaultTargetPlatformOverride = TargetPlatform.macOS;
      expect(
        mpvOutputOptions(
          const OutputTuning(
            computerFormat: OutputSampleFormat.pcm32,
            computerRate: 96000,
            computerBufferMs: 50,
            computerFilterTaps: 24,
            // macOS has no buffer of the device to ask for.
            computerDeviceBufferMs: 10,
          ),
        ),
        {
          'audio-format': 's32',
          'audio-samplerate': '96000',
          'audio-buffer': '0.05',
          'audio-resample-filter-size': '24',
        },
      );
    });

    test('the device buffer goes to the driver of the computer', () {
      const tuning = OutputTuning(computerDeviceBufferMs: 10);
      debugDefaultTargetPlatformOverride = TargetPlatform.windows;
      expect(mpvOutputOptions(tuning), {'wasapi-exclusive-buffer': '10000'});
      debugDefaultTargetPlatformOverride = TargetPlatform.linux;
      expect(mpvOutputOptions(tuning), {'alsa-buffer-time': '10000'});
    });
  });

  test('the switches of older versions still name the way out', () {
    PlaybackOutput way({
      bool usb = true,
      bool direct = false,
      bool dap = false,
    }) => PlaybackOutput.onAndroid(
      AppSettings(usbBitPerfect: usb, usbDirect: direct, dapExclusive: dap),
    );
    expect(way(usb: false), PlaybackOutput.automatic);
    // What hung on the switch meant nothing without it.
    expect(way(usb: false, direct: true, dap: true), PlaybackOutput.automatic);
    expect(way(), PlaybackOutput.usbDac);
    expect(way(direct: true), PlaybackOutput.usbDirect);
    expect(way(dap: true), PlaybackOutput.hiResPlayer);
    expect(way(direct: true, dap: true), PlaybackOutput.usbDirect);
  });

  test('songs count as unchanged unless their DAC is known to be away', () {
    const dac = AppSettings(usbBitPerfect: true);
    const player = AppSettings(usbBitPerfect: true, dapExclusive: true);
    const away = UsbOutput(connected: false);
    const there = UsbOutput(connected: true, name: 'Example DAC');
    expect(songsLeaveUnchanged(const AppSettings(), there), isFalse);
    expect(songsLeaveUnchanged(dac, there), isTrue);
    expect(songsLeaveUnchanged(dac, null), isTrue);
    expect(songsLeaveUnchanged(dac, away), isFalse);
    // A hi-res player has its own jack.
    expect(songsLeaveUnchanged(player, away), isTrue);
  });
}
