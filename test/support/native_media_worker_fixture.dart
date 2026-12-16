import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart' show compute;
import 'package:mornye/services/audio_analysis_jobs.dart';
import 'package:mornye/services/custom_font_service.dart';
import 'package:mornye/services/music_haptics.dart';
import 'package:mornye/services/platform_bridge.dart';

Future<File> createHapticsFixture(Directory root, int seconds) {
  final samples = seconds * musicHapticsSampleRate;
  final data = ByteData(samples * 2 + 1);
  for (var i = 0; i < samples; i++) {
    final beat = i % 2000;
    final bass = beat < 480 ? (480 - beat) * (i % 80 < 40 ? 48 : -48) : 0;
    final treble = beat >= 960 && beat < 1120 ? (i.isEven ? 9000 : -9000) : 0;
    data.setInt16(i * 2, bass + treble, Endian.little);
  }
  // Include an incomplete final sample, as in a truncated decoder output.
  return File(
    '${root.path}/haptics-$seconds.pcm',
  ).writeAsBytes(data.buffer.asUint8List());
}

Map<String, Object> hapticFields(HapticTrack track) => {
  'times': track.times,
  'intensity': track.intensity,
  'sharpness': track.sharpness,
  'scores': track.scores!,
};

Future<Map<String, Object>> dartHapticFields(File pcm) async =>
    hapticFields(await compute(analyzeHapticPcm, await pcm.readAsBytes()));

/// Supplies decoded PCM in place of FFmpeg and exercises the player service,
/// including candidate validation, cache publication and temporary file cleanup.
Future<HapticTrack?> analyzePreparedHaptics(File pcm) async {
  final analyzer = MusicHapticsAnalyzer(
    temporaryDirectory: () async => pcm.parent,
    jobs: AudioAnalysisJobs<bool>(
      start: (arguments) async {
        await pcm.copy(arguments.last);
        return (id: 1, completed: Future.value(true));
      },
      cancel: (_) async {},
    ),
  );
  try {
    return await analyzer.analyze(pcm.path);
  } finally {
    analyzer.dispose();
  }
}

Future<String> dartFontId(Uint8List bytes) => Isolate.run(() {
  CustomFontService.validate(bytes);
  return sha256.convert(bytes).toString();
});

/// The pre-migration restore reads and verifies the same bytes in one isolate.
Future<String?> restoreFontInDart(Directory root, String id) async {
  final path = '${root.path}/$id.font';
  final verified = await Isolate.run(() async {
    final file = File(path);
    if (await file.length() > CustomFontService.maxBytes) return null;
    final bytes = await file.readAsBytes();
    CustomFontService.validate(bytes);
    return sha256.convert(bytes).toString() == id ? bytes : null;
  });
  return verified == null ? null : 'ImportedFont_$id';
}

Future<String> nativeFontId(Uint8List bytes) async {
  final result = await PlatformBridge.runNativeDataJob({
    'operation': 'validate_custom_font',
  }, bytes: bytes);
  return result['sha256'] as String;
}
