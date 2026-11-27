import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/services/playback_deck.dart';
import 'package:mornye/services/windows_media_playback_deck.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const channel = MethodChannel('com.zarz.mornye/windows_media_player');

  test('follows the default output and its software volume', () async {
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
            MethodCall(method, arguments),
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

    // A device that sets its volume itself needs nothing from Mornye.
    await send('outputVolume', {
      'volumeDb': -20.0,
      'muted': false,
      'hardwareVolume': true,
    });
    expect(playbackSoftwareOutputGain.value, 1);

    await send('outputChanged', {'deviceId': 'bluetooth'});
    expect(playbackOutputDevice.value, 'bluetooth');
  });
}
