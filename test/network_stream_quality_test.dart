import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/services/network_storage_service.dart';
import 'package:mornye/services/network_stream_quality.dart';

import 'support/subsonic_fixture.dart';

void main() {
  group('stream arguments', () {
    test('Original asks for the file as stored', () {
      expect(subsonicStreamArguments(kbps: 0, suffix: 'flac'), {
        'format': 'raw',
      });
    });

    test('a lossless song asks for the codec of this device', () {
      expect(subsonicStreamArguments(kbps: 128, suffix: 'flac', apple: true), {
        'format': 'mp3',
        'maxBitRate': '128',
      });
      expect(subsonicStreamArguments(kbps: 128, suffix: 'FLAC', apple: false), {
        'format': 'opus',
        'maxBitRate': '128',
      });
    });

    test('a lossy song keeps its codec', () {
      expect(subsonicStreamArguments(kbps: 192, suffix: 'mp3'), {
        'format': 'mp3',
        'maxBitRate': '192',
      });
      expect(subsonicStreamArguments(kbps: 96, suffix: 'm4a')['format'], 'aac');
      expect(
        subsonicStreamArguments(kbps: 96, suffix: 'ogg')['format'],
        'opus',
      );
    });

    test('the player is told the converted type', () {
      expect(networkStreamSuffix(kbps: 0, suffix: 'flac'), 'flac');
      expect(
        networkStreamSuffix(kbps: 128, suffix: 'flac', apple: true),
        'mp3',
      );
      expect(
        networkStreamSuffix(kbps: 128, suffix: 'wav', apple: false),
        'opus',
      );
      expect(networkStreamSuffix(kbps: 128, suffix: 'mp3'), 'mp3');
    });
  });

  group('connection', () {
    NetworkConnection subsonic({int wifi = 0, int mobile = 0}) =>
        NetworkConnection(
          id: 'music',
          name: 'Music',
          protocol: NetworkProtocol.subsonic,
          address: 'https://music.example/',
          streamWifiKbps: wifi,
          streamMobileKbps: mobile,
        );

    test('the qualities survive a save', () {
      final restored = NetworkConnection.fromJson(
        subsonic(wifi: 320, mobile: 128).toJson(),
      );
      expect(restored.streamWifiKbps, 320);
      expect(restored.streamMobileKbps, 128);
      expect(restored.streamKbps(mobile: true), 128);
      expect(restored.streamKbps(mobile: false), 320);
    });

    test('Original is not written, and an unknown quality reads as it', () {
      expect(subsonic().toJson(), isNot(contains('streamWifiKbps')));
      final json = subsonic().toJson()..['streamMobileKbps'] = 77;
      expect(NetworkConnection.fromJson(json).streamMobileKbps, 0);
    });

    test('copyWith keeps the qualities', () {
      final moved = subsonic(
        wifi: 256,
        mobile: 96,
      ).copyWith(address: 'https://other.example/');
      expect(moved.address, 'https://other.example/');
      expect((moved.streamWifiKbps, moved.streamMobileKbps), (256, 96));
    });

    test('only Subsonic streams below Original', () {
      const smb = NetworkConnection(
        id: 'nas',
        name: 'NAS',
        protocol: NetworkProtocol.smb,
        address: 'smb://nas/Music/',
        streamMobileKbps: 128,
      );
      expect(smb.streamKbps(mobile: true), 0);
    });
  });

  group('playback through the proxy', () {
    late SubsonicFixture server;
    late NetworkStorageService storage;
    var mobile = false;

    setUp(() async {
      HttpOverrides.global = null;
      server = await SubsonicFixture.start();
      String? saved;
      storage = NetworkStorageService(
        read: () async => saved,
        write: (value) async => saved = value,
        ensureAccess: (_) async {},
        mobileData: () async => mobile,
      );
      await storage.save(
        NetworkConnection.fromJson({
          ...server.connection().toJson(),
          'streamMobileKbps': 128,
        }),
      );
    });

    tearDown(() async {
      await storage.dispose();
      await server.close();
    });

    Future<Uri> play({bool playback = true}) async {
      final song = SubsonicSong(server.song);
      final url = Uri.parse(
        await storage.resolve(
          NetworkStorageService.source('fixture', song.path),
          playback: playback,
        ),
      );
      final http = HttpClient();
      addTearDown(() => http.close(force: true));
      await (await (await http.getUrl(url)).close()).drain<void>();
      return url;
    }

    test('on Wi-Fi a song plays as stored', () async {
      mobile = false;
      final url = await play();
      expect(url.path, endsWith('.flac'));
      final asked = server.requests.lastWhere(
        (uri) => uri.path.contains('stream'),
      );
      expect(asked.queryParameters['format'], 'raw');
      expect(asked.queryParameters, isNot(contains('maxBitRate')));
    });

    test('on mobile data a lossless song is converted', () async {
      mobile = true;
      final url = await play();
      final codec = networkStreamCodec();
      expect(url.path, endsWith('.$codec'));
      final asked = server.requests.lastWhere(
        (uri) => uri.path.contains('stream'),
      );
      expect(asked.queryParameters['format'], codec);
      expect(asked.queryParameters['maxBitRate'], '128');
    });

    test('reads other than playback get the original file', () async {
      mobile = true;
      final url = await play(playback: false);
      expect(url.path, endsWith('.flac'));
      final asked = server.requests.lastWhere(
        (uri) => uri.path.contains('stream'),
      );
      expect(asked.queryParameters['format'], 'raw');
      expect(asked.queryParameters, isNot(contains('maxBitRate')));
    });
  });
}
