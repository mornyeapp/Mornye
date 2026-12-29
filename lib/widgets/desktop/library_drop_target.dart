import 'dart:async';
import 'dart:io';

import 'package:desktop_drop/desktop_drop.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/providers/local_library_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/services/audio_file_open_service.dart';
import 'package:mornye/services/player_look_file.dart';
import 'package:mornye/theme/app_motion.dart';
import 'package:mornye/theme/mornye_icons.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/audio_format_utils.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/widgets/app_snack_bar.dart';
import 'package:mornye/widgets/desktop/desktop_first_run.dart';
import 'package:mornye/widgets/desktop/folder_catcher.dart';

/// The folders a drop adds to the Library, in the order they came: dropped
/// folders, and the folders that hold dropped music files. Other files are
/// ignored, and a folder inside another one in the result is left out, since
/// the scan of the outer folder covers it.
@visibleForTesting
List<String> libraryFoldersForDrop(
  Iterable<String> paths, {
  required bool Function(String path) isDirectory,
}) {
  final folders = <String>{};
  for (final raw in paths) {
    final path = _trimSeparator(raw.trim());
    if (path.isEmpty) continue;
    if (isDirectory(path)) {
      folders.add(path);
    } else if (audioFormatForPath(path) != null) {
      folders.add(File(path).parent.path);
    }
  }
  return [
    for (final folder in folders)
      if (!folders.any(
        (outer) => folder.startsWith('$outer${Platform.pathSeparator}'),
      ))
        folder,
  ];
}

/// [libraryFoldersForDrop] of what is really on the disk.
Future<List<String>> droppedMusicFolders(List<String> paths) async {
  final trimmed = [for (final raw in paths) _trimSeparator(raw.trim())];
  final dirFlags = await Future.wait([
    for (final path in trimmed)
      path.isEmpty ? Future.value(false) : FileSystemEntity.isDirectory(path),
  ]);
  final dirPaths = <String>{
    for (var i = 0; i < trimmed.length; i++)
      if (dirFlags[i]) trimmed[i],
  };
  // The helper trims each path once more itself, as the checks above did.
  return libraryFoldersForDrop(paths, isDirectory: dirPaths.contains);
}

String _trimSeparator(String path) {
  final separator = Platform.pathSeparator;
  // Keep a root such as "/" or "C:\".
  if (path.length > 1 && path.endsWith(separator) && !path.endsWith(':\\')) {
    return path.substring(0, path.length - 1);
  }
  return path;
}

/// On desktop, accepts music files and folders dropped onto the window and
/// adds them to the Library as scanned folders: the same path as adding a
/// folder in Library settings. A dropped file adds the folder it is in.
/// Phones and tablets get [child] unchanged.
class DesktopLibraryDropTarget extends ConsumerStatefulWidget {
  const DesktopLibraryDropTarget({super.key, required this.child});

  final Widget child;

  @override
  ConsumerState<DesktopLibraryDropTarget> createState() =>
      _DesktopLibraryDropTargetState();
}

class _DesktopLibraryDropTargetState
    extends ConsumerState<DesktopLibraryDropTarget> {
  bool _dragging = false;

  /// The page that shows the folder itself, while one is over the window.
  FolderCatcher? _catcher;

  void _hold(DropEventDetails details) {
    if (DesktopFirstRun.takesFolders) return;
    final catcher = FolderCatcher.current;
    if (_catcher != catcher) _catcher?.hold(null);
    _catcher = catcher;
    catcher?.hold(details.globalPosition);
    final dragging = catcher == null;
    if (_dragging != dragging) setState(() => _dragging = dragging);
  }

  void _release() {
    _catcher?.hold(null);
    _catcher = null;
    if (_dragging) setState(() => _dragging = false);
  }

  void _drop(DropDoneDetails details) {
    final catcher = DesktopFirstRun.takesFolders ? null : FolderCatcher.current;
    _release();
    if (DesktopFirstRun.takesFolders) return;
    final paths = [for (final file in details.files) file.path];
    final looks = paths.where(PlayerLookFile.isNamed).toList();
    if (looks.isNotEmpty) {
      // They open as from the file manager.
      AudioFileOpenService.instance.receive(looks);
      if (looks.length == paths.length) return;
    }
    catcher?.drop(details.globalPosition);
    unawaited(
      _import([
        for (final path in paths)
          if (!looks.contains(path)) path,
      ], catcher),
    );
  }

  Future<void> _import(List<String> paths, FolderCatcher? catcher) async {
    final l10n = context.l10n;
    final folders = await droppedMusicFolders(paths);
    if (!mounted) return;
    if (folders.isEmpty) {
      catcher?.dropIsEmpty();
      showAppSnackBar(context, content: Text(l10n.desktopDropNothingToImport));
      return;
    }
    if (!ref.read(settingsProvider).localLibraryEnabled) {
      ref.read(settingsProvider.notifier).setLocalLibraryEnabled(true);
    }
    // A page that caught the folder says how it goes on.
    if (catcher == null) {
      showAppSnackBar(
        context,
        content: Text(l10n.desktopDropImported(folders.length)),
      );
    }
    final library = ref.read(localLibraryProvider.notifier);
    final sources = [
      for (final folder in folders)
        await library.addSource(path: folder, displayName: folder),
    ];
    for (final source in sources) {
      if (!mounted) return;
      await library.startSourceScan(source.id);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!isDesktopPlatform) return widget.child;
    final fade = AppMotion.effectsFast(
      context,
      const AppMotionSpec(Duration(milliseconds: 150), Curves.linear),
    );
    return DropTarget(
      onDragEntered: _hold,
      onDragUpdated: _hold,
      onDragExited: (_) => _release(),
      onDragDone: _drop,
      child: Stack(
        children: [
          widget.child,
          Positioned.fill(
            child: AnimatedSwitcher(
              duration: fade.duration,
              switchInCurve: fade.curve,
              // Without a key of its own the page would leave in one frame.
              child: _dragging
                  ? const _DropOverlay(key: ValueKey('drop-overlay'))
                  : const SizedBox.shrink(),
            ),
          ),
        ],
      ),
    );
  }
}

class _DropOverlay extends StatelessWidget {
  const _DropOverlay({super.key});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final mornye = context.isMornye;
    return IgnorePointer(
      child: ColoredBox(
        color: colorScheme.surface.withValues(alpha: 0.9),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: DecoratedBox(
            decoration: BoxDecoration(
              border: Border.all(color: colorScheme.primary, width: 2),
              borderRadius: BorderRadius.circular(mornye ? 16 : 28),
            ),
            child: Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    mornye
                        ? mornyeIconFor(Icons.library_add_outlined)
                        : Icons.library_add_outlined,
                    size: 48,
                    color: colorScheme.primary,
                  ),
                  const SizedBox(height: 12),
                  Text(
                    context.l10n.desktopDropToImport,
                    textAlign: TextAlign.center,
                    style: theme.textTheme.titleMedium,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
