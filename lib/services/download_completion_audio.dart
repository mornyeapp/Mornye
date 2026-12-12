import 'package:mornye/models/download_result.dart';
import 'package:mornye/utils/audio_format_utils.dart';
import 'package:mornye/utils/file_access.dart';
import 'package:mornye/utils/int_utils.dart';

/// Only trust lengths from the container or frame counts. A bitrate estimate
/// for variable-rate audio can differ substantially from the actual runtime.
int? measuredAudioDuration(Map<String, dynamic>? metadata) {
  if (metadata == null ||
      metadata['error'] != null ||
      metadata['duration_estimated'] == true ||
      metadata['isVideo'] == true) {
    return null;
  }
  return readPositiveInt(metadata['duration']);
}

class DownloadDurationMismatch implements Exception {
  const DownloadDurationMismatch(this.expected, this.actual);

  final int expected;
  final int actual;

  @override
  String toString() =>
      'Audio duration mismatch: expected ${expected}s, received ${actual}s';
}

void checkDownloadDuration(int expected, Map<String, dynamic>? metadata) {
  final measured = measuredAudioDuration(metadata);
  if (expected > 0 && measured != null && (expected - measured).abs() > 10) {
    throw DownloadDurationMismatch(expected, measured);
  }
}

typedef DownloadCompletionAudio = ({
  String quality,
  int? bitDepth,
  int? sampleRate,
  int? bitrate,
  String? format,
  Map<String, dynamic>? metadata,
});

/// Resolves the audio actually written, reusing metadata read before SAF
/// publication. Failed probes retain the backend values and cached metadata.
Future<DownloadCompletionAudio> resolveDownloadCompletionAudio({
  required Map<String, dynamic> result,
  required String filePath,
  String? fileName,
  required String quality,
  Map<String, dynamic>? metadata,
  required Future<Map<String, dynamic>> Function(String) readMetadata,
  required void Function(String) debug,
}) async {
  final download = DownloadResult.fromMap(result);
  var bitDepth = download.actualBitDepth;
  var sampleRate = download.actualSampleRate;
  var format =
      normalizeAudioFormatValue(download.reportedFormat) ??
      normalizeAudioFormatValue(audioFormatForPath(filePath));
  var bitrate = download.bitrateKbps;
  final lowerPath = filePath.toLowerCase();
  if (isContentUri(filePath) ||
      const [
        '.flac',
        '.m4a',
        '.mp4',
        '.aac',
        '.mp3',
        '.opus',
        '.ogg',
        '.wav',
        '.aif',
        '.aiff',
        '.aifc',
      ].any(lowerPath.endsWith)) {
    try {
      final probed = metadata != null && metadata['error'] == null
          ? metadata
          : await readMetadata(filePath);
      if (probed['error'] == null) {
        metadata = probed;
        bitDepth = readPositiveInt(probed['bit_depth']) ?? bitDepth;
        sampleRate = readPositiveInt(probed['sample_rate']) ?? sampleRate;
        format =
            normalizeAudioFormatValue(
              probed['audio_codec']?.toString() ?? probed['format']?.toString(),
            ) ??
            format;
        bitrate =
            readPositiveBitrateKbps(probed['bitrate'] ?? probed['bit_rate']) ??
            bitrate;
        quality =
            resolveDisplayQuality(
              filePath: filePath,
              fileName: fileName,
              detectedFormat: format,
              bitDepth: bitDepth,
              sampleRate: sampleRate,
              bitrateKbps: bitrate,
              storedQuality: quality,
            ) ??
            quality;
      }
    } catch (error) {
      debug('Final audio metadata probe failed for $filePath: $error');
    }
  }

  final isLossy =
      isLossyAudioFormat(format) ||
      lowerPath.endsWith('.mp3') ||
      lowerPath.endsWith('.opus') ||
      lowerPath.endsWith('.ogg');
  return (
    quality: quality,
    bitDepth: isLossy ? null : bitDepth,
    sampleRate: isLossy ? null : sampleRate,
    bitrate: bitrate,
    format: format,
    metadata: metadata,
  );
}
