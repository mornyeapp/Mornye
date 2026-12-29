import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:mornye/services/link/link_pairing_code.dart';
import 'package:mornye/services/link/link_protocol.dart';
import 'package:mornye/services/local_network_access.dart';
import 'package:mornye/utils/logger.dart';

final _log = AppLogger('LinkDiscovery');

/// One mDNS event for [linkServiceType], independent of the plugin.
sealed class LinkServiceEvent {
  const LinkServiceEvent(this.name);

  /// The mDNS instance name, which the desktop sets to its server name.
  final String name;
}

/// A service was resolved, or its record changed.
class LinkServiceResolved extends LinkServiceEvent {
  const LinkServiceResolved({
    required String name,
    required this.port,
    this.addresses = const [],
    this.hostname,
    this.attributes = const {},
  }) : super(name);

  final int port;

  /// Addresses as the platform reports them, IPv4 or IPv6.
  final List<String> addresses;

  /// The SRV target, usually `<name>.local`, when the platform reports it.
  final String? hostname;

  /// TXT record: `v`, `id` and `fp`.
  final Map<String, String> attributes;
}

/// A service left the network.
class LinkServiceLost extends LinkServiceEvent {
  const LinkServiceLost(super.name);
}

/// Browses the local network for desktops. The app uses Bonsoir; tests feed
/// events by hand.
abstract interface class LinkServiceBrowser {
  /// Starts browsing; resolved and lost services arrive until [stop].
  Future<Stream<LinkServiceEvent>> start();

  Future<void> stop();
}

/// A Link host, a computer or a shared phone, found on the local network.
@immutable
class LinkDiscoveredServer {
  const LinkDiscoveredServer({
    required this.serviceName,
    required this.serverId,
    required this.name,
    required this.host,
    required this.port,
    required this.fingerprint,
    this.alternateHosts = const [],
    this.platform = '',
  });

  /// The mDNS instance name, which identifies the service in lost events.
  final String serviceName;
  final String serverId;
  final String name;
  final String host;
  final int port;

  /// Other addresses in this service record, e.g. the USB adapter of a
  /// computer also connected by Wi-Fi.
  final List<String> alternateHosts;
  List<String> get hosts => [host, ...alternateHosts];

  /// The certificate fingerprint the desktop advertises (TXT `fp`). Pairing
  /// still checks it against the certificate it actually sees.
  final String fingerprint;

  /// The host's operating system (TXT `pf`), empty from older hosts.
  final String platform;

  /// Whether the host is a phone shared with other phones.
  bool get isPhone => platform == 'android' || platform == 'ios';

  /// `https://host:port`, the form of [LinkServerRecord.address].
  String get address => Uri(scheme: 'https', host: host, port: port).toString();

  @override
  bool operator ==(Object other) =>
      other is LinkDiscoveredServer &&
      other.serviceName == serviceName &&
      other.serverId == serverId &&
      other.name == name &&
      other.host == host &&
      listEquals(other.alternateHosts, alternateHosts) &&
      other.port == port &&
      other.fingerprint == fingerprint &&
      other.platform == platform;

  @override
  int get hashCode => Object.hash(
    serviceName,
    serverId,
    name,
    host,
    Object.hashAll(alternateHosts),
    port,
    fingerprint,
    platform,
  );

  @override
  String toString() => 'LinkDiscoveredServer($name, $serverId, $address)';
}

final _fingerprintPattern = RegExp(r'^[0-9a-f]{64}$');

/// The desktop behind a resolved service, or null when it is not a Mornye
/// Link server of this protocol or has no usable address.
LinkDiscoveredServer? linkDiscoveredServerFrom(LinkServiceResolved service) {
  final attributes = service.attributes;
  if (attributes['v']?.trim() != '$linkProtocolVersion') return null;
  final serverId = attributes['id']?.trim() ?? '';
  final fingerprint = attributes['fp']?.trim().toLowerCase() ?? '';
  if (serverId.isEmpty || !_fingerprintPattern.hasMatch(fingerprint)) {
    return null;
  }
  if (service.port < 1 || service.port > 65535) return null;
  final hosts = _serviceHosts(service.addresses, service.hostname);
  if (hosts.isEmpty) return null;
  final host = hosts.first;
  final name = service.name.trim();
  return LinkDiscoveredServer(
    serviceName: service.name,
    serverId: serverId,
    name: name.isEmpty ? host : name,
    host: host,
    alternateHosts: List.unmodifiable(hosts.skip(1)),
    port: service.port,
    fingerprint: fingerprint,
    platform: attributes['pf']?.trim().toLowerCase() ?? '',
  );
}

/// The address to reach a desktop at: IPv4 first, since it needs no zone,
/// then a routable IPv6 address, then the mDNS host name. Link-local IPv6
/// is skipped because a URL cannot carry its interface reliably.
@visibleForTesting
String? linkPreferredHost(List<String> addresses, String? hostname) =>
    _serviceHosts(addresses, hostname).firstOrNull;

List<String> _serviceHosts(List<String> addresses, String? hostname) {
  final v4 = <String>{};
  final v6 = <String>{};
  for (final value in addresses) {
    final ip = InternetAddress.tryParse(value.split('%').first.trim());
    if (ip == null ||
        ip.isLoopback ||
        ip.isMulticast ||
        ip == InternetAddress.anyIPv4 ||
        ip == InternetAddress.anyIPv6 ||
        ip.address == '255.255.255.255') {
      continue;
    }
    if (ip.type == InternetAddressType.IPv4) {
      v4.add(ip.address);
    } else if (!ip.isLinkLocal) {
      v6.add(ip.address);
    }
  }
  final name = hostname?.trim().replaceFirst(RegExp(r'\.$'), '') ?? '';
  if (v4.isEmpty && v6.isEmpty) return [if (name.isNotEmpty) name];
  return v4.followedBy(v6).take(LinkPairingCode.maxHosts).toList();
}

enum LinkDiscoveryStatus { idle, searching, permissionDenied, failed }

/// Keeps the list of desktops on the network while browsing runs.
class LinkDiscovery {
  LinkDiscovery({
    required LinkServiceBrowser Function() createBrowser,
    required void Function() onChanged,
    Future<void> Function()? ensureAccess,
  }) : _createBrowser = createBrowser,
       _onChanged = onChanged,
       _ensureAccess =
           ensureAccess ?? LocalNetworkAccess.instance.ensureGranted;

  final LinkServiceBrowser Function() _createBrowser;
  final void Function() _onChanged;
  final Future<void> Function() _ensureAccess;
  final _byService = <String, LinkDiscoveredServer>{};
  LinkServiceBrowser? _browser;
  StreamSubscription<LinkServiceEvent>? _subscription;
  var _generation = 0;
  var _status = LinkDiscoveryStatus.idle;

  LinkDiscoveryStatus get status => _status;

  /// Whether browsing was asked for and has not stopped or failed.
  bool get running => _status == LinkDiscoveryStatus.searching;

  /// Desktops on the network, one per server id, sorted by name.
  List<LinkDiscoveredServer> get servers {
    final byServer = <String, LinkDiscoveredServer>{};
    for (final server in _byService.values) {
      byServer[server.serverId] = server;
    }
    return byServer.values.toList()
      ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
  }

  Future<void> start() async {
    if (running) return;
    final generation = ++_generation;
    _status = LinkDiscoveryStatus.searching;
    _onChanged();
    try {
      await _ensureAccess();
      if (generation != _generation) return;
      final browser = _browser = _createBrowser();
      final events = await browser.start();
      if (generation != _generation) {
        await browser.stop();
        return;
      }
      _subscription = events.listen(
        (event) => _handle(generation, event),
        onError: (Object error) => _fail(generation, error),
        onDone: () => _fail(generation, StateError('Discovery stream ended')),
      );
    } catch (error) {
      _fail(generation, error);
    }
  }

  Future<void> stop() async {
    _generation++;
    final subscription = _subscription;
    final browser = _browser;
    _subscription = null;
    _browser = null;
    final changed =
        _byService.isNotEmpty || _status == LinkDiscoveryStatus.searching;
    _byService.clear();
    if (_status == LinkDiscoveryStatus.searching) {
      _status = LinkDiscoveryStatus.idle;
    }
    if (changed) _onChanged();
    await subscription?.cancel();
    try {
      await browser?.stop();
    } catch (error) {
      _log.w('Stopping discovery failed: $error');
    }
  }

  void _handle(int generation, LinkServiceEvent event) {
    if (generation != _generation) return;
    switch (event) {
      case LinkServiceResolved():
        final server = linkDiscoveredServerFrom(event);
        // An update without addresses keeps the last resolved entry.
        if (server == null || _byService[event.name] == server) return;
        _byService[event.name] = server;
      case LinkServiceLost():
        if (_byService.remove(event.name) == null) return;
    }
    _onChanged();
  }

  void _fail(int generation, Object error) {
    if (generation != _generation) return;
    _generation++;
    final browser = _browser;
    _browser = null;
    unawaited(_subscription?.cancel());
    _subscription = null;
    unawaited(browser?.stop().catchError((Object _) {}));
    _byService.clear();
    _status = error is LocalNetworkPermissionException
        ? LinkDiscoveryStatus.permissionDenied
        : LinkDiscoveryStatus.failed;
    if (_status == LinkDiscoveryStatus.failed) {
      _log.w('Discovery failed: $error');
    }
    _onChanged();
  }
}
