import 'package:material_ui/material_ui.dart';
import 'package:mornye/widgets/app_alert_dialog.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/models/library_database_models.dart';
import 'package:mornye/models/track.dart';
import 'package:mornye/models/download_item.dart';
import 'package:mornye/providers/download_queue_provider.dart';
import 'package:mornye/providers/extension_provider.dart';
import 'package:mornye/providers/library_collections_provider.dart';
import 'package:mornye/providers/local_library_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/adaptive_layout.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/utils/logger.dart';
import 'package:mornye/utils/string_utils.dart';
import 'package:mornye/widgets/download_service_picker.dart';
import 'package:mornye/widgets/app_snack_bar.dart';
import 'package:mornye/widgets/desktop/track_table.dart';
import 'package:mornye/widgets/link/link_download_to_host.dart';
import 'package:mornye/widgets/view_queue_snackbar_action.dart';

/// Shared single-track "add to queue" flow for detail screens: shows the
/// quality/service picker when the user opted into it, otherwise resolves
/// the default service and enqueues directly.
void downloadSingleTrack(
  BuildContext context,
  WidgetRef ref,
  Track track, {
  String? recommendedService,
  String? playlistName,
  int? playlistPosition,
  bool forceQualityPicker = false,

  /// Saves beside an existing file of the same name instead of skipping.
  bool keepBoth = false,
}) {
  final settings = ref.read(settingsProvider);

  void notifyQueued() {
    showAddedToQueueSnackBar(context, track.name);
  }

  if (settings.askQualityBeforeDownload || forceQualityPicker) {
    // A context menu may be disposed before the quality picker is submitted.
    final container = ProviderScope.containerOf(context, listen: false);
    final root = Navigator.of(context, rootNavigator: true).context;
    DownloadServicePicker.show(
      context,
      trackName: track.name,
      artistName: track.artistName,
      // The picker loads its cover over http only.
      coverUrl: normalizeRemoteHttpUrl(track.coverUrl),
      recommendedService: recommendedService,
      onSelect: (quality, service) {
        container
            .read(downloadQueueProvider.notifier)
            .addToQueue(
              track,
              service,
              qualityOverride: quality,
              playlistName: playlistName,
              playlistPosition: playlistPosition,
              keepBoth: keepBoth,
            );
        notifyQueued();
      },
      onSelectOnHost: (quality, service) {
        final host = readLinkDownloadHostIn(container);
        if (host == null) return;
        linkSendTracksToHost(
          root,
          host,
          [track],
          service: service,
          quality: quality,
          playlistName: playlistName,
        );
      },
    );
  } else {
    final extensionState = ref.read(extensionProvider);
    final service = resolveEffectiveDownloadService(
      settings.defaultService,
      extensionState,
    );
    if (service.isEmpty) {
      if (!context.mounted) return;
      showAppSnackBar(
        context,
        content: Text(context.l10n.extensionsNoDownloadProvider),
      );
      return;
    }
    ref
        .read(downloadQueueProvider.notifier)
        .addToQueue(
          track,
          service,
          playlistName: playlistName,
          playlistPosition: playlistPosition,
          keepBoth: keepBoth,
        );
    notifyQueued();
  }
}

/// Shared "download all" confirmation dialog for detail screens
/// (album/playlist/library-folder).
void confirmDownloadAllDialog(
  BuildContext context,
  int trackCount,
  VoidCallback onConfirm,
) {
  if (trackCount == 0) return;
  showAppDialog<void>(
    context: context,
    builder: (dialogContext) {
      return AppAlertDialog(
        title: Text(context.l10n.dialogDownloadAllTitle),
        content: Text(context.l10n.dialogDownloadAllMessage(trackCount)),
        actions: [
          AppDialogAction(
            onPressed: () => Navigator.pop(dialogContext),
            child: Text(context.l10n.dialogCancel),
          ),
          AppDialogAction(
            filled: true,
            onPressed: () {
              Navigator.pop(dialogContext);
              onConfirm();
            },
            child: Text(context.l10n.dialogDownload),
          ),
        ],
      );
    },
  );
}

/// Shared "added N / skipped N" snackbar shown after queueing a batch of
/// tracks from album/playlist/library-folder detail screens.
void showQueuedSnackbar(BuildContext context, int added, int skipped) {
  if (!context.mounted) return;
  final message = skipped > 0
      ? added == 0
            ? context.l10n.snackbarAllAlreadyQueued(skipped)
            : context.l10n.discographySkippedDownloaded(added, skipped)
      : context.l10n.snackbarAddedTracksToQueue(added);
  showAppSnackBar(context, content: Text(message));
}

bool shouldShowBatchDownloadPicker({
  required bool forceQualityPicker,
  required bool askQualityBeforeDownload,
  required bool allowQualityVariants,
}) => forceQualityPicker || askQualityBeforeDownload || allowQualityVariants;

/// What makes two download queue entries the same song.
Iterable<String> _queueKeys(Track track, {required bool matchAlbum}) sync* {
  final edition = matchAlbum ? track.albumName.trim().toLowerCase() : '';
  final id = track.id.trim();
  if (id.isNotEmpty) yield '$edition\u0000id:$id';
  final isrc = track.isrc?.trim().toUpperCase();
  if (isrc != null && isrc.isNotEmpty) yield '$edition\u0000isrc:$isrc';
}

/// Positions of [tracks] already in the Local Library, matched by ISRC and
/// then title and artist, so files from another app or an older copy count
/// as downloaded. Empty while the Local Library is off, and empty when the
/// lookup fails so the caller can still queue.
Future<Set<int>> localLibraryMatchIndices(
  WidgetRef ref,
  List<Track> tracks, {
  bool matchAlbum = false,
}) async {
  if (tracks.isEmpty || !ref.read(settingsProvider).localLibraryEnabled) {
    return const {};
  }
  try {
    final matches = await ref
        .read(localLibraryProvider.notifier)
        .findExistingBatchAsync([
          for (final track in tracks)
            LocalLibraryBatchLookupRequest(
              isrc: track.isrc,
              trackName: track.name,
              artistName: track.artistName,
              albumName: matchAlbum ? track.albumName : null,
            ),
        ]);
    return {
      for (var i = 0; i < matches.length; i++)
        if (matches[i] != null) i,
    };
  } catch (e) {
    AppLogger('DownloadFlow').w('Local library duplicate check failed: $e');
    return const {};
  }
}

/// Shared batch "add to queue" flow for detail screens: skips tracks already
/// present in download history, the local library or the download queue,
/// then either shows the
/// quality/service picker or resolves a default service, before enqueueing
/// the rest.
///
/// [forceQualityPicker] lets an explicit multi-select action choose one
/// provider and quality for the complete batch. [onQueued] runs only after
/// tracks are actually added, not when the picker is merely opened.
Future<void> queueTracksSkippingDownloaded(
  BuildContext context,
  WidgetRef ref,
  List<Track> tracks, {
  required String artistNameForPicker,
  bool matchAlbum = false,
  String? recommendedService,
  String? playlistName,
  bool forceQualityPicker = false,
  VoidCallback? onQueued,
}) async {
  if (tracks.isEmpty) return;

  final settings = ref.read(settingsProvider);
  final skipExisting =
      settings.deduplicateDownloads && !settings.allowQualityVariants;
  final historyLookups = tracks
      .map((track) => historyLookupForTrack(track, matchAlbum: matchAlbum))
      .toList(growable: false);
  Set<String> existingHistoryKeys = const {};
  if (skipExisting) {
    try {
      existingHistoryKeys = await ref.read(
        downloadHistoryBatchExistsProvider(
          HistoryBatchLookupRequest(historyLookups),
        ).future,
      );
    } catch (e) {
      // Several callers do not await this flow. A failed history lookup must
      // still let the local library check and queueing continue.
      AppLogger(
        'DownloadFlow',
      ).w('Download history duplicate check failed: $e');
    }
  }
  if (!context.mounted) return;
  final existingLocalIndices = skipExisting
      ? await localLibraryMatchIndices(ref, tracks, matchAlbum: matchAlbum)
      : const <int>{};
  if (!context.mounted) return;
  // Quality variants ask for a second copy of a song on purpose.
  final waiting = settings.allowQualityVariants
      ? const <String>{}
      : {
          for (final item in ref.read(downloadQueueProvider).items)
            if (item.status == DownloadStatus.queued ||
                item.status == DownloadStatus.downloading ||
                item.status == DownloadStatus.finalizing)
              ..._queueKeys(item.track, matchAlbum: matchAlbum),
        };
  final tracksToQueue = <Track>[];
  var skippedCount = 0;

  for (var i = 0; i < tracks.length; i++) {
    final track = tracks[i];
    final isInHistory =
        skipExisting &&
        existingHistoryKeys.contains(historyLookups[i].lookupKey);
    final isInLocal = existingLocalIndices.contains(i);
    final isWaiting = _queueKeys(
      track,
      matchAlbum: matchAlbum,
    ).any(waiting.contains);

    if (isInHistory || isInLocal || isWaiting) {
      skippedCount++;
    } else {
      tracksToQueue.add(track);
    }
  }

  if (tracksToQueue.isEmpty) {
    showAppSnackBar(
      context,
      content: Text(context.l10n.snackbarAllAlreadyQueued(skippedCount)),
    );
    return;
  }

  if (shouldShowBatchDownloadPicker(
    forceQualityPicker: forceQualityPicker,
    askQualityBeforeDownload: settings.askQualityBeforeDownload,
    allowQualityVariants: settings.allowQualityVariants,
  )) {
    final container = ProviderScope.containerOf(context, listen: false);
    final root = Navigator.of(context, rootNavigator: true).context;
    DownloadServicePicker.show(
      context,
      trackName: context.l10n.tracksCount(tracksToQueue.length),
      artistName: artistNameForPicker,
      recommendedService: recommendedService,
      onSelect: (quality, service) {
        ref
            .read(downloadQueueProvider.notifier)
            .addMultipleToQueue(
              tracksToQueue,
              service,
              qualityOverride: quality,
              playlistName: playlistName,
            );
        onQueued?.call();
        showQueuedSnackbar(context, tracksToQueue.length, skippedCount);
      },
      // The host skips what it already has: its own history decides, so
      // it gets every song, also those this device already has.
      onSelectOnHost: (quality, service) {
        final host = readLinkDownloadHostIn(container);
        if (host == null) return;
        onQueued?.call();
        linkSendTracksToHost(
          root,
          host,
          tracks,
          service: service,
          quality: quality,
          playlistName: playlistName,
        );
      },
    );
    return;
  }

  final service = resolveEffectiveDownloadService(
    settings.defaultService,
    ref.read(extensionProvider),
  );
  if (service.isEmpty) {
    showAppSnackBar(
      context,
      content: Text(context.l10n.extensionsNoDownloadProvider),
    );
    return;
  }
  ref
      .read(downloadQueueProvider.notifier)
      .addMultipleToQueue(tracksToQueue, service, playlistName: playlistName);
  onQueued?.call();
  showQueuedSnackbar(context, tracksToQueue.length, skippedCount);
}

/// A backend release date as numbers in the app language's own order.
String formatReleaseDate(BuildContext context, String date) =>
    _formatReleaseDate(context, date, DateFormat.yMd, DateFormat.yM);

String _formatReleaseDate(
  BuildContext context,
  String date,
  DateFormat Function(String locale) day,
  DateFormat Function(String locale) month,
) {
  // DateTime rolls an unknown "2024-00-00" over into the year before.
  DateTime? parse(String text) {
    final parsed = DateTime.tryParse(text);
    return parsed != null && parsed.toIso8601String().startsWith(text)
        ? parsed
        : null;
  }

  final locale = Localizations.localeOf(context).toLanguageTag();
  final fullDay = date.length >= 10 ? parse(date.substring(0, 10)) : null;
  if (fullDay != null) return day(locale).format(fullDay);
  final onlyMonth = date.length >= 7
      ? parse('${date.substring(0, 7)}-01')
      : null;
  if (onlyMonth != null) return month(locale).format(onlyMonth);
  return date.startsWith(RegExp(r'\d{4}-00')) ? date.substring(0, 4) : date;
}

/// Shared release-date/track-count/duration footer for album/playlist detail
/// screens. Set [excludeEpochReleaseDate] to hide a `1970-...` placeholder
/// release date (playlists can carry one; albums never do). Set
/// [albumLayout] under a [SliverTrackTable.albumLayout] list.
Widget buildTrackListFooter(
  BuildContext context,
  ColorScheme colorScheme,
  List<Track> tracks, {
  bool excludeEpochReleaseDate = false,
  bool albumLayout = false,
}) {
  if (tracks.isEmpty) {
    return const SliverToBoxAdapter(child: SizedBox.shrink());
  }

  final releaseDate = tracks.first.releaseDate;
  final totalSeconds = tracks.fold<int>(
    0,
    (sum, t) => sum + (t.duration > 0 ? t.duration : 0),
  );
  final totalMinutes = (totalSeconds / 60).round();

  // A Mornye phone writes the platform's album footer: a long date and
  // "12 songs, 53 minutes" in body text.
  final phone = context.isMornye && !isDesktopPlatform;
  final lines = <String>[];
  final hasReleaseDate =
      releaseDate != null &&
      releaseDate.isNotEmpty &&
      (!excludeEpochReleaseDate || !releaseDate.startsWith('1970'));
  if (hasReleaseDate) {
    lines.add(
      phone
          ? formatLongReleaseDate(context, releaseDate)
          : formatReleaseDate(context, releaseDate),
    );
  }
  final countText = context.l10n.tracksCount(tracks.length);
  lines.add(
    totalMinutes <= 0
        ? countText
        : phone
        ? context.l10n.albumFooterLength(tracks.length, totalMinutes)
        : '$countText • ${context.l10n.listeningStatsMinutes(totalMinutes)}',
  );

  // Lines up with the track list, which centers on tablets, and on desktop
  // with the album layout's disc headings. Under a Mornye computer's song
  // table it starts with the song titles.
  final inset =
      wideListInset(context) +
      (isDesktopPlatform && albumLayout
          ? TrackTableLayout.albumNoteStart
          : isDesktopPlatform && context.isMornye
          ? TrackTableLayout.titleStartFor(context)
          : 20);
  return SliverToBoxAdapter(
    child: Padding(
      padding: EdgeInsets.fromLTRB(inset, phone ? 16 : 8, inset, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final line in lines)
            Padding(
              padding: EdgeInsets.only(bottom: phone ? 0 : 2),
              child: Text(
                line,
                style: TextStyle(
                  color: colorScheme.onSurfaceVariant,
                  fontSize: phone ? 15 : 13,
                  height: phone ? 20 / 15 : null,
                  fontWeight: phone ? FontWeight.w400 : FontWeight.w500,
                ),
              ),
            ),
        ],
      ),
    ),
  );
}

/// A release date as "17 April 2019" in the app's language, "April 2019"
/// for a month and the year alone for a year.
String formatLongReleaseDate(BuildContext context, String date) =>
    _formatReleaseDate(context, date, DateFormat.yMMMMd, DateFormat.yMMMM);

/// Shared "love all / unlove all" batch toggle for album/playlist detail
/// screens.
Future<void> loveAllTracks(
  BuildContext context,
  WidgetRef ref,
  List<Track> tracks,
) async {
  if (tracks.isEmpty) return;
  final result = await ref
      .read(libraryCollectionsProvider.notifier)
      .toggleLovedTracks(tracks);
  if (context.mounted) {
    showAppSnackBar(
      context,
      content: Text(
        result.removed
            ? context.l10n.snackbarRemovedTracksFromLoved(result.count)
            : context.l10n.snackbarAddedTracksToLoved(result.count),
      ),
    );
  }
}
