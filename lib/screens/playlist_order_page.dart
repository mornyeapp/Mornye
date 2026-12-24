import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/providers/library_collections_provider.dart';
import 'package:mornye/providers/playlist_order_provider.dart';
import 'package:mornye/theme/app_tokens.dart';
import 'package:mornye/utils/adaptive_layout.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/widgets/app_icon.dart';
import 'package:mornye/widgets/app_snack_bar.dart';
import 'package:mornye/widgets/discard_changes_dialog.dart';
import 'package:mornye/widgets/playlist_cover.dart';
import 'package:mornye/widgets/priority_settings_scaffold.dart';
import 'package:mornye/widgets/reorder_lift.dart';
import 'package:mornye/widgets/scaled_drag_proxy.dart';
import 'package:mornye/widgets/track_card.dart';

/// Drags the playlists into the custom order. Rows drag by their handle or
/// after a long press, so a touch drag elsewhere still scrolls.
class PlaylistOrderPage extends ConsumerStatefulWidget {
  const PlaylistOrderPage({super.key});

  @override
  ConsumerState<PlaylistOrderPage> createState() => _PlaylistOrderPageState();
}

class _PlaylistOrderPageState extends ConsumerState<PlaylistOrderPage> {
  late final List<UserPlaylistCollection> _playlists = ref
      .read(playlistOrderProvider)
      .arrange(ref.read(libraryCollectionsProvider).playlists);
  bool _hasChanges = false;

  @override
  Widget build(BuildContext context) {
    final filled = collectionTrackCardStyle(context) == TrackCardStyle.filled;
    return PrioritySettingsScaffold(
      hasChanges: _hasChanges,
      title: context.l10n.playlistEditOrder,
      description: isDesktopPlatform
          ? context.l10n.playlistsOrderDescriptionPointer
          : context.l10n.playlistsOrderDescription,
      onSave: _save,
      onConfirmDiscard: showDiscardChangesDialog,
      slivers: [
        SliverPadding(
          padding: EdgeInsets.symmetric(horizontal: wideListInset(context)),
          sliver: SliverReorderableList(
            proxyDecorator: ScaledDragProxy.plain,
            onReorderStart: reorderPickUpTick(context),
            itemCount: _playlists.length,
            itemBuilder: (context, index) {
              final playlist = _playlists[index];
              final row = _row(context, playlist, index);
              return ReorderableDelayedDragStartListener(
                key: ValueKey(playlist.id),
                index: index,
                child: filled
                    ? TrackCardSegment.at(
                        index: index,
                        count: _playlists.length,
                        child: row,
                      )
                    : row,
              );
            },
            onReorderItem: (oldIndex, newIndex) => setState(() {
              _playlists.insert(newIndex, _playlists.removeAt(oldIndex));
              _hasChanges = true;
            }),
          ),
        ),
      ],
    );
  }

  Widget _row(
    BuildContext context,
    UserPlaylistCollection playlist,
    int index,
  ) {
    final size = context.tokens.coverCompact;
    return TrackCard(
      style: collectionTrackCardStyle(context),
      leadingArtwork: true,
      leadingWidth: size,
      leading: ClipRRect(
        borderRadius: context.tokens.borderRadiusThumb,
        child: SizedBox.square(
          dimension: size,
          child: PlaylistCover(playlist: playlist, size: size),
        ),
      ),
      title: playlist.name,
      subtitle: Text(
        context.l10n.collectionPlaylistTracks(playlist.trackCount),
      ),
      trailing: ReorderableDragStartListener(
        index: index,
        child: SizedBox.square(
          dimension: context.tokens.minTouchTarget,
          child: AppIcon.adaptive(
            Icons.drag_handle,
            color: Theme.of(context).colorScheme.onSurfaceVariant,
          ),
        ),
      ),
    );
  }

  Future<void> _save() async {
    await ref.read(playlistOrderProvider.notifier).setOrder([
      for (final playlist in _playlists) playlist.id,
    ]);
    if (!mounted) return;
    setState(() => _hasChanges = false);
    showAppSnackBar(
      context,
      content: Text(context.l10n.playlistEditOrderSaved),
    );
    Navigator.pop(context);
  }
}
