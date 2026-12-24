import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_cache_manager/flutter_cache_manager.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/services/cover_cache_manager.dart';
import 'package:mornye/services/media_session_art_cache.dart';
import 'package:mornye/utils/cover_art_utils.dart';

/// Serves every address with its own path as the body, except the paths the
/// test turns off.
void main() {
  final binding = TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('plugins.flutter.io/path_provider');
  late Directory support;
  late HttpServer server;
  late String base;
  final requests = <String>[];
  bool Function(String path) missing = (_) => false;
  var failureStatus = HttpStatus.notFound;

  setUpAll(() async {
    HttpOverrides.global = null;
    support = await Directory.systemTemp.createTemp('cover-size-');
    binding.defaultBinaryMessenger.setMockMethodCallHandler(
      channel,
      (_) async => support.path,
    );
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((request) async {
      final path = request.uri.path;
      requests.add(path);
      if (missing(path)) {
        request.response.statusCode = failureStatus;
      } else {
        request.response.write(path);
      }
      await request.response.close();
    });
    base = 'http://127.0.0.1:${server.port}';
    await CoverCacheManager.initialize();
  });

  setUp(() {
    requests.clear();
    missing = (_) => false;
    failureStatus = HttpStatus.notFound;
  });

  tearDownAll(() async {
    await CoverCacheManager.instance.dispose();
    await server.close(force: true);
    binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, null);
    await support.delete(recursive: true);
  });

  Future<List<String>> load(String url, {int? width}) => CoverCacheManager
      .instance
      .getFileStream(url, key: coverCacheKey(url, width: width))
      .where((response) => response is FileInfo)
      .asyncMap((response) => (response as FileInfo).file.readAsString())
      .toList();

  test('a tile downloads a small cover and shares it', () async {
    final url = '$base/tile/3000x3000bb.jpg';
    expect(await load(url, width: 200), ['/tile/640x640bb.jpg']);
    expect(await load(url, width: 512), ['/tile/640x640bb.jpg']);
    expect(requests, ['/tile/640x640bb.jpg']);
  });

  test('a page shows the small cover until the larger one is there', () async {
    final url = '$base/page/3000x3000bb.jpg';
    await load(url, width: 200);
    expect(await load(url, width: 1080), [
      '/page/640x640bb.jpg',
      '/page/1280x1280bb.jpg',
    ]);
    // From here the larger copy serves both.
    requests.clear();
    expect(await load(url, width: 1080), ['/page/1280x1280bb.jpg']);
    expect(requests, isEmpty);
  });

  test('a cover stored in full needs no other download', () async {
    final url = '$base/full/3000x3000bb.jpg';
    expect(await load(url), ['/full/3000x3000bb.jpg']);
    expect(await load(url, width: 200), ['/full/3000x3000bb.jpg']);
    expect(await load(url, width: 1080), ['/full/3000x3000bb.jpg']);
    expect(requests, ['/full/3000x3000bb.jpg']);
  });

  test('the full picture is never answered with a smaller copy', () async {
    final url = '$base/viewer/3000x3000bb.jpg';
    await load(url, width: 1080);
    expect(await load(url), ['/viewer/3000x3000bb.jpg']);
  });

  test('without the larger cover the small one stays', () async {
    final url = '$base/offline/3000x3000bb.jpg';
    await load(url, width: 200);
    missing = (_) => true;
    expect(await load(url, width: 1080), ['/offline/640x640bb.jpg']);
    final file = await CoverCacheManager.instance.getSingleFile(
      url,
      key: coverCacheKey(url, width: 1080),
    );
    expect(await file.readAsString(), '/offline/640x640bb.jpg');
  });

  test('a cover that is gone still reports its error', () async {
    missing = (_) => true;
    await expectLater(
      load('$base/gone/3000x3000bb.jpg', width: 200),
      throwsA(isA<HttpException>()),
    );
  });

  test('the media session shares the player cover', () async {
    final url = '$base/session/3000x3000bb.jpg';
    await load(url, width: 1080);
    const session = MediaSessionArtCache();
    expect(await session.getFileFromMemory(url), isNotNull);
    expect(
      await (await session.getSingleFile(url)).readAsString(),
      '/session/1280x1280bb.jpg',
    );
    expect(requests, ['/session/1280x1280bb.jpg']);
    expect(
      await (await CoverCacheManager.stored(url))!.file.readAsString(),
      '/session/1280x1280bb.jpg',
    );
  });

  test('a cover without a size in its address loads as before', () async {
    final url = '$base/plain/cover.jpg';
    expect(await load(url, width: 200), ['/plain/cover.jpg']);
    expect(await load(url), ['/plain/cover.jpg']);
    expect(requests, ['/plain/cover.jpg']);
  });

  for (final status in [
    HttpStatus.tooManyRequests,
    HttpStatus.serviceUnavailable,
  ]) {
    test(
      'HTTP $status does not request the original or disable sizing',
      () async {
        final url = '$base/busy-$status/3000x3000.jpg';
        failureStatus = status;
        missing = (path) => path.contains('640x640');
        await expectLater(
          load(url, width: 200),
          throwsA(
            isA<HttpExceptionWithStatus>().having(
              (error) => error.statusCode,
              'statusCode',
              status,
            ),
          ),
        );
        expect(requests, ['/busy-$status/640x640.jpg']);
        missing = (_) => false;
        expect(await load(url, width: 200), ['/busy-$status/640x640.jpg']);
      },
    );
  }

  // Last: the missing size is remembered for the rest of the run.
  test('a missing size does not disable other sizes on the host', () async {
    missing = (path) => path.contains('640x640');
    final first = '$base/fixed-a/3000x3000.jpg';
    final second = '$base/fixed-b/3000x3000.jpg';
    expect(await load(first, width: 200), ['/fixed-a/3000x3000.jpg']);
    expect(await load(second, width: 200), ['/fixed-b/3000x3000.jpg']);
    expect(await load('$base/fixed-c/3000x3000.jpg', width: 1080), [
      '/fixed-c/1280x1280.jpg',
    ]);
    expect(requests, [
      '/fixed-a/640x640.jpg',
      '/fixed-a/3000x3000.jpg',
      '/fixed-b/3000x3000.jpg',
      '/fixed-c/1280x1280.jpg',
    ]);
    await CoverCacheManager.flush();
    final keys = [
      for (final row
          in jsonDecode(await File('${support.path}/null.json').readAsString())
              as List<dynamic>)
        (row as Map<String, dynamic>)['key'],
    ];
    expect(keys, containsAll([first, second]));
  });
}
