import 'package:cupertino_ui/cupertino_ui.dart' show CupertinoIcons;
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/models/track.dart';
import 'package:mornye/providers/collection_track_files_provider.dart';
import 'package:mornye/providers/library_collections_provider.dart';
import 'package:mornye/providers/music_player_provider.dart';
import 'package:mornye/providers/playback_provider.dart';
import 'package:mornye/services/playable_media.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/widgets/album_detail_header.dart';
import 'package:mornye/widgets/collection_hero/hero_buttons.dart';
import 'package:mornye/widgets/collection_hero/hero_scope.dart';
import 'package:mornye/widgets/collection_queue_actions.dart';
import 'package:mornye/widgets/desktop/context_menu.dart';
import 'package:mornye/widgets/expressive_button_group.dart';
import 'package:mornye/widgets/header_toolbar_actions.dart';

/// A selection, a scroll or the More menu can rebuild the same header.
/// Recheck its immutable track list only when the loved songs change.
final _allLoved = Provider.autoDispose.family<bool, List<Track>>((ref, tracks) {
  if (tracks.isEmpty) return false;
  ref.watch(libraryCollectionsProvider.select((state) => state.loved));
  return tracks.every(ref.read(libraryCollectionsProvider).isLoved);
});

/// Love all, download all and add to playlist buttons of a track collection
/// header, laid out for desktop, Mornye or Material. All three are disabled
/// while [tracks] is empty.
class CollectionHeaderActions extends StatelessWidget {
  const CollectionHeaderActions({
    super.key,
    required this.tracks,
    required this.onLoveAll,
    required this.downloadIcon,
    required this.onDownloadAll,
    required this.addToPlaylistIcon,
    required this.onAddToPlaylist,
    this.tonalDownload = false,
  });

  final List<Track> tracks;
  final VoidCallback onLoveAll;

  /// The Material download glyph; Mornye uses its filled arrow.
  final IconData downloadIcon;

  /// Hands back the future of its question or picker, which the menu holds.
  final Future<void> Function() onDownloadAll;
  final bool tonalDownload;
  final IconData addToPlaylistIcon;
  final VoidCallback onAddToPlaylist;

  /// The phone menu uses the header's actions, including confirmation and
  /// playlist-specific options. Queue actions require a playable file. With
  /// [shareAsks] the ways to share are the menu's next page.
  Future<void> showMore(
    BuildContext button,
    WidgetRef ref, {
    required VoidCallback? onShare,
    bool shareAsks = false,
    required List<ContextMenuAction> Function() otherActions,
    ContextMenuAction? find,
    MenuSubject? subject,
  }) async {
    final page = ref.context;
    final enabled = tracks.isNotEmpty;
    final media = enabled && ref.read(playerUiEnabledProvider)
        ? await resolveCollectionTrackFiles(
            ref.read(playbackProvider.notifier),
            tracks,
          ).catchError((Object _) => <PlayableMedia>[])
        : const <PlayableMedia>[];
    if (!page.mounted || !button.mounted) return;
    final l10n = page.l10n;
    final allLoved = ref.read(_allLoved(tracks));
    await showHeaderMenu(
      button,
      subject: subject,
      quickActions: [
        ContextMenuAction(
          icon: downloadIcon,
          label: l10n.dialogDownload,
          kind: MenuKind.download,
          hosted: true,
          onSelected: enabled ? onDownloadAll : null,
        ),
        ContextMenuAction(
          icon: allLoved ? Icons.favorite : Icons.favorite_border,
          label: allLoved ? l10n.mornyeFavorited : l10n.mornyeFavorite,
          kind: MenuKind.love,
          checked: allLoved,
          onSelected: enabled ? onLoveAll : null,
        ),
        ContextMenuAction(
          icon: Icons.ios_share,
          label: l10n.trackMetadataShare,
          kind: MenuKind.share,
          hosted: shareAsks,
          onSelected: onShare,
        ),
      ],
      groups: [
        [
          ?find,
          ContextMenuAction(
            icon: Icons.playlist_add,
            label: l10n.collectionAddToPlaylist,
            kind: MenuKind.addToPlaylist,
            onSelected: enabled ? onAddToPlaylist : null,
          ),
        ],
        if (media.isNotEmpty)
          queuePlacementActions(l10n, ({required playNext}) async {
            if (page.mounted) {
              await ref
                  .read(musicPlayerControllerProvider)
                  .enqueueMedia(media, playNext: playNext);
            }
          }),
        otherActions(),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final enabled = tracks.isNotEmpty;
    final mornye = context.isMornye;
    final place = HeroScope.placeOf(context);
    if (place == HeroPlace.corner) {
      return HeroMainButton(
        icon: downloadIcon,
        label: context.l10n.downloadAllCount(tracks.length),
        onPressed: enabled ? onDownloadAll : null,
      );
    }
    final love = Consumer(
      builder: (context, ref, _) {
        final allLoved = ref.watch(_allLoved(tracks));
        if (place == HeroPlace.row) {
          return HeroRowButton(
            icon: allLoved ? Icons.favorite : Icons.favorite_border,
            selected: allLoved,
            iconColor: allLoved ? Theme.of(context).colorScheme.error : null,
            label: allLoved
                ? context.l10n.trackOptionRemoveFromLoved
                : context.l10n.tooltipLoveAll,
            onPressed: enabled ? onLoveAll : null,
          );
        }
        return HeaderCircleButton(
          icon: allLoved ? Icons.favorite : Icons.favorite_border,
          selected: allLoved,
          tonal: true,
          iconColor: allLoved ? Theme.of(context).colorScheme.error : null,
          tooltip: allLoved
              ? context.l10n.trackOptionRemoveFromLoved
              : context.l10n.tooltipLoveAll,
          onPressed: enabled ? onLoveAll : null,
        );
      },
    );
    if (place == HeroPlace.row) {
      return HeroActionRow(
        children: [
          HeroRowButton(
            icon: addToPlaylistIcon,
            label: context.l10n.tooltipAddToPlaylist,
            onPressed: enabled ? onAddToPlaylist : null,
          ),
          love,
        ],
      );
    }
    final download = HeaderFilledButton(
      icon: mornye ? CupertinoIcons.arrow_down_circle_fill : downloadIcon,
      tonal: tonalDownload,
      label: mornye
          ? context.l10n.dialogDownload
          : context.l10n.downloadAllCount(tracks.length),
      onPressed: enabled ? onDownloadAll : null,
    );
    final addToPlaylist = HeaderCircleButton(
      icon: addToPlaylistIcon,
      tonal: true,
      tooltip: context.l10n.tooltipAddToPlaylist,
      onPressed: enabled ? onAddToPlaylist : null,
    );
    if (isDesktopPlatform) {
      return Row(
        mainAxisSize: MainAxisSize.min,
        spacing: mornye ? 12 : 10,
        // A narrow Material header shortens the download label rather than
        // pushing the last button out.
        children: [
          love,
          mornye ? download : Flexible(child: download),
          addToPlaylist,
        ],
      );
    }
    if (mornye) {
      return Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          love,
          const SizedBox(width: 16),
          Flexible(child: SizedBox(width: 172, child: download)),
          const SizedBox(width: 16),
          addToPlaylist,
        ],
      );
    }
    return ExpressiveButtonGroup(
      flexible: const {1},
      children: [love, download, addToPlaylist],
    );
  }
}
