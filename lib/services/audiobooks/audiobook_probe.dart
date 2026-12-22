import 'dart:async';
import 'dart:io';

import 'package:ffmpeg_kit_flutter_new_audio/ffmpeg_kit_config.dart';
import 'package:flutter/foundation.dart';
import 'package:mornye/models/ffmpeg_models.dart';
import 'package:mornye/services/audiobooks/audiobook_names.dart';
import 'package:mornye/services/ffmpeg_support.dart';
import 'package:mornye/services/media_chapters.dart';
import 'package:mornye/services/network_metadata_service.dart';
import 'package:mornye/services/network_storage_service.dart';
import 'package:mornye/services/platform_bridge.dart';
import 'package:mornye/utils/logger.dart';

final _log = AppLogger('AudiobookProbe');

/// What one probe of an audiobook file tells: its tags, length and the
/// chapters inside it.
@immutable
class AudiobookFileInfo {
  const AudiobookFileInfo({
    this.tags = const {},
    this.duration,
    this.chapters = const [],
    this.hasEmbeddedCover = false,
  });

  /// Tag values by lowercase key, as ffprobe names them (`title`,
  /// `album`, `album_artist`, `artist`, `composer`, `date`, ...).
  final Map<String, String> tags;
  final Duration? duration;

  /// In order; empty when the file has none, or only one.
  final List<MediaChapter> chapters;
  final bool hasEmbeddedCover;

  /// The trimmed tag [key], or null when it is missing or blank.
  String? tag(String key) {
    final value = tags[key]?.trim();
    return value == null || value.isEmpty ? null : value;
  }

  /// Reads the JSON `ffprobe -show_format -show_streams -show_chapters`
  /// prints. Ogg and Opus keep their tags on the audio stream, so those
  /// fill in what the container tags lack.
  static AudiobookFileInfo fromProbeJson(Map<dynamic, dynamic> json) {
    final tags = <String, String>{};
    void addTags(Object? raw, {bool replace = false}) {
      if (raw is! Map) return;
      for (final MapEntry(:key, :value) in raw.entries) {
        if (value == null) continue;
        final name = key.toString().toLowerCase();
        if (replace || !tags.containsKey(name)) tags[name] = value.toString();
      }
    }

    final format = json['format'];
    if (format is Map) addTags(format['tags'], replace: true);
    Duration? duration = _seconds(format is Map ? format['duration'] : null);
    var cover = false;
    final streams = json['streams'];
    if (streams is List) {
      for (final stream in streams.whereType<Map<dynamic, dynamic>>()) {
        final type = stream['codec_type'];
        final disposition = stream['disposition'];
        if (type == 'video' &&
            disposition is Map &&
            disposition['attached_pic'] == 1) {
          cover = true;
        }
        if (type == 'audio') {
          addTags(stream['tags']);
          duration ??= _seconds(stream['duration']);
        }
      }
    }
    final chapters = <MediaChapter>[];
    final rawChapters = json['chapters'];
    if (rawChapters is List) {
      for (final chapter in rawChapters.whereType<Map<dynamic, dynamic>>()) {
        final start = _seconds(chapter['start_time'], allowZero: true);
        if (start == null) continue;
        final end = _seconds(chapter['end_time']);
        final chapterTags = chapter['tags'];
        final title = chapterTags is Map
            ? (chapterTags['title'] ?? chapterTags['TITLE'])?.toString()
            : null;
        chapters.add(
          MediaChapter(
            title: title?.trim() ?? '',
            start: start,
            end: end != null && end > start ? end : null,
          ),
        );
      }
    }
    chapters.sort((a, b) => a.start.compareTo(b.start));
    return AudiobookFileInfo(
      tags: Map.unmodifiable(tags),
      duration: duration,
      // One chapter over the whole file tells nothing.
      chapters: chapters.length < 2 ? const [] : List.unmodifiable(chapters),
      hasEmbeddedCover: cover,
    );
  }

  static Duration? _seconds(Object? value, {bool allowZero = false}) {
    final seconds = value is num ? value.toDouble() : double.tryParse('$value');
    if (seconds == null || seconds.isNaN || seconds.isInfinite) return null;
    if (seconds < 0 || (!allowZero && seconds == 0)) return null;
    return Duration(microseconds: (seconds * 1000000).round());
  }
}

/// Reads one audiobook file; null when it cannot be read.
typedef AudiobookProbe = Future<AudiobookFileInfo?> Function(String source);

/// Writes the art embedded in [source] to [output]; false when there is
/// none or it cannot be read.
typedef AudiobookCoverExtractor =
    Future<bool> Function(String source, File output);

/// What FFmpeg opens for [source]: a SAF read parameter for a `content://`
/// uri, the loopback proxy URL for a `network://` source, else the path.
Future<String?> audiobookProbeInput(String source) async {
  if (source.startsWith('content://')) {
    return FFmpegKitConfig.getSafParameterForRead(source);
  }
  if (source.startsWith('network://')) {
    return NetworkStorageService.instance.resolve(source);
  }
  return source;
}

bool _isUrl(String input) =>
    const {'http', 'https'}.contains(Uri.tryParse(input)?.scheme);

/// Probes [source] with ffprobe on desktop and FFmpegKit on phones.
Future<AudiobookFileInfo?> probeAudiobookFile(String source) async {
  try {
    final input = await audiobookProbeInput(source);
    if (input == null || input.isEmpty) return null;
    final info = await FFmpegExecution.mediaInformation(
      input,
    ).timeout(const Duration(seconds: 90));
    final properties = info?.getAllProperties();
    if (properties == null) return null;
    return AudiobookFileInfo.fromProbeJson(properties);
  } on Object catch (error) {
    _log.w('Audiobook probe failed: $error');
    return null;
  }
}

/// Saves the embedded art of [source]: the tag reader for formats it
/// knows, else FFmpeg, which also reads `.m4b`.
Future<bool> extractAudiobookCover(String source, File output) async {
  final network = source.startsWith('network://');
  final extension = AudiobookNames.extension(
    network || source.startsWith('content://')
        ? Uri.decodeFull(source)
        : source,
  );
  if (!network &&
      const {'m4a', 'mp3', 'flac', 'ogg', 'opus'}.contains(extension)) {
    try {
      final result = await PlatformBridge.extractCoverToFile(
        source,
        output.path,
      );
      if (result['error'] == null &&
          result['success'] != false &&
          await _nonEmpty(output)) {
        return true;
      }
    } on Object {
      // FFmpeg below reads what the tag reader cannot.
    }
  }
  if (await _ffmpegCover(source, output)) return true;
  if (network) return _networkCover(source, output);
  return false;
}

Future<bool> _ffmpegCover(String source, File output) async {
  try {
    final input = await audiobookProbeInput(source);
    if (input == null || input.isEmpty) return false;
    final session = await FFmpegExecution.start([
      '-v',
      'error',
      '-hide_banner',
      if (_isUrl(input)) ...['-rw_timeout', '30000000'],
      '-i',
      input,
      '-map',
      '0:v:0',
      '-c:v',
      'copy',
      '-frames:v',
      '1',
      '-f',
      'image2',
      output.path,
      '-y',
    ]);
    final result = await session.completed.timeout(
      const Duration(seconds: 60),
      onTimeout: () {
        unawaited(FFmpegExecution.cancel(session.id));
        return FFmpegSessionResult(returnCode: -1, logs: () async => '');
      },
    );
    return result.success && await _nonEmpty(output);
  } on Object catch (error) {
    _log.w('Audiobook cover extraction failed: $error');
    return false;
  }
}

Future<bool> _networkCover(String source, File output) async {
  try {
    final tags = await NetworkMetadataService.instance.read(source);
    final cover = tags['cover_path'];
    if (cover is! String || cover.isEmpty) return false;
    await File(cover).copy(output.path);
    return await _nonEmpty(output);
  } on Object {
    return false;
  }
}

Future<bool> _nonEmpty(File file) async {
  try {
    return await file.length() > 0;
  } on FileSystemException {
    return false;
  }
}
