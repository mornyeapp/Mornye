import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:mornye/services/link/client/link_client_http.dart';
import 'package:mornye/services/link/client/link_client_pairing.dart';
import 'package:mornye/services/link/link_client_api.dart';
import 'package:mornye/services/link/link_permissions.dart';
import 'package:mornye/services/link/link_protocol.dart';
import 'package:mornye/services/local_network_access.dart';
import 'package:mornye/utils/logger.dart';

final _log = AppLogger('LinkSession');

/// Why the session last failed to connect, for the settings page.
enum LinkSessionIssue {
  unreachable,

  /// The desktop refused the API key (revoked, or the record lost its key).
  unauthorized,

  /// The desktop presented a certificate other than the pinned one.
  certificate,

  /// The public URL's unauthenticated `info` or welcome identity differs
  /// from the saved pairing; the URL is disabled and LAN fallback continues.
  identityMismatch,
  localNetworkPermission,

  /// The desktop speaks another protocol version.
  incompatible,
}

/// A [LinkClientApi] the client controller can drive.
abstract interface class LinkSession implements LinkClientApi {
  LinkSessionIssue? get issue;
  bool matchesApiKey(String apiKey);

  /// Connects and keeps reconnecting until [dispose].
  void start();

  /// Closes the socket and stops retrying (app in the background).
  void pause();

  /// Reconnects at once after [pause].
  void resume();

  /// Skips the remaining backoff (discovery saw the desktop again).
  void reconnectNow();

  /// Uses [server]'s new address; reconnects when it changed.
  void updateServer(LinkServerRecord server);

  /// The phone joined another network, or left one. [localNetwork] says
  /// whether a local connection is up, where the host's LAN address can
  /// answer. Reconnects at once when the current route may be gone, and
  /// moves back to the LAN when the host answers there again.
  void networkChanged({required bool localNetwork});

  /// While [hold] is true (a transfer, remote playback or playing together
  /// runs over the link), the session does not move to another route
  /// unless the current one breaks.
  void holdRoute(bool hold);

  Future<void> dispose();
}

/// The WebSocket as the session uses it, so tests can fake it.
abstract interface class LinkSocket {
  Stream<dynamic> get stream;
  int? get closeCode;
  void add(String data);
  Future<void> close([int? code, String? reason]);
}

typedef LinkSocketConnector =
    Future<LinkSocket> Function(
      Uri uri,
      Map<String, dynamic> headers,
      HttpClient client,
    );

typedef LinkTimerFactory = Timer Function(Duration delay, void Function() run);

/// What a host's `info` said, and the certificate it was served with.
class LinkProbedInfo {
  const LinkProbedInfo(this.info, {this.certificateFingerprint});

  /// Null when the body was not a readable `info`.
  final LinkServerInfo? info;

  /// Lowercase hex SHA-256 of the presented certificate; null over HTTP.
  final String? certificateFingerprint;
}

/// Reads a host's unauthenticated `info` at [origin] within [timeout].
typedef LinkInfoProbe =
    Future<LinkProbedInfo> Function(
      Uri origin,
      HttpClient client,
      Duration timeout,
    );

/// GETs `info` at [origin]; throws when the host does not answer with it.
Future<LinkProbedInfo> linkProbeInfo(
  Uri origin,
  HttpClient client,
  Duration timeout,
) async {
  final response = await linkHttpSend(
    client,
    'GET',
    origin.replace(path: '$linkApiPath/info'),
    timeout: timeout,
  );
  if (!response.ok) {
    throw LinkException(
      LinkClientErrors.unavailable,
      'The computer answered ${response.statusCode}',
    );
  }
  return LinkProbedInfo(
    LinkServerInfo.fromJson(response.body),
    certificateFingerprint: response.certificateFingerprint?.toLowerCase(),
  );
}

/// Whether [origin] can only answer on the local network: a private
/// (RFC 1918), link-local or unique-local address, or a `.local` name.
bool linkLanOnlyAddress(Uri origin) {
  final host = origin.host.toLowerCase();
  if (host.endsWith('.local') || host.endsWith('.local.')) return true;
  final address = InternetAddress.tryParse(host.split('%').first);
  return address != null && linkLanIpAddress(address);
}

/// The same LAN ranges for a peer and for a local sharing interface.
bool linkLanIpAddress(InternetAddress address) {
  var bytes = address.rawAddress;
  if (bytes.length == 16) {
    final mapped =
        bytes.take(10).every((byte) => byte == 0) &&
        bytes[10] == 0xff &&
        bytes[11] == 0xff;
    if (!mapped) {
      return (bytes[0] == 0xfe && bytes[1] & 0xc0 == 0x80) ||
          bytes[0] & 0xfe == 0xfc;
    }
    bytes = bytes.sublist(12);
  }
  return bytes[0] == 10 ||
      (bytes[0] == 172 && bytes[1] & 0xf0 == 16) ||
      (bytes[0] == 192 && bytes[1] == 168) ||
      (bytes[0] == 169 && bytes[1] == 254);
}

/// How a route check went: a slow answer says nothing about the socket.
enum _Answer { yes, silent, no }

/// A public origin whose `info` matched the pairing, ready for the socket.
class _PublicRoute {
  const _PublicRoute(
    this.origin,
    this.client,
    this.suggested, {
    required this.pinned,
  });

  final Uri origin;
  final HttpClient client;
  final String? suggested;

  /// The origin presented the certificate saved at pairing (a TLS
  /// passthrough), so streams there keep the pin instead of system trust.
  final bool pinned;
}

class _WebSocketLinkSocket implements LinkSocket {
  _WebSocketLinkSocket(this._socket) {
    // Pinging every 20 s finds a vanished desktop, even while paused.
    _socket.pingInterval = const Duration(seconds: 20);
  }

  final WebSocket _socket;

  @override
  Stream<dynamic> get stream => _socket;

  @override
  int? get closeCode => _socket.closeCode;

  @override
  void add(String data) => _socket.add(data);

  @override
  Future<void> close([int? code, String? reason]) =>
      _socket.close(code, reason);
}

/// Opens the desktop's WebSocket over the session's (pinned) client.
Future<LinkSocket> linkConnectWebSocket(
  Uri uri,
  Map<String, dynamic> headers,
  HttpClient client,
) async => _WebSocketLinkSocket(
  await WebSocket.connect(
    uri.toString(),
    headers: headers,
    customClient: client,
  ),
);

/// WebSocket close code for a key that belongs to another device.
const linkCloseUnauthorized = 4401;

final _opPattern = RegExp(r'^[A-Za-z0-9_.-]+(/[A-Za-z0-9_.-]+)*$');

/// Whether [op] names a path under the API: plain segments, none of them
/// `.` or `..`, which would resolve outside `/mornye/v1`.
bool _validOp(String op) =>
    _opPattern.hasMatch(op) &&
    op.split('/').every((segment) => segment != '.' && segment != '..');

/// The phone's live session with one paired desktop: Bearer JSON requests
/// and the WebSocket (`hello`, `welcome`, pushed messages), reconnecting
/// with backoff from [minBackoff] doubling to [maxBackoff].
///
/// A host can answer at two addresses: its LAN address, reached over the
/// pinned certificate, and an optional public HTTPS origin the person saved
/// (one the host announces is only offered to them). Each connect tries the
/// LAN first for at most [lanTimeout] while the public origin's identity is
/// checked in parallel, so the LAN wins at home and the public origin takes
/// over at once elsewhere. The route that worked is kept until the network
/// changes; [networkChanged] reconnects immediately and returns to the LAN
/// when the phone is home again.
class LinkClientSession
    implements
        LinkSession,
        LinkPublicOriginClient,
        LinkHostPermissionsClient,
        LinkResumableUploads {
  LinkClientSession({
    required LinkServerRecord server,
    required String apiKey,
    required LinkDeviceIdentity device,
    HttpClient Function(LinkServerRecord server)? httpClient,
    HttpClient Function(Uri origin)? publicHttpClient,
    LinkSocketConnector? connectSocket,
    Future<void> Function(Uri)? ensureAccess,
    Future<bool> Function(Uri)? checkAccess,
    LinkTimerFactory? timer,
    LinkInfoProbe? probeInfo,
    Duration requestTimeout = linkRequestTimeout,
    Duration handshakeTimeout = const Duration(seconds: 15),
    Duration lanTimeout = defaultLanTimeout,
    Duration lanRecheckInterval = defaultLanRecheckInterval,
  }) : _server = server,
       _apiKey = apiKey,
       _device = device,
       _createHttpClient =
           httpClient ?? ((server) => linkPinnedHttpClient(server.fingerprint)),
       _createPublicHttpClient = publicHttpClient,
       _connectSocket = connectSocket ?? linkConnectWebSocket,
       _ensureAccess = ensureAccess ?? LocalNetworkAccess.instance.ensureAccess,
       _checkAccess = checkAccess ?? LocalNetworkAccess.instance.hasAccess,
       _timer = timer ?? Timer.new,
       _probeInfo = probeInfo ?? linkProbeInfo,
       _requestTimeout = requestTimeout,
       _handshakeTimeout = handshakeTimeout,
       _lanTimeout = lanTimeout,
       _lanRecheckInterval = lanRecheckInterval;

  static const minBackoff = Duration(seconds: 1);
  static const maxBackoff = Duration(seconds: 30);

  /// The longest wait away from the computer's network, where only a home VPN
  /// could reach it. A network change dials at once.
  static const awayBackoff = Duration(minutes: 10);

  /// How long the LAN address may take to open the link while a public
  /// origin is there to fall back on.
  static const defaultLanTimeout = Duration(seconds: 3);

  /// How often a link over the public origin checks whether the LAN answers
  /// again, for networks that change without a connectivity event.
  static const defaultLanRecheckInterval = Duration(minutes: 2);

  LinkServerRecord _server;
  final String _apiKey;
  @override
  bool matchesApiKey(String apiKey) => _apiKey == apiKey;
  final LinkDeviceIdentity _device;
  final HttpClient Function(LinkServerRecord server) _createHttpClient;
  final HttpClient Function(Uri origin)? _createPublicHttpClient;
  final LinkSocketConnector _connectSocket;
  final Future<void> Function(Uri) _ensureAccess;

  /// Whether LAN access is allowed, without asking for it.
  final Future<bool> Function(Uri) _checkAccess;
  final LinkTimerFactory _timer;
  final LinkInfoProbe _probeInfo;
  final Duration _requestTimeout;
  final Duration _handshakeTimeout;
  final Duration _lanTimeout;
  final Duration _lanRecheckInterval;

  final _states = StreamController<LinkConnectionState>.broadcast();
  final _messages = StreamController<Map<String, dynamic>>.broadcast();
  final _permissionChanges = StreamController<Set<LinkPermission>?>.broadcast();
  Set<LinkPermission>? _hostPermissions;
  HttpClient? _http;
  Uri? _activeOrigin;
  var _activePublic = false;

  /// The public origin in use presented the paired certificate.
  var _activePinned = false;
  LinkSocket? _socket;
  StreamSubscription<dynamic>? _subscription;
  Timer? _retry;
  Timer? _lanRecheck;
  var _state = LinkConnectionState.disconnected;
  LinkSessionIssue? _issue;
  var _backoff = minBackoff;
  var _attempt = 0;
  var _started = false;
  var _paused = false;
  var _disposed = false;

  /// Whether the controller last saw a local connection.
  var _localNetwork = true;

  /// The public origin worked on this network: reconnects skip the LAN
  /// until the network changes or the LAN answers a recheck.
  var _preferPublic = false;

  /// Bumped by every network change, so a probe started on the previous
  /// network does not act on this one.
  var _network = 0;

  /// The LAN timed out while the public origin failed too: a slow LAN is
  /// then the only way in, so it gets the full handshake time.
  var _lanPatience = false;

  /// The app asked to keep the route ([holdRoute]).
  var _held = false;

  /// Requests and uploads under way on [_http].
  var _inFlight = 0;

  /// Moving to another route would interrupt something; only a route that
  /// breaks is left.
  bool get _routeHeld => _held || _inFlight > 0;

  @override
  LinkServerRecord get server => _activeOrigin == null
      ? _server
      : _server.copyWith(address: _activeOrigin!.toString());

  @override
  LinkConnectionState get connectionState => _state;

  @override
  Stream<LinkConnectionState> get connectionStates => _states.stream;

  @override
  Stream<Map<String, dynamic>> get messages => _messages.stream;

  @override
  LinkSessionIssue? get issue => _issue;

  @override
  Set<LinkPermission>? get hostPermissions => _hostPermissions;

  @override
  Stream<Set<LinkPermission>?> get hostPermissionChanges =>
      _permissionChanges.stream;

  @override
  Uri get activeOrigin => _origin;

  @override
  bool get activeOriginIsPublic => _activePublic;

  @override
  bool get activeOriginUsesSystemTrust => _activePublic && !_activePinned;

  HttpClient get _client {
    _ensureOpen();
    return _http ??= _createHttpClient(_server);
  }

  Uri get _origin => _activeOrigin ?? Uri.parse(_server.address);

  /// The public origin the person saved; none once its identity did not
  /// match the pairing. An origin the host only announced is never used.
  Uri? get _publicOrigin {
    if (_server.publicAddressInvalid) return null;
    final url = linkPublicUrl(_server.publicAddress);
    return url == null ? null : Uri.parse(url);
  }

  Map<String, String> get _authorization => {
    HttpHeaders.authorizationHeader: 'Bearer $_apiKey',
  };

  void _setState(LinkConnectionState next) {
    if (_state == next || _disposed) return;
    _state = next;
    _states.add(next);
  }

  void _setHostPermissions(Set<LinkPermission>? next) {
    if (_disposed || _samePermissions(_hostPermissions, next)) return;
    _hostPermissions = next == null ? null : Set.unmodifiable(next);
    _permissionChanges.add(_hostPermissions);
  }

  static bool _samePermissions(
    Set<LinkPermission>? a,
    Set<LinkPermission>? b,
  ) => a == null || b == null
      ? a == b
      : a.length == b.length && a.containsAll(b);

  @override
  void start() {
    if (_disposed) return;
    _started = true;
    unawaited(_connect());
  }

  @override
  void pause() {
    if (_disposed || _paused) return;
    _paused = true;
    _dropSocket(1001);
  }

  @override
  void resume() {
    if (_disposed || !_paused) return;
    _paused = false;
    _backoff = minBackoff;
    unawaited(_connect());
  }

  @override
  void reconnectNow() {
    if (_disposed || _paused || !_started) return;
    if (_state != LinkConnectionState.disconnected) return;
    _backoff = minBackoff;
    unawaited(_connect());
  }

  @override
  void updateServer(LinkServerRecord server) {
    if (_disposed) return;
    final moved =
        server.address != _server.address ||
        server.fingerprint != _server.fingerprint ||
        server.publicAddress != _server.publicAddress ||
        server.publicAddressInvalid != _server.publicAddressInvalid;
    _server = server;
    if (!moved) return;
    _http?.close(force: true);
    _http = null;
    _preferPublic = false;
    _dropSocket(1001);
    _backoff = minBackoff;
    if (_started && !_paused) unawaited(_connect());
  }

  @override
  void networkChanged({required bool localNetwork}) {
    if (_disposed) return;
    _localNetwork = localNetwork;
    // Which address worked belongs to the network that is gone.
    _preferPublic = false;
    _lanPatience = false;
    final network = ++_network;
    if (!_started || _paused) return;
    switch (_state) {
      case LinkConnectionState.disconnected:
        _backoff = minBackoff;
        unawaited(_connect());
      case LinkConnectionState.connecting:
        // The attempt may be waiting on an address the phone just left.
        _reconnect();
      case LinkConnectionState.connected:
        unawaited(_checkRoute(network));
    }
  }

  @override
  void holdRoute(bool hold) {
    if (_disposed || hold == _held) return;
    _held = hold;
    // A move to the LAN put off while the route was held happens now.
    if (!hold && _activePublic && _state == LinkConnectionState.connected) {
      unawaited(_checkRoute(_network));
    }
  }

  /// Drops the link and connects again without waiting for the backoff.
  /// [graceful] lets requests on a public client finish, for a move to the
  /// LAN while the public route still works.
  void _reconnect({bool graceful = false}) {
    if (_disposed || _paused || !_started) return;
    _dropSocket(1001, graceful: graceful);
    _backoff = minBackoff;
    unawaited(_connect());
  }

  /// After a network change on a live link: keeps it when its route still
  /// answers, moves to the LAN when the host answers there, and reconnects
  /// at once otherwise. TCP can look alive for a while after the interface
  /// under it is gone.
  Future<void> _checkRoute(int network) async {
    final attempt = _attempt;
    bool current() =>
        !_disposed &&
        network == _network &&
        attempt == _attempt &&
        _state == LinkConnectionState.connected;
    final lanOnly = linkLanOnlyAddress(Uri.parse(_server.address));
    if (_activePublic) {
      if (!_routeHeld &&
          (_localNetwork || !lanOnly) &&
          await _lanAnswer() == _Answer.yes) {
        if (!current() || _routeHeld) return;
        _log.i('The computer answers on the LAN again; moving there');
        _reconnect(graceful: true);
        return;
      }
      if (!current()) return;
      final origin = _activeOrigin;
      final client = _http;
      if (origin == null || client == null) return;
      // A slow answer is left to the socket's own ping; requests on the
      // public client may finish either way.
      if (await _probe(origin, client, _lanTimeout * 2) == _Answer.no &&
          current()) {
        _log.i('The public route stopped answering; reconnecting');
        _reconnect(graceful: true);
      }
      return;
    }
    if (!_localNetwork && lanOnly && _publicOrigin != null) {
      // The phone lost its local route. Go public now.
      _log.i('Left the local network; reconnecting over the public route');
      _reconnect();
      return;
    }
    if (await _lanAnswer() == _Answer.no && current()) {
      _log.i('The LAN address stopped answering; reconnecting');
      _reconnect();
    }
  }

  /// Whether LAN access is allowed already; never asks for it.
  Future<bool> _mayReachLan(Uri origin) async {
    try {
      return await _checkAccess(origin);
    } on Object {
      return false;
    }
  }

  /// How the host answers `info` on its LAN address within [_lanTimeout];
  /// silent while LAN access is not allowed.
  Future<_Answer> _lanAnswer() async {
    final origin = Uri.parse(_server.address);
    if (!await _mayReachLan(origin) || _disposed) return _Answer.silent;
    // The LAN client stays for the requests already on it; a public link
    // probes with a client of its own.
    final shared = !_activePublic ? _http : null;
    final client = shared ?? _createHttpClient(_server);
    try {
      return await _probe(origin, client, _lanTimeout);
    } finally {
      if (shared == null) client.close(force: true);
    }
  }

  Future<_Answer> _probe(
    Uri origin,
    HttpClient client,
    Duration timeout,
  ) async {
    try {
      final info = (await _probeInfo(origin, client, timeout)).info;
      return info != null &&
              info.serverId == _server.serverId &&
              info.fingerprint.toLowerCase() ==
                  _server.fingerprint.toLowerCase()
          ? _Answer.yes
          : _Answer.no;
    } on TimeoutException {
      return _Answer.silent;
    } on Object {
      return _Answer.no;
    }
  }

  /// While the public route is in use on a local network, looks for the LAN
  /// now and then: some Wi-Fi changes come without a connectivity event.
  void _scheduleLanRecheck() {
    _lanRecheck?.cancel();
    _lanRecheck = null;
    if (!_activePublic || !_localNetwork || _disposed) return;
    final attempt = _attempt;
    _lanRecheck = _timer(_lanRecheckInterval, () async {
      _lanRecheck = null;
      if (attempt != _attempt || _disposed) return;
      final back =
          !_routeHeld && _localNetwork && await _lanAnswer() == _Answer.yes;
      if (attempt != _attempt || _state != LinkConnectionState.connected) {
        return;
      }
      if (back && !_routeHeld) {
        _log.i('The computer answers on the LAN again; moving there');
        _preferPublic = false;
        _reconnect(graceful: true);
      } else {
        _scheduleLanRecheck();
      }
    });
  }

  /// Closes the socket and forgets pending connects and retries. [graceful]
  /// lets requests already on a public client finish.
  void _dropSocket(int code, {bool graceful = false}) {
    _attempt++;
    _retry?.cancel();
    _retry = null;
    _lanRecheck?.cancel();
    _lanRecheck = null;
    unawaited(_subscription?.cancel());
    _subscription = null;
    final socket = _socket;
    _socket = null;
    unawaited(socket?.close(code).catchError((Object _) {}));
    // Requests on the pinned LAN client outlive the socket, as before public
    // origins: an upload in flight goes on through a WebSocket blip. Only a
    // public client is dropped, since the next connect may pick another
    // origin.
    if (_activePublic) {
      _http?.close(force: !graceful);
      _http = null;
    }
    _activeOrigin = null;
    _activePublic = false;
    _activePinned = false;
    _setState(LinkConnectionState.disconnected);
  }

  Future<void> _discardSocket() async {
    // A new network can install another socket while cancellation is pending.
    final subscription = _subscription;
    _subscription = null;
    final socket = _socket;
    _socket = null;
    try {
      await subscription?.cancel();
    } finally {
      if (socket != null) await socket.close(1001).catchError((Object _) {});
    }
  }

  /// Checks that [origin] answers as the paired host before any key is sent
  /// there. Closes the client and throws otherwise.
  Future<_PublicRoute> _preparePublic(Uri origin) async {
    final client =
        _createPublicHttpClient?.call(origin) ??
        linkPublicTlsHttpClient(
          pairedFingerprint: _server.fingerprint,
          origin: origin,
        );
    try {
      final probed = await _probeInfo(origin, client, _requestTimeout);
      final info = probed.info;
      if (info == null) {
        throw const LinkException(
          LinkClientErrors.unavailable,
          'The public address did not answer as a Link host',
        );
      }
      if (info.serverId != _server.serverId ||
          info.fingerprint.toLowerCase() != _server.fingerprint.toLowerCase()) {
        throw const LinkException(LinkClientErrors.identityMismatch);
      }
      if (info.protocol != linkProtocolVersion) {
        throw const LinkException('incompatible');
      }
      return _PublicRoute(
        origin,
        client,
        info.publicEndpoint?.url,
        pinned:
            probed.certificateFingerprint == _server.fingerprint.toLowerCase(),
      );
    } catch (_) {
      client.close(force: true);
      rethrow;
    }
  }

  Future<void> _connect() async {
    if (_disposed || _paused || !_started) return;
    if (_state != LinkConnectionState.disconnected) return;
    _retry?.cancel();
    _retry = null;
    final attempt = ++_attempt;
    _setState(LinkConnectionState.connecting);
    Future<_PublicRoute>? publicRoute;
    try {
      Future<Map<String, dynamic>> openSocketAt(
        Uri origin,
        HttpClient client, {
        required bool publicEndpoint,
        required Duration limit,
      }) async {
        final uri = origin.replace(
          scheme: origin.scheme == 'http' ? 'ws' : 'wss',
          path: linkSocketPath,
        );
        // One deadline for opening the socket and the welcome after it.
        var expired = false;
        final deadline = Completer<void>();
        final timer = Timer(limit, () {
          expired = true;
          deadline.complete();
        });
        Future<T> beforeDeadline<T>(Future<T> work, String message) =>
            Future.any([
              work,
              deadline.future.then<T>((_) => throw TimeoutException(message)),
            ]);
        try {
          final opened = await beforeDeadline(
            _connectSocket(uri, _authorization, client).then((socket) {
              if (expired) {
                unawaited(socket.close(1001).catchError((Object _) {}));
              }
              return socket;
            }),
            'The computer did not open the link in time',
          );
          if (attempt != _attempt) {
            unawaited(opened.close(1001).catchError((Object _) {}));
            throw const LinkException('stale');
          }
          final welcome = Completer<Map<String, dynamic>>();
          var welcomed = false;
          _socket = opened;
          _subscription = opened.stream.listen(
            (data) {
              final message = _decode(data);
              if (message == null) return;
              if (!welcomed) {
                welcomed = true;
                if (!welcome.isCompleted) welcome.complete(message);
                return;
              }
              if (attempt != _attempt) return;
              switch (message['type']) {
                case LinkPermissionMessages.permissions:
                  _setHostPermissions(
                    linkPermissionsFromJson(message['permissions']),
                  );
                  return;
                case LinkPermissionMessages.refused:
                  _log.w(
                    'The host refused ${message['about']}: '
                    '${message['permission']}',
                  );
              }
              _messages.add(message);
            },
            onError: (Object error) {
              if (!welcome.isCompleted) {
                welcome.completeError(error);
              } else {
                _closed(attempt, opened);
              }
            },
            onDone: () {
              if (!welcome.isCompleted) {
                welcome.completeError(
                  opened.closeCode == linkCloseUnauthorized
                      ? const LinkException(LinkClientErrors.unauthorized)
                      : const SocketException('The computer closed the link'),
                );
              } else {
                _closed(attempt, opened);
              }
            },
            cancelOnError: true,
          );
          opened.add(
            jsonEncode({
              'type': LinkMessageTypes.hello,
              'deviceId': _device.deviceId,
              'name': _device.name,
              'platform': _device.platform,
              'appVersion': _device.appVersion,
              'protocol': linkProtocolVersion,
              'features': const [linkPermissionsFeature],
            }),
          );
          final reply = await beforeDeadline(
            welcome.future,
            'The computer did not welcome the link in time',
          );
          if (attempt != _attempt) throw const LinkException('stale');
          final serverId = reply['serverId'];
          if (reply['type'] != LinkMessageTypes.welcome ||
              reply['protocol'] != linkProtocolVersion) {
            throw const LinkException('incompatible');
          }
          if (serverId is String && serverId != _server.serverId) {
            throw LinkException(
              publicEndpoint
                  ? LinkClientErrors.identityMismatch
                  : 'incompatible',
            );
          }
          return reply;
        } finally {
          timer.cancel();
        }
      }

      final localOrigin = Uri.parse(_server.address);
      final publicOrigin = _publicOrigin;
      Map<String, dynamic>? reply;
      var suggestedPublicAddress = _server.suggestedPublicAddress;
      // Without a local route a LAN-only address cannot answer. On a network
      // where the public origin already worked it is not worth the wait.
      final lanOnly = linkLanOnlyAddress(localOrigin);
      var tryLan =
          publicOrigin == null ||
          (!_preferPublic && (_localNetwork || !lanOnly));
      if (publicOrigin != null) {
        // Checked while the LAN is tried, so a LAN that does not answer
        // costs no more than its short timeout.
        publicRoute = _preparePublic(publicOrigin)..ignore();
        // With a public route there, LAN access is only checked: the person
        // asks for it from the Link page.
        if (tryLan) tryLan = await _mayReachLan(localOrigin);
        if (attempt != _attempt) return;
      }
      Object? lanError;
      if (tryLan) {
        try {
          if (publicRoute == null) await _ensureAccess(localOrigin);
          if (attempt != _attempt) return;
          final client = _http ??= _createHttpClient(_server);
          _activeOrigin = localOrigin;
          _activePublic = false;
          reply = await openSocketAt(
            localOrigin,
            client,
            publicEndpoint: false,
            limit: publicRoute == null || _lanPatience || !lanOnly
                ? _handshakeTimeout
                : _lanTimeout,
          );
        } catch (error) {
          if (publicRoute == null || attempt != _attempt) rethrow;
          _log.i('The LAN address did not answer, trying public: $error');
          lanError = error;
          await _discardSocket();
          if (attempt != _attempt) return;
          _activeOrigin = null;
        }
      }
      if (reply == null) {
        final _PublicRoute route;
        try {
          route = await publicRoute!;
        } on Object catch (error) {
          _log.w('Public Link endpoint failed: $error');
          if (error is LinkException &&
              error.code == LinkClientErrors.identityMismatch) {
            _server = _server.copyWith(publicAddressInvalid: true);
          }
          if (lanError is TimeoutException) _lanPatience = true;
          // A LAN failure says more about a computer at home.
          throw lanError ?? error;
        }
        publicRoute = null;
        if (attempt != _attempt) {
          route.client.close(force: true);
          return;
        }
        suggestedPublicAddress = route.suggested ?? suggestedPublicAddress;
        _server = _server.copyWith(
          suggestedPublicAddress: suggestedPublicAddress,
        );
        // The LAN client is not needed while the public origin is in use;
        // requests already on it may finish.
        final previous = _http;
        _http = route.client;
        if (!identical(previous, route.client)) previous?.close();
        _activeOrigin = route.origin;
        _activePublic = true;
        _activePinned = route.pinned;
        try {
          reply = await openSocketAt(
            route.origin,
            route.client,
            publicEndpoint: true,
            limit: _handshakeTimeout,
          );
        } on LinkException catch (error) {
          if (error.code == LinkClientErrors.identityMismatch) {
            _server = _server.copyWith(publicAddressInvalid: true);
          }
          rethrow;
        }
      }
      if (attempt != _attempt) return;
      suggestedPublicAddress =
          LinkPublicEndpoint.fromJson(reply['public'])?.url ??
          suggestedPublicAddress;
      // A phone host leaves out abilities only a computer has.
      _server = _server.announced(
        platform: reply['platform'] is String
            ? reply['platform'] as String
            : '',
        features: linkHostFeaturesFromJson(reply['features']),
        suggestedPublicAddress: suggestedPublicAddress,
        libraryId: linkLibraryIdFromJson(reply['libraryId']),
      );
      // An older host says nothing and allows everything.
      _setHostPermissions(linkPermissionsFromJson(reply['permissions']));
      _issue = null;
      _preferPublic = _activePublic;
      _lanPatience = false;
      _backoff = minBackoff;
      _setState(LinkConnectionState.connected);
      _scheduleLanRecheck();
    } catch (error) {
      // _dropSocket detached this attempt. A late open closes its own
      // socket in openSocketAt, and the session may already have a new one.
      if (attempt != _attempt || _disposed) return;
      _issue = _issueFor(error);
      // The route that worked here failed: try the LAN first again.
      _preferPublic = false;
      _log.w('Connecting to the computer failed: ${_issue!.name} ($error)');
      _dropSocket(1000);
      _scheduleRetry();
    } finally {
      // The LAN won, or the attempt ended: the checked public client is
      // not needed.
      final unused = publicRoute;
      if (unused != null) {
        unawaited(
          unused.then(
            (route) => route.client.close(force: true),
            onError: (Object error) {
              // The LAN answered, but the public origin is someone else:
              // disable it and say so, as a failed public connect would.
              if (error is! LinkException ||
                  error.code != LinkClientErrors.identityMismatch ||
                  attempt != _attempt ||
                  _disposed) {
                return;
              }
              _server = _server.copyWith(publicAddressInvalid: true);
              _issue = LinkSessionIssue.identityMismatch;
              _states.add(_state);
            },
          ),
        );
      }
    }
  }

  void _closed(int attempt, LinkSocket socket) {
    if (attempt != _attempt || _disposed) return;
    if (socket.closeCode == linkCloseUnauthorized) {
      _issue = LinkSessionIssue.unauthorized;
    }
    _dropSocket(1000);
    _scheduleRetry();
  }

  void _scheduleRetry() {
    if (_disposed || _paused || !_started) return;
    // A refused key or certificate will not fix itself quickly, and a
    // denied permission waits for the person; retry slowly or not at all.
    if (_issue == LinkSessionIssue.localNetworkPermission) return;
    if (_issue == LinkSessionIssue.unauthorized ||
        _issue == LinkSessionIssue.certificate ||
        _issue == LinkSessionIssue.incompatible) {
      _backoff = maxBackoff;
    }
    final delay = _backoff;
    final away =
        !_localNetwork &&
        _publicOrigin == null &&
        linkLanOnlyAddress(Uri.parse(_server.address));
    final longest = away ? awayBackoff : maxBackoff;
    _backoff = Duration(
      milliseconds: min(_backoff.inMilliseconds * 2, longest.inMilliseconds),
    );
    _retry = _timer(delay, () {
      _retry = null;
      unawaited(_connect());
    });
  }

  static LinkSessionIssue _issueFor(Object error) =>
      switch (linkTransportException(error).code) {
        LinkClientErrors.unauthorized => LinkSessionIssue.unauthorized,
        LinkClientErrors.certificate => LinkSessionIssue.certificate,
        LinkClientErrors.localNetworkPermission =>
          LinkSessionIssue.localNetworkPermission,
        LinkClientErrors.identityMismatch => LinkSessionIssue.identityMismatch,
        'incompatible' => LinkSessionIssue.incompatible,
        _ => LinkSessionIssue.unreachable,
      };

  static Map<String, dynamic>? _decode(Object? data) {
    if (data is! String) return null;
    try {
      final decoded = jsonDecode(data);
      if (decoded is Map<String, dynamic> && decoded['type'] is String) {
        return decoded;
      }
    } on FormatException {
      // Ignore frames that are not JSON objects.
    }
    return null;
  }

  @override
  void send(Map<String, dynamic> message) {
    final socket = _socket;
    if (_state != LinkConnectionState.connected || socket == null) return;
    try {
      socket.add(jsonEncode(message));
    } catch (error) {
      _log.w('Sending to the computer failed: $error');
    }
  }

  @override
  Future<Object?> get(String op, [Map<String, String> query = const {}]) =>
      _request('GET', op, query: query);

  @override
  Future<Object?> post(String op, Map<String, dynamic> body) =>
      _request('POST', op, body: body);

  Future<Object?> _request(
    String method,
    String op, {
    Map<String, String> query = const {},
    Map<String, dynamic>? body,
  }) async {
    _ensureOpen();
    if (!_validOp(op)) {
      throw LinkException(LinkClientErrors.invalid, 'Invalid operation $op');
    }
    final origin = _origin;
    final uri = origin.replace(
      path: '$linkApiPath/$op',
      queryParameters: query.isEmpty ? null : query,
    );
    final LinkHttpResponse response;
    _inFlight++;
    try {
      if (!_activePublic) await _ensureAccess(origin);
      response = await linkHttpSend(
        _client,
        method,
        uri,
        headers: _authorization,
        json: method == 'GET' ? null : body,
        timeout: _requestTimeout,
      );
    } catch (error) {
      throw linkTransportException(error);
    } finally {
      _inFlight--;
    }
    return _answer(response);
  }

  @override
  Future<void> upload(
    String name,
    File file, {
    void Function(int sent)? onProgress,
    String? purpose,
  }) => _put(name, file, query: {'for': ?purpose}, onProgress: onProgress);

  @override
  Future<int> heldBytes(
    String name, {
    required String version,
    required int size,
    String? purpose,
  }) async {
    _checkUploadName(name);
    final answer = await get('files/$name', {
      'version': version,
      'size': '$size',
      'for': ?purpose,
    });
    final offset = answer is Map ? answer['offset'] : null;
    if (answer is! Map ||
        answer['name'] != name ||
        offset is! int ||
        offset < 0 ||
        offset > size) {
      throw const LinkException(
        LinkClientErrors.invalid,
        'The computer answered for another file',
      );
    }
    return offset;
  }

  @override
  Future<void> uploadFrom(
    String name,
    File file, {
    required String version,
    required int offset,
    String? sha256,
    void Function(int sent)? onProgress,
    String? purpose,
  }) async => _put(
    name,
    file,
    query: {
      'version': version,
      'size': '${await file.length()}',
      'offset': '$offset',
      'for': ?purpose,
    },
    // RFC 9530: the digest of the whole file, whatever part is sent.
    digest: sha256 == null ? null : 'sha-256=:$sha256:',
    offset: offset,
    onProgress: onProgress,
  );

  Future<void> _put(
    String name,
    File file, {
    Map<String, String>? query,
    String? digest,
    int offset = 0,
    void Function(int sent)? onProgress,
  }) async {
    _ensureOpen();
    _checkUploadName(name);
    final origin = _origin;
    final LinkHttpResponse response;
    _inFlight++;
    try {
      if (!_activePublic) await _ensureAccess(origin);
      response = await linkHttpUpload(
        _client,
        origin.replace(
          path: '$linkFilesPath/$name',
          queryParameters: query == null || query.isEmpty ? null : query,
        ),
        file,
        headers: {..._authorization, 'repr-digest': ?digest},
        offset: offset,
        onProgress: onProgress,
        timeout: _requestTimeout,
        // The computer reads all of a joined file before it answers.
        answerTimeout: digest == null ? null : linkTransferProofTimeout,
      );
    } catch (error) {
      throw linkTransportException(error);
    } finally {
      _inFlight--;
    }
    _answer(response);
  }

  void _checkUploadName(String name) {
    final dot = name.lastIndexOf('.');
    if (dot < 0 ||
        !isLinkFileId(name.substring(0, dot)) ||
        !linkUploadExtensions.contains(name.substring(dot + 1))) {
      throw LinkException(LinkClientErrors.invalid, 'Invalid file name $name');
    }
  }

  void _ensureOpen() {
    if (_disposed) {
      throw const LinkException(
        LinkClientErrors.unavailable,
        'The link was closed',
      );
    }
  }

  /// The body of a successful [response]; throws the failure otherwise.
  Object? _answer(LinkHttpResponse response) {
    if (response.ok) return response.body;
    final failure = linkResponseException(response);
    if (response.statusCode == 401) _issue = LinkSessionIssue.unauthorized;
    throw failure;
  }

  @override
  Future<void> dispose() async {
    if (_disposed) return;
    _dropSocket(1000);
    _disposed = true;
    _http?.close(force: true);
    _http = null;
    await _states.close();
    await _messages.close();
    await _permissionChanges.close();
  }
}
