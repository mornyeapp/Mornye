import 'dart:io';

import 'package:mornye/utils/logger.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

final _log = AppLogger('StartupPreferences');

/// The file the Linux and Windows preferences plugins keep in the application
/// support folder. The name is fixed by the plugins.
const _preferencesFileName = 'shared_preferences.json';

/// Loads the preferences for startup, also when their file is damaged.
///
/// On Linux and Windows the preferences are one JSON file that the plugin
/// rewrites in place, so a power loss or a full disk during a save can leave
/// it cut short. Reading it then throws before `runApp`, and the window stays
/// black on every launch until the file is removed by hand.
///
/// A damaged file is renamed, never deleted, so it can still be inspected or
/// repaired, and startup goes on with the default settings. The databases
/// (library, history, playlists) are separate files and are not touched.
///
/// The parameters replace the platform in tests.
Future<SharedPreferences> loadStartupPreferences({
  Future<SharedPreferences> Function() load = SharedPreferences.getInstance,
  Future<Directory> Function() supportDirectory =
      getApplicationSupportDirectory,
  bool? usesJsonFile,
}) async {
  try {
    return await load();
  } catch (error) {
    // Android, iOS and macOS store preferences through the system, so there
    // is no file of ours to set aside.
    final hasFile = usesJsonFile ?? (Platform.isLinux || Platform.isWindows);
    if (!hasFile || !_isDamagedFile(error)) rethrow;
    await _setDamagedFileAside(await supportDirectory());
    // `getInstance` forgets a failed load, so this reads the disk again. With
    // the file gone it returns empty preferences.
    return load();
  }
}

/// Whether [error] means the content is unreadable, as opposed to the file
/// being out of reach for now (permissions, I/O), where the settings may well
/// be intact and must stay in place.
bool _isDamagedFile(Object error) =>
    // Truncated or overwritten JSON.
    error is FormatException ||
    // Bytes that are not UTF-8: dart:io reports these without an OS error.
    (error is FileSystemException && error.osError == null);

Future<void> _setDamagedFileAside(Directory directory) async {
  final file = File(p.join(directory.path, _preferencesFileName));
  // The time keeps an earlier damaged copy from being overwritten.
  final stamp = DateTime.now().millisecondsSinceEpoch;
  final kept = await file.rename(
    p.join(directory.path, 'shared_preferences.damaged-$stamp.json'),
  );
  // Only the file name is logged: a FormatException quotes the content, which
  // can hold private settings.
  _log.e(
    'The preferences file was damaged. Starting with default settings; the '
    'damaged file was kept as ${p.basename(kept.path)}',
  );
}
