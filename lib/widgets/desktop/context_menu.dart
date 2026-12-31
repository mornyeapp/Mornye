import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart'
    show GestureBinding, PointerDeviceKind, kPrimaryButton, kSecondaryButton;
import 'package:material_ui/material_ui.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart' show WidgetRef;
import 'package:material_3_expressive/material_3_expressive.dart';
import 'package:mornye/theme/app_motion.dart';
import 'package:mornye/theme/app_tokens.dart';
import 'package:mornye/theme/material_expressive.dart';
import 'package:mornye/theme/mornye_icons.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/utils/android_tv.dart';
import 'package:mornye/widgets/app_icon.dart';
import 'package:mornye/widgets/app_menu_button.dart';
import 'package:mornye/widgets/desktop/compact_menu.dart';
import 'package:mornye/widgets/desktop/desktop_selection.dart';
import 'package:mornye/widgets/desktop/desktop_window.dart'
    show desktopOwnTitleBarFor, desktopTitleBarHeightFor;
import 'package:mornye/widgets/mornye_context_menu.dart';
import 'package:mornye/widgets/settings_group.dart'
    show materialPhoneLayout, materialWideLayout;
import 'package:mornye/widgets/song_menu/menu_kind.dart';
import 'package:mornye/widgets/song_menu/song_menu_sheet.dart';
import 'package:mornye/widgets/tv/tv_room.dart' show tvRoom;

export 'package:mornye/widgets/song_menu/menu_kind.dart' show MenuKind;
export 'package:mornye/widgets/song_menu/song_menu_sheet.dart' show MenuSubject;

/// One row of a desktop context menu. Use `Icons.*`; Mornye swaps in the
/// Cupertino glyph.
class ContextMenuAction {
  const ContextMenuAction({
    required this.icon,
    required this.label,
    required this.onSelected,
    this.destructive = false,
    this.checked = false,
    this.way,
    this.kind,
    this.hosted,
    this.short,
    this.value,
    this.art,
    this.progress,
    this.switched,
    this.stays = false,
    this.live,
  });

  final IconData icon;
  final String label;

  /// Runs after the menu has closed. Null shows the row disabled.
  final VoidCallback? onSelected;

  /// What the row does, which places it on Material's song menu. The fields
  /// under it are for that menu too; other menus leave them out.
  final MenuKind? kind;

  /// Whether what it asks and its steps are pages of the menu; null for what
  /// its [kind] says. [onSelected] then hands back the future of its work.
  final bool? hosted;

  /// The label where the row is a button, when [label] is a sentence.
  final String? short;

  /// What it is set to or leads to, under the label: "1.25x", "FLAC".
  final String? value;

  /// The cover shown in place of the icon, as `PlayerArtwork` takes it.
  final String? art;

  /// How far the work it started is, which fills its button.
  final double? progress;

  /// Draws the row with a switch in this position on Material's song menu,
  /// which closes once the switch has turned.
  final bool? switched;

  /// Whether the menu stays open and shows the change in place, as a heart
  /// that fills. Its new state comes from [live].
  final bool stays;

  /// The action as it is now, built again when what it watches changes.
  final ContextMenuAction Function(WidgetRef ref)? live;

  /// Draws the row in the error color. Put destructive rows in the last
  /// group, where the divider sets them apart.
  final bool destructive;

  /// Marks the active choice of a toggle, such as Favorite.
  final bool checked;

  /// The way a checked sort order runs, at the row's end in place of the
  /// check. Choosing the row again turns it round.
  final ({String name, bool ascending})? way;

  /// What marks the row's end while it is [checked].
  IconData get _endMark => switch (way?.ascending) {
    null => Icons.check,
    true => Icons.arrow_upward,
    false => Icons.arrow_downward,
  };

  /// The same row, which only runs while [allowed].
  ContextMenuAction when(bool Function() allowed) {
    final (run, live) = (onSelected, this.live);
    return ContextMenuAction(
      icon: icon,
      label: label,
      kind: kind,
      hosted: hosted,
      short: short,
      value: value,
      art: art,
      progress: progress,
      switched: switched,
      stays: stays,
      live: live == null ? null : (ref) => live(ref).when(allowed),
      destructive: destructive,
      checked: checked,
      way: way,
      onSelected: run == null
          ? null
          // A menu waits for the future of a hosted row.
          : () => allowed() ? Function.apply(run, const []) : null,
    );
  }
}

/// Mornye menus are as wide as the iOS popover, minus its touch padding.
const double _mornyeMenuWidth = 280;

/// Shows [groups] as a context menu at [position], in global coordinates.
///
/// Material opens the rows with [showSongMenu], each in the place its kind
/// asks for: a bottom sheet on a phone, where [position] plays no part, a
/// card on a tablet and a menu with pages beside it on a computer. Rows that
/// have no kind, about nothing with a [subject], open on a tablet or a
/// computer as the M3E menu popup of More buttons, or under reduced motion a
/// [MenuAnchor] with the M3 Expressive menu container. Mornye opens the dense
/// [MornyeContextMenu]. Empty groups are dropped and a
/// divider sets the remaining ones apart, inside the one menu surface. The
/// chosen action runs once the menu has been dismissed, so it can open its
/// own dialog or sheet. The future completes after that action has started,
/// with whether a row was chosen.
///
/// The Mornye menu opens out of [origin], the control that asked for it,
/// or else out of [position]. It shows [quickActions] as a row of
/// shortcuts above the groups; Material lists them as its first group.
/// [roundControl] is as in [showMornyeContextMenu]. On desktop Mornye opens
/// the compact [CompactMenu] at [position] instead, with [quickActions] as
/// its first group.
///
/// [aboveEnd] opens the expressive Material menu above [position] with its
/// trailing edge there, as a docked bar's More does, whatever its height.
///
/// [title] and [subtitle] name the item a held finger chose, one of many on
/// its page. [subject] says more about it: its cover, which comes out of the
/// row [context] or [coverFrom] is in, and a third line. [flat] is as in
/// [MenuLayout.of].
/// [keepAnchored] keeps the menu at [position] on a phone too, for a row of
/// an editor whose keyboard a sheet would close.
Future<bool> showContextMenu(
  BuildContext context, {
  required Offset position,
  required List<List<ContextMenuAction>> groups,
  List<ContextMenuAction> quickActions = const [],
  Offset? origin,
  bool roundControl = false,
  bool aboveEnd = false,
  String? title,
  String? subtitle,
  bool keepAnchored = false,
  MenuSubject? subject,
  BuildContext? coverFrom,
  bool flat = false,
}) async {
  final mornye = context.isMornye;
  final visible = [
    if (!mornye && quickActions.isNotEmpty) quickActions,
    for (final group in groups)
      if (group.isNotEmpty) group,
  ];
  if (visible.isEmpty && quickActions.isEmpty) return false;
  final navigator = Navigator.of(context, rootNavigator: true);
  final themes = InheritedTheme.capture(from: context, to: navigator.context);
  if (mornye) {
    MornyeMenuAction row(BuildContext menuContext, ContextMenuAction action) =>
        MornyeMenuAction(
          icon: mornyeIconFor(action.icon),
          label: action.label,
          selected: action.checked,
          destructive: action.destructive,
          onPressed: action.onSelected == null
              ? null
              : () => Navigator.pop(menuContext, action),
        );
    Widget menu(BuildContext menuContext) => MornyeContextMenu(
      dense: true,
      quickActions: [
        for (final action in quickActions) row(menuContext, action),
      ],
      groups: [
        for (final group in visible)
          [for (final action in group) row(menuContext, action)],
      ],
    );
    final chosen = isDesktopPlatform
        // The compact desktop menu opens with its corner at the pointer.
        ? await showCompactMenu<ContextMenuAction>(
            context: context,
            anchor: position & Size.zero,
            builder: menu,
          )
        : await showMornyeContextMenu<ContextMenuAction>(
            context: context,
            // The layout aligns the menu's trailing edge with the anchor's,
            // so a menu-wide anchor puts its leading edge at the pointer.
            anchor: Rect.fromLTWH(
              position.dx,
              position.dy - 8,
              _mornyeMenuWidth,
              0,
            ),
            // That anchor is as wide as the menu, so its center is not the
            // control.
            origin: origin ?? position,
            roundControl: roundControl,
            maxWidth: _mornyeMenuWidth,
            builder: menu,
          );
    chosen?.onSelected?.call();
    return chosen != null;
  }
  final named =
      subject ??
      (title == null || title.isEmpty
          ? null
          : MenuSubject(title: title, subtitle: subtitle));
  // A wide menu of plain rows about nothing named, such as a sort order,
  // stays the popup of More.
  final placed =
      named != null ||
      visible.any((group) => group.any((action) => action.kind != null));
  if (tvRoom(context) ||
      !keepAnchored &&
          (materialPhoneLayout(context) ||
              placed && materialWideLayout(context))) {
    return showSongMenu(
      context,
      at: position,
      aboveEnd: aboveEnd,
      from: coverFrom,
      row: DesktopContextMenuRegion._rowAt(position),
      lifts: named != null && named.arts.length < 2,
      menu: (_, ref) => SongMenu(
        subject: named,
        flat: flat,
        groups: [
          for (final group in visible)
            [for (final action in group) action.live?.call(ref) ?? action],
        ],
      ),
    );
  }
  if (materialExpressiveEnabled(context)) {
    return _showExpressiveContextMenu(
      context,
      position,
      visible,
      aboveEnd: aboveEnd,
    );
  }
  var chosen = false;
  await navigator.push(
    _MaterialContextMenuRoute(
      position: position,
      groups: visible,
      themes: themes,
      barrierLabel: MaterialLocalizations.of(context).modalBarrierDismissLabel,
      onChosen: () => chosen = true,
    ),
  );
  // The menu pops first and runs the chosen row after that frame.
  await SchedulerBinding.instance.endOfFrame;
  return chosen;
}

/// Whether the rows' icons say anything: the values of one setting, such as
/// speeds, share one icon and go without it.
bool menuIconsDiffer(List<ContextMenuAction> actions) =>
    !actions.any((action) => action.checked) ||
    actions.any((action) => action.icon != actions.first.icon);

/// The expressive Material context menu: the M3E menu popup that More
/// buttons open (`AppMenuButton`), anchored at [position], so right-click
/// and More menus share one skin and one spring. It grows from the pointer
/// on the spatial spring, takes clicks from its first frame, focuses its
/// first enabled row, and handles the arrow keys, type-ahead and Escape;
/// Back closes it through the page route's local history. Reduced motion
/// keeps the instant [MenuAnchor] route.
Future<bool> _showExpressiveContextMenu(
  BuildContext context,
  Offset position,
  List<List<ContextMenuAction>> groups, {
  bool aboveEnd = false,
}) {
  final overlay = Overlay.of(context, rootOverlay: true);
  final overlayBox = overlay.context.findRenderObject();
  final point = overlayBox is RenderBox
      ? overlayBox.globalToLocal(position)
      : position;
  final themes = InheritedTheme.capture(from: context, to: overlay.context);
  final route = ModalRoute.of(context);
  final actions = groups.expand((group) => group).toList(growable: false);
  final icons = menuIconsDiffer(actions);
  final result = Completer<bool>();
  void finish(bool chosen) {
    if (!result.isCompleted) result.complete(chosen);
  }

  final wide = materialWideLayout(context);
  var index = 0;
  // One surface, as a menu is one object: a divider sets the groups apart.
  final children = <M3EMenuNode>[
    for (final (position, group) in groups.indexed) ...[
      if (position > 0) const M3EMenuDivider(),
      for (final action in group)
        if (action.checked)
          M3EMenuSelectable(
            label: action.label,
            value: index++,
            leading: icons ? AppIcon(action.icon, size: 20) : null,
            // A wide menu also marks the choice at the row's end, as a
            // phone picker does.
            trailing: wide ? AppIcon(action._endMark, size: 20) : null,
            trailingText: action.way?.name,
            selected: true,
            enabled: action.onSelected != null,
          )
        else
          M3EMenuEntry(
            label: action.label,
            value: index++,
            leading: icons ? AppIcon(action.icon, size: 20) : null,
            isDestructive: action.destructive,
            enabled: action.onSelected != null,
          ),
    ],
  ];
  final anchor = Rect.fromLTWH(point.dx, point.dy, 0, 0);
  // A point anchor gives the narrowest menu, which cuts longer labels.
  final fit = menuFittingLabels(context, [
    for (final action in actions)
      (label: action.label, leading: icons, end: action.way?.name),
  ], anchor);
  var width = fit.width;
  var fitted = fit.theme;
  final metrics =
      fitted ??
      M3ETheme.of(context).menuTheme.metricsFor(M3EMenuVariant.vertical);
  // The package's width for a point anchor when every label fits.
  final natural = 176.0.clamp(metrics.minWidth, metrics.maxWidth);
  // A wide menu's checked row has a trailing check in a slot of its own.
  if (wide && actions.any((action) => action.checked)) {
    width = (width ?? natural) + metrics.iconSize + metrics.iconGap;
    if (width > metrics.maxWidth) fitted = metrics.copyWith(maxWidth: width);
  }
  final menuTheme = wideMaterialMenuTheme(context, fitted);
  final opening = wide
      ? _pointerMenuOpening(
          point,
          overlayBox is RenderBox
              ? overlayBox.size
              : MediaQuery.sizeOf(context),
          Size(width ?? natural, _wideMenuHeight(menuTheme!, children)),
          menuTheme,
          Directionality.of(context),
          aboveEnd: aboveEnd,
          topRow: menuWindowButtonRow(context),
        )
      : (position: M3EMenuAnchorPosition.bottomStart, anchor: point);
  late final OverlayEntry entry;
  // Once dismissed, the closing menu lets clicks through to the page.
  var closing = false;
  void close() {
    if (closing) return;
    closing = true;
    entry.markNeedsBuild();
  }

  void remove() {
    entry.remove();
    entry.dispose();
    finish(false);
  }

  entry = OverlayEntry(
    builder: (context) {
      Widget popup = M3EMenuPopup<int>(
        anchor: opening.anchor & Size.zero,
        historyRoute: route,
        position: opening.position,
        preferredWidth: width,
        themeOverride: menuTheme,
        children: children,
        onSelected: (value) {
          close();
          if (value is! int) return finish(false);
          // As a menu item does, run the row once the popup has
          // started closing and the frame has settled focus.
          SchedulerBinding.instance.addPostFrameCallback((_) {
            FocusManager.instance.applyFocusChangesIfNeeded();
            actions[value].onSelected?.call();
            finish(true);
          });
        },
        onDismiss: () {
          close();
          finish(false);
        },
        // A wide menu leaves through its own fade before it is removed.
        onRemove: wide ? close : remove,
      );
      if (wide) {
        popup = WideMenuTransition(
          origin: point,
          closing: closing,
          onClosed: remove,
          child: popup,
        );
      }
      return IgnorePointer(
        ignoring: closing,
        child: themes.wrap(
          MaterialExpressiveScope(
            child: menuScrollbar(context, popup, theme: menuTheme),
          ),
        ),
      );
    },
  );
  overlay.insert(entry);
  return result.future;
}

/// The row a menu leaves to the app's own window buttons, which stay above
/// every menu.
double menuWindowButtonRow(BuildContext context) =>
    desktopOwnTitleBarFor(context) ? desktopTitleBarHeightFor(context) : 0;

/// Height of a row of a Material menu on a computer, sized for a pointer.
const double materialPointerMenuRowHeight = 36;

/// The Material menu on a tablet or a computer: the raised tier the phone's
/// menus take, an edge that shows over any background, and the tonal fill
/// of a checked row. A computer adds pointer-sized rows that touch, room for
/// the whole menu, and quick motion. [fitted] is a theme from
/// [menuFittingLabels]; a phone, Mornye and TV get it back unchanged.
M3EMenuTheme? wideMaterialMenuTheme(
  BuildContext context, [
  M3EMenuTheme? fitted,
]) {
  if (!materialWideLayout(context)) return fitted;
  final base =
      fitted ??
      M3ETheme.of(context).menuTheme.metricsFor(M3EMenuVariant.vertical);
  final tokens = context.tokens;
  final pointer = isDesktopPlatform;
  final edge = pointer ? tokens.gapSm : base.screenEdgePadding;
  return _WideMenuTheme(
    base.copyWith(
      containerRadius: tokens.radiusControl,
      containerBottomRadius: tokens.radiusControl,
      itemRadius: tokens.radiusCover,
      entryHeight: pointer ? materialPointerMenuRowHeight : null,
      // Touching rows leave no gap for the pointer to fall into.
      itemGap: pointer ? 0 : null,
      dividerVerticalPadding: tokens.gapXs,
      maxHeight: math.max(
        base.maxHeight,
        MediaQuery.sizeOf(context).height -
            2 * edge -
            menuWindowButtonRow(context),
      ),
      screenEdgePadding: edge,
      // The package's own opening stretches the text; WideMenuTransition
      // moves the menu instead.
      openInstantly: true,
    ),
    edge: Theme.of(context).colorScheme.outlineVariant,
  );
}

/// The entrance and exit of a menu popup that wears [wideMaterialMenuTheme]:
/// it grows evenly out of [origin], the overlay point it hangs from, as it
/// fades in, so its text never stretches. Once [closing], it fades out
/// quickly and then calls [onClosed]. [child] fills the overlay.
class WideMenuTransition extends StatefulWidget {
  const WideMenuTransition({
    super.key,
    required this.origin,
    required this.closing,
    required this.onClosed,
    required this.child,
  });

  final Offset origin;
  final bool closing;
  final VoidCallback onClosed;
  final Widget child;

  @override
  State<WideMenuTransition> createState() => _WideMenuTransitionState();
}

class _WideMenuTransitionState extends State<WideMenuTransition>
    with SingleTickerProviderStateMixin {
  static const _still = AppMotionSpec(Duration.zero, Curves.linear);

  /// How small the menu starts, as a share of its size.
  static const _startScale = 0.9;

  late final AnimationController _controller = AnimationController(vsync: this);
  AppMotionSpec _grow = _still;
  AppMotionSpec _fade = _still;
  double _closedScale = 1;
  double _closedOpacity = 1;
  double _closedFrom = 1;
  bool _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    // A pointer menu takes the fast spatial spring, a touch one the default.
    _grow = isDesktopPlatform
        ? AppMotion.spatialFast(context, _still)
        : AppMotion.spatial(context, _still);
    _fade = AppMotion.effectsFast(context, _still);
    _controller
      ..duration = _grow.duration
      ..reverseDuration = _grow.duration == Duration.zero
          ? Duration.zero
          : MotionPace.duration(const Duration(milliseconds: 100));
    _controller.forward();
    if (widget.closing) _close();
  }

  @override
  void didUpdateWidget(WideMenuTransition oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.closing && !oldWidget.closing) _close();
  }

  void _close() {
    _closedFrom = _controller.value;
    _closedScale = _scale(_closedFrom);
    _closedOpacity = _opacity(_closedFrom);
    _controller.reverse().then((_) {
      if (mounted) widget.onClosed();
    });
  }

  double _scale(double t) =>
      _startScale + (1 - _startScale) * _grow.curve.transform(t);

  double _opacity(double t) {
    final share = _grow.duration == Duration.zero
        ? 1.0
        : (_fade.duration.inMicroseconds / _grow.duration.inMicroseconds).clamp(
            0.0,
            1.0,
          );
    return share == 0 ? 1 : _fade.curve.transform((t / share).clamp(0.0, 1.0));
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: _controller,
    builder: (context, child) {
      final t = _controller.value;
      final double opacity;
      final double scale;
      if (widget.closing) {
        // Leaving is a fade alone, fastest at the end, from where it stood.
        opacity = _closedFrom <= 0
            ? 0
            : _closedOpacity *
                  (1 -
                      Easing.standardAccelerate.transform(
                        (1 - t / _closedFrom).clamp(0.0, 1.0),
                      ));
        scale = _closedScale;
      } else {
        opacity = _opacity(t);
        scale = _scale(t);
      }
      return Opacity(
        opacity: opacity.clamp(0.0, 1.0),
        child: Transform.scale(
          scale: scale,
          alignment: Alignment.topLeft,
          origin: widget.origin,
          child: child,
        ),
      );
    },
    child: widget.child,
  );
}

/// Where a menu of [size] opened at [point] hangs, as a computer's own menus
/// do: below the pointer, above it when only that fits, else moved up until
/// its foot meets the window's edge. It hangs from its trailing corner when
/// it would run past the window's trailing edge, or always with [aboveEnd],
/// which puts it above whenever that fits.
({M3EMenuAnchorPosition position, Offset anchor}) _pointerMenuOpening(
  Offset point,
  Size window,
  Size size,
  M3EMenuTheme theme,
  TextDirection direction, {
  bool aboveEnd = false,
  double topRow = 0,
}) {
  final edge = theme.screenEdgePadding;
  final top = topRow + edge;
  final gap = theme.anchorOffset;
  final fromEnd =
      aboveEnd ||
      (direction == TextDirection.rtl
          ? point.dx - size.width < edge
          : point.dx + size.width > window.width - edge);
  var y = point.dy;
  var above = false;
  if (aboveEnd || point.dy + gap + size.height > window.height - edge) {
    if (point.dy - gap - size.height >= top) {
      above = true;
    } else {
      y = math.max(top - gap, window.height - edge - gap - size.height);
    }
  }
  final position = switch ((above, fromEnd)) {
    (true, true) => M3EMenuAnchorPosition.topEnd,
    (true, false) => M3EMenuAnchorPosition.topStart,
    (false, true) => M3EMenuAnchorPosition.bottomEnd,
    (false, false) => M3EMenuAnchorPosition.bottomStart,
  };
  return (position: position, anchor: Offset(point.dx, y));
}

/// The height the popup lays [children] out at with [theme]: rows,
/// dividers, gaps, the surface's padding and the room for its shadow.
double _wideMenuHeight(M3EMenuTheme theme, List<M3EMenuNode> children) {
  final dividers = children.whereType<M3EMenuDivider>().length;
  final rows = children.length - dividers;
  return 2 * (theme.elevation * 2 + theme.verticalPadding) +
      rows * theme.entryHeight +
      dividers * (2 * theme.dividerVerticalPadding + theme.dividerThickness) +
      math.max(0, children.length - 1) * theme.itemGap;
}

/// The wide Material menu skin: an [edge] around the surface, the raised
/// tier for its fill and the tonal selected container for a checked row.
/// Build it last, as `copyWith` returns the plain theme.
class _WideMenuTheme extends M3EMenuTheme {
  _WideMenuTheme(M3EMenuTheme base, {required this.edge})
    : super(
        minWidth: base.minWidth,
        maxWidth: base.maxWidth,
        maxHeight: base.maxHeight,
        verticalPadding: base.verticalPadding,
        contentHorizontalPadding: base.contentHorizontalPadding,
        anchorOffset: base.anchorOffset,
        entryHeight: base.entryHeight,
        entryHorizontalPadding: base.entryHorizontalPadding,
        entryVerticalPadding: base.entryVerticalPadding,
        iconSize: base.iconSize,
        iconGap: base.iconGap,
        groupSpacing: base.groupSpacing,
        sectionGap: base.sectionGap,
        groupLabelHorizontalPadding: base.groupLabelHorizontalPadding,
        groupLabelVerticalPadding: base.groupLabelVerticalPadding,
        groupLabelHeight: base.groupLabelHeight,
        elevation: base.elevation,
        disabledOpacity: base.disabledOpacity,
        scrimAlpha: base.scrimAlpha,
        screenEdgePadding: base.screenEdgePadding,
        containerRadius: base.containerRadius,
        containerBottomRadius: base.containerBottomRadius,
        itemRadius: base.itemRadius,
        stateLayerInset: base.stateLayerInset,
        focusIndicatorWidth: base.focusIndicatorWidth,
        focusIndicatorOffset: base.focusIndicatorOffset,
        focusIndicatorColor: base.focusIndicatorColor,
        backgroundColor: base.backgroundColor,
        openMotion: base.openMotion,
        closeMotion: base.closeMotion,
        openInstantly: base.openInstantly,
        itemGap: base.itemGap,
        dividerThickness: base.dividerThickness,
        dividerVerticalPadding: base.dividerVerticalPadding,
      );

  final Color edge;

  @override
  ShapeBorder get containerShape => RoundedRectangleBorder(
    borderRadius: borderRadius,
    side: BorderSide(color: edge),
  );

  @override
  M3EMenuColors colors(
    M3EColorScheme scheme, [
    M3EMenuColorStyle style = M3EMenuColorStyle.standard,
  ]) {
    final colors = super.colors(scheme, style);
    if (style != M3EMenuColorStyle.standard) return colors;
    return M3EMenuColors(
      container: backgroundColor ?? scheme.surfaceContainerHigh,
      content: colors.content,
      iconContent: colors.iconContent,
      supportingContent: colors.supportingContent,
      selectedContainer: scheme.secondaryContainer,
      selectedContent: scheme.onSecondaryContainer,
      stateLayer: colors.stateLayer,
      divider: colors.divider,
    );
  }
}

/// The center of [context]'s render box, where keyboard-opened menus appear.
Offset? contextMenuOriginOf(BuildContext context) {
  final box = context.findRenderObject();
  if (box is! RenderBox || !box.attached || !box.hasSize) return null;
  return box.localToGlobal(box.size.center(Offset.zero));
}

/// The bottom-left corner of [context]'s render box, where a menu opened
/// from a button appears.
Offset? contextMenuPositionBelow(BuildContext context) {
  final box = context.findRenderObject();
  if (box is! RenderBox || !box.attached || !box.hasSize) return null;
  return box.localToGlobal(box.size.bottomLeft(Offset.zero));
}

/// Opens [onContextMenu] on desktop on a right-click, a Control-click on
/// macOS, or Shift+F10 and the Menu key while the item or its
/// [DesktopListScope] has focus. Phones and tablets get [child] unchanged;
/// their long press keeps the same actions, or opens this menu with [touch].
class DesktopContextMenuRegion extends StatefulWidget {
  const DesktopContextMenuRegion({
    super.key,
    required this.onContextMenu,
    required this.child,
    this.touch = false,
  });

  /// Opens the item's menu at a global position. Null turns the region off.
  final ValueChanged<Offset>? onContextMenu;

  /// Whether a long press opens the menu on phones and tablets, for items
  /// with no long press of their own.
  final bool touch;
  final Widget child;

  static (WeakReference<BuildContext>, Offset)? _asked;

  /// Opens the menu of [row] at [position]. The page that builds the menu
  /// often knows only the position: [showContextMenu] takes the cover from
  /// the row remembered here.
  static void open(
    BuildContext row,
    Offset position,
    ValueChanged<Offset>? onContextMenu,
  ) {
    _asked = (WeakReference(row), position);
    onContextMenu?.call(position);
  }

  /// The row whose menu was asked for at [position].
  static BuildContext? _rowAt(Offset position) {
    final asked = _asked;
    if (asked == null || asked.$2 != position) return null;
    final row = asked.$1.target;
    return row != null && row.mounted ? row : null;
  }

  @override
  State<DesktopContextMenuRegion> createState() =>
      _DesktopContextMenuRegionState();
}

class _DesktopContextMenuRegionState extends State<DesktopContextMenuRegion>
    implements DesktopContextMenuTarget {
  @override
  void openContextMenuFromKeyboard() {
    final origin = contextMenuOriginOf(context);
    if (origin != null) _open(origin);
  }

  void _open(Offset position) =>
      DesktopContextMenuRegion.open(context, position, widget.onContextMenu);

  /// The press a region nearer the pointer already opened a menu for.
  static int? _openedFor;

  void _handlePointerDown(PointerDownEvent event) {
    DesktopListScope.markCurrent(context, this);
    final controlClick =
        defaultTargetPlatform == TargetPlatform.macOS &&
        event.buttons == kPrimaryButton &&
        HardwareKeyboard.instance.isControlPressed;
    if (controlClick) {
      // The release must not click the row as well.
      GestureBinding.instance.cancelPointer(event.pointer);
      _open(event.position);
    }
    // As in the reference app, a Mornye menu opens on the right press
    // itself, from the innermost region under it.
    if (context.isMornye &&
        event.kind == PointerDeviceKind.mouse &&
        event.buttons == kSecondaryButton &&
        _openedFor != event.pointer) {
      _openedFor = event.pointer;
      _open(event.position);
    }
  }

  @override
  Widget build(BuildContext context) {
    final active = widget.onContextMenu != null;
    if ((!isDesktopPlatform && !isAndroidTv) || !active) {
      if (!widget.touch || !active) return widget.child;
      return GestureDetector(
        onLongPressStart: (details) {
          HapticFeedback.mediumImpact();
          _open(details.globalPosition);
        },
        child: widget.child,
      );
    }
    return Focus(
      canRequestFocus: false,
      skipTraversal: true,
      onKeyEvent: (_, event) {
        if (!isContextMenuKey(event)) return KeyEventResult.ignored;
        openContextMenuFromKeyboard();
        return KeyEventResult.handled;
      },
      child: Listener(
        onPointerDown: _handlePointerDown,
        child: GestureDetector(
          onSecondaryTapUp: context.isMornye
              ? null
              : (details) => _open(details.globalPosition),
          child: widget.child,
        ),
      ),
    );
  }
}

/// A full-window route that hosts a [MenuAnchor] opened at a point, so a
/// menu can open from any item without an anchor of its own.
class _MaterialContextMenuRoute extends PopupRoute<void> {
  _MaterialContextMenuRoute({
    required this.position,
    required this.groups,
    required this.themes,
    required this.barrierLabel,
    required this.onChosen,
  });

  final Offset position;
  final List<List<ContextMenuAction>> groups;
  final CapturedThemes themes;
  final VoidCallback onChosen;

  @override
  final String barrierLabel;

  @override
  Color? get barrierColor => null;

  // The menu closes itself on an outside tap and then pops this route.
  @override
  bool get barrierDismissible => false;

  @override
  Duration get transitionDuration => Duration.zero;

  @override
  Widget buildPage(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
  ) => themes.wrap(
    _MaterialContextMenu(
      position: position,
      groups: groups,
      onChosen: onChosen,
    ),
  );
}

class _MaterialContextMenu extends StatefulWidget {
  const _MaterialContextMenu({
    required this.position,
    required this.groups,
    required this.onChosen,
  });

  final Offset position;
  final List<List<ContextMenuAction>> groups;
  final VoidCallback onChosen;

  @override
  State<_MaterialContextMenu> createState() => _MaterialContextMenuState();
}

class _MaterialContextMenuState extends State<_MaterialContextMenu> {
  final _controller = MenuController();
  ModalRoute<Object?>? _route;
  bool _closed = false;

  @override
  void initState() {
    super.initState();
    SchedulerBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final box = context.findRenderObject();
      final local = box is RenderBox
          ? box.globalToLocal(widget.position)
          : widget.position;
      _controller.open(position: local);
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _route = ModalRoute.of(context);
  }

  /// The menu closed itself (a choice, Escape or an outside click); remove
  /// the host route unless something else already popped it.
  void _handleClose() {
    if (_closed) return;
    _closed = true;
    final route = _route;
    if (route == null || !route.isActive) return;
    final navigator = route.navigator;
    if (route.isCurrent) {
      navigator?.pop();
    } else {
      navigator?.removeRoute(route);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    // A tablet or a computer wears the expressive menu's wide skin: the
    // raised tier, an edge, the tonal checked row and pointer-sized rows.
    final wide = materialWideLayout(context);
    final rowSize = Size(
      180,
      wide && isDesktopPlatform ? materialPointerMenuRowHeight : 40,
    );
    final density = wide ? VisualDensity.standard : null;
    // The container, its radius and the item shape come from the app theme's
    // menu skin, shared with popup menus; rows keep the pointer density.
    final itemStyle = MenuItemButton.styleFrom(
      minimumSize: rowSize,
      padding: const EdgeInsets.symmetric(horizontal: 12),
      visualDensity: density,
    );
    // A checked row takes the selected item fill of the menu, as in
    // M3EMenuPopup, and keeps its check.
    final selected = wide
        ? colorScheme.secondaryContainer
        : colorScheme.tertiaryContainer;
    final onSelected = wide
        ? colorScheme.onSecondaryContainer
        : colorScheme.onTertiaryContainer;
    final checkedStyle = MenuItemButton.styleFrom(
      minimumSize: rowSize,
      padding: const EdgeInsets.symmetric(horizontal: 12),
      visualDensity: density,
      backgroundColor: selected,
      foregroundColor: onSelected,
      iconColor: onSelected,
      overlayColor: onSelected,
    );
    final menuStyle = wide
        ? MenuStyle(
            backgroundColor: WidgetStatePropertyAll(
              colorScheme.surfaceContainerHigh,
            ),
            side: WidgetStatePropertyAll(
              BorderSide(color: colorScheme.outlineVariant),
            ),
            visualDensity: VisualDensity.standard,
          )
        : null;
    // Focus the first enabled row so arrow keys and Escape work at once.
    final firstEnabled = widget.groups
        .expand((group) => group)
        .where((action) => action.onSelected != null)
        .firstOrNull;
    return MenuAnchor(
      controller: _controller,
      onClose: _handleClose,
      style: menuStyle,
      menuChildren: [
        for (var i = 0; i < widget.groups.length; i++) ...[
          if (i > 0) const Divider(height: 9, indent: 12, endIndent: 12),
          for (final action in widget.groups[i])
            MenuItemButton(
              autofocus: identical(action, firstEnabled),
              style: action.checked ? checkedStyle : itemStyle,
              leadingIcon: AppIcon(
                action.icon,
                size: 20,
                color: action.destructive ? colorScheme.error : null,
              ),
              trailingIcon: action.checked
                  ? Row(
                      mainAxisSize: MainAxisSize.min,
                      spacing: 8,
                      children: [
                        if (action.way?.name case final name?) Text(name),
                        AppIcon(action._endMark, size: 20),
                      ],
                    )
                  : null,
              onPressed: action.onSelected == null
                  ? null
                  : () {
                      widget.onChosen();
                      action.onSelected!();
                    },
              child: Text(
                action.label,
                style: action.destructive
                    ? TextStyle(color: colorScheme.error)
                    : null,
              ),
            ),
        ],
      ],
      child: const SizedBox.expand(),
    );
  }
}
