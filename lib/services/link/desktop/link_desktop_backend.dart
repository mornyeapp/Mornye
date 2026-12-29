import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mornye/services/link/desktop/link_phone_host_backend.dart';
import 'package:mornye/services/link/link_pairing_code.dart';
import 'package:mornye/services/link/link_permissions.dart';
import 'package:mornye/services/link/link_protocol.dart';
import 'package:mornye/services/platform_bridge.dart';
import 'package:mornye/utils/desktop_platform.dart';

String _string(Object? value) => value is String ? value.trim() : '';

int _int(Object? value) => value is num ? value.toInt() : 0;

List<String> _strings(Object? value) => [
  if (value is List)
    for (final item in value)
      if (item is String && item.trim().isNotEmpty) item.trim(),
];

/// The running server as `linkStart` and `linkStatus` report it.
class LinkHostServer {
  const LinkHostServer({
    required this.port,
    required this.fingerprint,
    required this.serverId,
    required this.name,
    this.addresses = const [],
    this.receivedDir = '',
  });

  factory LinkHostServer.fromJson(Map<String, dynamic> json) => LinkHostServer(
    port: _int(json['port']),
    fingerprint: _string(json['fingerprint']).toLowerCase(),
    serverId: _string(json['serverId']),
    name: _string(json['name']),
    addresses: _strings(json['addresses']),
    receivedDir: _string(json['receivedDir']),
  );

  final int port;

  /// Lowercase hex SHA-256 of the certificate.
  final String fingerprint;
  final String serverId;
  final String name;

  /// Local addresses phones can reach. The server sends full
  /// `https://<ip>:<port>` URLs; a bare IP is also accepted.
  final List<String> addresses;

  /// Where song files phones upload (`PUT files/<name>`) land, or empty.
  final String receivedDir;

  /// The first 8 hex characters phones show while pairing.
  String get shortFingerprint => linkShortFingerprint(fingerprint);

  /// `https://<address>:<port>` for each address.
  List<String> get urls => [
    for (final address in addresses)
      if (address.startsWith('https://'))
        address
      else
        'https://${address.contains(':') ? '[$address]' : address}:$port',
  ];
}

/// The fingerprint prefix shown beside a pairing PIN.
String linkShortFingerprint(String fingerprint) =>
    fingerprint.length <= 8 ? fingerprint : fingerprint.substring(0, 8);

/// The security code grouped for reading: `1a2b 3c4d`.
String linkGroupedCode(String code) =>
    code.length == 8 ? '${code.substring(0, 4)} ${code.substring(4)}' : code;

/// A device that owns a key: a paired phone or a Subsonic app.
class LinkPairedDevice {
  const LinkPairedDevice({
    required this.deviceId,
    required this.name,
    required this.platform,
    this.pairedMs = 0,
    this.lastSeenMs = 0,
    this.connected = false,
    this.permissions,
    Set<LinkPermission>? chosen,
    this.subsonicOnly = false,
  }) : chosen = chosen ?? permissions;

  factory LinkPairedDevice.fromJson(Map<String, dynamic> json) =>
      LinkPairedDevice(
        deviceId: _string(json['deviceId']),
        name: _string(json['name']),
        platform: _string(json['platform']),
        pairedMs: _int(json['pairedMs']),
        lastSeenMs: _int(json['lastSeenMs']),
        connected: json['connected'] == true,
        permissions: linkPermissionsFromJson(json['permissions']),
        chosen: linkChosenPermissionsFromJson(json['chosen']),
        subsonicOnly: json['subsonicOnly'] == true,
      );

  final String deviceId;
  final String name;

  /// `android`, `ios`, `macos`, `windows`, `linux` or `subsonic`.
  final String platform;
  final int pairedMs;
  final int lastSeenMs;
  final bool connected;

  /// What the device may do here; null from a server without permissions,
  /// which allows everything.
  final Set<LinkPermission>? permissions;

  /// The owner's choices, also those that wait for a requirement to be on;
  /// [permissions] when the server does not tell them apart.
  final Set<LinkPermission>? chosen;

  /// A Subsonic app key that reaches only the Subsonic API.
  final bool subsonicOnly;

  bool get isSubsonicApp => platform == 'subsonic';

  bool allows(LinkPermission permission) =>
      permissions?.contains(permission) ?? true;

  LinkPairedDevice withPermissions(Set<LinkPermission> chosen) =>
      LinkPairedDevice(
        deviceId: deviceId,
        name: name,
        platform: platform,
        pairedMs: pairedMs,
        lastSeenMs: lastSeenMs,
        connected: connected,
        permissions: linkEffectivePermissions(chosen),
        chosen: chosen,
        subsonicOnly: subsonicOnly,
      );
}

class LinkPairingWindow {
  const LinkPairingWindow({
    required this.pin,
    required this.expiresMs,
    required this.fingerprint,
    this.secret = '',
    this.serverId = '',
    this.addresses = const [],
  });

  factory LinkPairingWindow.fromJson(Map<String, dynamic> json) =>
      LinkPairingWindow(
        pin: _string(json['pin']),
        expiresMs: _int(json['expiresMs']),
        fingerprint: _string(json['fingerprint']).toLowerCase(),
        secret: _string(json['secret']),
        serverId: _string(json['serverId']),
        addresses: _strings(json['addresses']),
      );

  final String pin;

  /// When the window closes, in Unix milliseconds.
  final int expiresMs;
  final String fingerprint;

  /// The secret of the code to scan, longer than the PIN.
  final String secret;
  final String serverId;

  /// Where phones reach the server, as `https://<ip>:<port>`.
  final List<String> addresses;

  /// The text of the code to scan, or null without what it needs, such as an
  /// address on the network.
  String? get scanText => scanTextFor(addresses);

  /// A network change updates the QR without extending the pairing window.
  String? scanTextFor(List<String> addresses) {
    final uris = [for (final address in addresses) ?Uri.tryParse(address)];
    if (uris.isEmpty) return null;
    return LinkPairingCode(
      fingerprint: fingerprint,
      secret: secret,
      serverId: serverId,
      port: uris.first.port,
      hosts: [for (final uri in uris.take(LinkPairingCode.maxHosts)) uri.host],
    ).encode();
  }
}

/// A key minted for a third-party Subsonic app.
class LinkAppKey {
  const LinkAppKey({required this.deviceId, required this.apiKey});

  factory LinkAppKey.fromJson(Map<String, dynamic> json) => LinkAppKey(
    deviceId: _string(json['deviceId']),
    apiKey: _string(json['apiKey']),
  );

  final String deviceId;
  final String apiKey;
}

/// Why a pairing window closed (`linkPairingEnded`).
enum LinkPairingEndReason { paired, expired, attempts, cancelled }

/// How a pairing window ended, as the pairing dialog reports it.
sealed class LinkPairingEvent {
  const LinkPairingEvent();
}

/// A phone paired (`linkPaired`).
class LinkPairedEvent extends LinkPairingEvent {
  const LinkPairedEvent({
    required this.deviceId,
    required this.name,
    required this.platform,
  });

  factory LinkPairedEvent.fromJson(Map<String, dynamic> json) =>
      LinkPairedEvent(
        deviceId: _string(json['deviceId']),
        name: _string(json['name']),
        platform: _string(json['platform']),
      );

  final String deviceId;
  final String name;
  final String platform;
}

/// The window closed (`linkPairingEnded`).
class LinkPairingEndedEvent extends LinkPairingEvent {
  const LinkPairingEndedEvent(this.reason);

  /// From the `reason` the server sends; an unknown one reads as cancelled.
  factory LinkPairingEndedEvent.fromReason(String? reason) =>
      LinkPairingEndedEvent(
        LinkPairingEndReason.values.asNameMap()[reason] ??
            LinkPairingEndReason.cancelled,
      );

  final LinkPairingEndReason reason;
}

/// A phone asking to pair without a PIN (`pair/request`), or the end of
/// such a request.
sealed class LinkPairRequestEvent {
  const LinkPairRequestEvent(this.requestId);

  final String requestId;
}

/// A phone asks to pair (`linkPairRequest`); the owner allows or denies it.
class LinkPairRequestAsked extends LinkPairRequestEvent {
  const LinkPairRequestAsked({
    required String requestId,
    required this.deviceId,
    required this.name,
    required this.platform,
    this.address = '',
    this.code = '',
    this.expiresMs = 0,
  }) : super(requestId);

  factory LinkPairRequestAsked.fromJson(Map<String, dynamic> json) =>
      LinkPairRequestAsked(
        requestId: _string(json['requestId']),
        deviceId: _string(json['deviceId']),
        name: _string(json['name']),
        platform: _string(json['platform']),
        address: _string(json['address']),
        code: _string(json['code']),
        expiresMs: _int(json['expiresMs']),
      );

  final String deviceId;
  final String name;
  final String platform;

  /// The phone's IP address.
  final String address;

  /// The six digits the phone shows too.
  final String code;

  /// When the request expires unanswered, in Unix milliseconds.
  final int expiresMs;
}

/// A request expired before anyone answered it, or the phone asked again
/// and shows another code now (`linkPairRequestEnded`).
class LinkPairRequestEnded extends LinkPairRequestEvent {
  const LinkPairRequestEnded(super.requestId);

  factory LinkPairRequestEnded.fromJson(Map<String, dynamic> json) =>
      LinkPairRequestEnded(_string(json['requestId']));
}

/// The desktop server calls of the link contract (section 6) and its
/// inbound events. [PlatformLinkDesktopBackend] goes through
/// [PlatformBridge], [ChannelLinkHostBackend] runs the same server on a
/// phone; tests fake it.
abstract interface class LinkDesktopBackend {
  /// Starts the server as [name], announcing [platform] and the optional
  /// abilities [features] ([LinkHostFeatures]) to clients.
  Future<LinkHostServer> start({
    required String name,
    int? port,
    String platform = '',
    List<String>? features,
  });
  Future<void> stop();

  /// The server as it runs now, or null while stopped.
  Future<({LinkHostServer? server, List<LinkClientInfo> clients})> status();

  /// Returns the number of songs the server loaded.
  Future<int> setCatalog(String path);
  Future<LinkPairingWindow> beginPairing();
  Future<void> endPairing();
  Future<List<LinkPairedDevice>> devices();
  Future<void> revoke(String deviceId);

  /// Sets what [deviceId] may do, at once for its live session; returns the
  /// choices as stored. Those whose requirements are off are kept but do
  /// not count.
  Future<Set<LinkPermission>> setPermissions(
    String deviceId,
    Set<LinkPermission> permissions,
  );
  Future<LinkAppKey> createKey(String name);
  Future<void> reply(String requestId, {Object? result, LinkException? error});

  /// Sends [message] to [deviceId], or to every connected phone.
  Future<int> send(Map<String, dynamic> message, {String? deviceId});

  /// Whether each audio file of [paths] embeds a picture the server would
  /// serve; null for one that is not a readable file.
  Future<List<bool?>> embeddedPictures(List<String> paths);

  /// "Trust this network": new phones on the trusted subnets pair without
  /// asking. Turning it on without [subnets] takes the private networks this
  /// computer is on now; [subnets] restores saved ones. Returns the subnets
  /// now trusted. Works while stopped; the next start keeps it.
  Future<List<String>> setTrustNetwork(bool trust, {List<String>? subnets});

  /// Allows or denies a [LinkPairRequestAsked]. False when it expired or
  /// was answered already.
  Future<bool> answerPairRequest(String requestId, {required bool allow});

  Stream<LinkRequestEvent> get requests;
  Stream<LinkMessageEvent> get messages;
  Stream<List<LinkClientInfo>> get clients;
  Stream<LinkPairingEvent> get pairing;
  Stream<LinkPairRequestEvent> get pairRequests;
}

/// A forwarded request before routing (`linkRequest`).
class LinkRequestEvent {
  const LinkRequestEvent({
    required this.requestId,
    required this.op,
    required this.deviceId,
    required this.args,
  });

  factory LinkRequestEvent.fromJson(Map<String, dynamic> json) =>
      LinkRequestEvent(
        requestId: _string(json['requestId']),
        op: _string(json['op']),
        deviceId: _string(json['deviceId']),
        args: _map(json['args']),
      );

  final String requestId;
  final String op;
  final String deviceId;
  final Map<String, dynamic> args;
}

/// A phone's WebSocket message (`linkMessage`).
class LinkMessageEvent {
  const LinkMessageEvent({required this.deviceId, required this.message});

  factory LinkMessageEvent.fromJson(Map<String, dynamic> json) =>
      LinkMessageEvent(
        deviceId: _string(json['deviceId']),
        message: _map(json['message']),
      );

  final String deviceId;
  final Map<String, dynamic> message;

  String get type => message['type'] as String? ?? '';
}

Map<String, dynamic> _map(Object? value) => value is Map
    ? value.map((key, value) => MapEntry(key.toString(), value))
    : <String, dynamic>{};

List<LinkClientInfo> linkClientsFromJson(Object? value) => [
  if (value is List)
    for (final client in value) ?LinkClientInfo.fromJson(client),
];

class PlatformLinkDesktopBackend implements LinkDesktopBackend {
  const PlatformLinkDesktopBackend();

  @override
  Future<LinkHostServer> start({
    required String name,
    int? port,
    String platform = '',
    List<String>? features,
  }) async => LinkHostServer.fromJson(
    await PlatformBridge.linkStart(
      name: name,
      port: port,
      platform: platform,
      features: features,
    ),
  );

  @override
  Future<void> stop() => PlatformBridge.linkStop();

  @override
  Future<({LinkHostServer? server, List<LinkClientInfo> clients})>
  status() async {
    final json = await PlatformBridge.linkStatus();
    return (
      server: json['running'] == true ? LinkHostServer.fromJson(json) : null,
      clients: linkClientsFromJson(json['clients']),
    );
  }

  @override
  Future<int> setCatalog(String path) async =>
      _int((await PlatformBridge.linkSetCatalog(path))['songs']);

  @override
  Future<LinkPairingWindow> beginPairing() async =>
      LinkPairingWindow.fromJson(await PlatformBridge.linkBeginPairing());

  @override
  Future<void> endPairing() => PlatformBridge.linkEndPairing();

  @override
  Future<List<LinkPairedDevice>> devices() async => [
    for (final device in await PlatformBridge.linkDevices())
      LinkPairedDevice.fromJson(device),
  ];

  @override
  Future<void> revoke(String deviceId) => PlatformBridge.linkRevoke(deviceId);

  @override
  Future<Set<LinkPermission>> setPermissions(
    String deviceId,
    Set<LinkPermission> permissions,
  ) async => linkStoredPermissions(
    await PlatformBridge.linkSetPermissions(
      deviceId,
      linkPermissionsToJson(permissions),
    ),
    permissions,
  );

  @override
  Future<LinkAppKey> createKey(String name) async =>
      LinkAppKey.fromJson(await PlatformBridge.linkCreateKey(name));

  @override
  Future<void> reply(
    String requestId, {
    Object? result,
    LinkException? error,
  }) => PlatformBridge.linkReply(
    requestId,
    result: result,
    error: error?.toJson(),
  );

  @override
  Future<int> send(Map<String, dynamic> message, {String? deviceId}) =>
      PlatformBridge.linkSend(message, deviceId: deviceId);

  @override
  Future<List<bool?>> embeddedPictures(List<String> paths) =>
      PlatformBridge.linkEmbeddedPictures(paths);

  @override
  Future<List<String>> setTrustNetwork(bool trust, {List<String>? subnets}) =>
      PlatformBridge.linkSetTrustNetwork(trust, subnets: subnets);

  @override
  Future<bool> answerPairRequest(String requestId, {required bool allow}) =>
      PlatformBridge.linkAnswerPairRequest(requestId, allow: allow);

  @override
  Stream<LinkRequestEvent> get requests =>
      PlatformBridge.linkRequestEvents().map(LinkRequestEvent.fromJson);

  @override
  Stream<LinkMessageEvent> get messages =>
      PlatformBridge.linkMessageEvents().map(LinkMessageEvent.fromJson);

  @override
  Stream<List<LinkClientInfo>> get clients => PlatformBridge.linkClientEvents()
      .map((json) => linkClientsFromJson(json['clients']));

  @override
  Stream<LinkPairingEvent> get pairing => _mergePairing(
    PlatformBridge.linkPairedEvents().map(LinkPairedEvent.fromJson),
    PlatformBridge.linkPairingEndedEvents().map(
      LinkPairingEndedEvent.fromReason,
    ),
  );

  @override
  Stream<LinkPairRequestEvent> get pairRequests =>
      PlatformBridge.linkPairRequestEvents().map(
        (json) => json['ended'] == true
            ? LinkPairRequestEnded.fromJson(json)
            : LinkPairRequestAsked.fromJson(json),
      );
}

Stream<LinkPairingEvent> _mergePairing(
  Stream<LinkPairingEvent> paired,
  Stream<LinkPairingEvent> ended,
) => Stream.multi((listener) {
  final subscriptions = [
    paired.listen(listener.addSync, onError: listener.addErrorSync),
    ended.listen(listener.addSync, onError: listener.addErrorSync),
  ];
  listener.onCancel = () async {
    for (final subscription in subscriptions) {
      await subscription.cancel();
    }
  };
}, isBroadcast: true);

/// The server calls the host uses: the desktop's own backend, or the phone's
/// Link channels. Tests override it.
final linkDesktopBackendProvider = Provider<LinkDesktopBackend>((ref) {
  if (isDesktopPlatform) return const PlatformLinkDesktopBackend();
  final backend = ChannelLinkHostBackend();
  ref.onDispose(backend.dispose);
  return backend;
});
