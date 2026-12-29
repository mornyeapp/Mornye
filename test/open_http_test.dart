import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/constants/app_info.dart';
import 'package:mornye/services/streaming/open_http.dart';

/// A loopback server that hands each request head to [onRequest] with the
/// raw socket, for answers no HTTP server library would write.
Future<ServerSocket> rawServer(
  FutureOr<void> Function(Socket socket, String request) onRequest,
) async {
  final server = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
  server.listen((socket) {
    final buffer = <int>[];
    var answered = false;
    socket.listen((data) {
      if (answered) return;
      buffer.addAll(data);
      final text = latin1.decode(buffer);
      if (!text.contains('\r\n\r\n')) return;
      answered = true;
      unawaited(Future.sync(() => onRequest(socket, text)));
    }, onError: (Object _) {});
  });
  return server;
}

Future<HttpServer> httpServer(
  FutureOr<void> Function(HttpRequest request) handle,
) async {
  final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
  server.listen((request) async {
    await handle(request);
    await request.response.close();
  });
  return server;
}

Future<List<int>> collect(Stream<List<int>> body) =>
    body.fold(<int>[], (bytes, chunk) => bytes..addAll(chunk));

Uri local(int port, String path) => Uri.parse('http://127.0.0.1:$port$path');

Future<void> pause([int ms = 15]) =>
    Future<void>.delayed(Duration(milliseconds: ms));

void main() {
  final servers = <Object>[];
  final sockets = <Socket>[];

  tearDown(() async {
    for (final socket in sockets) {
      socket.destroy();
    }
    sockets.clear();
    for (final server in servers) {
      if (server is ServerSocket) await server.close();
      if (server is HttpServer) await server.close(force: true);
    }
    servers.clear();
  });

  Future<ServerSocket> raw(
    FutureOr<void> Function(Socket socket, String request) onRequest,
  ) async {
    final server = await rawServer((socket, request) {
      sockets.add(socket);
      return onRequest(socket, request);
    });
    servers.add(server);
    return server;
  }

  Future<HttpServer> serve(
    FutureOr<void> Function(HttpRequest request) handle,
  ) async {
    final server = await httpServer(handle);
    servers.add(server);
    return server;
  }

  test('reads a response with an ICY status line', () async {
    final server = await raw((socket, _) async {
      socket.add(
        latin1.encode(
          'ICY 200 OK\r\nicy-name: Test Station\r\n'
          'Content-Type: audio/mpeg\r\nicy-metaint:16\r\n\r\n',
        ),
      );
      socket.add(List.generate(10, (i) => i + 1));
      await socket.flush();
      await socket.close();
    });
    final response = await OpenHttp().get(local(server.port, '/'));
    expect(response.statusCode, 200);
    expect(response.isIcy, isTrue);
    expect(response.headers['icy-name'], 'Test Station');
    expect(response.headers['icy-metaint'], '16');
    expect(response.contentType, 'audio/mpeg');
    expect(await collect(response.body), List.generate(10, (i) => i + 1));
  });

  test('reads an ICY head with bare line feeds', () async {
    final server = await raw((socket, _) async {
      socket.add(latin1.encode('ICY 200 OK\nicy-br:128\n\nAUDIO'));
      await socket.flush();
      await socket.close();
    });
    final response = await OpenHttp().get(local(server.port, '/'));
    expect(response.statusCode, 200);
    expect(response.headers['icy-br'], '128');
    expect(utf8.decode(await collect(response.body)), 'AUDIO');
  });

  test('sends the app user agent, close and the given headers', () async {
    final request = Completer<String>();
    final server = await raw((socket, text) async {
      request.complete(text);
      socket.add(latin1.encode('HTTP/1.0 204 No Content\r\n\r\n'));
      await socket.close();
    });
    final response = await OpenHttp().get(
      local(server.port, '/path/file.mp3?q=1'),
      headers: {'X-Extra': 'yes'},
    );
    expect(response.statusCode, 204);
    expect(await collect(response.body), isEmpty);
    final text = await request.future;
    expect(text, startsWith('GET /path/file.mp3?q=1 HTTP/1.1\r\n'));
    expect(text, contains('Host: 127.0.0.1:${server.port}\r\n'));
    expect(
      text,
      contains('User-Agent: ${AppInfo.appName}/${AppInfo.version}\r\n'),
    );
    expect(text, contains('Connection: close\r\n'));
    expect(text, contains('Accept: */*\r\n'));
    expect(text, contains('X-Extra: yes\r\n'));
  });

  test('decodes a chunked body split at awkward places', () async {
    final server = await raw((socket, _) async {
      for (final piece in [
        'HTTP/1.1 200 OK\r\nTransfer-Encoding: chunked\r\n\r\n5\r\nhel',
        'lo\r\n6;name=x\r',
        '\n world\r\n0\r\n',
        'Trailer: x\r\n\r\n',
      ]) {
        socket.add(latin1.encode(piece));
        await socket.flush();
        await pause();
      }
      // The socket stays open: the last chunk alone ends the body.
    });
    final response = await OpenHttp().get(local(server.port, '/'));
    final body = await collect(
      response.body,
    ).timeout(const Duration(seconds: 5));
    expect(utf8.decode(body), 'hello world');
  });

  test('stops a sized body at its length', () async {
    final server = await raw((socket, _) async {
      socket.add(
        latin1.encode('HTTP/1.1 200 OK\r\nContent-Length: 5\r\n\r\nabcdeEXTRA'),
      );
      await socket.flush();
    });
    final response = await OpenHttp().get(local(server.port, '/'));
    expect(response.contentLength, 5);
    final body = await collect(
      response.body,
    ).timeout(const Duration(seconds: 5));
    expect(utf8.decode(body), 'abcde');
  });

  test('reports a body cut short of its length', () async {
    final server = await raw((socket, _) async {
      socket.add(
        latin1.encode('HTTP/1.1 200 OK\r\nContent-Length: 10\r\n\r\nabc'),
      );
      await socket.flush();
      await socket.close();
    });
    final response = await OpenHttp().get(local(server.port, '/'));
    await expectLater(
      collect(response.body),
      throwsA(
        isA<OpenHttpException>().having(
          (error) => error.kind,
          'kind',
          OpenHttpFailure.badResponse,
        ),
      ),
    );
  });

  test('refuses an answer that is not HTTP', () async {
    final server = await raw((socket, _) async {
      socket.add(latin1.encode('garbage here\r\n\r\n'));
      await socket.close();
    });
    await expectLater(
      OpenHttp().get(local(server.port, '/')),
      throwsA(
        isA<OpenHttpException>().having(
          (error) => error.kind,
          'kind',
          OpenHttpFailure.badResponse,
        ),
      ),
    );
  });

  test('follows a relative redirect and reports the final URL', () async {
    final server = await serve((request) {
      switch (request.uri.path) {
        case '/a/start':
          request.response
            ..statusCode = 302
            ..headers.set('location', 'next?x=1');
        case '/a/next':
          request.response.write('done ${request.uri.query}');
      }
    });
    final response = await OpenHttp().get(local(server.port, '/a/start'));
    expect(response.statusCode, 200);
    expect(response.finalUrl, local(server.port, '/a/next?x=1'));
    expect(utf8.decode(await collect(response.body)), 'done x=1');
  });

  test('follows redirects between http and https', () async {
    late HttpServer server;
    server = await serve((request) {
      final secure = request.headers.host == 'secure.example.com';
      switch (request.uri.path) {
        case '/up' when secure:
          request.response
            ..statusCode = 307
            ..headers.set('location', 'http://127.0.0.1:${server.port}/hop');
        case '/hop' when !secure:
          request.response
            ..statusCode = 301
            ..headers.set('location', 'https://secure.example.com/landing');
        case '/landing' when secure:
          request.response.write('secure');
        default:
          request.response.statusCode = 404;
      }
    });
    final seen = <String>[];
    final http = OpenHttp(
      connector: (url, timeout) {
        seen.add('${url.scheme}://${url.host}');
        // Stands in for TLS: the loopback server answers for the host.
        return Socket.connect(InternetAddress.loopbackIPv4, server.port);
      },
    );
    final response = await http.get(Uri.parse('https://secure.example.com/up'));
    expect(response.statusCode, 200);
    expect(response.finalUrl, Uri.parse('https://secure.example.com/landing'));
    expect(utf8.decode(await collect(response.body)), 'secure');
    expect(seen, [
      'https://secure.example.com',
      'http://127.0.0.1',
      'https://secure.example.com',
    ]);
  });

  test('gives up past the redirect limit', () async {
    var requests = 0;
    final server = await serve((request) {
      requests++;
      request.response
        ..statusCode = 302
        ..headers.set('location', '/loop');
    });
    await expectLater(
      OpenHttp().get(local(server.port, '/loop'), maxRedirects: 3),
      throwsA(
        isA<OpenHttpException>().having(
          (error) => error.kind,
          'kind',
          OpenHttpFailure.tooManyRedirects,
        ),
      ),
    );
    expect(requests, 4);
  });

  test('decodes gzip text by its charset', () async {
    String? acceptEncoding;
    final server = await serve((request) {
      acceptEncoding = request.headers.value('accept-encoding');
      request.response.headers
        ..set('content-type', 'text/xml; charset=utf-8')
        ..set('content-encoding', 'gzip');
      request.response.add(gzip.encode(utf8.encode('<feed>ünïcode</feed>')));
    });
    final body = await OpenHttp().fetch(local(server.port, '/feed'));
    expect(body.text, '<feed>ünïcode</feed>');
    expect(acceptEncoding, contains('gzip'));
  });

  test('falls back to latin1 for text that is not utf-8', () async {
    final server = await serve((request) {
      if (request.uri.path == '/declared') {
        request.response.headers.set(
          'content-type',
          'text/plain; charset=ISO-8859-1',
        );
        request.response.add([0x43, 0xC3, 0xA9]);
      } else {
        request.response.headers.set('content-type', 'text/plain');
        request.response.add([0x43, 0x61, 0x66, 0xE9]);
      }
    });
    final http = OpenHttp();
    expect((await http.fetch(local(server.port, '/guess'))).text, 'Café');
    expect((await http.fetch(local(server.port, '/declared'))).text, 'CÃ©');
  });

  test('stops at the size cap', () async {
    final server = await serve((request) {
      switch (request.uri.path) {
        case '/sized':
          request.response.contentLength = 1000;
          request.response.add(List.filled(1000, 65));
        case '/chunked':
          request.response.add(List.filled(1000, 65));
        case '/inflates':
          request.response.headers.set('content-encoding', 'gzip');
          request.response.add(gzip.encode(List.filled(100000, 0)));
      }
    });
    final http = OpenHttp();
    for (final path in ['/sized', '/chunked', '/inflates']) {
      await expectLater(
        http.fetch(local(server.port, path), maxBytes: 500),
        throwsA(
          isA<OpenHttpException>().having(
            (error) => error.kind,
            'kind',
            OpenHttpFailure.tooLarge,
          ),
        ),
        reason: path,
      );
    }
    final body = await http.fetch(local(server.port, '/sized'), maxBytes: 1000);
    expect(body.bytes, hasLength(1000));
  });

  test('reports a status outside 2xx from fetch', () async {
    final server = await serve((request) => request.response.statusCode = 404);
    await expectLater(
      OpenHttp().fetch(local(server.port, '/missing')),
      throwsA(
        isA<OpenHttpException>()
            .having((error) => error.kind, 'kind', OpenHttpFailure.badResponse)
            .having((error) => error.statusCode, 'status', 404),
      ),
    );
  });

  test('answers HEAD with headers and no body', () async {
    final server = await serve((request) {
      request.response.contentLength = 100;
      if (request.method != 'HEAD') request.response.add(List.filled(100, 1));
    });
    final response = await OpenHttp().head(local(server.port, '/file'));
    expect(response.statusCode, 200);
    expect(response.contentLength, 100);
    expect(await collect(response.body), isEmpty);
  });

  test('times out when no head arrives', () async {
    final server = await raw((socket, _) {});
    await expectLater(
      OpenHttp().get(
        local(server.port, '/'),
        timeout: const Duration(milliseconds: 200),
      ),
      throwsA(
        isA<OpenHttpException>().having(
          (error) => error.kind,
          'kind',
          OpenHttpFailure.timeout,
        ),
      ),
    );
  });

  test('reports a refused connection', () async {
    final closed = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    final port = closed.port;
    await closed.close();
    await expectLater(
      OpenHttp().get(local(port, '/')),
      throwsA(
        isA<OpenHttpException>().having(
          (error) => error.kind,
          'kind',
          OpenHttpFailure.connect,
        ),
      ),
    );
  });
}
