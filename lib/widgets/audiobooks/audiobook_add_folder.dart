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
import 'package:mornye/theme/app_tokens.dart';
import 'package:mornye/utils/desktop_folders.dart';
import 'package:mornye/utils/saf_display_path.dart';
import 'package:mornye/widgets/app_alert_dialog.dart';
import 'package:mornye/widgets/app_bottom_sheet.dart';
import 'package:mornye/widgets/app_icon.dart';
import 'package:mornye/widgets/app_snack_bar.dart';
import 'package:mornye/widgets/settings_group.dart'
    show materialRefreshedLayout;
import 'package:mornye/widgets/sheet_pages.dart';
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
        final l10n = context.l10n;
        final open = await SheetFlow.choose<bool>(
          context,
          (_) => SheetQuestionPage(
            title: l10n.libraryStorageAccessRequired,
            content: Text(l10n.libraryStorageAccessMessage),
            confirmLabel: l10n.setupOpenSettings,
            cancelLabel: l10n.dialogCancel,
            removes: false,
          ),
          otherwise: () => showAppConfirmDialog(
            context,
            title: l10n.libraryStorageAccessRequired,
            message: l10n.libraryStorageAccessMessage,
            confirmLabel: l10n.setupOpenSettings,
            confirmIsDefault: true,
          ),
        );
        if (open == true) await openAppSettings();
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
/// starts its scan. Returns the folder, or null when nothing was added. In
/// the Material style it is one sheet, and Back from a server or the system's
/// picker is back to the two places.
Future<AudiobookFolder?> addAudiobookFolder(
  BuildContext context,
  WidgetRef ref,
) async {
  final picker = ref.read(audiobookDevicePickerProvider);
  final notifier = ref.read(audiobooksProvider.notifier);
  final AudiobookPickedFolder? picked;
  try {
    picked = await SheetFlow.run(context, (flow) async {
      BuildContext? page;
      final places = flow.step<_FolderPlace>(
        (context) {
          page = context;
          return const _FolderPlaces();
        },
        otherwise: () => showAppModalBottomSheet<_FolderPlace>(
          context: context,
          useRootNavigator: true,
          builder: (_) => const _FolderPlaces(),
        ),
      );
      while (true) {
        final place = await places.ask();
        if (place == null || !context.mounted) return null;
        final asker = page;
        final folder = switch (place) {
          _FolderPlace.device => await picker(
            asker != null && asker.mounted ? asker : context,
          ),
          _FolderPlace.network => await _browse(
            flow,
            otherwise: () => pushPage<AudiobookPickedFolder>(
              context,
              (_) => const AudiobookNetworkFolderScreen(),
            ),
          ),
        };
        if (folder != null || !flow.isOpen || page == null) return folder;
      }
    });
  } catch (error) {
    if (context.mounted) _pickerFailed(context, error);
    return null;
  }
  if (picked == null || !context.mounted) return null;
  return _add(context, notifier, picked);
}

/// The servers, or the folders of [place], one page for each level.
/// [otherwise] is the screen that has them all.
Future<AudiobookPickedFolder?> _browse(
  SheetFlow flow, {
  AudiobookNetworkPlace? place,
  Future<Object?> Function()? otherwise,
}) async {
  final level = flow.step<Object>(
    (_) => AudiobookNetworkFolderScreen.step(place: place),
    otherwise: otherwise,
  );
  while (true) {
    switch (await level.ask()) {
      case final AudiobookPickedFolder folder:
        return folder;
      case final AudiobookNetworkPlace inner:
        final folder = await _browse(flow, place: inner);
        if (folder != null || !flow.isOpen) return folder;
      default:
        return null;
    }
  }
}

class _FolderPlaces extends StatelessWidget {
  const _FolderPlaces();

  @override
  Widget build(BuildContext context) => AppBottomSheet(
    title: context.l10n.audiobookAddFolder,
    child: SingleChildScrollView(
      padding: EdgeInsets.only(
        bottom: materialRefreshedLayout(context) ? context.tokens.gapLg : 0,
      ),
      child: AppSheetOptions(
        children: [
          AppSheetOption(
            leading: const AppIcon.adaptive(Icons.folder_outlined),
            title: Text(context.l10n.audiobookAddFolderOnDevice),
            subtitle: Text(context.l10n.audiobookAddFolderOnDeviceSubtitle),
            onTap: () => SheetFlow.answer(context, _FolderPlace.device),
          ),
          AppSheetOption(
            leading: const AppIcon.adaptive(Icons.cloud_outlined),
            title: Text(context.l10n.audiobookAddFolderOnNetwork),
            subtitle: Text(context.l10n.audiobookAddFolderOnNetworkSubtitle),
            onTap: () => SheetFlow.answer(context, _FolderPlace.network),
          ),
        ],
      ),
    ),
  );
}

void _pickerFailed(BuildContext context, Object error) => showAppSnackBar(
  context,
  content: Text(
    context.l10n.snackbarFolderPickerFailed(context.friendlyError(error)),
  ),
);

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
    if (context.mounted) _pickerFailed(context, error);
    return null;
  }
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
