import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/providers/collection_track_sort_provider.dart';
import 'package:mornye/widgets/album_detail_header.dart';
import 'package:mornye/widgets/desktop/context_menu.dart';
import 'package:mornye/widgets/header_toolbar_actions.dart';

/// Picks how a playlist, Liked Songs or the Wishlist lists its songs, for
/// the header. The choice is kept for the collection named [sortKey].
class CollectionTrackSortButton extends ConsumerWidget {
  const CollectionTrackSortButton({super.key, required this.sortKey});

  final String sortKey;

  @override
  Widget build(BuildContext context, WidgetRef ref) => HeaderCircleButton(
    icon: Icons.sort,
    tooltip: context.l10n.albumSortSongs,
    onPressed: () => showCollectionTrackSortMenu(context, ref, sortKey),
  );
}

/// The Sort row of a phone collection's More menu, which opens the choices
/// out of [button], the More button itself.
ContextMenuAction collectionTrackSortAction(
  BuildContext button,
  WidgetRef ref,
  String sortKey,
) => ContextMenuAction(
  icon: Icons.sort,
  label: button.l10n.albumSortSongs,
  kind: MenuKind.hostedValue,
  value: switch (ref.read(collectionTrackSortsProvider)[sortKey]) {
    null || CollectionTrackSort.custom => button.l10n.albumSortCustom,
    CollectionTrackSort.title => button.l10n.searchSortTitleAZ,
    CollectionTrackSort.artist => button.l10n.searchSortArtistAZ,
    CollectionTrackSort.album => button.l10n.libraryFilterSortAlbumAsc,
    CollectionTrackSort.latest => button.l10n.libraryFilterSortLatest,
    CollectionTrackSort.release => button.l10n.searchSortDateNewest,
  },
  onSelected: () => showCollectionTrackSortMenu(button, ref, sortKey),
);

/// The choices of how the collection named [sortKey] lists its songs, under
/// [button].
Future<void> showCollectionTrackSortMenu(
  BuildContext button,
  WidgetRef ref,
  String sortKey,
) async {
  if (!button.mounted) return;
  final l10n = button.l10n;
  final current =
      ref.read(collectionTrackSortsProvider)[sortKey] ??
      CollectionTrackSort.custom;
  ContextMenuAction action(
    CollectionTrackSort sort,
    IconData icon,
    String label,
  ) => ContextMenuAction(
    icon: icon,
    label: label,
    checked: current == sort,
    onSelected: () =>
        ref.read(collectionTrackSortsProvider.notifier).setSort(sortKey, sort),
  );
  await showHeaderMenu(
    button,
    choiceTitle: l10n.albumSortSongs,
    groups: [
      [
        action(
          CollectionTrackSort.custom,
          Icons.swap_vert,
          l10n.albumSortCustom,
        ),
      ],
      [
        action(
          CollectionTrackSort.title,
          Icons.sort_by_alpha,
          l10n.searchSortTitleAZ,
        ),
        action(
          CollectionTrackSort.artist,
          Icons.person_outline,
          l10n.searchSortArtistAZ,
        ),
        action(
          CollectionTrackSort.album,
          Icons.album_outlined,
          l10n.libraryFilterSortAlbumAsc,
        ),
        action(
          CollectionTrackSort.latest,
          Icons.schedule,
          l10n.libraryFilterSortLatest,
        ),
        action(
          CollectionTrackSort.release,
          Icons.event_outlined,
          l10n.searchSortDateNewest,
        ),
      ],
    ],
  );
}
