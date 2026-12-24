import 'dart:io';

import 'package:device_info_plus/device_info_plus.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/providers/local_library_provider.dart';
import 'package:mornye/services/platform_bridge.dart';
import 'package:mornye/utils/desktop_folders.dart';
import 'package:mornye/widgets/app_alert_dialog.dart';
import 'package:mornye/widgets/app_snack_bar.dart';
import 'package:mornye/widgets/ios_library_folder_sheet.dart';
import 'package:permission_handler/permission_handler.dart';

typedef _PickedFolder = ({
  String path,
  String name,
  String? bookmark,
  String? volumeId,
  bool isRemovable,
});

/// Asks for a music folder, adds it to the Library and scans it.
Future<void> addLibraryFolder(BuildContext context, WidgetRef ref) async {
  final library = ref.read(localLibraryProvider.notifier);
  final folder = await _pick(context);
  if (folder == null) return;
  final source = await library.addSource(
    path: folder.path,
    displayName: folder.name,
    bookmark: folder.bookmark,
    volumeId: folder.volumeId,
    isRemovable: folder.isRemovable,
  );
  await library.startSourceScan(source.id);
}

Future<_PickedFolder?> _pick(BuildContext context) async {
  if (Platform.isAndroid) {
    final android = await DeviceInfoPlugin().androidInfo;
    if (android.version.sdkInt >= 29) {
      // The system's own picker needs no storage permission.
      final picked = await PlatformBridge.pickSafTree();
      final tree = picked?['tree_uri'] as String? ?? '';
      if (tree.isEmpty) return null;
      return (
        path: tree,
        name: picked!['display_name'] as String? ?? _displayPath(tree),
        bookmark: null,
        volumeId: picked['volume_id'] as String?,
        isRemovable: picked['is_removable'] == true,
      );
    }
    if (!context.mounted || !await _allowStorage(context)) return null;
  }
  if (!context.mounted) return null;
  try {
    if (Platform.isIOS) {
      final documents = context.l10n.setupAppDocumentsFolder;
      final picked = await showIosLibraryFolderSheet(context);
      if (picked == null) return null;
      return (
        path: picked.path,
        name: picked.bookmark.isEmpty ? documents : picked.path,
        bookmark: picked.bookmark,
        volumeId: null,
        isRemovable: false,
      );
    }
    final path = Platform.isAndroid
        // Android 9 and older scan by path; pickDirectory gives a tree URI.
        // ignore: deprecated_member_use
        ? await FilePicker.getDirectoryPath()
        : await pickDesktopDirectoryPath();
    if (path == null) return null;
    return (
      path: path,
      name: path,
      bookmark: null,
      volumeId: null,
      isRemovable: false,
    );
  } catch (e) {
    // Linux reaches the picker through the desktop portal, which a session
    // may not run.
    if (context.mounted) {
      showAppSnackBar(
        context,
        content: Text(
          context.l10n.snackbarFolderPickerFailed(context.friendlyError(e)),
        ),
      );
    }
    return null;
  }
}

/// Android 9 and older read a folder only with the storage permission.
Future<bool> _allowStorage(BuildContext context) async {
  if (await Permission.storage.isGranted) return true;
  final status = await Permission.storage.request();
  if (status.isGranted) return true;
  if (status.isPermanentlyDenied && context.mounted) {
    final shouldOpen = await showAppConfirmDialog(
      context,
      title: context.l10n.libraryStorageAccessRequired,
      message: context.l10n.libraryStorageAccessMessage,
      confirmLabel: context.l10n.setupOpenSettings,
      confirmIsDefault: true,
    );
    if (shouldOpen) await openAppSettings();
  }
  return false;
}

String _displayPath(String path) {
  if (!path.startsWith('content://')) return path;
  try {
    final decoded = Uri.parse(path).pathSegments.last;
    return decoded.startsWith('primary:')
        ? '/storage/emulated/0/${decoded.substring('primary:'.length)}'
        : decoded;
  } catch (_) {
    return path;
  }
}
