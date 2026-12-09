import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/models/settings.dart';
import 'package:mornye/services/windows_media_playback_deck.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('Dolby loudness plays like other music by default and remembers '
      'home theater', () {
    expect(const AppSettings().windowsDolbyLoudness, 'match');
    final saved = const AppSettings().copyWith(
      windowsDolbyLoudness: 'homeTheater',
    );
    expect(
      AppSettings.fromJson(saved.toJson()).windowsDolbyLoudness,
      'homeTheater',
    );
    expect(AppSettings.fromJson(const {}).windowsDolbyLoudness, 'match');
  });

  test('Windows tells for each format whether Mornye sets its level', () async {
    const channel = MethodChannel('com.zarz.mornye/windows_media_player');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(
      channel,
      (call) async => {
        'available': true,
        'dolbyDigitalPlus': true,
        'ac4': true,
        'spatialSound': false,
        'dolbyDigitalPlusLoudness': false,
        'ac4Loudness': true,
      },
    );
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));

    final support = (await windowsDolbySupport())!;
    expect(support.levelled(DolbyCodec.eac3), isFalse);
    expect(support.levelled(DolbyCodec.ac4), isTrue);
    expect(support.loudness, isTrue);
    expect(
      const WindowsDolbySupport(
        dolbyDigitalPlus: true,
        ac4: false,
        spatialSound: true,
        ac4Loudness: true,
      ).levelled(DolbyCodec.ac4),
      isFalse,
    );
  });

  test('a Dolby loudness change reaches Windows', () async {
    const channel = MethodChannel('com.zarz.mornye/windows_media_player');
    final calls = <MethodCall>[];
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
      return null;
    });
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    addTearDown(() {
      debugDefaultTargetPlatformOverride = null;
      messenger.setMockMethodCallHandler(channel, null);
      playbackWindowsDolbyLoudness.value = 'match';
    });

    playbackWindowsDolbyLoudness.value = 'homeTheater';
    await Future<void>.delayed(Duration.zero);

    expect(calls.single.method, 'setLoudness');
    expect(calls.single.arguments, {'loudness': 'homeTheater'});
  });
}
