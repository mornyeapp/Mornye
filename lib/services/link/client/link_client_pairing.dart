import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:mornye/services/link/client/link_client_http.dart';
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
  });

  final String apiKey;
  final String serverId;
  final String name;
  final String fingerprint;
}

enum LinkPairingError {
  /// The certificate in the handshake differs from the fingerprint the
  /// desktop (or its mDNS record) claims: possibly someone in between.
  certificateMismatch,

  /// Not a Mornye desktop, or another protocol version.
  incompatible,
  invalidAddress,

  /// The desktop answered `bad_proof`: the PIN is wrong.
  badPin,

  /// The desktop answered `pairing_closed`: no pairing window is open.
  pairingClosed,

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

  /// Sends the PIN proof; returns the device's API key.
  Future<LinkPairingResult> pair(
    LinkPairingTarget target, {
    required String pin,
    required LinkDeviceIdentity device,
  });

  /// Asks the host to pair this device without a PIN, waiting for approval
  /// when the host returns `pending`.
  Future<LinkPairingResult> pairWithoutPin(
    LinkPairingTarget target, {
    required LinkDeviceIdentity device,
    required LinkPairingCancellation cancellation,
    void Function(bool pending)? onPending,
  });
}

/// Cancels an outstanding `pair/request` or `pair/wait` HTTP request.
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
    Future<void> Function(Uri)? ensureAccess,
    HttpClient Function(Uri target)? firstContactClient,
    HttpClient Function(String fingerprint)? pinnedClient,
    Duration timeout = linkRequestTimeout,
    Duration pairWaitMinInterval = linkPairWaitMinInterval,
  }) : _ensureAccess = ensureAccess ?? LocalNetworkAccess.instance.ensureAccess,
       _firstContactClient = firstContactClient ?? linkFirstContactHttpClient,
       _pinnedClient = pinnedClient ?? linkPinnedHttpClient,
       _timeout = timeout,
       _pairWaitMinInterval = pairWaitMinInterval;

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
    required String pin,
    required LinkDeviceIdentity device,
  }) async {
    if (!_pinPattern.hasMatch(pin)) {
      throw const LinkPairingException(LinkPairingError.badPin);
    }
    final origin = Uri.parse(target.address);
    final client = _pinnedClient(target.fingerprint);
    try {
      await _ensureAccess(origin);
      final response = await linkHttpSend(
        client,
        'POST',
        origin.replace(path: '$linkApiPath/pair'),
        json: {
          'deviceId': device.deviceId,
          'name': device.name,
          'platform': device.platform,
          'proof': linkPairingProof(
            pin: pin,
            fingerprint: target.fingerprint,
            deviceId: device.deviceId,
          ),
        },
        timeout: _timeout,
      );
      final observed = response.certificateFingerprint;
      if (observed != null && observed != target.fingerprint) {
        throw const LinkPairingException(LinkPairingError.certificateMismatch);
      }
      final body = response.body;
      if (response.statusCode == 429) {
        throw const LinkPairingException(LinkPairingError.tooManyAttempts);
      }
      if (response.statusCode == 403) {
        throw LinkPairingException(switch (body is Map ? body['error'] : null) {
          'bad_proof' => LinkPairingError.badPin,
          'pairing_closed' => LinkPairingError.pairingClosed,
          _ => LinkPairingError.failed,
        });
      }
      if (!response.ok || body is! Map) {
        throw const LinkPairingException(LinkPairingError.failed);
      }
      return _pairingResult(body, target);
    } catch (error) {
      throw _classify(error);
    } finally {
      client.close(force: true);
    }
  }

  @override
  Future<LinkPairingResult> pairWithoutPin(
    LinkPairingTarget target, {
    required LinkDeviceIdentity device,
    required LinkPairingCancellation cancellation,
    void Function(bool pending)? onPending,
  }) async {
    if (target.info.features?.contains(LinkHostFeatures.pairRequest) != true) {
      throw const LinkPairingException(LinkPairingError.incompatible);
    }
    final origin = Uri.parse(target.address);
    final client = _pinnedClient(target.fingerprint);
    cancellation._attach(client);
    try {
      await _ensureAccess(origin);
      _throwIfCancelled(cancellation);
      final response = await linkHttpSend(
        client,
        'POST',
        origin.replace(path: '$linkApiPath/pair/request'),
        json: {
          'deviceId': device.deviceId,
          'name': device.name,
          'platform': device.platform,
        },
        timeout: _timeout,
      );
      _checkPinnedResponse(response, target);
      if (response.statusCode == 429) {
        throw const LinkPairingException(LinkPairingError.tooManyAttempts);
      }
      if (response.statusCode == 400) {
        throw const LinkPairingException(LinkPairingError.failed);
      }
      if (response.statusCode == 200) {
        return _pairingResult(response.body, target);
      }
      if (response.statusCode != 202 || response.body is! Map) {
        throw const LinkPairingException(LinkPairingError.failed);
      }
      final requestId = (response.body as Map)['requestId'];
      if (requestId is! String || requestId.isEmpty) {
        throw const LinkPairingException(LinkPairingError.failed);
      }
      onPending?.call(true);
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
            onPending?.call(false);
            return _pairingResult(wait.body, target);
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
    final observed = response.certificateFingerprint;
    if (observed != null && observed != target.fingerprint) {
      throw const LinkPairingException(LinkPairingError.certificateMismatch);
    }
  }

  static LinkPairingResult _pairingResult(
    Object? body,
    LinkPairingTarget target,
  ) {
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
