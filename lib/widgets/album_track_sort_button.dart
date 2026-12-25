import 'package:cupertino_ui/cupertino_ui.dart' show CupertinoIcons;
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/providers/album_track_sort_provider.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/widgets/album_detail_header.dart';
import 'package:mornye/widgets/app_bottom_sheet.dart';
import 'package:mornye/widgets/app_icon.dart';
import 'package:mornye/widgets/desktop/context_menu.dart';
import 'package:mornye/widgets/desktop/desktop_sheet_controls.dart';
import 'package:mornye/widgets/header_toolbar_actions.dart';
import 'package:mornye/widgets/reorder_lift.dart';
import 'package:mornye/widgets/scaled_drag_proxy.dart';
import 'package:mornye/widgets/settings_group.dart';

/// Picks how a Library album orders its songs, for the header. [songs] are
/// the album's titles as the page shows them. Only Custom Order reads them.
class AlbumTrackSortButton extends ConsumerWidget {
  const AlbumTrackSortButton({
    super.key,
    required this.albumKey,
    required this.songs,
  });

  final AlbumTrackSortKey albumKey;
  final Iterable<String> songs;

  @override
  Widget build(BuildContext context, WidgetRef ref) => HeaderCircleButton(
    icon: Icons.sort,
    tooltip: context.l10n.albumSortSongs,
    onPressed: () =>
        showAlbumTrackSortMenu(context, ref, albumKey: albumKey, songs: songs),
  );
}

/// The Sort row of a phone album's More menu, which opens the choices out
/// of [button], the More button itself.
ContextMenuAction albumTrackSortAction(
  BuildContext button,
  WidgetRef ref, {
  required AlbumTrackSortKey albumKey,
  required Iterable<String> songs,
}) => ContextMenuAction(
  icon: Icons.sort,
  label: button.l10n.albumSortSongs,
  kind: MenuKind.hostedValue,
  value: switch (albumTrackChoiceIn(
    ref.read(albumTrackChoicesProvider),
    albumKey,
  ).sort) {
    AlbumTrackSort.album => button.l10n.albumSortAlbumOrder,
    AlbumTrackSort.mostPlayed => button.l10n.albumSortMostPlayed,
    AlbumTrackSort.custom => button.l10n.albumSortCustom,
  },
  onSelected: () =>
      showAlbumTrackSortMenu(button, ref, albumKey: albumKey, songs: songs),
);

/// The choices of how a Library album orders its songs, under [button].
Future<void> showAlbumTrackSortMenu(
  BuildContext button,
  WidgetRef ref, {
  required AlbumTrackSortKey albumKey,
  required Iterable<String> songs,
}) async {
  if (!button.mounted) return;
  final l10n = button.l10n;
  final choices = ref.read(albumTrackChoicesProvider.notifier);
  final sort = albumTrackChoiceIn(
    ref.read(albumTrackChoicesProvider),
    albumKey,
  ).sort;
  void pick(AlbumTrackSort next) => choices.setSort(albumKey, next);
  await showHeaderMenu(
    button,
    choiceTitle: l10n.albumSortSongs,
    groups: [
      [
        ContextMenuAction(
          icon: Icons.format_list_numbered,
          label: l10n.albumSortAlbumOrder,
          checked: sort == AlbumTrackSort.album,
          onSelected: () => pick(AlbumTrackSort.album),
        ),
        ContextMenuAction(
          icon: Icons.trending_up,
          label: l10n.albumSortMostPlayed,
          checked: sort == AlbumTrackSort.mostPlayed,
          onSelected: () => pick(AlbumTrackSort.mostPlayed),
        ),
        ContextMenuAction(
          icon: Icons.swap_vert,
          label: l10n.albumSortCustom,
          checked: sort == AlbumTrackSort.custom,
          onSelected: () {
            if (!button.mounted) return;
            showAppScrollableBottomSheet<void>(
              context: Navigator.of(button, rootNavigator: true).context,
              title: l10n.albumSortCustom,
              builder: (sheetContext, controller) => _CustomOrderList(
                albumKey: albumKey,
                songs: songs,
                controller: controller,
              ),
            );
          },
        ),
      ],
    ],
  );
}

/// The album's songs with drag handles. Every drop applies at once, so the
/// sheet has nothing to save.
class _CustomOrderList extends ConsumerStatefulWidget {
  const _CustomOrderList({
    required this.albumKey,
    required this.songs,
    required this.controller,
  });

  final AlbumTrackSortKey albumKey;
  final Iterable<String> songs;
  final ScrollController controller;

  @override
  ConsumerState<_CustomOrderList> createState() => _CustomOrderListState();
}

class _CustomOrderListState extends ConsumerState<_CustomOrderList> {
  // Numbered, since an album can repeat a title.
  late final _songs = widget.songs.indexed.toList();

  void _apply() => ref.read(albumTrackChoicesProvider.notifier).setCustom(
    widget.albumKey,
    [for (final (_, song) in _songs) song],
  );

  void _move(int from, int to) {
    setState(() {
      _songs.insert(to, _songs.removeAt(from));
    });
    _apply();
  }

  @override
  void initState() {
    super.initState();
    // Opening the sheet selects the order it shows.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _apply();
    });
  }

  @override
  Widget build(BuildContext context) => ReorderableListView.builder(
    scrollController: widget.controller,
    buildDefaultDragHandles: false,
    padding: const EdgeInsets.only(bottom: 16),
    itemCount: _songs.length,
    onReorderItem: _move,
    onReorderStart: reorderPickUpTick(context),
    // The list's own lift, inside the proxy that follows a scaled page.
    proxyDecorator: (child, index, animation) => ScaledDragProxy(
      animation: animation,
      child: materialRefreshedLayout(context)
          ? ReorderLift(animation: animation, child: child)
          : AnimatedBuilder(
              animation: animation,
              child: child,
              builder: (context, child) => Material(
                elevation: 6 * Curves.easeInOut.transform(animation.value),
                child: child,
              ),
            ),
    ),
    itemBuilder: (context, index) => context.isMornye && isDesktopPlatform
        ? _desktopRow(context, index)
        : ConnectedGroupRow(
            key: ValueKey('album-order-${_songs[index].$1}'),
            index: index,
            count: _songs.length,
            child: ListTile(
              title: Text(
                _songs[index].$2,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              trailing: ReorderableDragStartListener(
                index: index,
                child: const SizedBox.square(
                  dimension: 44,
                  child: AppIcon(Icons.drag_handle),
                ),
              ),
            ),
          ),
  );

  /// A computer's panel row: 30 pt, ruled, a gray grip at the end.
  Widget _desktopRow(BuildContext context, int index) => Padding(
    key: ValueKey('album-order-${_songs[index].$1}'),
    padding: const EdgeInsets.symmetric(horizontal: 24),
    child: DesktopSheetChoiceRow.action(
      label: _songs[index].$2,
      onTap: null,
      rule: index < _songs.length - 1,
      trailing: ReorderableDragStartListener(
        index: index,
        child: MouseRegion(
          cursor: SystemMouseCursors.grab,
          child: SizedBox(
            width: 22,
            height: DesktopSheetChoiceRow.height,
            child: Icon(
              CupertinoIcons.line_horizontal_3,
              size: 15,
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
        ),
      ),
    ),
  );
}
