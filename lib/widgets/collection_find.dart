import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/models/track.dart';
import 'package:mornye/services/library_search.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/theme/status_icons.dart';
import 'package:mornye/utils/adaptive_layout.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/widgets/album_detail_header.dart';
import 'package:mornye/widgets/app_icon_button.dart';
import 'package:mornye/widgets/app_search_field.dart';
import 'package:mornye/widgets/bar_back_button.dart';
import 'package:mornye/widgets/desktop/context_menu.dart';
import 'package:mornye/widgets/desktop/desktop_top_row.dart'
    show DesktopWindowButtonRoom;
import 'package:mornye/widgets/mornye_bar_anchor.dart';
import 'package:mornye/widgets/settings_group.dart'
    show materialRefreshedLayout;
import 'package:mornye/widgets/top_bar_frost.dart';

/// Find in an opened playlist or folder: the words typed and, on a phone,
/// whether its bar stands in for the page's header. The page that owns it
/// rebuilds when it notifies.
class CollectionFind extends ChangeNotifier {
  CollectionFind() {
    controller.addListener(_typed);
  }

  final controller = TextEditingController();
  final focusNode = FocusNode(debugLabel: 'collection-find');

  bool _open = false;
  LibrarySearchQuery _query = LibrarySearchQuery('');

  /// Whether a phone shows the Find bar in place of the page's header.
  bool get isOpen => _open;

  /// The words typed; every one must occur in a row for it to show.
  LibrarySearchQuery get query => _query;

  /// Whether the typed words narrow the list.
  bool get filtering => _query.terms.isNotEmpty;

  /// Whether Find is in use, so manual reorder waits until it ends.
  bool get active => _open || filtering;

  /// Shows a phone's Find bar; its field takes the focus as it appears.
  void open() {
    if (_open) return;
    _open = true;
    notifyListeners();
  }

  /// Ends Find: the field empties and a phone's bar gives the header back.
  void close() {
    final wasOpen = _open;
    _open = false;
    focusNode.unfocus();
    controller.clear();
    if (wasOpen) notifyListeners();
  }

  /// Escape in the field empties it, or once empty lets go of it.
  void escape() {
    if (controller.text.isNotEmpty) {
      controller.clear();
    } else {
      focusNode.unfocus();
    }
  }

  void _typed() {
    final next = LibrarySearchQuery(controller.text);
    if (listEquals(next.terms, _query.terms)) return;
    _query = next;
    notifyListeners();
  }

  @override
  void dispose() {
    controller.dispose();
    focusNode.dispose();
    super.dispose();
  }
}

/// What Find reads of a song: its title, artists and album, one per line so
/// a word cannot run across two of them.
String collectionFindSongText(String title, String artists, String album) =>
    '$title\n$artists\n$album';

/// Matches the items of one list against Find's words. Each item's text is
/// lowered once per list, so a keystroke only compares.
class CollectionFindMatcher<T> {
  CollectionFindMatcher(this.text);

  /// What Find reads of an item.
  final String Function(T item) text;

  List<T>? _items;
  List<String> _texts = const [];
  List<String>? _terms;
  List<int>? _rows;

  /// Where the items of [items] that match [query] stand in it, in order,
  /// or null when [query] has no words and every item shows. The answer
  /// stays the same list while [items] and the words do.
  List<int>? rows(List<T> items, LibrarySearchQuery query) {
    final terms = query.terms;
    if (!identical(items, _items)) {
      _items = items;
      _texts = const [];
      _rows = null;
    }
    if (terms.isEmpty) return null;
    if (_texts.isEmpty && items.isNotEmpty) {
      _texts = [for (final item in items) text(item).toLowerCase()];
    }
    if (_rows == null || !listEquals(terms, _terms)) {
      _terms = terms;
      _rows = List.unmodifiable([
        for (var i = 0; i < _texts.length; i++)
          if (terms.every(_texts[i].contains)) i,
      ]);
    }
    return _rows!;
  }
}

/// The entries of [items] at [rows], or [items] itself when [rows] is null.
List<E> collectionFindShown<E>(List<E> items, List<int>? rows) =>
    rows == null ? items : [for (final row in rows) items[row]];

/// A playlist keeps its full order for playback. Only the matching IDs
/// and, on desktop, the table's tracks change as the user types.
class CollectionTrackFind extends CollectionFind {
  final _matcher = CollectionFindMatcher<Track>(
    (track) =>
        collectionFindSongText(track.name, track.artistName, track.albumName),
  );
  List<Track> _all = const [];
  List<int>? rows;
  List<String> ids = const [];
  Set<String>? _keys;
  List<Track>? _matches;
  bool? _quality;

  Set<String> get keys => _keys ??= Set.unmodifiable(ids);
  List<Track> get tracks => _matches ??= collectionFindShown(_all, rows);
  bool? get showQuality => rows == null
      ? null
      : _quality ??= _all.any(
          (track) => track.audioQuality?.isNotEmpty ?? false,
        );

  /// The page replaces the tracks and their IDs together.
  bool update(
    List<Track> tracks,
    List<String> allIds, {
    required bool enabled,
  }) {
    final next = enabled ? _matcher.rows(tracks, query) : null;
    if (identical(_all, tracks) && identical(rows, next)) return false;
    if (!identical(_all, tracks)) _quality = null;
    _all = tracks;
    rows = next;
    ids = collectionFindShown(allIds, rows);
    _keys = null;
    _matches = null;
    return true;
  }
}

/// The More row of a phone collection page that opens Find.
ContextMenuAction collectionFindAction(
  BuildContext context,
  VoidCallback onOpen,
) => ContextMenuAction(
  icon: Icons.search,
  label: context.l10n.collectionFindInList,
  onSelected: onOpen,
);

/// A phone's Find bar, pinned where the page's header was: a button that
/// ends Find and the field, which takes the focus as it appears.
class CollectionFindBar extends StatelessWidget {
  const CollectionFindBar({
    super.key,
    required this.find,
    required this.title,
    required this.onClose,
  });

  final CollectionFind find;

  /// The page's title, which the field's placeholder names.
  final String title;
  final VoidCallback onClose;

  /// The Material field is a 56 dp search bar, with 4 dp above and below.
  static const double _materialHeight = 64;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final mornye = context.isMornye;
    final refreshed = materialRefreshedLayout(context);
    final frosted = pagesPassUnderBars;
    final edge = detailHeaderEdgeInset(context);
    final labels = MaterialLocalizations.of(context);
    // Material's field clears with a cross of its own, so the bar goes back.
    final close = HeaderCircleButton(
      icon: mornye ? Icons.close : Icons.arrow_back,
      tooltip: mornye ? labels.closeButtonTooltip : labels.backButtonTooltip,
      onPressed: onClose,
    );
    return SliverAppBar(
      key: const ValueKey('collection-find-bar'),
      pinned: true,
      automaticallyImplyLeading: false,
      toolbarHeight: mornye ? kToolbarHeight : _materialHeight,
      // The page passes under the bar, which frosts it.
      backgroundColor: frosted ? Colors.transparent : scheme.surface,
      surfaceTintColor: Colors.transparent,
      scrolledUnderElevation: 0,
      systemOverlayStyle: frosted && mornye
          ? statusIconsOver(scheme.surface)
          : null,
      flexibleSpace: frosted ? const TopBarFrost() : null,
      leadingWidth: kToolbarHeight + edge,
      leading: Padding(
        padding: EdgeInsetsDirectional.only(start: edge),
        child: Center(
          child: MornyeBarAnchor(
            // The close button takes the bar's circle, as Back does.
            child: refreshed
                ? AppIconButtonTone(
                    style: barControlStyle(scheme),
                    child: close,
                  )
                : close,
          ),
        ),
      ),
      titleSpacing: 0,
      title: Padding(
        padding: EdgeInsetsDirectional.only(end: edge + 8),
        child: AppSearchField(
          key: const ValueKey('collection-find-field'),
          controller: find.controller,
          focusNode: find.focusNode,
          autofocus: true,
          besideToolbar: true,
          samplesBackdrop: false,
          hintText: context.l10n.libraryFindIn(title),
          clearTooltip: context.l10n.dialogClear,
          onClear: find.focusNode.requestFocus,
        ),
      ),
    );
  }
}

/// A computer's Find: a short field in the page's toolbar, which never
/// takes the focus by itself. Escape empties it.
class CollectionFindField extends StatelessWidget {
  const CollectionFindField({
    super.key,
    required this.find,
    required this.title,
  });

  static const double width = 220;

  final CollectionFind find;

  /// The page's title, which the placeholder names.
  final String title;

  @override
  Widget build(BuildContext context) => CallbackShortcuts(
    bindings: {const SingleActivator(LogicalKeyboardKey.escape): find.escape},
    // Among a toolbar's buttons, its clear button keeps the field's look.
    child: IconButtonTheme(
      data: Theme.of(context).iconButtonTheme,
      child: SizedBox(
        width: DesktopWindowButtonRoom.searchWidth(context, width: width),
        child: AppSearchField(
          key: const ValueKey('collection-find-field'),
          controller: find.controller,
          focusNode: find.focusNode,
          compact: true,
          samplesBackdrop: false,
          hintText: context.l10n.libraryFindIn(title),
          clearTooltip: context.l10n.dialogClear,
          onClear: () {},
        ),
      ),
    ),
  );
}

/// The quiet line a list shows in place of its rows when nothing matches.
class CollectionFindNoMatch extends StatelessWidget {
  const CollectionFindNoMatch({super.key});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final style = context.isMornye && isDesktopPlatform
        ? theme.textTheme.bodyMedium?.copyWith(fontSize: 13, height: 18 / 13)
        : isDesktopPlatform
        ? theme.textTheme.bodyMedium
        : theme.textTheme.bodyLarge;
    return SliverToBoxAdapter(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 32, vertical: 40),
        child: Semantics(
          liveRegion: true,
          child: Text(
            context.l10n.libraryBrowseNoMatches,
            textAlign: TextAlign.center,
            style: style?.copyWith(color: theme.colorScheme.onSurfaceVariant),
          ),
        ),
      ),
    );
  }
}
