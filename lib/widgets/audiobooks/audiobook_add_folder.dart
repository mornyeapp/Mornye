import 'dart:io';

import 'package:device_info_plus/device_info_plus.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/controllers/clickable_metadata.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/providers/audiobook_provider.dart';
import 'package:mornye/screens/audiobooks/audiobook_network_folder_screen.dart';
import 'package:mornye/services/network_storage_service.dart';
import 'package:mornye/services/platform_bridge.dart';
import 'package:mornye/utils/desktop_folders.dart';
import 'package:mornye/utils/saf_display_path.dart';
import 'package:mornye/widgets/app_alert_dialog.dart';
import 'package:mornye/widgets/app_bottom_sheet.dart';
import 'package:mornye/widgets/app_icon.dart';
import 'package:mornye/widgets/app_snack_bar.dart';
import 'package:permission_handler/permission_handler.dart';

/// A folder the listener chose to hold audiobooks, ready for
/// [AudiobooksNotifier.addFolder].
typedef AudiobookPickedFolder = ({
  AudiobookFolderKind kind,
  String location,
  String? name,
  String? bookmark,
});

/// Opens the system folder picker of this platform; null when cancelled.
typedef AudiobookDevicePicker =
    Future<AudiobookPickedFolder?> Function(BuildContext context);

final audiobookDevicePickerProvider = Provider<AudiobookDevicePicker>(
  (ref) => pickAudiobookDeviceFolder,
);

/// The network storage the folder picker browses.
final audiobookNetworkStorageProvider = Provider<NetworkStorageService>(
  (ref) => NetworkStorageService.instance,
);

/// The folder picker each platform's Library settings use: a document tree
/// on Android 10 and later, a path on older Android and on desktop, and a
/// bookmarked folder from Files on iOS.
Future<AudiobookPickedFolder?> pickAudiobookDeviceFolder(
  BuildContext context,
) async {
  if (Platform.isAndroid) {
    final sdk = (await DeviceInfoPlugin().androidInfo).version.sdkInt;
    if (sdk >= 29) {
      final result = await PlatformBridge.pickSafTree();
      final tree = result?['tree_uri'] as String? ?? '';
      if (tree.isEmpty) return null;
      return (
        kind: AudiobookFolderKind.documentTree,
        location: tree,
        name:
            result?['display_name'] as String? ?? formatSafUriForDisplay(tree),
        bookmark: null,
      );
    }
    final status = await Permission.storage.request();
    if (!status.isGranted) {
      if (status.isPermanentlyDenied && context.mounted) {
        final open = await showAppConfirmDialog(
          context,
          title: context.l10n.libraryStorageAccessRequired,
          message: context.l10n.libraryStorageAccessMessage,
          confirmLabel: context.l10n.setupOpenSettings,
          confirmIsDefault: true,
        );
        if (open) await openAppSettings();
      }
      return null;
    }
    // Android 9 and older read folders by path.
    // ignore: deprecated_member_use
    final path = await FilePicker.getDirectoryPath();
    if (path == null) return null;
    return (
      kind: AudiobookFolderKind.localPath,
      location: path,
      name: null,
      bookmark: null,
    );
  }
  if (Platform.isIOS) {
    // The app's own Documents folder holds the music Library, so books come
    // from a folder picked in Files, kept open by its bookmark.
    final picked = await PlatformBridge.pickIosDirectory();
    if (picked == null) return null;
    return (
      kind: AudiobookFolderKind.localPath,
      location: picked.path,
      name: null,
      bookmark: picked.bookmark.isEmpty ? null : picked.bookmark,
    );
  }
  final path = await pickDesktopDirectoryPath();
  if (path == null) return null;
  return (
    kind: AudiobookFolderKind.localPath,
    location: path,
    name: null,
    bookmark: null,
  );
}

enum _FolderPlace { device, network }

/// Asks where the folder is, lets the listener pick it and adds it, which
/// starts its scan. Returns the folder, or null when nothing was added.
Future<AudiobookFolder?> addAudiobookFolder(
  BuildContext context,
  WidgetRef ref,
) async {
  final place = await showAppModalBottomSheet<_FolderPlace>(
    context: context,
    useRootNavigator: true,
    builder: (sheet) => AppBottomSheet(
      title: sheet.l10n.audiobookAddFolder,
      child: SingleChildScrollView(
        child: AppSheetOptions(
          children: [
            AppSheetOption(
              leading: const AppIcon.adaptive(Icons.folder_outlined),
              title: Text(sheet.l10n.audiobookAddFolderOnDevice),
              subtitle: Text(sheet.l10n.audiobookAddFolderOnDeviceSubtitle),
              onTap: () => Navigator.pop(sheet, _FolderPlace.device),
            ),
            AppSheetOption(
              leading: const AppIcon.adaptive(Icons.cloud_outlined),
              title: Text(sheet.l10n.audiobookAddFolderOnNetwork),
              subtitle: Text(sheet.l10n.audiobookAddFolderOnNetworkSubtitle),
              onTap: () => Navigator.pop(sheet, _FolderPlace.network),
            ),
          ],
        ),
      ),
    ),
  );
  if (place == null || !context.mounted) return null;
  return switch (place) {
    _FolderPlace.device => addAudiobookDeviceFolder(context, ref),
    _FolderPlace.network => addAudiobookNetworkFolder(context, ref),
  };
}

/// Picks a folder of this device and adds it. Picking a folder that is
/// already there again renews the app's access to it and rescans it.
Future<AudiobookFolder?> addAudiobookDeviceFolder(
  BuildContext context,
  WidgetRef ref,
) async {
  final picker = ref.read(audiobookDevicePickerProvider);
  final notifier = ref.read(audiobooksProvider.notifier);
  final AudiobookPickedFolder? picked;
  try {
    picked = await picker(context);
  } catch (error) {
    if (context.mounted) {
      showAppSnackBar(
        context,
        content: Text(
          context.l10n.snackbarFolderPickerFailed(context.friendlyError(error)),
        ),
      );
    }
    return null;
  }
  if (picked == null || !context.mounted) return null;
  return _add(context, notifier, picked);
}

/// Browses the saved network storage for a folder and adds it.
Future<AudiobookFolder?> addAudiobookNetworkFolder(
  BuildContext context,
  WidgetRef ref,
) async {
  final notifier = ref.read(audiobooksProvider.notifier);
  final picked = await pushPage<AudiobookPickedFolder>(
    context,
    (_) => const AudiobookNetworkFolderScreen(),
  );
  if (picked == null || !context.mounted) return null;
  return _add(context, notifier, picked);
}

Future<AudiobookFolder?> _add(
  BuildContext context,
  AudiobooksNotifier notifier,
  AudiobookPickedFolder picked,
) async {
  try {
    // A folder already there is returned as it is, and scanned again.
    return await notifier.addFolder(
      kind: picked.kind,
      location: picked.location,
      name: picked.name,
      bookmark: picked.bookmark,
    );
  } catch (error) {
    if (context.mounted) {
      showAppSnackBar(
        context,
        content: Text(context.l10n.audiobookAddFolderFailed),
      );
    }
    return null;
  }
}
