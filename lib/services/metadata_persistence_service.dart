import 'dart:io';

import 'package:mornye/services/ffmpeg_metadata.dart';
import 'package:mornye/services/metadata_cover_resources.dart';
import 'package:mornye/services/network_file_editor.dart';
import 'package:mornye/services/platform_bridge.dart';
import 'package:mornye/services/source_metadata_events.dart';
import 'package:mornye/utils/artist_utils.dart';

enum MetadataSaveFailure {
  backend,
  ffmpeg,
  storage,
  noCover,
  resize,
  unexpected,
}

class MetadataSaveResult {
  final MetadataSaveFailure? failure;
  final Object? error;

  const MetadataSaveResult.saved() : failure = null, error = null;
  const MetadataSaveResult.failed(
    MetadataSaveFailure this.failure, [
    this.error,
  ]);
}

class MetadataSaveRequest {
  final String filePath;
  final Map<String, String> metadata;
  final String artistTagMode;
  final String? selectedCoverPath;
  final String? currentCoverPath;
  final int? coverMaxDimension;
  final bool preserveUnspecifiedTags;

  MetadataSaveRequest({
    required this.filePath,
    required Map<String, String> metadata,
    required this.artistTagMode,
    this.selectedCoverPath,
    this.currentCoverPath,
    this.coverMaxDimension,
    this.preserveUnspecifiedTags = false,
  }) : metadata = Map.unmodifiable(metadata);
}

enum MetadataSaveCodec { mp3, m4a, opus }

typedef MetadataEmbed =
    Future<String?> Function(
      MetadataSaveCodec codec,
      String path,
      String? coverPath,
      Map<String, String> metadata,
      String artistTagMode,
    );

/// Writes tags without widget state, and owns resources until every writer ends.
class MetadataPersistenceService {
  final MetadataCoverResources covers;
  final Future<Map<String, dynamic>> Function(String, Map<String, String>) edit;
  final Future<Map<String, dynamic>> Function(String) read;
  final MetadataEmbed embed;
  final Future<bool> Function(String, String) writeBack;
  final NetworkFileEditor? networkEditor;

  const MetadataPersistenceService({
    required this.covers,
    this.edit = PlatformBridge.editFileMetadata,
    this.read = PlatformBridge.readFileMetadata,
    this.embed = _embed,
    this.writeBack = PlatformBridge.writeTempToSaf,
    this.networkEditor,
  });

  /// A single edit outside the editor, with its own temporary artwork.
  /// For a staged copy the caller publishes changes after writing it back.
  static Future<MetadataSaveResult> saveOnce(
    MetadataSaveRequest request, {
    bool stagedCopy = false,
  }) async {
    final covers = MetadataCoverResources();
    try {
      final service = MetadataPersistenceService(covers: covers);
      if (stagedCopy) return await service._saveLocal(request);
      return await service.save(request);
    } finally {
      await covers.dispose();
    }
  }

  Future<MetadataSaveResult> save(MetadataSaveRequest request) async {
    if (request.preserveUnspecifiedTags &&
        request.metadata.isEmpty &&
        request.selectedCoverPath == null &&
        request.coverMaxDimension == null) {
      // A motion artwork change alone does not touch the audio file.
      return const MetadataSaveResult.saved();
    }
    final releaseLease = covers.retain();
    try {
      if (request.filePath.startsWith('network://')) {
        return await (networkEditor ?? NetworkFileEditor.instance).edit(
          request.filePath,
          (path) => _saveLocal(
            MetadataSaveRequest(
              filePath: path,
              metadata: request.metadata,
              artistTagMode: request.artistTagMode,
              selectedCoverPath: request.selectedCoverPath,
              currentCoverPath: request.currentCoverPath,
              coverMaxDimension: request.coverMaxDimension,
              preserveUnspecifiedTags: request.preserveUnspecifiedTags,
            ),
          ),
          succeeded: (result) => result.failure == null,
        );
      }
      final saved = await _saveLocal(request);
      if (saved.failure == null && request.metadata.containsKey('lyrics')) {
        await SourceMetadataEvents.instance.publish(request.filePath);
      }
      return saved;
    } catch (error) {
      return MetadataSaveResult.failed(MetadataSaveFailure.unexpected, error);
    } finally {
      await releaseLease();
    }
  }

  Future<MetadataSaveResult> _saveLocal(MetadataSaveRequest request) async {
    String? resizedCoverDir;
    String? extractedCoverDir;
    String? stagedPath;
    try {
      var coverPath = request.selectedCoverPath;
      if (request.coverMaxDimension case final dimension?) {
        final source = coverPath ?? request.currentCoverPath;
        if (source == null || source.trim().isEmpty) {
          return const MetadataSaveResult.failed(MetadataSaveFailure.noCover);
        }
        try {
          final resized = await covers.resize(source, dimension);
          resizedCoverDir = resized.tempDir;
          coverPath = resized.path;
        } catch (error) {
          return MetadataSaveResult.failed(MetadataSaveFailure.resize, error);
        }
      }

      final metadata = {
        ...request.metadata,
        'artist_tag_mode': request.artistTagMode,
        'cover_path': coverPath ?? '',
      };
      final result = await edit(request.filePath, metadata);
      stagedPath = result['temp_path'] as String?;
      if (result['error'] case final error?) {
        return MetadataSaveResult.failed(MetadataSaveFailure.backend, error);
      }
      if (result['success'] == false) {
        return const MetadataSaveResult.failed(MetadataSaveFailure.backend);
      }
      if (result['method'] != 'ffmpeg') {
        return const MetadataSaveResult.saved();
      }

      final target = stagedPath ?? request.filePath;
      final codec = _codec(target) ?? _codec(request.filePath);
      // Remuxing an MP4 after the native editor declined it can strip
      // freeform atoms even when FFmpeg copies the standard tags.
      if (request.preserveUnspecifiedTags &&
          (target.toLowerCase().endsWith('.m4a') ||
              request.filePath.toLowerCase().endsWith('.m4a'))) {
        return const MetadataSaveResult.failed(MetadataSaveFailure.ffmpeg);
      }
      Map<String, dynamic> existing = const {};
      try {
        final values = await read(target);
        if (values['error'] != null) throw StateError('Could not read tags');
        existing = values;
      } catch (error) {
        if (request.preserveUnspecifiedTags) {
          return MetadataSaveResult.failed(MetadataSaveFailure.backend, error);
        }
      }
      final tags = _fallbackTags(
        metadata,
        preserveUnspecified: request.preserveUnspecifiedTags,
        existing: existing,
      );
      for (final key in const [
        'REPLAYGAIN_TRACK_GAIN',
        'REPLAYGAIN_TRACK_PEAK',
        'REPLAYGAIN_ALBUM_GAIN',
        'REPLAYGAIN_ALBUM_PEAK',
      ]) {
        final value = existing[key.toLowerCase()]?.toString() ?? '';
        if (value.isNotEmpty) tags[key] = value;
      }
      // When no replacement was chosen, keep every attached picture in
      // the MP3 instead of replacing them with the editor's preview.
      final copyPictures =
          request.preserveUnspecifiedTags && codec == MetadataSaveCodec.mp3;
      var existingCover =
          coverPath ?? (copyPictures ? null : request.currentCoverPath);
      if (!copyPictures && (existingCover == null || existingCover.isEmpty)) {
        final extracted = await covers.extract(target);
        existingCover = extracted?.path;
        extractedCoverDir = extracted?.tempDir;
      }

      final output = codec == null
          ? null
          : await embed(
              codec,
              target,
              existingCover,
              tags,
              codec == MetadataSaveCodec.opus
                  ? request.artistTagMode
                  : artistTagModeJoined,
            );
      if (output == null) {
        return const MetadataSaveResult.failed(MetadataSaveFailure.ffmpeg);
      }
      final safUri = result['saf_uri'] as String?;
      if (stagedPath != null &&
          safUri != null &&
          !await writeBack(output, safUri)) {
        return const MetadataSaveResult.failed(MetadataSaveFailure.storage);
      }
      return const MetadataSaveResult.saved();
    } catch (error) {
      return MetadataSaveResult.failed(MetadataSaveFailure.unexpected, error);
    } finally {
      // Android also deletes on writeback; failed FFmpeg never reaches it.
      if (stagedPath != null && stagedPath != request.filePath) {
        try {
          await File(stagedPath).delete();
        } catch (_) {}
      }
      await covers.release(extractedCoverDir);
      await covers.release(resizedCoverDir);
    }
  }

  static MetadataSaveCodec? _codec(String path) {
    final lower = path.toLowerCase();
    if (lower.endsWith('.mp3')) return MetadataSaveCodec.mp3;
    if (lower.endsWith('.m4a') || lower.endsWith('.aac')) {
      return MetadataSaveCodec.m4a;
    }
    if (lower.endsWith('.opus') || lower.endsWith('.ogg')) {
      return MetadataSaveCodec.opus;
    }
    return null;
  }

  static Map<String, String> _fallbackTags(
    Map<String, String> metadata, {
    required bool preserveUnspecified,
    required Map<String, dynamic> existing,
  }) {
    // FFmpeg writes a number and its total as one tag. An omitted half
    // must come from the file, while an explicit empty string clears it.
    String value(String key, String sourceKey) =>
        metadata[key] ??
        (preserveUnspecified ? existing[sourceKey]?.toString() : null) ??
        '';

    String index(String key) {
      final number = value('${key}_number', '${key}_number');
      final total = value('${key}_total', 'total_${key}s');
      if (number.isEmpty || number == '0') return '';
      return total.isEmpty || total == '0' ? number : '$number/$total';
    }

    // Full editor saves clear empty fields; partial saves keep unspecified tags.
    return {
      for (final entry in const {
        'TITLE': 'title',
        'ARTIST': 'artist',
        'ALBUM': 'album',
        'ALBUMARTIST': 'album_artist',
        'DATE': 'date',
        'GENRE': 'genre',
        'ISRC': 'isrc',
        'LYRICS': 'lyrics',
        'UNSYNCEDLYRICS': 'lyrics',
        'ORGANIZATION': 'label',
        'COPYRIGHT': 'copyright',
        'COMPOSER': 'composer',
        'COMMENT': 'comment',
        'ITUNESADVISORY': 'explicit',
        'RELEASETYPE': 'album_type',
        'BARCODE': 'upc',
        'COMPILATION': 'compilation',
      }.entries)
        if (!preserveUnspecified || metadata.containsKey(entry.value))
          entry.key: metadata[entry.value] ?? '',
      if (!preserveUnspecified ||
          metadata.containsKey('track_number') ||
          metadata.containsKey('track_total'))
        'TRACKNUMBER': index('track'),
      if (!preserveUnspecified ||
          metadata.containsKey('disc_number') ||
          metadata.containsKey('disc_total'))
        'DISCNUMBER': index('disc'),
    };
  }

  static Future<String?> _embed(
    MetadataSaveCodec codec,
    String path,
    String? coverPath,
    Map<String, String> metadata,
    String artistTagMode,
  ) => switch (codec) {
    MetadataSaveCodec.mp3 => FFmpegMetadata.embedMetadataToMp3(
      mp3Path: path,
      coverPath: coverPath,
      metadata: metadata,
      preserveMetadata: true,
    ),
    MetadataSaveCodec.m4a => FFmpegMetadata.embedMetadataToM4a(
      m4aPath: path,
      coverPath: coverPath,
      metadata: metadata,
      preserveMetadata: true,
    ),
    MetadataSaveCodec.opus => FFmpegMetadata.embedMetadataToOpus(
      opusPath: path,
      coverPath: coverPath,
      metadata: metadata,
      artistTagMode: artistTagMode,
      preserveMetadata: true,
    ),
  };
}
