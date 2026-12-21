import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/providers/folder_playlists_provider.dart';
import 'package:mornye/providers/playback_provider.dart';
import 'package:mornye/services/folder_playlists.dart';
import 'package:mornye/services/playable_media.dart';
import 'package:mornye/utils/adaptive_layout.dart' show wideListInset;
import 'package:mornye/widgets/app_icon_button.dart';
import 'package:mornye/widgets/app_loading_indicator.dart';
import 'package:mornye/widgets/animation_utils.dart'
    show AlbumTrackListSkeleton;
import 'package:mornye/widgets/app_sliver_header.dart';
import 'package:mornye/widgets/collection_scaffold.dart';
import 'package:mornye/widgets/device_transfer_sheet.dart';
import 'package:mornye/widgets/error_card.dart';
import 'package:mornye/widgets/loaded_sliver_fade_in.dart' show fadeLoadedState;
import 'package:mornye/widgets/motion/rolling_count_text.dart';
import 'package:mornye/widgets/track_card.dart';
import 'package:mornye/widgets/app_snack_bar.dart';

class FolderPlaylistScreen extends ConsumerStatefulWidget {
  const FolderPlaylistScreen({super.key, required this.playlist});
  final FolderPlaylist playlist;

  @override
  ConsumerState<FolderPlaylistScreen> createState() =>
      _FolderPlaylistScreenState();
}

class _FolderPlaylistScreenState extends ConsumerState<FolderPlaylistScreen> {
  final _scroll = ScrollController();

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final file = widget.playlist;
    final contents = ref.watch(
      folderPlaylistContentsProvider((
        sourceId: file.source.id,
        relativePath: file.relativePath,
      )),
    );
    final tracks = contents.value?.tracks ?? const <PlayableMedia>[];
    Future<void> play(int index) async {
      try {
        await ref
            .read(playbackProvider.notifier)
            .playMediaQueue(
              tracks,
              startIndex: index,
              externalPath: tracks[index].source,
            );
      } catch (error) {
        if (context.mounted) {
          showAppSnackBar(context, content: Text(error.toString()));
        }
      }
    }

    // Material sets the page as an album's: numbered rows in a column of
    // their own on the list's column, and a quiet count line.
    final album = materialRefreshedLayout(context);
    final inset = album ? wideListInset(context) : 0.0;
    final theme = Theme.of(context);
    return CollectionScaffold(
      scrollController: _scroll,
      isSelectionMode: false,
      onExitSelectionMode: () {},
      appBar: AppSliverHeader.page(
        title: file.name,
        actions: [
          if (deviceTransferSupported && tracks.isNotEmpty)
            AppIconButton(
              icon: const Icon(Icons.usb_rounded),
              tooltip: context.l10n.deviceTransfer,
              onPressed: () => showDeviceTransfer(
                context,
                tracks,
                missing:
                    (contents.value?.missing ?? 0) +
                    (contents.value?.ambiguous ?? 0),
                playlist: (
                  title: file.name,
                  id: 'folder:${file.source.id}:${file.relativePath}',
                ),
              ),
            ),
          AppIconButton(
            icon: const Icon(Icons.play_arrow_rounded),
            tooltip: context.l10n.tooltipPlay,
            onPressed: tracks.isEmpty ? null : () => play(0),
          ),
        ],
      ),
      slivers: fadeLoadedState(
        context,
        loading: contents.isLoading,
        key: const ValueKey('folder-playlist-state'),
        [
          if (contents.isLoading)
            SliverToBoxAdapter(
              child: album
                  ? Padding(
                      padding: EdgeInsets.symmetric(horizontal: inset),
                      child: const AlbumTrackListSkeleton(itemCount: 8),
                    )
                  : const Center(child: AppLoadingIndicator()),
            )
          else if (contents.hasError)
            SliverToBoxAdapter(
              child: ErrorCard(
                error: context.l10n.folderPlaylistReadFailed,
                colorScheme: Theme.of(context).colorScheme,
                onRetry: () => ref.invalidate(folderPlaylistsProvider),
              ),
            )
          else if (contents.value case final data?)
            SliverToBoxAdapter(
              child: Padding(
                padding: EdgeInsets.symmetric(
                  horizontal: 20 + inset,
                  vertical: 12,
                ),
                child: RollingCountText(
                  [
                    context.l10n.tracksCount(tracks.length),
                    if (data.missing > 0)
                      context.l10n.folderPlaylistMissing(data.missing),
                    if (data.ambiguous > 0)
                      context.l10n.folderPlaylistAmbiguous(data.ambiguous),
                  ].join(' · '),
                  style: album
                      ? theme.textTheme.bodyMedium?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        )
                      : null,
                ),
              ),
            ),
          SliverPadding(
            padding: EdgeInsets.symmetric(horizontal: inset),
            sliver: SliverList.builder(
              itemCount: tracks.length,
              itemBuilder: (context, index) {
                final track = tracks[index];
                return TrackCardSegment.at(
                  index: index,
                  count: tracks.length,
                  child: TrackCard(
                    leadingWidth: album ? 32 : null,
                    leading: album
                        ? SizedBox(
                            width: 32,
                            child: Center(
                              child: Text(
                                '${index + 1}',
                                style: theme.textTheme.bodyMedium?.copyWith(
                                  color: theme.colorScheme.onSurfaceVariant,
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                            ),
                          )
                        : Text('${index + 1}'),
                    title: track.title,
                    subtitle: Text(track.artist),
                    style: collectionTrackCardStyle(context),
                    onTap: () => play(index),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}
