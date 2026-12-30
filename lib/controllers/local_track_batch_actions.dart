import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:mornye/widgets/app_alert_dialog.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mornye/controllers/confirm_and_delete_tracks.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/utils/re_enrich_result.dart';
import 'package:mornye/models/settings.dart';
import 'package:mornye/models/track.dart';
import 'package:mornye/models/unified_library_item.dart';
import 'package:mornye/providers/deleted_library_files.dart';
import 'package:mornye/providers/download_queue_provider.dart';
import 'package:mornye/providers/extension_provider.dart';
import 'package:mornye/providers/local_library_provider.dart';
import 'package:mornye/providers/player_motion_artwork_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/providers/song_leftovers_provider.dart';
import 'package:mornye/services/batch_metadata_re_enrich.dart';
import 'package:mornye/services/batch_work.dart';
import 'package:mornye/services/downloaded_embedded_cover_resolver.dart';
import 'package:mornye/services/library_database.dart';
import 'package:mornye/services/metadata_cover_resources.dart';
import 'package:mornye/services/metadata_persistence_service.dart';
import 'package:mornye/services/network_file_editor.dart';
import 'package:mornye/services/local_track_redownload_service.dart';
import 'package:mornye/services/platform_bridge.dart';
import 'package:mornye/services/player_lyrics_persistence.dart';
import 'package:mornye/services/ffmpeg_reenrich.dart';
import 'package:mornye/services/re_enrich_undo.dart';
import 'package:mornye/services/song_lyrics_check.dart';
import 'package:mornye/utils/artist_utils.dart';
import 'package:mornye/utils/int_utils.dart';
import 'package:mornye/utils/lyrics_metadata_helper.dart';
import 'package:mornye/utils/logger.dart';
import 'package:mornye/utils/string_utils.dart';
import 'package:mornye/widgets/app_bottom_sheet.dart' show AppDialogSize;
import 'package:mornye/widgets/batch_progress_dialog.dart';
import 'package:mornye/widgets/app_snack_bar.dart';
import 'package:mornye/widgets/lyrics_finder/find_lyrics_batch.dart';
import 'package:mornye/widgets/re_enrich_field_dialog.dart';
import 'package:mornye/widgets/re_enrich_candidate_sheet.dart';
import 'package:mornye/widgets/re_enrich_review_sheet.dart';
import 'package:mornye/widgets/settings_group.dart'
    show materialRefreshedLayout;
import 'package:mornye/widgets/sheet_pages.dart' show SheetFlow;
import 'package:mornye/widgets/link/link_library_actions.dart';
import 'package:mornye/services/link/link_library_jobs.dart';

export 'package:mornye/services/batch_metadata_re_enrich.dart'
    show ReEnrichTask;

final _reEnrichLog = AppLogger('BatchReEnrich');

Future<void> queueLocalTracksAsFlac(
  BuildContext context,
  WidgetRef ref,
  List<LocalLibraryItem> selected, {
  required bool Function() isActive,
  required VoidCallback onComplete,
}) async {
  if (selected.isEmpty) {
    return;
  }
  final l10n = context.l10n;
  final container = ProviderScope.containerOf(context, listen: false);

  await SheetFlow.run(context, (flow) async {
    final question = flow.question(
      title: l10n.queueFlacAction,
      message: l10n.queueFlacConfirmMessage(selected.length),
      confirmLabel: l10n.queueFlacAction,
    );
    while (await question.ask() ?? false) {
      if (!context.mounted || !isActive()) return;

      final settings = container.read(settingsProvider);
      final extensionState = container.read(extensionProvider);
      final includeExtensions =
          settings.useExtensionProviders &&
          extensionState.extensions.any(
            (ext) => ext.enabled && ext.hasMetadataProvider,
          );
      final targetService = LocalTrackRedownloadService.preferredFlacService(
        settings,
        extensionState,
      );
      if (targetService.isEmpty) {
        flow.close();
        showAppSnackBar(
          context,
          content: Text(l10n.extensionsNoDownloadProvider),
        );
        return;
      }
      final targetQuality =
          LocalTrackRedownloadService.preferredFlacQualityForService(
            targetService,
            extensionState,
          );

      final queue = container.read(downloadQueueProvider.notifier);
      var queued = false;
      final message = await BatchProgressDialog.find<String>(
        context: context,
        flow: flow,
        title: l10n.queueFlacAction,
        total: selected.length,
        icon: Icons.queue_music,
        action: (work) async {
          final matches = await matchLocalTracksForFlac(
            selected,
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
            return work.summary = l10n.queueFlacNoReliableMatches;
          }
          queue.addMultipleToQueue(
            matches.tracks,
            targetService,
            qualityOverride: targetQuality,
          );
          queued = true;
          return work.summary = matches.skipped == 0
              ? l10n.snackbarAddedTracksToQueue(matches.tracks.length)
              : l10n.queueFlacQueuedWithSkipped(
                  matches.tracks.length,
                  matches.skipped,
                );
        },
      );
      // Given up, it asks again; a dialog has no page before it.
      if (message == null) {
        if (flow.hasPages) continue;
        return;
      }
      flow.close();
      if (!context.mounted || !isActive()) return;
      showAppSnackBar(context, content: Text(message));
      if (queued) onComplete();
      return;
    }
  });
}

Future<void> reEnrichLibraryTracks(
  BuildContext context,
  WidgetRef ref,
  List<UnifiedLibraryItem> selected, {
  ReEnrichTask task = ReEnrichTask.reEnrich,
  required bool Function() isActive,
  required Future<void> Function() onSelectionHide,
  required VoidCallback onSelectionRestore,
  required VoidCallback onComplete,
}) async {
  if (selected.isEmpty) return;
  final container = ProviderScope.containerOf(context, listen: false);
  if (hasLinkLibrarySongs(container, selected)) {
    return _reEnrichLinkedTracks(
      Navigator.of(context, rootNavigator: true).context,
      container,
      selected,
      task: task,
      isActive: isActive,
      onSelectionHide: onSelectionHide,
      onSelectionRestore: onSelectionRestore,
      onComplete: onComplete,
    );
  }
  final downloads = selected
      .map((item) => item.historyItem)
      .whereType<DownloadHistoryItem>()
      .toList(growable: false);
  final history = downloads.isEmpty
      ? null
      : ref.read(downloadHistoryProvider.notifier);
  await reEnrichLocalTracks(
    context,
    ref,
    [
      for (final item in selected)
        if (item.localItem != null)
          item.localItem!
        else if (item.historyItem case final track?)
          LocalLibraryItem.fromJson({
            ...track.toJson(),
            'scannedAt': track.downloadedAt.toIso8601String(),
          }),
    ],
    task: task,
    isActive: isActive,
    onSelectionHide: onSelectionHide,
    onSelectionRestore: onSelectionRestore,
    onComplete: onComplete,
    sourceTrackIds: {
      for (final track in downloads)
        if (track.spotifyId?.trim().isNotEmpty == true)
          track.id: track.spotifyId!,
    },
    refreshLibrary: (written) async {
      // Downloaded tracks read history, not the local-scan index. Read back
      // saved tags so failed or unselected fields cannot change history.
      // Only tracks the batch wrote can have changed.
      for (final track in downloads) {
        if (!written.contains(track.id)) continue;
        try {
          await DownloadedEmbeddedCoverResolver.invalidate(track.filePath);
          final readback = await PlatformBridge.readDisplayAudioMetadata(
            track.filePath,
          );
          if (readback['error'] != null) continue;
          final metadata = partialMetadataReadback(
            readback,
            stored: track.toJson(),
          );
          await history!.updateMetadataForItem(
            id: track.id,
            trackName: metadata['title'] as String? ?? track.trackName,
            artistName: metadata['artist'] as String? ?? track.artistName,
            albumName: metadata['album'] as String? ?? track.albumName,
            albumArtist: metadata['album_artist'] as String?,
            isrc: metadata['isrc'] as String?,
            trackNumber: readPositiveInt(metadata['track_number']),
            totalTracks: readPositiveInt(metadata['total_tracks']),
            discNumber: readPositiveInt(metadata['disc_number']),
            totalDiscs: readPositiveInt(metadata['total_discs']),
            releaseDate: metadata['date'] as String?,
            genre: metadata['genre'] as String?,
            composer: metadata['composer'] as String?,
            label: metadata['label'] as String?,
            copyright: metadata['copyright'] as String?,
            explicit: parseExplicitFlag(metadata['explicit']),
            hasLyrics:
                metadata.containsKey('hasLyrics') ||
                    metadata.containsKey('lyrics')
                ? metadata['hasLyrics'] == true ||
                      hasUsableLyricsContent(
                        metadata['lyrics']?.toString() ?? '',
                      )
                : null,
          );
        } catch (error) {
          debugPrint('Could not refresh re-enriched download: $error');
        }
      }
      if (selected.any(
        (item) =>
            item.localItem != null && written.contains(item.localItem!.id),
      )) {
        await _refreshReEnrichedLocalLibrary(container);
      }
    },
  );
}

Future<void> _refreshReEnrichedLocalLibrary(ProviderContainer container) async {
  final library = container.read(localLibraryProvider.notifier);
  try {
    if (!container.read(localLibraryProvider).isScanning) {
      await library.scanAllSources();
    } else {
      await library.reloadFromStorage();
    }
  } catch (_) {
    await library.reloadFromStorage();
  }
}

Future<void> reEnrichLocalTracks(
  BuildContext context,
  WidgetRef ref,
  List<LocalLibraryItem> selected, {
  ReEnrichTask task = ReEnrichTask.reEnrich,
  required bool Function() isActive,
  required Future<void> Function() onSelectionHide,
  required VoidCallback onSelectionRestore,
  required VoidCallback onComplete,

  /// Refreshes the Library after the batch, given the ids of the tracks it
  /// wrote to. Defaults to a scan of the Library folders.
  Future<void> Function(Set<String> written)? refreshLibrary,
  Map<String, String> sourceTrackIds = const {},

  /// Where the songs' previous states are kept; app storage by default.
  ReEnrichUndo? undo,
}) async {
  // A cover picked in the dialog stays until every write has finished.
  final pickedCovers = MetadataCoverResources();
  try {
    await _reEnrichLocalTracks(
      context,
      ref,
      selected,
      task: task,
      isActive: isActive,
      onSelectionHide: onSelectionHide,
      onSelectionRestore: onSelectionRestore,
      onComplete: onComplete,
      refreshLibrary: refreshLibrary,
      sourceTrackIds: sourceTrackIds,
      undo: undo,
      pickedCovers: pickedCovers,
    );
  } finally {
    await pickedCovers.dispose();
  }
}

Future<void> _reEnrichLocalTracks(
  BuildContext context,
  WidgetRef ref,
  List<LocalLibraryItem> selected, {
  required ReEnrichTask task,
  required bool Function() isActive,
  required Future<void> Function() onSelectionHide,
  required VoidCallback onSelectionRestore,
  required VoidCallback onComplete,
  required Future<void> Function(Set<String> written)? refreshLibrary,
  required Map<String, String> sourceTrackIds,
  required ReEnrichUndo? undo,
  required MetadataCoverResources pickedCovers,
}) async {
  if (selected.isEmpty) return;
  final container = ProviderScope.containerOf(context, listen: false);
  final items = [
    for (final item in selected) UnifiedLibraryItem.fromLocalLibrary(item),
  ];
  // Capture a stable route context before a caller removes its overlay.
  context = Navigator.of(context, rootNavigator: true).context;
  if (hasLinkLibrarySongs(container, items)) {
    return _reEnrichLinkedTracks(
      context,
      container,
      items,
      task: task,
      isActive: isActive,
      onSelectionHide: onSelectionHide,
      onSelectionRestore: onSelectionRestore,
      onComplete: onComplete,
    );
  }
  if (!await _hideSelection(context, onSelectionHide, isActive) ||
      !context.mounted) {
    return;
  }
  final run = _ReEnrichRun(
    context,
    container,
    BatchReEnrichRunner(
      undo: undo,
      sourceTrackIds: sourceTrackIds,
      saveMotionArtwork: (item, metadata) => saveReEnrichedMotionArtwork(
        container,
        metadata: metadata,
        albumName: item.albumName,
        artistName: item.artistName,
      ),
      beginPhase: () async {
        final settings = container.read(settingsProvider);
        await container
            .read(settingsProvider.notifier)
            .syncLyricsSettingsToBackend(settings: settings);
        return settings;
      },
    ),
    selected,
    task: task,
    isActive: isActive,
    onSelectionRestore: onSelectionRestore,
    onComplete: onComplete,
    refreshLibrary:
        refreshLibrary ?? (_) => _refreshReEnrichedLocalLibrary(container),
    pickedCovers: pickedCovers,
  );
  try {
    await SheetFlow.run(
      context,
      run.start,
      dialogSize: task == ReEnrichTask.findLyrics
          ? AppDialogSize.wide
          : AppDialogSize.medium,
    );
  } finally {
    await run.covers.dispose();
  }
}

/// Hides the selection bar for what opens next. Only a dialog waits for it:
/// the bar lies under a sheet, and a menu's next page follows the tap.
/// False when the page went away meanwhile.
Future<bool> _hideSelection(
  BuildContext context,
  Future<void> Function() hide,
  bool Function() isActive,
) async {
  final hidden = hide();
  if (materialRefreshedLayout(context)) {
    unawaited(hidden);
    return true;
  }
  await hidden;
  return context.mounted && isActive();
}

/// The same tools on the songs of the linked computer.
Future<void> _reEnrichLinkedTracks(
  BuildContext root,
  ProviderContainer container,
  List<UnifiedLibraryItem> items, {
  required ReEnrichTask task,
  required bool Function() isActive,
  required Future<void> Function() onSelectionHide,
  required VoidCallback onSelectionRestore,
  required VoidCallback onComplete,
}) async {
  if (!await _hideSelection(root, onSelectionHide, isActive) || !root.mounted) {
    return;
  }
  var accepted = false;
  await runLinkLibraryAction(
    root,
    container,
    items,
    LinkLibraryAction.reEnrich,
    task: task,
    onAccepted: () {
      accepted = true;
      if (isActive()) onComplete();
    },
  );
  if (!accepted && root.mounted && isActive()) onSelectionRestore();
}

/// One run of a tag tool, from its first question to the undo of its result.
/// Its page in the app may be left while it works, so only the selection
/// asks [isActive].
class _ReEnrichRun {
  _ReEnrichRun(
    this.context,
    this.container,
    this.runner,
    this.selected, {
    required this.task,
    required this.isActive,
    required this.onSelectionRestore,
    required this.onComplete,
    required this.refreshLibrary,
    required this.pickedCovers,
  });

  final BuildContext context;
  final ProviderContainer container;
  final BatchReEnrichRunner runner;
  final List<LocalLibraryItem> selected;
  final ReEnrichTask task;
  final bool Function() isActive;
  final VoidCallback onSelectionRestore;
  final VoidCallback onComplete;
  final Future<void> Function(Set<String> written) refreshLibrary;
  final MetadataCoverResources pickedCovers;

  /// The covers the review compares.
  final covers = MetadataCoverResources();
  late final l10n = context.l10n;
  late final title = reEnrichTaskTitle(l10n, task);
  late final providerName = reEnrichProviderNames(
    container.read(extensionProvider),
  );

  /// Its sheet was closed while it searched, and the selection given back.
  bool _hidden = false;

  void _giveUp() {
    if (!_hidden && context.mounted && isActive()) onSelectionRestore();
  }

  void _hide() {
    if (_hidden) return;
    if (context.mounted && isActive()) onSelectionRestore();
    _hidden = true;
  }

  Future<void> start(SheetFlow flow) async {
    if (task == ReEnrichTask.findLyrics) return _findLyrics(flow);
    final editing = task == ReEnrichTask.editDetails ? selected : null;
    final fields = flow.step<ReEnrichFieldSelection>(
      reEnrichFieldPage(
        selectedCount: selected.length,
        covers: pickedCovers,
        editing: editing,
      ),
      otherwise: () => showReEnrichFieldDialog(
        context,
        selectedCount: selected.length,
        covers: pickedCovers,
        editing: editing,
      ),
    );
    while (true) {
      final selection = await fields.ask();
      if (selection == null || !context.mounted) return _giveUp();
      final previews = await _search(flow, selection);
      if (!context.mounted) return;
      if (previews == null) {
        if (flow.hasPages) continue;
        return _giveUp();
      }
      // The sheet was closed while it searched: the result opens one.
      if (!flow.isOpen) {
        return SheetFlow.run(context, (next) async {
          if (!await _show(next, previews)) _giveUp();
        });
      }
      if (await _show(flow, previews)) return;
    }
  }

  Future<List<BatchReEnrichPreview>?> _search(
    SheetFlow flow,
    ReEnrichFieldSelection selection,
  ) => BatchProgressDialog.find(
    context: context,
    flow: flow,
    title: selection.usesManualValues
        ? l10n.trackReEnrichPreparing
        : l10n.trackReEnrichSearching,
    total: selected.length,
    icon: selection.usesManualValues ? Icons.edit_note : Icons.manage_search,
    onHide: _hide,
    action: (work) async {
      final results = await runner.preview(
        selected,
        selection,
        shouldStop: () => work.cancelled || !context.mounted,
        onProgress: (index, item) => work.update(
          current: index + 1,
          detail: '${item.trackName} - ${item.artistName}',
          cover: item.coverPath,
        ),
      );
      if (!context.mounted) work.markStopped();
      if (work.cancelled) return null;
      work.summary = results.isEmpty
          ? l10n.trackReEnrichNoChanges
          : l10n.trackReEnrichReviewTitle;
      return results;
    },
  );

  /// Shows what was found and writes what is approved. False leads back to
  /// the step before.
  Future<bool> _show(
    SheetFlow flow,
    List<BatchReEnrichPreview> previews,
  ) async {
    if (previews.isEmpty) {
      if (await _says(flow, l10n.trackReEnrichNoChanges)) return false;
      _giveUp();
      return true;
    }
    final single = selected.length == 1 ? previews.singleOrNull : null;
    if (single == null || single.candidates.isEmpty) {
      return _review(flow, previews);
    }
    // One song goes straight to its results, as from its own page; the
    // review then shows what the pick changes.
    final subtitle = [
      single.item.trackName,
      single.item.artistName,
    ].where((value) => value.trim().isNotEmpty).join(' · ');
    final results = flow.step<Map<String, dynamic>>(
      (_) => reEnrichCandidatePage(
        candidates: single.candidates,
        title: l10n.trackReEnrich,
        subtitle: subtitle,
        providerName: providerName,
      ),
      otherwise: () => showReEnrichCandidateSheet(
        context,
        candidates: single.candidates,
        title: l10n.trackReEnrich,
        subtitle: subtitle,
        providerName: providerName,
      ),
    );
    while (true) {
      final candidate = await results.ask();
      if (candidate == null || !context.mounted) return false;
      final lookup = runner.choose(single, candidate);
      final BatchReEnrichPreview? picked;
      if (flow.hasPages) {
        final found = await flow.wait(
          lookup.then((value) => (value,)),
          title: l10n.trackReEnrich,
          subtitle: subtitle,
          label: l10n.trackReEnrichSearching,
        );
        if (found == null) continue;
        picked = found.$1;
      } else {
        picked = await lookup;
      }
      if (!context.mounted) return true;
      if (picked != null && picked.changes.isEmpty) {
        if (await _says(flow, l10n.trackReEnrichAlreadyMatches)) continue;
        _giveUp();
        return true;
      }
      if (await _review(flow, [picked ?? single])) return true;
    }
  }

  /// One song is reviewed change by change; a batch is approved as a whole.
  Future<bool> _review(
    SheetFlow flow,
    List<BatchReEnrichPreview> previews,
  ) async {
    final maxDimension = container
        .read(settingsProvider)
        .embeddedCoverMaxDimension;
    Future<ReEnrichReviewCovers?> loadCovers(BatchReEnrichPreview preview) =>
        loadReEnrichReviewCovers(covers, preview, maxDimension: maxDimension);
    final approved = await flow
        .step<List<BatchReEnrichPreview>>(
          (_) => ReEnrichReviewPage(
            previews: previews,
            onChoose: runner.choose,
            providerName: providerName,
            chooseFields: selected.length == 1,
            loadCovers: loadCovers,
          ),
          otherwise: () => showReEnrichReviewSheet(
            context,
            previews: previews,
            onChoose: runner.choose,
            providerName: providerName,
            chooseFields: selected.length == 1,
            loadCovers: loadCovers,
          ),
        )
        .ask();
    if (approved == null || !context.mounted) return false;
    final toApply = [
      for (final preview in approved)
        if (preview.changes.isNotEmpty) preview,
    ];
    if (toApply.isEmpty) {
      _giveUp();
    } else {
      await _apply(flow, toApply);
    }
    return true;
  }

  /// Shows what is found for the songs without lyrics and writes only what the
  /// person agrees to, or says why there is nothing to look up.
  Future<void> _findLyrics(SheetFlow flow) async {
    final wanted = [
      for (final item in selected)
        if (!item.hasLyrics) item,
    ];
    final skipped = selected.length - wanted.length;
    if (wanted.isEmpty || !container.read(settingsProvider).embedLyrics) {
      await _says(
        flow,
        wanted.isEmpty
            ? l10n.findLyricsAllHave
            : l10n.trackReEnrichLyricsDisabled,
      );
      return _giveUp();
    }
    // The backend's provider list follows the lyrics settings.
    await runner.beginPhase();
    if (!context.mounted) return;
    final agreed = await findLyricsForSongs(
      context,
      flow,
      [
        for (final item in wanted)
          LyricsBatchSong.local(
            container,
            item,
            spotifyId: runner.sourceTrackIds[item.id] ?? '',
          ),
      ],
      hasLyrics: (item) =>
          runner.hasLyrics(item.filePath, local: item.filePath),
      onHide: _hide,
      save: (flow, answer) async {
        final kept = skipped + answer.kept;
        if (answer.agreed.isNotEmpty) {
          return _apply(
            flow,
            [
              for (final song in answer.agreed)
                _lyricsPreview(song.item, song.found!.text),
            ],
            skipped: kept,
            missing: answer.missing,
          );
        }
        await _says(
          flow,
          answer.missing == 0
              ? l10n.findLyricsAllHave
              : ReEnrichLyricsSummary().findMessage(
                  l10n,
                  missing: answer.missing,
                  skipped: kept,
                  failed: 0,
                ),
        );
        _giveUp();
      },
    );
    if (!agreed) _giveUp();
  }

  /// Says [message] as a page. True once the person went back from it.
  Future<bool> _says(SheetFlow flow, String message) async {
    final answer = await flow
        .step<bool>(
          (_) => ReEnrichResultPage(title: title, message: message),
          otherwise: () =>
              showReEnrichResultDialog(context, title: title, message: message),
        )
        .ask();
    return answer == null;
  }

  /// Says how it ended once the sheet has closed.
  Future<void> _ends(SheetFlow flow, String message) async {
    if (!context.mounted) return;
    if (!flow.hasPages) {
      await showReEnrichResultDialog(context, title: title, message: message);
      return;
    }
    flow.close();
    showAppSnackBar(context, content: Text(message));
  }

  /// Writes [toApply], reports the outcome with its undo, and refreshes the
  /// Library. Of the songs lyrics were wanted for, [skipped] had some before
  /// and [missing] had none online.
  Future<void> _apply(
    SheetFlow flow,
    List<BatchReEnrichPreview> toApply, {
    int skipped = 0,
    int missing = 0,
  }) async {
    final total = toApply.length;
    final lyricsSummary = ReEnrichLyricsSummary();
    final written = <String>{};
    final finding = task == ReEnrichTask.findLyrics;
    final summary = await BatchProgressDialog.run(
      context: context,
      flow: flow,
      title: switch (task) {
        ReEnrichTask.reEnrich => l10n.trackReEnrichProgress,
        ReEnrichTask.editDetails => l10n.editDetailsProgress,
        ReEnrichTask.findLyrics => l10n.trackSaveLyricsProgress,
      },
      total: total,
      icon: switch (task) {
        ReEnrichTask.reEnrich => Icons.auto_fix_high,
        ReEnrichTask.editDetails => Icons.edit_note,
        ReEnrichTask.findLyrics => Icons.lyrics_outlined,
      },
      // The songs are free for another selection meanwhile.
      onHide: () {
        if (context.mounted && isActive()) onComplete();
      },
      action: (work) async {
        var failed = 0;
        final count = await runner.apply(
          toApply,
          onResult: lyricsSummary.add,
          onWritten: (item) => written.add(item.id),
          onFailed: (_, _) => failed++,
          onHasLyrics: finding ? (_) => skipped++ : null,
          shouldStop: () => work.cancelled || !context.mounted,
          onProgress: (index, item) => work.update(
            current: index + 1,
            detail: '${item.trackName} - ${item.artistName}',
            cover: item.coverPath,
          ),
        );
        if (!context.mounted) work.markStopped();
        work.failed = count == 0 && !(finding && failed == 0);
        return work.summary = switch (task) {
          ReEnrichTask.reEnrich => lyricsSummary.message(l10n, count, total),
          ReEnrichTask.editDetails =>
            '${l10n.trackReEnrichMetadataSaved} ($count/$total)',
          ReEnrichTask.findLyrics => lyricsSummary.findMessage(
            l10n,
            missing: missing,
            skipped: skipped,
            failed: failed,
          ),
        };
      },
    );
    if (!context.mounted) return;

    // Report file-write outcomes immediately. A scan of a large Library can
    // take much longer than the batch and must not hide its completed result.
    ScaffoldMessenger.of(context).clearSnackBars();
    final undoable = [...runner.undoSources];
    final wantsUndo = _showsResult(
      flow,
      summary,
      undoLabel: undoable.isEmpty
          ? null
          : total == 1
          ? l10n.trackReEnrichUndoAction
          : l10n.trackReEnrichUndoAll,
    );
    final refreshed = refreshLibrary(written).then((_) {
      if (context.mounted && isActive()) onComplete();
    });
    if (!await wantsUndo || !context.mounted) return refreshed;
    // The undo waits until the Library has read what was written.
    if (flow.isOpen && flow.hasPages) {
      await flow.work(
        refreshed,
        title: title,
        label: l10n.trackReEnrichUndoProgress,
      );
    } else {
      await refreshed;
    }
    if (!context.mounted) return;
    final ids = {
      for (final preview in toApply) preview.item.filePath: preview.item.id,
    };
    if (flow.isOpen) return _undo(flow, undoable, ids);
    await SheetFlow.run(context, (next) => _undo(next, undoable, ids));
  }

  /// Shows the result, true when it is to be undone; any other answer closes
  /// the sheet. Closed while it wrote, it is a message at the bottom, or a
  /// prompt of its own where it can be undone.
  Future<bool> _showsResult(
    SheetFlow flow,
    String message, {
    String? undoLabel,
  }) async {
    Future<bool> prompt() => showReEnrichResultDialog(
      context,
      title: title,
      message: message,
      undoLabel: undoLabel,
    );
    if (!flow.isOpen) {
      if (undoLabel != null) return prompt();
      showAppSnackBar(context, content: Text(message));
      return false;
    }
    final undo =
        await flow
            .step<bool>(
              (_) => ReEnrichResultPage(
                title: title,
                message: message,
                undoLabel: undoLabel,
              ),
              otherwise: prompt,
              last: true,
            )
            .ask() ??
        false;
    if (!undo) flow.close();
    return undo;
  }

  /// Restores the songs this run wrote, from its result. Only states that
  /// run saved are restored, so a song re-enriched again since keeps it.
  Future<void> _undo(
    SheetFlow flow,
    List<String> sources,
    Map<String, String> ids,
  ) async {
    final artistTagMode = artistTagModeForExistingTags(
      container.read(settingsProvider).artistTagMode,
    );
    final many = sources.length > 1;
    final restored = <String>{};
    var coverKept = false;
    Object? error;
    Future<void> restore(BatchWork? work) async {
      for (final (index, source) in sources.indexed) {
        if (work?.cancelled == true || !context.mounted) break;
        work?.update(current: index + 1);
        final result = await runner.undo.restore(
          source,
          artistTagMode: artistTagMode,
          batch: runner.undoBatch,
        );
        if (result.restored) {
          restored.add(ids[source] ?? source);
          coverKept |= result.outcome == ReEnrichUndoOutcome.coverKept;
        } else {
          error ??= result.error;
        }
      }
      if (!context.mounted) work?.markStopped();
      work?.failed = restored.isEmpty;
      work?.summary = l10n.trackReEnrichUndoAllDone(
        restored.length,
        sources.length,
      );
    }

    if (many) {
      await BatchProgressDialog.run(
        context: context,
        flow: flow,
        title: l10n.trackReEnrichUndoProgress,
        total: sources.length,
        icon: Icons.undo,
        action: restore,
      );
    } else if (flow.hasPages) {
      await flow.work(
        restore(null),
        title: title,
        label: l10n.trackReEnrichUndoProgress,
      );
    } else {
      await restore(null);
    }
    if (!context.mounted) return;
    final closed = _ends(
      flow,
      [
        if (many)
          l10n.trackReEnrichUndoAllDone(restored.length, sources.length)
        else if (restored.isNotEmpty)
          l10n.trackReEnrichUndoDone
        else
          l10n.trackSaveFailed(context.friendlyError(error)),
        if (coverKept) l10n.trackReEnrichUndoCoverKept,
      ].join('\n'),
    );
    if (restored.isNotEmpty) await refreshLibrary(restored);
    await closed;
  }
}

/// A write of nothing but [lyrics] into [item].
BatchReEnrichPreview _lyricsPreview(LocalLibraryItem item, String lyrics) =>
    BatchReEnrichPreview(
      item: item,
      lyrics: lyrics,
      updateFields: const [ReEnrichFields.lyrics],
      enrichedMetadata: const {},
      changes: buildReEnrichMetadataChanges(item, const {}, const [
        ReEnrichFields.lyrics,
      ]),
    );

/// Runs a batch against one settings snapshot per phase. Dependencies are
/// injectable so cancellation, dispatch, and partial failure can be verified
/// without writing media files or opening dialogs.
class BatchReEnrichRunner {
  final NetworkFileEditor? networkEditor;
  final Map<String, String> sourceTrackIds;
  final Future<AppSettings> Function() beginPhase;
  final Future<Map<String, dynamic>> Function(Map<String, dynamic>) reEnrich;
  final Future<void> Function({
    required String audioFilePath,
    required Map<String, dynamic> reEnrichResult,
  })
  writeSidecar;
  final Future<bool> Function({
    required LocalLibraryItem item,
    required Map<String, dynamic> result,
    required String artistTagMode,
  })
  applyFfmpeg;
  final Future<void> Function(
    LocalLibraryItem item,
    Map<String, dynamic> metadata,
  )?
  saveMotionArtwork;

  /// The metadata editor's save, which writes a preview with a picked cover.
  final Future<MetadataSaveResult> Function(MetadataSaveRequest request)
  saveMetadata;

  /// Takes the lyrics of a song that plays, see [savePlayingLyrics].
  final Future<bool> Function(String source, String lyrics) savePlaying;

  /// Whether a song has lyrics, asked before a lyrics lookup writes to it.
  final Future<bool> Function(String source, {required String local}) hasLyrics;

  /// Saves what each write replaces, so a song can be restored later.
  final ReEnrichUndo undo;

  /// Marks the states this runner saves, so undoing the run restores only
  /// those.
  final String undoBatch;

  /// The songs whose previous state this runner saved, in write order.
  final List<String> undoSources = [];

  BatchReEnrichRunner({
    required this.beginPhase,
    this.networkEditor,
    this.sourceTrackIds = const {},
    this.reEnrich = PlatformBridge.reEnrichFile,
    this.writeSidecar = writeReEnrichSidecarLrc,
    this.applyFfmpeg = applyFfmpegReEnrichResult,
    this.saveMotionArtwork,
    this.saveMetadata = MetadataPersistenceService.saveOnce,
    this.savePlaying = savePlayingLyrics,
    this.hasLyrics = songHasLyrics,
    ReEnrichUndo? undo,
  }) : undo = undo ?? ReEnrichUndo.instance,
       undoBatch = 'reenrich-${DateTime.now().microsecondsSinceEpoch}';

  /// The settings of the last preview, which picks reuse.
  AppSettings? _previewSettings;

  /// [preview] updated from [candidate], picked by hand, or null when the
  /// lookup failed.
  Future<BatchReEnrichPreview?> choose(
    BatchReEnrichPreview preview,
    Map<String, dynamic> candidate,
  ) async {
    final settings = _previewSettings ?? await beginPhase();
    final result = await reEnrich(
      buildBatchReEnrichRequest(
        item: preview.item,
        settings: settings,
        updateFields: preview.updateFields,
        previewOnly: true,
        sourceTrackId: sourceTrackIds[preview.item.id],
        selectedCandidate: candidate,
      ),
    );
    final rawMetadata = result['enriched_metadata'];
    if (result['method'] != 'preview' || rawMetadata is! Map) {
      _reEnrichLog.w(
        'Picked result failed for ${preview.item.id}: ${result['error'] ?? result['method']}',
      );
      return null;
    }
    return preview.withChoice(
      candidate,
      rawMetadata.map((key, value) => MapEntry(key.toString(), value)),
    );
  }

  Future<List<BatchReEnrichPreview>> preview(
    List<LocalLibraryItem> items,
    ReEnrichFieldSelection selection, {
    required bool Function() shouldStop,
    required void Function(int, LocalLibraryItem) onProgress,
  }) async {
    if (shouldStop()) return [];
    final settings = await beginPhase();
    _previewSettings = settings;
    final previews = <BatchReEnrichPreview>[];
    for (var index = 0; index < items.length; index++) {
      if (shouldStop()) break;
      final item = items[index];
      onProgress(index, item);
      final fields = selection.updateFieldsFor(item);
      if (fields.isEmpty) continue;
      if (selection.usesManualValues) {
        final preview = buildManualBatchReEnrichPreview(item, selection);
        if (preview != null) previews.add(preview);
        continue;
      }
      try {
        final result = await reEnrich(
          buildBatchReEnrichRequest(
            item: item,
            settings: settings,
            updateFields: fields,
            previewOnly: true,
            sourceTrackId: sourceTrackIds[item.id],
            includeCandidates: true,
          ),
        );
        final rawMetadata = result['enriched_metadata'];
        if (result['method'] != 'preview' || rawMetadata is! Map) {
          _reEnrichLog.w(
            'Metadata lookup failed for ${item.id}: ${result['error'] ?? result['method']}',
          );
          continue;
        }
        final metadata = rawMetadata.map(
          (key, value) => MapEntry(key.toString(), value),
        );
        final preview = BatchReEnrichPreview(
          item: item,
          updateFields: fields,
          enrichedMetadata: metadata,
          changes: buildReEnrichMetadataChanges(item, metadata, fields),
          match: ReEnrichMatch.fromWire(result['auto_match']),
          candidates: reEnrichCandidates(result['candidates']),
        );
        // A song nothing fitted well still goes to review when a result
        // can be picked for it by hand.
        if (preview.changes.isEmpty && !preview.needsChoice) continue;
        previews.add(preview);
      } catch (error, stack) {
        _reEnrichLog.w('Metadata lookup failed for ${item.id}: $error');
        _reEnrichLog.d('$stack');
        // A failed lookup must not prevent review of other tracks.
      }
    }
    return previews;
  }

  Future<int> apply(
    List<BatchReEnrichPreview> previews, {
    required bool Function() shouldStop,
    required void Function(int, LocalLibraryItem) onProgress,
    void Function(Map<String, dynamic>)? onResult,
    void Function(LocalLibraryItem)? onWritten,

    /// A song that was not written, with the backend error or exception
    /// when there is one.
    void Function(LocalLibraryItem item, Object? error)? onFailed,

    /// Given, songs whose file already has lyrics are left as they are and
    /// reported here.
    void Function(LocalLibraryItem item)? onHasLyrics,
  }) async {
    if (shouldStop()) return 0;
    // Settings may have changed while the review sheet was open.
    final settings = await beginPhase();
    var successes = 0;
    for (var index = 0; index < previews.length; index++) {
      if (shouldStop()) break;
      final preview = previews[index];
      onProgress(index, preview.item);
      ReEnrichUndoDraft? draft;
      var kept = false;
      Future<({bool written, Map<String, dynamic> result})> write(
        LocalLibraryItem target,
      ) async {
        if (onHasLyrics != null &&
            await hasLyrics(preview.item.filePath, local: target.filePath)) {
          kept = true;
          return (written: false, result: const <String, dynamic>{});
        }
        draft = await _captureUndo(preview, target.filePath, settings);
        return _write(preview, settings, target);
      }

      try {
        final source = preview.item.filePath;
        // A review can keep only what the file does not hold, such as motion
        // artwork. Nothing is written then: the backend reads an empty field
        // list as every field.
        final applied = preview.updateFields.isEmpty
            ? (written: true, result: const <String, dynamic>{})
            : source.startsWith('network://')
            ? await (networkEditor ?? NetworkFileEditor.instance).edit(
                source,
                (path) => write(
                  LocalLibraryItem.fromJson({
                    ...preview.item.toJson(),
                    'filePath': path,
                  }),
                ),
                succeeded: (result) => result.written,
                publishLyricsSidecar: true,
              )
            : await write(preview.item);
        if (kept) {
          onHasLyrics?.call(preview.item);
        } else if (applied.written) {
          successes++;
          onWritten?.call(preview.item);
          final saved = draft;
          if (saved != null &&
              await undo.commit(
                saved,
                source,
                applied.result,
                batch: undoBatch,
              )) {
            undoSources.add(source);
          }
          await _saveMotionArtwork(preview, applied.result);
          onResult?.call(applied.result);
        } else {
          onFailed?.call(preview.item, applied.result['error']);
        }
      } catch (error, stack) {
        _reEnrichLog.w('Re-enrich failed for ${preview.item.id}: $error');
        _reEnrichLog.d('$stack');
        onFailed?.call(preview.item, error);
        // Keep successful files and continue with the rest of the selection.
      } finally {
        await draft?.discard();
      }
    }
    return successes;
  }

  /// Reading the previous state never stops the write: a song whose state
  /// could not be read is written without one.
  Future<ReEnrichUndoDraft?> _captureUndo(
    BatchReEnrichPreview preview,
    String path,
    AppSettings settings,
  ) async {
    try {
      return await undo.capture(preview, path, settings);
    } catch (error) {
      _reEnrichLog.w('Could not read ${preview.item.id} before re-enrich');
      return null;
    }
  }

  Future<({bool written, Map<String, dynamic> result})> _write(
    BatchReEnrichPreview preview,
    AppSettings settings,
    LocalLibraryItem target,
  ) async {
    if (preview.coverFile case final cover?) {
      return _writeWithCover(preview, settings, target, cover);
    }
    if (preview.lyrics case final lyrics?) {
      final mode = settings.lyricsMode.trim().toLowerCase();
      if (mode != 'external' && await savePlaying(target.filePath, lyrics)) {
        final result = <String, dynamic>{
          'method': 'player',
          'lyrics': lyrics,
          'lyrics_status': isInstrumentalLyricsMarker(lyrics)
              ? 'instrumental'
              : 'updated',
          'write_external_lrc': mode == 'both',
        };
        await writeReEnrichSafSidecarLrc(
          safUri: target.filePath,
          reEnrichResult: result,
        );
        return (written: true, result: result);
      }
    }
    final result = await reEnrich({
      ...buildBatchReEnrichRequest(
        item: preview.item,
        settings: settings,
        updateFields: preview.updateFields,
        resolvedMetadata: preview.enrichedMetadata,
        sourceTrackId: sourceTrackIds[preview.item.id],
        chosenLyrics: preview.lyrics,
      ),
      // Reviewed provider metadata must never override the staged file path.
      'file_path': target.filePath,
    });
    switch (result['method']) {
      case 'native':
        await writeSidecar(
          audioFilePath: target.filePath,
          reEnrichResult: result,
        );
        return (written: true, result: result);
      case 'ffmpeg':
        final written = await applyFfmpeg(
          item: target,
          result: result,
          artistTagMode: settings.artistTagMode,
        );
        if (!written) {
          _reEnrichLog.w('Metadata write failed for ${preview.item.id}');
        }
        return (written: written, result: result);
      default:
        _reEnrichLog.w(
          'Re-enrich failed for ${preview.item.id}: ${result['error'] ?? result['method']}',
        );
        return (written: false, result: result);
    }
  }

  /// Saves the typed values and the picked [cover] in one write, as the
  /// metadata editor does, so other tags stay as the song has them.
  Future<({bool written, Map<String, dynamic> result})> _writeWithCover(
    BatchReEnrichPreview preview,
    AppSettings settings,
    LocalLibraryItem target,
    String cover,
  ) async {
    final saved = await saveMetadata(
      MetadataSaveRequest(
        filePath: target.filePath,
        metadata: {
          for (final entry in preview.enrichedMetadata.entries)
            ?manualBatchEditorKeys[entry.key]: entry.value.toString(),
        },
        // Typed artist names are saved as entered, as in the editor.
        artistTagMode: artistTagModeForExistingTags(settings.artistTagMode),
        selectedCoverPath: cover,
        preserveUnspecifiedTags: true,
      ),
    );
    if (saved.failure == null) {
      return (
        written: true,
        result: const <String, dynamic>{'method': 'editor'},
      );
    }
    _reEnrichLog.w(
      'Cover write failed for ${preview.item.id}: ${saved.failure!.name}',
    );
    return (
      written: false,
      result: <String, dynamic>{
        'method': 'editor',
        'error': saved.error ?? saved.failure!.name,
      },
    );
  }

  Future<void> _saveMotionArtwork(
    BatchReEnrichPreview preview,
    Map<String, dynamic> result,
  ) async {
    // Listed only with the cover; a review can keep it without the cover.
    if (!preview.changes.any((change) => change.field == 'header_video')) {
      return;
    }
    final applied = result['enriched_metadata'];
    try {
      await saveMotionArtwork?.call(preview.item, {
        ...preview.enrichedMetadata,
        if (applied is Map<String, dynamic>) ...applied,
      });
    } catch (error) {
      _reEnrichLog.w(
        'Optional artwork save failed for ${preview.item.id}: $error',
      );
    }
  }
}

/// Cancellation stops further matching and retains reliable matches already
/// resolved, matching the queue action's existing partial-completion behavior.
/// [items] holds the song of each found track, in the same order.
Future<({List<Track> tracks, List<LocalLibraryItem> items, int skipped})>
matchLocalTracksForFlac(
  List<LocalLibraryItem> items, {
  required Future<LocalTrackRedownloadResolution> Function(LocalLibraryItem)
  resolve,
  required bool Function() shouldStop,
  required void Function(int, LocalLibraryItem) onProgress,
}) async {
  final tracks = <Track>[];
  final matched = <LocalLibraryItem>[];
  var skipped = 0;
  for (var index = 0; index < items.length; index++) {
    if (shouldStop()) break;
    onProgress(index, items[index]);
    try {
      final resolution = await resolve(items[index]);
      if (resolution.canQueue && resolution.match != null) {
        tracks.add(resolution.match!);
        matched.add(items[index]);
      } else {
        skipped++;
      }
    } catch (_) {
      skipped++;
    }
  }
  return (tracks: tracks, items: matched, skipped: skipped);
}

/// Confirms, then deletes the files behind [selected] and removes their
/// history or local-index rows. Files that cannot be deleted keep their rows.
Future<void> deleteLibraryTracks(
  BuildContext context,
  WidgetRef ref,
  List<UnifiedLibraryItem> selected, {
  required bool Function() isActive,
  required VoidCallback onComplete,
}) async {
  if (selected.isEmpty) return;
  final actionContainer = ProviderScope.containerOf(context, listen: false);
  if (hasLinkLibrarySongs(actionContainer, selected)) {
    await runLinkLibraryAction(
      context,
      actionContainer,
      selected,
      LinkLibraryAction.delete,
      onAccepted: () {
        if (isActive()) onComplete();
      },
    );
    return;
  }
  final confirmed = await showAppConfirmDialog(
    context,
    title: context.l10n.dialogDeleteSelectedTitle,
    message: selected.every((item) => item.historyItem?.originFilePath != null)
        ? context.l10n.offlineRemoveMessage
        : context.l10n.dialogDeleteSelectedMessage(selected.length),
    confirmLabel: context.l10n.dialogDelete,
    destructive: true,
    cancelIsDefault: true,
    confirmStyle: FilledButton.styleFrom(
      backgroundColor: Theme.of(context).colorScheme.error,
    ),
  );
  if (!confirmed || !isActive() || !context.mounted) return;

  final container = ProviderScope.containerOf(context, listen: false);
  final l10n = context.l10n;
  final deletedPaths = <String>{};
  final leftovers = container.read(songLeftoversProvider);
  var deletedCount = 0;
  // Songs left alone after Cancel did not fail.
  var tried = 0;
  final work = BatchWork(
    title: l10n.linkFileDeleting,
    total: selected.length,
    l10n: l10n,
  );
  final message = await work.run(() async {
    try {
      for (final (index, item) in selected.indexed) {
        if (work.cancelled) break;
        work.update(current: index + 1, detail: item.trackName);
        tried++;
        final cleanPath = DownloadedEmbeddedCoverResolver.cleanFilePath(
          item.filePath,
        );
        if (!await leftovers.delete(cleanPath)) continue;
        deletedPaths.add(cleanPath);
        deletedCount++;
      }
    } finally {
      await removeDeletedLibraryFileEntries(container, deletedPaths);
    }
    work.failed = deletedCount == 0;
    return work.summary = trackDeletionResultMessage(
      l10n,
      deleted: deletedCount,
      requested: tried,
    );
  });
  if (!isActive() || !context.mounted) return;
  onComplete();
  showAppSnackBar(context, content: Text(message));
}
