import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/models/download_history.dart';
import 'package:mornye/services/link/features/link_direct_download.dart';
import 'package:mornye/services/link/features/link_save_offline.dart';
import 'package:mornye/services/link/link_protocol.dart';
import 'package:path/path.dart' as p;

import 'support/link_fakes.dart';

/// The desktop's download (Subsonic), which a direct download goes before.
class _Transport implements LinkOfflineTransport {
  final requested = <String>[];

  @override
  Future<void> download(
    String songId,
    File output, {
    required void Function() checkpoint,
    required void Function(int received, int? total) progress,
  }) async {
    requested.add(songId);
    await output.writeAsBytes([9, 9, 9]);
    progress(3, 3);
  }

  @override
  void close() {}
}

class _Destination implements LinkOfflineDestination {
  _Destination(this.root);

  final Directory root;
  final saved = <List<int>>[];

  @override
  Future<LinkOfflineStored> store(
    File file, {
    required String relativeDir,
    required String fileName,
    required String mimeType,
  }) async {
    saved.add(await file.readAsBytes());
    final target = File(p.join(root.path, relativeDir, fileName));
    await target.parent.create(recursive: true);
    await file.copy(target.path);
    return LinkOfflineStored(filePath: target.path, storageMode: 'app');
  }
}

LinkOfflineSong _offered({List<String> urls = const [], int size = 0}) =>
    LinkOfflineSong.offered(
      LinkTransferSong.fromJson({
        'songId': 'l:7',
        'suffix': 'flac',
        'title': 'Direct',
        'artist': 'Artist',
        if (size > 0) 'size': size,
        if (urls.isNotEmpty) 'urls': urls,
      })!,
      linkTestServer,
    );

void main() {
  late Directory temp;
  late Directory root;
  late HttpServer server;
  late String base;
  final body = List.generate(1000, (i) => i % 256);

  setUp(() async {
    temp = await Directory.systemTemp.createTemp('link_direct_temp');
    root = await Directory.systemTemp.createTemp('link_direct_root');
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    base = 'http://127.0.0.1:${server.port}';
    server.listen((request) async {
      final response = request.response;
      switch (request.uri.path) {
        case '/ok.flac':
          response.contentLength = body.length;
          response.add(body);
        case '/short.flac':
          response.add(body.sublist(0, 10));
        default:
          response.statusCode = HttpStatus.forbidden;
      }
      await response.close();
    });
  });

  tearDown(() async {
    await server.close(force: true);
    await temp.delete(recursive: true);
    await root.delete(recursive: true);
  });

  LinkOfflineSaver saver(_Transport transport, _Destination destination) =>
      LinkOfflineSaver(
        serverId: linkTestServer.serverId,
        openTransport: () => transport,
        destination: destination,
        record: (DownloadHistoryItem item) async {},
        temporaryDirectory: () async => temp,
      );

  test('an offered song keeps its direct urls, http(s) only', () {
    final song = LinkTransferSong.fromJson({
      'songId': 'l:1',
      'suffix': 'flac',
      'title': 'T',
      'urls': [
        'http://nas:8765/a.flac?e=1&s=x',
        'ftp://nas/a.flac',
        'https://music.example.com/a.flac?e=1&s=x',
        'http://nas:8765/a.flac?e=1&s=x',
        42,
      ],
    })!;
    expect(song.urls, [
      'http://nas:8765/a.flac?e=1&s=x',
      'https://music.example.com/a.flac?e=1&s=x',
    ]);
    expect(LinkTransferSong.fromJson(song.toJson())!.urls, song.urls);
    final single = LinkTransferSong.fromJson({
      'songId': 'l:1',
      'suffix': 'flac',
      'title': 'T',
      'url': 'http://nas:8765/a.flac',
    })!;
    expect(single.urls, ['http://nas:8765/a.flac']);
    expect(
      LinkTransferSong.fromJson({
        'songId': 'l:1',
        'suffix': 'flac',
        'title': 'T',
      })!.urls,
      isEmpty,
    );
  });

  test('a song is fetched from the library server, not the desktop', () async {
    final transport = _Transport();
    final destination = _Destination(root);
    final result = await saver(transport, destination).save([
      _offered(
        // The home address does not answer away from home: the next one.
        urls: ['http://127.0.0.1:1/ok.flac', '$base/ok.flac'],
        size: body.length,
      ),
    ]);
    expect(result.saved, 1);
    expect(transport.requested, isEmpty);
    expect(destination.saved.single, body);
  });

  test('the desktop sends it when the server does not', () async {
    for (final path in ['/refused.flac', '/short.flac']) {
      final transport = _Transport();
      final destination = _Destination(root);
      final result = await saver(transport, destination).save([
        _offered(urls: ['$base$path'], size: body.length),
      ]);
      expect(result.saved, 1, reason: path);
      expect(transport.requested, ['l:7'], reason: path);
      expect(destination.saved.single, [9, 9, 9], reason: path);
    }
  });

  test('a song without urls goes through the desktop as before', () async {
    final transport = _Transport();
    await saver(transport, _Destination(root)).save([_offered()]);
    expect(transport.requested, ['l:7']);
  });

  test('cancelling stops a direct download without trying more', () async {
    final output = File(p.join(temp.path, 'song.flac'));
    // The first check is before the request; the second, while the file
    // arrives, cancels it.
    var checks = 0;
    var chunks = 0;
    await expectLater(
      linkDirectDownload(
        ['$base/ok.flac', '$base/ok.flac'],
        output,
        checkpoint: () {
          if (++checks > 1) throw const _Stop();
        },
        progress: (received, total) => chunks++,
      ),
      throwsA(isA<_Stop>()),
    );
    expect(checks, 2, reason: 'the second url is not tried');
    expect(chunks, 0);
    expect(await output.exists(), isFalse);
  });
}

class _Stop implements Exception {
  const _Stop();
}
