import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:material_3_expressive/material_3_expressive.dart';
import 'package:mornye/theme/app_motion.dart';
import 'package:mornye/theme/material_expressive.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/widgets/action_menu_sheet.dart';
import 'package:mornye/widgets/app_icon.dart';
import 'package:mornye/widgets/app_icon_button.dart';
import 'package:mornye/widgets/desktop/compact_menu.dart' show CompactMenuPress;
import 'package:mornye/widgets/desktop/context_menu.dart'
    show WideMenuTransition, wideMaterialMenuTheme;
import 'package:mornye/widgets/mornye_context_menu.dart';
import 'package:mornye/widgets/settings_group.dart'
    show materialPhoneLayout, materialWideLayout;
import 'package:mornye/widgets/song_menu/menu_kind.dart';
import 'package:mornye/widgets/song_menu/song_menu_sheet.dart';

/// One row of an [AppMenuButton].
class AppMenuItem<T extends Object> {
  const AppMenuItem({
    required this.value,
    required this.label,
    this.subtitle,
    this.leading,
    this.selected,
    this.destructive = false,
    this.kind,
  });

  final T value;
  final String label;

  /// A state under the label, in the menus of [showAppMenuPopup].
  final String? subtitle;
  final Widget? leading;

  /// Non-null for single-select menus: the row shows a check when true.
  final bool? selected;
  final bool destructive;

  /// Its place on a phone's menu that has a subject. A hosted one stays in
  /// the sheet of any phone's menu with what it asks.
  final MenuKind? kind;
}

/// Overflow and picker menus. A Material phone opens the rows as a bottom
/// sheet; a tablet or a computer opens the M3E menu from an icon button, and
/// Mornye and reduced motion there keep the popup menu.
class AppMenuButton<T extends Object> extends StatelessWidget {
  const AppMenuButton({
    super.key,
    required this.icon,
    required this.items,
    required this.onSelected,
    this.tooltip,
    this.offset = Offset.zero,
    this.alignStart = false,
    this.fieldPicker = false,
  });

  final Widget icon;
  final List<AppMenuItem<T>> items;

  /// Runs once the menu has closed; for an item of a hosted [MenuKind], with
  /// it open. That one returns its work, whose end closes the menu.
  final ValueChanged<T> onSelected;
  final String? tooltip;

  /// A value picked inside a text field keeps its menu at the field on a
  /// phone too, where a sheet would take the keyboard away.
  final bool fieldPicker;

  /// Popup offset; the M3E menu places itself below the anchor.
  final Offset offset;

  /// Opens the M3E menu from the anchor's start edge, for anchors near the
  /// leading side; overflow buttons at the trailing edge open from the end.
  final bool alignStart;

  @override
  Widget build(BuildContext context) {
    if (context.isMornye) {
      return Builder(
        builder: (buttonContext) => CompactMenuPress(
          builder: (context, onPressed) =>
              AppIconButton(icon: icon, tooltip: tooltip, onPressed: onPressed),
          onOpen: items.isEmpty
              ? null
              : () async {
                  final picked = await showMornyeContextMenu<T>(
                    context: buttonContext,
                    builder: (menuContext) => MornyeContextMenu(
                      dense: true,
                      groups: [
                        [
                          for (final item in items)
                            MornyeMenuAction(
                              icon: switch (item.leading) {
                                Icon(:final icon?) => icon,
                                AppIcon(:final icon?) => icon,
                                _ => null,
                              },
                              label: item.label,
                              selected: item.selected == true,
                              destructive: item.destructive,
                              onPressed: () =>
                                  Navigator.of(menuContext).pop(item.value),
                            ),
                        ],
                      ],
                    ),
                  );
                  if (picked != null) onSelected(picked);
                },
        ),
      );
    }
    if (!fieldPicker && materialPhoneLayout(context)) {
      return Builder(
        builder: (button) => AppIconButton(
          icon: icon,
          tooltip: tooltip,
          onPressed: items.isEmpty
              ? null
              : () async {
                  final picked = await showAppMenuSheet<T>(
                    button,
                    items: items,
                    onHosted: onSelected,
                  );
                  if (picked != null) onSelected(picked);
                },
        ),
      );
    }
    if (materialExpressiveEnabled(context)) {
      return MaterialExpressiveScope(child: _ExpressiveMenuAnchor<T>(this));
    }
    final colorScheme = Theme.of(context).colorScheme;
    return PopupMenuButton<T>(
      icon: symbolIconWidget(icon),
      tooltip: tooltip,
      offset: offset,
      popUpAnimationStyle: AppMotion.surfaceEntrance(context),
      onSelected: onSelected,
      itemBuilder: (context) => [
        for (final item in items)
          PopupMenuItem<T>(
            value: item.value,
            child: Row(
              children: [
                if (item.leading != null) ...[
                  IconTheme.merge(
                    data: IconThemeData(
                      size: 20,
                      color: item.destructive
                          ? colorScheme.error
                          : item.selected == true
                          ? colorScheme.primary
                          : colorScheme.onSurfaceVariant,
                    ),
                    child: symbolIconWidget(item.leading!),
                  ),
                  const SizedBox(width: 12),
                ],
                Expanded(
                  child: Text(
                    item.label,
                    style: TextStyle(
                      color: item.destructive ? colorScheme.error : null,
                      fontWeight: item.selected == true
                          ? FontWeight.w600
                          : null,
                    ),
                  ),
                ),
                if (item.selected == true)
                  AppIcon.adaptive(
                    Icons.check,
                    size: 18,
                    color: colorScheme.primary,
                  ),
              ],
            ),
          ),
      ],
    );
  }
}

/// Icon button that opens the M3E menu popup, one popup at a time.
///
/// [M3EMenu] measures its anchor against the nearest overlay but inserts the
/// popup into the root one; beside the navigation rail those differ by the
/// rail width, so the anchor is measured against the root overlay here.
class _ExpressiveMenuAnchor<T extends Object> extends StatefulWidget {
  const _ExpressiveMenuAnchor(this.menu);

  final AppMenuButton<T> menu;

  @override
  State<_ExpressiveMenuAnchor<T>> createState() =>
      _ExpressiveMenuAnchorState<T>();
}

class _ExpressiveMenuAnchorState<T extends Object>
    extends State<_ExpressiveMenuAnchor<T>> {
  OverlayEntry? _entry;

  @override
  void dispose() {
    _removeMenu();
    super.dispose();
  }

  void _removeMenu() {
    final entry = _entry;
    _entry = null;
    entry?.remove();
    entry?.dispose();
  }

  void _openMenu() {
    if (_entry != null || widget.menu.items.isEmpty) return;
    final overlay = Overlay.of(context, rootOverlay: true);
    final anchorBox = context.findRenderObject();
    final overlayBox = overlay.context.findRenderObject();
    if (anchorBox is! RenderBox ||
        !anchorBox.attached ||
        !anchorBox.hasSize ||
        overlayBox is! RenderBox) {
      return;
    }
    final anchor = MatrixUtils.transformRect(
      anchorBox.getTransformTo(overlayBox),
      Offset.zero & anchorBox.size,
    );
    final menu = widget.menu;
    T? selectedValue;
    for (final item in menu.items) {
      if (item.selected == true) selectedValue = item.value;
    }
    final themes = InheritedTheme.capture(from: context, to: overlay.context);
    final position = menu.alignStart
        ? M3EMenuAnchorPosition.bottomStart
        : M3EMenuAnchorPosition.bottomEnd;
    // A tablet's or computer's menu grows out of the anchor and fades out
    // before it goes, as the right-click menu does.
    final wide = materialWideLayout(context);
    final origin = _menuOrigin(anchor, position, Directionality.of(context));
    var closing = false;
    final fit = menuFittingLabels(context, [
      for (final item in menu.items)
        (label: item.label, leading: item.leading != null, end: null),
    ], anchor);
    final popupTheme = appMenuPopupTheme(context, fit.theme);
    final popup = M3EMenuPopup<T>(
      anchor: anchor,
      historyRoute: ModalRoute.of(context),
      position: position,
      selectedValue: selectedValue,
      preferredWidth: fit.width,
      themeOverride: popupTheme,
      children: [
        for (final item in menu.items)
          if (item.selected != null)
            M3EMenuSelectable(
              label: item.label,
              value: item.value,
              leading: item.leading,
              selected: item.selected!,
            )
          else
            M3EMenuEntry(
              label: item.label,
              value: item.value,
              leading: item.leading,
              isDestructive: item.destructive,
            ),
      ],
      onSelected: (value) {
        if (mounted && value is T) menu.onSelected(value);
      },
      onDismiss: () {},
      onRemove: wide
          ? () {
              if (closing) return;
              closing = true;
              _entry?.markNeedsBuild();
            }
          : _removeMenu,
    );
    _entry = OverlayEntry(
      builder: (context) => _menuOverlay(
        context,
        themes: themes,
        popup: wide
            ? WideMenuTransition(
                origin: origin,
                closing: closing,
                onClosed: _removeMenu,
                child: popup,
              )
            : popup,
        theme: popupTheme,
        closing: closing,
      ),
    );
    overlay.insert(_entry!);
  }

  @override
  Widget build(BuildContext context) => AppIconButton(
    icon: widget.menu.icon,
    tooltip: widget.menu.tooltip,
    onPressed: _openMenu,
  );
}

/// The overlay point a menu opening at [position] hangs from on [anchor].
Offset _menuOrigin(
  Rect anchor,
  M3EMenuAnchorPosition position,
  TextDirection direction,
) {
  final (above, start) = switch (position) {
    M3EMenuAnchorPosition.topStart => (true, true),
    M3EMenuAnchorPosition.topEnd => (true, false),
    M3EMenuAnchorPosition.bottomStart => (false, true),
    _ => (false, false),
  };
  final left = start == (direction == TextDirection.ltr);
  return Offset(
    left ? anchor.left : anchor.right,
    above ? anchor.top : anchor.bottom,
  );
}

/// A menu popup in its overlay, in the themes of the page that opened it.
/// A closing menu lets clicks through to the page.
Widget _menuOverlay(
  BuildContext context, {
  required CapturedThemes themes,
  required Widget popup,
  required M3EMenuTheme? theme,
  required bool closing,
}) => IgnorePointer(
  ignoring: closing,
  child: themes.wrap(
    MaterialExpressiveScope(child: menuScrollbar(context, popup, theme: theme)),
  ),
);

/// The expressive popup's theme on the raised neutral tier the reduced-motion
/// menus use; the package fills it with `surfaceContainerLow`, which barely
/// lifts off a neutral dark page. A tablet or computer takes the wide menu,
/// one family with the right-click menu. [fitted] is a theme from
/// [menuFittingLabels]; Mornye and TV keep it.
M3EMenuTheme? appMenuPopupTheme(BuildContext context, [M3EMenuTheme? fitted]) {
  if (materialWideLayout(context)) {
    return wideMaterialMenuTheme(context, fitted);
  }
  if (!materialPhoneLayout(context)) return fitted;
  return (fitted ??
          M3ETheme.of(context).menuTheme.metricsFor(M3EMenuVariant.vertical))
      .copyWith(
        backgroundColor: Theme.of(context).colorScheme.surfaceContainerHigh,
      );
}

/// The popup draws no scrollbar of its own, so a computer's stays shown
/// while a menu is longer than its box: a thin one inside the menu's card.
Widget menuScrollbar(
  BuildContext context,
  Widget popup, {
  M3EMenuTheme? theme,
}) {
  final metrics =
      theme ??
      M3ETheme.of(context).menuTheme.metricsFor(M3EMenuVariant.vertical);
  // The popup pads its list by twice the elevation for the shadow.
  final shadow = metrics.elevation * 2;
  return ScrollbarTheme(
    data: ScrollbarTheme.of(context).copyWith(
      thumbVisibility: const WidgetStatePropertyAll(true),
      // Thinner than a page's, clear of a row's label and highlight.
      thickness: WidgetStateProperty.resolveWith(
        (states) =>
            states.contains(WidgetState.hovered) ||
                states.contains(WidgetState.dragged)
            ? 8
            : 6,
      ),
      crossAxisMargin: shadow + 3,
      // Along the card's straight edge, between its corners.
      mainAxisMargin: shadow + metrics.containerRadius,
    ),
    child: popup,
  );
}

/// A width that fits the longest label, and a theme with a raised cap when
/// that width passes the default 280dp; both null when the width the menu
/// takes from [anchor] already fits. Never wider than the screen. Each of
/// [rows] is a label and whether an icon leads it.
({double? width, M3EMenuTheme? theme}) menuFittingLabels(
  BuildContext context,
  Iterable<({String label, bool leading, String? end})> rows,
  Rect anchor,
) {
  final m3e = M3ETheme.of(context);
  final theme = m3e.menuTheme.metricsFor(M3EMenuVariant.vertical);
  final style = m3e.typeScale.labelLarge;
  final scaler = MediaQuery.textScalerOf(context);
  final direction = Directionality.of(context);
  double measured(String text) {
    final painter = TextPainter(
      text: TextSpan(text: text, style: style),
      textDirection: direction,
      textScaler: scaler,
      maxLines: 1,
    )..layout();
    final width = painter.width;
    painter.dispose();
    return width;
  }

  var widest = 0.0;
  for (final row in rows) {
    final leading = row.leading ? theme.iconSize + theme.iconGap : 0.0;
    final end = row.end;
    final width =
        measured(row.label) +
        leading +
        (end == null ? 0 : 3 * theme.iconGap + measured(end)) +
        2 *
            (theme.contentHorizontalPadding +
                theme.entryHorizontalPadding +
                theme.stateLayerInset +
                // The popup pads its list by twice the elevation for the
                // shadow.
                theme.elevation * 2) +
        // Rounding slack, so a label that just fits is not cut.
        4;
    if (width > widest) widest = width;
  }
  // The package's own choice: the anchor plus 176dp, within its caps.
  final natural = (anchor.width + 176).clamp(theme.minWidth, theme.maxWidth);
  if (widest <= natural) return (width: null, theme: null);
  final screen = MediaQuery.sizeOf(context).width - 2 * theme.screenEdgePadding;
  final width = widest.clamp(natural, screen).toDouble();
  return (
    width: width,
    theme: width > theme.maxWidth ? theme.copyWith(maxWidth: width) : null,
  );
}

/// Opens a Material 3 Expressive menu popup anchored to [context]'s render
/// box, falling back to [showMenu] when expressive motion is off. A Material
/// phone opens [items] as a bottom sheet instead, and with a [subject] they
/// are the menu of it at every size.
Future<T?> showAppMenuPopup<T extends Object>({
  required BuildContext context,
  required List<AppMenuItem<T>> items,
  bool preferAbove = false,
  bool alignStart = false,
  Rect? fallbackAnchor,
  MenuSubject? subject,
}) {
  if (items.isEmpty) return Future<T?>.value();
  if (materialPhoneLayout(context) ||
      subject != null && materialWideLayout(context)) {
    return showAppMenuSheet<T>(
      context,
      items: items,
      subject: subject,
      preferAbove: preferAbove,
      anchor: fallbackAnchor,
    );
  }
  if (!materialExpressiveEnabled(context)) {
    final colorScheme = Theme.of(context).colorScheme;
    final box = context.findRenderObject();
    // Measured in the menu's overlay, which Interface size scales.
    final overlay =
        Navigator.of(context).overlay!.context.findRenderObject()! as RenderBox;
    final anchor = fallbackAnchor != null
        ? overlay.globalToLocal(fallbackAnchor.topLeft) & fallbackAnchor.size
        : box is RenderBox && box.attached && box.hasSize
        ? box.localToGlobal(Offset.zero, ancestor: overlay) & box.size
        : Rect.zero;
    return showMenu<T>(
      context: context,
      position: RelativeRect.fromRect(anchor, Offset.zero & overlay.size),
      popUpAnimationStyle: AppMotion.surfaceEntrance(context),
      items: [
        for (final item in items)
          PopupMenuItem<T>(
            value: item.value,
            child: Row(
              children: [
                if (item.leading != null) ...[
                  IconTheme.merge(
                    data: IconThemeData(
                      size: 20,
                      color: item.destructive
                          ? colorScheme.error
                          : item.selected == true
                          ? colorScheme.primary
                          : colorScheme.onSurfaceVariant,
                    ),
                    child: symbolIconWidget(item.leading!),
                  ),
                  const SizedBox(width: 12),
                ],
                Flexible(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        item.label,
                        style: TextStyle(
                          color: item.destructive ? colorScheme.error : null,
                          fontWeight: item.selected == true
                              ? FontWeight.w600
                              : null,
                        ),
                      ),
                      if (item.subtitle case final subtitle?)
                        Text(
                          subtitle,
                          style: Theme.of(context).textTheme.bodySmall
                              ?.copyWith(color: colorScheme.onSurfaceVariant),
                        ),
                    ],
                  ),
                ),
                if (item.selected == true) ...[
                  const SizedBox(width: 12),
                  AppIcon.adaptive(
                    Icons.check,
                    size: 18,
                    color: colorScheme.primary,
                  ),
                ],
              ],
            ),
          ),
      ],
    );
  }
  final overlay = Overlay.of(context, rootOverlay: true);
  final anchorBox = context.findRenderObject();
  final overlayBox = overlay.context.findRenderObject();
  final anchor =
      anchorBox is RenderBox &&
          anchorBox.attached &&
          anchorBox.hasSize &&
          overlayBox is RenderBox
      ? MatrixUtils.transformRect(
          anchorBox.getTransformTo(overlayBox),
          Offset.zero & anchorBox.size,
        )
      : fallbackAnchor != null && overlayBox is RenderBox
      ? overlayBox.globalToLocal(fallbackAnchor.topLeft) & fallbackAnchor.size
      : Rect.zero;
  T? selectedValue;
  for (final item in items) {
    if (item.selected == true) selectedValue = item.value;
  }
  final themes = InheritedTheme.capture(from: context, to: overlay.context);
  final result = Completer<T?>();
  void finish(T? value) {
    if (!result.isCompleted) result.complete(value);
  }

  late final OverlayEntry entry;
  var removed = false;
  void remove() {
    if (removed) return;
    removed = true;
    entry.remove();
    entry.dispose();
    finish(null);
  }

  // A tablet's or computer's menu fades out before it goes.
  final wide = materialWideLayout(context);
  var closing = false;
  void close() {
    if (closing || removed) return;
    closing = true;
    entry.markNeedsBuild();
  }

  final popupPosition = switch ((preferAbove, alignStart)) {
    (true, true) => M3EMenuAnchorPosition.topStart,
    (true, false) => M3EMenuAnchorPosition.topEnd,
    (false, true) => M3EMenuAnchorPosition.bottomStart,
    (false, false) => M3EMenuAnchorPosition.bottomEnd,
  };
  final fit = menuFittingLabels(context, [
    for (final item in items) ...[
      (label: item.label, leading: item.leading != null, end: null),
      if (item.subtitle case final subtitle?)
        (label: subtitle, leading: item.leading != null, end: null),
    ],
  ], anchor);
  final popupTheme = appMenuPopupTheme(context, fit.theme);
  final popup = M3EMenuPopup<T>(
    anchor: anchor,
    historyRoute: ModalRoute.of(context),
    position: popupPosition,
    selectedValue: selectedValue,
    preferredWidth: fit.width,
    themeOverride: popupTheme,
    children: [
      for (final item in items)
        if (item.selected != null)
          M3EMenuSelectable(
            label: item.label,
            value: item.value,
            leading: item.leading,
            selected: item.selected!,
          )
        else
          M3EMenuEntry(
            label: item.label,
            value: item.value,
            // A row is as low as its text, which needs room around two lines.
            leading: item.subtitle == null
                ? item.leading
                : SizedBox(
                    height: 48,
                    child: Center(widthFactor: 1, child: item.leading),
                  ),
            supportingText: item.subtitle,
            isDestructive: item.destructive,
          ),
    ],
    onSelected: (value) => finish(value is T ? value : null),
    onDismiss: () => finish(null),
    onRemove: wide ? close : remove,
  );
  final origin = _menuOrigin(anchor, popupPosition, Directionality.of(context));
  entry = OverlayEntry(
    builder: (context) => _menuOverlay(
      context,
      themes: themes,
      popup: wide
          ? WideMenuTransition(
              origin: origin,
              closing: closing,
              onClosed: remove,
              child: popup,
            )
          : popup,
      theme: popupTheme,
      closing: closing,
    ),
  );
  overlay.insert(entry);
  return result.future;
}
