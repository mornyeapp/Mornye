import 'dart:async';
import 'dart:io';

import 'package:device_info_plus/device_info_plus.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mornye/constants/app_info.dart';
import 'package:mornye/services/connectivity_monitor.dart';
import 'package:mornye/services/link/client/link_client_bonsoir.dart';
import 'package:mornye/services/link/client/link_client_discovery.dart';
import 'package:mornye/services/link/client/link_client_http.dart';
import 'package:mornye/services/link/client/link_client_library.dart';
import 'package:mornye/services/link/client/link_client_pairing.dart';
import 'package:mornye/services/link/client/link_client_session.dart';
import 'package:mornye/services/link/client/link_client_store.dart';
import 'package:mornye/services/link/client/link_local_network.dart';
import 'package:mornye/services/link/features/link_phone_options.dart';
import 'package:mornye/services/link/link_client_api.dart';
import 'package:mornye/services/link/link_pairing_code.dart';
import 'package:mornye/services/link/link_permissions.dart';
import 'package:mornye/services/link/link_protocol.dart';
import 'package:mornye/services/local_network_access.dart';
import 'package:mornye/services/network_storage_service.dart';
import 'package:mornye/services/platform_bridge.dart';
import 'package:mornye/utils/logger.dart';

final _log = AppLogger('LinkClient');

/// Whether this device runs the phone side of Mornye Link.
final linkClientSupportedProvider = Provider<bool>(
  (ref) => Platform.isAndroid || Platform.isIOS,
);

/// Device inputs of the client, replaced in tests.
class LinkClientEnvironment {
  const LinkClientEnvironment({
    required this.deviceName,
    required this.platform,
    required this.appVersion,
    required this.createBrowser,
    required this.createSession,
    required this.ensureLocalNetwork,
    required this.onLocalNetwork,
    this.networkChanges = const Stream<void>.empty(),
    this.tetheringChanges = const Stream<bool>.empty(),
    this.updateBackgroundConnection,
    this.holdsCertificate = linkHoldsCertificate,
  });

  /// The name desktops list this phone under.
  final Future<String> Function() deviceName;

  /// `android` or `ios`.
  final String platform;
  final String appVersion;
  final LinkServiceBrowser Function() createBrowser;
  final LinkSession Function(
    LinkServerRecord server,
    String apiKey,
    LinkDeviceIdentity device,
  )
  createSession;

  /// Asks for local network access where the OS gates it; throws
  /// [LocalNetworkPermissionException] when refused.
  final Future<void> Function() ensureLocalNetwork;

  /// Whether this phone has a local interface, including one it shares.
  final Future<bool> Function() onLocalNetwork;

  /// Interface changes can invalidate discovery even when Wi-Fi stays on.
  final Stream<void> networkChanges;

  /// Downstream changes can leave the default connection untouched.
  final Stream<bool> tetheringChanges;

  /// Holds Android's connected-device foreground service for this computer,
  /// or releases it when [name] is null. Other platforms need no service.
  final Future<void> Function(String? name)? updateBackgroundConnection;

  /// Whether the server at an address proves it has a paired certificate.
  final Future<bool> Function(String address, String fingerprint)
  holdsCertificate;

  factory LinkClientEnvironment.device() => LinkClientEnvironment(
    deviceName: _deviceName,
    platform: Platform.isIOS ? 'ios' : 'android',
    appVersion: AppInfo.version,
    createBrowser: BonsoirLinkServiceBrowser.new,
    createSession: (server, apiKey, device) =>
        LinkClientSession(server: server, apiKey: apiKey, device: device),
    ensureLocalNetwork: LocalNetworkAccess.instance.ensureGranted,
    onLocalNetwork: linkOnLocalNetwork,
    networkChanges: ConnectivityMonitor.instance.changes.map((_) {}),
    tetheringChanges: linkTetheringChanges(),
    updateBackgroundConnection: _updateBackgroundConnection,
  );

  static Future<void> _updateBackgroundConnection(String? name) async {
    if (!Platform.isAndroid) return;
    if (name == null) {
      await PlatformBridge.stopLinkConnectionService();
    } else if (!await PlatformBridge.startLinkConnectionService(name)) {
      throw StateError('Android could not keep the Link connection active');
    }
  }

  static Future<String> _deviceName() async {
    try {
      final info = DeviceInfoPlugin();
      if (Platform.isAndroid) {
        final android = await info.androidInfo;
        final name = android.name.trim();
        return name.isNotEmpty ? name : android.model;
      }
      if (Platform.isIOS) {
        final ios = await info.iosInfo;
        return ios.name.trim().isNotEmpty ? ios.name.trim() : ios.model;
      }
    } catch (error) {
      _log.w('Reading the device name failed: $error');
    }
    return Platform.isIOS ? 'iPhone' : 'Android';
  }
}

final linkClientEnvironmentProvider = Provider<LinkClientEnvironment>(
  (ref) => LinkClientEnvironment.device(),
);

final linkClientStoreProvider = Provider<LinkClientStore>(
  (ref) => LinkClientStore(),
);

final linkPairingApiProvider = Provider<LinkPairingApi>(
  (ref) => LinkPairingClient(),
);

final linkLibraryBridgeProvider = Provider<LinkLibraryBridge>(
  LinkNetworkLibraryBridge.new,
);

@immutable
class LinkClientState {
  const LinkClientState({
    this.loaded = false,
    this.servers = const [],
    this.activeServerId,
    this.connection = LinkConnectionState.disconnected,
    this.issue,
    this.connections = const {},
    this.issues = const {},
    this.discovered = const [],
    this.discovery = LinkDiscoveryStatus.idle,
    this.localNetworkAvailable = true,
  });

  final bool loaded;

  /// Paired desktops, in pairing order.
  final List<LinkServerRecord> servers;

  /// The desktop [linkActiveClientProvider] talks to.
  final String? activeServerId;

  /// The active session's connection.
  final LinkConnectionState connection;

  /// Why the active session last failed, cleared once it connects.
  final LinkSessionIssue? issue;

  /// Independent connection state for every paired computer.
  final Map<String, LinkConnectionState> connections;

  /// Independent last issue for every paired computer.
  final Map<String, LinkSessionIssue?> issues;

  /// Desktops on the network while discovery runs.
  final List<LinkDiscoveredServer> discovered;
  final LinkDiscoveryStatus discovery;

  /// Whether a LAN route is available for discovery and local sessions.
  final bool localNetworkAvailable;

  LinkServerRecord? get activeServer =>
      servers.where((s) => s.serverId == activeServerId).firstOrNull;

  /// Discovered desktops this phone is not paired with.
  List<LinkDiscoveredServer> get unpaired => [
    for (final server in discovered)
      if (!servers.any((s) => s.serverId == server.serverId)) server,
  ];

  LinkDiscoveredServer? discoveredServer(String serverId) =>
      discovered.where((s) => s.serverId == serverId).firstOrNull;

  LinkConnectionState connectionFor(String serverId) =>
      connections[serverId] ?? LinkConnectionState.disconnected;

  LinkSessionIssue? issueFor(String serverId) => issues[serverId];

  /// Whether discovery sees [server] with another certificate than the one
  /// it was paired with.
  bool certificateChanged(LinkServerRecord server) {
    final found = discoveredServer(server.serverId);
    return found != null && found.fingerprint != server.fingerprint;
  }

  LinkClientState copyWith({
    bool? loaded,
    List<LinkServerRecord>? servers,
    String? activeServerId,
    bool clearActiveServer = false,
    LinkConnectionState? connection,
    LinkSessionIssue? issue,
    bool clearIssue = false,
    Map<String, LinkConnectionState>? connections,
    Map<String, LinkSessionIssue?>? issues,
    List<LinkDiscoveredServer>? discovered,
    LinkDiscoveryStatus? discovery,
    bool? localNetworkAvailable,
  }) => LinkClientState(
    loaded: loaded ?? this.loaded,
    servers: servers ?? this.servers,
    activeServerId: clearActiveServer
        ? null
        : activeServerId ?? this.activeServerId,
    connection: connection ?? this.connection,
    issue: clearIssue ? null : issue ?? this.issue,
    connections: connections ?? this.connections,
    issues: issues ?? this.issues,
    discovered: discovered ?? this.discovered,
    discovery: discovery ?? this.discovery,
    localNetworkAvailable: localNetworkAvailable ?? this.localNetworkAvailable,
  );
}

/// The connection ids of the paired computers whose songs another paired
/// computer already brings to Library: two computers serving one NAS folder
/// announce the same [LinkServerRecord.libraryId], and Library shows (and
/// scans) it once. Of each such group, the first of [servers] keeps its
/// songs.
Set<String> linkSharedLibraryConnections(Iterable<LinkServerRecord> servers) {
  final shown = <String>{};
  return {
    for (final server in servers)
      if (server.libraryId case final id? when !shown.add(id))
        server.connectionId,
  };
}

/// [servers] with [first] ahead of the rest, the rest keeping their order.
List<LinkServerRecord> _firstOf(
  Iterable<LinkServerRecord> servers,
  bool Function(LinkServerRecord server) first,
) => [...servers.where(first), ...servers.where((s) => !first(s))];

/// The phone side of Mornye Link: paired desktops, discovery, pairing and
/// the active session it publishes through [linkActiveClientProvider].
/// The app root keeps it alive on phones; it does nothing elsewhere.
class LinkClientController extends Notifier<LinkClientState> {
  /// How long `catalog.changed` bursts settle before a rescan.
  static const rescanDelay = Duration(seconds: 2);
  static const discoveryRetryDelay = Duration(seconds: 2);
  static const discoveryRefreshInterval = Duration(seconds: 15);
  static const networkDiscoveryDuration = Duration(seconds: 30);

  /// In the background a computer that is off is looked for only now and
  /// then: searching keeps the phone's Wi-Fi awake.
  static const quietDiscoveryPause = Duration(minutes: 10);

  final Map<String, StreamSubscription<void>?> _regrantSubscriptions = {};
  final Map<String, LinkSession> _sessions = {};
  final Map<String, StreamSubscription<LinkConnectionState>>
  _stateSubscriptions = {};
  final Map<String, StreamSubscription<Map<String, dynamic>>>
  _messageSubscriptions = {};
  final Map<String, Timer> _rescans = {};

  /// The Library sources hidden because another paired computer serves the
  /// same library; shown again once that stops.
  Set<String> _sharedLibraries = const {};

  /// The live session for [serverId], independent of the selected player
  /// destination.
  LinkClientApi? clientFor(String serverId) => _sessions[serverId];
  LinkDiscovery? _discovery;
  AppLifecycleListener? _lifecycle;
  StreamSubscription<void>? _networkSubscription;
  StreamSubscription<bool>? _tetheringSubscription;
  Timer? _interfaceRefresh;
  var _tethered = false;
  var _pollInterfaces = false;
  var _networkCheck = 0;
  Timer? _discoveryRetry;
  Timer? _discoveryRefresh;
  Timer? _networkDiscovery;
  Timer? _quietDiscovery;
  var _quietSearching = false;
  var _discoveryFailures = 0;
  var _restartingDiscovery = false;
  Future<void> _mutation = Future.value();
  Future<void>? _loading;
  LinkDeviceIdentity? _device;
  var _foreground = true;
  var _android = false;
  Future<void> Function(String?)? _backgroundUpdater;
  Future<void> _backgroundUpdates = Future.value();
  String? _backgroundName;

  /// [linkKeepConnectedProvider]: the session stays connected in the
  /// background too.
  var _keepConnected = false;
  final _checkingAddresses = <LinkDiscoveredServer>{};
  var _discoveryHolds = 0;
  var _discoveryBlocked = false;

  /// True until a supported build starts the client and after disposal, so
  /// every entry point is inert on desktops.
  var _disposed = true;

  LinkClientEnvironment get _environment =>
      ref.read(linkClientEnvironmentProvider);
  LinkClientStore get _store => ref.read(linkClientStoreProvider);
  LinkLibraryBridge get _library => ref.read(linkLibraryBridgeProvider);
  bool get _showComputerSongs =>
      ref.read(linkPhoneOptionsProvider).showComputerSongs;

  /// Completes once paired desktops are loaded and the session started.
  Future<void> ensureLoaded() => _loading ?? Future.value();

  @override
  LinkClientState build() {
    if (!ref.watch(linkClientSupportedProvider)) {
      return const LinkClientState(loaded: true);
    }
    _disposed = false;
    final environment = _environment;
    _android = environment.platform == 'android';
    _backgroundUpdater = _android
        ? environment.updateBackgroundConnection
        : null;
    _lifecycle = AppLifecycleListener(onStateChange: _onLifecycle);
    _networkSubscription = _environment.networkChanges.listen(
      (_) => unawaited(_refreshNetworkConnection()),
      onError: (Object error) =>
          _log.w('Watching local network failed: $error'),
    );
    ref.listen(linkKeepConnectedProvider, (_, keep) {
      // The same transfers and playback keep the session on its route.
      for (final session in _sessions.values) {
        session.holdRoute(keep);
      }
      _updateConnected(() => _keepConnected = keep);
    }, fireImmediately: true);
    ref.listen(linkPhoneOptionsProvider, (previous, next) {
      if (!next.loaded ||
          previous?.loaded != true ||
          previous?.showComputerSongs == next.showComputerSongs) {
        return;
      }
      for (final timer in _rescans.values) {
        timer.cancel();
      }
      _rescans.clear();
      unawaited(
        _serial(_syncLibrarySources).catchError(
          (Object error) =>
              _log.w('Updating computer songs in Library failed: $error'),
        ),
      );
    });
    ref.onDispose(_dispose);
    _loading = Future<void>.microtask(
      () => _serial(_load).catchError(
        (Object error, StackTrace stack) =>
            _log.e('Loading paired computers failed', error, stack),
      ),
    );
    return const LinkClientState();
  }

  Future<T> _serial<T>(Future<T> Function() action) {
    final result = _mutation.then((_) => action());
    _mutation = result.then<void>((_) {}, onError: (Object _) {});
    return result;
  }

  Future<void> _load() async {
    await ref.read(linkPhoneOptionsProvider.notifier).ensureLoaded();
    if (_disposed) return;
    final store = _store;
    final servers = await store.servers();
    var active = await store.activeServerId();
    if (_disposed) return;
    if (!servers.any((s) => s.serverId == active)) {
      active = null;
      await store.setActiveServerId(null);
    }
    state = state.copyWith(
      loaded: true,
      servers: servers,
      activeServerId: active,
      clearActiveServer: active == null,
    );
    if (servers.isNotEmpty) await _refreshLocalNetwork();
    if (_disposed) return;
    await _pinConnections();
    if (!_showComputerSongs) {
      await _syncLibrarySources();
    } else {
      await _applySharedLibraries();
    }
    if (!_disposed) await _reconcileSessions();
  }

  /// Computers paired by earlier versions: their library connection also
  /// accepted any publicly trusted certificate.
  Future<void> _pinConnections() async {
    for (final server in state.servers) {
      if (_disposed) return;
      try {
        final connection = await _library.connection(server.connectionId);
        if (connection == null || connection.onlyTrustedCertificate) continue;
        await _library.saveConnection(
          connection.copyWith(onlyTrustedCertificate: true),
        );
      } on Object catch (error) {
        _log.w('Updating the connection of ${server.name} failed: $error');
      }
    }
  }

  Future<void> _syncLibrarySources() async {
    if (_disposed) return;
    final show = _showComputerSongs;
    final shared = show ? _currentSharedLibraries() : const <String>{};
    _sharedLibraries = shared;
    for (final server in state.servers) {
      if (_disposed) return;
      try {
        await _library.setLibrarySourceEnabled(
          server.connectionId,
          show && !shared.contains(server.connectionId),
        );
      } on Object catch (error) {
        _log.w('Updating ${server.name} songs in Library failed: $error');
      }
    }
  }

  /// The paired computers whose songs another one brings to Library. One
  /// already hidden stays hidden while it still shares, so which computer
  /// Library scans never swaps; otherwise the one paired first keeps them.
  Set<String> _currentSharedLibraries() => linkSharedLibraryConnections(
    _firstOf(state.servers, (s) => !_sharedLibraries.contains(s.connectionId)),
  );

  /// Hides the songs of a computer whose library another paired computer
  /// already shows. Runs inside [_serial].
  ///
  /// A hidden computer shows its songs again only with [removed], after the
  /// one it shared with was unpaired: two computers sharing a folder update
  /// their library ids a moment apart after a song is added, and in between
  /// a full scan of the hidden one would start for nothing. It only shows
  /// what it hid itself, so a Library source turned off in Library settings
  /// stays off.
  Future<void> _applySharedLibraries({bool removed = false}) async {
    if (_disposed || !_showComputerSongs) return;
    final previous = _sharedLibraries;
    final current = _currentSharedLibraries();
    final shared = removed ? current : {...previous, ...current};
    _sharedLibraries = shared;
    final present = {for (final server in state.servers) server.connectionId};
    for (final connectionId in shared) {
      if (_disposed) return;
      await _setLibraryShown(connectionId, false);
    }
    for (final connectionId in previous.difference(shared)) {
      if (_disposed) return;
      if (present.contains(connectionId)) {
        await _setLibraryShown(connectionId, true);
      }
    }
  }

  Future<void> _setLibraryShown(String connectionId, bool shown) async {
    try {
      await _library.setLibrarySourceEnabled(connectionId, shown);
    } on Object catch (error) {
      _log.w('Updating the computer songs in Library failed: $error');
    }
  }

  Future<LinkDeviceIdentity> _identity() async {
    final known = _device;
    if (known != null) return known;
    final environment = _environment;
    final deviceId = await _store.deviceId();
    final name = await environment.deviceName();
    return _device = LinkDeviceIdentity(
      deviceId: deviceId,
      name: name,
      platform: environment.platform,
      appVersion: environment.appVersion,
    );
  }

  Future<void> _removeSession(String serverId) async {
    final session = _sessions.remove(serverId);
    _rescans.remove(serverId)?.cancel();
    await _stateSubscriptions.remove(serverId)?.cancel();
    await _messageSubscriptions.remove(serverId)?.cancel();
    await _regrantSubscriptions.remove(serverId)?.cancel();
    await session?.dispose();
  }

  /// Keep healthy sessions when another computer pairs or replaces its key.
  /// Runs serialized with pairing, forgetting and destination changes.
  Future<void> _reconcileSessions() async {
    final wanted = state.servers.map((server) => server.serverId).toSet();
    for (final serverId in _sessions.keys.toList()) {
      if (!wanted.contains(serverId)) {
        await _removeSession(serverId);
      }
    }

    final issues = <String, LinkSessionIssue?>{};
    for (final record in state.servers) {
      if (_disposed) return;
      final session = _sessions[record.serverId];
      final NetworkConnection? connection;
      try {
        connection = await _library.connection(record.connectionId);
      } on Object {
        // A storage failure on one pairing must not stop the others.
        _log.w('Could not read a paired computer connection');
        issues[record.serverId] = LinkSessionIssue.unreachable;
        continue;
      }
      if (_disposed) return;
      if (session == null ||
          connection == null ||
          session.server.fingerprint != record.fingerprint ||
          !session.matchesApiKey(connection.apiKey)) {
        if (session != null) {
          await _removeSession(record.serverId);
          if (_disposed) return;
        }
        if (connection != null && connection.apiKey.isNotEmpty) {
          final identity = await _identity();
          if (_disposed) return;
          final next = _environment.createSession(
            record,
            connection.apiKey,
            identity,
          );
          _sessions[record.serverId] = next;
          _stateSubscriptions[record.serverId] = next.connectionStates.listen(
            (_) => _onConnection(next),
          );
          _messageSubscriptions[record.serverId] = next.messages.listen(
            (message) => _onMessage(next, message),
          );
          _regrantSubscriptions[record.serverId] = linkOnRegranted(next, const {
            LinkPermission.catalog,
          }, () => _scheduleRescan(next));
          next.networkChanged(localNetwork: state.localNetworkAvailable);
          next.holdRoute(_keepConnected);
          if (!_connected) next.pause();
          next.start();
        } else {
          issues[record.serverId] = LinkSessionIssue.unauthorized;
        }
      } else {
        session.updateServer(record);
      }
    }

    if (_disposed) return;
    // A session can change state while the next computer's key loads.
    final connections = <String, LinkConnectionState>{};
    for (final id in wanted) {
      final session = _sessions[id];
      connections[id] =
          session?.connectionState ?? LinkConnectionState.disconnected;
      if (session != null) issues[id] = session.issue;
    }
    final activeId = state.activeServerId;
    final active = activeId == null ? null : _sessions[activeId];
    ref.read(linkActiveClientProvider.notifier).set(active);
    state = state.copyWith(
      connections: Map.unmodifiable(connections),
      issues: Map.unmodifiable(issues),
      connection: active?.connectionState ?? LinkConnectionState.disconnected,
      issue: active?.issue ?? issues[activeId],
      clearIssue: active?.issue == null && issues[activeId] == null,
    );
    unawaited(_syncBackgroundConnection());
    _updateDiscovery();
  }

  void _onConnection(LinkSession session) {
    if (_disposed || !identical(session, _sessions[session.server.serverId])) {
      return;
    }
    final serverId = session.server.serverId;
    final wasConnected =
        state.connectionFor(serverId) == LinkConnectionState.connected;
    final connections = Map<String, LinkConnectionState>.of(state.connections);
    final issues = Map<String, LinkSessionIssue?>.of(state.issues);
    connections[serverId] = session.connectionState;
    issues[serverId] = session.issue;
    state = state.copyWith(
      connections: Map.unmodifiable(connections),
      issues: Map.unmodifiable(issues),
      connection: serverId == state.activeServerId
          ? session.connectionState
          : state.connection,
      issue: serverId == state.activeServerId ? session.issue : state.issue,
      clearIssue: serverId == state.activeServerId && session.issue == null,
    );
    if (session.connectionState == LinkConnectionState.connected &&
        state.activeServerId == null) {
      // Nobody picks a host by hand: the first one to connect is the one the
      // phone's Link features talk to until the music moves elsewhere.
      unawaited(
        _serial(() async {
          if (!_disposed &&
              state.activeServerId == null &&
              identical(session, _sessions[serverId]) &&
              session.connectionState == LinkConnectionState.connected) {
            await _setActive(serverId);
          }
        }),
      );
    }
    _library.setReachable(
      session.server.connectionId,
      reachable: session.issue != LinkSessionIssue.unreachable,
    );
    unawaited(_syncLibraryOrigin(session));
    if (session.server.publicAddressInvalid ||
        session.issue == LinkSessionIssue.identityMismatch) {
      unawaited(_disablePublicAddress(session));
    }
    unawaited(_syncBackgroundConnection());
    if (!_connected) session.pause();
    _updateDiscovery();
    if (session.connectionState != LinkConnectionState.connected) {
      _rescans.remove(serverId)?.cancel();
    } else if (!wasConnected) {
      // A catalog notification can be lost while the phone is offline or
      // suspended, even when the desktop believes it was delivered.
      _scheduleRescan(session);
      unawaited(_rememberAnnounced(session));
    }
  }

  Future<void> _syncLibraryOrigin(LinkSession session) async {
    final LinkPublicOriginClient? dynamicOrigin =
        session is LinkPublicOriginClient
        ? session as LinkPublicOriginClient
        : null;
    final origin =
        dynamicOrigin?.activeOrigin ?? Uri.parse(session.server.address);
    await _library.updateAddress(
      session.server.connectionId,
      origin.toString(),
      clearCertificatePin: dynamicOrigin?.activeOriginUsesSystemTrust ?? false,
      certificatePin: session.server.fingerprint,
    );
  }

  Future<void> _disablePublicAddress(LinkSession session) => _serial(() async {
    if (!identical(_sessions[session.server.serverId], session)) return;
    final record = state.servers
        .where((server) => server.serverId == session.server.serverId)
        .firstOrNull;
    if (record == null || record.publicAddressInvalid || _disposed) return;
    final updated = record.copyWith(publicAddressInvalid: true);
    final servers = await _store.upsert(updated);
    if (_disposed) return;
    state = state.copyWith(servers: servers);
    session.updateServer(updated);
  });

  /// Stores what the host announced in its welcome (its platform and
  /// abilities) for labels and for the next start.
  Future<void> _rememberAnnounced(LinkSession session) =>
      _serial(() async {
        final announced = session.server;
        if (!identical(_sessions[announced.serverId], session)) return;
        final stored = state.servers
            .where((s) => s.serverId == announced.serverId)
            .firstOrNull;
        if (_disposed || stored == null) return;
        final updated = stored.announced(
          platform: announced.platform,
          features: announced.features,
          suggestedPublicAddress: announced.suggestedPublicAddress,
          libraryId: announced.libraryId,
        );
        if (identical(updated, stored)) return;
        final servers = await _store.upsert(updated);
        if (_disposed) return;
        state = state.copyWith(servers: servers);
        if (updated.libraryId != stored.libraryId) {
          await _applySharedLibraries();
        }
      }).catchError(
        (Object error) => _log.w('Saving the host details failed: $error'),
      );

  void _onMessage(LinkSession session, Map<String, dynamic> message) {
    if (_disposed || !identical(session, _sessions[session.server.serverId])) {
      return;
    }
    if (message['type'] != LinkMessageTypes.catalogChanged) return;
    _scheduleRescan(session);
  }

  void _scheduleRescan(LinkSession session) {
    final serverId = session.server.serverId;
    final connectionId = session.server.connectionId;
    _rescans.remove(serverId)?.cancel();
    if (!_showComputerSongs) return;
    _rescans[serverId] = Timer(rescanDelay, () {
      _rescans.remove(serverId);
      if (_disposed ||
          !_showComputerSongs ||
          _sharedLibraries.contains(connectionId) ||
          !identical(session, _sessions[serverId]) ||
          session.connectionState != LinkConnectionState.connected) {
        return;
      }
      if (session is LinkHostPermissionsClient &&
          (session as LinkHostPermissionsClient).hostPermissions?.contains(
                LinkPermission.catalog,
              ) ==
              false) {
        return;
      }
      unawaited(
        _library
            .rescan(connectionId)
            .catchError(
              (Object error) =>
                  _log.w('Rescanning the computer failed: $error'),
            ),
      );
    });
  }

  void _onLifecycle(AppLifecycleState lifecycle) {
    // Inactive covers the iOS control centre and app switcher; keep going.
    if (lifecycle == AppLifecycleState.inactive || _disposed) return;
    final foreground = lifecycle == AppLifecycleState.resumed;
    if (foreground == _foreground && !foreground) return;
    _updateConnected(() => _foreground = foreground);
    if (foreground) {
      unawaited(_syncBackgroundConnection(force: true));
      // Control Centre and permission dialogs can change the network without
      // ever putting the app into the paused lifecycle state.
      unawaited(_refreshNetworkConnection(resumed: true));
    } else {
      _updateDiscovery();
    }
  }

  Iterable<LinkSession> get _backgroundSessions => _sessions.values.where(
    (session) => switch (session.issue) {
      null || LinkSessionIssue.unreachable => true,
      _ => false,
    },
  );

  bool get _backgroundConnectionWanted =>
      _android && _backgroundSessions.isNotEmpty;

  /// Android remains an available playback target even while idle. iOS keeps
  /// its existing playback/transfer lease because its OS can suspend the app.
  bool get _connected =>
      _foreground || _keepConnected || _backgroundConnectionWanted;

  Future<void> _syncBackgroundConnection({bool force = false}) {
    final update = _backgroundUpdater;
    if (update == null) return Future.value();
    final name = !_disposed && _backgroundConnectionWanted
        ? _backgroundSessions.map((session) => session.server.name).join(', ')
        : null;
    // A late start must finish before an unpair/disposal releases its service.
    return _backgroundUpdates = _backgroundUpdates
        .then((_) async {
          if (!force && name == _backgroundName) return;
          await update(name);
          _backgroundName = name;
        })
        .catchError(
          (Object error) =>
              _log.w('Updating Link background connection failed: $error'),
        );
  }

  /// Applies [change], then pauses or resumes the session when that changed
  /// [_connected].
  void _updateConnected(void Function() change) {
    final was = _connected;
    change();
    if (_disposed) return;
    if (_connected == was) {
      // Playback on the computer searches without the background pauses.
    } else if (_connected) {
      for (final session in _sessions.values) {
        session.resume();
      }
    } else {
      for (final session in _sessions.values) {
        session.pause();
      }
    }
    if (!_foreground) _updateDiscovery();
  }

  /// Keeps discovery running while the returned callback is not called, for
  /// the settings page. Discovery also runs on its own while the active
  /// desktop is unreachable, to follow it to a new address.
  ///
  /// Pages call it from `initState` and release it from `dispose`, so the
  /// state changes it causes wait for a microtask, after the frame.
  VoidCallback acquireDiscovery() {
    _discoveryHolds++;
    _discoveryBlocked = false;
    unawaited(Future<void>.microtask(refreshLocalNetwork));
    var released = false;
    return () {
      if (released) return;
      released = true;
      _discoveryHolds--;
      scheduleMicrotask(_updateDiscovery);
    };
  }

  void _updateDiscovery() {
    if (_disposed || _restartingDiscovery) return;
    _watchTethering();
    if (!_connected || !state.localNetworkAvailable || _sessions.isEmpty) {
      _networkDiscovery?.cancel();
      _networkDiscovery = null;
    }
    final reconnecting = _sessions.values.any(
      (session) =>
          session.connectionState != LinkConnectionState.connected &&
          (session.issue == null ||
              session.issue == LinkSessionIssue.unreachable),
    );
    final available =
        _connected && state.localNetworkAvailable && !_discoveryBlocked;
    final quiet = available && reconnecting && !_foreground && !_keepConnected;
    if (!quiet) {
      _quietDiscovery?.cancel();
      _quietDiscovery = null;
    } else if (_quietDiscovery == null) {
      _quietSearching = true;
      _quietDiscovery = Timer(networkDiscoveryDuration, () {
        _quietSearching = false;
        _quietDiscovery = Timer(quietDiscoveryPause, () {
          _quietDiscovery = null;
          _updateDiscovery();
        });
        _updateDiscovery();
      });
    }
    final wanted =
        available &&
        ((_foreground && _discoveryHolds > 0) ||
            (reconnecting && (!quiet || _quietSearching)) ||
            _networkDiscovery != null);
    final discovery = _discovery ??= LinkDiscovery(
      createBrowser: _environment.createBrowser,
      ensureAccess: _environment.ensureLocalNetwork,
      onChanged: _onDiscoveryChanged,
    );
    if (!wanted) {
      _discoveryRetry?.cancel();
      _discoveryRetry = null;
      _discoveryFailures = 0;
    }
    if (wanted &&
        _discoveryRetry == null &&
        discovery.status != LinkDiscoveryStatus.searching) {
      unawaited(discovery.start());
    } else if (!wanted && discovery.status == LinkDiscoveryStatus.searching) {
      unawaited(discovery.stop());
    }
    // Older NSD/Bonjour resolvers can keep the first IP indefinitely without
    // emitting an update. Recreate them only while a session needs recovery.
    if (wanted && reconnecting && discovery.running) {
      _discoveryRefresh ??= Timer(discoveryRefreshInterval, () {
        _discoveryRefresh = null;
        unawaited(_restartDiscovery());
      });
    } else {
      _discoveryRefresh?.cancel();
      _discoveryRefresh = null;
    }
  }

  void _onDiscoveryChanged() {
    final discovery = _discovery;
    if (_disposed || discovery == null) return;
    final before = {for (final s in state.discovered) s.serverId: s};
    final found = discovery.servers;
    if (!discovery.running) {
      _discoveryRefresh?.cancel();
      _discoveryRefresh = null;
    }
    if (discovery.status == LinkDiscoveryStatus.permissionDenied) {
      // Do not ask again on every reconnect; the page offers a button.
      _discoveryBlocked = true;
    }
    state = state.copyWith(discovered: found, discovery: discovery.status);
    if (discovery.status == LinkDiscoveryStatus.failed &&
        _connected &&
        state.localNetworkAvailable &&
        !_discoveryBlocked &&
        _discoveryRetry == null) {
      final delay = discoveryRetryDelay * (1 << _discoveryFailures.clamp(0, 4));
      _discoveryFailures++;
      _discoveryRetry = Timer(delay, () {
        _discoveryRetry = null;
        _updateDiscovery();
      });
    } else if (found.isNotEmpty) {
      _discoveryFailures = 0;
    }
    for (final server in found) {
      final record = state.servers
          .where((s) => s.serverId == server.serverId)
          .firstOrNull;
      // Another certificate under a known id is not followed anywhere.
      if (record == null ||
          record.fingerprint != server.fingerprint ||
          before[server.serverId] == server) {
        continue;
      }
      // A typed address stays: the one found here may not be reachable, and
      // it is gone once the phone leaves this network.
      final connected =
          state.connectionFor(record.serverId) == LinkConnectionState.connected;
      final multiple = server.alternateHosts.isNotEmpty;
      final current = connected && multiple
          ? Uri.tryParse(record.address)
          : null;
      final keepCurrent =
          current != null &&
          current.port == server.port &&
          server.hosts.contains(current.host);
      if (!record.typedAddress &&
          !keepCurrent &&
          (record.address != server.address || multiple)) {
        unawaited(
          _follow(record.serverId, server).catchError(
            (Object error) =>
                _log.w('Updating the computer address failed: $error'),
          ),
        );
      } else if (!before.containsKey(server.serverId)) {
        _sessions[server.serverId]?.reconnectNow();
      }
    }
  }

  /// Moves to the address found for a paired computer once the server there
  /// proves it is that computer: anyone on the network can announce its id.
  Future<void> _follow(String serverId, LinkDiscoveredServer found) async {
    if (!_checkingAddresses.add(found)) return;
    try {
      final check = _environment.holdsCertificate;
      final proven = await Stream.fromFutures(
        found.hosts.map((host) async {
          final address = linkServerAddress(host, found.port)?.toString();
          if (address == null || !await check(address, found.fingerprint)) {
            return null;
          }
          return address;
        }),
      ).firstWhere((address) => address != null, orElse: () => null);
      if (_disposed || state.discoveredServer(serverId) != found) return;
      if (proven == null) {
        _log.w('The address found for a paired computer was not confirmed');
        return;
      }
      await _serial(() async {
        if (_disposed || state.discoveredServer(serverId) != found) return;
        final record = state.servers
            .where((s) => s.serverId == serverId)
            .firstOrNull;
        // An address typed during the check wins.
        if (record == null ||
            record.typedAddress ||
            record.fingerprint != found.fingerprint) {
          return;
        }
        if (record.address == proven) {
          _sessions[serverId]?.reconnectNow();
        } else {
          await _move(serverId, proven, fingerprint: found.fingerprint);
        }
      });
    } finally {
      _checkingAddresses.remove(found);
    }
  }

  Future<void> _move(
    String serverId,
    String address, {
    required String fingerprint,
    bool typed = false,
  }) async {
    final record = state.servers
        .where((s) => s.serverId == serverId)
        .firstOrNull;
    if (record == null ||
        record.fingerprint != fingerprint ||
        (record.address == address && record.typedAddress == typed) ||
        _disposed) {
      return;
    }
    _log.i(
      'Computer ${record.name} moved to a ${typed ? 'typed' : 'found'} address',
    );
    final servers = await _store.updateAddress(serverId, address, typed: typed);
    await _library.updateAddress(record.connectionId, address);
    if (_disposed) return;
    state = state.copyWith(servers: servers);
    final updated = servers.where((s) => s.serverId == serverId).firstOrNull;
    final session = _sessions[serverId];
    if (updated != null && session != null) {
      session.updateServer(updated);
    }
  }

  /// Watch sharing only for a Link page or paired device. On platforms
  /// without callbacks, recheck while the user is looking for a device.
  void _watchTethering() {
    final looking = _foreground && _discoveryHolds > 0;
    if (looking || _sessions.isNotEmpty) {
      if (!_pollInterfaces && _tetheringSubscription == null) {
        _tetheringSubscription = _environment.tetheringChanges.listen(
          (active) {
            if (_disposed || (!active && !_tethered)) return;
            _tethered = active;
            unawaited(_refreshNetworkConnection());
          },
          onError: (Object _) => _useInterfaceRefresh(),
          onDone: _useInterfaceRefresh,
          cancelOnError: true,
        );
      }
    } else {
      unawaited(_tetheringSubscription?.cancel());
      _tetheringSubscription = null;
      _tethered = false;
    }
    if (looking && _pollInterfaces) {
      _interfaceRefresh ??= Timer.periodic(
        const Duration(seconds: 5),
        (_) => unawaited(refreshLocalNetwork()),
      );
    } else {
      _interfaceRefresh?.cancel();
      _interfaceRefresh = null;
    }
  }

  void _useInterfaceRefresh() {
    if (_disposed) return;
    _tetheringSubscription = null;
    _tethered = false;
    _pollInterfaces = true;
    _watchTethering();
  }

  /// Subscribe before checking so a newly shared connection can supersede
  /// a slow lookup. Do not start a browser before we know there is a LAN.
  Future<void> refreshLocalNetwork() async {
    if (_disposed) return;
    _watchTethering();
    if (await _refreshLocalNetwork() != null) _updateDiscovery();
  }

  /// A slow adapter lookup must not undo a newer tethering event.
  Future<bool?> _refreshLocalNetwork() async {
    if (_disposed) return null;
    final check = ++_networkCheck;
    final available = _tethered || await _environment.onLocalNetwork();
    if (_disposed || check != _networkCheck) return null;
    if (available == state.localNetworkAvailable) return false;
    state = state.copyWith(localNetworkAvailable: available);
    for (final session in _sessions.values) {
      session.networkChanged(localNetwork: available);
    }
    return true;
  }

  /// [resumed]: the app came back to the foreground, which by itself is no
  /// network change; the session's own resume already started a connect.
  Future<void> _refreshNetworkConnection({bool resumed = false}) async {
    final told = await _refreshLocalNetwork();
    if (_disposed || told == null) return;
    // Before discovery: the session reconnects at once, over the public
    // origin when the LAN cannot answer, and back to the LAN at home. A
    // move between two Wi-Fi networks changes no availability, so it is
    // told here.
    if (!told) {
      for (final session in _sessions.values) {
        if (!resumed) {
          session.networkChanged(localNetwork: state.localNetworkAvailable);
        } else if (_connected &&
            session.connectionState != LinkConnectionState.connected) {
          // Skip backoff without interrupting an in-progress connect.
          session.reconnectNow();
        }
      }
    }
    _networkDiscovery?.cancel();
    _networkDiscovery = null;
    if (_connected && state.localNetworkAvailable && _sessions.isNotEmpty) {
      // TCP may still look connected after changing Wi-Fi or waking the app.
      // Resolve the desktop again without interrupting a healthy socket.
      _networkDiscovery = Timer(networkDiscoveryDuration, () {
        _networkDiscovery = null;
        _updateDiscovery();
      });
    }
    await _restartDiscovery();
  }

  Future<void> _restartDiscovery() async {
    if (_disposed || _restartingDiscovery) return;
    _restartingDiscovery = true;
    _discoveryRetry?.cancel();
    _discoveryRetry = null;
    _discoveryRefresh?.cancel();
    _discoveryRefresh = null;
    _discoveryFailures = 0;
    try {
      await _discovery?.stop();
    } finally {
      _restartingDiscovery = false;
      _updateDiscovery();
    }
  }

  /// Asks for local network access again, then retries discovery and the
  /// session. Throws [LocalNetworkPermissionException] when refused.
  Future<void> requestLocalNetworkAccess() async {
    if (_disposed) return;
    await _environment.ensureLocalNetwork();
    if (_disposed) return;
    _discoveryBlocked = false;
    await _restartDiscovery();
    for (final session in _sessions.values) {
      session.reconnectNow();
    }
  }

  /// Retries every paired desktop now.
  void retry() {
    unawaited(_restartDiscovery());
    for (final session in _sessions.values) {
      session.reconnectNow();
    }
  }

  /// Retries one paired desktop without changing the player destination.
  void retryServer(String serverId) {
    unawaited(_restartDiscovery());
    _sessions[serverId]?.reconnectNow();
  }

  /// Reads a desktop's `info` before asking for its PIN.
  Future<LinkPairingTarget> probe(
    String host,
    int port, {
    String? expectedFingerprint,
  }) {
    final address = linkServerAddress(host, port);
    if (address == null) {
      return Future.error(
        const LinkPairingException(LinkPairingError.invalidAddress),
      );
    }
    return ref
        .read(linkPairingApiProvider)
        .probe(address, expectedFingerprint: expectedFingerprint);
  }

  /// Reuses a paired computer after a certificate-checked [probe], including
  /// a manually entered new IP ([typed]). A missing or refused key still
  /// needs a PIN.
  Future<bool> reconnectPaired(
    LinkPairingTarget target, {
    bool typed = false,
  }) => _serial(() async {
    if (_disposed) return false;
    final record = state.servers
        .where((server) => server.serverId == target.info.serverId)
        .firstOrNull;
    if (record == null) return false;
    if (record.fingerprint != target.fingerprint) {
      throw const LinkPairingException(LinkPairingError.certificateMismatch);
    }
    final connection = await _library.connection(record.connectionId);
    if (_disposed || connection == null || connection.apiKey.isEmpty) {
      return false;
    }
    if (state.issueFor(record.serverId) == LinkSessionIssue.unauthorized) {
      return false;
    }
    await _move(
      record.serverId,
      target.address,
      fingerprint: target.fingerprint,
      typed: typed,
    );
    if (_disposed) return false;
    _sessions[record.serverId]?.reconnectNow();
    return true;
  });

  /// Pairs with [target] using [pin]. On success the desktop is saved as a
  /// Subsonic network connection and, when enabled, added to Library and
  /// scanned. Re-pairing replaces the stored key. [typed] says whether the
  /// person typed the address; null keeps what a known computer had. Throws
  /// [LinkPairingException].
  Future<LinkServerRecord> pair(
    LinkPairingTarget target,
    String pin, {
    bool? typed,
  }) async {
    final result = await ref
        .read(linkPairingApiProvider)
        .pair(target, secret: pin, device: await _identity());
    return _savePairingResult(target, result, typed: typed);
  }

  /// Pairs with the device whose [code] was scanned, as PIN pairing does.
  /// Only the certificate and the device that the code names are accepted.
  Future<LinkServerRecord> pairWithCode(LinkPairingCode code) async {
    final target = await _probeHosts(
      code.hosts,
      code.port,
      code.fingerprint,
      code.serverId,
    );
    final result = await ref
        .read(linkPairingApiProvider)
        .pair(
          target,
          secret: code.secret,
          method: LinkPairingMethod.qr,
          device: await _identity(),
        );
    return _savePairingResult(target, result, typed: false);
  }

  Future<LinkPairingTarget> probeDiscovered(LinkDiscoveredServer server) =>
      _probeHosts(
        server.hosts,
        server.port,
        server.fingerprint,
        server.serverId,
      );

  /// Only the first address answering as the named device can go on to
  /// pairing. No PIN, QR secret or API key is sent during these checks.
  Future<LinkPairingTarget> _probeHosts(
    List<String> hosts,
    int port,
    String fingerprint,
    String serverId,
  ) {
    if (hosts.isEmpty || hosts.length > LinkPairingCode.maxHosts) {
      throw const LinkPairingException(LinkPairingError.invalidAddress);
    }
    final found = Completer<LinkPairingTarget>();
    final errors = <LinkPairingError>{};
    var left = hosts.length;
    Future<void> attempt(String host) async {
      try {
        final target = await probe(
          host,
          port,
          expectedFingerprint: fingerprint,
        );
        if (target.info.serverId != serverId ||
            target.fingerprint != fingerprint) {
          errors.add(LinkPairingError.certificateMismatch);
        } else if (!found.isCompleted) {
          found.complete(target);
        }
      } on LinkPairingException catch (error) {
        errors.add(error.error);
      } on Object {
        errors.add(LinkPairingError.failed);
      }
      if (--left > 0 || found.isCompleted) return;
      // What the person can act on goes first.
      const order = [
        LinkPairingError.localNetworkPermission,
        LinkPairingError.certificateMismatch,
        LinkPairingError.incompatible,
        LinkPairingError.timeout,
        LinkPairingError.unreachable,
      ];
      found.completeError(
        LinkPairingException(
          order.where(errors.contains).firstOrNull ?? LinkPairingError.failed,
        ),
      );
    }

    hosts.forEach(attempt);
    return found.future;
  }

  /// Asks an opted-in host's owner to pair this phone, then stores the same
  /// pinned connection as PIN pairing. [onCode] shows the code to compare.
  /// Nothing is saved before [confirm] answers true: any device can say that
  /// it approved, so the person here decides too. `compared` is false when
  /// the host let this phone in without showing a code.
  Future<LinkServerRecord> pairWithoutPin(
    LinkPairingTarget target, {
    required LinkPairingCancellation cancellation,
    required Future<bool> Function({required bool compared}) confirm,
    void Function(String code)? onCode,
    bool? typed,
  }) async {
    if (!target.canCompare) {
      throw const LinkPairingException(LinkPairingError.incompatible);
    }
    final result = await ref
        .read(linkPairingApiProvider)
        .pairWithoutPin(
          target,
          device: await _identity(),
          cancellation: cancellation,
          onCode: onCode,
        );
    // An approval that arrives as the person cancels is not kept.
    if (cancellation.isCancelled ||
        !await confirm(compared: result.compared) ||
        cancellation.isCancelled) {
      throw const LinkPairingException(LinkPairingError.cancelled);
    }
    return _savePairingResult(target, result, typed: typed);
  }

  Future<LinkServerRecord> _savePairingResult(
    LinkPairingTarget target,
    LinkPairingResult result, {
    required bool? typed,
  }) async {
    final (record, connection) = await _serial(() async {
      final existing = state.servers
          .where((s) => s.serverId == result.serverId)
          .firstOrNull;
      final name = result.name.isNotEmpty
          ? result.name
          : Uri.parse(target.address).host;
      final id = existing?.connectionId ?? NetworkStorageService.newId();
      // Pairing again keeps the streaming quality chosen for this computer.
      final saved = existing == null ? null : await _library.connection(id);
      final connection = NetworkConnection(
        id: id,
        name: name,
        protocol: NetworkProtocol.subsonic,
        address: target.address,
        subsonicAuth: SubsonicAuth.apiKey,
        apiKey: result.apiKey,
        trustedCertificateSha256: result.fingerprint,
        onlyTrustedCertificate: true,
        streamWifiKbps: saved?.streamWifiKbps ?? 0,
        streamMobileKbps: saved?.streamMobileKbps ?? 0,
      );
      await _library.saveConnection(connection);
      final record = LinkServerRecord(
        serverId: result.serverId,
        name: name,
        connectionId: connection.id,
        address: target.address,
        fingerprint: result.fingerprint,
        typedAddress: typed ?? existing?.typedAddress ?? false,
        platform: target.info.platform,
        features: target.info.features,
        suggestedPublicAddress: target.info.publicEndpoint?.url,
        libraryId: target.info.libraryId,
      );
      final servers = await _store.upsert(record);
      var active = state.activeServerId;
      if (active == null || !servers.any((s) => s.serverId == active)) {
        active = null;
        await _store.setActiveServerId(null);
      }
      if (!_disposed) {
        state = state.copyWith(
          servers: servers,
          activeServerId: active,
          clearActiveServer: active == null,
        );
        await _reconcileSessions();
      }
      return (record, connection);
    });
    unawaited(
      _serial(() async {
        if (_disposed) return;
        if (_showComputerSongs &&
            !_currentSharedLibraries().contains(connection.id)) {
          // A computer serving the library another one already shows is
          // never scanned: it stays a device, and its songs come from there.
          await _library.addLibrarySource(connection);
        } else {
          await _library.setLibrarySourceEnabled(connection.id, false);
        }
        await _applySharedLibraries();
      }).catchError(
        (Object error) =>
            _log.w('Adding the computer to Library failed: $error'),
      ),
    );
    return record;
  }

  /// Makes [serverId] the desktop features talk to.
  Future<void> setActive(String serverId) =>
      _serial(() => _setActive(serverId));

  Future<void> _setActive(String serverId) async {
    if (_disposed ||
        state.activeServerId == serverId ||
        !state.servers.any((s) => s.serverId == serverId)) {
      return;
    }
    await _store.setActiveServerId(serverId);
    if (_disposed) return;
    final session = _sessions[serverId];
    state = state.copyWith(
      activeServerId: serverId,
      connection: session?.connectionState ?? state.connectionFor(serverId),
      issue: session?.issue ?? state.issueFor(serverId),
      clearIssue: session?.issue == null && state.issueFor(serverId) == null,
    );
    ref.read(linkActiveClientProvider.notifier).set(session);
    unawaited(_syncBackgroundConnection());
  }

  /// Saves or clears the public HTTPS origin explicitly configured for a
  /// paired host. Its advertisement is only a suggested initial value.
  Future<void> setPublicAddress(
    String serverId,
    String? address,
  ) => _serial(() async {
    final value = address?.trim();
    final normalized = value == null || value.isEmpty
        ? null
        : linkPublicUrl(value);
    if (value != null && value.isNotEmpty && normalized == null) {
      throw const LinkException('invalid', 'Invalid public HTTPS origin');
    }
    final record = state.servers
        .where((server) => server.serverId == serverId)
        .firstOrNull;
    if (record == null ||
        (record.publicAddress == normalized && !record.publicAddressInvalid) ||
        _disposed) {
      return;
    }
    final servers = await _store.upsert(
      record.copyWith(publicAddress: normalized, publicAddressInvalid: false),
    );
    if (_disposed) return;
    state = state.copyWith(servers: servers);
    final updated = servers
        .where((server) => server.serverId == serverId)
        .firstOrNull;
    // Every paired host keeps its own session, not only the destination.
    if (updated != null) _sessions[serverId]?.updateServer(updated);
  });

  /// Forgets a paired desktop. With [removeLibrary] its network connection
  /// and Library source go too; otherwise its music stays browsable.
  Future<void> forget(
    String serverId, {
    required bool removeLibrary,
  }) => _serial(() async {
    final record = state.servers
        .where((s) => s.serverId == serverId)
        .firstOrNull;
    if (record == null) return;
    final servers = await _store.remove(serverId);
    final wasActive = state.activeServerId == serverId;
    // Another paired host takes over, a connected one first.
    final fallback =
        servers
            .where(
              (s) =>
                  state.connectionFor(s.serverId) ==
                  LinkConnectionState.connected,
            )
            .firstOrNull ??
        servers.firstOrNull;
    final active = wasActive ? fallback?.serverId : state.activeServerId;
    if (wasActive) await _store.setActiveServerId(active);
    if (!_disposed) {
      await _removeSession(serverId);
      if (_disposed) return;
      final connections = Map<String, LinkConnectionState>.of(state.connections)
        ..remove(serverId);
      final issues = Map<String, LinkSessionIssue?>.of(state.issues)
        ..remove(serverId);
      final activeSession = active == null ? null : _sessions[active];
      state = state.copyWith(
        servers: servers,
        activeServerId: active,
        clearActiveServer: active == null,
        connections: Map.unmodifiable(connections),
        issues: Map.unmodifiable(issues),
        connection:
            activeSession?.connectionState ?? LinkConnectionState.disconnected,
        issue: activeSession?.issue,
        clearIssue: activeSession?.issue == null,
      );
      ref.read(linkActiveClientProvider.notifier).set(activeSession);
      unawaited(_syncBackgroundConnection());
    }
    if (removeLibrary) await _library.removeConnection(record.connectionId);
    // A computer sharing the removed one's library shows its songs again.
    await _applySharedLibraries(removed: true);
  });

  void _dispose() {
    _disposed = true;
    unawaited(_syncBackgroundConnection());
    _lifecycle?.dispose();
    _lifecycle = null;
    unawaited(_networkSubscription?.cancel());
    _networkSubscription = null;
    unawaited(_tetheringSubscription?.cancel());
    _tetheringSubscription = null;
    _interfaceRefresh?.cancel();
    _interfaceRefresh = null;
    _discoveryRetry?.cancel();
    _discoveryRefresh?.cancel();
    _networkDiscovery?.cancel();
    _quietDiscovery?.cancel();
    for (final timer in _rescans.values) {
      timer.cancel();
    }
    _rescans.clear();
    for (final subscription in _stateSubscriptions.values) {
      unawaited(subscription.cancel());
    }
    for (final subscription in _messageSubscriptions.values) {
      unawaited(subscription.cancel());
    }
    _stateSubscriptions.clear();
    _messageSubscriptions.clear();
    for (final subscription in _regrantSubscriptions.values) {
      unawaited(subscription?.cancel());
    }
    _regrantSubscriptions.clear();
    final discovery = _discovery;
    _discovery = null;
    unawaited(discovery?.stop());
    for (final session in _sessions.values) {
      unawaited(session.dispose());
    }
    _sessions.clear();
  }
}

final linkClientControllerProvider =
    NotifierProvider<LinkClientController, LinkClientState>(
      LinkClientController.new,
    );

/// Resolves the live Link session belonging to [serverId]. It does not return
/// the playback destination, so a song owned by another computer stays routed
/// to that computer.
final linkClientForServerProvider = Provider.autoDispose
    .family<LinkClientApi?, String>((ref, serverId) {
      ref.watch(linkClientControllerProvider);
      return ref
          .read(linkClientControllerProvider.notifier)
          .clientFor(serverId);
    });
