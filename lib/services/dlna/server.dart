import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:mornye/services/dlna/catalog.dart';
import 'package:mornye/services/dlna/discovery.dart';
import 'package:mornye/services/dlna/upnp.dart';

abstract interface class DlnaInput {
  int get size;
  Future<Uint8List> read(int offset, int count);
  Future<void> close();
}

class LocalAudioInput implements DlnaInput {
  LocalAudioInput._(this.file, this.size);

  static Future<LocalAudioInput> open(String path) async {
    if (await FileSystemEntity.type(path, followLinks: false) !=
        FileSystemEntityType.file) {
      throw const FileSystemException('Audio file unavailable');
    }
    final file = await File(path).open();
    try {
      return LocalAudioInput._(file, await file.length());
    } on Object {
      await file.close();
      rethrow;
    }
  }

  final RandomAccessFile file;
  @override
  final int size;
  @override
  Future<Uint8List> read(int offset, int count) async {
    await file.setPosition(offset);
    return file.read(count);
  }

  @override
  Future<void> close() => file.close();
}

({int start, int end})? _range(String header, int size) {
  final match = RegExp(r'^bytes=(\d*)-(\d*)$').firstMatch(header.trim());
  if (match == null) return null;
  final first = match[1]!;
  final last = match[2]!;
  final start = first.isEmpty
      ? max(0, size - (int.tryParse(last) ?? 0))
      : int.tryParse(first);
  final end = last.isEmpty || first.isEmpty ? size - 1 : int.tryParse(last);
  if (start == null || end == null || start > end || start >= size) return null;
  return (start: start, end: min(size - 1, end));
}

String _uuid() {
  final random = Random.secure();
  final bytes = List.generate(16, (_) => random.nextInt(256));
  bytes[6] = 0x40 | (bytes[6] & 15);
  bytes[8] = 0x80 | (bytes[8] & 63);
  final hex = bytes.map((n) => n.toRadixString(16).padLeft(2, '0')).join();
  return '${hex.substring(0, 8)}-${hex.substring(8, 12)}-${hex.substring(12, 16)}-'
      '${hex.substring(16, 20)}-${hex.substring(20)}';
}

class DlnaServer {
  DlnaServer(this._catalog, {required this.open});

  final Future<DlnaInput> Function(String path) open;
  DlnaCatalog _catalog;
  HttpServer? _http;
  DlnaDiscovery? _discovery;
  int _revision = 1;
  int _busy = 0;
  final _session = _uuid();
  late final String base;

  void update(DlnaCatalog catalog) {
    _catalog = catalog;
    _revision++;
  }

  Future<void> start(WifiSubnet wifi, void Function() onLost) async {
    final server = await HttpServer.bind(wifi.address, 0);
    _http = server;
    server.idleTimeout = const Duration(seconds: 20);
    base = 'http://${wifi.address.address}:${server.port}/$_session';
    server.listen(
      (request) => unawaited(_handle(request, wifi)),
      onError: (Object _) => onLost(),
    );
    if (wifi.address.isLoopback) return;
    try {
      final discovery = DlnaDiscovery('uuid:$_session', '$base/device.xml');
      _discovery = discovery;
      await discovery.start(wifi, onLost);
      if (_http == null) discovery.close();
    } on Object {
      await close();
      rethrow;
    }
  }

  Future<void> close() async {
    _discovery?.close();
    final server = _http;
    _http = null;
    await server?.close(force: true);
  }

  Future<void> _handle(HttpRequest request, WifiSubnet wifi) async {
    final response = request.response;
    _busy++;
    try {
      final peer = request.connectionInfo?.remoteAddress;
      final parts = request.uri.pathSegments;
      final host = request.headers.value(HttpHeaders.hostHeader);
      if (_http == null ||
          peer == null ||
          !wifi.contains(peer) ||
          host != null && host != Uri.parse(base).authority ||
          parts.length < 2 ||
          parts.first != _session) {
        response.statusCode = 404;
        return;
      }
      if (_busy > 12) {
        response.statusCode = 503;
        return;
      }
      final route = parts[1];
      if (request.method == 'POST' &&
          parts.length == 2 &&
          (route == 'content' || route == 'connection')) {
        final body = BytesBuilder(copy: false);
        await for (final chunk in request.timeout(const Duration(seconds: 5))) {
          if (body.length + chunk.length > 32768) {
            response.statusCode = 413;
            response.persistentConnection = false;
            return;
          }
          body.add(chunk);
        }
        final reply = soapReply(
          route,
          utf8.decode(body.takeBytes()),
          base,
          _catalog,
          _revision,
        );
        response.statusCode = reply.status;
        _xml(response, reply.xml);
        return;
      }
      if (request.method != 'GET' && request.method != 'HEAD') {
        response.statusCode = 405;
        return;
      }
      if (route == 'audio' && parts.length == 3) {
        final song = _catalog.resources[parts.last];
        if (song != null) {
          await _stream(request, response, song);
          return;
        }
      } else if (parts.length == 2 && route.endsWith('.xml')) {
        final xml = route == 'device.xml'
            ? deviceDescription('uuid:$_session', base)
            : serviceDescription(route.substring(0, route.length - 4));
        if (xml != null) {
          _xml(response, xml);
          return;
        }
      }
      response.statusCode = 404;
    } on Object {
      try {
        response.statusCode = 400;
      } on StateError {
        // The receiver stopped reading a response that was already sent.
      }
    } finally {
      _busy--;
      try {
        await response.close();
      } on Object {
        // A seek often closes the previous connection first.
      }
    }
  }

  void _xml(HttpResponse response, String body) {
    final bytes = utf8.encode(body);
    response.headers.contentType = ContentType('text', 'xml', charset: 'utf-8');
    response.contentLength = bytes.length;
    response.add(bytes);
  }

  Future<void> _stream(
    HttpRequest request,
    HttpResponse response,
    DlnaSong song,
  ) async {
    final DlnaInput input;
    try {
      input = await open(song.source);
    } on Object {
      response.statusCode = 404;
      return;
    }
    try {
      final size = input.size;
      final header = request.headers.value(HttpHeaders.rangeHeader);
      final range = header == null ? null : _range(header, size);
      response.headers
        ..set('Accept-Ranges', 'bytes')
        ..set('transferMode.dlna.org', 'Streaming')
        ..set(
          'contentFeatures.dlna.org',
          'DLNA.ORG_OP=01;DLNA.ORG_CI=0;DLNA.ORG_FLAGS=01700000000000000000000000000000',
        );
      if (header != null && range == null) {
        response.statusCode = 416;
        response.headers.set('Content-Range', 'bytes */$size');
        return;
      }
      var offset = range?.start ?? 0;
      final end = range?.end ?? size - 1;
      if (range != null) {
        response.statusCode = 206;
        response.headers.set('Content-Range', 'bytes $offset-$end/$size');
      }
      response.headers.contentType = ContentType.parse(song.mime);
      response.contentLength = end - offset + 1;
      if (request.method == 'HEAD') return;
      while (_http != null && offset <= end) {
        final chunk = await input.read(
          offset,
          min(256 * 1024, end - offset + 1),
        );
        if (chunk.isEmpty || _http == null) break;
        response.add(chunk);
        await response.flush().timeout(const Duration(seconds: 30));
        offset += chunk.length;
      }
    } finally {
      await input.close();
    }
  }
}
