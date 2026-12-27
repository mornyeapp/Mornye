import 'dart:io';
import 'dart:typed_data';

import 'package:standard_message_codec/standard_message_codec.dart';

// Only the named assets are unused. A package can add other files on update.
const _unused = {
  'packages/flutter_local_notifications_web/web/notifications_service_worker.js',
  'packages/media_kit/assets/web/hls1.4.10.js',
  'packages/record_web/assets/js/record.worklet.js',
  // LocalSpeechModel.request disables voice activity detection.
  'packages/whisper_ggml_plus/assets/models/ggml-silero-v6.2.0.bin',
};

// The Android-only libraries registered by main.dart.
const _androidOnly = {
  'assets/licenses/usb.txt',
  'assets/licenses/oboe.txt',
  'assets/licenses/wavpack.txt',
  'assets/licenses/flac.txt',
};

/// Prune only a staged copy, never the Flutter build input or package cache.
void main(List<String> args) {
  if (args.length != 2 ||
      !const {'android', 'ios', 'desktop'}.contains(args[0])) {
    throw ArgumentError(
      'Expected android, ios or desktop and a flutter_assets directory',
    );
  }
  final uri = Directory(args[1]).uri;
  final manifest = File.fromUri(uri.resolve('AssetManifest.bin'));
  // File.parent strips trailing separators that would follow a directory link.
  final root = manifest.parent;
  if (uri.pathSegments.where((s) => s.isNotEmpty).lastOrNull !=
          'flutter_assets' ||
      FileSystemEntity.isLinkSync(root.path)) {
    throw ArgumentError('Expected the staged flutter_assets directory');
  }
  final omitted = {..._unused, if (args[0] != 'android') ..._androidOnly};
  // Check all parents before changing anything in the staged bundle.
  final files = <File>[];
  for (final name in omitted) {
    final parts = name.split('/');
    final filename = parts.removeLast();
    var directory = root;
    for (final part in parts) {
      directory = Directory.fromUri(directory.uri.resolve(part));
      if (FileSystemEntity.isLinkSync(directory.path)) {
        throw ArgumentError('Linked asset directory ${directory.path}');
      }
    }
    files.add(File.fromUri(directory.uri.resolve(filename)));
  }
  final output = filterAssetManifest(manifest.readAsBytesSync(), omitted);
  // CMake can install individual files as links. Replace the index in place
  // so writing it never follows a link back to Flutter's build directory.
  final temp = root.createTempSync('.manifest-');
  try {
    File.fromUri(temp.uri.resolve('AssetManifest.bin'))
      ..writeAsBytesSync(output)
      ..renameSync(manifest.path);
  } finally {
    temp.deleteSync(recursive: true);
  }
  for (final file in files) {
    if (file.existsSync() || FileSystemEntity.isLinkSync(file.path)) {
      file.deleteSync();
    }
  }
}

Uint8List filterAssetManifest(Uint8List input, Set<String> omitted) {
  const codec = StandardMessageCodec();
  final source = codec.decodeMessage(ByteData.sublistView(input));
  if (source is! Map<Object?, Object?>) {
    throw const FormatException('Invalid Flutter asset manifest');
  }
  final kept = <String, List<Object?>>{};
  for (final MapEntry(:key, :value) in source.entries) {
    if (key is! String || value is! List<Object?>) {
      throw const FormatException('Unexpected Flutter asset entry');
    }
    if (omitted.contains(key)) continue;
    final variants = <Object?>[];
    for (final variant in value) {
      if (variant is! Map<Object?, Object?> ||
          variant['asset'] is! String ||
          variant['dpr'] is! double?) {
        throw const FormatException('Unexpected Flutter asset variant');
      }
      if (!omitted.contains(variant['asset'])) variants.add(variant);
    }
    if (variants.isNotEmpty || value.isEmpty) kept[key] = variants;
  }
  return Uint8List.sublistView(codec.encodeMessage(kept)!);
}
