import 'dart:io';

import 'package:mornye/services/ffmpeg_models.dart';
import 'package:mornye/services/ffmpeg_probe.dart';
import 'package:mornye/services/ffmpeg_support.dart';
import 'package:mornye/services/link/link_protocol.dart';
import 'package:mornye/utils/file_access.dart';
import 'package:mornye/utils/logger.dart';

final _log = AppLogger('LinkUploadTranscode');

/// A smaller copy of a song made for an upload, in a temporary file the
/// uploader deletes once it is sent.
typedef LinkUploadCopy = ({File file, String extension});

/// Makes the smaller copies the phone sends when the listener chose
/// compressed uploads.
abstract interface class LinkUploadTranscoder {
  /// A smaller copy of [source], whose lowercase extension is [extension],
  /// or null to send [source] as it is: it is already lossy, or it cannot
  /// be converted.
  Future<LinkUploadCopy?> convert(File source, String extension);
}

/// Copies are AAC in MP4 with the index first, which every computer player
/// Mornye uses can start early (AVFoundation plays no Opus in Ogg).
const linkUploadCopyBitrate = '256k';

/// Formats always lossless.
const _lossless = {'flac', 'wav', 'aif', 'aiff'};

/// Containers that hold lossy or lossless audio, told apart by codec. An
/// `.mp4` song is left out: its copy would take its name.
const _mixed = {'m4a', 'ogg', 'oga'};

/// Whether a song with [extension] and [codec] is lossless, so worth
/// converting: a lossy one would only lose more and shrink little.
bool linkUploadIsLossless(String extension, String? codec) =>
    _lossless.contains(extension) ||
    (_mixed.contains(extension) &&
        const {'alac', 'flac'}.contains(codec?.toLowerCase()));

/// The sample rate to resample to, or null to keep [sampleRate]: the AAC
/// encoder takes at most 96 kHz, and more than 48 kHz only adds bytes.
int? linkUploadSampleRate(int? sampleRate) {
  if (sampleRate == null || sampleRate <= 48000) return null;
  return sampleRate % 44100 == 0 ? 44100 : 48000;
}

/// The FFmpeg arguments that convert [input] to [output], with its tags
/// and, with [cover], its embedded artwork.
List<String> linkUploadArguments(
  String input,
  String output, {
  int? sampleRate,
  bool cover = true,
}) => [
  '-v',
  'error',
  '-hide_banner',
  '-i',
  input,
  '-map',
  '0:a:0',
  if (cover) ...[
    '-map',
    '0:v?',
    '-c:v',
    'copy',
    '-disposition:v',
    'attached_pic',
  ],
  '-map_metadata',
  '0',
  '-c:a',
  'aac',
  '-b:a',
  linkUploadCopyBitrate,
  if (linkUploadSampleRate(sampleRate) case final rate?) ...['-ar', '$rate'],
  '-movflags',
  '+faststart',
  '-f',
  'mp4',
  output,
  '-y',
];

/// Converts with the FFmpeg the app ships: FFmpegKit on Android and iOS,
/// the bundled `ffmpeg` executable on the desktop.
class FFmpegLinkUploadTranscoder implements LinkUploadTranscoder {
  FFmpegLinkUploadTranscoder({
    Future<PrimaryAudioProperties> Function(String path)? probe,
    Future<FFmpegResult> Function(List<String> arguments)? run,
    Directory? temporary,
  }) : _probe = probe ?? FFmpegProbe.audioProperties,
       _run = run ?? FFmpegExecution.arguments,
       _temporary = temporary;

  final Future<PrimaryAudioProperties> Function(String path) _probe;
  final Future<FFmpegResult> Function(List<String> arguments) _run;
  final Directory? _temporary;
  static int _count = 0;

  @override
  Future<LinkUploadCopy?> convert(File source, String extension) async {
    if (!_lossless.contains(extension) && !_mixed.contains(extension)) {
      return null;
    }
    final probed = await _probe(source.path);
    if (!linkUploadIsLossless(extension, probed.codec)) return null;
    final directory = _temporary ?? Directory.systemTemp;
    final output = File(
      '${directory.path}${Platform.pathSeparator}'
      'link_upload_${DateTime.now().microsecondsSinceEpoch}_${_count++}'
      '.$linkUploadCopyExtension',
    );
    // Artwork MP4 cannot hold fails the run; the song goes without it then.
    for (final cover in const [true, false]) {
      final result = await _run(
        linkUploadArguments(
          source.path,
          output.path,
          sampleRate: probed.sampleRate,
          cover: cover,
        ),
      );
      if (result.success && await _nonEmpty(output)) {
        return (file: output, extension: linkUploadCopyExtension);
      }
      _log.w('Could not convert a song to send: ${result.output}');
    }
    await deleteFileQuietly(output);
    return null;
  }

  static Future<bool> _nonEmpty(File file) async {
    try {
      return await file.length() > 0;
    } on FileSystemException {
      return false;
    }
  }
}
