import 'package:mornye/services/file_access_check.dart';
import 'package:mornye/services/platform_bridge.dart';
import 'package:mornye/utils/audio_format_utils.dart';
import 'package:mornye/utils/file_access.dart';

/// What a song's file says, read from the tap on the song on. Its page opens
/// with it, instead of changing its words once it stands.
class SongFileAhead {
  SongFileAhead._(this.path, {required bool tagged}) {
    done = Future.wait([
      checkFileAccess(path).then((check) => found = check),
      if (tagged)
        PlatformBridge.readAudioMetadata(
          path,
        ).then((read) => said = _usable(read)),
    ]).then((_) => isDone = true);
  }

  final String path;
  late final Future<void> done;
  final _age = Stopwatch()..start();

  /// Whether the file is there, once that is known.
  FileAccessCheck? found;

  /// Its tags, null until they are read and where they cannot be.
  Map<String, dynamic>? said;

  /// Whether nothing is left to read.
  bool isDone = false;

  static SongFileAhead? _latest;

  /// Starts to read a song's file for the page about to open.
  static Future<void> read(String filePath) async {
    await (_latest = of(filePath))?.done;
  }

  /// Starts to read a song's file. A song on a server waits for its page:
  /// reading it takes longer than opening that.
  static SongFileAhead? of(String filePath) {
    final path = fileOf(filePath);
    if (path.isEmpty || path.startsWith('network://')) return null;
    // A track of a CUE sheet has no file of its own.
    return SongFileAhead._(path, tagged: !isCueVirtualPath(filePath));
  }

  /// The file a song's path in the library stands for.
  static String fileOf(String filePath) {
    final path = filePath.startsWith('EXISTS:')
        ? filePath.substring(7)
        : filePath;
    return isCueVirtualPath(path) ? stripCueTrackSuffix(path) : path;
  }

  /// Hands over, once, what a tap just now read of the file at [path].
  static SongFileAhead? take(String path) {
    final latest = _latest;
    _latest = null;
    return latest != null &&
            latest.path == path &&
            latest._age.elapsed < const Duration(seconds: 3)
        ? latest
        : null;
  }

  static Map<String, dynamic>? _usable(Map<String, dynamic>? read) =>
      read == null ||
          read['error'] != null ||
          read['metadataFromFilename'] == true
      ? null
      : normalizeScannedAudioMetadata(read);
}
