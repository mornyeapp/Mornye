import 'dart:io';

import 'package:ffmpeg_kit_flutter_new_audio/ffmpeg_kit_config.dart';
import 'package:mornye/models/library_database_models.dart';
import 'package:mornye/services/downloaded_embedded_cover_resolver.dart';
import 'package:mornye/services/ffmpeg_support.dart';
import 'package:mornye/services/network_audio_analysis_input.dart';
import 'package:mornye/services/network_storage_service.dart';
import 'package:mornye/services/platform_bridge.dart';
import 'package:mornye/utils/file_access.dart';
import 'package:mornye/utils/logger.dart';
import 'package:mornye/utils/path_match_keys.dart';

final _log = AppLogger('DuplicateReview');

typedef DuplicatePairCheck =
    Future<bool> Function(
      String isrc,
      IsrcDuplicateEntry survivor,
      IsrcDuplicateEntry candidate,
    );

typedef _Stamp = ({int size, DateTime? modified});

Future<_Stamp?> _stamp(String path) async {
  if (isCueVirtualPath(path)) return null;
  if (NetworkAudioAnalysisInput.isNetwork(path)) {
    final size = await NetworkAudioAnalysisInput().length(path);
    return size > 0 ? (size: size, modified: null) : null;
  }
  if (!isContentUri(path)) {
    // Removing the target of a retained symlink would also break the survivor.
    if (!isAbsoluteLocalPath(path) ||
        await FileSystemEntity.type(path, followLinks: false) !=
            FileSystemEntityType.file) {
      return null;
    }
  }
  final stat = await fileStat(path);
  final size = stat?.size;
  if (size == null || size <= 0) return null;
  return (size: size, modified: stat?.modified);
}

Future<bool> _distinct(String kept, String removed) async {
  if (physicalFilePathsMatch(kept, removed)) return false;
  if (NetworkAudioAnalysisInput.isNetwork(kept) &&
      NetworkAudioAnalysisInput.isNetwork(removed)) {
    final connections = {
      for (final connection
          in await NetworkStorageService.instance.connections())
        connection.id: connection,
    };
    final a = NetworkStorageService.physicalFileKey(kept, connections);
    final b = NetworkStorageService.physicalFileKey(removed, connections);
    return a != null && b != null && a != b;
  }
  if (isAbsoluteLocalPath(kept) && isAbsoluteLocalPath(removed)) {
    return !await FileSystemEntity.identical(kept, removed);
  }
  if (isContentUri(kept) && isContentUri(removed)) {
    // Some providers use case-insensitive storage. Keep both rows when
    // names differ in case, but never rely on case alone to delete audio.
    final keptFile = androidFileKey(kept);
    if (keptFile != null &&
        keptFile.toLowerCase() == androidFileKey(removed)?.toLowerCase()) {
      return false;
    }
    // Different providers may expose the same document with unrelated IDs.
    return Uri.parse(kept).authority == Uri.parse(removed).authority;
  }
  if (isContentUri(kept) || isContentUri(removed)) {
    // A provider URI and a plain path can still point at the same file,
    // including through a symlinked directory. Require a comparable path.
    final document = isContentUri(kept) ? kept : removed;
    final other = document == kept ? removed : kept;
    final local = buildPhysicalPathMatchKeys(
      document,
    ).where((key) => key.startsWith('/storage/emulated/0/')).firstOrNull;
    return local != null &&
        isAbsoluteLocalPath(other) &&
        !await FileSystemEntity.identical(local, other);
  }
  return true;
}

Future<Map<String, dynamic>> _metadata(String path) async {
  if (NetworkAudioAnalysisInput.isNetwork(path)) {
    return PlatformBridge.readFileMetadata(
      await NetworkStorageService.instance.resolve(path),
      displayName: Uri.parse(path).pathSegments.last,
    );
  }
  return PlatformBridge.readFileMetadata(path);
}

Future<bool> _decode(String path, String format, int duration) async {
  if (NetworkAudioAnalysisInput.isNetwork(path)) {
    return NetworkAudioAnalysisInput().withFile(
      path,
      (file) => _decode(file, format, duration),
    );
  }
  if (format == 'flac') {
    final result = await PlatformBridge.checkHiResAuthenticity(
      path,
      options: const {'verify_flac_audio': true},
    );
    return result['error'] == null && result['flac_audio_valid'] == true;
  }
  if (duration <= 0) return false;
  final input = isContentUri(path)
      ? await FFmpegKitConfig.getSafParameterForRead(path)
      : path;
  if (input == null || input.isEmpty) return false;
  final result = await FFmpegExecution.arguments([
    '-v',
    'error',
    '-xerror',
    '-err_detect',
    'crccheck+explode',
    '-abort_on',
    'empty_output',
    '-i',
    input,
    '-map',
    '0:a:0',
    // Decode from the beginning. Even a clean EOF at a frame boundary must
    // produce audio in the final second of the declared track duration.
    '-af',
    'asetpts=N/SR/TB,atrim=start=${duration - 1}',
    '-f',
    'null',
    '-',
  ]);
  return result.success;
}

/// Reopen both paths after confirmation. The index can outlive a move, an
/// expired storage grant or a replacement file at the same location.
Future<bool> verifyDuplicatePair(
  String isrc,
  IsrcDuplicateEntry survivor,
  IsrcDuplicateEntry candidate,
) async {
  final kept = DownloadedEmbeddedCoverResolver.cleanFilePath(survivor.filePath);
  final removed = DownloadedEmbeddedCoverResolver.cleanFilePath(
    candidate.filePath,
  );
  try {
    final before = await _stamp(kept);
    if (before == null) return false;
    final target = await _stamp(removed);
    if (target == null || !await _distinct(kept, removed)) return false;
    final expected = isrc.trim().toUpperCase();
    bool matches(Map<String, dynamic> tags) =>
        tags['error'] == null &&
        tags['isVideo'] != true &&
        tags['isrc']?.toString().trim().toUpperCase() == expected;
    final audio = await _metadata(kept);
    if (expected.isEmpty || !matches(audio)) return false;
    final other = await _metadata(removed);
    if (!matches(other)) return false;
    final duration = (audio['duration'] as num?)?.toInt() ?? 0;
    final otherDuration = (other['duration'] as num?)?.toInt() ?? 0;
    // Allow for whole-second rounding and encoder padding across formats.
    if ((duration - otherDuration).abs() > 2) {
      return false;
    }
    final format = audio['format']?.toString().toLowerCase() ?? '';
    if (format.isEmpty || !await _decode(kept, format, duration)) return false;
    return await _stamp(removed) == target && await _stamp(kept) == before;
  } catch (error) {
    _log.w(
      'Skipped a duplicate because its audio could not be verified: $error',
    );
    return false;
  }
}
