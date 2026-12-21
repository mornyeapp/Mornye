import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/providers/folder_playlists_provider.dart';
import 'package:mornye/providers/playback_provider.dart';
import 'package:mornye/services/folder_playlists.dart';
import 'package:mornye/services/playable_media.dart';
import 'package:mornye/utils/adaptive_layout.dart' show wideListInset;
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/widgets/album_detail_header.dart'
    show HeaderCircleButton, HeaderMoreButton;
import 'package:mornye/widgets/app_icon_button.dart';
import 'package:mornye/widgets/app_loading_indicator.dart';
import 'package:mornye/widgets/animation_utils.dart'
    show AlbumTrackListSkeleton;
import 'package:mornye/widgets/app_sliver_header.dart';
import 'package:mornye/widgets/collection_find.dart';
import 'package:mornye/widgets/collection_scaffold.dart';
import 'package:mornye/widgets/desktop/context_menu.dart'
    show ContextMenuAction;
import 'package:mornye/widgets/device_transfer_sheet.dart';
import 'package:mornye/widgets/error_card.dart';
import 'package:mornye/widgets/header_toolbar_actions.dart'
    show HeaderToolbarGroup;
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

  /// Find narrows the rows; Play and the count keep every song.
  final _find = CollectionFind();
  final _findMatcher = CollectionFindMatcher<PlayableMedia>(
    (track) => collectionFindSongText(track.title, track.artist, track.album),
  );

  @override
  void initState() {
    super.initState();
    _find.addListener(_findChanged);
  }

  void _findChanged() => setState(() {});

  /// A phone's Find bar takes the header's place, over the list's start.
  void _openFind() {
    if (_scroll.hasClients) _scroll.jumpTo(0);
    _find.open();
  }

  /// The header and every song come back, from the top.
  void _closeFind() {
    if (_scroll.hasClients) _scroll.jumpTo(0);
    _find.close();
  }

  @override
  void dispose() {
    _scroll.dispose();
    _find.dispose();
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
    final findable =
        !contents.isLoading && !contents.hasError && tracks.length > 1;
    // Where each shown song stands in [tracks], which it plays on through.
    final findRows = findable ? _findMatcher.rows(tracks, _find.query) : null;
    final shown = findRows?.length ?? tracks.length;
    int whole(int index) => findRows?[index] ?? index;
    void transfer() => showDeviceTransfer(
      context,
      tracks,
      missing:
          (contents.value?.missing ?? 0) + (contents.value?.ambiguous ?? 0),
      playlist: (
        title: file.name,
        id: 'folder:${file.source.id}:${file.relativePath}',
      ),
    );
    final canTransfer = deviceTransferSupported && tracks.isNotEmpty;
    // A phone keeps two controls: Play, and More with the rest.
    final more = [
      if (findable) collectionFindAction(context, _openFind),
      if (canTransfer)
        ContextMenuAction(
          icon: Icons.usb_rounded,
          label: context.l10n.deviceTransfer,
          onSelected: transfer,
        ),
    ];
    final header = _find.isOpen && !isDesktopPlatform
        ? CollectionFindBar(find: _find, title: file.name, onClose: _closeFind)
        : AppSliverHeader.page(
            title: file.name,
            actions: isDesktopPlatform
                ? [
                    if (findable)
                      CollectionFindField(find: _find, title: file.name),
                    if (canTransfer)
                      AppIconButton(
                        icon: const Icon(Icons.usb_rounded),
                        tooltip: context.l10n.deviceTransfer,
                        onPressed: transfer,
                      ),
                    AppIconButton(
                      icon: const Icon(Icons.play_arrow_rounded),
                      tooltip: context.l10n.tooltipPlay,
                      onPressed: tracks.isEmpty ? null : () => play(0),
                    ),
                  ]
                : [
                    HeaderToolbarGroup(
                      children: [
                        HeaderCircleButton(
                          icon: Icons.play_arrow_rounded,
                          tooltip: context.l10n.tooltipPlay,
                          onPressed: tracks.isEmpty ? null : () => play(0),
                        ),
                        // One action alone needs no menu around it.
                        if (more.length == 1)
                          HeaderCircleButton(
                            icon: more.single.icon,
                            tooltip: more.single.label,
                            onPressed: more.single.onSelected,
                          )
                        else if (more.isNotEmpty)
                          HeaderMoreButton(groups: () => [more]),
                      ],
                    ),
                  ],
          );
    final scaffold = CollectionScaffold(
      scrollController: _scroll,
      isSelectionMode: false,
      onExitSelectionMode: () {},
      appBar: header,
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
          // A phone's results start right under its Find bar.
          else if (contents.value case final data? when !_find.isOpen)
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
          if (findRows != null && findRows.isEmpty)
            const CollectionFindNoMatch(),
          SliverPadding(
            padding: EdgeInsets.symmetric(horizontal: inset),
            sliver: SliverList.builder(
              itemCount: shown,
              itemBuilder: (context, row) {
                // A found song keeps its number and plays on from there.
                final index = whole(row);
                final track = tracks[index];
                return TrackCardSegment.at(
                  index: row,
                  count: shown,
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
    return PopScope(
      canPop: !_find.isOpen,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && _find.isOpen) _closeFind();
      },
      child: scaffold,
    );
  }
}
