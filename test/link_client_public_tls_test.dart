import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/services/link/client/link_client_http.dart';
import 'package:mornye/services/link/client/link_client_pairing.dart';
import 'package:mornye/services/link/client/link_client_session.dart';
import 'package:mornye/services/link/link_client_api.dart';
import 'package:mornye/services/link/link_protocol.dart';

const _device = LinkDeviceIdentity(
  deviceId: 'phone-1',
  name: 'Test phone',
  platform: 'ios',
  appVersion: '1.0.0',
);
const _serverFingerprint =
    'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa';
Future<HttpServer> _secureHost({
  String serverId = 'server-1',
  String fingerprint = _serverFingerprint,
  String? publicUrl,
  List<String>? paths,
  List<String?>? authorization,
}) async {
  final context = SecurityContext()
    ..useCertificateChain('test/fixtures/link_public_tls/cert.pem')
    ..usePrivateKey('test/fixtures/link_public_tls/key.pem');
  final server = await HttpServer.bindSecure(
    InternetAddress.anyIPv4,
    0,
    context,
  );
  server.listen((request) async {
    paths?.add(request.uri.path);
    authorization?.add(request.headers.value(HttpHeaders.authorizationHeader));
    final response = request.response;
    response.headers.contentType = ContentType.json;
    switch (request.uri.path) {
      case '$linkApiPath/info':
        response.write(
          jsonEncode({
            'serverId': serverId,
            'name': 'Studio PC',
            'protocol': linkProtocolVersion,
            'appVersion': '5.3.0',
            'fingerprint': fingerprint,
            'pairing': false,
            if (publicUrl != null)
              'public': {'url': publicUrl, 'tls': 'public'},
          }),
        );
      case '$linkApiPath/state':
        response.write(jsonEncode({'playing': true}));
      default:
        response.statusCode = HttpStatus.notFound;
    }
    await response.close();
  });
  return server;
}

class _Socket implements LinkSocket {
  _Socket(this.serverId);

  final String serverId;
  final incoming = StreamController<dynamic>();
  int? _closeCode;

  @override
  Stream<dynamic> get stream => incoming.stream;

  @override
  int? get closeCode => _closeCode;

  @override
  void add(String data) {
    final message = jsonDecode(data) as Map<String, dynamic>;
    if (message['type'] == LinkMessageTypes.hello) {
      scheduleMicrotask(
        () => incoming.add(
          jsonEncode({
            'type': LinkMessageTypes.welcome,
            'serverId': serverId,
            'protocol': linkProtocolVersion,
          }),
        ),
      );
    }
  }

  @override
  Future<void> close([int? code, String? reason]) async {
    _closeCode = code;
    if (!incoming.isClosed) await incoming.close();
  }
}

LinkServerRecord _record({
  String? publicAddress,
  String fingerprint = _serverFingerprint,
}) => LinkServerRecord(
  serverId: 'server-1',
  name: 'Studio PC',
  connectionId: 'connection-1',
  address: 'https://192.0.2.10:47710',
  fingerprint: fingerprint,
  publicAddress: publicAddress,
);

String _fixtureCertificateFingerprint() {
  final pem = File('test/fixtures/link_public_tls/cert.pem').readAsStringSync();
  final encoded = pem
      .split('\n')
      .where((line) => line.isNotEmpty && !line.startsWith('-----'))
      .join();
  return sha256.convert(base64.decode(encoded)).toString();
}

HttpClient _fixtureTrustedClient(Uri origin) => HttpClient()
  ..badCertificateCallback = (certificate, host, _) =>
      host == origin.host &&
      host == '127.0.0.1' &&
      sha256.convert(certificate.der).toString() ==
          _fixtureCertificateFingerprint();

/// [linkProbeInfo] with a future for how the first check ended, which can
/// be after the LAN connected.
(LinkInfoProbe, Future<Object>) _watchedProbe() {
  final ended = Completer<Object>();
  Future<LinkProbedInfo> probe(
    Uri origin,
    HttpClient client,
    Duration timeout,
  ) async {
    try {
      final result = await linkProbeInfo(origin, client, timeout);
      if (!ended.isCompleted) ended.complete(result);
      return result;
    } on Object catch (error) {
      if (!ended.isCompleted) ended.complete(error);
      rethrow;
    }
  }

  return (probe, ended.future.timeout(const Duration(seconds: 10)));
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  HttpOverrides.global = null;

  group('public TLS Link sessions', () {
    test(
      'validates identity before auth and uses a separate public client',
      () async {
        final paths = <String>[];
        final authorization = <String?>[];
        final server = await _secureHost(
          fingerprint: _serverFingerprint,
          publicUrl: 'https://music.example.net',
          paths: paths,
          authorization: authorization,
        );
        addTearDown(() => server.close(force: true));
        final publicAddress = 'https://127.0.0.1:${server.port}';
        final record = _record(publicAddress: publicAddress);
        final accesses = <Uri>[];
        final checks = <Uri>[];
        final socketUris = <Uri>[];
        final socketHeaders = <Map<String, dynamic>>[];
        final publicClients = <HttpClient>[];
        final pinnedClients = <HttpClient>[];
        final session = LinkClientSession(
          server: record,
          apiKey: 'secret-key',
          device: _device,
          publicHttpClient: (origin) {
            final client = _fixtureTrustedClient(origin);
            publicClients.add(client);
            return client;
          },
          httpClient: (_) {
            final client = HttpClient();
            pinnedClients.add(client);
            return client;
          },
          ensureAccess: (uri) async => accesses.add(uri),
          checkAccess: (uri) async {
            checks.add(uri);
            return true;
          },
          connectSocket: (uri, headers, client) async {
            socketUris.add(uri);
            socketHeaders.add(headers);
            // Away from home: the LAN address does not answer.
            if (uri.host == '192.0.2.10') {
              throw const SocketException('No route to host');
            }
            return _Socket('server-1');
          },
        );
        addTearDown(session.dispose);

        session.start();
        await session.connectionStates.firstWhere(
          (state) => state == LinkConnectionState.connected,
        );
        expect(paths, ['$linkApiPath/info']);
        expect(authorization, [null]);
        expect(socketUris.map((uri) => uri.toString()), [
          'wss://192.0.2.10:47710$linkSocketPath',
          'wss://127.0.0.1:${server.port}$linkSocketPath',
        ]);
        expect(
          socketHeaders.last[HttpHeaders.authorizationHeader],
          'Bearer secret-key',
        );
        expect(publicClients, hasLength(1));
        // The LAN was tried first, over the pinned client, and LAN access
        // was only checked: a public route never asks for it.
        expect(pinnedClients, hasLength(1));
        expect(checks, [Uri.parse(_record().address)]);
        expect(accesses, isEmpty);
        expect(session.server.fingerprint, _serverFingerprint);
        expect(session.server.address, publicAddress);
        expect(session.activeOriginUsesSystemTrust, isTrue);
        expect(
          session.server.suggestedPublicAddress,
          'https://music.example.net',
        );

        expect(paths, ['$linkApiPath/info']);
        expect(authorization, [null]);
      },
    );

    test(
      'falls back to LAN when the public certificate is not trusted',
      () async {
        final paths = <String>[];
        final authorization = <String?>[];
        final server = await _secureHost(
          paths: paths,
          authorization: authorization,
        );
        addTearDown(() => server.close(force: true));
        final accesses = <Uri>[];
        final socketUris = <Uri>[];
        final (probe, probed) = _watchedProbe();
        final session = LinkClientSession(
          server: _record(publicAddress: 'https://127.0.0.1:${server.port}'),
          apiKey: 'secret-key',
          device: _device,
          httpClient: (_) => HttpClient(),
          ensureAccess: (uri) async => accesses.add(uri),
          probeInfo: probe,
          connectSocket: (uri, _, _) async {
            socketUris.add(uri);
            return _Socket('server-1');
          },
        );
        addTearDown(session.dispose);

        session.start();
        await session.connectionStates.firstWhere(
          (state) => state == LinkConnectionState.connected,
        );
        // The LAN connects first; judge the public check once it ended.
        expect(await probed, isA<TlsException>());
        await pumpEventQueue();

        expect(paths, isEmpty);
        expect(authorization, isEmpty);
        expect(accesses, isEmpty);
        expect(
          socketUris.single.toString(),
          'wss://192.0.2.10:47710$linkSocketPath',
        );
        expect(session.activeOrigin, Uri.parse(_record().address));
        expect(session.server.publicAddressInvalid, isFalse);
      },
    );

    test(
      'falls back to LAN when the public certificate hostname mismatches',
      () async {
        final paths = <String>[];
        final authorization = <String?>[];
        final server = await _secureHost(
          paths: paths,
          authorization: authorization,
        );
        addTearDown(() => server.close(force: true));
        final accesses = <Uri>[];
        final socketUris = <Uri>[];
        final (probe, probed) = _watchedProbe();
        final session = LinkClientSession(
          server: _record(publicAddress: 'https://localhost:${server.port}'),
          apiKey: 'secret-key',
          device: _device,
          publicHttpClient: _fixtureTrustedClient,
          httpClient: (_) => HttpClient(),
          ensureAccess: (uri) async => accesses.add(uri),
          probeInfo: probe,
          connectSocket: (uri, _, _) async {
            socketUris.add(uri);
            return _Socket('server-1');
          },
        );
        addTearDown(session.dispose);

        session.start();
        await session.connectionStates.firstWhere(
          (state) => state == LinkConnectionState.connected,
        );
        // The LAN connects first; judge the public check once it ended.
        expect(await probed, isA<TlsException>());
        await pumpEventQueue();

        expect(paths, isEmpty);
        expect(authorization, isEmpty);
        expect(session.activeOrigin, Uri.parse(_record().address));
        expect(session.server.publicAddressInvalid, isFalse);
        expect(accesses, isEmpty);
        expect(
          socketUris.single.toString(),
          'wss://192.0.2.10:47710$linkSocketPath',
        );
      },
    );

    test(
      'a different public identity disables the URL and falls back to LAN',
      () async {
        for (final (serverId, fingerprint) in [
          ('other-server', _serverFingerprint),
          ('server-1', 'b' * 64),
        ]) {
          final paths = <String>[];
          final authorization = <String?>[];
          final server = await _secureHost(
            serverId: serverId,
            fingerprint: fingerprint,
            paths: paths,
            authorization: authorization,
          );
          final accesses = <Uri>[];
          var sockets = 0;
          final session = LinkClientSession(
            server: _record(publicAddress: 'https://127.0.0.1:${server.port}'),
            apiKey: 'secret-key',
            device: _device,
            publicHttpClient: _fixtureTrustedClient,
            httpClient: (_) => HttpClient(),
            ensureAccess: (uri) async => accesses.add(uri),
            connectSocket: (_, _, _) async {
              sockets++;
              return _Socket('server-1');
            },
          );
          addTearDown(() async {
            await session.dispose();
            await server.close(force: true);
          });

          session.start();
          await session.connectionStates.firstWhere(
            (state) => state == LinkConnectionState.connected,
          );
          // The LAN answers first; the public check reports after it.
          while (session.issue == null) {
            await session.connectionStates.first.timeout(
              const Duration(seconds: 5),
            );
          }

          expect(session.issue, LinkSessionIssue.identityMismatch);
          expect(session.server.publicAddressInvalid, isTrue);
          expect(session.activeOrigin, Uri.parse(_record().address));
          expect(accesses, isEmpty);
          expect(sockets, 1);
          expect(paths, ['$linkApiPath/info']);
          expect(authorization, [null]);
        }
      },
    );

    test(
      'a TLS passthrough showing the paired certificate is trusted by its pin',
      () async {
        // Tailscale Funnel and port forwards hand TLS to the host, so the
        // public origin presents the host's own certificate, which no CA
        // signed and whose name does not match.
        final pairedFingerprint = _fixtureCertificateFingerprint();
        final paths = <String>[];
        final authorization = <String?>[];
        final server = await _secureHost(
          fingerprint: pairedFingerprint,
          paths: paths,
          authorization: authorization,
        );
        addTearDown(() => server.close(force: true));
        final publicAddress = 'https://127.0.0.1:${server.port}';
        final socketUris = <Uri>[];
        final session = LinkClientSession(
          server: _record(
            publicAddress: publicAddress,
            fingerprint: pairedFingerprint,
          ),
          apiKey: 'secret-key',
          device: _device,
          // The default public client: system trust, then the pairing pin.
          httpClient: (_) => HttpClient(),
          ensureAccess: (_) async {},
          connectSocket: (uri, _, _) async {
            socketUris.add(uri);
            if (uri.host == '192.0.2.10') {
              throw const SocketException('No route to host');
            }
            return _Socket('server-1');
          },
        );
        addTearDown(session.dispose);

        session.start();
        await session.connectionStates.firstWhere(
          (state) => state == LinkConnectionState.connected,
        );

        expect(paths, ['$linkApiPath/info']);
        expect(authorization, [null]);
        expect(session.activeOrigin, Uri.parse(publicAddress));
        // Streams to it keep the pin rather than system trust.
        expect(session.activeOriginUsesSystemTrust, isFalse);
        expect(await session.get('state'), {'playing': true});
        expect(authorization.last, 'Bearer secret-key');
      },
    );

    test('the pairing certificate passes only at the saved origin', () async {
      final pin = _fixtureCertificateFingerprint();
      final server = await _secureHost(fingerprint: pin);
      addTearDown(() => server.close(force: true));
      final target = Uri.parse(
        'https://127.0.0.1:${server.port}$linkApiPath/info',
      );
      Future<LinkHttpResponse> fetch(String? fingerprint, String origin) {
        final client = linkPublicTlsHttpClient(
          pairedFingerprint: fingerprint,
          origin: Uri.parse(origin),
        );
        addTearDown(() => client.close(force: true));
        return linkHttpSend(client, 'GET', target);
      }

      final saved = 'https://127.0.0.1:${server.port}';
      expect((await fetch(pin, saved)).statusCode, HttpStatus.ok);
      for (final (fingerprint, origin) in [
        ('b' * 64, saved),
        (pin.substring(0, 32), saved),
        (pin, 'https://localhost:${server.port}'),
        (pin, 'https://127.0.0.1:${server.port + 1}'),
        (pin, 'http://127.0.0.1:${server.port}'),
        (null, saved),
      ]) {
        await expectLater(
          fetch(fingerprint, origin),
          throwsA(isA<TlsException>()),
          reason: origin,
        );
      }
    });

    test(
      'a socket drop on the LAN keeps the pinned HTTP client and its requests',
      () async {
        final pinnedClients = <HttpClient>[];
        final sockets = <_Socket>[];
        final session = LinkClientSession(
          server: _record(),
          apiKey: 'secret-key',
          device: _device,
          httpClient: (_) {
            final client = HttpClient();
            pinnedClients.add(client);
            return client;
          },
          ensureAccess: (_) async {},
          connectSocket: (_, _, _) async {
            final socket = _Socket('server-1');
            sockets.add(socket);
            return socket;
          },
        );
        addTearDown(session.dispose);

        session.start();
        await session.connectionStates.firstWhere(
          (state) => state == LinkConnectionState.connected,
        );
        expect(pinnedClients, hasLength(1));

        // The computer closes the link; the phone reconnects.
        final dropped = session.connectionStates.firstWhere(
          (state) => state == LinkConnectionState.disconnected,
        );
        await sockets.single.incoming.close();
        await dropped;
        final back = session.connectionStates.firstWhere(
          (state) => state == LinkConnectionState.connected,
        );
        session.reconnectNow();
        await back;

        expect(sockets, hasLength(2));
        expect(pinnedClients, hasLength(1));
        expect(session.activeOriginUsesSystemTrust, isFalse);
      },
    );
  });
}
