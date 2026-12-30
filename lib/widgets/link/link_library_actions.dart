import 'dart:async';
import 'dart:math' as math;

import 'package:cupertino_ui/cupertino_ui.dart' show CupertinoIcons;
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/models/unified_library_item.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/screens/track_metadata_edit_sheet.dart';
import 'package:mornye/services/batch_metadata_re_enrich.dart';
import 'package:mornye/services/batch_work.dart';
import 'package:mornye/services/link/client/link_client_controller.dart';
import 'package:mornye/services/link/features/link_library_jobs_client.dart';
import 'package:mornye/services/link/features/link_phone_client.dart';
import 'package:mornye/services/link/features/link_track_refs.dart';
import 'package:mornye/services/link/link_library_jobs.dart';
import 'package:mornye/services/link/link_client_api.dart';
import 'package:mornye/services/link/link_permissions.dart';
import 'package:mornye/services/link/link_protocol.dart';
import 'package:mornye/theme/app_tokens.dart';
import 'package:mornye/theme/mornye_icons.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/audio_conversion_utils.dart';
import 'package:mornye/utils/conversion_size.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/utils/re_enrich_result.dart';
import 'package:mornye/widgets/app_bottom_sheet.dart';
import 'package:mornye/widgets/app_icon.dart';
import 'package:mornye/widgets/app_icon_button.dart';
import 'package:mornye/widgets/app_loading_indicator.dart';
import 'package:mornye/widgets/app_progress_indicator.dart';
import 'package:mornye/widgets/app_snack_bar.dart';
import 'package:mornye/widgets/batch_convert_sheet.dart';
import 'package:mornye/widgets/batch_progress_dialog.dart';
import 'package:mornye/widgets/desktop/desktop_plain_row.dart';
import 'package:mornye/widgets/download_state_switcher.dart';
import 'package:mornye/widgets/desktop/network_desktop_list.dart'
    show NetworkDesktopGlyphButton;
import 'package:mornye/widgets/error_card.dart';
import 'package:mornye/widgets/link/link_permission_texts.dart';
import 'package:mornye/widgets/link/link_rows_skeleton.dart';
import 'package:mornye/widgets/lyrics_finder/find_lyrics_batch.dart';
import 'package:mornye/widgets/lyrics_finder/lyrics_finder.dart';
import 'package:mornye/widgets/motion/step_swap.dart';
import 'package:mornye/widgets/re_enrich_field_dialog.dart';
import 'package:mornye/widgets/re_enrich_review_sheet.dart';
import 'package:mornye/widgets/settings_group.dart';
import 'package:mornye/widgets/sheet_pages.dart' show SheetFlow;

String linkLibraryActionLabel(BuildContext context, LinkLibraryAction action) =>
    switch (action) {
      LinkLibraryAction.delete => context.l10n.trackMetadataDelete,
      LinkLibraryAction.readMetadata => context.l10n.desktopMenuShowDetails,
      LinkLibraryAction.editMetadata => context.l10n.trackEditMetadata,
      LinkLibraryAction.reEnrichPreview => context.l10n.trackReEnrichSearching,
      LinkLibraryAction.reEnrich => context.l10n.trackReEnrich,
      LinkLibraryAction.convert => context.l10n.trackConvertFormat,
      LinkLibraryAction.replayGain => context.l10n.trackReplayGain,
      LinkLibraryAction.removeReplayGain => context.l10n.trackRemoveReplayGain,
      LinkLibraryAction.saveCover => context.l10n.trackSaveCoverArt,
      LinkLibraryAction.saveLyrics => context.l10n.trackSaveLyrics,
    };

IconData linkLibraryActionIcon(LinkLibraryAction action) => switch (action) {
  LinkLibraryAction.delete => Icons.delete_outline,
  LinkLibraryAction.readMetadata ||
  LinkLibraryAction.editMetadata => Icons.edit_outlined,
  LinkLibraryAction.reEnrichPreview ||
  LinkLibraryAction.reEnrich => Icons.travel_explore,
  LinkLibraryAction.convert => Icons.swap_horiz,
  LinkLibraryAction.replayGain => Icons.graphic_eq,
  LinkLibraryAction.removeReplayGain => Icons.remove_circle_outline,
  LinkLibraryAction.saveCover => Icons.image_outlined,
  LinkLibraryAction.saveLyrics => Icons.lyrics_outlined,
};

/// Whether [items] hold songs of the linked device, whose files only that
/// device can change: [runLinkLibraryAction] takes them, also for a host
/// that changes no files, so they never reach this phone's own file actions.
bool hasLinkLibrarySongs(
  ProviderContainer container,
  List<UnifiedLibraryItem> items,
) {
  return _libraryOwner(container, items) != null;
}

LinkServerRecord? _libraryOwner(
  ProviderContainer container,
  List<UnifiedLibraryItem> items,
) {
  if (!items.any((item) => item.filePath.startsWith('network://'))) return null;
  final servers = container.read(linkClientControllerProvider).servers;
  final active = container.read(linkPhoneClientProvider);
  for (final server in [...servers, if (active != null) active.server]) {
    if (items.any((item) => linkDesktopSongId(item.filePath, server) != null)) {
      return server;
    }
  }
  return null;
}

/// Runs [action] on the linked computer's copies of [items] the way the
/// same action runs on this phone's files: the same sheets and confirmation,
/// the batch progress dialog while it works, then a snackbar with the
/// result.
Future<void> runLinkLibraryAction(
  BuildContext context,
  ProviderContainer container,
  List<UnifiedLibraryItem> items,
  LinkLibraryAction action, {

  /// Which of the tag tools a [LinkLibraryAction.reEnrich] is.
  ReEnrichTask task = ReEnrichTask.reEnrich,
  VoidCallback? onAccepted,
}) async {
  context = Navigator.of(context, rootNavigator: true).context;
  final owner = _libraryOwner(container, items);
  if (owner == null) return;
  final clientProvider = linkPairedClientProvider(owner.serverId);
  final client = container.read(clientProvider);
  if (client == null) {
    showAppSnackBar(
      context,
      content: Text(context.l10n.linkConnectionDisconnected),
    );
    return;
  }
  final ids = [
    for (final item in items) linkDesktopSongId(item.filePath, client.server),
  ];
  void notify(String message, {SnackBarAction? action}) {
    if (context.mounted) {
      showAppSnackBar(context, content: Text(message), action: action);
    }
  }

  final name = linkDesktopName(client);
  // A phone host changes no files for other phones; it says so in `features`.
  if (!client.server.supports(LinkHostFeatures.libraryJobs)) {
    // No other selection would work, and its sheet would cover the message.
    onAccepted?.call();
    notify(context.l10n.linkFileChangesUnavailable(name));
    return;
  }
  if (items.length > 100 || ids.contains(null)) {
    notify(context.l10n.linkFileSelectionOneDevice);
    return;
  }
  final provider = linkLibraryJobsForServerProvider(owner.serverId);
  final subscription = container.listen(provider, (_, _) {});
  final controller = container.read(provider.notifier);
  final songIds = ids.cast<String>();
  final l10n = context.l10n;
  final title = l10n.linkFileActionOn(
    action == LinkLibraryAction.reEnrich
        ? reEnrichTaskTitle(l10n, task)
        : linkLibraryActionLabel(context, action),
    name,
  );

  /// Follows a step the computer does for the next page: null once given up.
  Future<LinkLibraryJob?> find(
    SheetFlow flow,
    LinkLibraryAction action,
    Map<String, dynamic> options, {
    bool manual = false,
  }) => _followJob(
    context,
    container,
    client,
    flow,
    start: () => controller.start(action, songIds, options),
    lookup: true,
    total: songIds.length,
    title: _progressTitle(context, action, manual: manual),
    icon: _progressIcon(action, manual: manual),
    onLost: () {
      flow.close();
      notify(l10n.linkFileActionsDescription(name));
    },
  );

  /// Runs what was agreed to and says how it ended once the sheet closed.
  Future<void> run(
    SheetFlow flow, {
    List<String>? approved,
    Map<String, dynamic> options = const {},
  }) async {
    // A pairing change while a sheet was open must not redirect the operation.
    if (!context.mounted || container.read(clientProvider) != client) return;
    final songs = approved ?? songIds;
    final finished = await _followJob(
      context,
      container,
      client,
      flow,
      start: () async {
        final job = await controller.start(action, songs, options);
        onAccepted?.call();
        return job;
      },
      lookup: false,
      total: songs.length,
      title: _progressTitle(context, action, manual: false),
      icon: _progressIcon(action, manual: false),
      onLost: () {
        flow.close();
        notify(l10n.linkFileActionsDescription(name));
      },
    );
    if (finished == null || !context.mounted) return;
    flow.close();
    notify(
      [
        if (finished.failed > 0 || task == ReEnrichTask.reEnrich)
          _finishedMessage(context, finished, name, options)
        else
          l10n.linkFileJobFinished(reEnrichTaskTitle(l10n, task), name),
      ].join('\n'),
      action: finished.failed > 0 && finished.total > 1
          ? SnackBarAction(
              label: l10n.linkFileJobsView,
              onPressed: () => unawaited(
                showLinkLibraryJobs(context, serverId: owner.serverId),
              ),
            )
          : null,
    );
  }

  Future<void> convert(SheetFlow flow) async {
    final formats = audioConversionTargetFormats
        .where(
          (target) => items.any((item) {
            final source = convertibleAudioSourceFormat(
              storedFormat: item.localItem?.format ?? item.historyItem?.format,
              filePath: item.filePath,
            );
            return source != null &&
                canConvertAudioFormat(
                  sourceFormat: source,
                  targetFormat: target,
                );
          }),
        )
        .toList();
    if (formats.isEmpty) {
      flow.close();
      notify(l10n.selectionConvertNoConvertible);
      return;
    }
    final step = batchConvertStep(
      flow,
      context,
      formats: formats,
      title: title,
      confirmLabel: l10n.selectionConvertCount(items.length),
      sources: ConversionSource.allOf(items),
      sourceBitDepth: conversionSourceMaximum(
        items.map(
          (item) => item.localItem?.bitDepth ?? item.historyItem?.bitDepth,
        ),
      ),
      sourceSampleRate: conversionSourceMaximum(
        items.map(
          (item) => item.localItem?.sampleRate ?? item.historyItem?.sampleRate,
        ),
      ),
    );
    while (true) {
      final choice = await step.ask();
      if (choice == null || !context.mounted) return;
      final question = flow.question(
        title: title,
        message: choice.keepOriginal
            ? l10n.selectionBatchConvertConfirmKeepOriginal(
                items.length,
                choice.format,
              )
            : isLosslessConversionTarget(choice.format)
            ? l10n.selectionBatchConvertConfirmMessageLossless(
                items.length,
                choice.format,
              )
            : l10n.selectionBatchConvertConfirmMessage(
                items.length,
                choice.format,
                choice.bitrate,
              ),
        confirmLabel: l10n.trackConvertFormat,
      );
      if (await question.ask() ?? false) {
        return run(
          flow,
          options: {
            'format': choice.format,
            'bitrate': choice.bitrate,
            'keepOriginal': choice.keepOriginal,
            'maxBitDepth': choice.quality.maxBitDepth,
            'maxSampleRate': choice.quality.maxSampleRate,
            'dither': choice.processing.dither,
            'resampler': choice.processing.resampler,
            'resamplerQuality': choice.processing.resamplerQuality,
            'ditherHighPass': choice.processing.highPass,
          },
        );
      }
      if (!flow.hasPages) return;
    }
  }

  /// Shows what the computer found and writes what is approved. False leads
  /// back to the step before.
  Future<bool> review(SheetFlow flow, LinkLibraryJob preview) async {
    final previews = <BatchReEnrichPreview>[];
    final approved = <String>[];
    for (final result in preview.results) {
      final changes = result['changes'];
      final at = songIds.indexOf(result['songId'] as String);
      if (at < 0 || changes is! List || changes.isEmpty) continue;
      final item = items[at].localItem;
      if (item == null) continue;
      approved.add(songIds[at]);
      previews.add(
        BatchReEnrichPreview(
          item: item,
          updateFields: const [],
          enrichedMetadata: const {},
          changes: [
            for (final raw in changes)
              ReEnrichMetadataChange(
                field: (raw as Map)['field'] as String,
                oldValue: raw['oldValue'] as String,
                newValue: raw['newValue'] as String,
              ),
          ],
        ),
      );
    }
    if (previews.isEmpty) {
      final message = preview.failed > 0
          ? _resultError(context, preview.results.first['error'])
          : l10n.trackReEnrichNoChanges;
      if (!flow.hasPages) {
        notify(message);
        return true;
      }
      final read = await flow
          .step<bool>((_) => ReEnrichResultPage(title: title, message: message))
          .ask();
      return read != null;
    }
    // The other device runs the job, so its songs keep their automatic
    // results here.
    final agreed = await flow
        .step<List<BatchReEnrichPreview>>(
          (_) => ReEnrichReviewPage(previews: previews),
          otherwise: () => showReEnrichReviewSheet(context, previews: previews),
        )
        .ask();
    if (agreed == null) return false;
    await run(flow, approved: approved, options: {'previewJobId': preview.id});
    return true;
  }

  /// Sends the computer the lyrics that were agreed to, song by song, and
  /// says how it ended.
  Future<void> saveLyrics(
    SheetFlow flow,
    LyricsBatchAnswer answer,
    Map<LyricsBatchSong, String> ids,
  ) async {
    final summary = ReEnrichLyricsSummary();
    var failed = 0;
    if (answer.agreed.isNotEmpty) {
      var accepted = false;
      await BatchProgressDialog.run(
        context: context,
        flow: flow,
        title: l10n.trackSaveLyricsProgress,
        total: answer.agreed.length,
        icon: Icons.lyrics_outlined,
        action: (work) async {
          for (final (index, song) in answer.agreed.indexed) {
            // A pairing change must not redirect the save.
            if (work.cancelled || container.read(clientProvider) != client) {
              break;
            }
            work.update(
              current: index + 1,
              detail: '${song.song.title} - ${song.song.artist}',
              cover: song.item.coverPath,
            );
            var saved = false;
            try {
              final job = await controller.start(
                LinkLibraryAction.editMetadata,
                [ids[song]!],
                {
                  'metadata': {'lyrics': song.found!.text},
                },
              );
              if (!accepted) onAccepted?.call();
              accepted = true;
              final done = await _awaitJob(container, client, job.id);
              saved = done != null && done.failed == 0;
            } on Object catch (_) {}
            saved ? summary.add(const {'lyrics_status': 'updated'}) : failed++;
          }
          work.failed = !accepted;
          return work.summary = l10n.selectionFindLyrics;
        },
      );
      if (!context.mounted) return;
    }
    flow.close();
    notify(
      summary.findMessage(
        l10n,
        missing: answer.missing,
        skipped: answer.kept,
        failed: failed,
      ),
    );
  }

  /// Asks the computer which songs have no lyrics, looks for them here, and
  /// sends only the ones the person agreed to.
  Future<void> findLyrics(SheetFlow flow) async {
    final preview = await find(flow, LinkLibraryAction.reEnrichPreview, {
      'mode': ReEnrichBatchMode.selectedFields.name,
      'fields': const [ReEnrichFields.lyrics],
      'manualValues': const <String, String>{},
      'keepLyrics': true,
    });
    if (preview == null ||
        preview.status == LinkLibraryJobStatus.cancelled ||
        !context.mounted) {
      return;
    }
    final ids = <LyricsBatchSong, String>{};
    for (final result in preview.results) {
      final changes = result['changes'];
      final at = songIds.indexOf(result['songId'] as String);
      if (at < 0 || changes is! List || changes.isEmpty) continue;
      if (changes.any(
        (raw) => (raw as Map)['oldValue'] == reEnrichHasLyricsValue,
      )) {
        continue;
      }
      final item = items[at].localItem;
      if (item == null) continue;
      final song = LyricsFinderSong(
        title: item.trackName,
        artist: item.artistName,
        durationMs: (item.duration ?? 0) * 1000,
        row: (id: item.id, path: item.filePath),
      );
      ids[LyricsBatchSong(item, song)] = songIds[at];
    }
    if (ids.isEmpty) {
      flow.close();
      return notify(
        preview.failed > 0
            ? _resultError(context, preview.results.first['error'])
            : l10n.findLyricsAllHave,
      );
    }
    await container
        .read(settingsProvider.notifier)
        .syncLyricsSettingsToBackend();
    if (!context.mounted) return;
    final kept = preview.total - preview.failed - ids.length;
    Future<void> look(SheetFlow flow) => findLyricsForSongs(
      context,
      flow,
      [...ids.keys],
      save: (flow, answer) => saveLyrics(flow, (
        agreed: answer.agreed,
        missing: answer.missing,
        kept: kept,
      ), ids),
    );
    // The sheet was closed while the computer looked: the result opens one.
    if (flow.isOpen) return look(flow);
    return SheetFlow.run(context, look, dialogSize: AppDialogSize.wide);
  }

  Future<void> reEnrich(SheetFlow flow) async {
    final editing = task == ReEnrichTask.editDetails
        ? [for (final item in items) ?item.localItem]
        : null;
    final fields = flow.step<ReEnrichFieldSelection>(
      reEnrichFieldPage(selectedCount: items.length, editing: editing),
      otherwise: () => showReEnrichFieldDialog(
        context,
        selectedCount: items.length,
        editing: editing,
      ),
    );
    while (true) {
      final selection = await fields.ask();
      if (selection == null || !context.mounted) return;
      final preview = await find(flow, LinkLibraryAction.reEnrichPreview, {
        'mode': selection.mode.name,
        'fields': selection.fields,
        'manualValues': selection.manualValues,
      }, manual: selection.usesManualValues);
      if (!context.mounted) return;
      if (preview != null && preview.status != LinkLibraryJobStatus.cancelled) {
        // The sheet was closed while it searched: the result opens one.
        if (!flow.isOpen) {
          return SheetFlow.run(context, (next) => review(next, preview));
        }
        if (await review(flow, preview)) return;
      }
      if (!flow.hasPages) return;
    }
  }

  Future<void> edit(SheetFlow flow) async {
    if (items.length != 1) {
      flow.close();
      notify(l10n.linkFileSelectionOneDevice);
      return;
    }
    final read = await find(flow, LinkLibraryAction.readMetadata, const {});
    if (read == null || read.results.isEmpty || !context.mounted) return;
    if (read.failed > 0) {
      flow.close();
      notify(_resultError(context, read.results.single['error']));
      return;
    }
    final initial = linkLibraryMap(
      read.results.single['metadata'],
    ).map((key, value) => MapEntry(key, value.toString()));
    final editor = EditMetadataSheet(
      colorScheme: Theme.of(context).colorScheme,
      initialValues: initial,
      filePath: items.single.filePath,
      durationMs: (items.single.localItem?.duration ?? 0) * 1000,
      artistTagMode: 'all',
      saveTags: (metadata) async {
        // A pairing change while editing must not redirect the save.
        if (container.read(clientProvider) != client) {
          return l10n.linkRequestFailed(name);
        }
        try {
          final job = await controller.start(
            LinkLibraryAction.editMetadata,
            songIds,
            {'metadata': metadata},
          );
          onAccepted?.call();
          final done = await _awaitJob(container, client, job.id);
          if (done == null) return l10n.linkRequestFailed(name);
          return done.failed > 0
              ? (context.mounted
                    ? _resultError(context, done.results.first['error'])
                    : '')
              : null;
        } on Object catch (error) {
          return linkRefusedText(l10n, name, error) ??
              l10n.linkRequestFailed(name);
        }
      },
    );
    // Hidden while it read, it opens where the person is now.
    final saved = await editor.show(context, flow: flow.isOpen ? flow : null);
    if (saved == true && context.mounted) {
      flow.close();
      notify(l10n.snackbarMetadataSaved);
    }
  }

  Future<void> confirm(SheetFlow flow) async {
    final deletes = action == LinkLibraryAction.delete;
    final question = flow.question(
      title: title,
      message: deletes
          ? l10n.linkFileDeleteConfirm(items.length, name)
          : l10n.linkFileActionsDescription(name),
      confirmLabel: linkLibraryActionLabel(context, action),
      destructive: deletes,
      cancelIsDefault: deletes,
    );
    if (await question.ask() ?? false) await run(flow);
  }

  try {
    await SheetFlow.run<void>(
      context,
      switch (action) {
        LinkLibraryAction.convert => convert,
        LinkLibraryAction.reEnrich =>
          task == ReEnrichTask.findLyrics ? findLyrics : reEnrich,
        LinkLibraryAction.editMetadata => edit,
        _ => confirm,
      },
      dialogSize:
          action == LinkLibraryAction.editMetadata ||
              task == ReEnrichTask.findLyrics
          ? AppDialogSize.wide
          : AppDialogSize.medium,
    );
  } on LinkException catch (error) {
    notify(
      error.code == 'not_found'
          ? l10n.linkFileJobsUnsupported
          : linkRefusedText(l10n, name, error) ?? l10n.linkRequestFailed(name),
    );
  } on Object {
    notify(l10n.linkRequestFailed(name));
  } finally {
    subscription.close();
  }
}

/// The finished job [id], or null when it is [stop]ped or the phone loses
/// the computer first (the work goes on there). [onProgress] sees every
/// update before that.
Future<LinkLibraryJob?> _awaitJob(
  ProviderContainer container,
  LinkClientApi client,
  String id, {
  void Function(LinkLibraryJob job)? onProgress,
  Future<void>? stop,
}) {
  final done = Completer<LinkLibraryJob?>();
  final jobs = container.listen(
    linkLibraryJobsForServerProvider(
      client.server.serverId,
    ).select((state) => state.jobs.where((job) => job.id == id).firstOrNull),
    (_, job) {
      if (job == null || done.isCompleted) return;
      onProgress?.call(job);
      if (!job.active) done.complete(job);
    },
    fireImmediately: true,
  );
  void lost() {
    if (!done.isCompleted) done.complete(null);
  }

  final owner = container.listen(
    linkPairedClientProvider(client.server.serverId),
    (_, next) {
      if (next != client) lost();
    },
    fireImmediately: true,
  );
  final connection = client.connectionStates.listen((next) {
    if (next == LinkConnectionState.disconnected) lost();
  }, onDone: lost);
  if (client.connectionState == LinkConnectionState.disconnected) lost();
  unawaited(
    stop?.then((_) {
      if (!done.isCompleted) done.complete(null);
    }),
  );
  return done.future.whenComplete(() {
    jobs.close();
    owner.close();
    return connection.cancel();
  });
}

/// Shows the job of [start] the way local batches show theirs until it ends.
/// Cancel stops the computer after the current song; Back out of a [lookup]
/// does too. [onLost] runs when the phone loses the computer while it still
/// works.
Future<LinkLibraryJob?> _followJob(
  BuildContext context,
  ProviderContainer container,
  LinkClientApi client,
  SheetFlow flow, {
  required Future<LinkLibraryJob> Function() start,
  required bool lookup,
  required int total,
  required String title,
  required IconData icon,
  required VoidCallback onLost,
}) async {
  final stopped = Completer<void>();
  final l10n = context.l10n;
  // A dialog opens for a job the computer has taken.
  LinkLibraryJob? job = flow.hasPages ? null : await start();
  if (!context.mounted) return null;
  void stopComputer() {
    final id = job?.id;
    if (id == null) return;
    unawaited(
      container
          .read(
            linkLibraryJobsForServerProvider(client.server.serverId).notifier,
          )
          .cancel(id)
          .catchError((Object _) {}),
    );
  }

  void stop() {
    stopComputer();
    if (!stopped.isCompleted) stopped.complete();
  }

  Future<LinkLibraryJob?> follow(BatchWork work) async {
    final taken = job ??= await start();
    if (work.cancelled) {
      stopComputer();
      return null;
    }
    final result = await _awaitJob(
      container,
      client,
      taken.id,
      stop: stopped.future,
      onProgress: (job) => work.update(
        current: math.min(job.finished + 1, job.total),
        detail: job.currentTitle,
      ),
    );
    if (result == null) {
      work.failed = !work.cancelled;
    } else {
      if (result.status == LinkLibraryJobStatus.cancelled) work.markStopped();
      work.failed = result.failed == result.total;
      work.summary = [
        l10n.linkFileJobProgress(result.succeeded, result.total),
        if (result.failed > 0) l10n.linkFileJobFailedCount(result.failed),
      ].join(' • ');
    }
    return result;
  }

  final finished = await (lookup
      ? BatchProgressDialog.find<LinkLibraryJob>(
          context: context,
          flow: flow,
          title: title,
          total: job?.total ?? total,
          icon: icon,
          onCancel: stop,
          action: follow,
        )
      : BatchProgressDialog.run<LinkLibraryJob?>(
          context: context,
          flow: flow,
          title: title,
          total: job?.total ?? total,
          icon: icon,
          onCancel: stop,
          action: follow,
        ));
  if (finished == null && !stopped.isCompleted) onLost();
  return finished;
}

String _progressTitle(
  BuildContext context,
  LinkLibraryAction action, {
  required bool manual,
}) => switch (action) {
  LinkLibraryAction.delete => context.l10n.linkFileDeleting,
  LinkLibraryAction.readMetadata => context.l10n.linkFileReading,
  LinkLibraryAction.reEnrichPreview =>
    manual
        ? context.l10n.trackReEnrichPreparing
        : context.l10n.trackReEnrichSearching,
  LinkLibraryAction.reEnrich => context.l10n.trackReEnrichProgress,
  LinkLibraryAction.convert => context.l10n.trackConvertConverting,
  LinkLibraryAction.replayGain => context.l10n.replayGainBatchAnalyzing,
  LinkLibraryAction.removeReplayGain => context.l10n.replayGainRemoving,
  LinkLibraryAction.editMetadata => context.l10n.linkFileReading,
  LinkLibraryAction.saveCover => context.l10n.linkFileSavingCover,
  LinkLibraryAction.saveLyrics => context.l10n.trackSaveLyricsProgress,
};

IconData _progressIcon(LinkLibraryAction action, {required bool manual}) =>
    switch (action) {
      LinkLibraryAction.reEnrichPreview =>
        manual ? Icons.edit_note : Icons.manage_search,
      LinkLibraryAction.reEnrich => Icons.auto_fix_high,
      LinkLibraryAction.convert => Icons.transform,
      LinkLibraryAction.readMetadata => Icons.info_outline,
      _ => linkLibraryActionIcon(action),
    };

/// What the snackbar says once [job] ends, in the words of the same action
/// on this phone's files.
String _finishedMessage(
  BuildContext context,
  LinkLibraryJob job,
  String name,
  Map<String, dynamic> options,
) {
  final l10n = context.l10n;
  if (job.total == 1 && job.failed == 1) {
    return _resultError(context, job.results.single['error']);
  }
  final ok = job.succeeded;
  final total = job.total;
  final fileName = job.results.length == 1
      ? job.results.single['fileName']
      : null;
  final message = switch (job.action) {
    LinkLibraryAction.delete => l10n.snackbarDeletedTracks(ok),
    LinkLibraryAction.reEnrich =>
      job.failed > 0
          ? l10n.trackReEnrichSuccessWithFailures(ok, total, job.failed)
          : l10n.trackReEnrichSuccess,
    LinkLibraryAction.convert => l10n.selectionBatchConvertSuccess(
      ok,
      total,
      options['format'] as String? ?? '',
    ),
    LinkLibraryAction.replayGain => l10n.replayGainBatchSuccess(ok, total),
    LinkLibraryAction.removeReplayGain => l10n.replayGainRemoveBatchSuccess(
      ok,
      total,
    ),
    LinkLibraryAction.saveCover when fileName is String => l10n.trackCoverSaved(
      fileName,
    ),
    LinkLibraryAction.saveLyrics when fileName is String =>
      l10n.trackLyricsSaved(fileName),
    _ => l10n.linkFileJobFinished(
      linkLibraryActionLabel(context, job.action),
      name,
    ),
  };
  final counted =
      job.action == LinkLibraryAction.reEnrich ||
      job.action == LinkLibraryAction.convert ||
      job.action == LinkLibraryAction.replayGain ||
      job.action == LinkLibraryAction.removeReplayGain;
  return job.failed > 0 && !counted
      ? '$message. ${l10n.linkFileJobFailedCount(job.failed)}'
      : message;
}

String _resultError(BuildContext context, Object? code) => switch (code) {
  'file_changed' || 'preview_expired' => context.l10n.linkFileChanged,
  'not_found' => context.l10n.trackFileNotFound,
  'read_failed' => context.l10n.trackFileUnavailable,
  'delete_failed' => context.l10n.snackbarDeleteTracksFailed(1),
  'cover_missing' => context.l10n.trackCoverNoEmbeddedArt,
  'lyrics_missing' => context.l10n.trackLyricsNotAvailable,
  'conversion_failed' ||
  'unsupported_format' => context.l10n.trackConvertFailed,
  'replaygain_failed' => context.l10n.trackReplayGainFailed,
  _ => context.l10n.linkFileOperationFailed,
};

Future<void> showLinkLibraryJobs(BuildContext context, {String? serverId}) =>
    showAppScrollableBottomSheet<void>(
      context: context,
      title: context.l10n.linkFileJobs,
      builder: (context, scroll) =>
          LinkLibraryJobsView(scrollController: scroll, serverId: serverId),
    );

/// The file changes started from this phone on the linked computer, newest
/// first, in one grouped list. Running changes show their progress and a
/// stop button; finished ones list the songs that failed.
class LinkLibraryJobsView extends ConsumerWidget {
  const LinkLibraryJobsView({super.key, this.scrollController, this.serverId});

  final ScrollController? scrollController;
  final String? serverId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final client = serverId == null
        ? ref.watch(linkPhoneClientProvider)
        : ref.watch(linkPairedClientProvider(serverId!));
    if (client == null) {
      return Center(child: Text(context.l10n.linkConnectionDisconnected));
    }
    final provider = linkLibraryJobsForServerProvider(client.server.serverId);
    final state = ref.watch(provider);
    final connection = serverId == null
        ? ref.watch(linkConnectionStateProvider).value ?? client.connectionState
        : ref.watch(
            linkClientControllerProvider.select(
              (s) => s.connectionFor(serverId!),
            ),
          );
    // Reading tags and previewing a re-enrich are steps of another change.
    final jobs = state.jobs.reversed
        .where(
          (job) =>
              job.action != LinkLibraryAction.readMetadata &&
              job.action != LinkLibraryAction.reEnrichPreview,
        )
        .toList();
    final l10n = context.l10n;
    final tokens = context.tokens;
    final theme = Theme.of(context);
    final (emptyKind, empty) = !state.loaded || jobs.isNotEmpty
        ? ('', null)
        : state.supported
        ? (
            'none',
            EmptyState(
              icon: Icons.history,
              title: l10n.linkFileJobsEmpty,
              message: l10n.linkFileJobsEmptyMessage,
            ),
          )
        : connection == LinkConnectionState.connected
        ? (
            'unsupported',
            EmptyState(
              icon: Icons.system_update_alt,
              title: l10n.linkFileJobs,
              message: l10n.linkFileJobsUnsupported,
            ),
          )
        : (
            'disconnected',
            EmptyState(
              icon: Icons.link_off,
              title: l10n.linkConnectionDisconnected,
            ),
          );
    Widget description(EdgeInsetsGeometry padding) => Padding(
      padding: padding,
      child: Text(
        l10n.linkFileActionsDescription(linkDesktopName(client)),
        style: theme.textTheme.bodyMedium?.copyWith(
          color: theme.colorScheme.onSurfaceVariant,
        ),
      ),
    );
    final group = SettingsGroup(
      children: [
        for (final (i, job) in jobs.indexed)
          LinkLibraryJobRow(
            key: ValueKey(job.id),
            job: job,
            showDivider: i < jobs.length - 1,
            onCancel: () async {
              try {
                await ref.read(provider.notifier).cancel(job.id);
                return true;
              } on Object catch (error) {
                if (!context.mounted) return false;
                final name = linkDesktopName(client);
                showAppSnackBar(
                  context,
                  content: Text(
                    linkRefusedText(l10n, name, error) ??
                        l10n.linkRequestFailed(name),
                  ),
                );
                return false;
              }
            },
          ),
      ],
    );
    if (materialRefreshedLayout(context)) {
      // Rows hold the list's place while it loads and what comes fades over
      // them; the sheet eases its own height. The box takes the sheet's own
      // edges as the Devices sheet does, the note the title's.
      return ListView(
        controller: scrollController,
        shrinkWrap: true,
        padding: EdgeInsets.only(bottom: tokens.gapLg),
        children: [
          StepSwap(
            value: !state.loaded
                ? 'loading'
                : empty == null
                ? 'jobs'
                : emptyKind,
            step: 0,
            child: !state.loaded
                ? const LinkRowsSkeleton(rows: 2)
                : empty ??
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          LayoutBuilder(
                            builder: (context, constraints) {
                              final inset =
                                  settingsHorizontalInset(
                                    context,
                                    constraints.maxWidth,
                                  ) +
                                  tokens.gapSm;
                              return description(
                                EdgeInsetsDirectional.fromSTEB(
                                  inset,
                                  0,
                                  inset,
                                  tokens.gapSm,
                                ),
                              );
                            },
                          ),
                          group,
                        ],
                      ),
          ),
        ],
      );
    }
    return ListView(
      controller: scrollController,
      shrinkWrap: true,
      padding: EdgeInsets.fromLTRB(tokens.gapMd, 0, tokens.gapMd, tokens.gapLg),
      children: [
        if (!state.loaded)
          Padding(
            padding: EdgeInsets.all(tokens.gapXl),
            child: const Center(child: AppLoadingIndicator()),
          )
        else if (empty != null)
          empty
        else ...[
          description(
            EdgeInsetsDirectional.fromSTEB(
              tokens.gapSm,
              0,
              tokens.gapSm,
              tokens.gapMd,
            ),
          ),
          group,
        ],
      ],
    );
  }
}

/// Shared progress and results for file changes on the phone and computer.
class LinkLibraryJobRow extends StatefulWidget {
  const LinkLibraryJobRow({
    super.key,
    required this.job,
    required this.showDivider,
    this.deviceName,
    this.onCancel,
  });

  final LinkLibraryJob job;
  final bool showDivider;
  final String? deviceName;

  /// Stops the job; false when the stop did not reach the computer.
  final Future<bool> Function()? onCancel;

  @override
  State<LinkLibraryJobRow> createState() => _LinkLibraryJobRowState();
}

class _LinkLibraryJobRowState extends State<LinkLibraryJobRow> {
  /// Stop was pressed; the computer ends the job after the current song.
  bool _stopping = false;

  LinkLibraryJob get job => widget.job;
  bool get showDivider => widget.showDivider;
  String? get deviceName => widget.deviceName;
  Future<bool> Function()? get onCancel => widget.onCancel;

  @override
  void didUpdateWidget(LinkLibraryJobRow oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!job.active || job.id != oldWidget.job.id) _stopping = false;
  }

  Future<void> _stop() async {
    // Refreshed Material shows the stop taken at once, as a busy row.
    if (materialRefreshedLayout(context)) setState(() => _stopping = true);
    final taken = await onCancel?.call() ?? true;
    if (!taken && mounted) setState(() => _stopping = false);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final tokens = context.tokens;
    final progress = l10n.linkFileJobProgress(job.finished, job.total);
    final failures = [
      for (final result in job.results)
        if (result['error'] != null)
          '${result['title']}: ${_resultError(context, result['error'])}',
    ];
    final saved = [
      if (job.action == LinkLibraryAction.saveCover ||
          job.action == LinkLibraryAction.saveLyrics)
        for (final result in job.results)
          if (result['fileName'] case final String fileName)
            job.action == LinkLibraryAction.saveCover
                ? l10n.trackCoverSaved(fileName)
                : l10n.trackLyricsSaved(fileName),
    ];
    final changed = [
      if (deviceName != null)
        for (final result in job.results)
          if (result['error'] == null && result['title'] is String)
            result['title'] as String,
    ];
    final detailStyle = theme.textTheme.bodySmall;
    final subtitle = [
      if (deviceName != null) l10n.linkFileJobRequestedBy(deviceName!),
      if (job.status == LinkLibraryJobStatus.queued)
        l10n.linkFileJobQueued
      else if (job.active && job.currentTitle.isNotEmpty)
        job.currentTitle,
      progress,
      if (job.failed > 0) l10n.linkFileJobFailedCount(job.failed),
    ].join(' · ');
    if (context.isMornye && isDesktopPlatform) {
      return _desktop(
        context,
        subtitle: subtitle,
        failures: failures,
        saved: saved,
        changed: changed,
      );
    }
    final refreshed = materialRefreshedLayout(context);
    final stoppable = job.active && onCancel != null;
    final Widget trailing = stoppable
        ? AppIconButton(
            icon: const AppIcon.adaptive(Icons.stop_circle_outlined),
            tooltip: l10n.linkFileCancelHint,
            onPressed: _stop,
          )
        : Text(
            _jobEnd(l10n, job),
            style: theme.textTheme.labelLarge?.copyWith(
              color: colorScheme.onSurfaceVariant,
            ),
          );
    final Widget? footer = job.active
        ? Padding(
            padding: EdgeInsets.only(top: tokens.gapSm),
            child: AppProgressIndicator.linear(
              value: job.total == 0 || job.status == LinkLibraryJobStatus.queued
                  ? null
                  : job.finished / job.total,
            ),
          )
        : failures.isEmpty && saved.isEmpty && changed.isEmpty
        ? null
        : Padding(
            padding: EdgeInsets.only(top: tokens.gapXs),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (final title in changed) Text(title, style: detailStyle),
                for (final line in failures)
                  Text(
                    line,
                    style: detailStyle?.copyWith(color: colorScheme.error),
                  ),
                for (final line in saved)
                  Text(
                    line,
                    style: detailStyle?.copyWith(
                      color: colorScheme.onSurfaceVariant,
                    ),
                  ),
              ],
            ),
          );
    return SettingsItem(
      icon: linkLibraryActionIcon(job.action),
      title: linkLibraryActionLabel(context, job.action),
      subtitle: subtitle,
      showDivider: showDivider,
      busy: refreshed && _stopping && job.active,
      // Refreshed Material eases from the stop button to the result, and
      // fades the progress into the lines of a job that ends with some.
      trailing: refreshed
          ? DownloadStateSwitcher(
              state: stoppable ? 'stop' : job.status,
              child: trailing,
            )
          : trailing,
      footer: refreshed && footer != null
          ? StepSwap(value: job.active, step: 0, child: footer)
          : footer,
    );
  }

  /// Mornye on a computer: a plain row with 11 pt detail lines, a gray
  /// status or a stop glyph at its end and a thin progress bar.
  Widget _desktop(
    BuildContext context, {
    required String subtitle,
    required List<String> failures,
    required List<String> saved,
    required List<String> changed,
  }) {
    final l10n = context.l10n;
    final scheme = Theme.of(context).colorScheme;
    TextStyle detail(Color color) =>
        TextStyle(fontSize: 11, height: 14 / 11, color: color);
    return DesktopPlainRow(
      icon: mornyeIconFor(linkLibraryActionIcon(job.action)),
      title: linkLibraryActionLabel(context, job.action),
      subtitle: subtitle,
      rule: showDivider,
      trailing: job.active && onCancel != null
          ? NetworkDesktopGlyphButton(
              tooltip: l10n.linkFileCancelHint,
              icon: CupertinoIcons.stop_circle,
              onPressed: onCancel,
            )
          : Text(
              _jobEnd(l10n, job),
              style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant),
            ),
      footer: job.active
          ? Padding(
              padding: const EdgeInsets.only(top: 6),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 360),
                child: AppProgressIndicator.linear(
                  value:
                      job.total == 0 ||
                          job.status == LinkLibraryJobStatus.queued
                      ? null
                      : job.finished / job.total,
                  minHeight: 4,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            )
          : failures.isEmpty && saved.isEmpty && changed.isEmpty
          ? null
          : Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  for (final title in changed)
                    Text(title, style: detail(scheme.onSurfaceVariant)),
                  for (final line in failures)
                    Text(line, style: detail(scheme.error)),
                  for (final line in saved)
                    Text(line, style: detail(scheme.onSurfaceVariant)),
                ],
              ),
            ),
    );
  }
}

/// How a finished [job] ended.
String _jobEnd(AppLocalizations l10n, LinkLibraryJob job) => switch (job) {
  LinkLibraryJob(reason: linkForbiddenCode) => l10n.linkFileJobNotAllowed,
  LinkLibraryJob(status: LinkLibraryJobStatus.cancelled) =>
    l10n.linkFileJobCancelled,
  _ => l10n.linkFileJobCompleted,
};
