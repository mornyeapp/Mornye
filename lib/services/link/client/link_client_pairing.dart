import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:mornye/services/link/client/link_client_http.dart';
import 'package:mornye/services/link/client/link_pairing_exchange.dart';
import 'package:mornye/services/link/link_protocol.dart';
import 'package:mornye/services/local_network_access.dart';

/// How this phone introduces itself to a desktop.
@immutable
class LinkDeviceIdentity {
  const LinkDeviceIdentity({
    required this.deviceId,
    required this.name,
    required this.platform,
    required this.appVersion,
  });

  final String deviceId;
  final String name;

  /// `android` or `ios`.
  final String platform;
  final String appVersion;
}

/// A desktop ready for its PIN: its `info`, read over a connection whose
/// certificate matched the fingerprint it claims.
@immutable
class LinkPairingTarget {
  const LinkPairingTarget({required this.address, required this.info});

  /// `https://host:port`.
  final String address;
  final LinkServerInfo info;

  /// The fingerprint seen in the handshake, equal to [LinkServerInfo.fingerprint].
  String get fingerprint => info.fingerprint;

  /// Whether the host pairs the way this version does. Hosts from before
  /// 5.6.0 do not, and there is no falling back to their way.
  bool get canPair =>
      info.features?.contains(LinkHostFeatures.pairExchange) ?? false;

  /// Whether the host's owner can allow this phone without a PIN.
  bool get canCompare =>
      info.features?.contains(LinkHostFeatures.pairCompare) ?? false;

  /// The first 8 hex characters, grouped as the desktop shows them next to
  /// its PIN (`ab12 cd34`).
  String get shortFingerprint =>
      '${fingerprint.substring(0, 4)} ${fingerprint.substring(4, 8)}';
}

@immutable
class LinkPairingResult {
  const LinkPairingResult({
    required this.apiKey,
    required this.serverId,
    required this.name,
    required this.fingerprint,
    this.compared = false,
  });

  final String apiKey;
  final String serverId;
  final String name;
  final String fingerprint;

  /// Pairing without a PIN only: the host says its owner saw the code. False
  /// when it let this phone in by itself, as on a network it trusts.
  final bool compared;
}

/// Where the secret of [LinkPairingApi.pair] comes from; the names are the
/// `method` of `pair/start`.
enum LinkPairingMethod { pin, qr }

enum LinkPairingError {
  /// The certificate in the handshake differs from the fingerprint the
  /// desktop (or its mDNS record) claims: possibly someone in between.
  certificateMismatch,

  /// Not a Mornye desktop, or another protocol version.
  incompatible,

  /// The host runs a version that pairs in the old way only.
  hostOutdated,
  invalidAddress,

  /// The desktop answered `bad_proof`: the PIN is wrong.
  badPin,

  /// The desktop answered `pairing_closed`: no pairing window is open.
  pairingClosed,

  /// The scanned code belongs to a pairing window that is over.
  codeExpired,

  /// The desktop answered 429.
  tooManyAttempts,
  requestDenied,
  requestExpired,
  cancelled,
  localNetworkPermission,
  unreachable,
  timeout,
  failed,
}

class LinkPairingException implements Exception {
  const LinkPairingException(this.error);

  final LinkPairingError error;

  @override
  String toString() => 'LinkPairingException(${error.name})';
}

/// Pairing as the settings page drives it; faked in widget tests.
abstract interface class LinkPairingApi {
  /// Reads `GET /mornye/v1/info` at [address] and checks the certificate.
  /// [expectedFingerprint] is the one mDNS advertised, when known.
  Future<LinkPairingTarget> probe(Uri address, {String? expectedFingerprint});

  /// Pairs with [secret], the PIN the other device shows or the secret of
  /// its scanned code; returns the device's API key once that device proved
  /// it knows the secret too.
  Future<LinkPairingResult> pair(
    LinkPairingTarget target, {
    required String secret,
    required LinkDeviceIdentity device,
    LinkPairingMethod method = LinkPairingMethod.pin,
  });

  /// Asks the host's owner to pair this device without a PIN. [onCode] gets
  /// the code to compare once a person there is asked. The result is only
  /// what the host says: the person on this phone has to agree too before
  /// it is saved ([LinkPairingResult.compared]).
  Future<LinkPairingResult> pairWithoutPin(
    LinkPairingTarget target, {
    required LinkDeviceIdentity device,
    required LinkPairingCancellation cancellation,
    void Function(String code)? onCode,
  });
}

/// Cancels the outstanding HTTP request of pairing without a PIN.
class LinkPairingCancellation {
  HttpClient? _client;
  bool _cancelled = false;

  bool get isCancelled => _cancelled;

  void _attach(HttpClient client) {
    _client = client;
    if (_cancelled) client.close(force: true);
  }

  void cancel() {
    _cancelled = true;
    _client?.close(force: true);
  }
}

/// `pair/wait` holds a request for 25 seconds; give the response a little
/// additional time to arrive over the network.
const linkPairWaitTimeout = Duration(seconds: 35);

/// The shortest time between two `pair/wait` requests, for hosts that answer
/// `pending` at once instead of holding the request.
const linkPairWaitMinInterval = Duration(seconds: 1);

final _pinPattern = RegExp(r'^\d{6}$');

/// Contract section 3 over HTTPS: first contact records the certificate,
/// then every request is pinned to it.
class LinkPairingClient implements LinkPairingApi {
  LinkPairingClient({
    LinkPairingExchange exchange = const ChannelLinkPairingExchange(),
    Future<void> Function(Uri)? ensureAccess,
    HttpClient Function(Uri target)? firstContactClient,
    HttpClient Function(String fingerprint)? pinnedClient,
    Duration timeout = linkRequestTimeout,
    Duration pairWaitMinInterval = linkPairWaitMinInterval,
  }) : _exchange = exchange,
       _ensureAccess = ensureAccess ?? LocalNetworkAccess.instance.ensureAccess,
       _firstContactClient = firstContactClient ?? linkFirstContactHttpClient,
       _pinnedClient = pinnedClient ?? linkPinnedHttpClient,
       _timeout = timeout,
       _pairWaitMinInterval = pairWaitMinInterval;

  final LinkPairingExchange _exchange;
  final Future<void> Function(Uri) _ensureAccess;
  final HttpClient Function(Uri target) _firstContactClient;
  final HttpClient Function(String fingerprint) _pinnedClient;
  final Duration _timeout;
  final Duration _pairWaitMinInterval;

  @override
  Future<LinkPairingTarget> probe(
    Uri address, {
    String? expectedFingerprint,
  }) async {
    if (address.scheme != 'https' || address.host.isEmpty) {
      throw const LinkPairingException(LinkPairingError.invalidAddress);
    }
    final origin = Uri(scheme: 'https', host: address.host, port: address.port);
    final client = _firstContactClient(origin);
    try {
      await _ensureAccess(origin);
      final response = await linkHttpSend(
        client,
        'GET',
        origin.replace(path: '$linkApiPath/info'),
        timeout: _timeout,
      );
      if (!response.ok) {
        throw const LinkPairingException(LinkPairingError.incompatible);
      }
      final info =
          LinkServerInfo.fromJson(response.body) ??
          (throw const LinkPairingException(LinkPairingError.incompatible));
      final observed = response.certificateFingerprint;
      if (!linkFingerprintsMatch(
        observed: observed,
        claimed: info.fingerprint,
        advertised: expectedFingerprint,
      )) {
        throw const LinkPairingException(LinkPairingError.certificateMismatch);
      }
      if (info.protocol != linkProtocolVersion) {
        throw const LinkPairingException(LinkPairingError.incompatible);
      }
      return LinkPairingTarget(address: origin.toString(), info: info);
    } catch (error) {
      throw _classify(error);
    } finally {
      client.close(force: true);
    }
  }

  @override
  Future<LinkPairingResult> pair(
    LinkPairingTarget target, {
    required String secret,
    required LinkDeviceIdentity device,
    LinkPairingMethod method = LinkPairingMethod.pin,
  }) async {
    final scanned = method == LinkPairingMethod.qr;
    if (!scanned && !_pinPattern.hasMatch(secret)) {
      throw const LinkPairingException(LinkPairingError.badPin);
    }
    if (!target.canPair) {
      throw const LinkPairingException(LinkPairingError.hostOutdated);
    }
    final origin = Uri.parse(target.address);
    final client = _pinnedClient(target.fingerprint);
    try {
      await _ensureAccess(origin);
      final exchange = await _exchange.start(
        method: method.name,
        secret: secret,
        deviceId: device.deviceId,
        serverId: target.info.serverId,
        fingerprint: target.fingerprint,
      );
      final started = await linkHttpSend(
        client,
        'POST',
        origin.replace(path: '$linkApiPath/pair/start'),
        json: {
          'deviceId': device.deviceId,
          'method': method.name,
          'message': exchange.message,
        },
        timeout: _timeout,
      );
      _checkPinnedResponse(started, target);
      final answer = _exchangeReply(started, scanned: scanned);
      final session = answer['session'];
      final message = answer['message'];
      if (session is! String || message is! String) {
        throw const LinkPairingException(LinkPairingError.failed);
      }
      final finished = await linkHttpSend(
        client,
        'POST',
        origin.replace(path: '$linkApiPath/pair/finish'),
        json: {
          'session': session,
          'name': device.name,
          'platform': device.platform,
          'confirm': await _exchange.confirm(exchange.id, message),
        },
        timeout: _timeout,
      );
      _checkPinnedResponse(finished, target);
      final reply = _exchangeReply(finished, scanned: scanned);
      final confirm = reply['confirm'];
      // Nothing in the reply counts before this: anyone can answer 200.
      if (confirm is! String || !await _exchange.verify(exchange.id, confirm)) {
        throw const LinkPairingException(LinkPairingError.certificateMismatch);
      }
      return _pairingResult(reply, target);
    } catch (error) {
      throw _classify(error);
    } finally {
      client.close(force: true);
    }
  }

  /// The body of a pairing request that went well.
  static Map<Object?, Object?> _exchangeReply(
    LinkHttpResponse response, {
    bool scanned = false,
  }) {
    final body = response.body;
    if (response.ok && body is Map) return body;
    throw LinkPairingException(switch ((
      response.statusCode,
      body is Map ? body['error'] : null,
    )) {
      (429, _) => LinkPairingError.tooManyAttempts,
      // A scanned secret is never mistyped: its window is over.
      (403, 'bad_proof' || 'pairing_closed') when scanned =>
        LinkPairingError.codeExpired,
      (403, 'bad_proof') => LinkPairingError.badPin,
      (403, 'pairing_closed') => LinkPairingError.pairingClosed,
      // The host saw another commitment, or holds another certificate.
      (403, 'bad_reveal') => LinkPairingError.certificateMismatch,
      (404, _) => LinkPairingError.requestExpired,
      _ => LinkPairingError.failed,
    });
  }

  @override
  Future<LinkPairingResult> pairWithoutPin(
    LinkPairingTarget target, {
    required LinkDeviceIdentity device,
    required LinkPairingCancellation cancellation,
    void Function(String code)? onCode,
  }) async {
    if (!target.canCompare) {
      throw const LinkPairingException(LinkPairingError.incompatible);
    }
    final origin = Uri.parse(target.address);
    final client = _pinnedClient(target.fingerprint);
    cancellation._attach(client);
    try {
      await _ensureAccess(origin);
      _throwIfCancelled(cancellation);
      final own = await _exchange.commit(
        deviceId: device.deviceId,
        fingerprint: target.fingerprint,
      );
      final started = await linkHttpSend(
        client,
        'POST',
        origin.replace(path: '$linkApiPath/pair/request'),
        json: {'deviceId': device.deviceId, 'commitment': own.commitment},
        timeout: _timeout,
      );
      _checkPinnedResponse(started, target);
      final answer = _exchangeReply(started);
      final requestId = answer['requestId'];
      final hostValue = answer['value'];
      if (requestId is! String || requestId.isEmpty || hostValue is! String) {
        throw const LinkPairingException(LinkPairingError.failed);
      }
      final code = await _exchange.code(
        deviceId: device.deviceId,
        fingerprint: target.fingerprint,
        value: own.value,
        hostValue: hostValue,
      );
      _throwIfCancelled(cancellation);
      final revealed = await linkHttpSend(
        client,
        'POST',
        origin.replace(path: '$linkApiPath/pair/reveal'),
        json: {
          'requestId': requestId,
          'deviceId': device.deviceId,
          'name': device.name,
          'platform': device.platform,
          'value': own.value,
        },
        timeout: _timeout,
      );
      _checkPinnedResponse(revealed, target);
      final reply = _exchangeReply(revealed);
      if (revealed.statusCode != HttpStatus.accepted) {
        return _pairingResult(reply, target);
      }
      onCode?.call(code);
      while (true) {
        _throwIfCancelled(cancellation);
        final asked = Stopwatch()..start();
        final wait = await linkHttpSend(
          client,
          'POST',
          origin.replace(path: '$linkApiPath/pair/wait'),
          json: {'requestId': requestId, 'deviceId': device.deviceId},
          timeout: linkPairWaitTimeout,
        );
        _checkPinnedResponse(wait, target);
        if (wait.statusCode == 404) {
          throw const LinkPairingException(LinkPairingError.requestExpired);
        }
        final status = wait.body is Map ? (wait.body as Map)['status'] : null;
        switch (status) {
          case 'approved':
            return _pairingResult(wait.body, target, asked: true);
          case 'pending':
            final rest = _pairWaitMinInterval - asked.elapsed;
            if (rest > Duration.zero) await Future<void>.delayed(rest);
            continue;
          case 'denied':
            throw const LinkPairingException(LinkPairingError.requestDenied);
          case 'expired':
            throw const LinkPairingException(LinkPairingError.requestExpired);
          default:
            throw const LinkPairingException(LinkPairingError.failed);
        }
      }
    } catch (error) {
      if (cancellation.isCancelled) {
        throw const LinkPairingException(LinkPairingError.cancelled);
      }
      throw _classify(error);
    } finally {
      client.close(force: true);
    }
  }

  static void _throwIfCancelled(LinkPairingCancellation cancellation) {
    if (cancellation.isCancelled) {
      throw const LinkPairingException(LinkPairingError.cancelled);
    }
  }

  static void _checkPinnedResponse(
    LinkHttpResponse response,
    LinkPairingTarget target,
  ) {
    if (response.certificateFingerprint != target.fingerprint) {
      throw const LinkPairingException(LinkPairingError.certificateMismatch);
    }
  }

  /// [asked] says that a person there was asked, so the code was shown.
  static LinkPairingResult _pairingResult(
    Object? body,
    LinkPairingTarget target, {
    bool asked = false,
  }) {
    if (body is! Map ||
        (body['status'] != null && body['status'] != 'approved')) {
      throw const LinkPairingException(LinkPairingError.failed);
    }
    final apiKey = body['apiKey'];
    final serverId = body['serverId'];
    final fingerprint = body['fingerprint'];
    if (apiKey is! String || apiKey.isEmpty) {
      throw const LinkPairingException(LinkPairingError.failed);
    }
    if (serverId is String && serverId != target.info.serverId) {
      throw const LinkPairingException(LinkPairingError.incompatible);
    }
    if (fingerprint is String &&
        fingerprint.toLowerCase() != target.fingerprint) {
      throw const LinkPairingException(LinkPairingError.certificateMismatch);
    }
    final name = body['name'];
    return LinkPairingResult(
      apiKey: apiKey,
      serverId: target.info.serverId,
      name: name is String && name.trim().isNotEmpty
          ? name.trim()
          : target.info.name,
      fingerprint: target.fingerprint,
      compared: asked && body['compared'] == true,
    );
  }

  static LinkPairingException _classify(Object error) => switch (error) {
    LinkPairingException() => error,
    LocalNetworkPermissionException() => const LinkPairingException(
      LinkPairingError.localNetworkPermission,
    ),
    // The pinned client refuses any other certificate during the handshake.
    TlsException() => const LinkPairingException(
      LinkPairingError.certificateMismatch,
    ),
    TimeoutException() => const LinkPairingException(LinkPairingError.timeout),
    SocketException() => const LinkPairingException(
      LinkPairingError.unreachable,
    ),
    FormatException() => const LinkPairingException(
      LinkPairingError.invalidAddress,
    ),
    _ => const LinkPairingException(LinkPairingError.failed),
  };
}

/// Whether the certificate seen in the handshake ([observed]) is the one the
/// desktop claims in `info` and, when known, the one its mDNS record
/// advertises. Without an observed certificate nothing can be trusted.
bool linkFingerprintsMatch({
  required String? observed,
  required String claimed,
  String? advertised,
}) {
  if (observed == null || observed.isEmpty) return false;
  final seen = observed.toLowerCase();
  return seen == claimed.toLowerCase() &&
      (advertised == null || advertised.toLowerCase() == seen);
}
