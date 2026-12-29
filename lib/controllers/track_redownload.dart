import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mornye/controllers/local_track_batch_actions.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/models/unified_library_item.dart';
import 'package:mornye/providers/download_queue_provider.dart';
import 'package:mornye/providers/extension_provider.dart';
import 'package:mornye/providers/missing_song_files_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/services/library_database.dart';
import 'package:mornye/services/local_track_redownload_service.dart';
import 'package:mornye/utils/logger.dart';
import 'package:mornye/widgets/app_snack_bar.dart';
import 'package:mornye/widgets/batch_progress_dialog.dart';
import 'package:mornye/widgets/download_service_picker.dart';
import 'package:mornye/widgets/sheet_pages.dart' show SheetFlow;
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
/// for any other selection. [onComplete] hears that the menu has closed.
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
    if (await redownloadTrack(context, ref, source)) onComplete?.call();
  };
}

/// Whether the person went back to the menu that started [flow].
bool _backAtMenu(SheetFlow flow) => flow.hasPages && flow.isOpen;

/// Confirms, finds the [songs] whose file is gone online again and queues the
/// reliable matches. An entry leaves once its song is downloaded; the songs
/// without a match keep theirs. False when the person went back to the menu
/// it started from.
Future<bool> redownloadMissingSongs(
  BuildContext context,
  List<LocalLibraryItem> songs, {
  VoidCallback? onQueued,
}) async {
  if (songs.isEmpty) return true;
  final container = ProviderScope.containerOf(context, listen: false);
  final l10n = context.l10n;
  final queue = container.read(downloadQueueProvider).items;
  final wanted = [
    for (final song in songs)
      if (!LocalTrackRedownloadService.isQueued(song, queue)) song,
  ];
  if (wanted.isEmpty) {
    showAppSnackBar(
      context,
      content: Text(l10n.downloadAgainAlreadyQueued(songs.length)),
    );
    return true;
  }
  return SheetFlow.run(context, (flow) async {
    final question = flow.question(
      title: l10n.downloadAgain,
      message: l10n.downloadAgainMessage(wanted.length),
      confirmLabel: l10n.downloadAgain,
    );
    while (await question.ask() ?? false) {
      if (!context.mounted) return true;
      void say(String message) {
        flow.close();
        if (context.mounted) showAppSnackBar(context, content: Text(message));
      }

      final settings = container.read(settingsProvider);
      final extensions = container.read(extensionProvider);
      final service = resolveEffectiveDownloadService(
        settings.defaultService,
        extensions,
      );
      if (service.isEmpty) {
        say(l10n.extensionsNoDownloadProvider);
        return true;
      }
      final includeExtensions =
          settings.useExtensionProviders &&
          extensions.extensions.any(
            (ext) => ext.enabled && ext.hasMetadataProvider,
          );
      final found = await BatchProgressDialog.find(
        context: context,
        flow: flow,
        title: l10n.downloadAgain,
        total: wanted.length,
        icon: Icons.download_outlined,
        action: (work) async {
          final matches = await matchLocalTracksForFlac(
            wanted,
            resolve: (item) => LocalTrackRedownloadService.resolveBestMatch(
              item,
              includeExtensions: includeExtensions,
            ),
            shouldStop: () => work.cancelled,
            onProgress: (index, item) => work.update(
              current: index + 1,
              detail: item.trackName,
              cover: item.coverPath,
            ),
          );
          if (work.cancelled) return null;
          if (matches.tracks.isEmpty) {
            work.failed = true;
            work.summary = l10n.downloadAgainNoMatch(wanted.length);
          }
          return matches;
        },
      );
      if (!context.mounted) return true;
      // Given up, it asks again; a dialog has no page before it.
      if (found == null) {
        if (flow.hasPages) continue;
        return true;
      }
      if (found.tracks.isEmpty) {
        say(l10n.downloadAgainNoMatch(wanted.length));
        return true;
      }

      void queueMatches(String service, String? quality) {
        container
            .read(downloadQueueProvider.notifier)
            .addIndividualTracksToQueue(
              found.tracks,
              service,
              qualityOverride: quality,
              replacesMissingFiles: [
                for (final item in found.items) item.filePath,
              ],
            );
        onQueued?.call();
        say(
          found.skipped == 0
              ? l10n.snackbarAddedTracksToQueue(found.tracks.length)
              : l10n.downloadAgainQueuedWithSkipped(
                  found.tracks.length,
                  found.skipped,
                ),
        );
      }

      if (!shouldShowBatchDownloadPicker(
        forceQualityPicker: false,
        askQualityBeforeDownload: settings.askQualityBeforeDownload,
        allowQualityVariants: settings.allowQualityVariants,
      )) {
        queueMatches(service, null);
        return true;
      }
      // Its sheet has the covers and their colour, so it is no page here.
      flow.close();
      DownloadServicePicker.show(
        context,
        trackName: l10n.tracksCount(found.tracks.length),
        covers: found.tracks.map((track) => track.coverUrl),
        onSelect: (quality, service) => queueMatches(service, quality),
      );
      return true;
    }
    return !_backAtMenu(flow);
  });
}

/// Confirms, finds [item] online again and queues the match the way a
/// download from search is queued. The existing file is left alone; the entry
/// of a file that is gone makes way for the new one. False when the person
/// went back to the menu it started from.
Future<bool> redownloadTrack(
  BuildContext context,
  WidgetRef ref,
  LocalLibraryItem item, {
  String? sourceTrackId,
}) async {
  final gone = await ref.read(missingSongFileCheckProvider)([item.filePath]);
  if (!context.mounted) return true;
  if (gone.isNotEmpty) return redownloadMissingSongs(context, [item]);
  return SheetFlow.run(context, (flow) async {
    final question = flow.question(
      title: context.l10n.trackRedownload,
      message: context.l10n.trackRedownloadConfirmMessage,
      confirmLabel: context.l10n.trackRedownload,
    );
    while (await question.ask() ?? false) {
      if (!context.mounted) return true;
      final settings = ref.read(settingsProvider);
      final extensions = ref.read(extensionProvider);
      final queue = ref.read(downloadQueueProvider).items;
      final plan = await BatchProgressDialog.find<TrackRedownloadPlan>(
        context: context,
        flow: flow,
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
      if (!context.mounted) return true;
      if (plan == null) {
        if (flow.hasPages) continue;
        return true;
      }

      final message = switch (plan.status) {
        TrackRedownloadStatus.noService =>
          context.l10n.extensionsNoDownloadProvider,
        TrackRedownloadStatus.noMatch => context.l10n.trackRedownloadNoMatch,
        TrackRedownloadStatus.alreadyQueued =>
          context.l10n.trackRedownloadAlreadyQueued,
        TrackRedownloadStatus.matched => null,
      };
      final match = plan.match;
      flow.close();
      if (message != null || match == null) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(message ?? context.l10n.trackRedownloadNoMatch),
          ),
        );
        return true;
      }
      // The song is in the Library already, so search would offer the picker
      // when quality variants are allowed. The new file never replaces the
      // old.
      downloadSingleTrack(
        context,
        ref,
        match,
        forceQualityPicker: settings.allowQualityVariants,
        keepBoth: true,
      );
      return true;
    }
    return !_backAtMenu(flow);
  });
}
