import 'dart:math' as math;

import 'package:mornye/models/unified_library_item.dart';
import 'package:mornye/utils/audio_conversion_utils.dart';

/// A file about to be converted, as far as its size after it goes.
class ConversionSource {
  const ConversionSource({
    required this.format,
    required this.bytes,
    required this.seconds,
    this.bitDepth,
    this.sampleRate,
  });

  /// Null for a song whose length or bitrate the Library does not know.
  static ConversionSource? of(UnifiedLibraryItem item) {
    final (local, history) = (item.localItem, item.historyItem);
    final seconds = local?.duration ?? history?.duration ?? 0;
    // The Library's bitrate is the file's average, lossless ones included.
    final kbps = local?.bitrate ?? history?.bitrate ?? 0;
    final format = convertibleAudioSourceFormat(
      storedFormat: local?.format ?? history?.format,
      filePath: item.filePath,
      fileName: history?.safFileName,
    );
    if (seconds <= 0 || kbps <= 0 || format == null) return null;
    return ConversionSource(
      format: format,
      bytes: seconds * kbps * 125,
      seconds: seconds,
      bitDepth: local?.bitDepth ?? history?.bitDepth,
      sampleRate: local?.sampleRate ?? history?.sampleRate,
    );
  }

  /// All of [items], or null when one is unknown: a total without it would
  /// be wrong.
  static List<ConversionSource>? allOf(Iterable<UnifiedLibraryItem> items) {
    final sources = <ConversionSource>[];
    for (final item in items) {
      final source = of(item);
      if (source == null) return null;
      sources.add(source);
    }
    return sources.isEmpty ? null : sources;
  }

  final String format;
  final int bytes;
  final int seconds;
  final int? bitDepth;
  final int? sampleRate;

  /// What lossless compression leaves of plain samples, on average.
  static const _compressed = 0.62;

  static bool _plain(String format) => switch (format.toUpperCase()) {
    'WAV' || 'WAVE' || 'AIFF' || 'AIF' => true,
    _ => false,
  };

  /// About how large it is as [target]: at [kbps] in a lossy format, else at
  /// most [maxBitDepth] deep and [maxSampleRate] fast.
  int bytesAs(
    String target, {
    int? kbps,
    int? maxBitDepth,
    int? maxSampleRate,
  }) {
    if (!isLosslessConversionTarget(target)) {
      return seconds * (kbps ?? 256) * 125;
    }
    final depth = bitDepth ?? 16;
    final rate = sampleRate ?? 44100;
    final newDepth = math.min(maxBitDepth ?? depth, depth);
    final newRate = math.min(maxSampleRate ?? rate, rate);
    final kept = (newDepth * newRate) / (depth * rate);
    final samples = seconds * newRate * 2 * newDepth ~/ 8;
    if (!isLosslessConversionSource(format)) {
      return _plain(target) ? samples : (samples * _compressed).round();
    }
    return switch ((_plain(format), _plain(target))) {
      (true, true) || (false, false) => (bytes * kept).round(),
      (true, false) => (bytes * kept * _compressed).round(),
      (false, true) => math.max(samples, (bytes * kept).round()),
    };
  }
}
