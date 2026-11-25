import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:mornye/constants/app_info.dart';

/// Why an [OpenHttp] request failed.
enum OpenHttpFailure {
  dns,
  connect,
  tls,
  timeout,
  tooManyRedirects,
  badResponse,
  tooLarge,
}

/// A failed [OpenHttp] request, typed so a later screen can word it.
class OpenHttpException implements Exception {
  const OpenHttpException(this.kind, {this.url, this.statusCode, this.message});

  final OpenHttpFailure kind;
  final Uri? url;

  /// The status the server answered with, for a [OpenHttpFailure.badResponse]
  /// that came from a status rather than from broken framing.
  final int? statusCode;
  final String? message;

  @override
  String toString() {
    final status = statusCode == null ? '' : ' $statusCode';
    final where = url == null ? '' : ' $url';
    final detail = message == null ? '' : ': $message';
    return 'OpenHttpException(${kind.name}$status$where$detail)';
  }
}

/// Opens the connection for [url]: plain TCP for http, TLS for https.
typedef OpenHttpConnector = Future<Socket> Function(Uri url, Duration timeout);

/// The default [OpenHttpConnector]: a name lookup, a TCP connection to the
/// first address that answers, then TLS with SNI and the platform's normal
/// certificate checks for https.
Future<Socket> openHttpSocket(Uri url, Duration timeout) async {
  final host = url.host;
  final literal = InternetAddress.tryParse(host);
  List<InternetAddress> addresses;
  if (literal != null) {
    addresses = [literal];
  } else {
    try {
      addresses = await InternetAddress.lookup(host).timeout(timeout);
    } on TimeoutException {
      throw OpenHttpException(OpenHttpFailure.timeout, url: url);
    } on SocketException catch (error) {
      throw OpenHttpException(
        OpenHttpFailure.dns,
        url: url,
        message: error.message,
      );
    }
    if (addresses.isEmpty) {
      throw OpenHttpException(OpenHttpFailure.dns, url: url);
    }
  }
  Socket? socket;
  SocketException? lastError;
  for (final address in addresses) {
    try {
      socket = await Socket.connect(address, url.port, timeout: timeout);
      break;
    } on SocketException catch (error) {
      lastError = error;
    }
  }
  if (socket == null) {
    final timedOut = lastError?.message.contains('timed out') ?? false;
    throw OpenHttpException(
      timedOut ? OpenHttpFailure.timeout : OpenHttpFailure.connect,
      url: url,
      message: lastError?.message,
    );
  }
  if (url.scheme != 'https') return socket;
  try {
    return await SecureSocket.secure(socket, host: host).timeout(timeout);
  } on TimeoutException {
    socket.destroy();
    throw OpenHttpException(OpenHttpFailure.timeout, url: url);
  } on TlsException catch (error) {
    socket.destroy();
    throw OpenHttpException(
      OpenHttpFailure.tls,
      url: url,
      message: error.message,
    );
  } on SocketException catch (error) {
    socket.destroy();
    throw OpenHttpException(
      OpenHttpFailure.connect,
      url: url,
      message: error.message,
    );
  }
}

/// A response head with its body still on the wire.
class OpenHttpResponse {
  OpenHttpResponse({
    required this.statusCode,
    this.reasonPhrase = '',
    required this.headers,
    required this.body,
    required this.finalUrl,
    this.isIcy = false,
    Future<void> Function()? onClose,
  }) : _onClose = onClose;

  final int statusCode;
  final String reasonPhrase;

  /// Header names in lower case; repeated headers joined with ", ".
  final Map<String, String> headers;

  /// The decoded body (chunked framing removed, content encoding kept).
  /// Listening once is allowed; cancelling closes the connection.
  final Stream<List<int>> body;

  /// Where the response came from after redirects.
  final Uri finalUrl;

  /// Whether the server answered with an `ICY` status line.
  final bool isIcy;
  final Future<void> Function()? _onClose;

  bool get isSuccess => statusCode >= 200 && statusCode < 300;
  String? get contentType => headers['content-type'];

  int? get contentLength {
    final value = headers['content-length'];
    if (value == null) return null;
    final length = int.tryParse(value.split(',').first.trim());
    return length == null || length < 0 ? null : length;
  }

  /// Drops the connection, whether or not the body was read.
  Future<void> close() async => _onClose?.call();
}

/// A whole response body read into memory.
class OpenHttpBody {
  const OpenHttpBody({
    required this.statusCode,
    required this.headers,
    required this.finalUrl,
    required this.bytes,
  });

  final int statusCode;
  final Map<String, String> headers;
  final Uri finalUrl;

  /// The body after content decoding.
  final Uint8List bytes;

  String? get contentType => headers['content-type'];

  /// The body as text, by the declared charset.
  String get text => decodeHttpText(bytes, contentType);
}

/// Decodes [bytes] by the charset in [contentType]: utf-8 by default, latin1
/// when declared or when the bytes are not valid utf-8.
String decodeHttpText(List<int> bytes, String? contentType) {
  var start = 0;
  if (bytes.length >= 3 &&
      bytes[0] == 0xEF &&
      bytes[1] == 0xBB &&
      bytes[2] == 0xBF) {
    start = 3;
  }
  final body = start == 0 ? bytes : bytes.sublist(start);
  final charset = RegExp(
    r'''charset\s*=\s*["']?([^"';\s]+)''',
    caseSensitive: false,
  ).firstMatch(contentType ?? '')?.group(1)?.toLowerCase();
  const latin = {
    'iso-8859-1',
    'iso8859-1',
    'latin1',
    'latin-1',
    'windows-1252',
    'cp1252',
    'us-ascii',
    'ascii',
  };
  if (start == 0 && latin.contains(charset)) {
    return latin1.decode(body, allowInvalid: true);
  }
  try {
    return utf8.decode(body);
  } on FormatException {
    return latin1.decode(body, allowInvalid: true);
  }
}

/// A minimal HTTP/1.1 client on raw sockets. It reads servers that answer
/// with an `ICY` status line, and plain http where the platform's own
/// clients refuse it.
class OpenHttp {
  OpenHttp({OpenHttpConnector? connector, String? userAgent})
    : _connect = connector ?? openHttpSocket,
      userAgent = userAgent ?? '${AppInfo.appName}/${AppInfo.version}';

  static const defaultTimeout = Duration(seconds: 15);
  static const defaultMaxBytes = 16 << 20;
  static const _redirectStatuses = {301, 302, 303, 307, 308};

  final OpenHttpConnector _connect;
  final String userAgent;

  /// Opens [url]. [timeout] bounds connecting and the response head;
  /// [idleTimeout] (default [timeout]) bounds each wait for body bytes.
  Future<OpenHttpResponse> get(
    Uri url, {
    Map<String, String> headers = const {},
    int maxRedirects = 8,
    Duration timeout = defaultTimeout,
    Duration? idleTimeout,
  }) => send(
    'GET',
    url,
    headers: headers,
    maxRedirects: maxRedirects,
    timeout: timeout,
    idleTimeout: idleTimeout,
  );

  Future<OpenHttpResponse> head(
    Uri url, {
    Map<String, String> headers = const {},
    int maxRedirects = 8,
    Duration timeout = defaultTimeout,
  }) => send(
    'HEAD',
    url,
    headers: headers,
    maxRedirects: maxRedirects,
    timeout: timeout,
  );

  /// Sends [method] to [url], following redirects across http and https.
  Future<OpenHttpResponse> send(
    String method,
    Uri url, {
    Map<String, String> headers = const {},
    int maxRedirects = 8,
    Duration timeout = defaultTimeout,
    Duration? idleTimeout,
  }) async {
    if (!_isWebUrl(url)) {
      throw ArgumentError.value(url, 'url', 'needs an http or https URL');
    }
    var current = url.removeFragment();
    var verb = method.toUpperCase();
    var sent = Map<String, String>.of(headers);
    for (var redirects = 0; ; redirects++) {
      final response = await _exchange(
        verb,
        current,
        sent,
        timeout,
        idleTimeout ?? timeout,
      );
      final location = response.headers['location']?.trim();
      if (!_redirectStatuses.contains(response.statusCode) ||
          location == null ||
          location.isEmpty) {
        return response;
      }
      await response.close();
      if (redirects >= maxRedirects) {
        throw OpenHttpException(
          OpenHttpFailure.tooManyRedirects,
          url: current,
          statusCode: response.statusCode,
        );
      }
      final target = Uri.tryParse(location);
      final next = target == null ? null : current.resolveUri(target);
      if (next == null || !_isWebUrl(next)) {
        throw OpenHttpException(
          OpenHttpFailure.badResponse,
          url: current,
          statusCode: response.statusCode,
          message: 'unusable redirect',
        );
      }
      if (response.statusCode == 303 && verb != 'HEAD') verb = 'GET';
      if (next.host != current.host) {
        sent = {
          for (final entry in sent.entries)
            if (entry.key.toLowerCase() != 'authorization')
              entry.key: entry.value,
        };
      }
      current = next.removeFragment();
    }
  }

  /// Reads the whole body of [url] into memory, decoding gzip or deflate.
  /// Throws [OpenHttpFailure.badResponse] for a status outside 2xx and
  /// [OpenHttpFailure.tooLarge] past [maxBytes] decoded bytes.
  Future<OpenHttpBody> fetch(
    Uri url, {
    Map<String, String> headers = const {},
    int maxBytes = defaultMaxBytes,
    Duration timeout = defaultTimeout,
  }) async {
    final response = await get(
      url,
      headers: {'Accept-Encoding': 'gzip', ...headers},
      timeout: timeout,
    );
    try {
      if (!response.isSuccess) {
        throw OpenHttpException(
          OpenHttpFailure.badResponse,
          url: response.finalUrl,
          statusCode: response.statusCode,
        );
      }
      final encoding = response.headers['content-encoding']
          ?.trim()
          .toLowerCase();
      final declared = response.contentLength;
      if ((encoding == null || encoding == 'identity') &&
          declared != null &&
          declared > maxBytes) {
        throw OpenHttpException(OpenHttpFailure.tooLarge, url: url);
      }
      var stream = response.body;
      if (encoding == 'gzip' || encoding == 'x-gzip') {
        stream = stream.transform(gzip.decoder);
      } else if (encoding == 'deflate') {
        stream = stream.transform(zlib.decoder);
      }
      final builder = BytesBuilder(copy: false);
      await for (final chunk in stream) {
        if (builder.length + chunk.length > maxBytes) {
          throw OpenHttpException(OpenHttpFailure.tooLarge, url: url);
        }
        builder.add(chunk);
      }
      return OpenHttpBody(
        statusCode: response.statusCode,
        headers: response.headers,
        finalUrl: response.finalUrl,
        bytes: builder.takeBytes(),
      );
    } on FormatException catch (error) {
      throw OpenHttpException(
        OpenHttpFailure.badResponse,
        url: url,
        message: error.message,
      );
    } on FileSystemException catch (error) {
      // dart:io reports broken compressed data this way.
      throw OpenHttpException(
        OpenHttpFailure.badResponse,
        url: url,
        message: error.message,
      );
    } finally {
      await response.close();
    }
  }

  Future<Uint8List> getBytes(
    Uri url, {
    int maxBytes = defaultMaxBytes,
    Map<String, String> headers = const {},
    Duration timeout = defaultTimeout,
  }) async => (await fetch(
    url,
    headers: headers,
    maxBytes: maxBytes,
    timeout: timeout,
  )).bytes;

  Future<String> getText(
    Uri url, {
    int maxBytes = defaultMaxBytes,
    Map<String, String> headers = const {},
    Duration timeout = defaultTimeout,
  }) async => (await fetch(
    url,
    headers: headers,
    maxBytes: maxBytes,
    timeout: timeout,
  )).text;

  static bool _isWebUrl(Uri url) =>
      (url.scheme == 'http' || url.scheme == 'https') && url.host.isNotEmpty;

  Future<OpenHttpResponse> _exchange(
    String method,
    Uri url,
    Map<String, String> headers,
    Duration timeout,
    Duration idleTimeout,
  ) async {
    final Socket socket;
    try {
      socket = await _connect(url, timeout);
    } on OpenHttpException {
      rethrow;
    } on TimeoutException {
      throw OpenHttpException(OpenHttpFailure.timeout, url: url);
    } on TlsException catch (error) {
      throw OpenHttpException(
        OpenHttpFailure.tls,
        url: url,
        message: error.message,
      );
    } on SocketException catch (error) {
      throw OpenHttpException(
        OpenHttpFailure.connect,
        url: url,
        message: error.message,
      );
    }
    socket.done.ignore();
    try {
      socket.add(utf8.encode(_requestHead(method, url, headers)));
    } catch (_) {
      socket.destroy();
      throw OpenHttpException(OpenHttpFailure.connect, url: url);
    }
    return _ResponseReader(socket, url, method, timeout, idleTimeout).start();
  }

  String _requestHead(String method, Uri url, Map<String, String> headers) {
    final target = StringBuffer(url.path.isEmpty ? '/' : url.path);
    if (url.hasQuery) target.write('?${url.query}');
    final defaultPort = url.scheme == 'https' ? 443 : 80;
    final host = url.host.contains(':') ? '[${url.host}]' : url.host;
    final fields = <String, MapEntry<String, String>>{};
    void put(String name, String value) =>
        fields[name.toLowerCase()] = MapEntry(name, value);
    put('Host', url.port == defaultPort ? host : '$host:${url.port}');
    put('User-Agent', userAgent);
    put('Accept', '*/*');
    if (url.userInfo.isNotEmpty) {
      final credentials = Uri.decodeComponent(url.userInfo);
      put('Authorization', 'Basic ${base64.encode(utf8.encode(credentials))}');
    }
    for (final entry in headers.entries) {
      if (entry.key.toLowerCase() == 'host') continue;
      put(entry.key, entry.value.replaceAll(RegExp(r'[\r\n]'), ' '));
    }
    put('Connection', 'close');
    final head = StringBuffer('$method $target HTTP/1.1\r\n');
    for (final field in fields.values) {
      head.write('${field.key}: ${field.value}\r\n');
    }
    head.write('\r\n');
    return head.toString();
  }
}

/// Reads one response off a socket: the head first, then a body stream that
/// keeps backpressure and drops the socket when cancelled.
class _ResponseReader {
  _ResponseReader(
    this._socket,
    this._url,
    this._method,
    this._headTimeout,
    this._idleTimeout,
  );

  static const _maxHead = 64 << 10;

  final Socket _socket;
  final Uri _url;
  final String _method;
  final Duration _headTimeout;
  final Duration _idleTimeout;
  final _head = Completer<OpenHttpResponse>();
  final _headBytes = BytesBuilder();
  late final StreamSubscription<Uint8List> _subscription;
  StreamController<List<int>>? _body;
  _BodyDecoder? _decoder;
  Timer? _timer;
  bool _ended = false;

  Future<OpenHttpResponse> start() {
    _subscription = _socket.listen(
      _onData,
      onError: _onError,
      onDone: _onDone,
      cancelOnError: true,
    );
    _arm(_headTimeout);
    return _head.future;
  }

  void _arm(Duration duration) {
    _timer?.cancel();
    _timer = Timer(duration, _onTimeout);
  }

  void _onData(Uint8List data) {
    if (_ended) return;
    if (_body != null) {
      _arm(_idleTimeout);
      _feed(data);
      return;
    }
    _headBytes.add(data);
    final bytes = _headBytes.toBytes();
    final end = _headEnd(bytes);
    if (end == null) {
      if (bytes.length > _maxHead) {
        _failHead(const OpenHttpException(OpenHttpFailure.badResponse));
      }
      return;
    }
    final parsed = _parseHead(latin1.decode(bytes.sublist(0, end.$1)));
    if (parsed == null) {
      _failHead(
        OpenHttpException(
          OpenHttpFailure.badResponse,
          url: _url,
          message: 'not an HTTP response',
        ),
      );
      return;
    }
    final rest = Uint8List.sublistView(bytes, end.$2);
    if (parsed.status >= 100 && parsed.status < 200 && parsed.status != 101) {
      // An interim answer: the real head follows.
      _headBytes.clear();
      if (rest.isNotEmpty) _onData(Uint8List.fromList(rest));
      return;
    }
    _decoder = _decoderFor(parsed.status, parsed.headers);
    _body = StreamController<List<int>>(
      onListen: _resume,
      onPause: _pause,
      onResume: _resume,
      onCancel: _shutdown,
    );
    _subscription.pause();
    _timer?.cancel();
    _head.complete(
      OpenHttpResponse(
        statusCode: parsed.status,
        reasonPhrase: parsed.reason,
        headers: parsed.headers,
        body: _body!.stream,
        finalUrl: _url,
        isIcy: parsed.icy,
        onClose: _shutdown,
      ),
    );
    if (rest.isNotEmpty) {
      _feed(Uint8List.fromList(rest));
    } else if (_decoder!.canEnd && _decoder is! _UntilClose) {
      _finish();
    }
  }

  void _pause() {
    _timer?.cancel();
    if (!_ended) _subscription.pause();
  }

  void _resume() {
    if (_ended) return;
    _arm(_idleTimeout);
    _subscription.resume();
  }

  void _feed(Uint8List data) {
    try {
      final done = _decoder!.add(data, (chunk) {
        if (chunk.isNotEmpty) _body!.add(chunk);
      });
      if (done) _finish();
    } on FormatException catch (error) {
      _body!.addError(
        OpenHttpException(
          OpenHttpFailure.badResponse,
          url: _url,
          message: error.message,
        ),
      );
      _finish();
    }
  }

  void _onDone() {
    if (_ended) return;
    if (_body == null) {
      _failHead(
        OpenHttpException(
          OpenHttpFailure.badResponse,
          url: _url,
          message: 'closed before a response',
        ),
      );
      return;
    }
    if (!_decoder!.canEnd) {
      _body!.addError(
        OpenHttpException(
          OpenHttpFailure.badResponse,
          url: _url,
          message: 'body cut short',
        ),
      );
    }
    _finish();
  }

  void _onError(Object error) {
    if (_ended) return;
    final failure = OpenHttpException(
      error is TlsException ? OpenHttpFailure.tls : OpenHttpFailure.connect,
      url: _url,
      message: '$error',
    );
    if (_body == null) {
      _failHead(failure);
    } else {
      _body!.addError(failure);
      _finish();
    }
  }

  void _onTimeout() {
    if (_ended) return;
    final failure = OpenHttpException(OpenHttpFailure.timeout, url: _url);
    if (_body == null) {
      _failHead(failure);
    } else {
      _body!.addError(failure);
      _finish();
    }
  }

  void _failHead(OpenHttpException error) {
    _finish();
    if (!_head.isCompleted) _head.completeError(error);
  }

  void _finish() => unawaited(_shutdown());

  Future<void> _shutdown() async {
    if (_ended) return;
    _ended = true;
    _timer?.cancel();
    unawaited(_subscription.cancel());
    _socket.destroy();
    unawaited(_body?.close());
  }

  _BodyDecoder _decoderFor(int status, Map<String, String> headers) {
    if (_method == 'HEAD' || status == 204 || status == 304) {
      return _Sized(0);
    }
    final transfer = headers['transfer-encoding']?.toLowerCase() ?? '';
    if (transfer.contains('chunked')) return _Chunked();
    final length = int.tryParse(
      (headers['content-length'] ?? '').split(',').first.trim(),
    );
    if (length != null && length >= 0) return _Sized(length);
    return _UntilClose();
  }

  /// Where the head ends: (end of its text, start of the body).
  static (int, int)? _headEnd(Uint8List bytes) {
    for (var i = 0; i < bytes.length; i++) {
      if (bytes[i] != 10) continue;
      if (i + 1 < bytes.length && bytes[i + 1] == 10) return (i, i + 2);
      if (i + 2 < bytes.length && bytes[i + 1] == 13 && bytes[i + 2] == 10) {
        return (i, i + 3);
      }
    }
    return null;
  }

  static final _statusLine = RegExp(
    r'^(HTTP/\d(?:\.\d)?|ICY)\s+(\d{3})(?:\s+(.*))?$',
    caseSensitive: false,
  );

  static ({int status, String reason, bool icy, Map<String, String> headers})?
  _parseHead(String text) {
    final lines = text.split('\n').map((line) => line.trimRight()).toList();
    while (lines.isNotEmpty && lines.first.isEmpty) {
      lines.removeAt(0);
    }
    if (lines.isEmpty) return null;
    final status = _statusLine.firstMatch(lines.first.trim());
    if (status == null) return null;
    final headers = <String, String>{};
    String? last;
    for (final line in lines.skip(1)) {
      if (line.isEmpty) continue;
      if ((line.startsWith(' ') || line.startsWith('\t')) && last != null) {
        headers[last] = '${headers[last]} ${line.trim()}';
        continue;
      }
      final colon = line.indexOf(':');
      if (colon <= 0) continue;
      final name = line.substring(0, colon).trim().toLowerCase();
      final value = line.substring(colon + 1).trim();
      final previous = headers[name];
      headers[name] = previous == null ? value : '$previous, $value';
      last = name;
    }
    return (
      status: int.parse(status.group(2)!),
      reason: status.group(3)?.trim() ?? '',
      icy: status.group(1)!.toUpperCase() == 'ICY',
      headers: headers,
    );
  }
}

/// Takes body bytes off the wire and passes on the payload.
abstract class _BodyDecoder {
  /// Passes the payload in [data] to [emit]; true once the body is complete.
  bool add(Uint8List data, void Function(Uint8List chunk) emit);

  /// Whether the connection may end here without losing payload.
  bool get canEnd;
}

class _UntilClose implements _BodyDecoder {
  @override
  bool add(Uint8List data, void Function(Uint8List chunk) emit) {
    emit(data);
    return false;
  }

  @override
  bool get canEnd => true;
}

class _Sized implements _BodyDecoder {
  _Sized(this._remaining);

  int _remaining;

  @override
  bool add(Uint8List data, void Function(Uint8List chunk) emit) {
    final take = math.min(_remaining, data.length);
    if (take > 0) emit(Uint8List.sublistView(data, 0, take));
    _remaining -= take;
    return _remaining == 0;
  }

  @override
  bool get canEnd => _remaining == 0;
}

enum _ChunkState { size, data, dataEnd, trailer, done }

class _Chunked implements _BodyDecoder {
  var _state = _ChunkState.size;
  final _line = <int>[];
  var _remaining = 0;

  @override
  bool add(Uint8List data, void Function(Uint8List chunk) emit) {
    var i = 0;
    while (i < data.length && _state != _ChunkState.done) {
      switch (_state) {
        case _ChunkState.size:
          final byte = data[i++];
          if (byte == 10) {
            final line = latin1.decode(_line).split(';').first.trim();
            _line.clear();
            if (line.isEmpty) continue;
            final size = int.tryParse(line, radix: 16);
            if (size == null || size < 0) {
              throw const FormatException('bad chunk size');
            }
            if (size == 0) {
              _state = _ChunkState.trailer;
            } else {
              _remaining = size;
              _state = _ChunkState.data;
            }
          } else if (byte != 13) {
            _line.add(byte);
            if (_line.length > 1024) {
              throw const FormatException('chunk size line too long');
            }
          }
        case _ChunkState.data:
          final take = math.min(_remaining, data.length - i);
          emit(Uint8List.sublistView(data, i, i + take));
          i += take;
          _remaining -= take;
          if (_remaining == 0) _state = _ChunkState.dataEnd;
        case _ChunkState.dataEnd:
          final byte = data[i++];
          if (byte == 10) {
            _state = _ChunkState.size;
          } else if (byte != 13) {
            throw const FormatException('chunk not followed by a line end');
          }
        case _ChunkState.trailer:
          final byte = data[i++];
          if (byte == 10) {
            if (_line.isEmpty) {
              _state = _ChunkState.done;
            }
            _line.clear();
          } else if (byte != 13) {
            _line.add(byte);
            if (_line.length > 8192) {
              throw const FormatException('trailer too long');
            }
          }
        case _ChunkState.done:
          break;
      }
    }
    return _state == _ChunkState.done;
  }

  // A server that closes right after the last chunk loses nothing.
  @override
  bool get canEnd =>
      _state == _ChunkState.done || _state == _ChunkState.trailer;
}
