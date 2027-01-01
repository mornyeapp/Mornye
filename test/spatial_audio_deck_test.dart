import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/services/music_playback_deck.dart';
import 'package:mornye/services/playback_deck.dart';

/// The audioplayers deck sends the Spatial audio setting to both forks
/// (Android's MediaPlayer wrapper and the Darwin AVPlayer wrapper).
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  final calls = <MethodCall>[];
  Future<void> Function()? nextSpatialWrite;

  List<String> methods() => [for (final call in calls) call.method];
  List<Object?> spatial() => [
    for (final call in calls)
      if (call.method == 'setSpatialAudio') call.arguments,
  ];

  setUp(() {
    calls.clear();
    nextSpatialWrite = null;
    for (final name in [
      'xyz.luan/audioplayers.global',
      'xyz.luan/audioplayers.global/events',
    ]) {
      messenger.setMockMethodCallHandler(
        MethodChannel(name),
        (_) async => null,
      );
    }
    messenger.setMockMethodCallHandler(
      const MethodChannel('xyz.luan/audioplayers'),
      (call) async {
        calls.add(call);
        final args = call.arguments as Map<Object?, Object?>;
        final id = args['playerId']! as String;
        if (call.method == 'create') {
          messenger.setMockMethodCallHandler(
            MethodChannel('xyz.luan/audioplayers/events/$id'),
            (_) async => null,
          );
        } else if (call.method == 'setSpatialAudio') {
          final write = nextSpatialWrite;
          nextSpatialWrite = null;
          await write?.call();
        } else if (call.method == 'setSourceUrl') {
          unawaited(
            messenger.handlePlatformMessage(
              'xyz.luan/audioplayers/events/$id',
              const StandardMethodCodec().encodeSuccessEnvelope({
                'event': 'audio.onPrepared',
                'value': true,
              }),
              (_) {},
            ),
          );
        } else if (call.method == 'getDuration') {
          return 60000;
        }
        return null;
      },
    );
  });

  tearDown(() => playbackSpatialAudio.value = true);

  test('the default sends nothing', () async {
    final deck = AudioplayersPlaybackDeck(
      playerId: 'spatial-default',
      spatialAudioAvailable: true,
    );
    await deck.setFileSource('/song.flac');
    expect(methods(), isNot(contains('setSpatialAudio')));
    await deck.dispose();
  });

  test('off reaches the player before the source it applies to', () async {
    playbackSpatialAudio.value = false;
    final deck = AudioplayersPlaybackDeck(
      playerId: 'spatial-off',
      spatialAudioAvailable: true,
    );
    await deck.setFileSource('/song.flac');
    expect(spatial(), [
      {'playerId': 'spatial-off', 'enabled': false},
    ]);
    expect(
      methods().indexOf('setSpatialAudio'),
      lessThan(methods().indexOf('setSourceUrl')),
    );
    // The next song needs nothing new.
    await deck.setFileSource('/next.flac');
    expect(spatial(), hasLength(1));
    await deck.dispose();
  });

  test('a change is sent at once, for each value', () async {
    final deck = AudioplayersPlaybackDeck(
      playerId: 'spatial-live',
      spatialAudioAvailable: true,
    );
    await deck.setFileSource('/song.flac');
    playbackSpatialAudio.value = false;
    await Future<void>.delayed(const Duration(milliseconds: 20));
    playbackSpatialAudio.value = true;
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(spatial(), [
      {'playerId': 'spatial-live', 'enabled': false},
      {'playerId': 'spatial-live', 'enabled': true},
    ]);
    await deck.dispose();
    playbackSpatialAudio.value = false;
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(spatial(), hasLength(2));
  });

  test('a failed write retries on the next source until confirmed', () async {
    playbackSpatialAudio.value = false;
    nextSpatialWrite = () async => throw PlatformException(code: 'failed');
    final deck = AudioplayersPlaybackDeck(
      playerId: 'spatial-retry',
      spatialAudioAvailable: true,
    );
    addTearDown(deck.dispose);
    await deck.setFileSource('/first.flac');
    await deck.setFileSource('/second.flac');
    await deck.setFileSource('/third.flac');
    expect(spatial(), [
      {'playerId': 'spatial-retry', 'enabled': false},
      {'playerId': 'spatial-retry', 'enabled': false},
    ]);
  });

  test('a timeout leaves the same preference eligible for retry', () async {
    playbackSpatialAudio.value = false;
    final pending = Completer<void>();
    nextSpatialWrite = () => pending.future;
    final deck = AudioplayersPlaybackDeck(
      playerId: 'spatial-timeout',
      spatialAudioAvailable: true,
    );
    addTearDown(deck.dispose);
    await deck.setFileSource('/first.flac');
    await deck.setFileSource('/second.flac');
    pending.complete();
    expect(spatial(), hasLength(2));
  });

  test('an uncertain write cannot suppress a return to the default', () async {
    final deck = AudioplayersPlaybackDeck(
      playerId: 'spatial-rapid',
      spatialAudioAvailable: true,
    );
    addTearDown(deck.dispose);
    await deck.setFileSource('/first.flac');
    final started = Completer<void>();
    final pending = Completer<void>();
    nextSpatialWrite = () {
      started.complete();
      return pending.future;
    };
    playbackSpatialAudio.value = false;
    await started.future;
    playbackSpatialAudio.value = true;
    playbackSpatialAudio.value = false;
    playbackSpatialAudio.value = true;
    pending.completeError(PlatformException(code: 'failed'));
    await deck.setFileSource('/second.flac');
    expect(spatial(), [
      {'playerId': 'spatial-rapid', 'enabled': false},
      {'playerId': 'spatial-rapid', 'enabled': true},
    ]);
  });

  test('each new player receives the disabled preference', () async {
    playbackSpatialAudio.value = false;
    for (final id in ['first', 'replacement']) {
      final deck = AudioplayersPlaybackDeck(
        playerId: id,
        spatialAudioAvailable: true,
      );
      await deck.setFileSource('/song.flac');
      await deck.dispose();
    }
    expect(spatial(), [
      {'playerId': 'first', 'enabled': false},
      {'playerId': 'replacement', 'enabled': false},
    ]);
  });

  test('a platform without the fork method sends nothing', () async {
    playbackSpatialAudio.value = false;
    final deck = AudioplayersPlaybackDeck(
      playerId: 'spatial-none',
      spatialAudioAvailable: false,
    );
    await deck.setFileSource('/song.flac');
    expect(methods(), isNot(contains('setSpatialAudio')));
    await deck.dispose();
  });
}
