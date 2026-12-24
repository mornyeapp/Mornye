import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/services/link/desktop/link_desktop_backend.dart';
import 'package:mornye/services/link/link_pairing_code.dart';

final _fingerprint = 'ab' * 32;
final _secret = '0f' * 16;
const _serverId = '3f2b8c1e-0d5a-4f7e-9b61-2c4d5e6f7a8b';

LinkPairingCode _code({
  String? fingerprint,
  String? secret,
  String serverId = _serverId,
  int port = 47710,
  List<String> hosts = const ['192.168.18.5', 'fd00::12'],
}) => LinkPairingCode(
  fingerprint: fingerprint ?? _fingerprint,
  secret: secret ?? _secret,
  serverId: serverId,
  port: port,
  hosts: hosts,
);

void main() {
  test('what a device draws is what a phone reads', () {
    final text = _code().encode()!;
    // The characters a QR code stores in its compact mode.
    expect(text, matches(RegExp(r'^[0-9A-Z $%*+\-./:]+$')));
    final read = LinkPairingCode.parse(text)!;
    expect(read.fingerprint, _fingerprint);
    expect(read.secret, _secret);
    expect(read.serverId, _serverId);
    expect(read.port, 47710);
    expect(read.hosts, ['192.168.18.5', 'fd00::12']);
    // Some scanners add a line break.
    expect(LinkPairingCode.parse('$text\n')!.encode(), text);
  });

  test('refuses everything else', () {
    final parts = _code().encode()!.split('/');
    String changed(int index, String part) =>
        ([...parts]..[index] = part).join('/');
    for (final text in [
      '',
      'hello',
      'https://example.com/a/b/c/d/e',
      'mornye://pair/${parts.skip(1).join('/')}',
      changed(0, 'MORNYE2'),
      changed(1, 'AB' * 31),
      changed(1, 'XY' * 32),
      changed(2, '123456'),
      changed(3, ''),
      changed(3, 'A B'),
      changed(4, '0'),
      changed(4, '65536'),
      changed(4, '-1'),
      changed(5, ''),
      changed(5, 'EXAMPLE.COM'),
      changed(5, '192.168.18.5+'),
      changed(5, List.filled(7, '10.0.0.1').join('+')),
      '${parts.join('/')}/MORE',
    ]) {
      expect(LinkPairingCode.parse(text), isNull, reason: text);
    }
  });

  test('draws nothing that a phone would refuse', () {
    expect(_code(fingerprint: '').encode(), isNull);
    expect(_code(secret: '123456').encode(), isNull);
    expect(_code(hosts: const []).encode(), isNull);
    expect(_code(hosts: const ['studio.local']).encode(), isNull);
    // Capitals would come back as small letters: another device.
    expect(_code(serverId: 'Server-1').encode(), isNull);
  });

  test('the pairing window holds everything the code needs', () {
    Map<String, Object?> window({List<String>? addresses}) => {
      'pin': '123456',
      'expiresMs': 1,
      'fingerprint': _fingerprint.toUpperCase(),
      'secret': _secret,
      'serverId': _serverId,
      'addresses':
          addresses ??
          [
            for (var i = 1; i <= 7; i++) 'https://10.0.0.$i:47710',
            'https://[fd00::12]:47710',
          ],
    };
    final read = LinkPairingCode.parse(
      LinkPairingWindow.fromJson(window()).scanText!,
    )!;
    expect(read.fingerprint, _fingerprint);
    expect(read.secret, _secret);
    expect(read.serverId, _serverId);
    expect(read.port, 47710);
    expect(read.hosts, [for (var i = 1; i <= 6; i++) '10.0.0.$i']);

    final v6 = LinkPairingWindow.fromJson(
      window(addresses: ['https://[fd00::12]:47710']),
    );
    expect(LinkPairingCode.parse(v6.scanText!)!.hosts, ['fd00::12']);
    // Without a network there is nothing to scan; the PIN stays.
    expect(LinkPairingWindow.fromJson(window(addresses: [])).scanText, isNull);
  });
}
