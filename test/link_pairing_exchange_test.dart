import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/services/link/client/link_pairing_exchange.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('com.zarz.mornye/link');
  const exchange = ChannelLinkPairingExchange();
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  tearDown(() => messenger.setMockMethodCallHandler(channel, null));

  test('runs the three steps with JSON text', () async {
    final calls = <List<Object?>>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add([call.method, jsonDecode(call.arguments as String)]);
      return jsonEncode(switch (call.method) {
        'linkPairStart' => {'exchange': 'e1', 'message': 'm1'},
        'linkPairConfirm' => {'confirm': 'c1'},
        _ => {'verified': calls.length == 3},
      });
    });

    final started = await exchange.start(
      method: 'pin',
      secret: '123456',
      deviceId: 'phone-1',
      serverId: 'server-1',
      fingerprint: 'ab',
    );
    expect(started, (id: 'e1', message: 'm1'));
    expect(await exchange.confirm('e1', 'm2'), 'c1');
    expect(await exchange.verify('e1', 'c2'), isTrue);
    expect(await exchange.verify('e1', 'c2'), isFalse);
    expect(calls.take(3), [
      [
        'linkPairStart',
        {
          'method': 'pin',
          'secret': '123456',
          'deviceId': 'phone-1',
          'serverId': 'server-1',
          'fingerprint': 'ab',
        },
      ],
      [
        'linkPairConfirm',
        {'exchange': 'e1', 'message': 'm2'},
      ],
      [
        'linkPairVerify',
        {'exchange': 'e1', 'confirm': 'c2'},
      ],
    ]);
  });

  test('commits to a value and makes the code from both', () async {
    final calls = <List<Object?>>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add([call.method, jsonDecode(call.arguments as String)]);
      return jsonEncode(
        call.method == 'linkPairCommit'
            ? {'value': 'v1', 'commitment': 'c1'}
            : {'code': '012345'},
      );
    });

    expect(await exchange.commit(deviceId: 'phone-1', fingerprint: 'ab'), (
      value: 'v1',
      commitment: 'c1',
    ));
    expect(
      await exchange.code(
        deviceId: 'phone-1',
        fingerprint: 'ab',
        value: 'v1',
        hostValue: 'v2',
      ),
      '012345',
    );
    expect(calls, [
      [
        'linkPairCommit',
        {'deviceId': 'phone-1', 'fingerprint': 'ab'},
      ],
      [
        'linkPairCode',
        {
          'deviceId': 'phone-1',
          'fingerprint': 'ab',
          'value': 'v1',
          'hostValue': 'v2',
        },
      ],
    ]);
  });

  test('an empty reply is no exchange and no confirmation', () async {
    messenger.setMockMethodCallHandler(channel, (_) async => 'null');
    await expectLater(exchange.confirm('e1', 'm'), throwsFormatException);
    expect(await exchange.verify('e1', 'c'), isFalse);
  });
}
