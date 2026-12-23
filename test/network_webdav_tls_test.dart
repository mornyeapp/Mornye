import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/services/network_certificate.dart';
import 'package:mornye/services/network_storage_error.dart';
import 'package:mornye/services/network_storage_service.dart';

/// Makes the platform's own trust accept the fixture, as it would accept any
/// certificate of a public authority. A context without roots keeps its own.
class _PlatformTrust extends HttpOverrides {
  @override
  HttpClient createHttpClient(SecurityContext? context) => context != null
      ? super.createHttpClient(context)
      : _TrustingClient(
          super.createHttpClient(null)
            ..badCertificateCallback = (_, _, _) => true,
        );
}

/// A certificate the platform trusts never reaches the callback.
class _TrustingClient implements HttpClient {
  _TrustingClient(this._inner);

  final HttpClient _inner;

  @override
  set badCertificateCallback(
    bool Function(X509Certificate, String, int)? callback,
  ) {}

  @override
  set connectionTimeout(Duration? value) => _inner.connectionTimeout = value;

  @override
  set idleTimeout(Duration value) => _inner.idleTimeout = value;

  @override
  set autoUncompress(bool value) => _inner.autoUncompress = value;

  @override
  set maxConnectionsPerHost(int? value) => _inner.maxConnectionsPerHost = value;

  @override
  Future<HttpClientRequest> openUrl(String method, Uri url) =>
      _inner.openUrl(method, url);

  @override
  void close({bool force = false}) => _inner.close(force: force);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  test('a paired connection refuses a publicly trusted certificate', () async {
    const fixture = 'test/fixtures/link_public_tls';
    HttpOverrides.global = _PlatformTrust();
    addTearDown(() => HttpOverrides.global = null);
    final server = await HttpServer.bindSecure(
      InternetAddress.loopbackIPv4,
      0,
      SecurityContext()
        ..useCertificateChain('$fixture/cert.pem')
        ..usePrivateKey('$fixture/key.pem'),
    );
    addTearDown(() => server.close(force: true));
    final keys = <String?>[];
    server.listen((request) async {
      keys.add(request.uri.queryParameters['apiKey']);
      request.response.write(
        jsonEncode({
          'subsonic-response': {'status': 'ok', 'version': '1.16.1'},
        }),
      );
      await request.response.close();
    }, onError: (Object _) {}); // Expected refusals during the handshake.
    final service = NetworkStorageService(
      read: () async => null,
      write: (_) async {},
    );
    addTearDown(service.dispose);
    NetworkConnection connection(String pin, {required bool only}) =>
        NetworkConnection(
          id: 'fixture',
          name: 'Example',
          protocol: NetworkProtocol.subsonic,
          address: 'https://127.0.0.1:${server.port}',
          subsonicAuth: SubsonicAuth.apiKey,
          apiKey: 'example-key',
          trustedCertificateSha256: pin,
          onlyTrustedCertificate: only,
        );
    final pem = await File('$fixture/cert.pem').readAsString();
    final own = sha256
        .convert(
          base64Decode(
            pem.split('\n').where((line) => !line.startsWith('-')).join(),
          ),
        )
        .toString();
    final other = '0' * 64;

    final paired = connection(other, only: true);
    expect(
      NetworkConnection.fromJson(paired.toJson()).onlyTrustedCertificate,
      isTrue,
    );
    await expectLater(
      service.verify(paired),
      throwsA(isA<NetworkCertificateException>()),
    );
    expect(keys, isEmpty, reason: 'the key never leaves the device');

    await service.verify(connection(own, only: true));
    // Other servers keep accepting what the platform trusts.
    await service.verify(connection(other, only: false));
    expect(keys.toSet(), {'example-key'});
  });

  TestWidgetsFlutterBinding.ensureInitialized();
  // The native listing fallback needs a binding while TLS must use real I/O.
  HttpOverrides.global = null;

  test(
    'self-signed WebDAV requires explicit trust for listing and streaming',
    () async {
      final context = SecurityContext()
        ..useCertificateChain('test/fixtures/network_tls/cert.pem')
        ..usePrivateKey('test/fixtures/network_tls/key.pem');
      final server = await HttpServer.bindSecure(
        InternetAddress.loopbackIPv4,
        0,
        context,
      );
      addTearDown(() => server.close(force: true));
      final requests = <String>[];
      server.listen((request) async {
        requests.add(request.method);
        expect(
          request.headers.value('authorization'),
          'Basic ${base64Encode(utf8.encode('test:secret'))}',
        );
        if (request.uri.path == '/music') {
          request.response.statusCode = 301;
          request.response.headers.set('location', '/music/');
        } else if (request.method == 'PROPFIND') {
          expect(request.headers.value('depth'), '1');
          expect(await utf8.decoder.bind(request).join(), contains('propfind'));
          request.response.statusCode = 207;
          request.response.write('''<d:multistatus xmlns:d="DAV:">
          <d:response><d:href>http://192.168.1.20:5005/music/A%20B.flac</d:href><d:propstat>
          <d:prop><d:getcontentlength>4</d:getcontentlength></d:prop>
          <d:status>HTTP/1.1 200 OK</d:status></d:propstat></d:response>
          <d:response><d:href>http://192.168.1.20:5005/music/</d:href><d:propstat>
          <d:prop><d:resourcetype><d:collection/></d:resourcetype></d:prop>
          <d:status>HTTP/1.1 200 OK</d:status></d:propstat></d:response>
          </d:multistatus>''');
        } else {
          expect(request.headers.value('range'), 'bytes=1-2');
          request.response.statusCode = 206;
          request.response.headers.set('content-range', 'bytes 1-2/4');
          request.response.contentLength = 2;
          request.response.add([1, 2]);
        }
        await request.response.close();
      }, onError: (Object _) {}); // Expected TLS rejection before approval.
      String? stored;
      final service = NetworkStorageService(
        read: () async => stored,
        write: (value) async => stored = value,
      );
      addTearDown(service.dispose);
      NetworkConnection connection([String? fingerprint]) => NetworkConnection(
        id: 'fixture',
        name: 'NAS',
        protocol: NetworkProtocol.webdav,
        address: 'https://127.0.0.1:${server.port}/music',
        username: 'test',
        password: 'secret',
        trustedCertificateSha256: fingerprint,
      );
      NetworkCertificateException? rejected;
      try {
        await service.list(connection());
        fail('An untrusted certificate must be rejected');
      } on NetworkCertificateException catch (error) {
        rejected = error;
        expect(
          classifyNetworkStorageError(error),
          NetworkStorageError.certificate,
        );
        expect(error.origin, 'https://127.0.0.1:${server.port}');
        expect(error.fingerprint.length, 64);
      }
      expect(
        requests,
        isEmpty,
      ); // Credentials have not reached the untrusted server.
      final trusted = connection(rejected.fingerprint);
      expect((await service.list(trusted)).single.path, 'A B.flac');
      await service.save(trusted);
      final restored = NetworkStorageService(
        read: () async => stored,
        write: (_) async {},
      );
      addTearDown(restored.dispose);
      expect(
        (await restored.connection('fixture')).trustedCertificateSha256,
        rejected.fingerprint,
      );
      final url = await restored.resolve(
        NetworkStorageService.source('fixture', 'A B.flac'),
        playback: true,
      );
      final client = HttpClient();
      addTearDown(() => client.close(force: true));
      final request = await client.getUrl(Uri.parse(url));
      request.headers.set('range', 'bytes=1-2');
      final response = await request.close();
      expect(response.statusCode, 206);
      expect(await response.expand((chunk) => chunk).toList(), [1, 2]);
      await expectLater(
        service.list(connection()),
        throwsA(isA<NetworkCertificateException>()),
      );
      await expectLater(
        service.list(connection('0' * 64)),
        throwsA(isA<NetworkCertificateException>()),
      );
    },
  );
}
