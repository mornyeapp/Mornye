import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:audio_service/audio_service.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mornye/services/playback_webhook_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const storageChannel = MethodChannel(
    'plugins.it_nomads.com/flutter_secure_storage',
  );
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  final secrets = <String, String>{};

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    secrets.clear();
    messenger.setMockMethodCallHandler(storageChannel, (call) async {
      final arguments = (call.arguments as Map?)?.cast<String, dynamic>();
      final key = arguments?['key'] as String?;
      final value = arguments?['value'] as String?;
      switch (call.method) {
        case 'read':
          return key == null ? null : secrets[key];
        case 'write':
          if (key != null && value != null) secrets[key] = value;
        case 'delete':
          if (key != null) secrets.remove(key);
      }
      return null;
    });
  });

  tearDown(() {
    messenger.setMockMethodCallHandler(storageChannel, null);
  });

  MediaItem track(String title) => MediaItem(
    id: '/private/$title.flac',
    title: title,
    artist: 'Artist',
    album: 'Album',
    duration: const Duration(minutes: 4),
    artUri: Uri.parse('file:///private/cover.jpg'),
    extras: const {'source': 'content://private/tree'},
  );

  PlaybackState playing({int position = 20, bool play = true}) => PlaybackState(
    playing: play,
    processingState: AudioProcessingState.ready,
    updatePosition: Duration(seconds: position),
    updateTime: DateTime.now(),
  );

  test('accepts only HTTPS endpoints without credentials or fragments', () {
    expect(
      normalizePlaybackWebhookUrl(' https://example.com/playback?x=1 '),
      'https://example.com/playback?x=1',
    );
    for (final value in [
      'http://example.com/playback',
      'https://user:secret@example.com/playback',
      'https://example.com/playback#token',
      'not a url',
      '',
    ]) {
      expect(normalizePlaybackWebhookUrl(value), isNull, reason: value);
    }
  });

  test('payload exposes position but no local identifiers or artwork', () {
    final now = DateTime.utc(2026, 12, 19, 12);
    final payload = playbackWebhookPayload(
      track('Song'),
      playing(position: 42, play: false),
      now,
    )!;
    expect(payload['type'], 'player.state');
    expect(payload['positionMs'], 42000);
    expect(payload['durationMs'], 240000);
    expect(payload['updatedMs'], now.millisecondsSinceEpoch);
    expect(payload['playing'], isFalse);
    expect(payload['track'], {
      'title': 'Song',
      'artist': 'Artist',
      'album': 'Album',
      'durationMs': 240000,
    });
    expect(payload.toString(), isNot(contains('/private')));
    expect(payload.toString(), isNot(contains('content://')));
    expect(playbackWebhookPayload(null, playing(), now), isNull);
  });

  testWidgets('disabled service sends nothing; opt-in sends bearer state', (
    tester,
  ) async {
    final requests = <http.Request>[];
    final service = PlaybackWebhookService(
      client: MockClient((request) async {
        requests.add(request);
        return http.Response('', 204);
      }),
      now: () => DateTime.utc(2026, 12, 19, 12),
    );
    final player = BaseAudioHandler();
    service.bind(player);
    player.mediaItem.add(track('Song'));
    player.playbackState.add(playing());
    await tester.pump();
    expect(requests, isEmpty);

    await service.save(endpoint: 'https://example.com/playback', token: 'abc');
    await service.setEnabled(true);
    await tester.pump();
    await tester.pump();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 1));
    expect(requests, hasLength(1));
    expect(requests.single.headers['authorization'], 'Bearer abc');
    expect(
      requests.single.headers['content-type'],
      contains('application/json'),
    );
    final body = jsonDecode(requests.single.body) as Map<String, dynamic>;
    final sentTrack = body['track'] as Map<String, dynamic>;
    expect(sentTrack['title'], 'Song');
    expect(body['positionMs'], isA<int>());
    expect(service.connected.value, isTrue);
    await tester.runAsync(service.dispose);
  });

  testWidgets('pause and seek publish immediately, ticks stay periodic', (
    tester,
  ) async {
    final requests = <http.Request>[];
    final service = PlaybackWebhookService(
      client: MockClient((request) async {
        requests.add(request);
        return http.Response('', 204);
      }),
    );
    final player = BaseAudioHandler();
    service.bind(player);
    await service.save(endpoint: 'https://example.com/playback');
    await service.setEnabled(true);
    player.mediaItem.add(track('Song'));
    player.playbackState.add(playing());
    await tester.pump();
    await tester.pump();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 1));
    expect(requests, hasLength(1));

    // Mornye's player emits 2 Hz interpolated ticks. They must not turn into
    // webhook requests; the service's own timer carries the position.
    for (var i = 1; i <= 20; i++) {
      player.playbackState.add(playing(position: 20 + (i * 500) ~/ 1000));
      await tester.pump();
    }
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 1));
    expect(requests, hasLength(1));

    player.playbackState.add(playing(play: false));
    await tester.pump();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 1));
    expect(requests, hasLength(2));
    expect(
      (jsonDecode(requests.last.body) as Map<String, dynamic>)['playing'],
      isFalse,
    );

    player.playbackState.add(playing(position: 120, play: false));
    await tester.pump();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 1));
    expect(requests, hasLength(3));
    await tester.runAsync(service.dispose);
  });

  testWidgets('a slow request does not build an unbounded queue', (
    tester,
  ) async {
    final completers = <Completer<http.Response>>[];
    final requests = <http.Request>[];
    final service = PlaybackWebhookService(
      client: MockClient((request) {
        requests.add(request);
        final completer = Completer<http.Response>();
        completers.add(completer);
        return completer.future;
      }),
    );
    final player = BaseAudioHandler();
    service.bind(player);
    await service.save(endpoint: 'https://example.com/playback');
    await service.setEnabled(true);
    player.mediaItem.add(track('One'));
    player.playbackState.add(playing());
    await tester.pump();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 1));
    expect(requests, hasLength(1));

    for (var i = 0; i < 20; i++) {
      player.playbackState.add(playing(position: 100 + i * 10));
      await tester.pump();
    }
    expect(requests, hasLength(1));
    completers.single.complete(http.Response('', 204));
    await tester.pump();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 1));
    expect(requests, hasLength(2));
    expect(
      (jsonDecode(requests.last.body) as Map<String, dynamic>)['positionMs'],
      greaterThan(100000),
    );
    completers.last.complete(http.Response('', 204));
    await tester.runAsync(service.dispose);
  });

  testWidgets('paused playback does not send periodic updates', (tester) async {
    final requests = <http.Request>[];
    final service = PlaybackWebhookService(
      client: MockClient((request) async {
        requests.add(request);
        return http.Response('', 204);
      }),
    );
    await service.restore();
    await service.save(endpoint: 'https://example.com/playback');
    await service.setEnabled(true);
    final player = BaseAudioHandler();
    service.bind(player);
    player.mediaItem.add(track('Song'));
    player.playbackState.add(playing());
    await tester.pump();
    await tester.pump();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 1));
    expect(requests, hasLength(1));

    player.playbackState.add(playing(play: false));
    await tester.pump();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 1));
    expect(requests, hasLength(2));

    await tester.runAsync(
      () => Future<void>.delayed(const Duration(seconds: 11)),
    );
    expect(requests, hasLength(2));
    await tester.runAsync(service.dispose);
  });

  testWidgets('a configuration change invalidates an in-flight request', (
    tester,
  ) async {
    final first = Completer<http.Response>();
    final requests = <http.Request>[];
    final service = PlaybackWebhookService(
      client: MockClient((request) async {
        requests.add(request);
        if (requests.length == 1) return first.future;
        return http.Response('', 204);
      }),
    );
    await service.restore();
    await service.save(endpoint: 'https://example.com/playback');
    await service.setEnabled(true);
    final player = BaseAudioHandler();
    service.bind(player);
    player.mediaItem.add(track('Song'));
    player.playbackState.add(playing());
    await tester.pump();
    await tester.pump();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 1));
    expect(requests, hasLength(1));

    await service.save(endpoint: 'https://example.com/new');
    await tester.pump();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 1));
    first.complete(http.Response('', 204));
    await tester.pump();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 1));
    expect(requests, hasLength(2));
    expect(requests.last.url.path, '/new');
    expect(service.connected.value, isTrue);
    await tester.runAsync(service.dispose);
  });

  test('default client refuses redirects', () async {
    HttpOverrides.global = null;
    final service = PlaybackWebhookService();
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final requests = <HttpRequest>[];
    final subscription = server.listen((request) {
      requests.add(request);
      request.response.statusCode = HttpStatus.found;
      request.response.headers.set(
        HttpHeaders.locationHeader,
        'http://localhost:${server.port}/other',
      );
      request.response.close();
    });
    try {
      final response = await service.clientForTest.get(
        Uri.parse('http://localhost:${server.port}/start'),
      );
      expect(response.statusCode, HttpStatus.found);
      expect(requests, hasLength(1));
    } finally {
      await subscription.cancel();
      await server.close(force: true);
      await service.dispose();
    }
  });

  testWidgets('settings and token survive restore', (tester) async {
    final first = PlaybackWebhookService(
      client: MockClient((_) async => http.Response('', 204)),
    );
    await first.save(endpoint: 'https://example.com/playback', token: 'secret');
    await first.setEnabled(true);
    await tester.runAsync(first.dispose);

    final second = PlaybackWebhookService(
      client: MockClient((_) async => http.Response('', 204)),
    );
    await second.restore();
    expect(second.url.value, 'https://example.com/playback');
    expect(second.enabled.value, isTrue);
    expect(second.hasToken.value, isTrue);
    expect(secrets.values, contains('secret'));
    await tester.runAsync(second.dispose);
  });
}
