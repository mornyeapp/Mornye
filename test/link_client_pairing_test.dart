import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/services/link/client/link_client_controller.dart';
import 'package:mornye/services/link/client/link_client_discovery.dart';
import 'package:mornye/services/link/client/link_client_http.dart';
import 'package:mornye/services/link/client/link_client_pairing.dart';
import 'package:mornye/services/link/link_protocol.dart';

import 'support/link_client_fakes.dart';

const _device = LinkDeviceIdentity(
  deviceId: 'phone-1',
  name: 'Test phone',
  platform: 'android',
  appVersion: '1.0.0',
);

/// SHA-256 of the fixture certificate's DER bytes.
String _fixtureFingerprint() {
  final pem = File('test/fixtures/network_tls/cert.pem').readAsStringSync();
  final base64Body = pem
      .split('\n')
      .where((line) => line.isNotEmpty && !line.startsWith('-----'))
      .join();
  return sha256.convert(base64.decode(base64Body)).toString();
}

/// A desktop over TLS with the fixture certificate. [claimedFingerprint]
/// is what `info` reports; [onPairStart] and [onPairFinish] answer the two
/// halves of pairing with a PIN, [onPairRequest] and [onPairReveal] those
/// without one.
Future<HttpServer> _desktop({
  required String claimedFingerprint,
  bool pairing = true,
  int protocol = linkProtocolVersion,
  List<String>? features = const [LinkHostFeatures.pairExchange],
  Future<void> Function(HttpRequest request, Map<String, dynamic> body)?
  onPairStart,
  Future<void> Function(HttpRequest request, Map<String, dynamic> body)?
  onPairFinish,
  Future<void> Function(HttpRequest request, Map<String, dynamic> body)?
  onPairRequest,
  Future<void> Function(HttpRequest request, Map<String, dynamic> body)?
  onPairReveal,
  Future<void> Function(HttpRequest request, Map<String, dynamic> body)?
  onPairWait,
}) async {
  final context = SecurityContext()
    ..useCertificateChain('test/fixtures/network_tls/cert.pem')
    ..usePrivateKey('test/fixtures/network_tls/key.pem');
  final server = await HttpServer.bindSecure(
    InternetAddress.loopbackIPv4,
    0,
    context,
  );
  server.listen((request) async {
    final response = request.response;
    response.headers.contentType = ContentType.json;
    if (request.uri.path == '/mornye/v1/info') {
      response.write(
        jsonEncode({
          'serverId': 'server-1',
          'name': 'Studio PC',
          'protocol': protocol,
          'appVersion': '5.3.0',
          'fingerprint': claimedFingerprint,
          'pairing': pairing,
          'features': ?features,
        }),
      );
    } else if (request.uri.path == '/mornye/v1/pair/start' &&
        request.method == 'POST') {
      final body =
          jsonDecode(await utf8.decoder.bind(request).join())
              as Map<String, dynamic>;
      await (onPairStart ?? _answerStart)(request, body);
    } else if (request.uri.path == '/mornye/v1/pair/finish' &&
        request.method == 'POST') {
      final body =
          jsonDecode(await utf8.decoder.bind(request).join())
              as Map<String, dynamic>;
      await onPairFinish?.call(request, body);
    } else if (request.uri.path == '/mornye/v1/pair/request' &&
        request.method == 'POST') {
      final body =
          jsonDecode(await utf8.decoder.bind(request).join())
              as Map<String, dynamic>;
      await (onPairRequest ?? _answerRequest)(request, body);
    } else if (request.uri.path == '/mornye/v1/pair/reveal' &&
        request.method == 'POST') {
      final body =
          jsonDecode(await utf8.decoder.bind(request).join())
              as Map<String, dynamic>;
      await onPairReveal?.call(request, body);
    } else if (request.uri.path == '/mornye/v1/pair/wait' &&
        request.method == 'POST') {
      final body =
          jsonDecode(await utf8.decoder.bind(request).join())
              as Map<String, dynamic>;
      await onPairWait?.call(request, body);
    } else {
      response.statusCode = 404;
    }
    await response.close();
  }, onError: (Object _) {});
  return server;
}

Future<void> _answerStart(HttpRequest request, Map<String, dynamic> _) async =>
    request.response.write(
      jsonEncode({'session': 'session-1', 'message': 'computer message'}),
    );

Future<void> _answerRequest(
  HttpRequest request,
  Map<String, dynamic> _,
) async => request.response.write(
  jsonEncode({'requestId': 'request-1', 'value': 'host value'}),
);

void main() {
  // TLS needs real sockets.
  HttpOverrides.global = null;
  final fingerprint = _fixtureFingerprint();

  group('pinned client', () {
    late HttpServer server;

    setUp(() async {
      server = await _desktop(claimedFingerprint: fingerprint);
    });
    tearDown(() => server.close(force: true));

    Uri info() => Uri.parse('https://127.0.0.1:${server.port}/mornye/v1/info');

    test(
      'the second local interface must prove its TLS and device identity',
      () async {
        final container = ProviderContainer(
          overrides: [
            // Use real HTTPS, without starting background discovery.
            linkClientSupportedProvider.overrideWithValue(false),
          ],
        );
        addTearDown(container.dispose);
        final controller = container.read(
          linkClientControllerProvider.notifier,
        );
        LinkDiscoveredServer service(String id, String pin) =>
            LinkDiscoveredServer(
              serviceName: 'Studio PC',
              serverId: id,
              name: 'Studio PC',
              host: '::1',
              alternateHosts: const ['127.0.0.1'],
              port: server.port,
              fingerprint: pin,
            );
        final target = await controller.probeDiscovered(
          service('server-1', fingerprint),
        );
        expect(target.address, 'https://127.0.0.1:${server.port}');
        for (final other in [
          service('other', fingerprint),
          service('server-1', '0' * 64),
        ]) {
          await expectLater(
            controller.probeDiscovered(other),
            throwsA(
              isA<LinkPairingException>().having(
                (error) => error.error,
                'error',
                LinkPairingError.certificateMismatch,
              ),
            ),
          );
        }
      },
    );

    test('accepts exactly the pinned certificate', () async {
      final client = linkPinnedHttpClient(fingerprint.toUpperCase());
      addTearDown(() => client.close(force: true));
      final response = await linkHttpSend(client, 'GET', info());
      expect(response.statusCode, 200);
      expect(response.certificateFingerprint, fingerprint);
    });

    test('refuses any other certificate during the handshake', () async {
      final client = linkPinnedHttpClient('0' * 64);
      addTearDown(() => client.close(force: true));
      await expectLater(
        linkHttpSend(client, 'GET', info()),
        throwsA(isA<HandshakeException>()),
      );
    });

    test('first contact accepts only the target and records it', () async {
      final target = Uri.parse('https://127.0.0.1:${server.port}');
      final client = linkFirstContactHttpClient(target);
      addTearDown(() => client.close(force: true));
      final response = await linkHttpSend(client, 'GET', info());
      expect(response.certificateFingerprint, fingerprint);

      final other = linkFirstContactHttpClient(
        Uri.parse('https://127.0.0.1:${server.port + 1}'),
      );
      addTearDown(() => other.close(force: true));
      await expectLater(
        linkHttpSend(other, 'GET', info()),
        throwsA(isA<HandshakeException>()),
      );
    });
  });

  group('pairing', () {
    test('pairs once the computer proved it knows the PIN', () async {
      final sent = <Map<String, dynamic>>[];
      final exchange = FakeLinkPairingExchange();
      final server = await _desktop(
        claimedFingerprint: fingerprint,
        onPairStart: (request, body) async {
          sent.add(body);
          await _answerStart(request, body);
        },
        onPairFinish: (request, body) async {
          sent.add(body);
          request.response.write(
            jsonEncode({
              'confirm': FakeLinkPairingExchange.computerConfirm,
              'apiKey': 'key-1',
              'serverId': 'server-1',
              'name': 'Studio PC',
              'fingerprint': fingerprint,
            }),
          );
        },
      );
      addTearDown(() => server.close(force: true));
      final client = LinkPairingClient(exchange: exchange);
      final target = await client.probe(
        Uri.parse('https://127.0.0.1:${server.port}'),
        expectedFingerprint: fingerprint,
      );
      expect(target.address, 'https://127.0.0.1:${server.port}');
      expect(target.info.serverId, 'server-1');
      expect(target.info.pairing, isTrue);
      expect(target.canPair, isTrue);
      // Grouped exactly as the desktop prints it beside the PIN.
      expect(
        target.shortFingerprint,
        '${fingerprint.substring(0, 4)} ${fingerprint.substring(4, 8)}',
      );

      final result = await client.pair(
        target,
        secret: '123456',
        device: _device,
      );
      expect(result.apiKey, 'key-1');
      expect(result.serverId, 'server-1');
      expect(result.name, 'Studio PC');
      expect(result.fingerprint, fingerprint);
      // The certificate this phone saw goes into the exchange, the PIN
      // nowhere else.
      expect(exchange.started, [
        {
          'method': 'pin',
          'secret': '123456',
          'deviceId': 'phone-1',
          'serverId': 'server-1',
          'fingerprint': fingerprint,
        },
      ]);
      expect(sent, [
        {'deviceId': 'phone-1', 'method': 'pin', 'message': 'phone message'},
        {
          'session': 'session-1',
          'name': 'Test phone',
          'platform': 'android',
          'confirm': 'phone confirms computer message',
        },
      ]);
    });

    for (final (label, confirm) in [
      ('a wrong', 'someone else'),
      ('no', null),
    ]) {
      test('$label confirmation from the computer pairs nothing', () async {
        final server = await _desktop(
          claimedFingerprint: fingerprint,
          onPairFinish: (request, _) async => request.response.write(
            jsonEncode({
              'confirm': ?confirm,
              'apiKey': 'key-1',
              'serverId': 'server-1',
              'name': 'Studio PC',
              'fingerprint': fingerprint,
            }),
          ),
        );
        addTearDown(() => server.close(force: true));
        final client = LinkPairingClient(exchange: FakeLinkPairingExchange());
        final target = await client.probe(
          Uri.parse('https://127.0.0.1:${server.port}'),
        );
        await expectLater(
          client.pair(target, secret: '123456', device: _device),
          throwsA(
            isA<LinkPairingException>().having(
              (e) => e.error,
              'error',
              LinkPairingError.certificateMismatch,
            ),
          ),
        );
      });
    }

    test('a host that pairs in the old way needs an update', () async {
      final asked = <String>[];
      final server = await _desktop(
        claimedFingerprint: fingerprint,
        features: const ['pair.request'],
        onPairStart: (request, _) async => asked.add(request.uri.path),
      );
      addTearDown(() => server.close(force: true));
      final exchange = FakeLinkPairingExchange();
      final client = LinkPairingClient(exchange: exchange);
      final target = await client.probe(
        Uri.parse('https://127.0.0.1:${server.port}'),
      );
      expect(target.canPair, isFalse);
      await expectLater(
        client.pair(target, secret: '123456', device: _device),
        throwsA(
          isA<LinkPairingException>().having(
            (e) => e.error,
            'error',
            LinkPairingError.hostOutdated,
          ),
        ),
      );
      // Nothing made from the PIN leaves the phone.
      expect(asked, isEmpty);
      expect(exchange.started, isEmpty);
    });

    test('aborts when info claims another certificate', () async {
      final server = await _desktop(claimedFingerprint: 'a' * 64);
      addTearDown(() => server.close(force: true));
      await expectLater(
        LinkPairingClient().probe(
          Uri.parse('https://127.0.0.1:${server.port}'),
        ),
        throwsA(
          isA<LinkPairingException>().having(
            (e) => e.error,
            'error',
            LinkPairingError.certificateMismatch,
          ),
        ),
      );
    });

    test('aborts when mDNS advertised another certificate', () async {
      final server = await _desktop(claimedFingerprint: fingerprint);
      addTearDown(() => server.close(force: true));
      await expectLater(
        LinkPairingClient().probe(
          Uri.parse('https://127.0.0.1:${server.port}'),
          expectedFingerprint: 'b' * 64,
        ),
        throwsA(
          isA<LinkPairingException>().having(
            (e) => e.error,
            'error',
            LinkPairingError.certificateMismatch,
          ),
        ),
      );
    });

    test('refuses another protocol version', () async {
      final server = await _desktop(
        claimedFingerprint: fingerprint,
        protocol: 2,
      );
      addTearDown(() => server.close(force: true));
      await expectLater(
        LinkPairingClient().probe(
          Uri.parse('https://127.0.0.1:${server.port}'),
        ),
        throwsA(
          isA<LinkPairingException>().having(
            (e) => e.error,
            'error',
            LinkPairingError.incompatible,
          ),
        ),
      );
    });

    for (final (status, body, expected) in [
      (403, {'error': 'bad_proof'}, LinkPairingError.badPin),
      (403, {'error': 'pairing_closed'}, LinkPairingError.pairingClosed),
      (403, {'error': 'session_expired'}, LinkPairingError.failed),
      (429, {'error': 'rate_limited'}, LinkPairingError.tooManyAttempts),
      (500, {'error': 'internal'}, LinkPairingError.failed),
    ]) {
      test('maps $status ${body['error']} to ${expected.name}', () async {
        Future<void> refuse(HttpRequest request, Map<String, dynamic> _) async {
          request.response.statusCode = status;
          request.response.write(jsonEncode(body));
        }

        for (final early in [true, false]) {
          final server = await _desktop(
            claimedFingerprint: fingerprint,
            onPairStart: early ? refuse : null,
            onPairFinish: refuse,
          );
          addTearDown(() => server.close(force: true));
          final client = LinkPairingClient(exchange: FakeLinkPairingExchange());
          final target = await client.probe(
            Uri.parse('https://127.0.0.1:${server.port}'),
          );
          await expectLater(
            client.pair(target, secret: '000000', device: _device),
            throwsA(
              isA<LinkPairingException>().having(
                (e) => e.error,
                'error',
                expected,
              ),
            ),
          );
        }
      });
    }

    test('a scanned secret goes through the same exchange', () async {
      final sent = <Map<String, dynamic>>[];
      final exchange = FakeLinkPairingExchange();
      final server = await _desktop(
        claimedFingerprint: fingerprint,
        onPairStart: (request, body) async {
          sent.add(body);
          await _answerStart(request, body);
        },
        onPairFinish: (request, _) async => request.response.write(
          jsonEncode({
            'confirm': FakeLinkPairingExchange.computerConfirm,
            'apiKey': 'key-1',
            'serverId': 'server-1',
            'name': 'Studio PC',
            'fingerprint': fingerprint,
          }),
        ),
      );
      addTearDown(() => server.close(force: true));
      final client = LinkPairingClient(exchange: exchange);
      final target = await client.probe(
        Uri.parse('https://127.0.0.1:${server.port}'),
        expectedFingerprint: fingerprint,
      );
      final secret = '0f' * 16;
      final result = await client.pair(
        target,
        secret: secret,
        method: LinkPairingMethod.qr,
        device: _device,
      );
      expect(result.apiKey, 'key-1');
      expect(exchange.started.single['method'], 'qr');
      expect(exchange.started.single['secret'], secret);
      expect(sent.single, {
        'deviceId': 'phone-1',
        'method': 'qr',
        'message': 'phone message',
      });
    });

    for (final reason in ['bad_proof', 'pairing_closed']) {
      test('$reason for a scanned code asks for a new one', () async {
        final server = await _desktop(
          claimedFingerprint: fingerprint,
          onPairFinish: (request, _) async {
            request.response.statusCode = 403;
            request.response.write(jsonEncode({'error': reason}));
          },
        );
        addTearDown(() => server.close(force: true));
        final client = LinkPairingClient(exchange: FakeLinkPairingExchange());
        final target = await client.probe(
          Uri.parse('https://127.0.0.1:${server.port}'),
        );
        await expectLater(
          client.pair(
            target,
            secret: '0f' * 16,
            method: LinkPairingMethod.qr,
            device: _device,
          ),
          throwsA(
            isA<LinkPairingException>().having(
              (e) => e.error,
              'error',
              LinkPairingError.codeExpired,
            ),
          ),
        );
      });
    }

    test('a certificate swapped after info stops the pairing', () async {
      final server = await _desktop(claimedFingerprint: fingerprint);
      addTearDown(() => server.close(force: true));
      final target = LinkPairingTarget(
        address: 'https://127.0.0.1:${server.port}',
        info: LinkServerInfo(
          serverId: 'server-1',
          name: 'Studio PC',
          protocol: linkProtocolVersion,
          appVersion: '5.3.0',
          fingerprint: 'c' * 64,
          pairing: true,
          features: const [LinkHostFeatures.pairExchange],
        ),
      );
      await expectLater(
        LinkPairingClient(
          exchange: FakeLinkPairingExchange(),
        ).pair(target, secret: '123456', device: _device),
        throwsA(
          isA<LinkPairingException>().having(
            (e) => e.error,
            'error',
            LinkPairingError.certificateMismatch,
          ),
        ),
      );
    });

    test('rejects a PIN that is not six digits without a request', () async {
      final target = LinkPairingTarget(
        address: 'https://127.0.0.1:1',
        info: LinkServerInfo(
          serverId: 'server-1',
          name: 'Studio PC',
          protocol: linkProtocolVersion,
          appVersion: '5.3.0',
          fingerprint: fingerprint,
          pairing: true,
        ),
      );
      await expectLater(
        LinkPairingClient().pair(target, secret: '12a456', device: _device),
        throwsA(
          isA<LinkPairingException>().having(
            (e) => e.error,
            'error',
            LinkPairingError.badPin,
          ),
        ),
      );
    });

    test('an unreachable computer is reported as such', () async {
      final socket = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
      final port = socket.port;
      await socket.close();
      await expectLater(
        LinkPairingClient().probe(Uri.parse('https://127.0.0.1:$port')),
        throwsA(
          isA<LinkPairingException>().having(
            (e) => e.error,
            'error',
            LinkPairingError.unreachable,
          ),
        ),
      );
    });
  });

  group('pair.compare', () {
    LinkPairingTarget target(HttpServer server) => LinkPairingTarget(
      address: 'https://127.0.0.1:${server.port}',
      info: LinkServerInfo(
        serverId: 'server-1',
        name: 'Studio PC',
        protocol: linkProtocolVersion,
        appVersion: '5.3.0',
        fingerprint: fingerprint,
        pairing: true,
        features: const [LinkHostFeatures.pairCompare],
      ),
    );

    test('a trusted network answers at once, which compares nothing', () async {
      Map<String, dynamic>? sent;
      final codes = <String>[];
      final server = await _desktop(
        claimedFingerprint: fingerprint,
        features: const [LinkHostFeatures.pairCompare],
        onPairReveal: (request, body) async {
          sent = body;
          request.response.write(
            jsonEncode({
              'status': 'approved',
              // Whatever the host claims: nobody saw a code there.
              'compared': true,
              'apiKey': 'key-1',
              'serverId': 'server-1',
              'name': 'Studio PC',
              'fingerprint': fingerprint,
            }),
          );
        },
      );
      addTearDown(() => server.close(force: true));
      final paired =
          await LinkPairingClient(
            exchange: FakeLinkPairingExchange(),
          ).pairWithoutPin(
            target(server),
            device: _device,
            cancellation: LinkPairingCancellation(),
            onCode: codes.add,
          );

      expect(sent, {
        'requestId': 'request-1',
        'deviceId': 'phone-1',
        'name': 'Test phone',
        'platform': 'android',
        'value': 'phone value',
      });
      expect(codes, isEmpty);
      expect(paired.compared, isFalse);
      expect(paired.apiKey, 'key-1');
      expect(paired.fingerprint, fingerprint);
    });

    test('repeats pair/wait while pending, then accepts approval', () async {
      final paths = <String>[];
      final waitBodies = <Map<String, dynamic>>[];
      final asked = <Map<String, dynamic>>[];
      final codes = <String>[];
      var waits = 0;
      final server = await _desktop(
        claimedFingerprint: fingerprint,
        features: const [LinkHostFeatures.pairCompare],
        onPairRequest: (request, body) async {
          paths.add(request.uri.path);
          asked.add(body);
          await _answerRequest(request, body);
        },
        onPairReveal: (request, body) async {
          paths.add(request.uri.path);
          request.response.statusCode = HttpStatus.accepted;
          request.response.write(
            jsonEncode({'status': 'pending', 'requestId': 'request-1'}),
          );
        },
        onPairWait: (request, body) async {
          paths.add(request.uri.path);
          waitBodies.add(body);
          waits++;
          request.response.write(
            jsonEncode(
              waits == 1
                  ? {'status': 'pending'}
                  : {
                      'status': 'approved',
                      'compared': true,
                      'apiKey': 'key-1',
                      'serverId': 'server-1',
                      'name': 'Studio PC',
                      'fingerprint': fingerprint,
                    },
            ),
          );
        },
      );
      addTearDown(() => server.close(force: true));

      final paired =
          await LinkPairingClient(
            exchange: FakeLinkPairingExchange(),
          ).pairWithoutPin(
            target(server),
            device: _device,
            cancellation: LinkPairingCancellation(),
            onCode: codes.add,
          );

      expect(paths, [
        '/mornye/v1/pair/request',
        '/mornye/v1/pair/reveal',
        '/mornye/v1/pair/wait',
        '/mornye/v1/pair/wait',
      ]);
      expect(
        waitBodies,
        everyElement({'requestId': 'request-1', 'deviceId': 'phone-1'}),
      );
      // The value stays here until the host has sent its own.
      expect(asked, [
        {'deviceId': 'phone-1', 'commitment': 'commitment'},
      ]);
      expect(codes, ['phone value host value $fingerprint']);
      expect(paired.compared, isTrue);
      expect(paired.apiKey, 'key-1');
    });

    test('maps denial, expiry and unknown requests', () async {
      for (final (label, body, status, error) in [
        (
          'denied',
          {'status': 'denied'},
          HttpStatus.ok,
          LinkPairingError.requestDenied,
        ),
        (
          'expired',
          {'status': 'expired'},
          HttpStatus.ok,
          LinkPairingError.requestExpired,
        ),
        (
          'not found',
          {'error': 'not_found'},
          HttpStatus.notFound,
          LinkPairingError.requestExpired,
        ),
      ]) {
        final server = await _desktop(
          claimedFingerprint: fingerprint,
          features: const [LinkHostFeatures.pairCompare],
          onPairReveal: (request, _) async {
            request.response.statusCode = HttpStatus.accepted;
            request.response.write(
              jsonEncode({'status': 'pending', 'requestId': 'r'}),
            );
          },
          onPairWait: (request, _) async {
            request.response.statusCode = status;
            request.response.write(jsonEncode(body));
          },
        );
        addTearDown(() => server.close(force: true));

        await expectLater(
          LinkPairingClient(exchange: FakeLinkPairingExchange()).pairWithoutPin(
            target(server),
            device: _device,
            cancellation: LinkPairingCancellation(),
          ),
          throwsA(
            isA<LinkPairingException>().having(
              (exception) => exception.error,
              label,
              error,
            ),
          ),
        );
      }
    });

    test('paces pair/wait when the host answers pending at once', () async {
      var waits = 0;
      final server = await _desktop(
        claimedFingerprint: fingerprint,
        features: const [LinkHostFeatures.pairCompare],
        onPairReveal: (request, _) async {
          request.response.statusCode = HttpStatus.accepted;
          request.response.write(
            jsonEncode({'status': 'pending', 'requestId': 'request-1'}),
          );
        },
        onPairWait: (request, _) async {
          waits++;
          request.response.write(jsonEncode({'status': 'pending'}));
        },
      );
      addTearDown(() => server.close(force: true));
      final cancellation = LinkPairingCancellation();
      final result =
          LinkPairingClient(
            exchange: FakeLinkPairingExchange(),
            pairWaitMinInterval: const Duration(milliseconds: 200),
          ).pairWithoutPin(
            target(server),
            device: _device,
            cancellation: cancellation,
          );

      await Future<void>.delayed(const Duration(milliseconds: 500));
      cancellation.cancel();
      await expectLater(result, throwsA(isA<LinkPairingException>()));

      expect(waits, inInclusiveRange(2, 4));
    });

    test('maps what pair/request and pair/reveal refuse', () async {
      for (final (status, body, error) in [
        (HttpStatus.badRequest, 'invalid', LinkPairingError.failed),
        (
          HttpStatus.tooManyRequests,
          'rate_limited',
          LinkPairingError.tooManyAttempts,
        ),
        (
          HttpStatus.forbidden,
          'bad_reveal',
          LinkPairingError.certificateMismatch,
        ),
        (HttpStatus.notFound, 'not_found', LinkPairingError.requestExpired),
      ]) {
        Future<void> refuse(HttpRequest request, Map<String, dynamic> _) async {
          request.response.statusCode = status;
          request.response.write(jsonEncode({'error': body}));
        }

        for (final early in [true, false]) {
          final server = await _desktop(
            claimedFingerprint: fingerprint,
            features: const [LinkHostFeatures.pairCompare],
            onPairRequest: early ? refuse : null,
            onPairReveal: refuse,
          );
          addTearDown(() => server.close(force: true));
          await expectLater(
            LinkPairingClient(
              exchange: FakeLinkPairingExchange(),
            ).pairWithoutPin(
              target(server),
              device: _device,
              cancellation: LinkPairingCancellation(),
            ),
            throwsA(
              isA<LinkPairingException>().having(
                (exception) => exception.error,
                'error',
                error,
              ),
            ),
          );
        }
      }
    });

    test('cancel closes the outstanding pair/wait request', () async {
      final waiting = Completer<void>();
      final release = Completer<void>();
      final server = await _desktop(
        claimedFingerprint: fingerprint,
        features: const [LinkHostFeatures.pairCompare],
        onPairReveal: (request, _) async {
          request.response.statusCode = HttpStatus.accepted;
          request.response.write(
            jsonEncode({'status': 'pending', 'requestId': 'request-1'}),
          );
        },
        onPairWait: (request, _) async {
          waiting.complete();
          await release.future;
          request.response.write(jsonEncode({'status': 'pending'}));
        },
      );
      addTearDown(() async {
        if (!release.isCompleted) release.complete();
        await server.close(force: true);
      });
      final cancellation = LinkPairingCancellation();
      final result = LinkPairingClient(exchange: FakeLinkPairingExchange())
          .pairWithoutPin(
            target(server),
            device: _device,
            cancellation: cancellation,
          );

      await waiting.future;
      cancellation.cancel();

      await expectLater(
        result,
        throwsA(
          isA<LinkPairingException>().having(
            (exception) => exception.error,
            'error',
            LinkPairingError.cancelled,
          ),
        ),
      );
      release.complete();
    });

    test(
      'does not send pair/request when the host omitted its feature',
      () async {
        final cancellation = LinkPairingCancellation();
        final host = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
        final target = LinkPairingTarget(
          address: 'https://127.0.0.1:${host.port}',
          info: LinkServerInfo(
            serverId: 'server-1',
            name: 'Studio PC',
            protocol: linkProtocolVersion,
            appVersion: '5.3.0',
            fingerprint: fingerprint,
            pairing: true,
          ),
        );
        await host.close();

        await expectLater(
          LinkPairingClient(
            exchange: FakeLinkPairingExchange(),
          ).pairWithoutPin(target, device: _device, cancellation: cancellation),
          throwsA(
            isA<LinkPairingException>().having(
              (exception) => exception.error,
              'error',
              LinkPairingError.incompatible,
            ),
          ),
        );
        expect(cancellation.isCancelled, isFalse);
      },
    );
  });

  group('fingerprint checks', () {
    test('need an observed certificate equal to every claim', () {
      expect(
        linkFingerprintsMatch(observed: 'ab', claimed: 'AB', advertised: 'ab'),
        isTrue,
      );
      expect(linkFingerprintsMatch(observed: null, claimed: 'ab'), isFalse);
      expect(linkFingerprintsMatch(observed: 'ab', claimed: 'cd'), isFalse);
      expect(
        linkFingerprintsMatch(observed: 'ab', claimed: 'ab', advertised: 'cd'),
        isFalse,
      );
    });

    test('server addresses accept hosts and refuse URLs', () {
      expect(
        linkServerAddress('192.168.1.20', 47710).toString(),
        'https://192.168.1.20:47710',
      );
      expect(
        linkServerAddress('fe80::2', 47710).toString(),
        'https://[fe80::2]:47710',
      );
      expect(
        linkServerAddress('[2001:db8::1]', 1).toString(),
        'https://[2001:db8::1]:1',
      );
      expect(linkServerAddress('', 47710), isNull);
      expect(linkServerAddress('host/path', 47710), isNull);
      expect(linkServerAddress('host:1', 47710), isNull);
      expect(linkServerAddress('host', 0), isNull);
      expect(linkServerAddress('host', 70000), isNull);
    });
  });
}
