import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/models/unified_library_item.dart';
import 'package:mornye/providers/download_queue_provider.dart';
import 'package:mornye/providers/extension_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/services/library_database.dart';
import 'package:mornye/services/local_track_redownload_service.dart';
import 'package:mornye/utils/logger.dart';
import 'package:mornye/widgets/app_alert_dialog.dart';
import 'package:mornye/widgets/batch_progress_dialog.dart';
import 'package:mornye/widgets/track_detail_actions.dart';

final _log = AppLogger('TrackRedownload');

/// The file behind [item] as a Library item that can be searched again, or
/// null when it has none. Network songs are left to the song page, which knows
/// whether the share can be written.
LocalLibraryItem? redownloadSourceOf(UnifiedLibraryItem item) {
  if (item.filePath.startsWith('network://')) return null;
  final local = item.localItem;
  if (local != null) return local;
  final track = item.historyItem;
  if (track == null) return null;
  return LocalLibraryItem.fromJson({
    ...track.toJson(),
    'scannedAt': track.downloadedAt.toIso8601String(),
  });
}

/// Re-download for a selection of exactly one song, as a menu action; null
/// for any other selection.
VoidCallback? redownloadActionFor(
  BuildContext context,
  WidgetRef ref,
  List<UnifiedLibraryItem> items, {
  VoidCallback? onComplete,
}) {
  if (items.length != 1) return null;
  final source = redownloadSourceOf(items.single);
  if (source == null) return null;
  return () async {
    await redownloadTrack(context, ref, source);
    onComplete?.call();
  };
}

/// Confirms, finds [item] online again and queues the match the way a
/// download from search is queued. The existing file is left alone.
Future<void> redownloadTrack(
  BuildContext context,
  WidgetRef ref,
  LocalLibraryItem item, {
  String? sourceTrackId,
}) async {
  final confirmed = await showAppConfirmDialog(
    context,
    title: context.l10n.trackRedownload,
    message: context.l10n.trackRedownloadConfirmMessage,
    confirmLabel: context.l10n.trackRedownload,
  );
  if (!confirmed || !context.mounted) return;

  final settings = ref.read(settingsProvider);
  final extensions = ref.read(extensionProvider);
  final queue = ref.read(downloadQueueProvider).items;
  final plan = await BatchProgressDialog.run<TrackRedownloadPlan?>(
    context: context,
    title: context.l10n.trackRedownload,
    total: 1,
    icon: Icons.download_outlined,
    action: (work) async {
      work.update(current: 1, detail: item.trackName);
      TrackRedownloadPlan result;
      try {
        result = await LocalTrackRedownloadService.planRedownload(
          item,
          settings: settings,
          extensionState: extensions,
          queue: queue,
          sourceTrackId: sourceTrackId,
        );
      } catch (error) {
        _log.w('Re-download lookup failed for ${item.id}: $error');
        result = const TrackRedownloadPlan(TrackRedownloadStatus.noMatch);
      }
      return work.cancelled ? null : result;
    },
  );
  if (plan == null || !context.mounted) return;

  final message = switch (plan.status) {
    TrackRedownloadStatus.noService =>
      context.l10n.extensionsNoDownloadProvider,
    TrackRedownloadStatus.noMatch => context.l10n.trackRedownloadNoMatch,
    TrackRedownloadStatus.alreadyQueued =>
      context.l10n.trackRedownloadAlreadyQueued,
    TrackRedownloadStatus.matched => null,
  };
  final match = plan.match;
  if (message != null || match == null) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message ?? context.l10n.trackRedownloadNoMatch)),
    );
    return;
  }
  // The song is in the Library already, so search would offer the picker
  // when quality variants are allowed. The new file never replaces the old.
  downloadSingleTrack(
    context,
    ref,
    match,
    forceQualityPicker: settings.allowQualityVariants,
    keepBoth: true,
  );
}
