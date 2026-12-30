import 'dart:io';

final _iosSandboxRoot = RegExp(
  r'^(?:/private)?/var/mobile/Containers/Data/Application/[A-F0-9\-]+(?=/)'
  r'|^/[^\n]+/Library/Developer/CoreSimulator/Devices/[A-F0-9\-]+'
  r'/data/Containers/Data/Application/[A-F0-9\-]+(?=/)',
  caseSensitive: false,
);

/// Restores an app-owned path after iOS relocates the app's data container.
/// Bookmarked external folders must be resolved through their bookmark instead.
String rebaseIosSandboxPath(String path, String documentsPath) {
  final current = _iosSandboxRoot.firstMatch(documentsPath);
  final previous = _iosSandboxRoot.firstMatch(path);
  if (current == null ||
      previous == null ||
      documentsPath.substring(current.end) != '/Documents') {
    return path;
  }

  final suffix = path.substring(previous.end);
  const appDirectories = [
    '/Documents',
    '/Library/Application Support',
    '/Library/Caches',
  ];
  if (!appDirectories.any(
        (directory) => suffix == directory || suffix.startsWith('$directory/'),
      ) ||
      suffix.split('/').contains('..')) {
    return path;
  }
  return '${documentsPath.substring(0, current.end)}$suffix';
}

/// The file at [path] in the container iOS has moved the app to; null when
/// it did not move or the file is not there either.
Future<String?> relocatedIosFile(String path, String documentsPath) async {
  final moved = rebaseIosSandboxPath(path, documentsPath);
  return moved != path && await File(moved).exists() ? moved : null;
}
