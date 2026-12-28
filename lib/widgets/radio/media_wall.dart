import 'dart:math' as math;

import 'package:flutter/rendering.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/theme/app_motion.dart';
import 'package:mornye/theme/material_motion.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/adaptive_layout.dart';
import 'package:mornye/utils/nav_bar_inset.dart';
import 'package:mornye/widgets/animation_utils.dart';
import 'package:mornye/widgets/app_icon.dart';
import 'package:mornye/widgets/app_loading_indicator.dart';
import 'package:mornye/widgets/app_progress_indicator.dart';
import 'package:mornye/widgets/desktop/context_menu.dart'
    show contextMenuOriginOf;
import 'package:mornye/widgets/desktop/control_cursor.dart';
import 'package:mornye/widgets/expressive_pressable.dart';
import 'package:mornye/widgets/kept_builder.dart';
import 'package:mornye/widgets/loaded_sliver_fade_in.dart'
    show loadedFadeEnabled;
import 'package:mornye/widgets/now_playing_indicator.dart';
import 'package:mornye/widgets/shelf_tile_ink.dart';
import 'package:mornye/widgets/sliver_layout_info_builder.dart';

/// A page of the Radio tab on a computer: what to show in a column at the
/// start, and it in the rest of the pane. The column holds still while the
/// rest scrolls. A narrow pane sets the column's choices as chips over it.
class MediaWallPane extends StatelessWidget {
  const MediaWallPane({
    super.key,
    required this.storageId,
    required this.controller,
    required this.header,
    required this.column,
    required this.chips,
    required this.content,
    this.busyLabel,
  });

  /// Names the page's saved scroll offset.
  final String storageId;
  final ScrollController controller;

  /// The slivers over it, with the page's title and tools.
  final List<Widget> header;

  /// Empty while the choices load; Material fades them in after that.
  final List<Widget> column;

  /// The column's choices as a row, from the inset on.
  final Widget Function(double inset) chips;

  /// The slivers beside the column, each to stand in the margins given.
  final List<Widget> Function(BuildContext context, EdgeInsetsDirectional pane)
  content;

  /// Names the work a thin line over the content stands for while it runs.
  final String? busyLabel;

  static const _columnWidth = 204.0;
  static const _columnGap = 24.0;

  /// A narrower pane has no room for the column.
  static const _columnFrom = 600.0;

  @override
  Widget build(BuildContext context) {
    final mornye = context.isMornye;
    final inset = wideListInset(context);
    return LayoutBuilder(
      builder: (context, constraints) {
        final beside = constraints.maxWidth - 2 * inset >= _columnFrom;
        // The column's fills start left of the title, their text under it.
        final start = inset + (mornye ? 24 : 16);
        final top = mornye ? 10.0 : 4.0;
        final pane = EdgeInsetsDirectional.only(
          start: beside ? start + _columnWidth + _columnGap : start,
          end: inset + (mornye ? 34 : 28),
        );
        return CustomScrollView(
          key: PageStorageKey(storageId),
          controller: controller,
          physics: const AlwaysScrollableScrollPhysics(),
          slivers: [
            ...header,
            if (beside)
              _StillColumn(
                child: Padding(
                  padding: EdgeInsetsDirectional.only(start: start),
                  child: Align(
                    alignment: AlignmentDirectional.topStart,
                    child: SizedBox(
                      width: _columnWidth,
                      child: AnimatedOpacity(
                        opacity: column.isEmpty ? 0 : 1,
                        duration: mornye || !loadedFadeEnabled(context)
                            ? Duration.zero
                            : AppMotion.effects(
                                context,
                                const AppMotionSpec(
                                  Duration(milliseconds: 150),
                                  Curves.easeOut,
                                ),
                              ).duration,
                        child: ListView(
                          key: const ValueKey('media-wall-column'),
                          primary: false,
                          padding: EdgeInsets.only(
                            top: top,
                            bottom: context.navBarBottomInset + 24,
                          ),
                          children: column,
                        ),
                      ),
                    ),
                  ),
                ),
              )
            else
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.only(bottom: 4),
                  child: chips(start),
                ),
              ),
            SliverToBoxAdapter(
              child: Container(
                height: beside ? top : 4,
                padding: pane,
                alignment: Alignment.center,
                child: busyLabel == null
                    ? null
                    : AppProgressIndicator.linear(
                        wavy: false,
                        minHeight: 2,
                        semanticsLabel: busyLabel,
                      ),
              ),
            ),
            ...content(context, pane),
            const SliverToBoxAdapter(child: SizedBox(height: 24)),
            const NavBarSliverSpacer(),
          ],
        );
      },
    );
  }
}

/// One tile of the wall: its [artwork] with a [mark] in the corner, and
/// [detail] over both while the pointer or the keyboard is on it.
class MediaWallTile extends StatefulWidget {
  const MediaWallTile({
    super.key,
    required this.artwork,
    required this.detail,
    required this.onTap,
    this.mark,
    this.onMenu,
    this.large = false,
  });

  final Widget artwork;
  final WidgetBuilder detail;
  final Widget? mark;
  final VoidCallback onTap;
  final ValueChanged<Offset>? onMenu;
  final bool large;

  @override
  State<MediaWallTile> createState() => _MediaWallTileState();
}

class _MediaWallTileState extends State<MediaWallTile> {
  bool _hovered = false;
  bool _focused = false;

  // The first look is immediate. Keep the fade for later visits, but let
  // go of the controls and their listeners once the pointer has moved on.
  bool _visited = false;
  Widget? _detail;

  bool get _shown => _hovered || _focused;

  void _look({bool? hovered, bool? focused}) {
    final was = _shown;
    _hovered = hovered ?? _hovered;
    _focused = focused ?? _focused;
    if (was == _shown) return;
    setState(() => _visited = true);
  }

  void _faded() {
    if (!_shown && _detail != null) setState(() => _detail = null);
  }

  @override
  Widget build(BuildContext context) {
    final large = widget.large;
    final radius = mediaWallRadius(context, large: large);
    final onMenu = widget.onMenu;
    final animate =
        context.isMornye ||
        MaterialMotionScope.allows(
          context,
          MaterialMotionTier.mid,
          MotionArea.pictures,
        );
    final fade = animate
        ? AppMotion.effectsFast(
            context,
            const AppMotionSpec(Duration(milliseconds: 100), Curves.easeOut),
          )
        : const AppMotionSpec(Duration.zero, Curves.linear);
    // Use the last visible controls while they fade. A tile crossed between
    // two frames has nothing to build or fade out.
    if (_shown) {
      _detail = widget.detail(context);
    } else if (fade.duration == Duration.zero) {
      _detail = null;
    }
    final detail = _detail;
    return Focus(
      canRequestFocus: false,
      skipTraversal: true,
      onFocusChange: (focused) => _look(
        // A click leaves no name behind once the pointer goes.
        focused:
            focused &&
            FocusManager.instance.highlightMode ==
                FocusHighlightMode.traditional &&
            !_hovered,
      ),
      child: MouseRegion(
        cursor: controlCursor(context),
        onEnter: (_) => _look(hovered: true),
        onExit: (_) => _look(hovered: false),
        child: PhonePressable(
          builder: (context, pressed) => ShelfTileInk(
            onHighlightChanged: pressed,
            borderRadius: radius,
            onTap: widget.onTap,
            onLongPress: onMenu == null
                ? null
                : () => onMenu(contextMenuOriginOf(context) ?? Offset.zero),
            child: ClipRRect(
              borderRadius: radius,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  AnimatedSwitcher(
                    duration: fade.duration * 2,
                    layoutBuilder: (current, previous) => Stack(
                      fit: StackFit.expand,
                      children: [...previous, ?current],
                    ),
                    child: widget.artwork,
                  ),
                  if (widget.mark case final mark?)
                    PositionedDirectional(
                      start: large ? 14 : 8,
                      end: large ? 14 : 8,
                      bottom: large ? 14 : 8,
                      child: AnimatedOpacity(
                        opacity: _shown ? 0 : 1,
                        duration: fade.duration,
                        curve: fade.curve,
                        child: Align(
                          alignment: AlignmentDirectional.bottomStart,
                          heightFactor: 1,
                          child: TickerMode(enabled: !_shown, child: mark),
                        ),
                      ),
                    ),
                  if (_visited)
                    AnimatedOpacity(
                      key: const ValueKey('media-wall-detail'),
                      opacity: _shown ? 1 : 0,
                      duration: fade.duration,
                      curve: fade.curve,
                      onEnd: _faded,
                      child: detail != null
                          ? TickerMode(
                              enabled: _shown,
                              child: ExcludeFocus(
                                excluding: !_shown,
                                child: IgnorePointer(
                                  ignoring: !_shown,
                                  child: detail,
                                ),
                              ),
                            )
                          : null,
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// What a wall tile says under the pointer: a name, a line under it and a
/// row of [controls] at the bottom.
class MediaWallDetail extends StatelessWidget {
  const MediaWallDetail({
    super.key,
    required this.title,
    required this.line,
    this.large = false,
    this.lines = 1,
    this.controls = const [],
  });

  final String title;
  final String line;
  final bool large;

  /// How many lines [line] may take.
  final int lines;
  final List<Widget> controls;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return ColoredBox(
      color: const Color(0xF5131419),
      child: Padding(
        padding: EdgeInsets.all(large ? 18 : 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: ClipRect(
                child: OverflowBox(
                  alignment: AlignmentDirectional.topStart,
                  maxHeight: double.infinity,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        title,
                        maxLines: controls.isEmpty ? 3 : 2,
                        overflow: TextOverflow.ellipsis,
                        style: text.titleSmall?.copyWith(
                          color: Colors.white,
                          fontSize: large ? 20 : 13.5,
                          height: 1.2,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        line,
                        maxLines: lines,
                        overflow: TextOverflow.ellipsis,
                        style: text.bodySmall?.copyWith(
                          color: Colors.white.withValues(alpha: 0.78),
                          fontSize: large ? 14 : 11.5,
                          height: 1.3,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            if (controls.isNotEmpty) Row(children: controls),
          ],
        ),
      ),
    );
  }
}

/// Where the tiles of a wall stand: the first over two rows and columns
/// where there is room, the rest around it and in full rows under it.
class MediaWallLayout extends SliverGridLayout {
  const MediaWallLayout({
    required this.width,
    required this.columns,
    this.rtl = false,
  });

  factory MediaWallLayout.of(double width, {bool rtl = false}) =>
      MediaWallLayout(
        width: width,
        columns: math.max(2, ((width + gap) / (_leastSide + gap)).floor()),
        rtl: rtl,
      );

  static const double gap = 10;
  static const double _leastSide = 118;

  final double width;
  final int columns;
  final bool rtl;

  bool get hasLarge => columns >= 3;
  double get side => (width - gap * (columns - 1)) / columns;
  double get _step => side + gap;

  /// Tiles beside the large one, in each of its two rows.
  int get _beside => columns - 2;

  double extentOf(int index) => hasLarge && index == 0 ? side * 2 + gap : side;

  (int, int) _cell(int index) {
    if (!hasLarge) return (index ~/ columns, index % columns);
    if (index == 0) return (0, 0);
    final around = index - 1;
    if (around < _beside * 2) return (around ~/ _beside, 2 + around % _beside);
    final under = around - _beside * 2;
    return (2 + under ~/ columns, under % columns);
  }

  /// The first tile of [row].
  int _firstIn(int row) => !hasLarge
      ? row * columns
      : row < 2
      ? 0
      : 1 + _beside * 2 + (row - 2) * columns;

  @override
  int getMinChildIndexForScrollOffset(double scrollOffset) =>
      _firstIn(math.max(0, scrollOffset ~/ _step));

  @override
  int getMaxChildIndexForScrollOffset(double scrollOffset) {
    final row = math.max(0, (scrollOffset / _step).ceil() - 1);
    return hasLarge && row == 0 ? _beside : _firstIn(row + 1) - 1;
  }

  @override
  SliverGridGeometry getGeometryForChildIndex(int index) {
    final (row, column) = _cell(index);
    final extent = extentOf(index);
    final start = column * _step;
    return SliverGridGeometry(
      scrollOffset: row * _step,
      crossAxisOffset: rtl ? width - start - extent : start,
      mainAxisExtent: extent,
      crossAxisExtent: extent,
    );
  }

  @override
  double computeMaxScrollOffset(int childCount) {
    if (childCount == 0) return 0;
    final (row, _) = _cell(childCount - 1);
    final rows = math.max(row + 1, hasLarge ? 2 : 1);
    return rows * _step - gap;
  }
}

class _MediaWallDelegate extends SliverGridDelegate {
  const _MediaWallDelegate({required this.rtl});

  final bool rtl;

  @override
  SliverGridLayout getLayout(SliverConstraints constraints) =>
      MediaWallLayout.of(constraints.crossAxisExtent, rtl: rtl);

  @override
  bool shouldRelayout(_MediaWallDelegate oldDelegate) => oldDelegate.rtl != rtl;
}

/// Where a tile of the wall stands: whether it leads, and is [large] there.
typedef MediaWallPlace = ({bool lead, bool large});

/// [items] in a [MediaWallLayout]. A resize moves and sizes their tiles
/// without building them again, so a tile that needs its side lays out for it.
class SliverMediaWall<T extends Object> extends StatelessWidget {
  const SliverMediaWall({
    super.key,
    required this.items,
    required this.tile,
    this.isSame,
    this.onReached,
  });

  final List<T> items;

  /// The tile of an item. It is kept while the item stays in its place, so
  /// it may take nothing else that changes.
  final Widget Function(T item, MediaWallPlace place) tile;

  /// Whether two items look the same, for a [T] whose equality leaves out
  /// something the tile shows; null takes `==`.
  final bool Function(T a, T b)? isSame;

  /// Told the index of each tile as it is built.
  final ValueChanged<int>? onReached;

  @override
  Widget build(BuildContext context) => SliverLayoutInfoBuilder<bool>(
    select: (constraints) =>
        MediaWallLayout.of(constraints.crossAxisExtent).hasLarge,
    builder: (context, hasLarge) => SliverGrid.builder(
      gridDelegate: _MediaWallDelegate(
        rtl: Directionality.of(context) == TextDirection.rtl,
      ),
      itemCount: items.length,
      itemBuilder: (context, index) {
        onReached?.call(index);
        final item = items[index];
        final place = (lead: index == 0, large: hasLarge && index == 0);
        return KeptBuilder(
          inputs: (item, place),
          isSame: (a, b) =>
              a.$2 == b.$2 && (isSame?.call(a.$1, b.$1) ?? a.$1 == b.$1),
          builder: () => tile(item, place),
        );
      },
    ),
  );
}

/// [items] with [lead] first. Given the order from [before], every item
/// keeps its place: a new lead trades places with the old one, and items
/// that arrived join at the end.
List<T> mediaWallOrder<T>(
  List<T> items,
  T? lead, {
  required String Function(T item) idOf,
  List<T> before = const [],
}) {
  final leadId = lead == null ? null : idOf(lead);
  final latest = {for (final item in items) idOf(item): item};
  final order = <T>[];
  for (final item in before) {
    final id = idOf(item);
    if (latest.containsKey(id)) {
      order.add(latest.remove(id) as T);
    } else if (id == leadId) {
      order.add(item);
    }
  }
  order.addAll(latest.values);
  if (lead != null) {
    final at = order.indexWhere((item) => idOf(item) == leadId);
    if (at < 0) {
      order.insert(0, lead);
    } else if (at > 0 && before.isEmpty) {
      order.insert(0, order.removeAt(at));
    } else if (at > 0) {
      final last = order[0];
      order[0] = order[at];
      order[at] = last;
    }
  }
  return List.unmodifiable(order);
}

/// The dark plate under marks and names set on a picture, in either theme.
const mediaMarkShade = Color(0xD9141519);

/// What the large tile leads with: moving bars while it is in the player, a
/// Play mark while it waits.
class MediaLeadPill extends StatelessWidget {
  const MediaLeadPill({
    super.key,
    required this.label,
    required this.current,
    required this.playing,
  });

  final String label;
  final bool current;
  final bool playing;

  @override
  Widget build(BuildContext context) => Container(
    constraints: const BoxConstraints(minHeight: 34),
    padding: const EdgeInsetsDirectional.fromSTEB(12, 6, 14, 6),
    decoration: BoxDecoration(
      color: mediaMarkShade,
      borderRadius: BorderRadius.circular(context.isMornye ? 6 : 17),
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (current)
          NowPlayingIndicator(playing: playing, color: Colors.white, size: 14)
        else
          const AppIcon.adaptive(
            Icons.play_arrow_rounded,
            size: 18,
            color: Colors.white,
          ),
        const SizedBox(width: 8),
        Flexible(
          child: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: Theme.of(context).textTheme.labelLarge?.copyWith(
              color: Colors.white,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
      ],
    ),
  );
}

/// The Play mark of a tile's detail.
class MediaPlayMark extends StatelessWidget {
  const MediaPlayMark({super.key, required this.playing, this.loading = false});

  final bool playing;
  final bool loading;

  static double sizeOf(BuildContext context) => context.isMornye ? 30 : 38;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final mornye = context.isMornye;
    final size = sizeOf(context);
    final foreground = mornye ? colors.onPrimary : colors.onPrimaryContainer;
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: mornye ? colors.primary : colors.primaryContainer,
        borderRadius: BorderRadius.circular(mornye ? size / 2 : 13),
      ),
      child: loading
          ? AppLoadingIndicator(size: 20, color: foreground)
          : AppIcon.adaptive(
              playing ? Icons.pause_rounded : Icons.play_arrow_rounded,
              size: mornye ? 14 : 22,
              color: foreground,
            ),
    );
  }
}

/// The corners of a wall tile.
BorderRadius mediaWallRadius(BuildContext context, {bool large = false}) =>
    BorderRadius.circular(
      context.isMornye
          ? 8
          : large
          ? 36
          : 24,
    );

/// The wall while its first page loads.
class MediaWallSkeleton extends StatelessWidget {
  const MediaWallSkeleton({super.key});

  @override
  Widget build(BuildContext context) => SliverLayoutInfoBuilder<double>(
    select: (constraints) => constraints.crossAxisExtent,
    builder: (context, width) {
      final layout = MediaWallLayout.of(width);
      final count = layout.hasLarge ? 1 + (layout.columns - 2) * 2 : 0;
      return SliverGrid.builder(
        gridDelegate: _MediaWallDelegate(
          rtl: Directionality.of(context) == TextDirection.rtl,
        ),
        itemCount: count + layout.columns * 3,
        itemBuilder: (context, index) => ShimmerLoading(
          child: SkeletonBox(
            width: layout.extentOf(index),
            height: layout.extentOf(index),
            borderRadius: mediaWallRadius(
              context,
              large: index == 0 && layout.hasLarge,
            ).topLeft.x,
          ),
        ),
      );
    },
  );
}

/// One choice of the column.
class MediaColumnRow extends StatelessWidget {
  const MediaColumnRow({
    super.key,
    required this.label,
    required this.onTap,
    this.selected = false,
    this.count,
  });

  final String label;

  /// How much the choice holds, at the row's end.
  final int? count;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final mornye = context.isMornye;
    final style = theme.textTheme.labelLarge?.copyWith(
      fontSize: mornye ? 13 : 14,
      fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
      color: selected && !mornye
          ? colors.onSecondaryContainer
          : selected || mornye
          ? colors.onSurface
          : colors.onSurfaceVariant,
    );
    final text = Padding(
      padding: EdgeInsets.symmetric(horizontal: mornye ? 10 : 16),
      child: ConstrainedBox(
        constraints: BoxConstraints(minHeight: mornye ? 30 : 38),
        child: Row(
          spacing: 8,
          children: [
            Expanded(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: style,
              ),
            ),
            if (count case final count?)
              Text(
                '$count',
                style: style?.copyWith(
                  fontSize: 12,
                  fontWeight: FontWeight.w500,
                  color: selected && !mornye
                      ? colors.onSecondaryContainer
                      : colors.onSurfaceVariant,
                ),
              ),
          ],
        ),
      ),
    );
    return Semantics(
      selected: selected,
      child: mornye
          ? MornyeRowSurface(
              fill: selected ? MornyeTheme.controlFill(context) : null,
              onTap: onTap,
              child: text,
            )
          : ExpressivePressable(
              color: selected ? colors.secondaryContainer : Colors.transparent,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
              ),
              onTap: onTap,
              child: text,
            ),
    );
  }
}

/// A row of the Mornye column: a quiet fill where chosen, as the sidebar's.
class MornyeRowSurface extends StatelessWidget {
  const MornyeRowSurface({
    super.key,
    required this.fill,
    required this.onTap,
    required this.child,
  });

  final Color? fill;
  final VoidCallback onTap;
  final Widget child;

  @override
  Widget build(BuildContext context) => Material(
    color: fill ?? Colors.transparent,
    borderRadius: BorderRadius.circular(8),
    clipBehavior: Clip.antiAlias,
    child: InkWell(
      onTap: onTap,
      mouseCursor: controlCursor(context),
      splashFactory: NoSplash.splashFactory,
      hoverColor: Colors.transparent,
      child: child,
    ),
  );
}

/// A box that takes no room in the scroll view and fills the rest of the
/// pane, still under whatever bar is pinned over it: a column beside the
/// slivers after it.
class _StillColumn extends SingleChildRenderObjectWidget {
  const _StillColumn({required Widget super.child});

  @override
  RenderObject createRenderObject(BuildContext context) => _RenderStillColumn();
}

class _RenderStillColumn extends RenderSliverSingleBoxAdapter {
  @override
  void performLayout() {
    final child = this.child!;
    final top = math.max(0.0, constraints.overlap);
    final extent = math.max(0.0, constraints.remainingPaintExtent - top);
    child.layout(
      BoxConstraints.tightFor(
        width: constraints.crossAxisExtent,
        height: extent,
      ),
    );
    geometry = SliverGeometry(
      paintExtent: extent,
      maxPaintExtent: extent,
      layoutExtent: 0,
      paintOrigin: top,
      hitTestExtent: extent,
      visible: extent > 0,
    );
    (child.parentData! as SliverPhysicalParentData).paintOffset = Offset.zero;
  }

  @override
  double childMainAxisPosition(RenderBox child) => 0;
}
