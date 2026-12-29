import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import '../scripts/filter_native_assets.dart' as filter;

void main() {
  const codec = StandardMessageCodec();
  Uint8List encode(Object value) =>
      Uint8List.sublistView(codec.encodeMessage(value)!);

  for (final platform in ['android', 'ios', 'desktop']) {
    test('staged $platform assets match the filtered manifest', () {
      final temp = Directory.systemTemp.createTempSync('asset filter ');
      addTearDown(() => temp.deleteSync(recursive: true));
      final root = Directory.fromUri(temp.uri.resolve('flutter_assets/'))
        ..createSync();
      File asset(String path) => File.fromUri(root.uri.resolve(path));
      const model = 'packages/whisper_ggml_plus/assets/models/';
      const web = 'packages/media_kit/assets/web/hls1.4.10.js';
      const notices =
          'packages/flutter_local_notifications_web/web/notifications_service_worker.js';
      const vad = '${model}ggml-silero-v6.2.0.bin';
      const required = '${model}recognizer.bin';
      const android = 'assets/licenses/oboe.txt';
      const shared = 'assets/licenses/ffmpeg.txt';
      const keys = [web, notices, vad, required, android, shared];
      for (final key in keys) {
        asset(key)
          ..createSync(recursive: true)
          ..writeAsStringSync(key);
      }
      final manifest = asset('AssetManifest.bin');
      manifest.writeAsBytesSync(
        encode({
          for (final key in keys)
            key: [
              {'asset': key},
            ],
        }),
      );
      final args = [platform, root.path];
      filter.main(args);
      final once = manifest.readAsBytesSync();
      filter.main(args);
      expect(manifest.readAsBytesSync(), once);
      final kept = {required, shared, if (platform == 'android') android};
      expect(
        keys.where((key) => asset(key).existsSync()),
        unorderedEquals(kept),
      );
      final decoded = codec.decodeMessage(ByteData.sublistView(once)) as Map;
      expect(decoded.keys, unorderedEquals(kept));
      expect(asset(required).readAsStringSync(), required);
      expect(() => filter.main(['web', root.path]), throwsArgumentError);
      expect(() => filter.main([platform, temp.path]), throwsArgumentError);
    });
  }

  group(
    'staged links',
    () {
      const web = 'packages/record_web/assets/js/record.worklet.js';
      const license = 'assets/licenses/usb.txt';
      final original = encode({
        web: [
          {'asset': web},
        ],
        license: [
          {'asset': license},
        ],
      });
      late Directory temp;
      late Directory root;
      late File manifest;

      setUp(() {
        temp = Directory.systemTemp.createTempSync('linked assets ');
        addTearDown(() => temp.deleteSync(recursive: true));
        root = Directory('${temp.path}/flutter_assets')..createSync();
        manifest = File('${root.path}/AssetManifest.bin')
          ..writeAsBytesSync(original);
      });

      test('a linked staging root is rejected even with trailing slashes', () {
        final source = root.renameSync('${temp.path}/source');
        final link = Link(root.path)..createSync(source.path);
        for (final suffix in ['', '/', '//']) {
          expect(
            () => filter.main(['desktop', '${link.path}$suffix']),
            throwsArgumentError,
          );
        }
        expect(manifest.readAsBytesSync(), original);
      });

      for (final (folder, linked, local) in [
        ('packages', web, license),
        ('packages/record_web/assets', web, license),
        ('assets/licenses', license, web),
      ]) {
        test('rejects a linked $folder before changing any asset', () {
          final source = Directory('${temp.path}/source')..createSync();
          final outside = File(
            '${source.path}/${linked.substring(folder.length + 1)}',
          )..createSync(recursive: true);
          Link('${root.path}/$folder').createSync(source.path, recursive: true);
          final other = File('${root.path}/$local')
            ..createSync(recursive: true);
          expect(
            () => filter.main(['desktop', root.path]),
            throwsArgumentError,
          );
          expect(outside.existsSync(), isTrue);
          expect(other.existsSync(), isTrue);
          expect(manifest.readAsBytesSync(), original);
        });
      }

      test('relative file links leave the Flutter build input intact', () {
        final source = manifest.renameSync('${temp.path}/original.bin');
        Link(manifest.path).createSync('../original.bin');
        final target = File('${temp.path}/usb.txt')
          ..writeAsStringSync('notice');
        final removed = Link('${root.path}/$license')
          ..createSync('../../../usb.txt', recursive: true);
        // A macOS framework reaches the real staging root via Resources.
        final resources = Link('${temp.path}/Resources')..createSync('.');
        filter.main(['desktop', '${resources.path}/flutter_assets/']);
        expect(source.readAsBytesSync(), original);
        expect(FileSystemEntity.isLinkSync(manifest.path), isFalse);
        expect(manifest.readAsBytesSync(), encode(<String, Object>{}));
        expect(removed.existsSync(), isFalse);
        expect(target.readAsStringSync(), 'notice');
      });
    },
    skip: Platform.isWindows ? 'Creating links requires Developer Mode' : null,
  );

  test('the filter keeps Flutter keys, variants and pixel ratios', () {
    const base = {'asset': 'icon.png'};
    const large = {'asset': '2.0x/icon.png', 'dpr': 2.0};
    const unused = {'asset': 'packages/web/extra.js'};
    final source = encode({
      'icon.png': [base, large],
      'alias': [unused, large],
      'packages/web/extra.js': [unused],
      'web-only': [unused],
    });
    final filtered = filter.filterAssetManifest(source, {
      'packages/web/extra.js',
      'not-in-this-version.bin',
    });
    expect(codec.decodeMessage(ByteData.sublistView(filtered)), {
      'icon.png': [base, large],
      'alias': [large],
    });
    expect(filter.filterAssetManifest(filtered, {'already-gone'}), filtered);
  });

  test(
    'unknown manifest layouts fail the build instead of dropping assets',
    () {
      for (final value in [
        ['asset'],
        {'key': 1},
        {1: <Object>[]},
        {
          'key': ['unused'],
        },
        {
          'key': [<String, Object>{}],
        },
        {
          'key': [
            {'asset': 'image.png', 'dpr': 'two'},
          ],
        },
      ]) {
        expect(
          () => filter.filterAssetManifest(encode(value), {'unused'}),
          throwsFormatException,
        );
      }
    },
  );
}
