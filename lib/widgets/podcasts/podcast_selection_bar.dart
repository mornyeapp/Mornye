import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/providers/podcast_provider.dart';
import 'package:mornye/widgets/selection_action_button.dart';
import 'package:mornye/widgets/selection_bottom_bar.dart';

/// The selection toolbar of a show page: the count, Select all, Download
/// for the selected episodes not downloaded or downloading yet, and Remove
/// download for those downloaded. A show not followed keeps no downloads.
class PodcastSelectionBar extends ConsumerWidget {
  const PodcastSelectionBar({
    super.key,
    required this.selected,
    required this.allSelected,
    required this.followed,
    required this.onClose,
    required this.onToggleSelectAll,
    required this.onDownload,
    required this.onRemoveDownloads,
    required this.bottomPadding,
  });

  /// The selected episodes in the order on screen.
  final List<PodcastEpisodeView> selected;
  final bool allSelected;
  final bool followed;
  final VoidCallback onClose;
  final VoidCallback onToggleSelectAll;
  final ValueChanged<List<PodcastEpisodeView>> onDownload;
  final ValueChanged<List<PodcastEpisodeView>> onRemoveDownloads;
  final double bottomPadding;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final colorScheme = Theme.of(context).colorScheme;
    final toDownload = <PodcastEpisodeView>[];
    final downloaded = <PodcastEpisodeView>[];
    if (followed) {
      for (final view in selected) {
        final (phase, active) = ref.watch(
          podcastDownloadStateProvider(
            view.id,
          ).select((state) => (state.phase, state.isActive)),
        );
        if (phase == PodcastDownloadPhase.done ||
            (phase == PodcastDownloadPhase.none && view.isDownloaded)) {
          downloaded.add(view);
        } else if (!active) {
          toDownload.add(view);
        }
      }
    }
    return SelectionBottomBar(
      selectedCount: selected.length,
      allSelected: allSelected,
      onClose: onClose,
      onToggleSelectAll: onToggleSelectAll,
      bottomPadding: bottomPadding,
      allSelectedLabel: l10n.podcastSelectionAllSelected,
      tapToSelectLabel: l10n.podcastSelectionTapToSelect,
      children: [
        SelectionActionGrid(
          children: [
            // As the row's own control: no downloads before a follow.
            if (!followed)
              SelectionActionButton(
                id: SelectionActionId.download,
                icon: Icons.download_outlined,
                label: l10n.podcastDownloadNeedsFollow,
                onPressed: null,
                colorScheme: colorScheme,
              )
            else ...[
              SelectionActionButton(
                id: SelectionActionId.download,
                icon: Icons.download_outlined,
                label: l10n.podcastSelectionDownloadCount(toDownload.length),
                onPressed: toDownload.isEmpty
                    ? null
                    : () => onDownload(toDownload),
                colorScheme: colorScheme,
              ),
              if (downloaded.isNotEmpty)
                SelectionActionButton(
                  id: SelectionActionId.removeDownload,
                  icon: Icons.delete_outline,
                  label: l10n.podcastSelectionRemoveDownloadCount(
                    downloaded.length,
                  ),
                  onPressed: () => onRemoveDownloads(downloaded),
                  colorScheme: colorScheme,
                  destructive: true,
                ),
            ],
          ],
        ),
      ],
    );
  }
}
