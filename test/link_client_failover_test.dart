import 'dart:async';
import 'dart:convert';
import 'dart:io';

// ignore: depend_on_referenced_packages
import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/services/link/client/link_client_pairing.dart';
import 'package:mornye/services/link/client/link_client_session.dart';
import 'package:mornye/services/link/link_client_api.dart';
import 'package:mornye/services/link/link_protocol.dart';
import 'package:mornye/services/local_network_access.dart';

const _lan = 'https://192.168.1.3:47710';
const _public = 'https://nas.example.ts.net:8443';
const _lanHost = '192.168.1.3';
const _publicHost = 'nas.example.ts.net';
const _fingerprint =
    'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa';

const _device = LinkDeviceIdentity(
  deviceId: 'phone-1',
  name: 'Test phone',
  platform: 'ios',
  appVersion: '5.5.1',
);

LinkServerRecord _record({
  String address = _lan,
  String? publicAddress,
  String? suggested,
}) => LinkServerRecord(
  serverId: 'server-1',
  name: 'NAS',
  connectionId: 'connection-1',
  address: address,
  fingerprint: _fingerprint,
  publicAddress: publicAddress,
  suggestedPublicAddress: suggested,
);

const _info = LinkServerInfo(
  serverId: 'server-1',
  name: 'NAS',
  protocol: linkProtocolVersion,
  appVersion: '5.5.1',
  fingerprint: _fingerprint,
  pairing: false,
);

class _Socket implements LinkSocket {
  final incoming = StreamController<dynamic>();
  bool closed = false;
  int? _closeCode;

  @override
  Stream<dynamic> get stream => incoming.stream;

  @override
  int? get closeCode => _closeCode;

  @override
  void add(String data) {
    final message = jsonDecode(data) as Map<String, dynamic>;
    if (message['type'] != 'hello') return;
    scheduleMicrotask(
      () => incoming.add(
        jsonEncode({
          'type': 'welcome',
          'serverId': 'server-1',
          'name': 'NAS',
          'protocol': linkProtocolVersion,
        }),
      ),
    );
  }

  /// The host or the network went away under the socket.
  void drop() {
    _closeCode = 1006;
    unawaited(incoming.close());
  }

  @override
  Future<void> close([int? code, String? reason]) async {
    closed = true;
    _closeCode ??= code;
    if (!incoming.isClosed) unawaited(incoming.close());
  }
}

/// The network the phone is on: which hosts answer, and how.
class _Network {
  /// Hosts whose socket opens and welcomes, and whose `info` answers.
  final answering = <String>{};

  /// Hosts that refuse at once (no route); the rest hang until timed out.
  final refusing = <String>{};

  /// Hosts that answer `info` with a page that is not a Link host's, and
  /// would accept any socket.
  final strangers = <String>{};

  /// Answering hosts whose `info` is too slow for a probe.
  final slowInfo = <String>{};

  /// Answering hosts that take this long to open the socket.
  final delays = <String, Duration>{};

  final connects = <String>[];
  final probes = <String>[];
  final sockets = <_Socket>[];

  /// Hosts that were sent the Link key.
  final keyed = <String>[];

  /// Whether local network access is allowed, and the hosts it was asked
  /// for.
  bool lanAllowed = true;
  final accessRequests = <String>[];

  Future<LinkSocket> connect(
    Uri uri,
    Map<String, dynamic> headers,
    HttpClient client,
  ) {
    connects.add(uri.host);
    if (headers.containsKey(HttpHeaders.authorizationHeader)) {
      keyed.add(uri.host);
    }
    if (answering.contains(uri.host) || strangers.contains(uri.host)) {
      final socket = _Socket();
      sockets.add(socket);
      final delay = delays[uri.host];
      return delay == null
          ? Future.value(socket)
          : Future.delayed(delay, () => socket);
    }
    if (refusing.contains(uri.host)) {
      return Future.error(const SocketException('No route to host'));
    }
    return Completer<LinkSocket>().future;
  }

  Future<LinkProbedInfo> probe(
    Uri origin,
    HttpClient client,
    Duration timeout,
  ) {
    probes.add(origin.host);
    if (answering.contains(origin.host) && !slowInfo.contains(origin.host)) {
      return Future.value(const LinkProbedInfo(_info));
    }
    if (strangers.contains(origin.host)) {
      return Future.value(const LinkProbedInfo(null));
    }
    if (refusing.contains(origin.host)) {
      return Future.error(const SocketException('No route to host'));
    }
    return Completer<LinkProbedInfo>().future.timeout(timeout);
  }
}

LinkClientSession _session(_Network network, LinkServerRecord record) =>
    LinkClientSession(
      server: record,
      apiKey: 'key-1',
      device: _device,
      httpClient: (_) => HttpClient(),
      publicHttpClient: (_) => HttpClient(),
      ensureAccess: (uri) async {
        network.accessRequests.add(uri.host);
        if (!network.lanAllowed) throw const LocalNetworkPermissionException();
      },
      checkAccess: (_) async => network.lanAllowed,
      connectSocket: network.connect,
      probeInfo: network.probe,
    );

/// Runs [body] on a fake clock and disposes the session it returns.
void _fake(LinkClientSession Function(FakeAsync async) body) {
  fakeAsync((async) {
    final session = body(async);
    unawaited(session.dispose());
    async.flushMicrotasks();
  });
}

void main() {
  group('LAN and public address selection', () {
    test('an unanswering LAN falls back to the public origin in seconds', () {
      _fake((async) {
        final network = _Network()..answering.add(_publicHost);
        final session = _session(network, _record(publicAddress: _public))
          ..start();
        async.flushMicrotasks();
        expect(session.connectionState, LinkConnectionState.connecting);

        async.elapse(LinkClientSession.defaultLanTimeout);
        expect(session.connectionState, LinkConnectionState.connected);
        expect(session.activeOrigin, Uri.parse(_public));
        expect(session.activeOriginUsesSystemTrust, isTrue);
        expect(network.connects, [_lanHost, _publicHost]);
        return session;
      });
    });

    test('a refused LAN goes public without waiting', () {
      _fake((async) {
        final network = _Network()
          ..answering.add(_publicHost)
          ..refusing.add(_lanHost);
        final session = _session(network, _record(publicAddress: _public))
          ..start();
        async.flushMicrotasks();
        expect(session.connectionState, LinkConnectionState.connected);
        expect(session.activeOrigin, Uri.parse(_public));
        return session;
      });
    });

    test('the origin the host announced stays a suggestion', () {
      _fake((async) {
        final network = _Network()
          ..answering.add(_publicHost)
          ..refusing.add(_lanHost);
        final session = _session(network, _record(suggested: _public))..start();
        async.flushMicrotasks();
        async.elapse(const Duration(seconds: 30));
        expect(session.connectionState, isNot(LinkConnectionState.connected));
        expect(network.probes, isNot(contains(_publicHost)));
        expect(network.connects, isNot(contains(_publicHost)));
        expect(session.server.publicAddressInvalid, isFalse);
        return session;
      });
    });

    test('a public origin that answers as something else gets no key', () {
      _fake((async) {
        final network = _Network()
          ..strangers.add(_publicHost)
          ..refusing.add(_lanHost);
        final session = _session(network, _record(publicAddress: _public))
          ..start();
        async.flushMicrotasks();
        async.elapse(const Duration(seconds: 30));
        expect(network.probes, contains(_publicHost));
        expect(network.keyed, isNot(contains(_publicHost)));
        expect(session.connectionState, isNot(LinkConnectionState.connected));
        return session;
      });
    });

    test('a public origin that does not answer gets no key', () {
      _fake((async) {
        final network = _Network()..refusing.add(_lanHost);
        final session = _session(network, _record(publicAddress: _public))
          ..start();
        async.flushMicrotasks();
        async.elapse(const Duration(seconds: 60));
        expect(network.probes, contains(_publicHost));
        expect(network.keyed, isNot(contains(_publicHost)));
        expect(session.connectionState, isNot(LinkConnectionState.connected));
        return session;
      });
    });

    test('off Wi-Fi the LAN is not tried at all', () {
      _fake((async) {
        final network = _Network()..answering.add(_publicHost);
        final session = _session(network, _record(publicAddress: _public))
          ..networkChanged(localNetwork: false)
          ..start();
        async.flushMicrotasks();
        expect(session.connectionState, LinkConnectionState.connected);
        expect(network.connects, [_publicHost]);
        return session;
      });
    });

    test('at home the LAN wins and the public socket is never opened', () {
      _fake((async) {
        final network = _Network()..answering.addAll([_lanHost, _publicHost]);
        final session = _session(network, _record(publicAddress: _public))
          ..start();
        async.flushMicrotasks();
        expect(session.connectionState, LinkConnectionState.connected);
        expect(session.activeOrigin, Uri.parse(_lan));
        expect(session.activeOriginUsesSystemTrust, isFalse);
        expect(network.connects, [_lanHost]);
        return session;
      });
    });

    test('the public route is remembered on this network', () {
      _fake((async) {
        final network = _Network()
          ..answering.add(_publicHost)
          ..refusing.add(_lanHost);
        final session = _session(network, _record(publicAddress: _public))
          ..start();
        async.flushMicrotasks();
        expect(network.connects, [_lanHost, _publicHost]);

        network.sockets.last.drop();
        async.flushMicrotasks();
        async.elapse(LinkClientSession.minBackoff);
        expect(session.connectionState, LinkConnectionState.connected);
        // Straight to the public origin, without the LAN detour.
        expect(network.connects, [_lanHost, _publicHost, _publicHost]);
        return session;
      });
    });

    test('a network change reconnects at once, without the backoff', () {
      _fake((async) {
        final network = _Network()..refusing.addAll([_lanHost, _publicHost]);
        final session = _session(network, _record(publicAddress: _public))
          ..start();
        async.flushMicrotasks();
        // Failures grow the backoff to 8 s.
        async.elapse(const Duration(seconds: 1 + 2 + 4));
        expect(session.connectionState, LinkConnectionState.disconnected);
        final tries = network.connects.length;

        // Mobile data comes up, where the public origin answers.
        network.refusing.remove(_publicHost);
        network.answering.add(_publicHost);
        session.networkChanged(localNetwork: false);
        async.flushMicrotasks();
        expect(session.connectionState, LinkConnectionState.connected);
        expect(session.activeOrigin, Uri.parse(_public));
        expect(network.connects.sublist(tries), [_publicHost]);
        return session;
      });
    });

    test('leaving Wi-Fi moves a LAN link to the public origin at once', () {
      _fake((async) {
        final network = _Network()..answering.addAll([_lanHost, _publicHost]);
        final session = _session(network, _record(publicAddress: _public))
          ..start();
        async.flushMicrotasks();
        expect(session.activeOrigin, Uri.parse(_lan));
        final lanSocket = network.sockets.single;

        // The LAN socket still looks alive, but the phone is on mobile data.
        network.answering.remove(_lanHost);
        session.networkChanged(localNetwork: false);
        async.flushMicrotasks();
        expect(lanSocket.closed, isTrue);
        expect(session.connectionState, LinkConnectionState.connected);
        expect(session.activeOrigin, Uri.parse(_public));
        return session;
      });
    });

    test('a connect stuck on the previous network starts over', () {
      _fake((async) {
        // No public origin: the LAN would get the full handshake time.
        final network = _Network();
        final session = _session(network, _record())..start();
        async.flushMicrotasks();
        expect(session.connectionState, LinkConnectionState.connecting);

        network.answering.add(_lanHost);
        session.networkChanged(localNetwork: true);
        async.flushMicrotasks();
        expect(session.connectionState, LinkConnectionState.connected);
        expect(network.connects, [_lanHost, _lanHost]);
        return session;
      });
    });

    test('coming home moves a public link back to the LAN', () {
      _fake((async) {
        final network = _Network()..answering.add(_publicHost);
        final session = _session(network, _record(publicAddress: _public))
          ..networkChanged(localNetwork: false)
          ..start();
        async.flushMicrotasks();
        expect(session.activeOrigin, Uri.parse(_public));
        final publicSocket = network.sockets.single;

        network.answering.add(_lanHost);
        session.networkChanged(localNetwork: true);
        async.flushMicrotasks();
        expect(network.probes, contains(_lanHost));
        expect(publicSocket.closed, isTrue);
        expect(session.connectionState, LinkConnectionState.connected);
        expect(session.activeOrigin, Uri.parse(_lan));
        expect(session.activeOriginUsesSystemTrust, isFalse);
        // A short hop, never reported as a failure.
        expect(session.issue, isNull);
        return session;
      });
    });

    test('a public link stays when the new Wi-Fi has no LAN host', () {
      _fake((async) {
        final network = _Network()..answering.add(_publicHost);
        final session = _session(network, _record(publicAddress: _public))
          ..networkChanged(localNetwork: false)
          ..start();
        async.flushMicrotasks();
        final publicSocket = network.sockets.single;

        // Another Wi-Fi, where the LAN address does not answer.
        session.networkChanged(localNetwork: true);
        async.elapse(LinkClientSession.defaultLanTimeout * 3);
        expect(publicSocket.closed, isFalse);
        expect(session.connectionState, LinkConnectionState.connected);
        expect(session.activeOrigin, Uri.parse(_public));
        return session;
      });
    });

    test('a public link on Wi-Fi finds the LAN again on its own', () {
      _fake((async) {
        final network = _Network()..answering.add(_publicHost);
        final session = _session(network, _record(publicAddress: _public))
          ..start();
        async.elapse(LinkClientSession.defaultLanTimeout);
        expect(session.activeOrigin, Uri.parse(_public));

        // The LAN comes back without any connectivity event.
        network.answering.add(_lanHost);
        async.elapse(LinkClientSession.defaultLanRecheckInterval);
        expect(session.connectionState, LinkConnectionState.connected);
        expect(session.activeOrigin, Uri.parse(_lan));
        return session;
      });
    });
  });

  group('LAN recheck timer', () {
    test('stops while paused and after dispose', () {
      _fake((async) {
        final network = _Network()..answering.add(_publicHost);
        final session = _session(network, _record(publicAddress: _public))
          ..start();
        async.elapse(LinkClientSession.defaultLanTimeout);
        expect(session.activeOrigin, Uri.parse(_public));
        final probes = network.probes.length;

        session.pause();
        async.elapse(LinkClientSession.defaultLanRecheckInterval * 3);
        expect(network.probes, hasLength(probes));
        expect(async.periodicTimerCount, 0);

        unawaited(session.dispose());
        async.flushMicrotasks();
        expect(async.pendingTimers, isEmpty);
        return session;
      });
    });
  });

  group('working links', () {
    test('a slow LAN answer does not drop a link that works', () {
      _fake((async) {
        final network = _Network()
          ..answering.addAll([_lanHost, _publicHost])
          ..slowInfo.add(_lanHost);
        final session = _session(network, _record(publicAddress: _public))
          ..start();
        async.flushMicrotasks();
        final socket = network.sockets.single;

        // A busy computer takes longer than the probe allows.
        session.networkChanged(localNetwork: true);
        async.elapse(const Duration(seconds: 30));
        expect(network.probes, contains(_lanHost));
        expect(socket.closed, isFalse);
        expect(session.activeOrigin, Uri.parse(_lan));
        return session;
      });
    });

    test('a slow public answer does not drop a link that works', () {
      _fake((async) {
        final network = _Network()..answering.add(_publicHost);
        final session = _session(network, _record(publicAddress: _public))
          ..networkChanged(localNetwork: false)
          ..start();
        async.flushMicrotasks();
        final socket = network.sockets.single;

        // The origin is slow to answer, the socket on it is fine.
        network.slowInfo.add(_publicHost);
        session.networkChanged(localNetwork: false);
        async.elapse(const Duration(seconds: 30));
        expect(
          network.probes.where((host) => host == _publicHost),
          hasLength(2),
        );
        expect(socket.closed, isFalse);
        expect(network.connects, [_publicHost]);
        return session;
      });
    });

    test('a held route waits for the transfer before moving to the LAN', () {
      _fake((async) {
        final network = _Network()..answering.add(_publicHost);
        final session = _session(network, _record(publicAddress: _public))
          ..start();
        async.elapse(LinkClientSession.defaultLanTimeout);
        expect(session.activeOrigin, Uri.parse(_public));
        final socket = network.sockets.single;

        session.holdRoute(true);
        network.answering.add(_lanHost);
        session.networkChanged(localNetwork: true);
        async.elapse(LinkClientSession.defaultLanRecheckInterval * 2);
        expect(socket.closed, isFalse);
        expect(session.activeOrigin, Uri.parse(_public));

        // The transfer ended: the move happens now, not 2 minutes later.
        session.holdRoute(false);
        async.flushMicrotasks();
        expect(socket.closed, isTrue);
        expect(session.connectionState, LinkConnectionState.connected);
        expect(session.activeOrigin, Uri.parse(_lan));
        return session;
      });
    });
  });

  group('local network permission', () {
    test('is never asked for while a public origin is saved', () {
      _fake((async) {
        final network = _Network()
          ..lanAllowed = false
          ..answering.addAll([_lanHost, _publicHost]);
        final session = _session(network, _record(publicAddress: _public))
          ..start();
        async.flushMicrotasks();
        expect(session.connectionState, LinkConnectionState.connected);
        expect(session.activeOrigin, Uri.parse(_public));
        expect(network.connects, [_publicHost]);

        // Network events and the periodic LAN check only look.
        session.networkChanged(localNetwork: true);
        async.flushMicrotasks();
        async.elapse(LinkClientSession.defaultLanRecheckInterval * 2);
        expect(session.activeOrigin, Uri.parse(_public));
        expect(network.accessRequests, isEmpty);
        expect(network.probes, isNot(contains(_lanHost)));
        return session;
      });
    });

    test('a public route that fails keeps retrying without asking', () {
      _fake((async) {
        final network = _Network()
          ..lanAllowed = false
          ..refusing.add(_publicHost);
        final session = _session(network, _record(publicAddress: _public))
          ..start();
        async.flushMicrotasks();
        async.elapse(const Duration(seconds: 3));
        expect(session.issue, LinkSessionIssue.unreachable);

        network.refusing.remove(_publicHost);
        network.answering.add(_publicHost);
        async.elapse(const Duration(seconds: 4));
        expect(session.connectionState, LinkConnectionState.connected);
        expect(network.accessRequests, isEmpty);
        return session;
      });
    });

    test('is asked for when the LAN is the only route, as before', () {
      _fake((async) {
        final network = _Network()..answering.add(_lanHost);
        final session = _session(network, _record())..start();
        async.flushMicrotasks();
        expect(session.connectionState, LinkConnectionState.connected);
        expect(network.accessRequests, [_lanHost]);
        return session;
      });
    });
  });

  group('addresses outside the LAN', () {
    const overlay = 'https://100.100.1.3:47710';
    const named = 'https://nas.example.org:47710';

    test('off Wi-Fi a typed overlay address is still tried first', () {
      _fake((async) {
        final network = _Network()
          ..answering.addAll(['100.100.1.3', _publicHost]);
        final session = _session(
          network,
          _record(address: overlay, publicAddress: _public),
        )..networkChanged(localNetwork: false);
        session.start();
        async.flushMicrotasks();
        expect(network.connects.first, '100.100.1.3');
        expect(session.connectionState, LinkConnectionState.connected);
        expect(session.activeOrigin, Uri.parse(overlay));
        return session;
      });
    });

    test('a DNS name gets the full handshake time, not the LAN limit', () {
      _fake((async) {
        final network = _Network()
          ..answering.addAll(['nas.example.org', _publicHost])
          ..delays['nas.example.org'] = const Duration(seconds: 5);
        final session = _session(
          network,
          _record(address: named, publicAddress: _public),
        )..start();
        async.elapse(const Duration(seconds: 6));
        expect(session.connectionState, LinkConnectionState.connected);
        expect(session.activeOrigin, Uri.parse(named));
        expect(network.connects, ['nas.example.org']);
        return session;
      });
    });

    test('leaving Wi-Fi keeps a link on an address outside the LAN', () {
      _fake((async) {
        final network = _Network()
          ..answering.addAll(['100.100.1.3', _publicHost]);
        final session = _session(
          network,
          _record(address: overlay, publicAddress: _public),
        )..start();
        async.flushMicrotasks();
        final socket = network.sockets.single;

        session.networkChanged(localNetwork: false);
        async.elapse(const Duration(seconds: 10));
        expect(socket.closed, isFalse);
        expect(session.activeOrigin, Uri.parse(overlay));
        return session;
      });
    });

    test('only private, link-local and .local addresses are LAN-only', () {
      for (final host in [
        '10.0.0.2',
        '172.16.0.1',
        '172.31.255.254',
        '192.168.1.3',
        '169.254.1.1',
        '[fe80::1]',
        '[febf::1]',
        '[fd12::1]',
        '[fc00::1]',
        '[::ffff:192.168.1.3]',
        'nas.local',
        'NAS.LOCAL.',
      ]) {
        expect(linkLanOnlyAddress(Uri.parse('https://$host:1')), isTrue);
      }
      for (final host in [
        '100.64.0.1',
        '100.100.1.3',
        '172.32.0.1',
        '8.8.8.8',
        '127.0.0.1',
        '[2001:db8::1]',
        '[fec0::1]',
        'nas',
        'nas.example.org',
        'local.example.org',
      ]) {
        expect(
          linkLanOnlyAddress(Uri.parse('https://$host:1')),
          isFalse,
          reason: host,
        );
      }
    });
  });
}
