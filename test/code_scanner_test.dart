import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/services/code_scanner.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('com.zarz.mornye/scanner');
  const scanner = CodeScanner();
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  void answer(Future<Object?> Function(MethodCall call) handler) {
    messenger.setMockMethodCallHandler(channel, handler);
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
  }

  Future<String?> scan() => scanner.scan(hint: 'Point here', close: 'Close');

  test('answers the text of the code, or null when closed', () async {
    String? text = 'a code';
    final calls = <MethodCall>[];
    answer((call) async {
      calls.add(call);
      return call.method == 'available' ? true : text;
    });
    expect(await scanner.isAvailable(), isTrue);
    expect(await scan(), 'a code');
    text = null;
    expect(await scan(), isNull);
    expect(calls.map((call) => call.method), ['available', 'scan', 'scan']);
    expect(calls.last.arguments, {'hint': 'Point here', 'close': 'Close'});
  });

  test('tells a refused camera from other failures', () async {
    for (final (code, expected) in [
      ('permission', CodeScannerError.permission),
      ('failed', CodeScannerError.failed),
    ]) {
      answer((_) async => throw PlatformException(code: code));
      expect(await scanner.isAvailable(), isFalse);
      await expectLater(
        scan(),
        throwsA(
          isA<CodeScannerException>().having((e) => e.error, 'error', expected),
        ),
      );
    }
  });

  test('a computer has no scanner', () async {
    expect(await scanner.isAvailable(), isFalse);
    await expectLater(scan(), throwsA(isA<CodeScannerException>()));
  });
}
