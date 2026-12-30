import 'dart:io';

import 'package:mornye/services/app_state_database.dart';
import 'package:mornye/services/library_collections_database.dart';
import 'package:mornye/utils/logger.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

final _log = AppLogger('OpenedAudioCache');

/// Android hands a song over for one reading only, so every song opened from
/// another app is copied into a folder of its own in the cache.
///
/// Deletes the copies older than [age] that no queue, playlist or Loved
/// names. Returns how many went.
Future<int> deleteOldOpenedAudio({
  Directory? cache,
  Duration age = const Duration(days: 14),
  Future<bool> Function(String folder)? inUse,
}) async {
  final used =
      inUse ??
      (folder) async =>
          await AppStateDatabase.instance.queuesMention(folder) ||
          await LibraryCollectionsDatabase.instance.mentions(folder);
  var deleted = 0;
  try {
    final root = Directory(
      p.join((cache ?? await getTemporaryDirectory()).path, 'open_audio'),
    );
    if (!await root.exists()) return 0;
    final before = DateTime.now().subtract(age);
    await for (final entry in root.list(followLinks: false)) {
      if (entry is! Directory) continue;
      if (!(await entry.stat()).modified.isBefore(before)) continue;
      if (await used(p.basename(entry.path))) continue;
      await entry.delete(recursive: true);
      deleted++;
    }
  } catch (error) {
    _log.w('Could not clean up opened songs: $error');
  }
  return deleted;
}
