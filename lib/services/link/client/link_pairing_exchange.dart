import 'dart:convert';

import 'package:flutter/services.dart';

/// The phone's half of pairing, which runs in the Rust backend. The app only
/// carries its messages between this phone and the computer; tests fake it.
abstract interface class LinkPairingExchange {
  /// Starts pairing [deviceId] with the computer [serverId]. [fingerprint]
  /// is the certificate this phone saw itself, [method] says what [secret]
  /// is (`pin`). The answer's `message` goes into `pair/start`.
  Future<({String id, String message})> start({
    required String method,
    required String secret,
    required String deviceId,
    required String serverId,
    required String fingerprint,
  });

  /// The confirmation for `pair/finish`, from the [message] that
  /// `pair/start` answered.
  Future<String> confirm(String id, String message);

  /// Whether the [confirm] that `pair/finish` answered proves the computer
  /// knows the secret and holds the certificate this phone saw.
  Future<bool> verify(String id, String confirm);
}

/// [LinkPairingExchange] over the phone's Link channel, whose arguments and
/// replies are JSON text.
class ChannelLinkPairingExchange implements LinkPairingExchange {
  const ChannelLinkPairingExchange([
    this._channel = const MethodChannel('com.zarz.mornye/link'),
  ]);

  final MethodChannel _channel;

  Future<Map<String, dynamic>> _call(
    String method,
    Map<String, Object?> args,
  ) async {
    final reply = await _channel.invokeMethod<String>(method, jsonEncode(args));
    final json = reply == null ? null : jsonDecode(reply);
    return json is Map<String, dynamic> ? json : const {};
  }

  static String _text(Map<String, dynamic> json, String key) {
    final value = json[key];
    if (value is String && value.isNotEmpty) return value;
    throw FormatException('The pairing reply has no $key');
  }

  @override
  Future<({String id, String message})> start({
    required String method,
    required String secret,
    required String deviceId,
    required String serverId,
    required String fingerprint,
  }) async {
    final reply = await _call('linkPairStart', {
      'method': method,
      'secret': secret,
      'deviceId': deviceId,
      'serverId': serverId,
      'fingerprint': fingerprint,
    });
    return (id: _text(reply, 'exchange'), message: _text(reply, 'message'));
  }

  @override
  Future<String> confirm(String id, String message) async => _text(
    await _call('linkPairConfirm', {'exchange': id, 'message': message}),
    'confirm',
  );

  @override
  Future<bool> verify(String id, String confirm) async =>
      (await _call('linkPairVerify', {
        'exchange': id,
        'confirm': confirm,
      }))['verified'] ==
      true;
}
