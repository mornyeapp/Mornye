import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/services/file_export.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('com.zarz.mornye/window');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  setUp(() => debugDefaultTargetPlatformOverride = TargetPlatform.linux);
  tearDown(() {
    debugDefaultTargetPlatformOverride = null;
    messenger.setMockMethodCallHandler(channel, null);
  });

  for (final saved in [true, false]) {
    test('Linux reports the save dialog result ($saved)', () async {
      final file = File('a playlist.m3u8');
      messenger.setMockMethodCallHandler(channel, (call) async {
        expect(call.method, 'saveExportFile');
        expect(call.arguments, file.path);
        return saved;
      });
      expect(await exportGeneratedFile(file, 'Playlist'), saved);
    });
  }

  test('a Linux backup write failure reaches the calling screen', () async {
    messenger.setMockMethodCallHandler(channel, (_) async {
      throw PlatformException(code: 'copy-failed', message: 'No space');
    });
    await expectLater(
      exportGeneratedFile(File('backup.sflb'), 'Backup'),
      throwsA(isA<PlatformException>()),
    );
  });
}
