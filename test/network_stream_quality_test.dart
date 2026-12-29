import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/services/network_playback_cache.dart';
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

    Future<NetworkPlaybackCache> playbackCache({Directory? directory}) async {
      final dir =
          directory ?? await Directory.systemTemp.createTemp('stream_quality_');
      final cache = NetworkPlaybackCache(
        storage: storage,
        directory: () async => dir,
      );
      addTearDown(() async {
        cache.want([]);
        await cache.flush();
        if (directory == null) await dir.delete(recursive: true);
      });
      return cache;
    }

    String sourceFor(String id, [String suffix = 'flac']) =>
        NetworkStorageService.source('fixture', subsonicSongPath(id, suffix));

    Iterable<Uri> transfers() => server.requests.where(
      (uri) => uri.path.contains('stream') || uri.path.contains('download'),
    );

    const wait = Duration(seconds: 3);

    test('prefetch asks for the same stream as live playback', () async {
      mobile = true;
      final cache = await playbackCache();
      final source = sourceFor('first');
      cache.want([source]);
      expect(await cache.ready(source, wait), isTrue);
      final audio = transfers();
      expect(audio.single.path, contains('stream'));
      expect(audio.single.queryParameters['maxBitRate'], '128');
      expect(audio.single.queryParameters['format'], networkStreamCodec());
      expect(await cache.lookup(source), endsWith('.${networkStreamCodec()}'));
    });

    test(
      '128 kbps Wi-Fi streams the current song once and the next two at the cap',
      () async {
        mobile = false;
        await storage.save(
          server.connection().copyWith(
            streamWifiKbps: 128,
            streamMobileKbps: 128,
          ),
        );
        final cache = await playbackCache();
        final playing = sourceFor(server.song['id'] as String);
        final next = sourceFor('second');
        final after = sourceFor('third');
        await play();
        cache.want([next, after, playing], playingSource: playing);
        expect(await cache.ready(after, wait), isTrue);
        expect(await cache.ready(playing, wait), isFalse);
        expect(await cache.lookup(next), endsWith('.${networkStreamCodec()}'));
        expect(transfers().map((uri) => uri.queryParameters['id']), [
          server.song['id'],
          'second',
          'third',
        ]);
        for (final request in transfers()) {
          expect(request.path, endsWith('/stream.view'));
          expect(request.queryParameters['maxBitRate'], '128');
          expect(request.queryParameters['format'], networkStreamCodec());
        }
      },
    );

    test('waiting for a whole copy uses the capped lossy stream', () async {
      mobile = true;
      final cache = await playbackCache();
      final source = sourceFor('lossy', 'm4a');
      cache.want([source], forPlayback: true);
      expect(await cache.ready(source, wait), isTrue);
      expect(await cache.lookup(source, forPlayback: true), endsWith('.m4a'));
      expect(transfers().single.queryParameters['maxBitRate'], '128');
      expect(transfers().single.queryParameters['format'], 'aac');
    });

    test('skipping into a pending stream releases the next transfer', () async {
      mobile = true;
      final cache = await playbackCache();
      final previous = sourceFor('previous');
      final skippedTo = sourceFor('playing');
      final after = sourceFor('next');
      server.blockMethod = 'stream';
      cache.want([skippedTo, after, previous], playingSource: previous);
      await server.held.future.timeout(wait);
      final pending = cache.ready(skippedTo, wait);
      server.blockMethod = null;
      cache.streamInstead(skippedTo);
      expect(await cache.ready(after, wait), isTrue);
      expect(await pending, isFalse);
      expect(await cache.ready(previous, wait), isFalse);
      expect(await cache.lookup(skippedTo), isNull);
      expect(transfers().map((uri) => uri.queryParameters['id']), [
        'playing',
        'next',
      ]);
    });

    test('a queued song starts at the new network cap', () async {
      mobile = false;
      final cache = await playbackCache();
      final next = sourceFor('second');
      server.blockMethod = 'download';
      cache.want([sourceFor('first'), next]);
      await server.held.future.timeout(wait);
      mobile = true;
      server.release.complete();
      expect(await cache.ready(next, wait), isTrue);
      expect(transfers().last.queryParameters['maxBitRate'], '128');
      expect(transfers().last.path, endsWith('/stream.view'));
    });

    test('a failed capped stream never retries as an original', () async {
      mobile = true;
      final cache = await playbackCache();
      final next = sourceFor('next');
      server.statusMethod = 'stream';
      cache.want([next]);
      expect(await cache.ready(next, wait), isFalse);
      expect(await cache.lookup(next), isNull);
      expect(transfers().single.path, endsWith('/stream.view'));
    });

    test(
      'a capped copy survives restart and gives way to Original on Wi-Fi',
      () async {
        mobile = true;
        final dir = await Directory.systemTemp.createTemp('stream_restart_');
        addTearDown(() => dir.delete(recursive: true));
        final source = sourceFor('cached');
        final first = await playbackCache(directory: dir);
        first.want([source]);
        expect(await first.ready(source, wait), isTrue);
        first.want([]);
        await first.flush();
        final restored = await playbackCache(directory: dir);
        expect(
          await restored.lookup(source),
          endsWith('.${networkStreamCodec()}'),
        );
        mobile = false;
        expect(await restored.lookup(source), isNull);
        restored.want([source]);
        expect(await restored.ready(source, wait), isTrue);
        expect(await restored.lookup(source), endsWith('.flac'));
        expect(transfers().map((uri) => uri.pathSegments.last), [
          'stream.view',
          'download.view',
        ]);
        mobile = true;
        expect(await restored.lookup(source), endsWith('.flac'));
        expect(transfers(), hasLength(2));
      },
    );

    test(
      'explicit offline saves keep the original on a capped connection',
      () async {
        mobile = true;
        final dir = await Directory.systemTemp.createTemp('stream_save_');
        addTearDown(() => dir.delete(recursive: true));
        final download = NetworkFileDownload(storage);
        addTearDown(download.close);
        await download.download(
          sourceFor('offline'),
          File('${dir.path}/offline.flac'),
          checkpoint: () {},
          progress: (_, _) {},
        );
        final request = transfers().single;
        expect(request.path, endsWith('/download.view'));
        expect(request.queryParameters, isNot(contains('maxBitRate')));
      },
    );
  });
}
