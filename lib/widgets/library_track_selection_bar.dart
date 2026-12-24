import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/services/batch_metadata_re_enrich.dart'
    show ReEnrichTask;
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/widgets/destructive_selection_button.dart';
import 'package:mornye/widgets/re_enrich_review_sheet.dart'
    show reEnrichTaskTitle;
import 'package:mornye/widgets/selection_action_button.dart';
import 'package:mornye/widgets/selection_bottom_bar.dart';
import 'package:mornye/widgets/settings_group.dart'
    show materialRefreshedLayout;

/// Shared Library toolbar for playlist/queue actions and audio file operations.
/// FLAC upgrade applies only to eligible local selections.
class LibraryTrackSelectionBar extends StatelessWidget {
  const LibraryTrackSelectionBar({
    super.key,
    required this.selectedCount,
    required this.allSelected,
    required this.onClose,
    required this.onToggleSelectAll,
    required this.bottomPadding,
    required this.onReEnrich,
    required this.onConvert,
    required this.onReplayGain,
    required this.onDelete,
    this.flacEligibleCount = 0,
    this.onQueueFlac,
    this.playbackActions,
    this.albumDelete = false,
  });

  final int selectedCount;
  final bool allSelected;
  final VoidCallback onClose;
  final VoidCallback onToggleSelectAll;
  final double bottomPadding;

  /// Re-enrich, Edit details and Find lyrics.
  final void Function(ReEnrichTask task) onReEnrich;
  final VoidCallback onConvert;
  final void Function({required bool remove}) onReplayGain;
  final VoidCallback onDelete;

  /// FLAC upgrade is offered when this is positive and [onQueueFlac] is set.
  final int flacEligibleCount;
  final VoidCallback? onQueueFlac;
  final Widget? playbackActions;

  /// Album pages keep delete the full-width button on desktop too, with the
  /// downloaded album labels.
  final bool albumDelete;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final inlineDelete = isDesktopPlatform;
    final hasSelection = selectedCount > 0;
    final deleteLabel = albumDelete
        ? (hasSelection
              ? context.l10n.downloadedAlbumDeleteCount(selectedCount)
              : context.l10n.downloadedAlbumSelectToDelete)
        : (hasSelection
              ? context.l10n.selectionDeleteTracksCount(selectedCount)
              : context.l10n.selectionSelectToDelete);
    // The refreshed bar, at every Material size, gets the phone's entries.
    final phone = materialRefreshedLayout(context);
    Widget replayGain({required bool remove}) => SelectionActionButton(
      id: remove
          ? SelectionActionId.removeReplayGain
          : SelectionActionId.replayGain,
      icon: remove ? Icons.remove_circle_outline : Icons.graphic_eq,
      label: phone
          ? (remove
                ? context.l10n.trackRemoveReplayGain
                : context.l10n.trackReplayGain)
          : remove
          ? context.l10n.selectionRemoveReplayGainCount(selectedCount)
          : context.l10n.selectionReplayGainCount(selectedCount),
      onPressed: hasSelection ? () => onReplayGain(remove: remove) : null,
      colorScheme: colorScheme,
      group: SelectionActionGroup.replayGain,
    );
    Widget tagTool(ReEnrichTask task) {
      final (id, icon) = switch (task) {
        ReEnrichTask.reEnrich => (
          SelectionActionId.reEnrich,
          Icons.auto_fix_high_outlined,
        ),
        ReEnrichTask.editDetails => (
          SelectionActionId.editDetails,
          Icons.edit_outlined,
        ),
        ReEnrichTask.findLyrics => (
          SelectionActionId.findLyrics,
          Icons.lyrics_outlined,
        ),
      };
      final label = reEnrichTaskTitle(context.l10n, task);
      return SelectionActionButton(
        id: id,
        icon: icon,
        label: phone ? label : '$label ($selectedCount)',
        onPressed: hasSelection ? () => onReEnrich(task) : null,
        colorScheme: colorScheme,
        group: SelectionActionGroup.file,
      );
    }

    if (phone) {
      // The phone bar keeps the queue actions in view and lists the rest in
      // its More sheet, whose title carries the count.
      return SelectionBottomBar(
        selectedCount: selectedCount,
        allSelected: allSelected,
        onClose: onClose,
        onToggleSelectAll: onToggleSelectAll,
        bottomPadding: bottomPadding,
        children: [
          ?playbackActions,
          if (onQueueFlac != null && flacEligibleCount > 0)
            SelectionActionButton(
              id: SelectionActionId.flacUpgrade,
              icon: Icons.download_for_offline_outlined,
              label: '${context.l10n.queueFlacAction} ($flacEligibleCount)',
              onPressed: onQueueFlac,
              colorScheme: colorScheme,
              group: SelectionActionGroup.file,
            ),
          tagTool(ReEnrichTask.editDetails),
          tagTool(ReEnrichTask.findLyrics),
          tagTool(ReEnrichTask.reEnrich),
          SelectionActionButton(
            id: SelectionActionId.convert,
            icon: Icons.swap_horiz,
            label: context.l10n.trackConvertFormat,
            onPressed: hasSelection ? onConvert : null,
            colorScheme: colorScheme,
            group: SelectionActionGroup.file,
          ),
          replayGain(remove: false),
          replayGain(remove: true),
          SelectionActionButton(
            id: SelectionActionId.delete,
            icon: Icons.delete_outline,
            label: context.l10n.dialogDelete,
            onPressed: hasSelection ? onDelete : null,
            colorScheme: colorScheme,
            destructive: true,
          ),
        ],
      );
    }
    return SelectionBottomBar(
      selectedCount: selectedCount,
      allSelected: allSelected,
      onClose: onClose,
      onToggleSelectAll: onToggleSelectAll,
      bottomPadding: bottomPadding,
      children: [
        ?playbackActions,
        if (playbackActions != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            // A muted caption, so the group name is not read as a button.
            child: Text(
              context.l10n.trackEditMetadata,
              // A computer's group caption is a small gray line.
              style: context.isMornye && isDesktopPlatform
                  ? Theme.of(context).textTheme.bodyMedium?.copyWith(
                      fontSize: 11,
                      color: colorScheme.onSurfaceVariant,
                    )
                  : Theme.of(context).textTheme.labelLarge?.copyWith(
                      color: colorScheme.onSurfaceVariant,
                    ),
            ),
          ),
        SelectionActionGrid(
          children: [
            if (onQueueFlac != null && flacEligibleCount > 0)
              SelectionActionButton(
                id: SelectionActionId.flacUpgrade,
                icon: Icons.download_for_offline_outlined,
                label: '${context.l10n.queueFlacAction} ($flacEligibleCount)',
                onPressed: onQueueFlac,
                colorScheme: colorScheme,
              ),
            tagTool(ReEnrichTask.editDetails),
            tagTool(ReEnrichTask.findLyrics),
            tagTool(ReEnrichTask.reEnrich),
            SelectionActionButton(
              id: SelectionActionId.convert,
              icon: Icons.swap_horiz,
              label: context.l10n.selectionConvertCount(selectedCount),
              onPressed: hasSelection ? onConvert : null,
              colorScheme: colorScheme,
            ),
            replayGain(remove: false),
            // Desktop keeps delete a toolbar button. It shares a row with
            // the other removal, delete first, so neither wraps onto a row
            // of its own.
            if (inlineDelete)
              Row(
                mainAxisSize: MainAxisSize.min,
                spacing: 8,
                children: [
                  SelectionActionButton(
                    id: SelectionActionId.delete,
                    icon: Icons.delete_outline,
                    label: deleteLabel,
                    onPressed: hasSelection ? onDelete : null,
                    colorScheme: colorScheme,
                    destructive: true,
                  ),
                  replayGain(remove: true),
                ],
              )
            else
              replayGain(remove: true),
          ],
        ),
        if (!inlineDelete) ...[
          const SizedBox(height: 8),
          DestructiveSelectionButton(
            count: selectedCount,
            colorScheme: colorScheme,
            onPressed: onDelete,
            label: albumDelete ? null : deleteLabel,
          ),
        ],
      ],
    );
  }
}
