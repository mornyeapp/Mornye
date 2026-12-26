import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mornye/controllers/track_redownload.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/models/library_database_models.dart';
import 'package:mornye/models/unified_library_item.dart';
import 'package:mornye/providers/missing_song_files_provider.dart';
import 'package:mornye/providers/music_player_provider.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/widgets/app_snack_bar.dart';
import 'package:mornye/widgets/device_transfer_sheet.dart';
import 'package:mornye/widgets/hires_batch_check_sheet.dart';
import 'package:mornye/widgets/link/link_actions.dart';
import 'package:mornye/widgets/link/link_download_to_host.dart';
import 'package:mornye/widgets/playlist_picker_sheet.dart';
import 'package:mornye/widgets/selection_action_button.dart';
import 'package:mornye/services/network_offline_saver.dart';
import 'package:mornye/widgets/network_offline_actions.dart';
import 'package:mornye/providers/network_upload_provider.dart';
import 'package:mornye/widgets/network_upload_actions.dart';

/// Collection actions stay separate from actions that modify audio files.
class LibrarySelectionPlaybackActions extends ConsumerWidget
    implements SelectionActionSource {
  const LibrarySelectionPlaybackActions({
    super.key,
    required this.items,
    required this.onClose,
  });

  final List<UnifiedLibraryItem> items;
  final VoidCallback onClose;

  @override
  List<SelectionActionButton> selectionActions(
    BuildContext context,
    WidgetRef ref,
  ) {
    final colors = Theme.of(context).colorScheme;
    final showPlayer = ref.watch(playerUiEnabledProvider);
    final gone = ref.watch(missingSongFilesProvider);
    ref
        .read(missingSongFilesProvider.notifier)
        .look(items.map((item) => item.filePath));
    final missing = gone.isEmpty
        ? const <LocalLibraryItem>[]
        : [
            for (final item in items)
              if (gone.contains(item.filePath)) ?redownloadSourceOf(item),
          ];
    final actions = <SelectionActionButton>[
      if (items.any((item) => networkOfflineOrigin(item) != null))
        SelectionActionButton(
          id: SelectionActionId.saveOffline,
          icon: Icons.download_for_offline_outlined,
          label: context.l10n.offlineSave,
          colorScheme: colors,
          onPressed: () {
            final root = Navigator.of(context, rootNavigator: true).context;
            unawaited(saveNetworkOffline(root, ref, items));
            onClose();
          },
        ),
      if (networkUploadOffered(
        ref.watch(networkUploadConnectionsProvider).value,
        items,
      ))
        SelectionActionButton(
          id: SelectionActionId.upload,
          icon: Icons.cloud_upload_outlined,
          label: context.l10n.networkUpload,
          colorScheme: colors,
          onPressed: () {
            final root = Navigator.of(context, rootNavigator: true).context;
            unawaited(uploadToNetworkStorage(root, ref, items));
            onClose();
          },
        ),
      SelectionActionButton(
        id: SelectionActionId.addToPlaylist,
        icon: Icons.playlist_add,
        label: context.l10n.collectionAddToPlaylist,
        colorScheme: colors,
        onPressed: items.isEmpty
            ? null
            : () {
                final tracks = items.map((item) => item.toTrack()).toList();
                final navigatorContext = Navigator.of(
                  context,
                  rootNavigator: true,
                ).context;
                onClose();
                showAddTracksToPlaylistSheet(navigatorContext, ref, tracks);
              },
      ),
      for (final next in showPlayer ? [true, false] : const <bool>[])
        SelectionActionButton(
          id: next ? SelectionActionId.playNext : SelectionActionId.addToQueue,
          icon: next ? Icons.playlist_play : Icons.queue_music,
          label: next
              ? context.l10n.trackPlayNext
              : context.l10n.trackAddToQueue,
          colorScheme: colors,
          onPressed: items.isEmpty
              ? null
              : () async {
                  final root = Navigator.of(
                    context,
                    rootNavigator: true,
                  ).context;
                  final controller = ref.read(musicPlayerControllerProvider);
                  await enqueueLibraryItemsWithFeedback(
                    root,
                    controller,
                    items,
                    playNext: next,
                  );
                  if (context.mounted) onClose();
                },
        ),
      // Copying songs to or from the paired computer (Mornye Link).
      ...linkTransferSelectionActions(
        context,
        ref,
        items,
        onClose: onClose,
      ).whereType<SelectionActionButton>(),
      // Downloading the chosen songs on the host that runs downloads.
      ?linkDownloadToHostSelectionAction(
        context,
        ref,
        tracks: () => [for (final item in items) item.toTrack()],
        count: items.length,
        colorScheme: colors,
        onDone: onClose,
      ),
      if (hiResCheckableItems(items).isNotEmpty)
        SelectionActionButton(
          id: SelectionActionId.hiResCheck,
          icon: Icons.verified_outlined,
          label: context.l10n.hiResBatchAction,
          colorScheme: colors,
          group: SelectionActionGroup.file,
          onPressed: () {
            final root = Navigator.of(context, rootNavigator: true).context;
            onClose();
            unawaited(showHiResBatchCheckSheet(root, items));
          },
        ),
      if (missing.isNotEmpty)
        SelectionActionButton(
          id: SelectionActionId.downloadAgain,
          icon: Icons.download_outlined,
          label: '${context.l10n.downloadAgain} (${missing.length})',
          colorScheme: colors,
          group: SelectionActionGroup.file,
          onPressed: () => redownloadMissingSongs(
            Navigator.of(context, rootNavigator: true).context,
            missing,
            onQueued: () {
              if (context.mounted) onClose();
            },
          ),
        ),
      if (deviceTransferAction(context, items, onDone: onClose)
          case final action?)
        SelectionActionButton(
          id: SelectionActionId.transferToDevice,
          icon: action.icon,
          label: action.label,
          colorScheme: colors,
          onPressed: action.onSelected,
        ),
    ];
    return actions;
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final actions = selectionActions(context, ref);
    return LayoutBuilder(
      builder: (context, constraints) => Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final action in actions)
              if (isDesktopPlatform)
                action
              else
                SizedBox(
                  width: actions.length.isOdd && action == actions.last
                      ? constraints.maxWidth
                      : (constraints.maxWidth - 8) / 2,
                  child: action,
                ),
          ],
        ),
      ),
    );
  }
}

/// Queues [items] and confirms it on [context], as the queue swipe does.
Future<void> enqueueLibraryItemsWithFeedback(
  BuildContext context,
  MusicPlayerController controller,
  List<UnifiedLibraryItem> items, {
  required bool playNext,
}) async {
  try {
    await controller.enqueueLibraryItems(items, playNext: playNext);
  } catch (error) {
    if (context.mounted) showCannotOpenFileSnackBar(context, error);
    return;
  }
  if (!context.mounted) return;
  showAppSnackBar(
    context,
    content: Text(
      playNext
          ? context.l10n.snackbarPlayingNext
          : context.l10n.snackbarAddedToQueueGeneric,
    ),
  );
}
