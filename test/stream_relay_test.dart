import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/services/stream_gateway.dart';
import 'package:mornye/services/streaming/stream_relay.dart';
import 'package:mornye/services/streaming/stream_resolver.dart';

/// A raw upstream: [onConnection] gets the socket, the request head, the
/// connection count and a future that completes when the peer goes away.
Future<ServerSocket> upstream(
  FutureOr<void> Function(
    Socket socket,
    String request,
    int index,
    Future<void> gone,
  )
  onConnection,
) async {
  final server = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
  var count = 0;
  server.listen((socket) {
    final buffer = <int>[];
    final gone = Completer<void>();
    var answered = false;
    void left() {
      if (!gone.isCompleted) gone.complete();
    }

    socket.done.then<void>((_) => left(), onError: (Object _) => left());
    socket.listen(
      (data) {
        if (answered) return;
        buffer.addAll(data);
        final text = latin1.decode(buffer);
        if (!text.contains('\r\n\r\n')) return;
        answered = true;
        final index = count++;
        unawaited(
          Future.sync(
            () => onConnection(socket, text, index, gone.future),
          ).catchError((Object _) {}),
        );
      },
      onDone: left,
      onError: (Object _) => left(),
    );
  });
  return server;
}

Uri local(int port, String path) => Uri.parse('http://127.0.0.1:$port$path');

/// Reads [stream] until [count] bytes or its end, then cancels it.
Future<List<int>> take(Stream<List<int>> stream, int count) async {
  final out = <int>[];
  final done = Completer<void>();
  final subscription = stream.listen(
    (data) {
      out.addAll(data);
      if (out.length >= count && !done.isCompleted) done.complete();
    },
    onDone: () {
      if (!done.isCompleted) done.complete();
    },
    onError: (Object _) {
      if (!done.isCompleted) done.complete();
    },
  );
  await done.future.timeout(const Duration(seconds: 10));
  await subscription.cancel();
  return out;
}

List<int> icyBlock(String text) {
  final bytes = utf8.encode(text);
  final length = (bytes.length + 15) ~/ 16;
  return [length, ...bytes, ...List.filled(length * 16 - bytes.length, 0)];
}

void main() {
  late StreamRelay relay;
  late HttpClient client;
  final closers = <Future<void> Function()>[];

  setUp(() {
    relay = StreamRelay(
      reconnectDelays: const [
        Duration(milliseconds: 20),
        Duration(milliseconds: 20),
      ],
    );
    client = HttpClient();
  });

  tearDown(() async {
    client.close(force: true);
    await relay.dispose();
    for (final close in closers.reversed) {
      await close();
    }
    closers.clear();
  });

  Future<ServerSocket> raw(
    FutureOr<void> Function(
      Socket socket,
      String request,
      int index,
      Future<void> gone,
    )
    onConnection,
  ) async {
    final sockets = <Socket>[];
    final server = await upstream((socket, request, index, gone) {
      sockets.add(socket);
      return onConnection(socket, request, index, gone);
    });
    closers.add(() async {
      for (final socket in sockets) {
        socket.destroy();
      }
      await server.close();
    });
    return server;
  }

  Future<HttpServer> serve(
    void Function(HttpRequest request, HttpResponse out) handle,
  ) async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((request) async {
      handle(request, request.response);
      await request.response.close();
    });
    closers.add(() => server.close(force: true));
    return server;
  }

  ResolvedStream stream(int port, {String contentType = 'audio/mpeg'}) =>
      ResolvedStream(
        url: local(port, '/live'),
        finalUrl: local(port, '/live'),
        contentType: contentType,
      );

  Future<HttpClientResponse> fetch(
    Uri url, {
    String method = 'GET',
    Map<String, String> headers = const {},
  }) async {
    final request = await client.openUrl(method, url);
    headers.forEach(request.headers.set);
    return request.close();
  }

  test('serves exactly the audio and publishes the stream title', () async {
    final audio = List.generate(24, (i) => i + 1);
    String? icyRequest;
    final server = await raw((socket, request, index, gone) async {
      icyRequest = request;
      socket.add(
        latin1.encode(
          'ICY 200 OK\r\nicy-metaint: 8\r\nicy-name: Test FM\r\n'
          'content-type: audio/aacp\r\n\r\n',
        ),
      );
      socket.add([
        ...audio.sublist(0, 8),
        ...icyBlock("StreamTitle='One - First';"),
        ...audio.sublist(8, 16),
        0,
        ...audio.sublist(16, 24),
        ...icyBlock("StreamTitle='Two - Second';"),
      ]);
      await socket.flush();
      await gone;
    });
    final url = await relay.openLive(
      'radio:test',
      stream(server.port, contentType: 'audio/aac'),
    );
    expect(url.host, '127.0.0.1');
    expect(url.path, endsWith('/live.aac'));
    expect(relay.live.value, const LiveStreamInfo(mediaId: 'radio:test'));

    final titles = <String?>[];
    void listener() => titles.add(relay.live.value?.title);
    relay.live.addListener(listener);
    addTearDown(() => relay.live.removeListener(listener));

    final response = await fetch(url);
    expect(response.statusCode, 200);
    expect(response.headers.contentType?.mimeType, 'audio/aac');
    expect(response.headers.value('content-length'), isNull);
    expect(response.headers.chunkedTransferEncoding, isFalse);
    expect(await take(response, audio.length), audio);
    expect(icyRequest, contains('Icy-MetaData: 1\r\n'));
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(
      relay.live.value,
      const LiveStreamInfo(
        mediaId: 'radio:test',
        title: 'Two - Second',
        station: 'Test FM',
      ),
    );
    expect(titles, contains('One - First'));
  });

  test(
    'clears stream title to null on subsequent spot-block metadata',
    () async {
      final audio = List.generate(24, (i) => i + 1);
      final server = await raw((socket, request, index, gone) async {
        socket.add(
          latin1.encode(
            'ICY 200 OK\r\nicy-metaint: 8\r\nicy-name: Test FM\r\n'
            'content-type: audio/mpeg\r\n\r\n',
          ),
        );
        socket.add([
          ...audio.sublist(0, 8),
          ...icyBlock("StreamTitle='One - First';"),
          ...audio.sublist(8, 16),
          ...icyBlock(
            'StreamTitle=\'- text="Spot Block End" '
            'amgTrackId="9876543" length="00:00:00"\';',
          ),
          ...audio.sublist(16, 24),
        ]);
        await socket.flush();
        await gone;
      });
      final url = await relay.openLive('radio:clear', stream(server.port));
      final sawTitle = Completer<void>();
      final cleared = Completer<void>();
      final titles = <String?>[];
      void listener() {
        final info = relay.live.value;
        titles.add(info?.title);
        if (info?.title == 'One - First' && !sawTitle.isCompleted) {
          sawTitle.complete();
        } else if (sawTitle.isCompleted &&
            info?.title == null &&
            !cleared.isCompleted) {
          cleared.complete();
        }
      }

      relay.live.addListener(listener);
      addTearDown(() => relay.live.removeListener(listener));

      final response = await fetch(url);
      expect(response.statusCode, 200);
      expect(await take(response, audio.length), audio);
      await cleared.future.timeout(const Duration(seconds: 5));
      expect(
        relay.live.value,
        const LiveStreamInfo(
          mediaId: 'radio:clear',
          title: null,
          station: 'Test FM',
        ),
      );
      expect(titles, containsAllInOrder(['One - First', null]));
    },
  );

  test('reconnects when the upstream drops mid-stream', () async {
    final first = List.generate(100, (i) => i);
    final second = List.generate(100, (i) => 200 - i);
    var connections = 0;
    final server = await raw((socket, request, index, gone) async {
      connections++;
      socket.add(
        latin1.encode('HTTP/1.0 200 OK\r\ncontent-type: audio/mpeg\r\n\r\n'),
      );
      socket.add(index == 0 ? first : second);
      await socket.flush();
      if (index == 0) {
        await socket.close();
      } else {
        await gone;
      }
    });
    final url = await relay.openLive('radio:drop', stream(server.port));
    final response = await fetch(url);
    expect(response.statusCode, 200);
    expect(await take(response, 200), [...first, ...second]);
    expect(connections, 2);
  });

  test('ends the response when reconnecting keeps failing', () async {
    var connections = 0;
    final server = await raw((socket, request, index, gone) async {
      connections++;
      socket.add(latin1.encode('HTTP/1.0 200 OK\r\n\r\n'));
      socket.add([index]);
      await socket.flush();
      await socket.close();
    });
    final url = await relay.openLive('radio:flaky', stream(server.port));
    final response = await fetch(url);
    final body = await take(response, 1000);
    expect(body, [0, 1, 2]);
    expect(connections, 3);
  });

  test('closes the upstream as soon as the engine goes away', () async {
    final upstreamGone = Completer<void>();
    var connections = 0;
    final server = await raw((socket, request, index, gone) async {
      connections++;
      socket.add(
        latin1.encode('HTTP/1.0 200 OK\r\ncontent-type: audio/mpeg\r\n\r\n'),
      );
      final timer = Timer.periodic(const Duration(milliseconds: 10), (_) {
        try {
          socket.add(List.filled(512, 7));
        } catch (_) {}
      });
      await gone;
      timer.cancel();
      upstreamGone.complete();
    });
    final url = await relay.openLive('radio:leave', stream(server.port));
    final response = await fetch(url);
    expect(await take(response, 2048), hasLength(greaterThanOrEqualTo(2048)));
    client.close(force: true);
    await upstreamGone.future.timeout(const Duration(seconds: 5));
    await Future<void>.delayed(const Duration(milliseconds: 200));
    expect(connections, 1);
  });

  test('each request on a session gets its own upstream', () async {
    var connections = 0;
    final server = await raw((socket, request, index, gone) async {
      connections++;
      socket.add(latin1.encode('HTTP/1.0 200 OK\r\n\r\n'));
      socket.add(List.filled(64, index));
      await socket.flush();
      await gone;
    });
    final url = await relay.openLive('radio:twice', stream(server.port));
    expect(StreamRelay.isLiveAddress(url.toString()), isTrue);
    final probe = await take(await fetch(url), 64);
    final play = await take(await fetch(url), 64);
    expect(probe, List.filled(64, 0));
    expect(play, List.filled(64, 1));
    expect(connections, 2);
  });

  group('file session', () {
    final data = List.generate(100, (i) => i);

    Future<HttpServer> fileServer() => serve((request, out) {
      out.headers
        ..set('accept-ranges', 'bytes')
        ..set('content-type', 'audio/mpeg');
      final range = RegExp(
        r'bytes=(\d+)-(\d*)',
      ).firstMatch(request.headers.value('range') ?? '');
      if (range == null) {
        out.contentLength = data.length;
        if (request.method != 'HEAD') out.add(data);
        return;
      }
      final start = int.parse(range.group(1)!);
      final end = range.group(2)!.isEmpty
          ? data.length - 1
          : int.parse(range.group(2)!);
      if (start >= data.length) {
        out
          ..statusCode = 416
          ..headers.set('content-range', 'bytes */${data.length}');
        return;
      }
      out
        ..statusCode = 206
        ..headers.set('content-range', 'bytes $start-$end/${data.length}')
        ..contentLength = end - start + 1;
      out.add(data.sublist(start, end + 1));
    });

    test('passes a range through with 206 and its headers', () async {
      final server = await fileServer();
      final url = await relay.openFile(
        'episode:a:b',
        local(server.port, '/show/episode.mp3'),
      );
      expect(url.path, endsWith('/file.mp3'));
      expect(StreamRelay.isLiveAddress(url.toString()), isFalse);
      final response = await fetch(url, headers: {'range': 'bytes=10-19'});
      expect(response.statusCode, 206);
      expect(response.headers.value('content-range'), 'bytes 10-19/100');
      expect(response.headers.value('accept-ranges'), 'bytes');
      expect(response.headers.contentLength, 10);
      expect(response.headers.contentType?.mimeType, 'audio/mpeg');
      expect(await take(response, 100), data.sublist(10, 20));
    });

    test('closes the upstream when the engine drops a range', () async {
      final upstreamGone = Completer<void>();
      final server = await raw((socket, request, index, gone) async {
        socket.add(
          latin1.encode(
            'HTTP/1.1 200 OK\r\nContent-Length: 100000000\r\n'
            'Accept-Ranges: bytes\r\n\r\n',
          ),
        );
        final timer = Timer.periodic(const Duration(milliseconds: 10), (_) {
          try {
            socket.add(List.filled(1024, 9));
          } catch (_) {}
        });
        await gone;
        timer.cancel();
        upstreamGone.complete();
      });
      final url = await relay.openFile(
        'episode:a:d',
        local(server.port, '/long.mp3'),
      );
      final response = await fetch(url);
      expect(response.headers.contentLength, 100000000);
      expect(await take(response, 4096), hasLength(greaterThanOrEqualTo(4096)));
      client.close(force: true);
      await upstreamGone.future.timeout(const Duration(seconds: 5));
    });

    test('mirrors a whole answer, HEAD and 416', () async {
      final server = await fileServer();
      final url = await relay.openFile(
        'episode:a:c',
        local(server.port, '/episode.mp3'),
      );
      final whole = await fetch(url);
      expect(whole.statusCode, 200);
      expect(whole.headers.contentLength, 100);
      expect(await take(whole, 1000), data);

      final head = await fetch(url, method: 'HEAD');
      expect(head.statusCode, 200);
      expect(head.headers.contentLength, 100);
      expect(await take(head, 1000), isEmpty);

      final beyond = await fetch(url, headers: {'range': 'bytes=200-'});
      expect(beyond.statusCode, 416);
      expect(beyond.headers.value('content-range'), 'bytes */100');
      await take(beyond, 1000);
    });
  });

  test('refuses an unknown token and a closed session', () async {
    final server = await raw((socket, request, index, gone) async {
      socket.add(latin1.encode('HTTP/1.0 200 OK\r\n\r\n'));
      await socket.close();
    });
    final url = await relay.openLive('radio:gone', stream(server.port));
    final unknown = await fetch(
      url.replace(path: '/00112233445566778899aabbccddeeff/live.mp3'),
    );
    expect(unknown.statusCode, 404);
    await take(unknown, 100);
    final bare = await fetch(url.replace(path: '/'));
    expect(bare.statusCode, 404);
    await take(bare, 100);

    await relay.close('radio:gone');
    expect(relay.live.value, isNull);
    final closed = await fetch(url);
    expect(closed.statusCode, 404);
    await take(closed, 100);
  });

  test('answers 502 when the upstream never answers with audio', () async {
    final server = await raw((socket, request, index, gone) async {
      socket.add(
        latin1.encode('HTTP/1.1 404 Not Found\r\nContent-Length: 0\r\n\r\n'),
      );
      await socket.close();
    });
    final url = await relay.openLive('radio:missing', stream(server.port));
    final response = await fetch(url);
    expect(response.statusCode, 502);
    await take(response, 100);
  });

  test('serves an http HLS stream with every address rewritten', () async {
    final segment = List.generate(50, (i) => 255 - i);
    final server = await serve((request, out) {
      switch (request.uri.path) {
        case '/hls/master.m3u8':
          out.headers.set('content-type', 'application/vnd.apple.mpegurl');
          out.write(
            '#EXTM3U\n#EXT-X-STREAM-INF:BANDWIDTH=64000\nlow/index.m3u8\n',
          );
        case '/hls/low/index.m3u8':
          out.headers.set('content-type', 'application/vnd.apple.mpegurl');
          out.write(
            '#EXTM3U\n#EXT-X-TARGETDURATION:4\n'
            '#EXT-X-KEY:METHOD=AES-128,URI="key.bin"\n'
            '#EXTINF:4,\nseg1.ts\n'
            '#EXTINF:4,\nhttp://other.example.com/seg2.ts\n',
          );
        case '/hls/low/seg1.ts':
          out.headers.set('content-type', 'video/mp2t');
          out.add(segment);
        default:
          out.statusCode = 404;
      }
    });
    final root = await relay.openHls(
      'radio:hls',
      local(server.port, '/hls/master.m3u8'),
    );
    final prefix =
        '${root.scheme}://${root.authority}/${root.pathSegments.first}/';
    final master = await fetch(root);
    expect(
      master.headers.contentType?.mimeType,
      'application/vnd.apple.mpegurl',
    );
    final masterText = utf8.decode(await take(master, 1 << 16));
    final variant = masterText
        .split('\n')
        .firstWhere((line) => line.startsWith('http'));
    expect(variant, startsWith(prefix));
    expect(variant, endsWith('.m3u8'));

    final media = utf8.decode(
      await take(await fetch(Uri.parse(variant)), 1 << 16),
    );
    final lines = media.split('\n');
    final entries = lines.where((line) => line.startsWith('http')).toList();
    expect(entries, hasLength(2));
    expect(entries.every((line) => line.startsWith(prefix)), isTrue);
    expect(entries.every((line) => line.endsWith('.ts')), isTrue);
    final key = lines.firstWhere((line) => line.startsWith('#EXT-X-KEY'));
    expect(key, contains('URI="$prefix'));
    expect(media, isNot(contains('other.example.com')));

    final served = await fetch(Uri.parse(entries.first));
    expect(served.statusCode, 200);
    expect(await take(served, 1000), segment);
  });

  test('rewrites playlists and keeps tags without addresses', () {
    final seen = <(Uri, bool)>[];
    final text = StreamRelay.rewriteHlsPlaylist(
      '#EXTM3U\n'
      '#EXT-X-MEDIA:TYPE=AUDIO,GROUP-ID="a",URI="audio/index.m3u8"\n'
      '#EXT-X-STREAM-INF:BANDWIDTH=1\n'
      'video/index\n'
      '#EXT-X-MAP:URI="init.mp4"\n',
      Uri.parse('http://radio.example.com/hls/master.m3u8'),
      (target, playlist) {
        seen.add((target, playlist));
        return 'L${seen.length}';
      },
    );
    expect(
      text,
      '#EXTM3U\n'
      '#EXT-X-MEDIA:TYPE=AUDIO,GROUP-ID="a",URI="L1"\n'
      '#EXT-X-STREAM-INF:BANDWIDTH=1\n'
      'L2\n'
      '#EXT-X-MAP:URI="L3"\n',
    );
    expect(seen, [
      (Uri.parse('http://radio.example.com/hls/audio/index.m3u8'), true),
      (Uri.parse('http://radio.example.com/hls/video/index'), true),
      (Uri.parse('http://radio.example.com/hls/init.mp4'), false),
    ]);
  });
}
