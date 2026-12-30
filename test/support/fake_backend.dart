import 'dart:async';
import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/services/backend/native_backend_transport.dart';
import 'package:mornye/services/backend/rust_ffi_backend.dart';

typedef BackendAnswer =
    Future<Object?> Function(String method, Map<Object?, Object?> arguments);

/// Answers the native backend of a phone and of a computer alike.
void answerBackend(WidgetTester tester, BackendAnswer answer) {
  const channel = MethodChannel('com.zarz.mornye/backend');
  final messenger = tester.binding.defaultBinaryMessenger;
  messenger.setMockMethodCallHandler(channel, (call) async {
    final value = await answer(
      call.method,
      call.arguments is Map ? call.arguments as Map : const {},
    );
    return value is Map || value is List ? jsonEncode(value) : value;
  });
  RustFfiBackend.debugShared = RustFfiBackend(
    openTransport: () => _ComputerBackend(answer),
    loadConfig: () async => const DesktopBackendConfig(
      appSupportDir: '/support',
      documentsDir: '/documents',
      tempDir: '/tmp',
    ),
  );
  addTearDown(() {
    RustFfiBackend.debugShared = null;
    messenger.setMockMethodCallHandler(channel, null);
  });
}

/// A computer's backend with the answers of a phone's.
class _ComputerBackend implements NativeBackendTransport {
  _ComputerBackend(this._answer);

  final BackendAnswer _answer;
  late NativeMessageListener _listener;

  @override
  void init(Uint8List configJson, NativeMessageListener listener) =>
      _listener = listener;

  @override
  void call(int id, String method, Uint8List argsJson, Uint8List? bytes) {
    final raw = jsonDecode(utf8.decode(argsJson));
    // A phone is sent the request of a re-enrich as text.
    final arguments = raw is Map && method != 'reEnrichFile'
        ? raw
        : {'request_json': raw is String ? raw : jsonEncode(raw)};
    unawaited(
      _answer(
        method,
        raw is Map && raw.containsKey('request_json') ? raw : arguments,
      ).then(
        (value) => _listener(
          id,
          NativeMessageKind.result,
          utf8.encode(jsonEncode(value)),
        ),
      ),
    );
  }

  @override
  void subscribe(int kind) {}

  @override
  void unsubscribe(int kind) {}
}
