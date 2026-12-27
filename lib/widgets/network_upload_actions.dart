import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/models/unified_library_item.dart';
import 'package:mornye/providers/network_offline_provider.dart';
import 'package:mornye/providers/network_upload_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/screens/network_storage_screen.dart';
import 'package:mornye/services/network_library_upload.dart';
import 'package:mornye/services/network_storage_service.dart';
import 'package:mornye/widgets/app_alert_dialog.dart' show showPromptSheet;
import 'package:mornye/widgets/app_bottom_sheet.dart';
import 'package:mornye/widgets/desktop/context_menu.dart';
import 'package:mornye/widgets/app_icon.dart';
import 'package:mornye/widgets/app_progress_indicator.dart';
import 'package:mornye/widgets/app_snack_bar.dart';
import 'package:mornye/widgets/network_offline_actions.dart'
    show NetworkProgressPrompt;
import 'package:mornye/widgets/sheet_pages.dart';
import 'package:mornye/widgets/track_card.dart';

/// Whether "Upload to network storage" applies to [items]: some are files on
/// this device and a saved connection accepts uploads. [connections] is the
/// [networkUploadConnectionsProvider] value, null while it loads.
bool networkUploadOffered(
  List<NetworkConnection>? connections,
  Iterable<UnifiedLibraryItem> items,
) => (connections?.isNotEmpty ?? false) && items.any(canUploadLibraryItem);

/// Asks where to upload [items], then uploads them with the progress sheet.
/// While an upload runs, it shows that upload's progress instead.
Future<void> uploadToNetworkStorage(
  BuildContext context,
  WidgetRef ref,
  List<UnifiedLibraryItem> items,
) => SheetFlow.run(context, (flow) => _upload(flow, context, items));

Future<void> _upload(
  SheetFlow flow,
  BuildContext context,
  List<UnifiedLibraryItem> items,
) async {
  // Menus and selection bars close as this starts, so their ref may go.
  final container = ProviderScope.containerOf(context, listen: false);
  final root = Navigator.of(context, rootNavigator: true).context;
  if (container.read(networkUploadProvider)?.running != true) {
    if (!items.any(canUploadLibraryItem)) {
      showAppSnackBar(
        context,
        content: Text(context.l10n.networkUploadNoSongs),
      );
      return;
    }
    final folder = await _chooseFolder(flow, root, container);
    if (folder == null || !root.mounted) return;
    final messenger = ScaffoldMessenger.of(root);
    final l10n = root.l10n;
    final controller = container.read(networkUploadProvider.notifier);
    unawaited(() async {
      NetworkUploadResult? result;
      Object? error;
      try {
        result = await controller.upload(items, folder);
        if (result == null) return;
      } catch (e) {
        error = e;
      }
      if (messenger.mounted) {
        messenger.showSnackBar(
          SnackBar(
            content: Text(
              networkUploadOutcome(l10n, result: result, error: error),
            ),
          ),
        );
      }
    }());
  }
  if (!root.mounted) return;
  await flow
      .step<void>(
        (_) => const _UploadProgress(),
        otherwise: () => showNetworkUploadProgress(root),
      )
      .ask();
  if (!root.mounted || container.read(networkUploadProvider)?.running != true) {
    return;
  }
  // Closed while it runs: the upload goes on, and this leads back to it.
  showAppSnackBar(
    root,
    content: Text(root.l10n.networkUploadContinues),
    action: SnackBarAction(
      label: root.l10n.networkUploadView,
      onPressed: () {
        if (root.mounted) unawaited(showNetworkUploadProgress(root));
      },
    ),
  );
}

/// The progress sheet of the running upload, with Cancel. It closes by
/// itself when the upload ends; closing it earlier leaves the upload running.
Future<void> showNetworkUploadProgress(BuildContext context) =>
    materialRefreshedLayout(context)
    ? showPromptSheet<void>(
        context: context,
        builder: (_) => const _UploadProgress(),
      )
    : showAppBottomSheet<void>(
        context: context,
        useRootNavigator: true,
        title: context.l10n.networkUploading,
        builder: (_) => const _UploadProgress(),
      );

/// How an upload ended, as its snackbar and the Network storage page say:
/// its counts, that it was stopped, or why it failed as a whole.
String networkUploadOutcome(
  AppLocalizations l10n, {
  NetworkUploadResult? result,
  Object? error,
}) {
  if (result != null) {
    return result.cancelled
        ? l10n.networkUploadCancelled
        : l10n.networkUploadResult(result.saved, result.skipped, result.failed);
  }
  return error is NetworkUploadReadOnly
      ? l10n.networkUploadReadOnly
      : l10n.networkUploadFailed;
}

/// The network download destination when it accepts uploads, or a folder of
/// the connection the person browses. Null when cancelled.
Future<String?> _chooseFolder(
  SheetFlow flow,
  BuildContext context,
  ProviderContainer container,
) async {
  final List<NetworkConnection> connections;
  try {
    connections = await container.read(networkUploadConnectionsProvider.future);
  } catch (_) {
    if (context.mounted) {
      showAppSnackBar(context, content: Text(context.l10n.networkUploadFailed));
    }
    return null;
  }
  if (!context.mounted) return null;
  if (connections.isEmpty) {
    showAppSnackBar(context, content: Text(context.l10n.networkUploadReadOnly));
    return null;
  }
  final settings = container.read(settingsProvider);
  final destination =
      canUploadToNetworkFolder(settings.networkDownloadFolder, connections)
      ? settings.networkDownloadFolder
      : null;
  final title = context.l10n.networkUpload;
  final places = flow.step<Object>(
    (_) => AppBottomSheet(
      title: title,
      child: SingleChildScrollView(
        child: Builder(
          builder: (sheetContext) => Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              AppSheetOptions(
                children: [
                  if (destination != null)
                    AppSheetOption(
                      leading: const AppIcon.adaptive(Icons.download_outlined),
                      title: Text(settings.networkDownloadLabel),
                      subtitle: Text(
                        sheetContext.l10n.networkDownloadDestination,
                      ),
                      onTap: () => SheetFlow.answer(sheetContext, destination),
                    ),
                  for (final connection in connections)
                    AppSheetOption(
                      leading: const AppIcon.adaptive(Icons.dns_outlined),
                      title: Text(connection.name),
                      subtitle: Text(
                        sheetContext.l10n.networkUploadChooseFolder,
                      ),
                      trailing: const RowChevron(size: 24),
                      onTap: () => SheetFlow.answer(sheetContext, connection),
                    ),
                ],
              ),
              const SizedBox(height: 8),
            ],
          ),
        ),
      ),
    ),
  );
  while (true) {
    final choice = await places.ask();
    if (choice is String) return choice;
    if (choice is! NetworkConnection || !context.mounted) return null;
    final folder = await browseNetworkUploadFolder(
      context,
      choice,
      service: container.read(networkOfflineStorageProvider),
    );
    // Back from the server's folders leads to the list of servers.
    if (folder != null || !flow.isOpen || !context.mounted) return folder;
    if (!materialRefreshedLayout(context)) return null;
  }
}

class _UploadProgress extends ConsumerStatefulWidget {
  const _UploadProgress();

  @override
  ConsumerState<_UploadProgress> createState() => _UploadProgressState();
}

class _UploadProgressState extends ConsumerState<_UploadProgress> {
  bool _closing = false;

  @override
  Widget build(BuildContext context) {
    final status = ref.watch(networkUploadProvider);
    final progress = status != null && status.running ? status.progress : null;
    if (progress == null && !_closing) {
      _closing = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && ModalRoute.of(context)?.isCurrent == true) {
          Navigator.of(context).pop();
        }
      });
    }
    void cancel() => ref.read(networkUploadProvider.notifier).cancel();
    if (materialRefreshedLayout(context)) {
      return NetworkProgressPrompt(
        title: context.l10n.networkUploading,
        icon: Icons.cloud_upload_outlined,
        progress: progress,
        onCancel: cancel,
      );
    }
    return Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            progress?.title ?? '',
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
          ),
          const SizedBox(height: 16),
          AppProgressIndicator.linear(value: progress?.fraction),
          const SizedBox(height: 8),
          Text('${progress?.done ?? 0} / ${progress?.total ?? 0}'),
          const SizedBox(height: 16),
          AppSheetOption(title: Text(context.l10n.dialogCancel), onTap: cancel),
        ],
      ),
    );
  }
}

/// The album header action: uploads the album's songs on this device.
/// The header action that uploads [items], or null where
/// [networkUploadOffered] says no. Call it in a build: it watches the
/// saved connections.
ContextMenuAction? networkUploadAction(
  BuildContext context,
  WidgetRef ref,
  List<UnifiedLibraryItem> items,
) {
  final connections = ref.watch(networkUploadConnectionsProvider).value;
  if (!networkUploadOffered(connections, items)) return null;
  return ContextMenuAction(
    icon: Icons.cloud_upload_outlined,
    label: context.l10n.networkUpload,
    kind: MenuKind.send,
    hosted: true,
    onSelected: () => uploadToNetworkStorage(context, ref, items),
  );
}
