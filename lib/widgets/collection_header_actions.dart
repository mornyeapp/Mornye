import 'package:cupertino_ui/cupertino_ui.dart' show CupertinoIcons;
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/models/track.dart';
import 'package:mornye/providers/library_collections_provider.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/widgets/album_detail_header.dart';
import 'package:mornye/widgets/expressive_button_group.dart';
import 'package:mornye/widgets/link/link_download_to_host.dart';

/// Love all, download all and add to playlist buttons of a track collection
/// header, laid out for desktop, Mornye or Material. All three are disabled
/// while [tracks] is empty.
///
/// While a paired host runs downloads (Mornye Link), a long press or a
/// secondary click on Download asks where the tracks go: this device, which
/// is what a plain press does, or that host.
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
    this.downloadService,
    this.playlistName,
  });

  final List<Track> tracks;
  final VoidCallback onLoveAll;

  /// The Material download glyph; Mornye uses its filled arrow.
  final IconData downloadIcon;
  final VoidCallback onDownloadAll;
  final bool tonalDownload;
  final IconData addToPlaylistIcon;
  final VoidCallback onAddToPlaylist;

  /// The service and playlist name the host downloads [tracks] with.
  final String? downloadService;
  final String? playlistName;

  @override
  Widget build(BuildContext context) {
    final enabled = tracks.isNotEmpty;
    final mornye = context.isMornye;
    final love = Consumer(
      builder: (context, ref, _) {
        ref.watch(libraryCollectionsProvider.select((state) => state.loved));
        final collectionsState = ref.read(libraryCollectionsProvider);
        final allLoved =
            enabled && tracks.every((t) => collectionsState.isLoved(t));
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
    final downloadButton = HeaderFilledButton(
      icon: mornye ? CupertinoIcons.arrow_down_circle_fill : downloadIcon,
      tonal: tonalDownload,
      label: mornye
          ? context.l10n.dialogDownload
          : context.l10n.downloadAllCount(tracks.length),
      onPressed: enabled ? onDownloadAll : null,
    );
    final download = Consumer(
      builder: (context, ref, _) {
        final host = watchLinkDownloadHost(ref);
        if (host == null || !enabled) return downloadButton;
        void choose() => showLinkDownloadDestinationSheet(
          context,
          host: host,
          onThisDevice: onDownloadAll,
          onHost: () => linkDownloadTracksToHost(
            context,
            ref,
            tracks,
            service: downloadService,
            playlistName: playlistName,
          ),
        );
        return GestureDetector(
          key: const ValueKey('collection-download-all'),
          onLongPress: choose,
          onSecondaryTap: choose,
          child: downloadButton,
        );
      },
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
