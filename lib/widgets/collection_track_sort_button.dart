import 'package:flutter/foundation.dart' show listEquals;
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/providers/collection_track_sort_provider.dart';
import 'package:mornye/theme/app_tokens.dart';
import 'package:mornye/widgets/album_detail_header.dart';
import 'package:mornye/widgets/app_alert_dialog.dart';
import 'package:mornye/widgets/app_bottom_sheet.dart';
import 'package:mornye/widgets/app_icon.dart';
import 'package:mornye/widgets/desktop/context_menu.dart';

/// Opens the sort sheet of a playlist, Liked Songs or the Wishlist from the
/// header. The picks are kept for the collection named [sortKey].
class CollectionTrackSortButton extends StatelessWidget {
  const CollectionTrackSortButton({super.key, required this.sortKey});

  final String sortKey;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return HeaderCircleButton(
      icon: Icons.sort,
      tooltip: l10n.albumSortSongs,
      onPressed: () => showCollectionTrackSortSheet(context, sortKey),
    );
  }
}

/// The Sort row of a phone collection's More menu, which opens the sort sheet
/// over the page from [button], the More button itself. The sheet reads its
/// own state, so [ref] is not needed.
ContextMenuAction collectionTrackSortAction(
  BuildContext button,
  WidgetRef ref,
  String sortKey,
) => ContextMenuAction(
  icon: Icons.sort,
  label: button.l10n.albumSortSongs,
  onSelected: () => showCollectionTrackSortSheet(button, sortKey),
);

/// Opens the sort sheet of the collection named [sortKey] over the page of
/// [context].
Future<void> showCollectionTrackSortSheet(
  BuildContext context,
  String sortKey,
) async {
  if (!context.mounted) return;
  final l10n = context.l10n;
  await showAppBottomSheet<void>(
    context: context,
    useRootNavigator: true,
    title: l10n.albumSortSongs,
    subtitle: l10n.collectionSortHint,
    maxHeightFactor: 0.85,
    builder: (_) => CollectionTrackSortSheet(sortKey: sortKey),
  );
}

/// Lists every way to sort a collection. A tap picks a sort after the ones
/// already picked and numbers it, a second tap takes it back, and Custom Order
/// clears the picks. Nothing changes until Save.
class CollectionTrackSortSheet extends ConsumerStatefulWidget {
  const CollectionTrackSortSheet({super.key, required this.sortKey});

  final String sortKey;

  @override
  ConsumerState<CollectionTrackSortSheet> createState() =>
      _CollectionTrackSortSheetState();
}

class _CollectionTrackSortSheetState
    extends ConsumerState<CollectionTrackSortSheet> {
  late List<CollectionTrackSort> _saved;
  late List<CollectionTrackSort> _picked;

  @override
  void initState() {
    super.initState();
    _saved = collectionTrackSortsIn(
      ref.read(collectionTrackSortsProvider),
      widget.sortKey,
    );
    _picked = [..._saved];
  }

  void _toggle(CollectionTrackSort sort) => setState(() {
    _picked = _picked.contains(sort)
        ? [
            for (final picked in _picked)
              if (picked != sort) picked,
          ]
        : [..._picked, sort];
  });

  void _save() {
    ref
        .read(collectionTrackSortsProvider.notifier)
        .setSorts(widget.sortKey, _picked);
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final tokens = context.tokens;
    final labels = <CollectionTrackSort, (IconData, String)>{
      CollectionTrackSort.title: (Icons.sort_by_alpha, l10n.searchSortTitleAZ),
      CollectionTrackSort.artist: (
        Icons.person_outline,
        l10n.searchSortArtistAZ,
      ),
      CollectionTrackSort.album: (
        Icons.album_outlined,
        l10n.libraryFilterSortAlbumAsc,
      ),
      CollectionTrackSort.trackNumber: (
        Icons.format_list_numbered,
        l10n.collectionSortTrackNumber,
      ),
      CollectionTrackSort.latest: (
        Icons.schedule,
        l10n.libraryFilterSortLatest,
      ),
      CollectionTrackSort.release: (
        Icons.event_outlined,
        l10n.searchSortDateNewest,
      ),
    };
    return SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          AppSheetOptions(
            children: [
              AppSheetOption.choice(
                leading: const AppIcon(Icons.swap_vert),
                title: Text(l10n.albumSortCustom),
                selected: _picked.isEmpty,
                onTap: () => setState(() => _picked = <CollectionTrackSort>[]),
              ),
            ],
          ),
          SizedBox(height: tokens.gapMd),
          AppSheetOptions(
            children: [
              for (final sort in collectionCombinableSorts)
                AppSheetOption(
                  leading: AppIcon(labels[sort]!.$1),
                  title: Semantics(
                    selected: _picked.contains(sort),
                    child: Text(labels[sort]!.$2),
                  ),
                  trailing: _picked.contains(sort)
                      ? _PickNumber(_picked.indexOf(sort) + 1)
                      : null,
                  onTap: () => _toggle(sort),
                ),
            ],
          ),
          Padding(
            padding: EdgeInsets.fromLTRB(
              tokens.gapXl,
              tokens.gapLg,
              tokens.gapXl,
              tokens.gapLg,
            ),
            child: AppDialogAction(
              filled: true,
              onPressed: listEquals(_picked, _saved) ? null : _save,
              child: Text(l10n.dialogSave),
            ),
          ),
        ],
      ),
    );
  }
}

/// The place of a sort among the picks, counted from 1.
class _PickNumber extends StatelessWidget {
  const _PickNumber(this.number);

  final int number;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Container(
      constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
      padding: const EdgeInsets.symmetric(horizontal: 6),
      decoration: ShapeDecoration(
        color: scheme.primary,
        shape: const StadiumBorder(),
      ),
      child: Center(
        widthFactor: 1,
        heightFactor: 1,
        child: Text(
          '$number',
          style: theme.textTheme.labelLarge?.copyWith(
            color: scheme.onPrimary,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
    );
  }
}
