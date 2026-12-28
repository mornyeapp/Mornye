import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mornye/controllers/batch_track_actions.dart';
import 'package:mornye/controllers/local_track_batch_actions.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/models/library_database_models.dart';
import 'package:mornye/models/unified_library_item.dart';
import 'package:mornye/services/local_track_redownload_service.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/widgets/desktop/context_menu.dart';
import 'package:mornye/widgets/desktop/library_track_menu.dart';
import 'package:mornye/widgets/destructive_selection_button.dart';
import 'package:mornye/widgets/library_selection_playback_actions.dart';
import 'package:mornye/widgets/mornye_selection_bar.dart';
import 'package:mornye/widgets/re_enrich_review_sheet.dart'
    show reEnrichTaskTitle;
import 'package:mornye/widgets/selection_action_button.dart';
import 'package:mornye/widgets/selection_bottom_bar.dart';
import 'package:mornye/widgets/settings_group.dart'
    show materialRefreshedLayout;

/// Search and Folders share an overlay and the same file actions. Each
/// page supplies the selected files in its own order, including for a menu
/// opened on one song outside the selection.
mixin LibraryTrackSelectionMixin<T extends ConsumerStatefulWidget>
    on ConsumerState<T> {
  bool get showsSelectionBar;
  List<UnifiedLibraryItem> get selectedTracks;
  bool allVisibleTracksSelected(int count);
  void selectVisibleTracks();
  void exitSelectionMode();
  void refreshAfterTrackChanges();

  final _overlay = SelectionOverlayController();
  bool _suppressed = false;

  @override
  void dispose() {
    _overlay.dispose();
    super.dispose();
  }

  void resetTrackSelectionBar() {
    _suppressed = false;
    _overlay.hide();
  }

  void syncTrackSelectionBar() {
    if (!showsSelectionBar && !_overlay.isVisible) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (showsSelectionBar && !_suppressed) {
        // A search field stands where Mornye puts Select All and Done.
        _overlay.show(context, _buildBar, coversTop: true);
      } else {
        _overlay.hide();
      }
    });
  }

  void _hide() {
    // A sheet rises over Mornye's bar, which is part of the shell.
    if (mornyePicksInChrome(context) && SelectionOverlayHost.holds(context)) {
      return;
    }
    _suppressed = true;
    _overlay.hide();
  }

  Future<void> _restore({Duration delay = Duration.zero}) async {
    // Wait out the sheet or dialog exit so the bar does not cover it.
    if (delay > Duration.zero) await Future<void>.delayed(delay);
    if (mounted) setState(() => _suppressed = false);
  }

  void _finish() {
    if (!mounted) return;
    _suppressed = false;
    exitSelectionMode();
    refreshAfterTrackChanges();
  }

  Future<void> _reEnrich(List<UnifiedLibraryItem> items, ReEnrichTask task) =>
      reEnrichLibraryTracks(
        context,
        ref,
        items,
        task: task,
        isActive: () => mounted,
        onSelectionHide: () async => _hide(),
        onSelectionRestore: _restore,
        onComplete: _finish,
      );

  Future<void> deleteTracks(List<UnifiedLibraryItem> items) =>
      deleteLibraryTracks(
        context,
        ref,
        items,
        isActive: () => mounted,
        onComplete: _finish,
      );

  Future<bool> showTrackSelectionMenu(
    Offset position, {
    required VoidCallback onPlay,
    required VoidCallback onOpenDetails,
  }) {
    final items = selectedTracks;
    return showContextMenu(
      context,
      position: position,
      subject: libraryTrackMenuSubject(context, items),
      groups: libraryTrackMenuGroups(
        context,
        ref,
        items: items,
        onPlay: onPlay,
        onOpenDetails: onOpenDetails,
        onDone: exitSelectionMode,
        onReEnrich: (task) => _reEnrich(items, task),
        onConvert: () => showBatchConvertSheet(
          context,
          ref,
          items,
          onExitSelectionMode: _finish,
        ),
        onDelete: () => deleteTracks(items),
      ),
    );
  }

  Widget _buildBar(BuildContext _) {
    final items = selectedTracks;
    final allSelected = allVisibleTracksSelected(items.length);
    final flacEligible = items.every((item) => item.localItem != null)
        ? items
              .map((item) => item.localItem!)
              .where(LocalTrackRedownloadService.isFlacUpgradeEligible)
              .toList(growable: false)
        : const <LocalLibraryItem>[];
    return LibraryTrackSelectionBar(
      playbackActions: LibrarySelectionPlaybackActions(
        items: items,
        onClose: exitSelectionMode,
      ),
      selectedCount: items.length,
      covers: menuCoversOf(items),
      allSelected: allSelected,
      onClose: exitSelectionMode,
      onToggleSelectAll: allSelected ? exitSelectionMode : selectVisibleTracks,
      bottomPadding: MediaQuery.paddingOf(context).bottom,
      flacEligibleCount: flacEligible.length,
      onQueueFlac: () => queueLocalTracksAsFlac(
        context,
        ref,
        flacEligible,
        isActive: () => mounted,
        onComplete: exitSelectionMode,
      ),
      onReEnrich: (task) => _reEnrich(items, task),
      onConvert: () => showBatchConvertSheet(
        context,
        ref,
        items,
        onExitSelectionMode: _finish,
        onSheetOpen: _hide,
        onSheetClosed: (_) =>
            _restore(delay: const Duration(milliseconds: 260)),
      ),
      onReplayGain: ({required remove}) => runBatchReplayGain(
        context,
        items,
        remove: remove,
        onExitSelectionMode: exitSelectionMode,
        onConfirmOpen: _hide,
        onConfirmClosed: (confirmed) => _restore(
          delay: confirmed ? Duration.zero : const Duration(milliseconds: 220),
        ),
      ),
      onDelete: () => deleteTracks(items),
    );
  }
}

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
    this.covers = const [],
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

  /// Covers of the selected songs, for the menu under More.
  final List<String> covers;

  /// Album pages keep delete the full-width button on desktop too, with the
  /// downloaded album labels.
  final bool albumDelete;

  String? _summary(BuildContext context) {
    if (playbackActions case LibrarySelectionPlaybackActions(:final items)) {
      final seconds = items.fold(
        0,
        (sum, item) => sum + item.toTrack().duration,
      );
      if (items.length != selectedCount || seconds < 60) return null;
      return context.l10n.albumFooterLength(
        selectedCount,
        (seconds / 60).round(),
      );
    }
    return null;
  }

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
    // Mornye's bars and the refreshed Material one lay the entries out
    // themselves, at every size.
    final phone = context.isMornye || materialRefreshedLayout(context);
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

    Widget delete() => SelectionActionButton(
      id: SelectionActionId.delete,
      icon: Icons.delete_outline,
      label: phone ? context.l10n.dialogDelete : deleteLabel,
      onPressed: hasSelection ? onDelete : null,
      colorScheme: colorScheme,
      destructive: true,
    );

    final fileActions = <Widget>[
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
        label: phone
            ? context.l10n.trackConvertFormat
            : context.l10n.selectionConvertCount(selectedCount),
        onPressed: hasSelection ? onConvert : null,
        colorScheme: colorScheme,
        group: SelectionActionGroup.file,
      ),
      replayGain(remove: false),
      // Keep the two removals together on desktop so neither wraps alone.
      if (inlineDelete && !phone)
        Row(
          mainAxisSize: MainAxisSize.min,
          spacing: 8,
          children: [delete(), replayGain(remove: true)],
        )
      else
        replayGain(remove: true),
      if (phone) delete(),
    ];
    return SelectionBottomBar(
      selectedCount: selectedCount,
      allSelected: allSelected,
      onClose: onClose,
      onToggleSelectAll: onToggleSelectAll,
      bottomPadding: bottomPadding,
      covers: covers,
      summary: isDesktopPlatform ? _summary(context) : null,
      quietForOne: true,
      children: [
        ?playbackActions,
        if (!phone && playbackActions != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            // A muted caption, so the group name is not read as a button.
            child: Text(
              context.l10n.trackEditMetadata,
              style: Theme.of(context).textTheme.labelLarge?.copyWith(
                color: colorScheme.onSurfaceVariant,
              ),
            ),
          ),
        // The refreshed bar groups actions itself in the More sheet.
        if (phone)
          ...fileActions
        else
          SelectionActionGrid(children: fileActions),
        if (!phone && !inlineDelete) ...[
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
