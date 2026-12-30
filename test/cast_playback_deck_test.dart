import 'dart:async';

import 'package:audio_service/audio_service.dart';
// ignore: depend_on_referenced_packages
import 'package:fake_async/fake_async.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/services/cast_output.dart';
import 'package:mornye/services/cast_playback_deck.dart';
import 'package:mornye/services/playback_deck.dart';

/// A receiver that takes the audio's address and then says nothing.
class _StuckLoadTransport implements CastTransport {
  final sent = StreamController<Object?>.broadcast(sync: true);

  @override
  Future<Object?> invoke(String method, [Map<String, Object?>? arguments]) =>
      switch (method) {
        'load' => Completer<Object?>().future,
        'register' => Future.value({'url': 'http://192.0.2.2:4000/media/1'}),
        _ => Future.value(),
      };

  @override
  Stream<Object?> events() => sent.stream;

  Future<void> close() => sent.close();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('cast-test');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  late CastOutput output;
  late CastPlaybackDeck deck;
  late StreamController<Object?> events;
  late List<MethodCall> calls;
  late Map<Object?, Object?> load;
  late List<Map<Object?, Object?>> registered;
  Completer<void>? pendingLoad;

  setUp(() async {
    events = StreamController<Object?>.broadcast(sync: true);
    calls = [];
    registered = [];
    pendingLoad = null;
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
      switch (call.method) {
        case 'state':
          return {'connected': false};
        case 'register':
          registered.add(call.arguments as Map<Object?, Object?>);
          return {'url': 'http://192.0.2.2:4000/media/${registered.length}'};
        case 'load':
          load = call.arguments as Map<Object?, Object?>;
          await pendingLoad?.future;
      }
      return null;
    });
    output = CastOutput(channel: channel, events: events.stream);
    await output.initialize();
    events.add({'connected': true, 'deviceId': 'tv', 'host': '192.0.2.10'});
    deck = CastPlaybackDeck(
      output: output,
      metadata: () => MediaItem(
        id: 'song',
        title: 'A song',
        artist: 'An artist',
        duration: const Duration(minutes: 3),
        artUri: Uri.file('/private/covers/song.jpg'),
        extras: const {'format': 'flac'},
      ),
    );
  });
  tearDown(() async {
    await deck.dispose();
    output.dispose();
    await events.close();
    messenger.setMockMethodCallHandler(channel, null);
  });

  test(
    'uses an audio MIME type and original metadata, and controls the receiver',
    () async {
      await deck.setFileSource('/private/music/song.flac');
      expect(load['mime'], 'audio/flac');
      expect(load['title'], 'A song');
      expect(load['artist'], 'An artist');
      expect(load['duration'], 180000);
      // Paths stay on the phone: the receiver gets server URLs only.
      expect(load['url'], 'http://192.0.2.2:4000/media/1');
      expect(load['artwork'], 'http://192.0.2.2:4000/media/2');
      expect(registered, [
        {'source': '/private/music/song.flac', 'mime': 'audio/flac'},
        {'source': '/private/covers/song.jpg', 'mime': 'image/jpeg'},
      ]);
      final serve = calls.firstWhere((call) => call.method == 'serve');
      expect(serve.arguments, {'host': '192.0.2.10'});
      expect(
        calls.map((c) => c.method),
        containsAllInOrder(['serve', 'clearMedia', 'register', 'load']),
      );
      await deck.seek(const Duration(seconds: 12));
      await deck.resume();
      // The handler cancels preparation before every pause, including loaded sources.
      await deck.cancelPreparation();
      await deck.pause();
      expect(
        calls.map((c) => c.method),
        containsAllInOrder(['load', 'seek', 'play', 'pause']),
      );
      expect(deck.state, PlaybackDeckState.paused);
    },
  );

  test(
    'only current media status can complete a track, and completion is emitted once',
    () async {
      var completed = 0;
      final subscription = deck.onPlayerComplete.listen((_) => completed++);
      addTearDown(subscription.cancel);
      await deck.setFileSource('/song.flac');
      await deck.resume();
      events.add({'token': -1, 'finished': true});
      expect(completed, 0);
      events.add({'token': load['token'], 'state': 2, 'position': 17000});
      expect(await deck.getCurrentPosition(), const Duration(seconds: 17));
      events.add({'token': load['token'], 'finished': true});
      events.add({'token': load['token'], 'finished': true});
      expect(completed, 1);
    },
  );

  test('a receiver idle without finishing shows as paused', () async {
    var completed = 0;
    final subscription = deck.onPlayerComplete.listen((_) => completed++);
    addTearDown(subscription.cancel);
    await deck.setFileSource('/song.flac');
    await deck.resume();
    events.add({'token': load['token'], 'state': 4});
    expect(deck.state, PlaybackDeckState.playing, reason: 'still buffering');
    // Stopped on the TV's own remote mid-song.
    events.add({'token': load['token'], 'state': 1, 'position': 42000});
    expect(deck.state, PlaybackDeckState.paused);
    expect(completed, 0);
    await deck.resume();
    expect(deck.state, PlaybackDeckState.playing);
    expect(calls.where((call) => call.method == 'play'), hasLength(2));
  });

  test('the next song loads after the TV finished one', () async {
    // A receiver that finished has no media session left to stop or pause.
    var idle = false;
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
      if (idle && const {'stop', 'pause'}.contains(call.method)) {
        throw PlatformException(code: 'CAST_TRANSPORT');
      }
      if (call.method == 'register') return {'url': 'http://192.0.2.2/m/1'};
      if (call.method == 'load') {
        load = call.arguments as Map<Object?, Object?>;
        idle = false;
      }
      return null;
    });
    await deck.setFileSource('/first.flac');
    await deck.resume();
    idle = true;
    events.add({
      'connected': true,
      'deviceId': 'tv',
      'host': '192.0.2.10',
      'token': load['token'],
      'state': 1,
      'finished': true,
    });
    expect(deck.state, PlaybackDeckState.completed);
    expect(output.connected, isTrue);

    // The player retires the old song before it loads the next one.
    await deck.pause();
    await deck.stop();
    expect(calls.map((call) => call.method), isNot(contains('stop')));
    expect(calls.map((call) => call.method), isNot(contains('pause')));
    await deck.setFileSource('/second.flac');
    await deck.resume();
    expect(deck.state, PlaybackDeckState.playing);
    expect(calls.where((call) => call.method == 'load'), hasLength(2));
  });

  test('a stop the TV refuses does not block the next song', () async {
    var refuse = false;
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
      if (refuse && call.method == 'stop') {
        throw PlatformException(code: 'CAST_TRANSPORT');
      }
      if (call.method == 'register') return {'url': 'http://192.0.2.2/m/1'};
      return null;
    });
    await deck.setFileSource('/first.flac');
    await deck.resume();
    // The receiver went idle before its last status reached the app.
    refuse = true;
    await deck.stop();
    expect(deck.state, PlaybackDeckState.stopped);
    await deck.setFileSource('/second.flac');
    expect(calls.last.method, 'load');
  });

  test(
    'BluOS stages only audio and distinguishes refusal from a network error at Play',
    () async {
      events.add({
        'connected': true,
        'deviceId': 'bluos:192.0.2.10:11000',
        'host': '192.0.2.10',
        'kind': 'bluos',
      });
      await deck.setFileSource('/first.flac');
      expect(registered, hasLength(1));
      expect(load.containsKey('artwork'), isFalse);
      expect(calls.where((c) => c.method == 'play'), isEmpty);
      var message = 'The player is unreachable';
      messenger.setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'play') {
          throw PlatformException(code: 'CAST_UNAVAILABLE', message: message);
        }
        return null;
      });
      await expectLater(deck.resume(), throwsA(isA<PlatformException>()));
      message = 'BLUOS_AUDIO_REFUSED';
      await expectLater(
        deck.resume(),
        throwsA(
          isA<CastSongRefused>().having((e) => e.format, 'format', 'FLAC'),
        ),
      );
      await expectLater(deck.resume(), throwsStateError);
    },
  );

  test('a load the receiver refuses names the song format', () async {
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
      if (call.method == 'register') return {'url': 'http://192.0.2.2/m/1'};
      if (call.method == 'load') {
        throw PlatformException(code: 'CAST_UNAVAILABLE', message: 'refused');
      }
      return null;
    });
    await expectLater(
      deck.setFileSource('/song.flac'),
      throwsA(
        isA<CastSongRefused>()
            .having((e) => e.format, 'format', 'FLAC')
            .having((e) => e.cause, 'cause', isA<PlatformException>()),
      ),
    );
    await expectLater(deck.resume(), throwsStateError);
  });

  test('an episode link without a format is cast as MP3', () async {
    var extras = <String, dynamic>{'kind': 'episode'};
    final episodes = CastPlaybackDeck(
      output: output,
      metadata: () => MediaItem(id: 'one', title: 'Episode', extras: extras),
    );
    addTearDown(episodes.dispose);
    await episodes.setFileSource('https://example.com/play/one?key=1.x');
    expect(load['mime'], 'audio/mpeg');
    await episodes.setFileSource('https://example.com/play/one.m4a');
    expect(load['mime'], 'audio/mp4');
    extras = const {};
    await expectLater(
      episodes.setFileSource('https://example.com/play/one'),
      throwsUnsupportedError,
    );
  });

  test('closing the deck closes the media server it started', () async {
    await deck.setFileSource('/song.flac');
    await deck.dispose();
    expect(calls.last.method, 'closeMedia');
  });

  test('a TV the server cannot reach fails the load and can retry', () async {
    var refused = true;
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
      if (call.method == 'serve' && refused) {
        refused = false;
        throw PlatformException(code: 'CAST_MEDIA');
      }
      if (call.method == 'register') return {'url': 'http://192.0.2.2/m/1'};
      return null;
    });
    await expectLater(
      deck.setFileSource('/song.flac'),
      throwsA(isA<PlatformException>()),
    );
    await deck.setFileSource('/song.flac');
    expect(calls.where((call) => call.method == 'serve'), hasLength(2));
    expect(calls.last.method, 'load');
  });

  test('a load waits for the platform to say why the TV did not answer', () {
    fakeAsync((async) {
      final transport = _StuckLoadTransport();
      final output = CastOutput(transport: transport, nativePicker: true);
      unawaited(output.initialize());
      async.flushMicrotasks();
      transport.sent.add({
        'connected': true,
        'deviceId': 'tv',
        'host': '192.0.2.10',
      });
      final deck = CastPlaybackDeck(output: output, metadata: () => null);
      Object? error;
      unawaited(
        deck.setFileSource('/song.flac').catchError((Object failure) {
          error = failure;
        }),
      );
      // A DLNA load and its retry take up to 50 seconds in the Rust sender,
      // and any Rust call ends by 60.
      async.elapse(const Duration(seconds: 60));
      expect(error, isNull);
      async.elapse(const Duration(seconds: 6));
      expect(
        error,
        isA<CastSongRefused>()
            .having(
              (refused) => refused.cause,
              'cause',
              isA<TimeoutException>(),
            )
            .having((refused) => refused.format, 'format', 'FLAC'),
      );
      unawaited(deck.dispose());
      async.flushMicrotasks();
      output.dispose();
      unawaited(transport.close());
    });
  });

  test('a cancelled load cannot become ready or resume', () async {
    pendingLoad = Completer<void>();
    final preparing = deck.setFileSource('/song.flac');
    while (!calls.any((call) => call.method == 'load')) {
      await Future<void>.delayed(Duration.zero);
    }
    await deck.cancelPreparation();
    pendingLoad!.complete();
    await preparing;
    await expectLater(deck.resume(), throwsStateError);
    expect(calls.where((call) => call.method == 'play'), isEmpty);
  });

  test(
    'receiver errors do not advance the queue and suspension pauses its clock',
    () async {
      final errors = <Object>[];
      final subscription = deck.onPlayerStateChanged.listen(
        (_) {},
        onError: errors.add,
      );
      addTearDown(subscription.cancel);
      await deck.setFileSource('/song.flac');
      await deck.resume();
      events.add({'token': load['token'], 'state': 2, 'suspended': true});
      expect(deck.state, PlaybackDeckState.paused);
      events.add({'token': load['token'], 'failed': true});
      expect(errors, [
        isA<CastSongRefused>().having((e) => e.format, 'format', 'FLAC'),
      ]);
      expect(deck.state, isNot(PlaybackDeckState.completed));
    },
  );

  test(
    'a media error from a TV that keeps playing leaves the song in control',
    () async {
      final errors = <Object>[];
      final subscription = deck.onPlayerStateChanged.listen(
        (_) {},
        onError: errors.add,
      );
      addTearDown(subscription.cancel);
      await deck.setFileSource('/song.flac');
      await deck.resume();
      events.add({
        'connected': true,
        'token': load['token'],
        'state': 2,
        'position': 170000,
        'mediaError': 'reason=ERROR code=104',
      });
      expect(errors, isEmpty);
      expect(deck.state, PlaybackDeckState.playing);
      expect(await deck.getCurrentPosition(), const Duration(seconds: 170));

      calls.clear();
      await deck.pause();
      expect(calls.map((call) => call.method), contains('pause'));
    },
  );
}
