import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:audio_service/audio_service.dart' show MediaItem;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/models/unified_library_item.dart';
import 'package:mornye/models/track.dart';
import 'package:mornye/models/library_database_models.dart';
import 'package:mornye/providers/download_history_provider.dart';
import 'package:mornye/providers/local_library_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/services/link/features/link_library_lookup.dart';
import 'package:mornye/services/link/features/link_save_offline.dart'
    show LinkOfflineProgress;
import 'package:mornye/providers/deleted_library_files.dart';
import 'package:mornye/services/network_storage_service.dart';
import 'package:mornye/utils/file_access.dart' show deleteFile, fileExists;
import 'package:mornye/widgets/app_alert_dialog.dart';
import 'package:mornye/providers/network_offline_provider.dart';
import 'package:mornye/services/network_offline_saver.dart';
import 'package:mornye/widgets/desktop/context_menu.dart';
import 'package:mornye/widgets/app_bottom_sheet.dart';
import 'package:mornye/widgets/app_progress_indicator.dart';
import 'package:mornye/widgets/app_snack_bar.dart';
import 'package:mornye/widgets/app_icon.dart';
import 'package:mornye/widgets/link/link_library_actions.dart';
import 'package:mornye/widgets/picture_sheet/picture_sheet.dart';
import 'package:mornye/widgets/picture_sheet/songs_picture.dart';
import 'package:mornye/widgets/settings_group.dart'
    show materialRefreshedLayout;
import 'package:mornye/services/link/link_library_jobs.dart';

export 'package:mornye/services/network_offline_saver.dart'
    show canSaveNetworkOfflineSource;

String offlineDeviceFilterLabel(BuildContext context) =>
    switch (defaultTargetPlatform) {
      TargetPlatform.iOS => context.l10n.offlineOnIPhone,
      TargetPlatform.android => context.l10n.offlineOnPhone,
      _ => context.l10n.offlineOnDevice,
    };

Future<void> savePlayingNetworkOffline(
  BuildContext context,
  WidgetRef ref,
  MediaItem media,
) async {
  final source = media.extras?['source']?.toString() ?? '';
  if (!source.startsWith('network://')) return;
  final history = await ref
      .read(downloadHistoryProvider.notifier)
      .getByFilePathAsync(source);
  if (!context.mounted) return;
  final local = history == null
      ? await ref.read(localLibraryProvider.notifier).getById(media.id)
      : null;
  if (!context.mounted) return;
  await saveNetworkOffline(context, ref, [
    if (history != null)
      UnifiedLibraryItem.fromDownloadHistory(history)
    else
      UnifiedLibraryItem.fromLocalLibrary(
        local ??
            LocalLibraryItem(
              id: media.id,
              filePath: source,
              trackName: media.title,
              artistName: media.artist ?? '',
              albumName: media.album ?? '',
              coverPath: media.artUri?.toString(),
              duration: media.duration?.inSeconds,
              format: media.extras?['format']?.toString(),
              scannedAt: DateTime.now(),
            ),
      ),
  ]);
}

String? offlineAvailabilityLabel(
  BuildContext context,
  UnifiedLibraryItem item,
) {
  if (item.historyItem?.originFilePath != null) {
    return item.historyItem!.originAvailable
        ? context.l10n.offlineServerAndDevice
        : context.l10n.offlineDeviceOnly;
  }
  return item.filePath.startsWith('network://')
      ? context.l10n.offlineServerOnly
      : null;
}

Future<void> deleteOfflineServerCopies(
  BuildContext context,
  WidgetRef ref,
  List<UnifiedLibraryItem> items,
) async {
  final origins = {
    for (final item in items)
      if (item.historyItem?.originFilePath case final String origin) origin,
  };
  if (origins.isEmpty) return;
  for (final item in items) {
    if (!await fileExists(item.filePath)) {
      if (context.mounted) {
        showAppSnackBar(
          context,
          content: Text(context.l10n.offlineCopyUnavailable),
        );
      }
      return;
    }
  }
  if (!context.mounted) return;
  final container = ProviderScope.containerOf(context, listen: false);
  final originalItems = [
    for (final item in items)
      if (item.historyItem case final history?
          when history.originFilePath != null)
        UnifiedLibraryItem.fromLocalLibrary(
          LocalLibraryItem.fromJson({
            ...history.toJson(),
            'filePath': history.originFilePath,
            'coverPath': history.coverUrl,
            'scannedAt': history.downloadedAt.toIso8601String(),
          }),
        ),
  ];
  if (hasLinkLibrarySongs(container, originalItems)) {
    await runLinkLibraryAction(
      context,
      container,
      originalItems,
      LinkLibraryAction.delete,
    );
    return;
  }
  final storage = NetworkStorageService.instance;
  for (final origin in origins) {
    if (!await storage.canDeleteFile(origin)) {
      if (context.mounted) {
        showAppSnackBar(
          context,
          content: Text(context.l10n.offlineServerReadOnly),
        );
      }
      return;
    }
  }
  if (!context.mounted ||
      !await showAppConfirmDialog(
        context,
        title: context.l10n.offlineDeleteServer,
        message: context.l10n.offlineDeleteServerMessage,
        confirmLabel: context.l10n.dialogDelete,
        destructive: true,
        cancelIsDefault: true,
      )) {
    return;
  }
  final deleted = <String>[];
  for (final origin in origins) {
    try {
      if (await deleteFile(origin)) deleted.add(origin);
    } catch (_) {
      // Keep failed sources indexed; never touch the independent local path.
    }
  }
  await removeDeletedLibraryFileEntries(container, deleted);
  if (deleted.isNotEmpty) {
    await container.read(downloadHistoryProvider.notifier).reloadFromStorage();
  }
  if (context.mounted) {
    showAppSnackBar(
      context,
      content: Text(
        deleted.length == origins.length
            ? context.l10n.snackbarDeletedTracks(deleted.length)
            : context.l10n.snackbarDeleteTracksFailed(
                origins.length - deleted.length,
              ),
      ),
    );
  }
}

Future<void> saveNetworkOffline(
  BuildContext context,
  WidgetRef ref,
  List<UnifiedLibraryItem> items,
) async {
  final controller = ref.read(networkOfflineProvider.notifier);
  final root = Navigator.of(context, rootNavigator: true).context;
  final running = ref.read(networkOfflineProvider) != null;
  if (!running) {
    if (!items.any((item) => networkOfflineOrigin(item) != null)) {
      showAppSnackBar(context, content: Text(context.l10n.offlineNoSongs));
      return;
    }
    final messenger = ScaffoldMessenger.of(context);
    final l10n = context.l10n;
    unawaited(() async {
      try {
        final result = await controller.save(items);
        if (result != null && messenger.mounted) {
          messenger.showSnackBar(
            SnackBar(
              content: Text(
                result.cancelled
                    ? l10n.linkSaveToPhoneCancelled
                    : l10n.offlineResult(
                        result.saved,
                        result.skipped,
                        result.failed,
                      ),
              ),
            ),
          );
        }
      } catch (_) {
        if (messenger.mounted) {
          messenger.showSnackBar(SnackBar(content: Text(l10n.offlineFailed)));
        }
      }
    }());
  }
  if (!root.mounted) return;
  if (materialRefreshedLayout(root)) {
    await showPictureSheet<void>(
      context: root,
      builder: (_) => _OfflineProgress(alreadyRunning: running),
    );
    return;
  }
  await showAppBottomSheet<void>(
    context: root,
    useRootNavigator: true,
    title: root.l10n.offlineSaving,
    builder: (_) => _OfflineProgress(alreadyRunning: running),
  );
}

/// The refreshed Material progress sheet of a save or an upload. Closing it
/// leaves the work running.
class NetworkProgressPrompt extends StatelessWidget {
  const NetworkProgressPrompt({
    super.key,
    required this.title,
    this.message,
    required this.progress,
    required this.onCancel,
  });

  final String title;
  final String? message;
  final LinkOfflineProgress? progress;
  final VoidCallback onCancel;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final progress = this.progress;
    final done = progress?.done ?? 0;
    final total = progress?.total ?? 0;
    final song = progress?.title ?? '';
    return PictureSheet(
      picture: SongsPicture(current: done, total: total),
      moment: SheetMoment.working,
      words: SheetWords(
        id: title,
        title: title,
        text: message ?? (song.isEmpty ? ' ' : song),
        textLines: message == null ? 1 : null,
        body: SheetProgress(
          value: progress?.fraction,
          label: total > 1 ? l10n.liveActivityOf('$done', '$total') : null,
          semanticsLabel: title,
        ),
        actions: [
          SheetAction(
            l10n.batchRunInBackground,
            () => Navigator.of(context).pop(),
            tone: SheetActionTone.tonal,
          ),
          SheetAction.quiet(l10n.actionStop, onCancel),
        ],
      ),
    );
  }
}

class _OfflineProgress extends ConsumerStatefulWidget {
  const _OfflineProgress({required this.alreadyRunning});

  /// Opened for songs an earlier save keeps waiting: they were not added.
  final bool alreadyRunning;

  @override
  ConsumerState<_OfflineProgress> createState() => _OfflineProgressState();
}

class _OfflineProgressState extends ConsumerState<_OfflineProgress> {
  bool _closing = false;

  @override
  Widget build(BuildContext context) {
    final progress = ref.watch(networkOfflineProvider);
    if (progress == null && !_closing) {
      _closing = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && ModalRoute.of(context)?.isCurrent == true) {
          Navigator.of(context).pop();
        }
      });
    }
    void cancel() => ref.read(networkOfflineProvider.notifier).cancel();
    final message = widget.alreadyRunning
        ? context.l10n.offlineAlreadySaving
        : null;
    if (materialRefreshedLayout(context)) {
      return NetworkProgressPrompt(
        title: context.l10n.offlineSaving,
        message: message,
        progress: progress,
        onCancel: cancel,
      );
    }
    return Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (message != null) ...[Text(message), const SizedBox(height: 16)],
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

/// The header action that keeps [items] offline, or null when none of them
/// is on network storage.
ContextMenuAction? networkOfflineItemsAction(
  BuildContext context,
  WidgetRef ref,
  List<UnifiedLibraryItem> items,
) {
  if (!items.any((item) => networkOfflineOrigin(item) != null)) return null;
  return ContextMenuAction(
    icon: Icons.download_for_offline_outlined,
    label: context.l10n.offlineSave,
    kind: MenuKind.asks,
    onSelected: () => saveNetworkOffline(context, ref, items),
  );
}

ContextMenuAction networkOfflineTracksAction(
  BuildContext context,
  WidgetRef ref,
  List<Track> tracks,
) => ContextMenuAction(
  icon: Icons.download_for_offline_outlined,
  label: context.l10n.offlineSave,
  kind: MenuKind.asks,
  onSelected: () async {
    final items = await linkLibraryItemsFor(
      tracks,
      includeLocal: ref.read(settingsProvider).localLibraryEnabled,
    );
    if (context.mounted) {
      await saveNetworkOffline(context, ref, items);
    }
  },
);

class OfflineAvailabilityCover extends StatelessWidget {
  const OfflineAvailabilityCover({
    super.key,
    required this.item,
    required this.child,
    this.inset = 0,
  });
  final UnifiedLibraryItem item;
  final Widget child;

  /// Distance from the cover's bottom start corner, which stays free of the
  /// source and play overlays on a grid card.
  final double inset;

  /// The badge alone, placed in a [Stack] as it sits over [child]. A cover
  /// in flight carries the picture and lets this go, apart from each other.
  Widget get badge => OfflineAvailabilityBadge(item: item, inset: inset);

  @override
  Widget build(BuildContext context) {
    final label = offlineAvailabilityLabel(context, item);
    if (label == null) return child;
    // The label rides on the badge, so a long press on the picture stays
    // the cell's.
    return Stack(
      children: [
        child,
        OfflineAvailabilityBadge(item: item, inset: inset, tooltip: true),
      ],
    );
  }
}

/// Where a song of a server is kept, as a small mark in a cover's bottom
/// start corner. Nothing for a song that is only on this device.
class OfflineAvailabilityBadge extends StatelessWidget {
  const OfflineAvailabilityBadge({
    super.key,
    required this.item,
    this.inset = 0,
    this.tooltip = false,
  });

  final UnifiedLibraryItem item;
  final double inset;

  /// Shows the label on hover or a long press on the badge; a mark in flight
  /// needs none.
  final bool tooltip;

  @override
  Widget build(BuildContext context) {
    final label = offlineAvailabilityLabel(context, item);
    if (label == null) return const SizedBox.shrink();
    final local = item.historyItem?.originFilePath != null;
    final colors = Theme.of(context).colorScheme;
    final mark = DecoratedBox(
      decoration: BoxDecoration(
        color: colors.secondaryContainer,
        shape: BoxShape.circle,
      ),
      child: Padding(
        padding: const EdgeInsets.all(3),
        child: AppIcon.adaptive(
          local ? Icons.offline_pin : Icons.cloud,
          size: 14,
          fill: 1,
          color: colors.onSecondaryContainer,
          semanticLabel: label,
        ),
      ),
    );
    return PositionedDirectional(
      bottom: inset,
      start: inset,
      child: tooltip ? Tooltip(message: label, child: mark) : mark,
    );
  }
}
