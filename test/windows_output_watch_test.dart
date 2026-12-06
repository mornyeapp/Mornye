import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/services/playback_deck.dart';
import 'package:mornye/services/windows_media_playback_deck.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const channel = MethodChannel('com.zarz.mornye/windows_media_player');

  test('follows the default output and its volume', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    addTearDown(() {
      debugDefaultTargetPlatformOverride = null;
      messenger.setMockMethodCallHandler(channel, null);
      playbackOutputDevice.value = '';
      playbackSoftwareOutputGain.value = 1;
    });
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'getOutputDevice') {
        return <String, Object?>{
          'deviceId': 'speakers',
          'volumeDb': -6.0206,
          'muted': false,
          'hardwareVolume': false,
        };
      }
      return null;
    });

    watchWindowsOutputDevice();
    await pumpEventQueue();
    expect(playbackOutputDevice.value, 'speakers');
    expect(playbackSoftwareOutputGain.value, closeTo(0.5, 0.001));
    expect(await playbackOutputDeviceQuery(), 'speakers');

    Future<void> send(String method, Map<String, Object?> arguments) =>
        messenger.handlePlatformMessage(
          channel.name,
          const StandardMethodCodec().encodeMethodCall(
            MethodCall(method, {'deviceId': 'speakers', ...arguments}),
          ),
          (_) {},
        );

    await send('outputVolume', {
      'volumeDb': -20.0,
      'muted': false,
      'hardwareVolume': false,
    });
    expect(playbackSoftwareOutputGain.value, closeTo(0.1, 0.001));

    await send('outputVolume', {
      'volumeDb': -20.0,
      'muted': true,
      'hardwareVolume': false,
    });
    expect(playbackSoftwareOutputGain.value, 0);

    // A hardware volume may lower an exclusive stream as well (a headphone
    // jack) or not at all (some laptop speakers), so half its level in
    // decibels applies there: never silent where the device lowers it too.
    await send('outputVolume', {
      'volumeDb': -20.0,
      'volumeScalar': 0.3,
      'muted': false,
      'hardwareVolume': true,
    });
    expect(playbackSoftwareOutputGain.value, closeTo(0.3162, 0.001));

    await send('outputVolume', {
      'volumeDb': 0.0,
      'volumeScalar': 1.0,
      'muted': false,
      'hardwareVolume': true,
    });
    expect(playbackSoftwareOutputGain.value, 1);

    // At 0 % the output is silent, whatever level the device keeps for it.
    await send('outputVolume', {
      'volumeDb': -65.25,
      'volumeScalar': 0.0,
      'muted': false,
      'hardwareVolume': true,
    });
    expect(playbackSoftwareOutputGain.value, 0);

    await send('outputChanged', {'deviceId': 'bluetooth'});
    expect(playbackOutputDevice.value, 'bluetooth');
    expect(playbackSoftwareOutputGain.value, isNull);
    await send('outputVolume', {'deviceId': 'speakers', 'volumeDb': 0.0});
    expect(playbackSoftwareOutputGain.value, isNull);
    await send('outputVolume', {'deviceId': 'bluetooth', 'volumeDb': -6.0206});
    expect(playbackSoftwareOutputGain.value, closeTo(0.5, 0.001));
    await send('outputChanged', {'deviceId': 'usb', 'volumeDb': -20.0});
    expect(playbackSoftwareOutputGain.value, closeTo(0.1, 0.001));
  });
}
