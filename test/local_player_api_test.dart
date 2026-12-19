import 'dart:convert';
import 'dart:io';

import 'package:audio_service/audio_service.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/services/backend/ffi_backend_transport.dart';
import 'package:mornye/services/backend/rust_ffi_backend.dart';
import 'package:mornye/services/local_player_api.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<String> _request(String route, String token) async {
  final socket = await Socket.connect(InternetAddress.loopbackIPv4, 47821);
  try {
    socket.write(
      '$route HTTP/1.1\r\nHost: 127.0.0.1:47821\r\n'
      'Authorization: Bearer $token\r\nConnection: close\r\n\r\n',
    );
    await socket.flush();
    return await utf8.decoder
        .bind(socket)
        .join()
        .timeout(const Duration(seconds: 5));
  } finally {
    await socket.close();
  }
}

// A local stand-in for the Stream Deck host. The plugin runs as a separate
// process with real WebSocket messages and connects to the Rust listener.
Future<void> _exercisePlugin(String token, List<String> ops) async {
  final host = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
  final process = await Process.start('node', [
    'tools/streamdeck/com.zarz.mornye.sdPlugin/plugin.js',
    '-port',
    host.port.toString(),
    '-pluginUUID',
    'test-plugin',
    '-registerEvent',
    'registerPlugin',
  ]);
  try {
    const timeout = Duration(seconds: 6);
    final request = await host.first.timeout(timeout);
    final socket = await WebSocketTransformer.upgrade(request);
    void send(String event, Map<String, Object> payload) => socket.add(
      jsonEncode({
        'event': event,
        'context': 'test-button',
        'payload': payload,
      }),
    );
    var registered = false;
    var pressed = false;
    const settings = {
      'settings': {'command': 'shuffle'},
    };
    await for (final raw in socket.timeout(timeout)) {
      final message = jsonDecode(raw as String) as Map<String, dynamic>;
      switch (message['event']) {
        case 'registerPlugin':
          expect(message['uuid'], 'test-plugin');
          registered = true;
        case 'getGlobalSettings':
          expect(registered, isTrue);
          send('didReceiveGlobalSettings', {
            'settings': {'token': token},
          });
          send('willAppear', settings);
        case 'setTitle':
          final payload = message['payload'] as Map<String, dynamic>;
          if (!pressed) {
            expect(payload['title'], 'Shuffle\nOff');
            pressed = true;
            send('keyDown', settings);
          } else {
            expect(payload['title'], 'Shuffle\nOn');
            expect(ops, containsAllInOrder(['status', 'shuffle', 'status']));
            await socket.close();
            return;
          }
        case 'showAlert':
          fail('The plugin could not send the command');
      }
    }
    fail('Stream Deck disconnected before reporting the new state');
  } finally {
    process.kill();
    await host.close(force: true);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('returns only a thumbnail of the selected image', () async {
    final cover = File(
      'macos/Runner/Assets.xcassets/AppIcon.appiconset/app_icon_256.png',
    );
    final image = await LocalPlayerArtwork().read(cover.absolute.uri);
    expect(image, startsWith('data:image/png;base64,'));
    final bytes = base64Decode(image!.split(',').last);
    final header = bytes.buffer.asByteData(bytes.offsetInBytes);
    expect(header.getUint32(16), 144);
    expect(header.getUint32(20), 144);
  });

  test(
    'status returns presentation data without media paths or private URLs',
    () async {
      final snapshot = localPlayerSnapshot(
        MediaItem(
          id: '/private/song',
          title: 'Song',
          artist: 'Artist',
          duration: const Duration(minutes: 4),
          artUri: Uri.file('/private/art.png'),
          extras: const {'source': 'secret'},
        ),
        PlaybackState(
          shuffleMode: AudioServiceShuffleMode.all,
          repeatMode: AudioServiceRepeatMode.one,
          updatePosition: const Duration(seconds: 20),
        ),
        lyrics: true,
        volume: 0.3,
      );
      expect(snapshot['artwork'], hasLength(64));
      expect(snapshot['positionMs'], 20000);
      expect(snapshot['durationMs'], 240000);
      expect(snapshot['shuffle'], true);
      expect(snapshot['repeat'], 'one');
      expect(snapshot['lyrics'], true);
      expect(jsonEncode(snapshot), isNot(contains('private')));
      expect(jsonEncode(snapshot), isNot(contains('secret')));
      expect(
        await LocalPlayerArtwork().read(Uri.parse('file://example.org/art')),
        isNull,
      );
    },
  );

  test(
    'Rust listener forwards authenticated requests, rotates and stops',
    () async {
      debugDesktopPlatformOverride = true;
      final temp = await Directory.systemTemp.createTemp('mornye-player');
      RustFfiBackend.debugShared = RustFfiBackend(
        loadConfig: () async => DesktopBackendConfig(
          appSupportDir: temp.path,
          documentsDir: temp.path,
          tempDir: temp.path,
        ),
      );
      SharedPreferences.setMockInitialValues({});
      FlutterSecureStorage.setMockInitialValues({});
      final server = LocalPlayerApi();
      addTearDown(() async {
        await server.enable(false);
        RustFfiBackend.debugShared = null;
        debugDesktopPlatformOverride = null;
        await temp.delete(recursive: true);
      });
      final ops = <String>[];
      server.attach((op) async {
        ops.add(op);
        return {'result': op, 'shuffle': ops.contains('shuffle')};
      });
      await server.enable(true);
      expect(server.value, LocalPlayerStatus.running);
      const store = FlutterSecureStorage();
      final token = (await store.read(key: 'local_player_api_token'))!;
      expect(
        await _request('GET /v1/player', token),
        contains('"result":"status"'),
      );
      expect(
        await _request('POST /v1/next', token),
        contains('"result":"next"'),
      );
      await server.rotate();
      expect(
        await _request('POST /v1/next', token),
        startsWith('HTTP/1.1 401'),
      );
      final rotated = (await store.read(key: 'local_player_api_token'))!;
      expect(
        await _request('POST /v1/shuffle', rotated),
        contains('"result":"shuffle"'),
      );
      expect(ops, ['status', 'next', 'shuffle']);
      await server.enable(false);
      expect(server.value, LocalPlayerStatus.off);
      await expectLater(
        _request('GET /v1/player', rotated),
        throwsA(isA<SocketException>()),
      );
      await server.enable(true);
      expect(
        await _request('GET /v1/player', rotated),
        contains('"result":"status"'),
      );
      if (Platform.environment['MORNYE_TEST_STREAM_DECK'] == '1') {
        ops.clear();
        await _exercisePlugin(rotated, ops);
      }
      expect((await SharedPreferences.getInstance()).getKeys(), {
        'local_player_api_enabled',
      });
    },
    skip: !Platform.environment.containsKey(
      desktopBackendLibraryEnvironmentKey,
    ),
  );
}
