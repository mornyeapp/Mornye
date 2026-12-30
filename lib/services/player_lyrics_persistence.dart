import 'package:path/path.dart' as p;
import 'package:mornye/services/metadata_persistence_service.dart';
import 'package:mornye/services/saf_lyrics_writes.dart';
import 'package:mornye/services/source_metadata_events.dart';
import 'package:mornye/utils/artist_utils.dart';

final safPlayerLyrics = SafLyricsWrites(_writePlayerLyrics);

/// Writes to the owning source, never to a resolved playback cache or stream.
Future<void> persistPlayerLyrics(String source, String lyrics) async {
  if (source.startsWith('content://')) {
    return safPlayerLyrics.save(source, lyrics);
  }
  await _writePlayerLyrics(source, lyrics);
}

/// Keeps [lyrics] for a document the player reads and writes them once it is
/// done, as a write now can stop the song. False when nothing reads [source]:
/// the caller writes the file itself.
Future<bool> savePlayingLyrics(String source, String lyrics) async {
  if (!safPlayerLyrics.isRead(source)) return false;
  await safPlayerLyrics.save(source, lyrics);
  // The player and open pages show them already. A write says so itself.
  if (safPlayerLyrics.pendingLyrics(source) != null) {
    await SourceMetadataEvents.instance.publish(source);
  }
  return true;
}

Future<void> _writePlayerLyrics(String source, String lyrics) async {
  final uri = Uri.tryParse(source);
  final localPath = uri?.scheme == 'file' ? uri!.toFilePath() : source;
  if (!source.startsWith('content://') &&
      !source.startsWith('network://') &&
      !p.posix.isAbsolute(localPath) &&
      !p.windows.isAbsolute(localPath)) {
    throw UnsupportedError('The playing source is not an editable audio file');
  }
  final result = await MetadataPersistenceService.saveOnce(
    MetadataSaveRequest(
      filePath: localPath,
      metadata: {'lyrics': lyrics},
      artistTagMode: artistTagModeJoined,
      preserveUnspecifiedTags: true,
    ),
  );
  if (result.failure != null) {
    throw result.error ?? StateError('Could not embed the fetched lyrics');
  }
}
