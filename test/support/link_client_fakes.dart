import 'dart:async';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:mornye/services/link/client/link_client_controller.dart';
import 'package:mornye/services/link/client/link_client_discovery.dart';
import 'package:mornye/services/link/client/link_client_library.dart';
import 'package:mornye/services/link/client/link_client_pairing.dart';
import 'package:mornye/services/link/client/link_client_session.dart';
import 'package:mornye/services/link/client/link_client_store.dart';
import 'package:mornye/services/link/client/link_pairing_exchange.dart';
import 'package:mornye/services/link/link_client_api.dart';
import 'package:mornye/services/link/link_protocol.dart';
import 'package:mornye/services/local_network_access.dart';
import 'package:mornye/services/network_storage_service.dart';

/// A stable fake certificate fingerprint per server id.
String linkTestFingerprint(String serverId) =>
    serverId.codeUnitAt(0).toRadixString(16).padLeft(2, '0') * 32;

LinkPairingTarget linkTestTarget(
  String serverId, {
  String host = '10.0.0.2',
  bool pairing = true,
  LinkPublicEndpoint? publicEndpoint,
  List<String>? features,
  bool canPair = true,
}) => LinkPairingTarget(
  address: 'https://$host:47710',
  info: LinkServerInfo(
    serverId: serverId,
    name: 'Desktop $serverId',
    protocol: linkProtocolVersion,
    appVersion: '5.3.0',
    fingerprint: linkTestFingerprint(serverId),
    pairing: pairing,
    publicEndpoint: publicEndpoint,
    features: canPair
        ? [...?features, LinkHostFeatures.pairExchange]
        : features,
  ),
);

/// The phone's half of pairing without its cryptography, which the Rust
/// tests cover: messages name what they were made from.
class FakeLinkPairingExchange implements LinkPairingExchange {
  final started = <Map<String, String>>[];

  /// What a computer that knows the secret answers `pair/finish` with.
  static const computerConfirm = 'computer confirms';

  @override
  Future<({String id, String message})> start({
    required String method,
    required String secret,
    required String deviceId,
    required String serverId,
    required String fingerprint,
  }) async {
    started.add({
      'method': method,
      'secret': secret,
      'deviceId': deviceId,
      'serverId': serverId,
      'fingerprint': fingerprint,
    });
    return (id: '${started.length}', message: 'phone message');
  }

  @override
  Future<String> confirm(String id, String message) async =>
      'phone confirms $message';

  @override
  Future<bool> verify(String id, String confirm) async =>
      confirm == computerConfirm;

  @override
  Future<({String value, String commitment})> commit({
    required String deviceId,
    required String fingerprint,
  }) async => (value: 'phone value', commitment: 'commitment');

  @override
  Future<String> code({
    required String deviceId,
    required String fingerprint,
    required String value,
    required String hostValue,
  }) async => '$value $hostValue $fingerprint';
}

class FakeLinkSession implements LinkSession, LinkPublicOriginClient {
  FakeLinkSession(this.server, this.apiKey);

  @override
  LinkServerRecord server;
  final String apiKey;
  final _states = StreamController<LinkConnectionState>.broadcast();
  final _messages = StreamController<Map<String, dynamic>>.broadcast();
  final calls = <String>[];
  bool disposed = false;

  @override
  LinkConnectionState connectionState = LinkConnectionState.disconnected;

  @override
  LinkSessionIssue? issue;
  Uri? publicOrigin;
  bool usingSystemTrust = false;

  @override
  Uri get activeOrigin => publicOrigin ?? Uri.parse(server.address);

  @override
  bool get activeOriginIsPublic => publicOrigin != null;

  @override
  bool get activeOriginUsesSystemTrust => usingSystemTrust;

  @override
  bool matchesApiKey(String apiKey) => this.apiKey == apiKey;

  bool get hasStateListener => _states.hasListener;

  bool get hasMessageListener => _messages.hasListener;

  void emit(LinkConnectionState state, [LinkSessionIssue? reason]) {
    connectionState = state;
    issue = reason;
    _states.add(state);
  }

  void push(Map<String, dynamic> message) => _messages.add(message);

  @override
  Stream<LinkConnectionState> get connectionStates => _states.stream;

  @override
  Stream<Map<String, dynamic>> get messages => _messages.stream;

  @override
  void send(Map<String, dynamic> message) => calls.add('send');

  @override
  Future<Object?> get(String op, [Map<String, String> query = const {}]) =>
      throw UnimplementedError();

  @override
  Future<Object?> post(String op, Map<String, dynamic> body) =>
      throw UnimplementedError();

  @override
  Future<void> upload(
    String name,
    File file, {
    void Function(int sent)? onProgress,
    String? purpose,
  }) => throw UnimplementedError();

  @override
  void start() => calls.add('start');

  @override
  void pause() => calls.add('pause');

  @override
  void resume() => calls.add('resume');

  @override
  void reconnectNow() => calls.add('reconnect');

  /// What [networkChanged] was told, in order.
  final localNetworks = <bool>[];

  @override
  void networkChanged({required bool localNetwork}) {
    localNetworks.add(localNetwork);
    // Only changes after [start] reconnect; the first tells the network.
    if (calls.isNotEmpty) calls.add('network');
  }

  /// What [holdRoute] was told last.
  bool routeHeld = false;

  @override
  void holdRoute(bool hold) => routeHeld = hold;

  @override
  void updateServer(LinkServerRecord server) {
    this.server = server;
    calls.add('update ${server.address}');
  }

  @override
  Future<void> dispose() async {
    disposed = true;
    await _states.close();
    await _messages.close();
  }
}

class FakeLinkBrowser implements LinkServiceBrowser {
  StreamController<LinkServiceEvent>? events;
  int started = 0;
  int stopped = 0;

  @override
  Future<Stream<LinkServiceEvent>> start() async {
    started++;
    events = StreamController<LinkServiceEvent>();
    return events!.stream;
  }

  @override
  Future<void> stop() async {
    stopped++;
    unawaited(events?.close());
    events = null;
  }

  /// A desktop advertising [serverId] at [host].
  void resolve(
    String serverId,
    String host, {
    String? fingerprint,
    List<String> otherHosts = const [],
  }) => events!.add(
    LinkServiceResolved(
      name: 'Desktop $serverId',
      port: 47710,
      addresses: [host, ...otherHosts],
      attributes: {
        'v': '1',
        'id': serverId,
        'fp': fingerprint ?? linkTestFingerprint(serverId),
      },
    ),
  );
}

class FakeLinkBridge implements LinkLibraryBridge {
  final connections = <String, NetworkConnection>{};
  final calls = <String>[];
  final librarySources = <String, bool>{};
  Future<void> Function()? beforeSourceAdd;

  /// The latest reachability reported for each connection.
  final reachable = <String, bool>{};

  @override
  Future<NetworkConnection?> connection(String connectionId) async =>
      connections[connectionId];

  @override
  void setReachable(String connectionId, {required bool reachable}) =>
      this.reachable[connectionId] = reachable;

  @override
  Future<void> saveConnection(NetworkConnection connection) async {
    connections[connection.id] = connection;
    calls.add('save ${connection.id}');
  }

  @override
  Future<void> updateAddress(
    String connectionId,
    String address, {
    bool clearCertificatePin = false,
    String? certificatePin,
  }) async => calls.add(
    'address $connectionId $address${clearCertificatePin
        ? ' unpinned'
        : certificatePin != null
        ? ' pinned'
        : ''}',
  );

  @override
  Future<void> addLibrarySource(NetworkConnection connection) async {
    await beforeSourceAdd?.call();
    librarySources[connection.id] = true;
    calls.add('source ${connection.id}');
  }

  @override
  Future<void> setLibrarySourceEnabled(
    String connectionId,
    bool enabled,
  ) async {
    if (enabled) {
      final saved = connections[connectionId];
      if (saved != null) await addLibrarySource(saved);
    } else {
      if (librarySources.containsKey(connectionId)) {
        librarySources[connectionId] = false;
      }
      calls.add('hide $connectionId');
    }
  }

  @override
  Future<void> rescan(String connectionId) async =>
      calls.add('rescan $connectionId');

  @override
  Future<void> removeConnection(String connectionId) async {
    connections.remove(connectionId);
    librarySources.remove(connectionId);
    calls.add('remove $connectionId');
  }
}

class FakeLinkPairing implements LinkPairingApi {
  /// Desktops [probe] finds, by host.
  final targets = <String, LinkPairingTarget>{};
  final probes = <({Uri address, String? expectedFingerprint})>[];

  /// The secrets given to [pair], and where they came from.
  final pins = <String>[];
  final methods = <LinkPairingMethod>[];
  final devices = <LinkDeviceIdentity>[];
  final requestCancellations = <LinkPairingCancellation>[];

  /// The code a host's owner is asked to compare.
  static const code = '483920';

  /// Whether that owner was asked; false on a network the host trusts.
  bool requestCompared = true;
  String key = 'key-1';
  LinkPairingError? probeError;
  LinkPairingError? error;
  LinkPairingError? requestError;

  /// What `pair` throws that is no pairing error, as failing storage does.
  Object? pairFailure;

  /// Holds `pairWithoutPin` after it reports the code, as a host waiting for
  /// approval does; a cancellation seen once it is released throws.
  Completer<void>? requestHold;

  /// Runs once the host approved, before the result is returned.
  void Function(LinkPairingCancellation cancellation)? onRequestApproved;

  @override
  Future<LinkPairingTarget> probe(
    Uri address, {
    String? expectedFingerprint,
  }) async {
    probes.add((address: address, expectedFingerprint: expectedFingerprint));
    if (probeError case final error?) throw LinkPairingException(error);
    final target = targets[address.host];
    if (target == null) {
      throw const LinkPairingException(LinkPairingError.unreachable);
    }
    return target;
  }

  @override
  Future<LinkPairingResult> pair(
    LinkPairingTarget target, {
    required String secret,
    required LinkDeviceIdentity device,
    LinkPairingMethod method = LinkPairingMethod.pin,
  }) async {
    pins.add(secret);
    methods.add(method);
    devices.add(device);
    if (error case final error?) throw LinkPairingException(error);
    if (pairFailure case final failure?) throw failure;
    return LinkPairingResult(
      apiKey: key,
      serverId: target.info.serverId,
      name: target.info.name,
      fingerprint: target.fingerprint,
    );
  }

  @override
  Future<LinkPairingResult> pairWithoutPin(
    LinkPairingTarget target, {
    required LinkDeviceIdentity device,
    required LinkPairingCancellation cancellation,
    void Function(String code)? onCode,
  }) async {
    devices.add(device);
    requestCancellations.add(cancellation);
    if (requestCompared) onCode?.call(code);
    if (requestError case final error?) throw LinkPairingException(error);
    if (requestHold case final hold?) await hold.future;
    if (cancellation.isCancelled) {
      throw const LinkPairingException(LinkPairingError.cancelled);
    }
    onRequestApproved?.call(cancellation);
    return LinkPairingResult(
      apiKey: key,
      serverId: target.info.serverId,
      name: target.info.name,
      fingerprint: target.fingerprint,
      compared: requestCompared,
    );
  }
}

class _KeepConnected extends Notifier<bool> {
  @override
  bool build() => false;

  void set(bool keep) => state = keep;
}

final _keepConnectedProvider = NotifierProvider<_KeepConnected, bool>(
  _KeepConnected.new,
);

/// The client's providers wired to fakes. Tests set
/// `SharedPreferences.setMockInitialValues` first.
class LinkClientHarness {
  LinkClientHarness({
    this.supported = true,
    this.platform = 'android',
    this.networkChanges = const Stream<void>.empty(),
    this.tetheringChanges = const Stream<bool>.empty(),
    this.checkNetwork,
    this.updateBackgroundConnection,
    this.createSession,
  });

  final bool supported;
  final String platform;
  final Stream<void> networkChanges;
  final Stream<bool> tetheringChanges;
  final Future<bool> Function()? checkNetwork;
  final Future<void> Function(String?)? updateBackgroundConnection;

  /// Builds the sessions instead of [FakeLinkSession], which then stays
  /// out of [sessions].
  final LinkSession Function(
    LinkServerRecord server,
    String apiKey,
    LinkDeviceIdentity device,
  )?
  createSession;
  final backgroundConnections = <String?>[];
  final browser = FakeLinkBrowser();
  final bridge = FakeLinkBridge();
  final pairing = FakeLinkPairing();
  final sessions = <FakeLinkSession>[];
  bool localNetworkAllowed = true;
  bool onWifi = true;

  /// Addresses whose server does not hold the certificate it announces.
  final impostors = <String>{};

  /// Holds the check of a found address back until it completes.
  Completer<void>? proof;

  List<Override> get overrides => [
    linkClientSupportedProvider.overrideWithValue(supported),
    linkClientEnvironmentProvider.overrideWithValue(
      LinkClientEnvironment(
        deviceName: () async => 'Test phone',
        platform: platform,
        appVersion: '5.3.0',
        createBrowser: () => browser,
        createSession: (server, apiKey, device) {
          if (createSession case final create?) {
            return create(server, apiKey, device);
          }
          final session = FakeLinkSession(server, apiKey);
          sessions.add(session);
          return session;
        },
        ensureLocalNetwork: () async {
          if (!localNetworkAllowed) {
            throw const LocalNetworkPermissionException();
          }
        },
        onLocalNetwork: checkNetwork ?? () async => onWifi,
        holdsCertificate: (address, _) async {
          await proof?.future;
          return !impostors.contains(address);
        },
        networkChanges: networkChanges,
        tetheringChanges: tetheringChanges,
        updateBackgroundConnection: (name) async {
          backgroundConnections.add(name);
          await updateBackgroundConnection?.call(name);
        },
      ),
    ),
    linkClientStoreProvider.overrideWithValue(LinkClientStore()),
    linkPairingApiProvider.overrideWithValue(pairing),
    linkLibraryBridgeProvider.overrideWithValue(bridge),
    linkKeepConnectedProvider.overrideWith(
      (ref) => ref.watch(_keepConnectedProvider),
    ),
  ];

  late final container = ProviderContainer(overrides: overrides);

  /// Sets [linkKeepConnectedProvider], as the app root does while the
  /// desktop plays for the phone.
  void keepConnected(bool keep) =>
      container.read(_keepConnectedProvider.notifier).set(keep);

  LinkClientController get controller =>
      container.read(linkClientControllerProvider.notifier);
  LinkClientState get state => container.read(linkClientControllerProvider);
  LinkClientApi? get active => container.read(linkActiveClientProvider);
  LinkClientApi? clientFor(String serverId) =>
      container.read(linkClientForServerProvider(serverId));

  /// Keeps the controller alive, as the app root does, and waits for it to
  /// load.
  Future<void> start() async {
    container.listen(linkClientControllerProvider, (_, _) {});
    await controller.ensureLoaded();
  }
}
