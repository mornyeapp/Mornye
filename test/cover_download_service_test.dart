import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/models/settings.dart';
import 'package:mornye/services/cover_download_service.dart';

void main() {
  test('detects common cover formats from file headers', () async {
    final directory = await Directory.systemTemp.createTemp('cover_format_');
    addTearDown(() async {
      if (await directory.exists()) await directory.delete(recursive: true);
    });

    final png = File(
      '${directory.path}/png',
    )..writeAsBytesSync(const [0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a]);
    final webp = File('${directory.path}/webp')
      ..writeAsBytesSync(const [
        0x52,
        0x49,
        0x46,
        0x46,
        0,
        0,
        0,
        0,
        0x57,
        0x45,
        0x42,
        0x50,
      ]);
    final jpeg = File('${directory.path}/jpeg')
      ..writeAsBytesSync(const [0xff, 0xd8, 0xff, 0xe0]);

    expect(await CoverDownloadService.detectCoverFileFormat(png), (
      extension: 'png',
      mimeType: 'image/png',
    ));
    expect(await CoverDownloadService.detectCoverFileFormat(webp), (
      extension: 'webp',
      mimeType: 'image/webp',
    ));
    expect(await CoverDownloadService.detectCoverFileFormat(jpeg), (
      extension: 'jpg',
      mimeType: 'image/jpeg',
    ));
  });

  test('saves a cover on this device beside downloaded covers', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    const channel = MethodChannel('com.zarz.mornye/backend');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(
      channel,
      (call) async => call.method == 'sanitizeFilename'
          ? (call.arguments as Map)['filename']
          : null,
    );
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    final directory = await Directory.systemTemp.createTemp('cover_local_');
    addTearDown(() async {
      if (await directory.exists()) await directory.delete(recursive: true);
    });
    final source = File(
      '${directory.path}/embedded.image',
    )..writeAsBytesSync(const [0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a]);
    final output = Directory('${directory.path}/out');

    final saved = await CoverDownloadService.saveCoverFile(
      path: source.path,
      baseName: 'Artist - Album',
      settings: AppSettings(downloadDirectory: output.path),
    );

    expect(saved.fileName, 'Artist - Album_cover.png');
    expect(
      File('${output.path}/Artist - Album_cover.png').readAsBytesSync(),
      source.readAsBytesSync(),
    );
    await expectLater(
      CoverDownloadService.saveCoverFile(
        path: '${directory.path}/missing.jpg',
        baseName: 'Artist - Album',
        settings: AppSettings(downloadDirectory: output.path),
      ),
      throwsA(isA<FileSystemException>()),
    );
  });

  test('builds a collision-free file path', () async {
    final directory = await Directory.systemTemp.createTemp('cover_name_');
    addTearDown(() async {
      if (await directory.exists()) await directory.delete(recursive: true);
    });

    File('${directory.path}/Album_cover.jpg').writeAsStringSync('one');
    File('${directory.path}/Album_cover (2).jpg').writeAsStringSync('two');

    final result = await CoverDownloadService.uniqueFilePath(
      directory.path,
      'Album_cover.jpg',
    );

    expect(result, endsWith('Album_cover (3).jpg'));
  });
}
