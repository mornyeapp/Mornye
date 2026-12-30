import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/services/network_audio_analysis_input.dart';
import 'package:mornye/services/network_storage_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  HttpOverrides.global = null;

  test(
    'WebDAV playback can seek with all six background connections busy',
    () async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      final ready = Completer<void>();
      final release = Completer<void>();
      final backgroundPorts = <int>{};
      final playbackPorts = <int>{};
      server.listen((request) async {
        final port = request.connectionInfo!.remotePort;
        await request.drain<void>();
        if (request.headers.value('range') == null) {
          backgroundPorts.add(port);
          if (backgroundPorts.length == 6) ready.complete();
          await release.future;
          request.response.add([1, 2, 3, 4]);
        } else {
          playbackPorts.add(port);
          expect(request.headers.value('range'), 'bytes=2-3');
          request.response.statusCode = 206;
          request.response.headers.set('Content-Range', 'bytes 2-3/4');
          request.response.contentLength = 2;
          request.response.add([3, 4]);
        }
        await request.response.close();
      });
      final storage = NetworkStorageService(
        read: () async => null,
        write: (_) async {},
      );
      addTearDown(storage.dispose);
      await storage.save(
        NetworkConnection(
          id: 'nas',
          name: 'NAS',
          protocol: NetworkProtocol.webdav,
          address: 'http://127.0.0.1:${server.port}/music/',
        ),
      );
      final client = HttpClient();
      addTearDown(() => client.close(force: true));
      final source = NetworkStorageService.source('nas', 'song.flac');
      final url = Uri.parse(await storage.resolve(source, playback: true));
      final background = Uri.parse(await storage.resolve(source));
      Future<void> read() async {
        final request = await client.getUrl(background);
        final response = await request.close();
        expect(await response.expand((chunk) => chunk).toList(), [1, 2, 3, 4]);
      }

      Future<void> seek() async {
        final request = await client.getUrl(url);
        request.headers.set('Range', 'bytes=2-3');
        final response = await request.close();
        expect(response.statusCode, 206);
        expect(await response.expand((chunk) => chunk).toList(), [3, 4]);
      }

      final directory = await Directory.systemTemp.createTemp(
        'webdav-analysis-',
      );
      addTearDown(() => directory.delete(recursive: true));
      final input = NetworkAudioAnalysisInput(
        storage: storage,
        temporaryDirectory: () async => directory,
      );
      await seek();
      final pending = Future.wait([
        for (var i = 0; i < 5; i++) read(),
        input.withFile<void>(source, (file) async {
          expect(await File(file).readAsBytes(), [1, 2, 3, 4]);
        }),
      ]);
      try {
        await ready.future.timeout(const Duration(seconds: 5));
        await seek().timeout(const Duration(seconds: 3));
        expect(playbackPorts, hasLength(1));
        expect(backgroundPorts.intersection(playbackPorts), isEmpty);
      } finally {
        release.complete();
        await pending;
      }
    },
  );

  test(
    'Subsonic playback can seek with all six background connections busy',
    () async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      final ready = Completer<void>();
      final release = Completer<void>();
      var background = 0;
      server.listen((request) async {
        request.response.headers.set('Content-Type', 'audio/ogg');
        if (request.headers.value('range') == null) {
          if (++background == 6) ready.complete();
          await release.future;
          request.response.add([1, 2, 3, 4]);
        } else {
          expect(request.headers.value('range'), 'bytes=2-3');
          request.response.statusCode = 206;
          request.response.headers.set('Content-Range', 'bytes 2-3/4');
          request.response.contentLength = 2;
          request.response.add([3, 4]);
        }
        await request.response.close();
      });
      final storage = NetworkStorageService(
        read: () async => null,
        write: (_) async {},
      );
      addTearDown(storage.dispose);
      await storage.save(
        NetworkConnection(
          id: 'sub',
          name: 'Navidrome',
          protocol: NetworkProtocol.subsonic,
          address: 'http://127.0.0.1:${server.port}/',
          username: 'user',
          password: 'password',
        ),
      );
      final client = HttpClient();
      addTearDown(() => client.close(force: true));
      final source = NetworkStorageService.source(
        'sub',
        'subsonic/song/c29uZw.opus',
      );
      final url = Uri.parse(await storage.resolve(source, playback: true));
      final other = Uri.parse(await storage.resolve(source));
      Future<List<int>> read(Uri uri, [String? range]) async {
        final request = await client.getUrl(uri);
        if (range != null) request.headers.set('Range', range);
        final response = await request.close();
        return response.expand((chunk) => chunk).toList();
      }

      final pending = Future.wait([for (var i = 0; i < 6; i++) read(other)]);
      try {
        await ready.future.timeout(const Duration(seconds: 5));
        expect(
          await read(url, 'bytes=2-3').timeout(const Duration(seconds: 3)),
          [3, 4],
        );
      } finally {
        release.complete();
        await pending;
      }
    },
  );

  test(
    'WebDAV listings and ranges reuse connections; saved credentials rotate the pool',
    () async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      final ports = <int>{};
      final auth = <String?>[];
      var active = 0;
      var maximum = 0;
      var failListing = false;
      server.listen((request) async {
        ports.add(request.connectionInfo!.remotePort);
        auth.add(request.headers.value('authorization'));
        await request.drain<void>();
        if (request.method == 'PROPFIND') {
          request.response.statusCode = failListing ? 500 : 207;
          request.response.write(
            failListing
                ? 'offline'
                : '<d:multistatus xmlns:d="DAV:"><d:response><d:href>/music/song.flac</d:href>'
                      '<d:propstat><d:prop><d:getcontentlength>4</d:getcontentlength></d:prop>'
                      '<d:status>HTTP/1.1 200 OK</d:status></d:propstat></d:response></d:multistatus>',
          );
        } else {
          expect(request.headers.value('range'), 'bytes=0-3');
          active++;
          if (active > maximum) maximum = active;
          await Future<void>.delayed(const Duration(milliseconds: 15));
          request.response.statusCode = 206;
          request.response.headers.set('Content-Range', 'bytes 0-3/4');
          request.response.contentLength = 4;
          request.response.add([1, 2, 3, 4]);
          active--;
        }
        await request.response.close();
      });
      final storage = NetworkStorageService(
        read: () async => null,
        write: (_) async {},
      );
      addTearDown(storage.dispose);
      NetworkConnection connection(String password) => NetworkConnection(
        id: 'pool',
        name: 'Pool fixture',
        protocol: NetworkProtocol.webdav,
        address: 'http://127.0.0.1:${server.port}/music/',
        username: 'user',
        password: password,
      );
      final original = connection('first');
      await storage.save(original);
      final client = HttpClient();
      addTearDown(() => client.close(force: true));
      final proxy = await storage.resolve(
        NetworkStorageService.source('pool', 'song.flac'),
      );
      Future<void> read() async {
        final request = await client.getUrl(Uri.parse(proxy));
        request.headers.set('Range', 'bytes=0-3');
        final response = await request.close();
        expect(response.statusCode, 206);
        expect(response.headers.value('content-range'), 'bytes 0-3/4');
        expect(await response.fold<List<int>>([], (a, b) => a..addAll(b)), [
          1,
          2,
          3,
          4,
        ]);
      }

      await storage.list(original);
      await read();
      await storage.list(original);
      expect(ports, hasLength(1));
      await Future.wait(List.generate(9, (_) => read()));
      expect(maximum, greaterThan(1));
      expect(maximum, lessThanOrEqualTo(6));
      expect(ports.length, lessThanOrEqualTo(6));
      expect(auth.toSet(), {
        'Basic ${base64Encode(utf8.encode('user:first'))}',
      });
      failListing = true;
      await expectLater(storage.list(original), throwsA(isA<HttpException>()));
      failListing = false;
      expect(await storage.list(original), hasLength(1));
      final previous = ports.toSet();
      final updated = connection('second');
      await storage.save(updated);
      await read();
      expect(auth.last, 'Basic ${base64Encode(utf8.encode('user:second'))}');
      expect(ports.difference(previous), hasLength(1));
    },
  );
}
