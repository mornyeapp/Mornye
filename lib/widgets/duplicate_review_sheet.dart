import 'dart:async';

import 'package:cupertino_ui/cupertino_ui.dart'
    show CupertinoColors, CupertinoDynamicColor, CupertinoIcons;
import 'package:material_ui/material_ui.dart';
import 'package:mornye/theme/app_tokens.dart';
import 'package:mornye/theme/mornye_icons.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/widgets/app_alert_dialog.dart';
import 'package:mornye/widgets/app_bottom_sheet.dart';
import 'package:mornye/widgets/app_icon_button.dart';
import 'package:mornye/widgets/app_loading_indicator.dart';
import 'package:mornye/widgets/desktop/desktop_info_section.dart'
    show desktopInfoNoteStyle;
import 'package:mornye/widgets/desktop/desktop_page_controls.dart'
    show DesktopGlyphButton, DesktopHairline, DesktopTextAction;
import 'package:mornye/widgets/desktop/desktop_sheet_controls.dart';
import 'package:mornye/widgets/expressive_button.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/providers/download_history_provider.dart';
import 'package:mornye/providers/local_library_provider.dart';
import 'package:mornye/providers/song_leftovers_provider.dart';
import 'package:mornye/services/downloaded_embedded_cover_resolver.dart';
import 'package:mornye/services/batch_work.dart';
import 'package:mornye/services/library_database.dart';
import 'package:mornye/utils/duplicate_cleanup_policy.dart';
import 'package:mornye/utils/logger.dart';
import 'package:mornye/widgets/audio_quality_badges.dart';
import 'package:mornye/widgets/settings_group.dart';
import 'package:mornye/widgets/sheet_pages.dart';

final duplicateReviewGroupsLoaderProvider =
    Provider<Future<List<IsrcDuplicateGroup>> Function()>(
      (ref) => LibraryDatabase.instance.findIsrcDuplicateGroups,
    );

final _log = AppLogger('DuplicateReview');

/// Bottom sheet listing tracks that exist more than once (same ISRC) across
/// download history and the local library, with keep-best and per-copy
/// delete actions.
class DuplicateReviewSheet extends ConsumerStatefulWidget {
  const DuplicateReviewSheet({super.key});

  /// Its questions are pages of the same sheet and lead back to the list.
  static Future<void> show(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final title = context.l10n.duplicatesTitle;
    const maxHeightFactor = 0.85;
    return SheetFlow.run<void>(
      context,
      (flow) => flow
          .step<void>(
            (_) => AppBottomSheet(
              title: title,
              maxHeightFactor: maxHeightFactor,
              child: const DuplicateReviewSheet(),
            ),
            otherwise: () => showAppBottomSheet<void>(
              context: context,
              useRootNavigator: true,
              backgroundColor: colorScheme.surfaceContainerHigh,
              title: title,
              maxHeightFactor: maxHeightFactor,
              builder: (_) => const DuplicateReviewSheet(),
            ),
          )
          .ask(),
    );
  }

  @override
  ConsumerState<DuplicateReviewSheet> createState() =>
      _DuplicateReviewSheetState();
}

class _DuplicateReviewSheetState extends ConsumerState<DuplicateReviewSheet> {
  late final LocalLibraryNotifier _localLibraryNotifier;
  late Future<List<IsrcDuplicateGroup>> _groupsFuture;
  bool _deletedLocalRows = false;
  bool _deleteActionInProgress = false;

  /// What the last delete did. It shows in the sheet, as a page snackbar
  /// would be painted behind it.
  String? _notice;
  bool _noticeIsError = false;

  @override
  void initState() {
    super.initState();
    _localLibraryNotifier = ref.read(localLibraryProvider.notifier);
    _groupsFuture = _loadGroups();
  }

  @override
  void dispose() {
    if (_deletedLocalRows) {
      unawaited(_localLibraryNotifier.reloadFromStorage());
    }
    super.dispose();
  }

  /// The copies stay in view until the new list is there.
  Future<void> _reload() async {
    final groups = _loadGroups();
    setState(() {
      _groupsFuture = groups;
    });
    try {
      await groups;
    } catch (_) {
      // The sheet shows the error with a way to try again.
    }
  }

  Future<List<IsrcDuplicateGroup>> _loadGroups() async {
    try {
      return await ref.read(duplicateReviewGroupsLoaderProvider)();
    } catch (error, stack) {
      _log.e('Could not load duplicate copies', error, stack);
      rethrow;
    }
  }

  String _qualityLabel(IsrcDuplicateEntry entry) {
    var format = entry.format?.trim().toUpperCase() ?? '';
    if (format.isEmpty) {
      format = p
          .extension(
            DownloadedEmbeddedCoverResolver.cleanFilePath(entry.filePath),
          )
          .replaceFirst('.', '')
          .toUpperCase();
    }
    final bitDepth = entry.bitDepth ?? 0;
    final sampleRate = entry.sampleRate ?? 0;
    if (bitDepth > 0 && sampleRate > 0) {
      final khz = sampleRate / 1000;
      final khzText = khz % 1 == 0 ? khz.toInt().toString() : khz.toString();
      return format.isEmpty
          ? '$bitDepth/$khzText'
          : '$bitDepth/$khzText $format';
    }
    final bitrate = entry.bitrate ?? 0;
    if (bitrate > 0) {
      return '${bitrate}k${format.isEmpty ? '' : ' $format'}';
    }
    return format;
  }

  String _displayPath(String path) {
    final cleaned = DownloadedEmbeddedCoverResolver.cleanFilePath(path);
    try {
      return Uri.decodeFull(cleaned);
    } on FormatException {
      return cleaned;
    } on ArgumentError {
      return cleaned;
    }
  }

  Future<bool> _confirmDelete(String message, DuplicateCleanupPlan plan) async {
    final l10n = context.l10n;
    final content = SizedBox(
      width: 400,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.45,
        ),
        child: ListView.builder(
          shrinkWrap: true,
          primary: false,
          padding: EdgeInsets.zero,
          itemCount: plan.groupCount + 1,
          itemBuilder: (context, index) {
            if (index == 0) {
              return Text('$message\n\n${l10n.duplicatesVerificationNote}');
            }
            final group = plan.groups[index - 1];
            return Padding(
              padding: const EdgeInsets.only(top: 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    group.retainedEntries.first.trackName,
                    style: Theme.of(context).textTheme.titleSmall,
                  ),
                  Text(l10n.duplicatesKeep),
                  for (final entry in group.retainedEntries)
                    Text(_displayPath(entry.filePath)),
                  const SizedBox(height: 8),
                  Text(
                    l10n.dialogDelete,
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
                  for (final entry in group.entriesToDelete)
                    Text(_displayPath(entry.filePath)),
                ],
              ),
            );
          },
        ),
      ),
    );
    final confirmed = await SheetFlow.choose<bool>(
      context,
      (_) => SheetQuestionPage(
        title: l10n.dialogDeleteSelectedTitle,
        content: content,
        confirmLabel: l10n.dialogDelete,
        cancelLabel: l10n.dialogCancel,
        removes: true,
      ),
      otherwise: () => showAppConfirmDialog(
        context,
        title: l10n.dialogDeleteSelectedTitle,
        content: content,
        confirmLabel: l10n.dialogDelete,
        destructive: true,
        errorConfirm: true,
      ),
    );
    return (confirmed ?? false) && mounted;
  }

  Future<void> _deleteEntries(DuplicateCleanupPlan plan) async {
    final historyNotifier = ref.read(downloadHistoryProvider.notifier);
    final route = ModalRoute.of(context);
    final l10n = context.l10n;
    final work = BatchWork(
      title: l10n.linkFileDeleting,
      total: plan.groupCount,
      single: plan.entriesToDelete.length > 1,
      l10n: l10n,
    );
    final delete = ref.read(songLeftoversProvider).deleteDuplicate;
    bool stopped() => work.cancelled || !mounted || route?.isActive == false;
    var failed = 0;
    await work.run(() async {
      final (:deleted, :skipped) = await deleteReviewedDuplicateCopies(
        plan: plan,
        cancelled: stopped,
        onProgress: (current, total) {
          work.update(current: current);
          setState(() {
            _noticeIsError = false;
            _notice = context.l10n.duplicatesChecking(current, total);
          });
        },
        deleteFile: (path, verify) async {
          final removed = await delete(path, verify);
          // Copies that Cancel left alone did not fail.
          if (!removed && !stopped()) failed++;
          return removed;
        },
        removePhysicalFile: (path) async {
          // A download may also be indexed by a scan. Clear both references so
          // playlist resolution by ISRC finds the surviving file, not a ghost.
          await historyNotifier.removePhysicalFiles([path]);
          await _localLibraryNotifier.removePhysicalFiles([path]);
        },
        removeIndexEntry: (entry) async {
          if (entry.source == 'downloaded') {
            await historyNotifier.removeFromHistory(entry.id);
          } else {
            await LibraryDatabase.instance.deleteByPath(entry.filePath);
            _deletedLocalRows = true;
          }
        },
      );
      if (stopped()) work.cancel();
      work.failed = deleted == 0 && failed > 0;
      work.summary = [
        if (deleted > 0 || failed == 0) l10n.snackbarDeletedTracks(deleted),
        if (failed > 0) l10n.duplicatesCopiesNotDeleted(failed),
        if (skipped > 0) l10n.duplicatesVerificationFailed,
      ].join('\n');
    });
    if (!mounted) return;
    _notice = work.summary;
    _noticeIsError = failed > 0;
    await _reload();
  }

  Future<void> _confirmAndDelete({
    required String message,
    required DuplicateCleanupPlan plan,
  }) async {
    if (_deleteActionInProgress || plan.groups.isEmpty) return;
    setState(() => _deleteActionInProgress = true);
    try {
      final confirmed = await _confirmDelete(message, plan);
      if (confirmed) {
        await _deleteEntries(plan);
      }
    } catch (error) {
      if (mounted) {
        _notice = context.friendlyError(error);
        _noticeIsError = true;
        await _reload();
      }
    } finally {
      if (mounted) {
        setState(() => _deleteActionInProgress = false);
      }
    }
  }

  Future<void> _keepBest(IsrcDuplicateGroup group) async {
    final plan = buildKeepBestAllDuplicatePlan([group]);
    await _confirmAndDelete(
      message: context.l10n.duplicatesKeepBestMessage(
        plan.entriesToDelete.length,
        group.entries.first.trackName,
      ),
      plan: plan,
    );
  }

  Future<void> _keepBestAll(List<IsrcDuplicateGroup> groups) async {
    final plan = buildKeepBestAllDuplicatePlan(groups);
    await _confirmAndDelete(
      message: context.l10n.duplicatesKeepBestAllMessage(
        plan.entriesToDelete.length,
        plan.groupCount,
      ),
      plan: plan,
    );
  }

  Future<void> _deleteSingle(
    IsrcDuplicateGroup group,
    IsrcDuplicateEntry entry,
  ) async {
    await _confirmAndDelete(
      message: context.l10n.duplicatesDeleteCopyMessage(entry.trackName),
      plan: buildDeleteCopyPlan(group, entry),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return FutureBuilder<List<IsrcDuplicateGroup>>(
      future: _groupsFuture,
      builder: (context, snapshot) {
        if (context.isMornye && isDesktopPlatform) {
          return _desktop(context, snapshot);
        }
        if (snapshot.connectionState != ConnectionState.done &&
            !snapshot.hasData) {
          return const Padding(
            padding: EdgeInsets.all(32),
            child: Center(child: AppLoadingIndicator()),
          );
        }
        if (snapshot.hasError) {
          return Padding(
            padding: const EdgeInsets.fromLTRB(24, 8, 24, 32),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  context.friendlyError(snapshot.error!),
                  style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                    color: colorScheme.onSurface,
                  ),
                ),
                const SizedBox(height: 16),
                ExpressiveButton(
                  onPressed: _reload,
                  child: Text(context.l10n.dialogRetry),
                ),
              ],
            ),
          );
        }
        final groups = snapshot.data ?? const [];
        if (groups.isEmpty) {
          return Padding(
            padding: const EdgeInsets.fromLTRB(24, 8, 24, 32),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                ?_buildNotice(context, colorScheme),
                Text(
                  context.l10n.duplicatesEmpty,
                  style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                    color: colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          );
        }
        // shrinkWrap keeps a small sheet compact but builds every
        // group eagerly; past a screenful, switch to a lazy
        // full-height list so a large duplicate set can't jank the
        // opening frame.
        final compact = groups.length <= 12;
        return ListView.builder(
          shrinkWrap: compact,
          itemCount: groups.length + 1,
          itemBuilder: (context, index) {
            if (index == 0) {
              return _buildKeepBestAllAction(context, colorScheme, groups);
            }
            return _buildGroup(context, colorScheme, groups[index - 1]);
          },
        );
      },
    );
  }

  /// The review on a computer panel: each song a 13 pt heading with Keep
  /// best at its end over plain rows for its copies, and the panel's push
  /// buttons at the bottom right.
  Widget _desktop(
    BuildContext context,
    AsyncSnapshot<List<IsrcDuplicateGroup>> snapshot,
  ) {
    final l10n = context.l10n;
    final colors = Theme.of(context).colorScheme;
    final gutter = context.tokens.gapXl;
    final gray = desktopInfoNoteStyle(context);
    final groups = snapshot.data ?? const <IsrcDuplicateGroup>[];
    final done =
        snapshot.connectionState == ConnectionState.done || snapshot.hasData;
    final notice = _notice;
    Widget quiet(String text) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 18),
      child: Text(text, textAlign: TextAlign.center, style: gray),
    );
    final Widget body;
    if (!done) {
      body = const Padding(
        padding: EdgeInsets.all(18),
        child: Center(
          heightFactor: 1,
          child: AppLoadingIndicator(size: 16, strokeWidth: 2),
        ),
      );
    } else if (snapshot.hasError) {
      body = quiet(context.friendlyError(snapshot.error!));
    } else if (groups.isEmpty) {
      body = quiet(l10n.duplicatesEmpty);
    } else {
      body = ListView.builder(
        shrinkWrap: groups.length <= 12,
        padding: EdgeInsets.zero,
        itemCount: groups.length,
        itemBuilder: (context, index) => _desktopGroup(
          context,
          groups[index],
          last: index == groups.length - 1,
        ),
      );
    }
    return Padding(
      key: const ValueKey('duplicate-review-desktop'),
      padding: EdgeInsets.symmetric(horizontal: gutter),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (notice != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Text(
                notice,
                style: gray.copyWith(
                  color: _noticeIsError ? colors.error : colors.onSurface,
                ),
              ),
            ),
          if (done && !snapshot.hasError && groups.isNotEmpty)
            const DesktopHairline(),
          Flexible(child: body),
          if (done && !snapshot.hasError && groups.isNotEmpty)
            const DesktopHairline(),
          DesktopSheetButtons(
            children: [
              if (done && snapshot.hasError)
                DesktopPushButton(label: l10n.dialogRetry, onPressed: _reload)
              else if (groups.isNotEmpty)
                DesktopPushButton(
                  label: l10n.duplicatesKeepBestAll,
                  destructive: true,
                  busy: _deleteActionInProgress,
                  onPressed: _deleteActionInProgress
                      ? null
                      : () => _keepBestAll(groups),
                ),
              DesktopPushButton(
                label: l10n.dialogDone,
                accent: true,
                onPressed: () => Navigator.maybePop(context),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _desktopGroup(
    BuildContext context,
    IsrcDuplicateGroup group, {
    required bool last,
  }) {
    final l10n = context.l10n;
    final colors = Theme.of(context).colorScheme;
    final first = group.entries.first;
    final busy = _deleteActionInProgress;
    final red = CupertinoDynamicColor.resolve(
      CupertinoColors.systemRed,
      context,
    );
    const indent = 16.0;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: 10, bottom: 4),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      first.trackName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 13,
                        height: 16 / 13,
                        fontWeight: FontWeight.w600,
                        color: colors.onSurface,
                      ),
                    ),
                    Text(
                      [
                        first.artistName,
                        group.isrc,
                      ].where((part) => part.trim().isNotEmpty).join(' · '),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 11,
                        height: 14 / 11,
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              DesktopTextAction(
                label: l10n.duplicatesKeepBest,
                onPressed: busy ? null : () => _keepBest(group),
              ),
            ],
          ),
        ),
        for (var i = 0; i < group.entries.length; i++) ...[
          const DesktopHairline(indent: indent),
          Padding(
            padding: const EdgeInsetsDirectional.fromSTEB(indent, 6, 0, 6),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        _qualityLabel(group.entries[i]),
                        style: TextStyle(
                          fontSize: 13,
                          height: 16 / 13,
                          color: colors.onSurface,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                      Text(
                        _displayPath(group.entries[i].filePath),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 11,
                          height: 14 / 11,
                          color: colors.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                DesktopGlyphButton(
                  icon: CupertinoIcons.trash,
                  label: l10n.dialogDelete,
                  color: red,
                  onPressed: busy
                      ? null
                      : () => _deleteSingle(group, group.entries[i]),
                ),
              ],
            ),
          ),
        ],
        if (!last) ...[const SizedBox(height: 4), const DesktopHairline()],
      ],
    );
  }

  Widget? _buildNotice(BuildContext context, ColorScheme colorScheme) {
    final notice = _notice;
    if (notice == null) return null;
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Text(
        notice,
        style: Theme.of(context).textTheme.bodyMedium?.copyWith(
          color: _noticeIsError ? colorScheme.error : colorScheme.onSurface,
        ),
      ),
    );
  }

  Widget _buildKeepBestAllAction(
    BuildContext context,
    ColorScheme colorScheme,
    List<IsrcDuplicateGroup> groups,
  ) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ?_buildNotice(context, colorScheme),
          // A phone keeps the deleting action quiet: red outline and label.
          if (materialPhoneLayout(context))
            ExpressiveButton(
              outlined: true,
              onPressed: _deleteActionInProgress
                  ? null
                  : () => _keepBestAll(groups),
              style: OutlinedButton.styleFrom(
                foregroundColor: colorScheme.error,
                side: BorderSide(color: colorScheme.error),
              ),
              icon: _deleteActionInProgress
                  ? AppLoadingIndicator(
                      size: 18,
                      strokeWidth: 2,
                      color: colorScheme.error,
                    )
                  : Icon(context.adaptiveIcon(Icons.delete_sweep_outlined)),
              child: Text(context.l10n.duplicatesKeepBestAll),
            )
          else
            ExpressiveButton(
              onPressed: _deleteActionInProgress
                  ? null
                  : () => _keepBestAll(groups),
              style: FilledButton.styleFrom(
                backgroundColor: colorScheme.error,
                foregroundColor: colorScheme.onError,
              ),
              icon: _deleteActionInProgress
                  ? AppLoadingIndicator(
                      size: 18,
                      strokeWidth: 2,
                      color: colorScheme.onError,
                    )
                  : Icon(context.adaptiveIcon(Icons.delete_sweep_outlined)),
              child: Text(context.l10n.duplicatesKeepBestAll),
            ),
        ],
      ),
    );
  }

  Widget _buildGroup(
    BuildContext context,
    ColorScheme colorScheme,
    IsrcDuplicateGroup group,
  ) {
    final first = group.entries.first;
    return SettingsGroup(
      connected: true,
      children: [
        Padding(
          padding: const EdgeInsetsDirectional.fromSTEB(16, 12, 8, 4),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      first.trackName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      [
                        if (first.artistName.isNotEmpty) first.artistName,
                        group.isrc,
                      ].join(' • '),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              ExpressiveButton(
                text: true,
                onPressed: _deleteActionInProgress
                    ? null
                    : () => _keepBest(group),
                child: Text(context.l10n.duplicatesKeepBest),
              ),
            ],
          ),
        ),
        for (var i = 0; i < group.entries.length; i++)
          ListTile(
            dense: true,
            title: Row(
              children: [
                if (_qualityLabel(group.entries[i]) case final label
                    when label.isNotEmpty) ...[
                  AudioQualityBadge(label: label, colorScheme: colorScheme),
                  const SizedBox(width: 8),
                ],
                Expanded(
                  child: Text(
                    _displayPath(group.entries[i].filePath),
                    maxLines: 3,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ),
              ],
            ),
            trailing: AppIconButton(
              tooltip: context.l10n.dialogDelete,
              icon: Icon(Icons.delete_outline, color: colorScheme.error),
              onPressed: _deleteActionInProgress
                  ? null
                  : () => _deleteSingle(group, group.entries[i]),
            ),
          ),
      ],
    );
  }
}
