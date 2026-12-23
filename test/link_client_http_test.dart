import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/services/link/client/link_client_http.dart';

class _OpeningClient implements HttpClient {
  final opening = Completer<HttpClientRequest>();

  @override
  Future<HttpClientRequest> openUrl(String method, Uri url) => opening.future;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _LateRequest implements HttpClientRequest {
  bool aborted = false;

  @override
  void abort([Object? exception, StackTrace? stackTrace]) => aborted = true;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  test('a server proves the certificate it was paired with', () async {
    final server = await HttpServer.bindSecure(
      InternetAddress.loopbackIPv4,
      0,
      SecurityContext()
        ..useCertificateChain('test/fixtures/network_tls/cert.pem')
        ..usePrivateKey('test/fixtures/network_tls/key.pem'),
    );
    addTearDown(() => server.close(force: true));
    server.listen((_) {}, onError: (Object _) {});
    final address = 'https://127.0.0.1:${server.port}';
    final pem = await File('test/fixtures/network_tls/cert.pem').readAsString();
    final own = sha256
        .convert(
          base64Decode(
            pem.split('\n').where((line) => !line.startsWith('-')).join(),
          ),
        )
        .toString();
    expect(await linkHoldsCertificate(address, own), isTrue);
    expect(await linkHoldsCertificate(address, 'aa' * 32), isFalse);
    await server.close(force: true);
    expect(await linkHoldsCertificate(address, own), isFalse);
  });

  test('only a refused certificate reads as a changed certificate', () {
    String code(Object error) => linkTransportException(error).code;

    expect(
      code(
        const HandshakeException(
          'Handshake error in client',
          OSError(
            'CERTIFICATE_VERIFY_FAILED: application verification failure',
          ),
        ),
      ),
      LinkClientErrors.certificate,
    );
    expect(
      code(const CertificateException('Bad certificate')),
      LinkClientErrors.certificate,
    );
    // A host that stops while answering presents no certificate at all.
    expect(
      code(const HandshakeException('Connection terminated during handshake')),
      LinkClientErrors.unavailable,
    );
  });

  for (final upload in [false, true]) {
    test(
      '${upload ? 'upload' : 'JSON'} aborts a request opened after timeout',
      () async {
        final directory = await Directory.systemTemp.createTemp('link-http-');
        addTearDown(() => directory.delete(recursive: true));
        final file = await File(
          '${directory.path}/song.flac',
        ).writeAsBytes([1]);
        final client = _OpeningClient();
        final uri = Uri.parse('https://example.test/mornye/v1/files/song.flac');
        const timeout = Duration(milliseconds: 10);
        final sending = upload
            ? linkHttpUpload(client, uri, file, timeout: timeout)
            : linkHttpSend(client, 'GET', uri, timeout: timeout);

        await expectLater(sending, throwsA(isA<TimeoutException>()));
        final request = _LateRequest();
        client.opening.complete(request);
        await pumpEventQueue();
        expect(request.aborted, isTrue);
      },
    );
  }
}
