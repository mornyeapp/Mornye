import 'package:path/path.dart' as p;

import 'package:mornye/services/lyrics_sidecar.dart';
import 'package:mornye/services/network_storage_service.dart';
import 'package:mornye/services/platform_bridge.dart';
import 'package:mornye/services/player_lyrics_persistence.dart';
import 'package:mornye/utils/lyrics_metadata_helper.dart';

/// Whether [source] has lyrics in its tags or in a file beside it, read from
/// the files themselves. For a song on network storage [local] is the copy
/// that is about to be edited. Throws when the song cannot be read.
Future<bool> songHasLyrics(String source, {required String local}) async {
  if (safPlayerLyrics.pendingLyrics(source) case final waiting?) {
    return hasUsableLyricsContent(waiting);
  }
  for (final extension in const [lrcExtension, mlrcExtension]) {
    if (source.startsWith('network://')) {
      final uri = Uri.parse(source);
      final sidecar = uri.replace(
        path: p.url.setExtension(uri.path, '.$extension'),
      );
      if (await NetworkStorageService.instance.editableFileExists('$sidecar')) {
        return true;
      }
      continue;
    }
    final text = await LyricsSidecarStore(extension: extension).read(source);
    if (text != null && hasUsableLyricsContent(text)) return true;
  }
  final metadata = await PlatformBridge.readDisplayAudioMetadata(local);
  if (metadata['error'] != null) {
    throw StateError('The song could not be read');
  }
  return metadata['hasLyrics'] == true ||
      hasUsableLyricsContent(metadata['lyrics']?.toString() ?? '');
}
