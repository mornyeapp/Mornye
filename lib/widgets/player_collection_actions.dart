import 'package:audio_service/audio_service.dart' show MediaItem;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/providers/library_collections_provider.dart';
import 'package:mornye/providers/music_player_provider.dart';
import 'package:mornye/widgets/app_snack_bar.dart';
import 'package:mornye/widgets/playlist_picker_sheet.dart';

/// A menu built once at the pointer takes a snapshot of the current star.
bool readPlayerItemLoved(WidgetRef ref, MediaItem item) {
  final track = ref.read(playerCollectionTrackProvider(item)).value;
  return track != null && ref.read(libraryCollectionsProvider).isLoved(track);
}

/// Buttons and live menus follow changes to this song's star.
bool watchPlayerItemLoved(WidgetRef ref, MediaItem item) {
  final track = ref.watch(playerCollectionTrackProvider(item)).value;
  return ref.watch(
    libraryCollectionsProvider.select(
      (state) => track != null && state.isLoved(track),
    ),
  );
}

/// Builds with whether the playing [item] is loved. While the next song is
/// looked up it keeps the last answer, so a star between two loved songs
/// does not go out and come back.
class PlayerItemLoved extends ConsumerStatefulWidget {
  const PlayerItemLoved({super.key, required this.item, required this.builder});

  final MediaItem item;
  final Widget Function(BuildContext context, bool loved) builder;

  @override
  ConsumerState<PlayerItemLoved> createState() => _PlayerItemLovedState();
}

class _PlayerItemLovedState extends ConsumerState<PlayerItemLoved> {
  bool _loved = false;

  @override
  Widget build(BuildContext context) {
    final loved = watchPlayerItemLoved(ref, widget.item);
    final looking = ref.watch(
      playerCollectionTrackProvider(
        widget.item,
      ).select((track) => track.isLoading && !track.hasValue),
    );
    if (!looking) _loved = loved;
    return widget.builder(context, _loved);
  }
}

Future<void> togglePlayerItemLoved(
  BuildContext context,
  WidgetRef ref,
  MediaItem item,
) => _updatePlayerCollection(context, ref, item, favorite: true);

Future<void> addPlayerItemToPlaylist(
  BuildContext context,
  WidgetRef ref,
  MediaItem item,
) => _updatePlayerCollection(context, ref, item, favorite: false);

/// Resolve the selected queue entry to the Library's own record. A failed
/// lookup is retried when the listener chooses an action again.
Future<void> _updatePlayerCollection(
  BuildContext context,
  WidgetRef ref,
  MediaItem item, {
  required bool favorite,
}) async {
  try {
    final provider = playerCollectionTrackProvider(item);
    if (ref.read(provider).hasError) ref.invalidate(provider);
    final track = await ref.read(provider.future);
    if (!context.mounted) return;
    if (favorite) {
      await ref.read(libraryCollectionsProvider.notifier).toggleLoved(track);
    } else {
      await showAddTrackToPlaylistSheet(context, ref, track);
    }
  } catch (error) {
    if (!context.mounted) return;
    showAppSnackBar(
      context,
      content: Text(context.l10n.snackbarError(context.friendlyError(error))),
    );
  }
}
