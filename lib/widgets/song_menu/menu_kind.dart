import 'package:mornye/widgets/desktop/context_menu.dart'
    show ContextMenuAction;

/// Where an action stands on a song menu.
enum MenuSpot {
  /// A labelled button under the header, while there is room for it.
  button,

  /// Half a line wide, with a value or a name.
  tile,

  /// A line of the list.
  row,

  /// Pages of the sheet, each opened by one row of the list.
  tools,
  send,
  copy,
}

/// What a menu row does. A song menu reads its place from it; the other
/// menus ignore it, and a row without one keeps its place in the list.
///
/// The buttons are in the order they get room; the rest take the order of
/// the menu.
enum MenuKind {
  /// The button on the cover, where the sheet shows one.
  play(MenuSpot.row),

  download(MenuSpot.button, strong: true),
  downloadNext(MenuSpot.button, strong: true),
  playNext(MenuSpot.button, queues: true),
  addToQueue(MenuSpot.button, queues: true),
  shuffle(MenuSpot.button),
  love(MenuSpot.button),
  addToPlaylist(MenuSpot.button, hosted: true),
  wishlist(MenuSpot.button),
  keep(MenuSpot.button),
  rename(MenuSpot.button),
  reorder(MenuSpot.button),
  previousQueue(MenuSpot.button),
  moveUp(MenuSpot.button),
  moveDown(MenuSpot.button),
  bookmark(MenuSpot.button),
  markPlayed(MenuSpot.button),
  openShow(MenuSpot.button),
  chapters(MenuSpot.button),
  shareLyrics(MenuSpot.button),
  website(MenuSpot.button),
  downloadEpisode(MenuSpot.button),
  share(MenuSpot.button),

  album(MenuSpot.tile),
  artist(MenuSpot.tile),
  value(MenuSpot.tile),
  hostedValue(MenuSpot.tile, hosted: true),
  roomyValue(MenuSpot.tile, hosted: true, roomy: true),

  convert(MenuSpot.tools, hosted: true, tiled: true),
  editDetails(MenuSpot.tools, hosted: true, tiled: true, roomy: true),
  findDetails(MenuSpot.tools, hosted: true, tiled: true, roomy: true),
  findLyrics(MenuSpot.tools, hosted: true, tiled: true, roomy: true),
  saveCover(MenuSpot.tools, tiled: true),
  saveLyrics(MenuSpot.tools, tiled: true),
  tool(MenuSpot.tools),
  hostedTool(MenuSpot.tools, hosted: true),
  roomyTool(MenuSpot.tools, hosted: true, roomy: true),

  send(MenuSpot.send),
  copy(MenuSpot.copy),

  /// A row that asks its question or its choice in the sheet itself.
  asks(MenuSpot.row, hosted: true);

  const MenuKind(
    this.spot, {
    this.strong = false,
    this.queues = false,
    this.hosted = false,
    this.roomy = false,
    this.tiled = false,
  });

  final MenuSpot spot;

  /// The one filled button of a menu, in the colours of the cover.
  final bool strong;

  /// Puts songs in the queue, so the cover goes to the mini player.
  final bool queues;

  /// Opens a sheet or asks a question, which slides in as a page of the
  /// menu's own sheet.
  final bool hosted;

  /// Its pages need more room than the panel beside a computer's menu, so
  /// there they open in one dialog of their own.
  final bool roomy;

  /// A tile on its page, and on the menu itself where there is no page.
  final bool tiled;
}

extension HostedMenuAction on ContextMenuAction {
  /// Whether the menu shows its pages: those of every hosted action, but for
  /// the ones too [MenuKind.roomy] for the [panel] of a computer's menu.
  bool hostedIn({required bool panel}) =>
      (hosted ?? kind?.hosted ?? false) && !(panel && (kind?.roomy ?? false));

  /// Whether it is drawn and placed just as [other] is. What it runs may
  /// differ.
  bool looksLike(ContextMenuAction other) =>
      icon == other.icon &&
      label == other.label &&
      kind == other.kind &&
      hosted == other.hosted &&
      short == other.short &&
      value == other.value &&
      art == other.art &&
      progress == other.progress &&
      switched == other.switched &&
      stays == other.stays &&
      destructive == other.destructive &&
      checked == other.checked &&
      (onSelected == null) == (other.onSelected == null);
}

/// One line of the list: an action, or the page that holds several.
sealed class MenuLine {
  const MenuLine();
}

class MenuActionLine extends MenuLine {
  const MenuActionLine(this.action);

  final ContextMenuAction action;
}

class MenuPageLine extends MenuLine {
  const MenuPageLine(this.page);

  final MenuSpot page;
}

/// The actions of a menu in their places on a song menu. Every action is
/// in exactly one of them.
class MenuLayout {
  const MenuLayout({
    this.play,
    this.strong,
    this.buttons = const [],
    this.tiles = const [],
    this.lines = const [],
    this.pages = const {},
  });

  final ContextMenuAction? play;
  final ContextMenuAction? strong;
  final List<ContextMenuAction> buttons;
  final List<ContextMenuAction> tiles;
  final List<List<MenuLine>> lines;
  final Map<MenuSpot, List<ContextMenuAction>> pages;

  /// The most labelled buttons side by side, the strong one included.
  static const maxButtons = 4;

  /// Beside a strong button these come before the queue.
  static const _besideStrong = [
    MenuKind.love,
    MenuKind.addToPlaylist,
    MenuKind.wishlist,
    MenuKind.share,
  ];

  /// Places [groups]. [flat] keeps the tools on the menu itself, for a menu
  /// that has little else, such as that of several songs. With [pictured]
  /// the menu shows a cover, which takes Play.
  factory MenuLayout.of(
    List<List<ContextMenuAction>> groups, {
    bool flat = false,
    bool pictured = false,
  }) {
    final play = !pictured
        ? null
        : groups
              .expand((group) => group)
              .where((action) => action.kind == MenuKind.play)
              .firstOrNull;
    final all = [
      for (final group in groups)
        for (final action in group)
          if (!identical(action, play)) action,
    ];
    MenuSpot? spotOf(ContextMenuAction action) =>
        action.destructive ? null : action.kind?.spot;

    // Buttons, in their order, as many as fit.
    final wanted = [
      for (final action in all)
        if (spotOf(action) == MenuSpot.button) action,
    ];
    final strong = wanted.where((action) => action.kind!.strong).firstOrNull;
    int rank(ContextMenuAction action) {
      final beside = strong == null ? -1 : _besideStrong.indexOf(action.kind!);
      return beside < 0 ? action.kind!.index + _besideStrong.length : beside;
    }

    final ranked = [
      for (final action in wanted)
        if (!identical(action, strong)) action,
    ]..sort((a, b) => rank(a).compareTo(rank(b)));
    final room = maxButtons - (strong == null ? 0 : 1);
    // One button alone would be a wide bar: it stays a row.
    final buttons = strong == null && ranked.length < 2
        ? const <ContextMenuAction>[]
        : ranked.take(room).toList();

    final pages = <MenuSpot, List<ContextMenuAction>>{};
    if (!flat) {
      for (final page in const [MenuSpot.tools, MenuSpot.send, MenuSpot.copy]) {
        final members = [
          for (final action in all)
            if (spotOf(action) == page ||
                // Share without a button goes with the other ways to send.
                page == MenuSpot.send &&
                    action.kind == MenuKind.share &&
                    !buttons.contains(action))
              action,
        ];
        // A page for one action would only be a detour.
        if (members.length > 1) pages[page] = members;
      }
    }
    final paged = {
      for (final page in pages.entries)
        for (final action in page.value) action: page.key,
    };

    var tiles = [
      for (final action in all)
        if (!paged.containsKey(action) &&
            (spotOf(action) == MenuSpot.tile ||
                flat && !action.destructive && (action.kind?.tiled ?? false)))
          action,
    ];
    if (tiles.length < 2) tiles = const [];

    final placed = {?play, ?strong, ...buttons, ...tiles};
    final lines = <List<MenuLine>>[];
    final opened = <MenuSpot>{};
    final removals = <MenuLine>[];
    for (final group in groups) {
      final here = <MenuLine>[];
      for (final action in group) {
        if (placed.contains(action)) continue;
        if (action.destructive) {
          removals.add(MenuActionLine(action));
          continue;
        }
        final page = paged[action];
        if (page == null) {
          here.add(MenuActionLine(action));
        } else if (opened.add(page)) {
          here.add(MenuPageLine(page));
        }
      }
      if (here.isNotEmpty) lines.add(here);
    }
    return MenuLayout(
      play: play,
      strong: strong,
      buttons: buttons,
      tiles: tiles,
      lines: [
        ...placed.isEmpty && pages.isEmpty ? lines : _joined(lines),
        if (removals.isNotEmpty) removals,
      ],
      pages: pages,
    );
  }

  /// With buttons and tiles taken out, what is left of the groups is mostly
  /// single lines; those share one group, so the sheet does not fall apart.
  static List<List<MenuLine>> _joined(List<List<MenuLine>> lines) {
    if (lines.every((group) => group.length > 1)) return lines;
    final joined = <List<MenuLine>>[];
    for (final group in lines) {
      final last = joined.lastOrNull;
      if (last != null && (group.length == 1 || last.length == 1)) {
        last.addAll(group);
      } else {
        joined.add([...group]);
      }
    }
    return joined;
  }
}
