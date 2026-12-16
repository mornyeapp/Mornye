import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:mornye/l10n/app_localizations.dart';
import 'package:mornye/utils/desktop_folders.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/utils/file_access.dart';
import 'package:mornye/utils/logger.dart';
import 'package:path/path.dart' as p;

final _log = AppLogger('RevealInFileManager');

/// Whether the computer's file manager can show [path]: a file or folder on
/// this computer, not a server address, a content URI or a CUE track.
bool canRevealInFileManager(String? path) =>
    isDesktopPlatform &&
    path != null &&
    path.trim().isNotEmpty &&
    !path.contains('://') &&
    !isCueVirtualPath(path);

/// The action's name as the platform's own apps word it.
String revealInFileManagerLabel(AppLocalizations l10n) =>
    switch (defaultTargetPlatform) {
      TargetPlatform.macOS => l10n.revealInFinder,
      TargetPlatform.windows => l10n.revealInFileExplorer,
      _ => l10n.revealInFileManager,
    };

/// Shows [path] in Finder, File Explorer or the Linux file manager: a
/// folder opens, a file is selected in its folder (Linux opens the folder,
/// since `xdg-open` cannot select). False when nothing could be shown.
Future<bool> revealInFileManager(
  String path, {
  DesktopProcessRunner? runProcess,
  bool? isDirectory,
}) async {
  if (!canRevealInFileManager(path)) return false;
  final run = runProcess ?? Process.run;
  try {
    final directory = isDirectory ?? await FileSystemEntity.isDirectory(path);
    switch (defaultTargetPlatform) {
      case TargetPlatform.macOS:
        final result = await run('open', directory ? [path] : ['-R', path]);
        return result.exitCode == 0;
      case TargetPlatform.windows:
        // Explorer answers 1 even after opening its window.
        await run('explorer.exe', directory ? [path] : ['/select,', path]);
        return true;
      default:
        final result = await run('xdg-open', [
          directory ? path : p.dirname(path),
        ]);
        return result.exitCode == 0;
    }
  } catch (error) {
    _log.w('Could not show the file manager: $error');
    return false;
  }
}
