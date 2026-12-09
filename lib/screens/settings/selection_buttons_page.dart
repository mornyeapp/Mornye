import 'dart:math' as math;

import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/providers/music_player_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/theme/app_motion.dart';
import 'package:mornye/theme/app_tokens.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/adaptive_layout.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/utils/nav_bar_inset.dart';
import 'package:mornye/widgets/app_alert_dialog.dart';
import 'package:mornye/widgets/app_icon.dart';
import 'package:mornye/widgets/app_sliver_header.dart';
import 'package:mornye/widgets/device_transfer_sheet.dart';
import 'package:mornye/widgets/reorder_lift.dart' show reorderPickUpTick;
import 'package:mornye/widgets/reorderable_priority_item.dart';
import 'package:mornye/widgets/selection_action_button.dart';
import 'package:mornye/widgets/selection_quick_actions.dart';
import 'package:mornye/widgets/settings_group.dart';
import 'package:mornye/widgets/settings_previews.dart';

/// The buttons the selection bar keeps beside More.
const _slots = 3;

/// Whether the bar is a Material computer's one-line bar.
bool _lineBar(BuildContext context) => isDesktopPlatform && !context.isMornye;

/// [id]'s glyph, as its button in the bar draws it.
IconData selectionActionIcon(SelectionActionId id) => switch (id) {
  SelectionActionId.play => Icons.play_arrow,
  SelectionActionId.playNext => Icons.playlist_play,
  SelectionActionId.addToQueue => Icons.queue_music,
  SelectionActionId.addToPlaylist => Icons.playlist_add,
  SelectionActionId.download => Icons.download_rounded,
  SelectionActionId.saveOffline => Icons.download_for_offline_outlined,
  SelectionActionId.upload => Icons.cloud_upload_outlined,
  SelectionActionId.transferToDevice => Icons.usb_rounded,
  SelectionActionId.linkSend => Icons.computer,
  SelectionActionId.linkSave => Icons.phone_android,
  SelectionActionId.linkDownload => Icons.dns_outlined,
  SelectionActionId.hiResCheck => Icons.verified_outlined,
  SelectionActionId.downloadAgain => Icons.download_outlined,
  SelectionActionId.flacUpgrade => Icons.download_for_offline_outlined,
  SelectionActionId.editDetails => Icons.edit_outlined,
  SelectionActionId.findLyrics => Icons.lyrics_outlined,
  SelectionActionId.reEnrich => Icons.auto_fix_high_outlined,
  SelectionActionId.convert => Icons.swap_horiz,
  SelectionActionId.replayGain => Icons.graphic_eq,
  SelectionActionId.removeReplayGain ||
  SelectionActionId.removeFromList => Icons.remove_circle_outline,
  SelectionActionId.delete ||
  SelectionActionId.removeDownload => Icons.delete_outline,
};

/// [id]'s name, as its button reads where it is offered.
String selectionActionName(AppLocalizations l10n, SelectionActionId id) =>
    switch (id) {
      SelectionActionId.play => l10n.tooltipPlay,
      SelectionActionId.playNext => l10n.trackPlayNext,
      SelectionActionId.addToQueue => l10n.trackAddToQueue,
      SelectionActionId.addToPlaylist => l10n.collectionAddToPlaylist,
      SelectionActionId.download => l10n.dialogDownload,
      SelectionActionId.saveOffline => l10n.offlineSave,
      SelectionActionId.upload => l10n.networkUpload,
      SelectionActionId.transferToDevice => l10n.deviceTransfer,
      SelectionActionId.linkSend => l10n.selectionButtonLinkSend,
      SelectionActionId.linkSave => l10n.linkSaveToPhone,
      SelectionActionId.linkDownload => l10n.selectionButtonLinkDownload,
      SelectionActionId.hiResCheck => l10n.hiResBatchAction,
      SelectionActionId.downloadAgain => l10n.downloadAgain,
      SelectionActionId.flacUpgrade => l10n.queueFlacAction,
      SelectionActionId.editDetails => l10n.selectionEditDetails,
      SelectionActionId.findLyrics => l10n.selectionFindLyrics,
      SelectionActionId.reEnrich => l10n.trackReEnrich,
      SelectionActionId.convert => l10n.trackConvertFormat,
      SelectionActionId.replayGain => l10n.trackReplayGain,
      SelectionActionId.removeReplayGain => l10n.trackRemoveReplayGain,
      SelectionActionId.removeFromList => l10n.selectionButtonRemoveFromList,
      SelectionActionId.delete ||
      SelectionActionId.removeDownload => l10n.dialogDelete,
    };

/// The bar's buttons from the first [slots] of [rows], a Delete last, as
/// the bar places it.
List<SelectionActionId> _inBar(List<SelectionActionId> rows, int slots) {
  final first = rows.take(slots);
  return [
    ...first.where((id) => id != SelectionActionId.delete),
    ...first.where((id) => id == SelectionActionId.delete),
  ];
}

/// [items] after a drag left [moved] somewhere: the rows in order, with the
/// bar kept at [slots]. A row dropped into the bar sends the bar's last
/// other row to the top of More; a row taken out brings More's first up.
/// Null in [items] is the heading between the groups.
List<SelectionActionId> _settle(
  List<SelectionActionId?> items,
  SelectionActionId moved,
  int slots,
) {
  final heading = items.indexOf(null);
  final rows = items.whereType<SelectionActionId>().toList();
  if (heading < slots) {
    final up = rows.indexWhere((id) => id != moved, heading);
    if (up >= 0) rows.insert(heading, rows.removeAt(up));
  } else if (heading > slots) {
    final down = rows.lastIndexWhere((id) => id != moved, heading - 1);
    if (down >= 0) rows.insert(slots, rows.removeAt(down));
  }
  return rows;
}

/// Where the person chooses the Material selection bar's buttons: the first
/// actions of the list sit in the bar, the rest wait in More. A drawing of
/// the bar follows the list, during a drag too. Every change applies at once.
class SelectionButtonsPage extends ConsumerStatefulWidget {
  const SelectionButtonsPage({super.key, this.offered});

  /// The actions of the bar the page was opened from, as it offers them
  /// now. The drawing is then that bar, and the rows it lacks say so.
  final List<SelectionActionButton>? offered;

  @override
  ConsumerState<SelectionButtonsPage> createState() =>
      _SelectionButtonsPageState();
}

class _SelectionButtonsPageState extends ConsumerState<SelectionButtonsPage>
    with TickerProviderStateMixin {
  late final Ticker _follow = createTicker((_) => _readDrag());

  // The list's own reorder motion, for the rows a drop sends across the
  // heading.
  late final AnimationController _ease = AnimationController(vsync: this)
    ..addStatusListener((status) {
      if (status.isCompleted) _places.was.clear();
    });
  late final _easeCurve = CurvedAnimation(
    parent: _ease,
    curve: Curves.easeInOut,
  );
  late final _places = _Places(_easeCurve);

  /// The list's items while a drag runs: rows with the heading as null.
  List<SelectionActionId?> _items = const [];
  int? _dragIndex;

  /// The order as the drag would leave it, while one runs and until the
  /// drop lands in the settings.
  List<String>? _dragOrder;

  /// The buttons the bar keeps beside More, as the last build found it.
  int _barSlots = _slots;

  @override
  void dispose() {
    _follow.dispose();
    _easeCurve.dispose();
    _ease.dispose();
    super.dispose();
  }

  /// The rows the list shows, in the saved order.
  List<SelectionActionId> _rows(List<String> saved, {required bool player}) => [
    for (final id in selectionActionOrder(saved))
      if (_listed(id, player: player)) id,
  ];

  /// Without the built-in player there is no queue to add to.
  static bool _listed(SelectionActionId id, {required bool player}) =>
      id.placed &&
      (id != SelectionActionId.transferToDevice || deviceTransferSupported) &&
      (player ||
          (id != SelectionActionId.playNext &&
              id != SelectionActionId.addToQueue));

  /// The saved order with [rows] where the listed rows stand; the rows the
  /// list hides keep their places.
  List<SelectionActionId> _fullOrder(
    List<SelectionActionId> rows,
    List<String> saved, {
    required bool player,
  }) {
    var next = 0;
    return [
      for (final id in selectionActionOrder(saved))
        _listed(id, player: player) ? rows[next++] : id,
    ];
  }

  /// The order a drag that leaves [rows] would save; [saved] itself while
  /// nothing moved, so a bar that keeps its shipped buttons draws them.
  List<String> _orderOf(List<SelectionActionId> rows) {
    final saved = ref.read(settingsProvider).selectionBarOrder;
    final player = ref.read(playerUiEnabledProvider);
    if (listEquals(rows, _rows(saved, player: player))) return saved;
    return [for (final id in _fullOrder(rows, saved, player: player)) id.name];
  }

  /// The bar [order] makes: the one the page was opened from, through the
  /// bar's own rule, or else the list's first rows and More.
  ({List<SelectionActionId> buttons, bool more}) _bar(
    List<String> order, {
    required bool player,
  }) {
    final offered = widget.offered;
    if (offered == null) {
      return (
        buttons: _inBar(_rows(order, player: player), _barSlots),
        more: true,
      );
    }
    final split = _barSlots == _slots
        ? splitSelectionActions(offered, order: order)
        : splitSelectionActions(
            offered,
            order: filledSelectionOrder(order),
            slots: _barSlots,
          );
    return (
      buttons: [for (final action in split.inBar) ?action.id],
      more: split.more.isNotEmpty,
    );
  }

  List<SelectionActionId?> _itemsOf(List<SelectionActionId> rows) => [
    ...rows.take(_barSlots),
    null,
    ...rows.skip(_barSlots),
  ];

  /// The rows after [moved] goes from item [from] to item [to], counted
  /// without it.
  List<SelectionActionId> _moved(int from, int to) {
    final items = [..._items];
    final moved = items.removeAt(from);
    if (moved == null) return items.whereType<SelectionActionId>().toList();
    items.insert(to.clamp(0, items.length), moved);
    return _settle(items, moved, _barSlots);
  }

  void _onReorderStart(int index) {
    reorderPickUpTick(context)?.call(index);
    _dragIndex = index;
    _places.boxes.remove(-1);
    if (!_follow.isActive) _follow.start();
  }

  /// The drop: the bar as it lands, until the settings hold it.
  void _onReorderEnd(int index) {
    _follow.stop();
    final from = _dragIndex;
    _dragIndex = null;
    if (from == null || !mounted) return;
    setState(
      () =>
          _dragOrder = _orderOf(_moved(from, index > from ? index - 1 : index)),
    );
  }

  /// Each frame of a drag: where the dragged row sits among the others, as
  /// the list paints them, and the bar that would make.
  void _readDrag() {
    final from = _dragIndex;
    final proxy = _places.boxes[-1];
    if (from == null || proxy == null || !proxy.attached || !proxy.hasSize) {
      return;
    }
    double middle(RenderBox box) =>
        box.localToGlobal(Offset(0, box.size.height / 2)).dy;
    final at = middle(proxy);
    final shown = [
      for (final MapEntry(key: index, value: box) in _places.boxes.entries)
        if (index >= 0 && index != from && box.attached && box.hasSize)
          (index, box),
    ];
    if (shown.isEmpty) return;
    final top = shown.map((entry) => entry.$1).reduce((a, b) => a < b ? a : b);
    // Items scrolled away above count as above, as the dragged one does not.
    var to = top - (from < top ? 1 : 0);
    for (final (_, box) in shown) {
      if (middle(box) < at) to++;
    }
    final order = _orderOf(_moved(from, to));
    if (!listEquals(order, _dragOrder)) setState(() => _dragOrder = order);
  }

  void _reorder(List<String> saved, int from, int to, {required bool player}) {
    final rows = _moved(from, to);
    final before = _rows(saved, player: player);
    _dragOrder = null;
    if (listEquals(rows, before)) {
      setState(() {});
      return;
    }
    // Where each item stands as the drop lands, so the rows the settle
    // moves across the heading ease there from it.
    if (!MediaQuery.disableAnimationsOf(context)) {
      _places.was
        ..clear()
        ..addAll({
          for (final MapEntry(key: index, value: box) in _places.boxes.entries)
            if (index >= 0 &&
                index != from &&
                index < _items.length &&
                box.attached &&
                box.hasSize)
              _items[index]: box.localToGlobal(Offset.zero).dy,
        });
      _ease
        ..duration = MotionPace.duration(const Duration(milliseconds: 250))
        ..forward(from: 0);
    }
    ref
        .read(settingsProvider.notifier)
        .setSelectionBarOrder(_fullOrder(rows, saved, player: player));
  }

  Future<void> _reset() async {
    final l10n = context.l10n;
    final confirmed = await showAppDialog<bool>(
      context: context,
      builder: (context) => AppAlertDialog(
        title: Text(l10n.selectionButtonsReset),
        content: Text(l10n.selectionButtonsResetMessage),
        actions: [
          AppDialogAction(
            onPressed: () => Navigator.pop(context, false),
            child: Text(l10n.dialogCancel),
          ),
          AppDialogAction(
            isDestructive: true,
            onPressed: () => Navigator.pop(context, true),
            child: Text(l10n.selectionButtonsReset),
          ),
        ],
      ),
    );
    if (confirmed == true) {
      ref.read(settingsProvider.notifier).setSelectionBarOrder(const []);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final saved = ref.watch(
      settingsProvider.select((s) => s.selectionBarOrder),
    );
    final player = ref.watch(playerUiEnabledProvider);
    final line = _lineBar(context);
    _barSlots = line ? desktopSelectionSlots : _slots;
    final rows = _rows(saved, player: player);
    _items = _itemsOf(rows);
    final bar = _bar(_dragOrder ?? saved, player: player);
    final offered = widget.offered == null
        ? null
        : {for (final action in widget.offered!) ?action.id};
    final side = wideListInset(context);
    final base = priorityDragProxy(context);
    final list = SliverReorderableList(
      // Measured inside the shared lift, where the row is drawn.
      proxyDecorator: (child, index, animation) => base(
        _Painted(index: -1, item: null, places: _places, child: child),
        index,
        animation,
      ),
      itemCount: _items.length,
      onReorderStart: _onReorderStart,
      onReorderEnd: _onReorderEnd,
      onReorderItem: (from, to) => _reorder(saved, from, to, player: player),
      itemBuilder: (context, index) {
        final id = _items[index];
        if (id == null) {
          return _Painted(
            key: const ValueKey('selection-buttons-more'),
            index: index,
            item: null,
            places: _places,
            // Lined up with the heading over the bar's rows.
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: SettingsSectionHeader(
                title: l10n.selectionButtonsInMore,
                horizontalInset: false,
              ),
            ),
          );
        }
        final here = offered?.contains(id) ?? true;
        return _Painted(
          key: ValueKey(id),
          index: index,
          item: id,
          places: _places,
          child: _ActionRow(
            id: id,
            index: index,
            first: index == 0 || index == _barSlots + 1,
            last: index == _barSlots - 1 || index == _items.length - 1,
            // From a bar, the rows that bar shows, fallbacks too.
            inBar: offered == null
                ? index < _barSlots
                : bar.buttons.contains(id),
            here: here,
          ),
        );
      },
    );
    return Scaffold(
      body: CustomScrollView(
        slivers: [
          AppSliverHeader.page(title: l10n.selectionButtonsTitle),
          SliverToBoxAdapter(
            child: SettingsGroup(
              connected: true,
              children: [
                if (line)
                  SettingsPreviewRow(
                    child: SelectionLineDrawing(
                      buttons: bar.buttons,
                      more: bar.more,
                    ),
                  )
                else
                  SettingsPreviewRow(
                    height: 128,
                    child: SelectionBarDrawing(
                      buttons: bar.buttons,
                      more: bar.more,
                    ),
                  ),
              ],
            ),
          ),
          SliverToBoxAdapter(
            child: Padding(
              padding: EdgeInsets.fromLTRB(32 + side, 8, 32 + side, 0),
              child: Text(
                offered == null
                    ? l10n.selectionButtonsHint
                    : l10n.selectionButtonsHintHere,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ),
          ),
          SliverToBoxAdapter(
            child: SettingsSectionHeader(title: l10n.selectionButtonsInBar),
          ),
          SliverPadding(
            padding: EdgeInsets.symmetric(horizontal: 16 + side),
            sliver: list,
          ),
          const SliverToBoxAdapter(child: SizedBox(height: 16)),
          SliverToBoxAdapter(
            child: SettingsGroup(
              children: [
                SettingsItem(
                  key: const ValueKey('selection-buttons-reset'),
                  icon: Icons.restart_alt,
                  iconColor: theme.colorScheme.error,
                  title: l10n.selectionButtonsReset,
                  titleColor: theme.colorScheme.error,
                  // An action, not a way to another page: no chevron.
                  trailing: const SizedBox.shrink(),
                  onTap: _reset,
                  showDivider: false,
                ),
              ],
            ),
          ),
          const SliverToBoxAdapter(child: SizedBox(height: 32)),
          const NavBarSliverSpacer(),
        ],
      ),
    );
  }
}

/// One action as a row of a connected group, with a handle to drag it by.
/// A long press anywhere on the row drags it too.
class _ActionRow extends StatelessWidget {
  const _ActionRow({
    required this.id,
    required this.index,
    required this.first,
    required this.last,
    required this.inBar,
    required this.here,
  });

  final SelectionActionId id;
  final int index;
  final bool first;
  final bool last;

  /// Whether the bar shows it; its glyph takes the accent there.
  final bool inBar;

  /// Whether the bar the page came from offers it; a quiet note says not.
  final bool here;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final name = selectionActionName(context.l10n, id);
    return Padding(
      padding: EdgeInsets.only(
        bottom: last ? 0 : priorityRowGap(context, last: false),
      ),
      child: Material(
        color: settingsGroupColor(context),
        borderRadius: priorityRowRadius(context, first: first, last: last),
        clipBehavior: Clip.antiAlias,
        child: ReorderableDelayedDragStartListener(
          index: index,
          child: Padding(
            padding: const EdgeInsetsDirectional.fromSTEB(16, 4, 4, 4),
            child: Row(
              children: [
                AppIcon(
                  selectionActionIcon(id),
                  color: inBar
                      ? colorScheme.primary
                      : colorScheme.onSurfaceVariant,
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        name,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodyLarge?.copyWith(
                          color: colorScheme.onSurface,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                      // Under the name, so a long one keeps its words.
                      if (!here)
                        Text(
                          context.l10n.selectionButtonsNotHere,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: colorScheme.onSurfaceVariant,
                          ),
                        ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                ReorderableDragStartListener(
                  index: index,
                  child: SizedBox.square(
                    dimension: 48,
                    child: Icon(
                      Icons.drag_handle,
                      color: colorScheme.onSurfaceVariant,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// The selection bar in small on its group: the count and Select all over
/// [buttons] and More, as the bar lays them out. A button that changes pops
/// in as the bar's glyphs do.
class SelectionBarDrawing extends StatelessWidget {
  const SelectionBarDrawing({
    super.key,
    required this.buttons,
    this.more = true,
  });

  final List<SelectionActionId> buttons;

  /// Whether the bar ends with More; a bar of four or fewer shows them all.
  final bool more;

  /// The width the bar is drawn at before it scales to the group.
  static const double _width = 336;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final l10n = context.l10n;
    final tokens = context.tokens;
    final spacing = tokens.gapSm;
    final count = more ? _slots : buttons.length;
    final pills = math.max(1, count + (more ? 1 : 0));
    // As the bar: a lone action or a pair stays a button's width, centred.
    final slot = math.min(100.0, (_width - spacing * (pills - 1)) / pills);
    Widget button(SelectionActionId? id) {
      final danger = id == SelectionActionId.delete;
      return SizedBox(
        key: ValueKey(id),
        width: slot,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              height: 40,
              decoration: ShapeDecoration(
                color: danger
                    ? scheme.errorContainer
                    : scheme.secondaryContainer,
                shape: const StadiumBorder(),
              ),
              alignment: Alignment.center,
              child: AppIcon(
                id == null ? Icons.more_horiz : selectionActionIcon(id),
                color: danger
                    ? scheme.onErrorContainer
                    : scheme.onSecondaryContainer,
              ),
            ),
            SizedBox(height: tokens.gapXs),
            Text(
              id == null
                  ? MaterialLocalizations.of(context).moreButtonTooltip
                  : selectionActionName(l10n, id),
              textAlign: TextAlign.center,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.labelMedium?.copyWith(
                color: danger ? scheme.error : scheme.onSurface,
              ),
            ),
          ],
        ),
      );
    }

    final swap = AppMotion.spatialFast(
      context,
      const AppMotionSpec(Duration.zero, Curves.linear),
    );
    final fade = AppMotion.effectsFast(
      context,
      const AppMotionSpec(Duration.zero, Curves.linear),
    );
    return FittedBox(
      child: SizedBox(
        width: _width,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                SizedBox.square(
                  dimension: 40,
                  child: AppIcon(Icons.close, color: scheme.onSurfaceVariant),
                ),
                SizedBox(width: tokens.gapXs),
                Expanded(
                  child: Text(
                    l10n.selectionSelected(3),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                Text(
                  l10n.actionSelectAll,
                  style: theme.textTheme.labelLarge?.copyWith(
                    color: scheme.primary,
                  ),
                ),
                SizedBox(width: tokens.gapMd),
              ],
            ),
            SizedBox(height: tokens.gapSm),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: spacing,
              children: [
                for (var index = 0; index < count; index++)
                  AnimatedSwitcher(
                    duration: swap.duration,
                    reverseDuration: fade.duration,
                    switchInCurve: swap.curve,
                    switchOutCurve: fade.leaving,
                    layoutBuilder: (current, previous) => Stack(
                      alignment: Alignment.topCenter,
                      children: [...previous, ?current],
                    ),
                    transitionBuilder: (child, animation) => FadeTransition(
                      opacity: animation,
                      child: ScaleTransition(
                        scale: Tween(begin: 0.6, end: 1.0).animate(animation),
                        child: child,
                      ),
                    ),
                    child: index < buttons.length
                        ? button(buttons[index])
                        : SizedBox(key: ValueKey(index), width: slot),
                  ),
                if (more) button(null),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// A Material computer's one-line selection bar in small, [buttons] and
/// More as the line lays them out; a changed button pops in.
class SelectionLineDrawing extends StatelessWidget {
  const SelectionLineDrawing({
    super.key,
    required this.buttons,
    this.more = true,
  });

  final List<SelectionActionId> buttons;

  /// Whether the line ends with More.
  final bool more;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final l10n = context.l10n;
    final tokens = context.tokens;
    final label = theme.textTheme.labelLarge;
    Widget button(SelectionActionId? id) {
      final danger = id == SelectionActionId.delete;
      final foreground = danger
          ? scheme.onErrorContainer
          : scheme.onSecondaryContainer;
      return Container(
        key: ValueKey(id),
        height: 40,
        padding: const EdgeInsets.symmetric(horizontal: 14),
        decoration: ShapeDecoration(
          color: danger ? scheme.errorContainer : scheme.secondaryContainer,
          shape: const StadiumBorder(),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            AppIcon(
              id == null ? Icons.more_horiz : selectionActionIcon(id),
              size: 18,
              color: foreground,
            ),
            const SizedBox(width: 8),
            Text(
              id == null
                  ? MaterialLocalizations.of(context).moreButtonTooltip
                  : selectionActionName(l10n, id),
              maxLines: 1,
              style: label?.copyWith(color: foreground),
            ),
          ],
        ),
      );
    }

    final swap = AppMotion.spatialFast(
      context,
      const AppMotionSpec(Duration.zero, Curves.linear),
    );
    final fade = AppMotion.effectsFast(
      context,
      const AppMotionSpec(Duration.zero, Curves.linear),
    );
    return FittedBox(
      fit: BoxFit.scaleDown,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          SizedBox.square(
            dimension: 40,
            child: AppIcon(Icons.close, color: scheme.onSurfaceVariant),
          ),
          SizedBox(width: tokens.gapXs),
          Text(
            l10n.selectionSelected(3),
            maxLines: 1,
            style: theme.textTheme.titleMedium?.copyWith(
              fontWeight: FontWeight.w700,
            ),
          ),
          SizedBox(width: tokens.gapMd),
          Text(
            l10n.actionSelectAll,
            style: label?.copyWith(color: scheme.primary),
          ),
          SizedBox(width: tokens.gapXl),
          Row(
            mainAxisSize: MainAxisSize.min,
            spacing: tokens.gapSm,
            children: [
              for (final (index, id) in buttons.indexed)
                AnimatedSwitcher(
                  key: ValueKey(index),
                  duration: swap.duration,
                  reverseDuration: fade.duration,
                  switchInCurve: swap.curve,
                  switchOutCurve: fade.leaving,
                  layoutBuilder: (current, previous) => Stack(
                    alignment: Alignment.center,
                    children: [...previous, ?current],
                  ),
                  transitionBuilder: (child, animation) => FadeTransition(
                    opacity: animation,
                    child: ScaleTransition(
                      scale: Tween(begin: 0.6, end: 1.0).animate(animation),
                      child: child,
                    ),
                  ),
                  child: button(id),
                ),
              if (more) button(null),
            ],
          ),
        ],
      ),
    );
  }
}

/// Where the list's items paint, and how the rows a drop moved ease to
/// their new places.
class _Places {
  _Places(this.settle);

  final Animation<double> settle;

  /// The items as they last painted, by index; the dragged row is -1.
  final boxes = <int, RenderBox>{};

  /// Each item's top as a drop landed, by item, the heading as null.
  final was = <SelectionActionId?, double>{};
}

/// Tells [places] where its child paints, under [index], and moves it from
/// where [item] stood when a drop landed.
class _Painted extends SingleChildRenderObjectWidget {
  const _Painted({
    super.key,
    required this.index,
    required this.item,
    required this.places,
    required super.child,
  });

  final int index;
  final SelectionActionId? item;
  final _Places places;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderPainted(index, item, places);

  @override
  void updateRenderObject(BuildContext context, _RenderPainted renderObject) {
    renderObject
      ..index = index
      ..item = item;
  }
}

class _RenderPainted extends RenderProxyBox {
  _RenderPainted(this._index, this.item, this._places);

  int _index;
  SelectionActionId? item;
  final _Places _places;

  /// How far above its place the item stood when the drop landed.
  double _drift = 0;

  Offset get _shift => Offset(0, _drift * (1 - _places.settle.value));

  set index(int value) {
    if (value == _index) return;
    if (_places.boxes[_index] == this) _places.boxes.remove(_index);
    _index = value;
    if (attached) _places.boxes[_index] = this;
  }

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _places.boxes[_index] = this;
    _places.settle.addListener(markNeedsPaint);
  }

  @override
  void detach() {
    _places.settle.removeListener(markNeedsPaint);
    if (_places.boxes[_index] == this) _places.boxes.remove(_index);
    super.detach();
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    if (_index >= 0 && _places.was.containsKey(item)) {
      final drift = _places.was.remove(item)! - localToGlobal(Offset.zero).dy;
      _drift = drift.abs() < 0.5 ? 0 : drift;
    }
    if (_places.settle.isCompleted) _drift = 0;
    super.paint(context, offset + _shift);
  }

  @override
  void applyPaintTransform(RenderBox child, Matrix4 transform) {
    super.applyPaintTransform(child, transform);
    transform.translateByDouble(0, _shift.dy, 0, 1);
  }

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) =>
      result.addWithPaintOffset(
        offset: _shift,
        position: position,
        hitTest: (result, position) =>
            super.hitTestChildren(result, position: position),
      );
}
