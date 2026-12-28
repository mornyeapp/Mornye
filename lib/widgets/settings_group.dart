import 'dart:async';
import 'dart:math';

import 'package:flutter/rendering.dart' show OverflowBoxFit;
import 'package:material_ui/material_ui.dart';
import 'package:cupertino_ui/cupertino_ui.dart' show CupertinoIcons;
import 'package:material_3_expressive/material_3_expressive.dart';
import 'package:mornye/theme/app_motion.dart';
import 'package:mornye/theme/material_expressive.dart';
import 'package:mornye/widgets/app_icon.dart';
import 'package:mornye/widgets/app_loading_indicator.dart';
import 'package:mornye/widgets/app_switch.dart';
import 'package:mornye/widgets/control_surface.dart';
import 'package:mornye/widgets/desktop/desktop_push_button.dart'
    show DesktopScopeCapsule;
import 'package:mornye/widgets/expressive_pressable.dart';
import 'package:mornye/theme/app_tokens.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/theme/mornye_touch_ink.dart';
import 'package:mornye/widgets/mornye_chrome.dart';
import 'package:mornye/widgets/motion/fold_away.dart';
import 'package:mornye/widgets/settings_form.dart';
import 'package:mornye/widgets/settings_form_choice.dart';
import 'package:mornye/widgets/settings_part_scope.dart';
import 'package:mornye/widgets/settings_reveal_group.dart';
import 'package:mornye/widgets/settings_title_line.dart';
import 'package:mornye/widgets/track_card.dart' show RowChevron;
import 'package:mornye/utils/adaptive_layout.dart';
import 'package:mornye/utils/android_tv.dart';
import 'package:mornye/utils/desktop_platform.dart';

/// Whether the calm Material phone look applies: the Material style on a
/// touch device whose shorter side is a phone's.
bool materialPhoneLayout(BuildContext context) =>
    !context.isMornye &&
    !isDesktopPlatform &&
    !isAndroidTv &&
    MediaQuery.sizeOf(context).shortestSide < 600;

/// Whether the refreshed Material look applies at any size: the Material
/// style on a phone, a tablet or a computer, never a television.
bool materialRefreshedLayout(BuildContext context) =>
    !context.isMornye && !isAndroidTv;

/// The refreshed Material look on a tablet or a computer, where a page has
/// room a phone lacks and may be driven by a pointer and a keyboard.
bool materialWideLayout(BuildContext context) =>
    materialRefreshedLayout(context) && !materialPhoneLayout(context);

/// The widest a drawing or a segmented choice grows on a tablet or a
/// computer; past it, a drawing's rows thin out and segments turn to a ribbon.
const double settingsDrawingMaxWidth = 720;

/// A row's title line: the title alone, or with [trailing] beside it while
/// every word fits there and under it when one would break.
Widget _titleLine(BuildContext context, Text title, Widget? trailing) =>
    trailing == null
    ? Row(
        mainAxisSize: MainAxisSize.min,
        children: [Flexible(child: title)],
      )
    : SettingsTitleLine(
        title: title,
        trailing: trailing,
        runGap: context.tokens.gapXs,
      );

Widget _rowLabels(
  BuildContext context, {
  required String title,
  required String? subtitle,
  Color? titleColor,
  Widget? titleTrailing,
  Widget? footer,
  bool disabled = false,
  bool segmented = false,
}) {
  final theme = Theme.of(context);
  final colors = theme.colorScheme;
  final text = theme.textTheme;
  final heading = Text(
    title,
    style: text.bodyLarge?.copyWith(
      color: disabled ? colors.outline : titleColor,
    ),
  );
  late final noteStyle = context.isMornye || materialPhoneLayout(context)
      ? text.bodySmall
      : text.bodyMedium;
  // A segmented control has its own row width. Other rows keep the control
  // at the end but hold the title and note to a readable measure.
  final wide = !segmented && materialWideLayout(context);
  Widget measure(Widget child) => wide
      ? ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 560),
          child: child,
        )
      : child;
  return Expanded(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        segmented
            ? heading
            : measure(_titleLine(context, heading, titleTrailing)),
        if (subtitle != null) ...[
          const SizedBox(height: 2),
          measure(
            Text(
              subtitle,
              style: noteStyle?.copyWith(
                color: disabled ? colors.outline : colors.onSurfaceVariant,
              ),
            ),
          ),
        ],
        if (materialRefreshedLayout(context))
          _RowFooter(footer)
        else if (footer != null) ...[
          const SizedBox(height: 8),
          footer,
        ],
      ],
    ),
  );
}

/// What stands under a row's labels, which opens and closes its room when it
/// comes and goes. A row that never had one carries no animation.
class _RowFooter extends StatefulWidget {
  const _RowFooter(this.footer);

  final Widget? footer;

  @override
  State<_RowFooter> createState() => _RowFooterState();
}

class _RowFooterState extends State<_RowFooter> {
  bool _used = false;
  bool _open = false;

  @override
  void initState() {
    super.initState();
    _used = _open = widget.footer != null;
  }

  @override
  void didUpdateWidget(_RowFooter oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_used || widget.footer == null) return;
    // The fold is there closed for a frame, so it has a room to open.
    _used = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) setState(() => _open = true);
    });
  }

  @override
  Widget build(BuildContext context) {
    if (!_used) return const SizedBox.shrink();
    final footer = widget.footer;
    return FoldAway(
      shown: _open && footer != null,
      child: footer == null
          ? const SizedBox.shrink()
          : Padding(padding: const EdgeInsets.only(top: 8), child: footer),
    );
  }
}

/// Marks content drawn on a sheet's raised surface, where a group needs a
/// stronger step than on the page to stand out.
class SettingsGroupOnSheet extends InheritedWidget {
  const SettingsGroupOnSheet({super.key, required super.child});

  static bool of(BuildContext context) =>
      context.getInheritedWidgetOfExactType<SettingsGroupOnSheet>() != null;

  @override
  bool updateShouldNotify(SettingsGroupOnSheet oldWidget) => false;
}

/// The neutral grouped fill used in Settings, including AMOLED themes.
Color settingsGroupColor(BuildContext context) {
  final colorScheme = Theme.of(context).colorScheme;
  if (context.isMornye) {
    // On a touch sheet's glass a group is the lighter step, never darker.
    if (!isDesktopPlatform && SettingsGroupOnSheet.of(context)) {
      return Theme.of(context).brightness == Brightness.dark
          ? colorScheme.surfaceContainerHighest
          : Colors.white;
    }
    return colorScheme.surfaceContainer;
  }
  // A phone sheet is surfaceContainerLow; its groups take the text fields'
  // step above it, in the same direction under any scheme, a cover's too.
  if (materialPhoneLayout(context) && SettingsGroupOnSheet.of(context)) {
    return colorScheme.surfaceContainerHigh;
  }
  // On a phone page a dark group sits one quiet step above the neutral page
  // (about surfaceContainer); sheets and pure black keep the stronger step.
  final quiet =
      Theme.of(context).brightness == Brightness.dark &&
      colorScheme.surface != Colors.black &&
      materialPhoneLayout(context) &&
      !SettingsGroupOnSheet.of(context);
  return Color.alphaBlend(
    quiet
        ? Colors.white.withValues(alpha: 0.05)
        : settingsGroupOverlay(context),
    colorScheme.surface,
  );
}

/// The tint the Material [settingsGroupColor] lays over the page surface.
Color settingsGroupOverlay(BuildContext context) =>
    Theme.of(context).brightness == Brightness.dark
    ? Colors.white.withValues(alpha: 0.08)
    : Colors.black.withValues(alpha: 0.04);

/// Carries a Settings search result into its destination page.
///
/// Descendant [SettingsSearchTarget] widgets compete to claim the matching
/// label. The first match scrolls into view and briefly highlights itself.
class SettingsSearchHighlightScope extends StatefulWidget {
  const SettingsSearchHighlightScope({
    super.key,
    required this.targetLabel,
    required this.child,
  });

  final String targetLabel;
  final Widget child;

  @override
  State<SettingsSearchHighlightScope> createState() =>
      _SettingsSearchHighlightScopeState();
}

class _SettingsSearchHighlightScopeState
    extends State<SettingsSearchHighlightScope> {
  late _SettingsSearchHighlightController _controller;

  @override
  void initState() {
    super.initState();
    _controller = _SettingsSearchHighlightController(widget.targetLabel);
  }

  @override
  void didUpdateWidget(SettingsSearchHighlightScope oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.targetLabel != widget.targetLabel) {
      _controller = _SettingsSearchHighlightController(widget.targetLabel);
    }
  }

  @override
  Widget build(BuildContext context) {
    return _SettingsSearchHighlightInherited(
      controller: _controller,
      child: widget.child,
    );
  }
}

class _SettingsSearchHighlightController {
  _SettingsSearchHighlightController(this.targetLabel);

  final String targetLabel;
  bool _claimed = false;

  bool matches(String label) => label == targetLabel;

  bool claim(String label) {
    if (_claimed || !matches(label)) return false;
    _claimed = true;
    return true;
  }
}

class _SettingsSearchHighlightInherited extends InheritedWidget {
  const _SettingsSearchHighlightInherited({
    required this.controller,
    required super.child,
  });

  final _SettingsSearchHighlightController controller;

  static _SettingsSearchHighlightInherited? maybeOf(BuildContext context) {
    return context
        .dependOnInheritedWidgetOfExactType<
          _SettingsSearchHighlightInherited
        >();
  }

  @override
  bool updateShouldNotify(_SettingsSearchHighlightInherited oldWidget) {
    return controller != oldWidget.controller;
  }
}

/// Marks one settings control as a possible deep-link target from search.
class SettingsSearchTarget extends StatefulWidget {
  const SettingsSearchTarget({
    super.key,
    required this.label,
    required this.child,
  });

  final String label;
  final Widget child;

  @override
  State<SettingsSearchTarget> createState() => _SettingsSearchTargetState();
}

class _SettingsSearchTargetState extends State<SettingsSearchTarget> {
  Timer? _highlightTimer;
  bool _handled = false;
  bool _highlighted = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_handled) return;

    final scope = _SettingsSearchHighlightInherited.maybeOf(context);
    if (scope?.controller.claim(widget.label) != true) return;
    _handled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) => _reveal());
  }

  Future<void> _reveal() async {
    if (!mounted) return;
    setState(() => _highlighted = true);

    // A scroll as large as the page: a spring that stops at the target
    // rather than running the list past it. Reduced motion jumps.
    final scroll = AppMotion.surface(context);
    await Scrollable.ensureVisible(
      context,
      // Under the picture of a place, which covers the top.
      alignment: SettingsPartScope.maybeOf(context) == null ? 0.32 : 0.5,
      duration: scroll.duration,
      curve: scroll.curve,
    );
    if (!mounted) return;

    _highlightTimer = Timer(const Duration(milliseconds: 1400), () {
      if (mounted) setState(() => _highlighted = false);
    });
  }

  @override
  void dispose() {
    _highlightTimer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // Normal settings rendering stays allocation-light: only the one claimed
    // search target creates an animated decoration and semantics node.
    if (!_handled) return widget.child;

    final colorScheme = Theme.of(context).colorScheme;
    final motion = AppMotion.effects(
      context,
      AppMotionSpec(context.tokens.motionMedium, Curves.easeOutCubic),
    );
    return Semantics(
      selected: _highlighted,
      child: AnimatedContainer(
        key: ValueKey('settings-highlight:${widget.label}'),
        duration: motion.duration,
        curve: motion.curve,
        color: _highlighted
            ? colorScheme.primaryContainer.withValues(alpha: 0.3)
            : Colors.transparent,
        child: widget.child,
      ),
    );
  }
}

/// Whether rows sit in an expressive connected [SettingsGroup], where the gaps
/// between row surfaces replace dividers. Custom rows check this to hide
/// their own dividers.
bool settingsRowsConnected(BuildContext context) =>
    context.dependOnInheritedWidgetOfExactType<_ConnectedRowsMark>() != null;

/// Whether a row leaves out its own divider: in a connected group, or in a
/// computer's group box that draws the hairlines or ends with the row.
bool settingsRowHidesDivider(BuildContext context) =>
    settingsRowsConnected(context) ||
    (context
            .dependOnInheritedWidgetOfExactType<_GroupRowScope>()
            ?.hidesDivider ??
        false);

/// The line between two rows of a settings group.
Color settingsLineColor(BuildContext context) {
  final colors = Theme.of(context).colorScheme;
  final outline = colors.outlineVariant;
  if (!context.isMornye) return outline.withValues(alpha: 0.3);
  // The lighter group of a sheet would swallow the usual line.
  return !isDesktopPlatform && SettingsGroupOnSheet.of(context)
      ? colors.onSurface.withValues(alpha: 0.16)
      : outline;
}

Widget _rowWithDivider(
  BuildContext context, {
  required bool showIcon,
  required bool showDivider,
  required Widget child,
}) {
  return Column(
    mainAxisSize: MainAxisSize.min,
    children: [
      child,
      if (showDivider && !settingsRowHidesDivider(context))
        Divider(
          height: 1,
          indent: showIcon
              ? context.tokens.rowIconDividerIndent +
                    max(0, (SettingsLeadSlot._of(context) ?? 24) - 24)
              : context.tokens.rowPaddingH,
          endIndent: context.tokens.rowPaddingH,
          color: settingsLineColor(context),
        ),
    ],
  );
}

/// A hand-built row of a [SettingsGroup] with the line its standard rows end
/// in. Only a Mornye touch group needs it: elsewhere the group parts its rows.
class SettingsCustomRow extends StatelessWidget {
  const SettingsCustomRow({
    super.key,
    required this.child,
    this.showDivider = true,
  });

  final Widget child;
  final bool showDivider;

  @override
  Widget build(BuildContext context) =>
      !context.isMornye ||
          MornyeSettingsForm.of(context) ||
          MornyeSettingsTheme.desktopList(context)
      ? child
      : _rowWithDivider(
          context,
          showIcon: false,
          showDivider: showDivider,
          child: child,
        );
}

Widget _pressableSettingsRow(
  BuildContext context, {
  required String title,
  required bool showIcon,
  required bool showDivider,
  required bool enabled,
  required Widget Function(ValueChanged<bool>?) builder,
}) {
  final row = _rowWithDivider(
    context,
    showIcon: showIcon,
    showDivider: showDivider,
    child: _GivingRow(enabled: enabled, builder: builder),
  );
  // Only pages opened from search need a stateful highlight target.
  return _SettingsSearchHighlightInherited.maybeOf(context) == null
      ? row
      : SettingsSearchTarget(label: title, child: row);
}

/// Horizontal margin of settings content on a surface [maxWidth] wide: the
/// 16dp edge plus the wide-layout centering inset. Groups, section headers,
/// info cards and page-level buttons share it so their edges line up, also
/// with page titles and cards placed by [wideListInset]: desktop pages run
/// across the pane until the desktop reading width, as their lists do, while
/// a narrower box such as a sheet keeps its own centering.
double settingsHorizontalInset(BuildContext context, double maxWidth) {
  if (maxWidth.isFinite && MornyeSettingsForm.of(context)) {
    return settingsFormColumn(maxWidth).left + SettingsFormMetrics.edge;
  }
  if (MornyeSettingsTheme.desktopList(context)) {
    // With the row's own inset the text starts under the page title.
    return MornyeSettingsTheme.desktopColumnEdge;
  }
  return 16 +
      (maxWidth.isFinite && !_WideListInsetApplied.of(context)
          ? min(wideInsetForWidth(maxWidth), wideListInset(context))
          : 0);
}

/// A page's slivers padded by its [wideListInset], [padding] unless given.
/// The groups and section headers inside keep only their 16dp edge, as the
/// page's own rows do, instead of adding the inset a second time.
class WideListSliverPadding extends StatelessWidget {
  const WideListSliverPadding({super.key, this.padding, required this.sliver});

  final EdgeInsetsGeometry? padding;
  final Widget sliver;

  @override
  Widget build(BuildContext context) => SliverPadding(
    padding:
        padding ?? EdgeInsets.symmetric(horizontal: wideListInset(context)),
    sliver: _WideListInsetApplied(child: sliver),
  );
}

class _WideListInsetApplied extends InheritedWidget {
  const _WideListInsetApplied({required super.child});

  static bool of(BuildContext context) =>
      context.getInheritedWidgetOfExactType<_WideListInsetApplied>() != null;

  @override
  bool updateShouldNotify(_WideListInsetApplied oldWidget) => false;
}

/// Corners of one row in an expressive connected list: the card radius at the
/// [first] and [last] ends of the run, tight corners between rows.
BorderRadius connectedRowRadius(
  BuildContext context, {
  required bool first,
  required bool last,
}) {
  final outer = Radius.circular(context.tokens.radiusCard);
  const inner = Radius.circular(4);
  return BorderRadius.vertical(
    top: first ? outer : inner,
    bottom: last ? outer : inner,
  );
}

/// Whether a group's [children] are rows, each drawn as its own connected
/// surface: several children are, custom ones included, unless a spacer or
/// divider shows a hand-built form. One child alone is when it is a standard
/// row; other single content keeps its card.
bool settingsGroupHasRows(List<Widget> children) {
  bool standard(Widget child) =>
      child is SettingsItem || child is SettingsSwitchItem || child is ListTile;
  return switch (children) {
    [] => false,
    [final only] => standard(only),
    _ => !children.any((child) => child is SizedBox || child is Divider),
  };
}

class _ConnectedRowsScope extends StatelessWidget {
  const _ConnectedRowsScope({required this.color, required this.child});

  /// The fill of the rows' boxes.
  final Color color;
  final Widget child;

  @override
  Widget build(BuildContext context) =>
      _ConnectedRowsMark(child: _boxSurface(context, color, child));
}

class _ConnectedRowsMark extends InheritedWidget {
  const _ConnectedRowsMark({required super.child});

  @override
  bool updateShouldNotify(_ConnectedRowsMark oldWidget) => false;
}

/// Tells the controls in a box of [color] what they sit on.
Widget _boxSurface(BuildContext context, Color color, Widget child) =>
    ControlSurface(
      color: color,
      onSheet: ControlSurface.maybeOf(context)?.onSheet ?? false,
      child: child,
    );

/// The press of the connected row box around [context], for a custom row's
/// `InkWell.onHighlightChanged`: on a Material phone the box gives under the
/// finger. Null outside such a box.
ValueChanged<bool>? settingsRowPress(BuildContext context) =>
    context.getInheritedWidgetOfExactType<_RowPressScope>()?.onPress;

/// A custom row in a connected box, such as a song or a category row: the
/// box gives under a finger on it at once, unless the finger is on a
/// control of the row's own. Outside such a box [child] is as it is.
class ConnectedRowPress extends StatelessWidget {
  const ConnectedRowPress({
    super.key,
    required this.enabled,
    required this.child,
  });

  /// Whether a tap on the row does anything, so a finger presses it.
  final bool enabled;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final press = settingsRowPress(context);
    if (press == null) return child;
    return PressTracker(
      enabled: enabled,
      yieldToInnerControls: true,
      onHighlightChanged: press,
      child: child,
    );
  }
}

/// The box of one connected row built by hand, holding a custom row with an
/// ink of its own: it gives under the finger as a [ConnectedGroupRow] does.
class ConnectedRowBox extends StatelessWidget {
  const ConnectedRowBox({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => _PressableRowBox(
    row: child,
    child: ConnectedRowPress(enabled: true, child: child),
  );
}

class _RowPressScope extends InheritedWidget {
  const _RowPressScope({required this.onPress, required super.child});

  final ValueChanged<bool> onPress;

  @override
  bool updateShouldNotify(_RowPressScope oldWidget) => false;
}

/// A row's ink surface: in a connected box the box gives under the press,
/// elsewhere on a Material phone the row itself gives.
class _GivingRow extends StatelessWidget {
  const _GivingRow({required this.enabled, required this.builder});

  /// Whether a tap on the row does anything, so a finger presses it.
  final bool enabled;
  final Widget Function(ValueChanged<bool>? onPress) builder;

  /// The row's ink, pressed by the finger at once, even in a scroll view,
  /// unless the finger is on a control of the row's own.
  Widget _tracked(ValueChanged<bool>? onPress) => onPress == null
      ? builder(null)
      : PressTracker(
          enabled: enabled,
          yieldToInnerControls: true,
          onHighlightChanged: onPress,
          child: builder(onPress),
        );

  @override
  Widget build(BuildContext context) {
    final boxPress = settingsRowPress(context);
    if (boxPress != null) return _tracked(boxPress);
    return PhonePressable(
      pressedGive: ExpressivePressable.defaultPressedGive,
      builder: (context, onPress) => _tracked(onPress),
    );
  }
}

/// A connected row's box, which gives under a press on a Material phone.
/// Elsewhere [child] is returned as it is.
class _PressableRowBox extends StatelessWidget {
  const _PressableRowBox({required this.row, required this.child});

  /// The row inside [child]. A plain [ListTile] reports no press of its own,
  /// so the box follows the finger on it.
  final Widget row;
  final Widget child;

  @override
  Widget build(BuildContext context) => PhonePressable(
    pressedGive: ExpressivePressable.defaultPressedGive,
    builder: (context, onPress) {
      if (onPress == null) return child;
      final scoped = _RowPressScope(onPress: onPress, child: child);
      final row = this.row;
      if (row is! ListTile) return scoped;
      return PressTracker(
        enabled: row.enabled && (row.onTap != null || row.onLongPress != null),
        yieldToInnerControls: true,
        onHighlightChanged: onPress,
        child: scoped,
      );
    },
  );
}

/// The group's divider and ink shape for a row at its edge.
class _GroupRowScope extends InheritedWidget {
  const _GroupRowScope({
    super.key,
    this.hidesDivider = false,
    this.inkRadius,
    required super.child,
  });

  final bool hidesDivider;
  final BorderRadius? inkRadius;

  @override
  bool updateShouldNotify(_GroupRowScope oldWidget) =>
      hidesDivider != oldWidget.hidesDivider ||
      inkRadius != oldWidget.inkRadius;
}

class SettingsGroup extends StatelessWidget {
  /// The corner of a Mornye group.
  static const mornyeCorner = Radius.circular(28);

  final List<Widget> children;
  final EdgeInsetsGeometry? margin;
  final bool glass;

  /// Whether each of [children] is one complete row with its own connected
  /// surface. Null decides from the children, see [settingsGroupHasRows].
  final bool? connected;

  const SettingsGroup({
    super.key,
    required this.children,
    this.margin,
    this.glass = false,
    this.connected,
  });

  @override
  Widget build(BuildContext context) {
    // A caller's own margin places the group in a hand-built layout.
    if (margin == null && MornyeSettingsForm.of(context)) {
      return SettingsFormGroup(children: children);
    }
    // A place of Settings has its own picture, and a search lifts rows out.
    final part = context.isMornye ? null : SettingsPartScope.maybeOf(context);
    final kept = part == null ? children : settingsPartRows(part, children);
    if (kept.isEmpty) return const SizedBox.shrink();
    if (kept.length != children.length) {
      return SettingsGroup(
        margin: margin,
        glass: glass,
        connected: connected ?? settingsGroupHasRows(children),
        children: kept,
      );
    }
    final cardColor = settingsGroupColor(context);
    final colorScheme = Theme.of(context).colorScheme;

    final decoration = BoxDecoration(
      color: cardColor,
      borderRadius: context.isMornye
          ? const BorderRadius.all(mornyeCorner)
          : BorderRadius.circular(context.tokens.radiusCard),
      border: context.isMornye
          ? null
          : Border.all(
              color: colorScheme.outlineVariant.withValues(alpha: 0.5),
            ),
    );
    Widget content(List<Widget> rows) => Material(
      color: Colors.transparent,
      child: Column(mainAxisSize: MainAxisSize.min, children: rows),
    );
    // Explicit caller margin wins as-is. Otherwise center on wide surfaces
    // using the incoming constraint (not screen width) so groups nested in an
    // already clamped box, e.g. a bottom sheet, are not over-inset.
    Widget inset(Widget child) => margin != null
        ? Padding(padding: margin!, child: child)
        : LayoutBuilder(
            builder: (context, constraints) => Padding(
              padding: EdgeInsets.symmetric(
                horizontal: settingsHorizontalInset(
                  context,
                  constraints.maxWidth,
                ),
                vertical: 4,
              ),
              child: child,
            ),
          );

    if (MornyeSettingsTheme.desktopList(context)) {
      // A computer's rows sit in a gray box with a hairline between each,
      // custom rows included. A hand-built form keeps its own dividers, and
      // every row takes the scope so it keeps its state as the last changes.
      final hairlines = !children.any(
        (child) => child is SizedBox || child is Divider,
      );
      final last = children.length - 1;
      final rowInset = context.tokens.rowPaddingH;
      return Padding(
        padding: margin == null
            ? const EdgeInsets.symmetric(vertical: 2)
            : EdgeInsets.zero,
        child: inset(
          Material(
            color: MornyeSettingsTheme.desktopGroupColor(context),
            clipBehavior: Clip.antiAlias,
            borderRadius: BorderRadius.circular(
              MornyeSettingsTheme.desktopGroupRadius,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (final (index, row) in children.indexed) ...[
                  if (hairlines && index > 0)
                    Divider(
                      height: 1,
                      thickness: 1,
                      indent: rowInset,
                      endIndent: rowInset,
                      color: colorScheme.outlineVariant,
                    ),
                  _GroupRowScope(
                    hidesDivider: hairlines || index == last,
                    child: row,
                  ),
                ],
              ],
            ),
          ),
        ),
      );
    }

    if (glass && context.isMornye) {
      // Groups scroll over the opaque page color, where a backdrop pass
      // filters a flat color; keep the glass tint and rim without it.
      return inset(
        MornyeGlassPanel(samplesBackdrop: false, child: content(children)),
      );
    }

    final expressive = materialExpressiveEnabled(context);
    final rows = connected ?? settingsGroupHasRows(children);
    // Connected surfaces are static layout, so reduced motion keeps the gaps.
    if (!context.isMornye && rows) {
      // Expressive connected list: every row is its own surface separated by
      // a 2dp gap. The group's ends keep the card radius, inner corners stay
      // tight, and the gaps replace row dividers.
      final last = children.length - 1;
      return inset(
        _ConnectedRowsScope(
          color: cardColor,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final (index, row) in children.indexed) ...[
                if (index > 0) const SizedBox(height: 2),
                SettingsRowEntrance.of(
                  context,
                  _PressableRowBox(
                    row: row,
                    child: Material(
                      color: cardColor,
                      clipBehavior: Clip.antiAlias,
                      shape: RoundedRectangleBorder(
                        borderRadius: connectedRowRadius(
                          context,
                          first: index == 0,
                          last: index == last,
                        ),
                      ),
                      child: row,
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      );
    }

    if (expressive) {
      return inset(
        MaterialExpressiveScope(
          child: M3ECard(
            variant: M3ECardVariant.filled,
            color: cardColor,
            padding: EdgeInsets.zero,
            borderRadius: context.tokens.borderRadiusCard,
            child: _boxSurface(context, cardColor, content(children)),
          ),
        ),
      );
    }

    // Only a tap can reach the corners of a plain navigation group. Round
    // the ink at the ends instead of clipping every row on every scroll.
    // Search highlights and custom controls can paint to the edges.
    final inkOnly =
        context.isMornye &&
        !MornyeSettingsForm.of(context) &&
        _SettingsSearchHighlightInherited.maybeOf(context) == null &&
        children.every(
          (row) => switch (row) {
            SettingsItem() => _isPlain(row),
            KeyedSubtree(:final SettingsItem child) => _isPlain(child),
            _ => false,
          },
        );
    return inset(
      // A scrolled page moves the painted rows; other groups' rows have
      // layers of their own.
      RepaintBoundary(
        child: Container(
          decoration: decoration,
          clipBehavior: inkOnly ? Clip.none : Clip.antiAlias,
          child: _boxSurface(
            context,
            cardColor,
            content(inkOnly ? _roundedInk() : _withoutLastLine(context)),
          ),
        ),
      ),
    );
  }

  static bool _isRow(Widget row) => switch (row) {
    SettingsItem() || SettingsSwitchItem() => true,
    KeyedSubtree(:final child) => _isRow(child),
    _ => false,
  };

  /// [children] with no line under a standard row that ends a Mornye group.
  List<Widget> _withoutLastLine(BuildContext context) {
    if (!context.isMornye) return children;
    final last = children.length - 1;
    return [
      for (final (index, row) in children.indexed)
        // Every row takes the scope, so it keeps its state as the last changes.
        _GroupRowScope(
          // Not the key itself: a global one may stand only once.
          key: row.key == null ? null : ValueKey(row.key),
          hidesDivider: index == last && _isRow(row),
          child: row,
        ),
    ];
  }

  static bool _isPlain(SettingsItem row) =>
      row.titleTrailing == null && row.trailing == null && row.footer == null;

  List<Widget> _roundedInk() {
    final last = children.length - 1;
    return [
      for (final (index, row) in children.indexed)
        if (index == 0 || index == last)
          _GroupRowScope(
            hidesDivider: index == last,
            inkRadius: BorderRadius.vertical(
              top: index == 0 ? mornyeCorner : Radius.zero,
              bottom: index == last ? mornyeCorner : Radius.zero,
            ),
            child: row,
          )
        else
          row,
    ];
  }
}

/// One row of a connected run that a list builds as it scrolls: its own
/// surface, 2dp under the row before it. Mornye shows [child] as it is.
class ConnectedGroupRow extends StatelessWidget {
  const ConnectedGroupRow({
    super.key,
    required this.index,
    required this.count,
    required this.child,
    this.pressable = false,
    this.side = 16,
  });

  final int index;
  final int count;
  final Widget child;

  /// For a custom row with an ink of its own that reports no press: the
  /// box gives under a finger on it ([ConnectedRowPress]).
  final bool pressable;

  /// The margin on either side of the box.
  final double side;

  @override
  Widget build(BuildContext context) {
    if (context.isMornye) return child;
    return Padding(
      padding: EdgeInsets.fromLTRB(side, index == 0 ? 4 : 2, side, 0),
      child: _ConnectedRowsScope(
        color: settingsGroupColor(context),
        child: _PressableRowBox(
          row: child,
          child: Material(
            color: settingsGroupColor(context),
            clipBehavior: Clip.antiAlias,
            shape: RoundedRectangleBorder(
              borderRadius: connectedRowRadius(
                context,
                first: index == 0,
                last: index == count - 1,
              ),
            ),
            child: pressable
                ? ConnectedRowPress(enabled: true, child: child)
                : child,
          ),
        ),
      ),
    );
  }
}

/// A [SettingsSectionHeader] sliver followed by its [SettingsGroup] sliver.
List<Widget> settingsSectionSlivers({
  required String title,
  required List<Widget> children,
  bool? connected,
  bool glass = false,
}) => [
  SliverToBoxAdapter(child: SettingsSectionHeader(title: title)),
  SliverToBoxAdapter(
    child: SettingsMovingGroup(
      // A section that takes another's place starts with its own rows.
      key: ValueKey(title),
      connected: connected,
      glass: glass,
      children: children,
    ),
  ),
];

/// The grouped list appearance with rows built only near the viewport.
class SliverSettingsGroup extends StatelessWidget {
  const SliverSettingsGroup({
    super.key,
    required this.itemCount,
    required this.itemBuilder,
    required this.margin,
  });

  final int itemCount;
  final IndexedWidgetBuilder itemBuilder;
  final EdgeInsetsGeometry margin;

  @override
  Widget build(BuildContext context) => SliverPadding(
    padding: margin,
    // The desktop form sets its rows on the page, without a card.
    sliver: MornyeSettingsForm.of(context)
        ? SliverList.builder(itemCount: itemCount, itemBuilder: itemBuilder)
        : _cards(),
  );

  Widget _cards() => SliverList.builder(
    itemCount: itemCount,
    itemBuilder: (context, index) {
      final first = index == 0;
      final last = index == itemCount - 1;
      final mornye = context.isMornye;
      // A computer's run is one of its Settings group boxes.
      final desktop = MornyeSettingsTheme.desktopList(context);
      final end = Radius.circular(
        desktop ? MornyeSettingsTheme.desktopGroupRadius : 28,
      );
      final radius = mornye
          ? BorderRadius.vertical(
              top: first ? end : Radius.zero,
              bottom: last ? end : Radius.zero,
            )
          : connectedRowRadius(context, first: first, last: last);
      final item = itemBuilder(context, index);
      final row = Material(
        color: desktop
            ? MornyeSettingsTheme.desktopGroupColor(context)
            : settingsGroupColor(context),
        clipBehavior: Clip.antiAlias,
        borderRadius: radius,
        child: item,
      );
      return mornye
          ? row
          : Padding(
              padding: EdgeInsets.only(top: first ? 0 : 2),
              child: _ConnectedRowsScope(
                color: settingsGroupColor(context),
                child: _PressableRowBox(row: item, child: row),
              ),
            );
    },
  );
}

/// The trailing mark of a choice row on a page: a check when [selected],
/// else an empty slot, so an unselected choice shows no "opens a page" arrow.
class SettingsChoiceMark extends StatelessWidget {
  const SettingsChoiceMark({
    super.key,
    required this.selected,
    this.icon = Icons.check,
  });

  final bool selected;
  final IconData icon;

  static const _still = AppMotionSpec(Duration.zero, Curves.linear);

  @override
  Widget build(BuildContext context) {
    final mark = AppIcon(icon, color: Theme.of(context).colorScheme.primary);
    if (!materialRefreshedLayout(context)) {
      return selected ? mark : const SizedBox.square(dimension: 24);
    }
    // In Material the check grows in where it is chosen and fades where it
    // leaves, together, so a pick reads as the check moving.
    final grow = AppMotion.spatialFast(context, _still);
    final fade = AppMotion.effectsFast(context, _still);
    return SizedBox.square(
      dimension: 24,
      child: AnimatedOpacity(
        opacity: selected ? 1 : 0,
        duration: fade.duration,
        curve: fade.curve,
        child: AnimatedScale(
          scale: selected ? 1 : 0.6,
          duration: grow.duration,
          curve: grow.curve,
          child: mark,
        ),
      ),
    );
  }
}

/// Greys out a settings row whose action cannot run now. In the desktop
/// form a [SettingsItem] keeps its push button, drawn disabled, instead.
class SettingsDimmed extends StatelessWidget {
  const SettingsDimmed({super.key, required this.enabled, required this.child});

  final bool enabled;
  final Widget child;

  /// Whether [context] sits in a dimmed row.
  static bool of(BuildContext context) =>
      context
          .dependOnInheritedWidgetOfExactType<_SettingsDimmedScope>()
          ?.dimmed ??
      false;

  @override
  Widget build(BuildContext context) => _SettingsDimmedScope(
    dimmed: !enabled,
    // The form's row dims itself.
    child: Opacity(
      opacity: enabled || MornyeSettingsForm.of(context) ? 1 : 0.5,
      child: child,
    ),
  );
}

class _SettingsDimmedScope extends InheritedWidget {
  const _SettingsDimmedScope({required this.dimmed, required super.child});

  final bool dimmed;

  @override
  bool updateShouldNotify(_SettingsDimmedScope oldWidget) =>
      oldWidget.dimmed != dimmed;
}

/// Rows below hold their icon in a slot this wide, so that their words stand
/// under those of a row that starts with a picture.
class SettingsLeadSlot extends InheritedWidget {
  const SettingsLeadSlot({
    super.key,
    required this.width,
    required super.child,
  });

  final double width;

  static double? _of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<SettingsLeadSlot>()?.width;

  @override
  bool updateShouldNotify(SettingsLeadSlot oldWidget) =>
      width != oldWidget.width;
}

/// What a row starts with, in the slot its group keeps for it.
Widget _rowLead(BuildContext context, Widget lead) {
  final slot = SettingsLeadSlot._of(context);
  return slot == null
      ? lead
      : SizedBox(
          width: slot,
          child: Center(heightFactor: 1, child: lead),
        );
}

class SettingsItem extends StatelessWidget {
  final IconData? icon;
  final Color? iconColor;

  /// A picture in place of [icon], such as a service's mark.
  final Widget? leading;

  /// Show category icons in Mornye's top-level settings and search results.
  final bool showIconInMornye;
  final String title;

  /// Overrides the title's colour, for a destructive action.
  final Color? titleColor;
  final Widget? titleTrailing;
  final String? subtitle;
  final Widget? footer;
  final Widget? trailing;
  final VoidCallback? onTap;
  final bool showDivider;

  /// Announces a checkmark choice's state to screen readers; null for rows
  /// that are not choices.
  final bool? selected;

  /// Whether a tappable row without [trailing] shows the page arrow. Rows
  /// that act at once (copy, add, toggle) pass false.
  final bool showChevron;

  /// Shows that the row's work has started: a small spinner takes the place
  /// of the arrow or [trailing] without changing the row's size, and taps
  /// wait until it is done.
  final bool busy;

  final bool _choice;

  const SettingsItem({
    super.key,
    this.icon,
    this.iconColor,
    this.leading,
    this.showIconInMornye = false,
    required this.title,
    this.titleColor,
    this.titleTrailing,
    this.subtitle,
    this.footer,
    this.trailing,
    this.onTap,
    this.showDivider = true,
    this.selected,
    this.showChevron = true,
    this.busy = false,
  }) : _choice = false;

  /// One option of a short list of rows: a check at the end marks the
  /// [selected] one, heard as chosen, and a tap picks it. On a Material
  /// phone the check grows into the row picked and fades from the last.
  const SettingsItem.choice({
    super.key,
    this.icon,
    this.iconColor,
    this.showIconInMornye = false,
    required this.title,
    this.titleTrailing,
    this.subtitle,
    this.footer,
    required bool this.selected,
    this.onTap,
    this.showDivider = true,
    this.busy = false,
  }) : titleColor = null,
       leading = null,
       trailing = null,
       showChevron = false,
       _choice = true;

  /// [trailing], or the check of a [SettingsItem.choice].
  Widget? get _trailing =>
      _choice ? SettingsChoiceMark(selected: selected ?? false) : trailing;

  /// The desktop Mornye Settings form's row for this item: a radio button
  /// for a choice, a push button for a page or action, else text.
  Widget _formRow(BuildContext context) {
    final onTap = this.onTap;
    final selected = this.selected;
    final dimmed = SettingsDimmed.of(context);
    // Action rows pass an empty box to drop the page arrow or to hold a
    // spinner's place, and some rows pass the arrow itself; the form's push
    // button needs none of them.
    final trailing = switch (this.trailing) {
      SizedBox(child: null) => null,
      AppIcon(icon: Icons.chevron_right) => null,
      Icon(icon: Icons.chevron_right) => null,
      final other => other,
    };
    // A running action, which sits in a SettingsDimmed, keeps its button
    // disabled with a small spinner beside its title.
    if (busy ||
        trailing is AppLoadingIndicator &&
            context.getInheritedWidgetOfExactType<_SettingsDimmedScope>() !=
                null) {
      return SettingsFormButtonRow(
        title: title,
        titleColor: titleColor,
        titleTrailing: const AppLoadingIndicator(size: 14, strokeWidth: 2),
        note: subtitle,
        footer: footer,
        onPressed: null,
      );
    }
    if (selected != null) {
      return SettingsFormCheckRow(
        title: title,
        titleTrailing: titleTrailing,
        note: subtitle,
        value: selected,
        radio: true,
        onChanged: onTap == null ? null : (_) => onTap(),
      );
    }
    // A dimmed action keeps its button, drawn disabled.
    if (trailing == null && (onTap != null || dimmed)) {
      return SettingsFormButtonRow(
        title: title,
        titleColor: titleColor,
        titleTrailing: titleTrailing,
        note: subtitle,
        footer: footer,
        onPressed: onTap,
      );
    }
    final row = SettingsFormTextRow(
      title: title,
      titleColor: titleColor,
      titleTrailing: titleTrailing,
      note: subtitle,
      trailing: trailing,
      footer: footer,
      onTap: onTap,
    );
    return dimmed ? Opacity(opacity: 0.5, child: row) : row;
  }

  @override
  Widget build(BuildContext context) {
    if (MornyeSettingsForm.of(context)) {
      return SettingsSearchTarget(label: title, child: _formRow(context));
    }
    final colorScheme = Theme.of(context).colorScheme;
    final showIcon =
        (icon != null || leading != null) &&
        (!context.isMornye || showIconInMornye);
    late final chevronSize = materialPhoneLayout(context)
        ? 20.0
        : context.tokens.rowChevronSize;
    Widget? end = _trailing;
    if (end == null && onTap != null && showChevron) {
      // A Mornye phone's lists share one small, faint arrow.
      end = context.isMornye && !isDesktopPlatform
          ? const RowChevron()
          : AppIcon(
              context.isMornye ? CupertinoIcons.forward : Icons.chevron_right,
              size: chevronSize,
              color: colorScheme.onSurfaceVariant,
            );
    }
    // While busy a spinner holds the place of the arrow or the trailing
    // control, which keeps its size unseen.
    if (busy) {
      final spinner = AppLoadingIndicator(
        size: chevronSize,
        color: colorScheme.onSurfaceVariant,
      );
      end = end == null
          ? spinner
          : Stack(
              alignment: Alignment.center,
              children: [
                Visibility.maintain(visible: false, child: end),
                spinner,
              ],
            );
    }
    if (end != null && materialRefreshedLayout(context)) {
      // In the refreshed look the end of the row eases between its states.
      final fade = AppMotion.effectsFast(
        context,
        const AppMotionSpec(Duration.zero, Curves.linear),
      );
      end = AnimatedSwitcher(
        duration: fade.duration,
        switchInCurve: fade.curve,
        switchOutCurve: fade.leaving,
        child: KeyedSubtree(key: ValueKey(busy), child: end),
      );
    }

    Widget inkRow(ValueChanged<bool>? onPress) => Semantics(
      selected: selected,
      inMutuallyExclusiveGroup: selected != null,
      child: InkWell(
        onTap: busy ? null : onTap,
        onHighlightChanged: onPress,
        borderRadius: context
            .dependOnInheritedWidgetOfExactType<_GroupRowScope>()
            ?.inkRadius,
        splashColor: rowSplash(
          context,
          colorScheme.primary.withValues(alpha: 0.12),
        ),
        highlightColor: rowHighlight(
          context,
          context.isMornye
              ? MornyeTheme.controlFill(context)
              : Colors.transparent,
        ),
        child: Padding(
          padding: EdgeInsets.symmetric(
            horizontal: context.tokens.rowPaddingH,
            vertical: context.tokens.rowPaddingV,
          ),
          child: ConstrainedBox(
            constraints: BoxConstraints(minHeight: context.tokens.rowMinHeight),
            child: Row(
              children: [
                if (showIcon) ...[
                  _rowLead(
                    context,
                    leading ??
                        AppIcon.adaptive(
                          icon!,
                          color: iconColor ?? colorScheme.onSurfaceVariant,
                          size: MornyeSettingsTheme.desktopList(context)
                              ? 16
                              : 24,
                        ),
                  ),
                  SizedBox(width: context.tokens.rowIconGap),
                ],
                _rowLabels(
                  context,
                  title: title,
                  titleColor: titleColor,
                  titleTrailing: titleTrailing,
                  subtitle: subtitle,
                  footer: footer,
                ),
                if (end != null) ...[const SizedBox(width: 8), end],
              ],
            ),
          ),
        ),
      ),
    );

    return _pressableSettingsRow(
      context,
      title: title,
      showIcon: showIcon,
      showDivider: showDivider,
      enabled: !busy && onTap != null,
      builder: inkRow,
    );
  }
}

class SettingsSwitchItem extends StatelessWidget {
  final IconData? icon;

  /// A picture in place of [icon], such as a service's mark.
  final Widget? leading;
  final String title;
  final Widget? titleTrailing;
  final String? subtitle;
  final bool value;
  final ValueChanged<bool>? onChanged;
  final bool showDivider;
  final bool enabled;

  const SettingsSwitchItem({
    super.key,
    this.icon,
    this.leading,
    required this.title,
    this.titleTrailing,
    this.subtitle,
    required this.value,
    this.onChanged,
    this.showDivider = true,
    this.enabled = true,
  });

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final isDisabled = !enabled || onChanged == null;
    if (MornyeSettingsForm.of(context)) {
      return SettingsSearchTarget(
        label: title,
        child: SettingsFormCheckRow(
          title: title,
          titleTrailing: titleTrailing,
          note: subtitle,
          value: value,
          onChanged: isDisabled ? null : onChanged,
        ),
      );
    }
    final showIcon = (icon != null || leading != null) && !context.isMornye;

    // A search shows the switch itself, and the words lead to its place.
    final lead = SettingsPartScope.maybeOf(context)?.onRow;
    Widget merged(Widget row) =>
        lead == null ? MergeSemantics(child: row) : row;
    final toggle = AppSwitch(
      value: value,
      onChanged: isDisabled ? null : onChanged,
    );

    // One focus stop that reads the title, subtitle and on/off state.
    Widget inkRow(ValueChanged<bool>? onPress) => merged(
      Opacity(
        opacity: isDisabled ? 0.5 : 1.0,
        child: InkWell(
          onTap: lead != null
              ? () => lead(title)
              : isDisabled
              ? null
              : () {
                  mornyeSwitchTick(context);
                  onChanged!(!value);
                },
          onHighlightChanged: onPress,
          splashColor: rowSplash(
            context,
            colorScheme.primary.withValues(alpha: 0.12),
          ),
          highlightColor: rowHighlight(
            context,
            context.isMornye
                ? MornyeTheme.controlFill(context)
                : Colors.transparent,
          ),
          child: Padding(
            padding: EdgeInsets.symmetric(
              horizontal: context.tokens.rowPaddingH,
              // A picture is as tall as the switch: it needs the room of
              // the other rows with one.
              vertical: showIcon && leading != null
                  ? context.tokens.rowPaddingV
                  : context.tokens.rowPaddingVCompact,
            ),
            child: Row(
              children: [
                if (showIcon) ...[
                  _rowLead(
                    context,
                    leading ??
                        AppIcon(
                          icon,
                          color: isDisabled
                              ? colorScheme.outline
                              : colorScheme.onSurfaceVariant,
                          size: 24,
                        ),
                  ),
                  SizedBox(width: context.tokens.rowIconGap),
                ],
                _rowLabels(
                  context,
                  title: title,
                  titleTrailing: titleTrailing,
                  subtitle: subtitle,
                  disabled: isDisabled,
                ),
                const SizedBox(width: 8),
                if (lead == null)
                  toggle
                else
                  // Apart from the words, it says its name itself.
                  MergeSemantics(
                    child: Semantics(label: title, child: toggle),
                  ),
              ],
            ),
          ),
        ),
      ),
    );

    return _pressableSettingsRow(
      context,
      title: title,
      showIcon: showIcon,
      showDivider: showDivider,
      enabled: !isDisabled,
      builder: inkRow,
    );
  }
}

class SettingsSectionHeader extends StatelessWidget {
  final String title;

  /// False drops the side inset, for a sheet that lines the label up with
  /// its own content.
  final bool horizontalInset;

  const SettingsSectionHeader({
    super.key,
    required this.title,
    this.horizontalInset = true,
  });

  @override
  Widget build(BuildContext context) {
    if (MornyeSettingsForm.of(context)) {
      return SettingsSearchTarget(
        label: title,
        child: SettingsFormHeader(title: title),
      );
    }
    final part = context.isMornye ? null : SettingsPartScope.maybeOf(context);
    // A search names the place of what it found instead.
    if (part != null && (part.only != null || part.named == title)) {
      return const SizedBox.shrink();
    }
    final entrance = part?.entrance;
    final desktop = MornyeSettingsTheme.desktopList(context);
    // Material labels are small and bold and take the accent, as Material
    // list subheaders, at every size (TV as before).
    final accent = !context.isMornye;
    final label = Text(
      title,
      style: desktop
          // A computer's section heading: 15 pt semibold in the page's ink.
          ? Theme.of(context).textTheme.titleLarge
          : (context.isMornye
                    ? Theme.of(context).textTheme.bodyLarge
                    : Theme.of(context).textTheme.titleSmall)
                ?.copyWith(
                  color: accent
                      ? Theme.of(context).colorScheme.primary
                      : Theme.of(context).colorScheme.onSurfaceVariant,
                  fontWeight: context.isMornye
                      ? FontWeight.w600
                      : FontWeight.w700,
                ),
    );
    // Aligned with the row content of the groups below at any width.
    final content = LayoutBuilder(
      builder: (context, constraints) {
        final inset = !horizontalInset
            ? 0.0
            : settingsHorizontalInset(context, constraints.maxWidth) +
                  (desktop ? context.tokens.rowPaddingH : 16);
        return Padding(
          padding: EdgeInsets.fromLTRB(inset, desktop ? 22 : 24, inset, 8),
          child: Semantics(header: true, child: label),
        );
      },
    );
    return SettingsSearchTarget(
      label: title,
      child: entrance == null
          ? content
          : SettingsRowEntrance(entrance: entrance, child: content),
    );
  }
}

/// How a [SettingsChoiceChip] stacks its icon and label.
enum SettingsChipLayout {
  /// Icon beside the label. Fits wide chips in a grid.
  row,

  /// Icon above the label. Fits equal-width chips in a row.
  column,
}

/// Single-select chip used across the settings pages.
class SettingsChoiceChip extends StatelessWidget {
  const SettingsChoiceChip({
    super.key,
    required this.label,
    required this.isSelected,
    required this.onTap,
    this.icon,
    this.layout = SettingsChipLayout.row,
    this.expand = false,
    this.enabled = true,
  });

  final String label;
  final bool isSelected;
  final VoidCallback onTap;
  final IconData? icon;
  final SettingsChipLayout layout;

  /// Wraps the chip in [Expanded] so a row of chips divides the width evenly.
  final bool expand;

  /// False dims the chip and ignores taps, keeping the selection visible.
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    if (MornyeSettingsForm.of(context)) {
      // One radio button of the form's group.
      final row = SettingsFormCheckRow(
        title: label,
        value: isSelected,
        radio: true,
        onChanged: enabled ? (_) => onTap() : null,
      );
      return expand ? Expanded(child: row) : row;
    }
    if (MornyeSettingsTheme.desktopList(context)) {
      // A computer's choice is a small gray capsule, darker when chosen.
      final capsule = Align(
        alignment: AlignmentDirectional.centerStart,
        widthFactor: 1,
        heightFactor: 1,
        child: Semantics(
          selected: isSelected,
          inMutuallyExclusiveGroup: true,
          child: DesktopScopeCapsule(
            selected: isSelected,
            onPressed: enabled ? onTap : null,
            child: Text(label),
          ),
        ),
      );
      return expand ? Flexible(child: capsule) : capsule;
    }
    final tokens = context.tokens;
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final borderRadius = BorderRadius.circular(tokens.radiusCover);

    final unselectedColor = context.isMornye
        ? Colors.transparent
        : restingControlFill(context);
    // The refreshed look eases its fill and label to a new choice and gives
    // under a press.
    final refreshed = materialRefreshedLayout(context);
    Color foregroundFor(bool isSelected) => !enabled
        ? colorScheme.onSurface.withValues(alpha: 0.38)
        : context.isMornye && isSelected
        ? colorScheme.primary
        : isSelected
        ? colorScheme.onPrimaryContainer
        : colorScheme.onSurfaceVariant;
    Color fillFor(bool isSelected) => !isSelected
        ? unselectedColor
        : !enabled
        ? colorScheme.onSurface.withValues(alpha: 0.12)
        : context.isMornye
        ? colorScheme.surfaceContainerHighest
        : colorScheme.primaryContainer;

    Widget chipWith(
      Color fill,
      Color foreground,
      ValueChanged<bool>? onHighlightChanged,
    ) {
      final labelText = Text(
        label,
        textAlign: TextAlign.center,
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
        // A wrapped label keeps its icon beside it.
        textWidthBasis: TextWidthBasis.longestLine,
        style: theme.textTheme.bodyMedium?.copyWith(
          fontWeight: isSelected ? FontWeight.w600 : FontWeight.normal,
          // Like an iOS segment, the filled chip marks the choice; accent text
          // on Mornye's grey fill falls below readable contrast.
          color: enabled && context.isMornye && isSelected
              ? colorScheme.onSurface
              : foreground,
        ),
      );

      final Widget content;
      if (icon == null) {
        content = Center(child: labelText);
      } else if (layout == SettingsChipLayout.column) {
        content = Column(
          mainAxisSize: MainAxisSize.min,
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            AppIcon.adaptive(icon!, color: foreground),
            SizedBox(height: tokens.gapXs + 2),
            labelText,
          ],
        );
      } else {
        content = Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            AppIcon.adaptive(icon!, size: 18, color: foreground),
            SizedBox(width: tokens.gapSm),
            Flexible(child: labelText),
          ],
        );
      }

      return Material(
        color: fill,
        borderRadius: borderRadius,
        child: Semantics(
          button: true,
          enabled: enabled,
          selected: isSelected,
          inMutuallyExclusiveGroup: true,
          child: InkWell(
            onTap: enabled ? onTap : null,
            onHighlightChanged: onHighlightChanged,
            borderRadius: borderRadius,
            child: ConstrainedBox(
              // Keeps every chip a comfortable tap target regardless of layout.
              constraints: BoxConstraints(minHeight: tokens.minTouchTarget),
              child: Padding(
                padding: EdgeInsets.symmetric(
                  vertical: tokens.gapMd,
                  horizontal: tokens.gapMd,
                ),
                child: content,
              ),
            ),
          ),
        ),
      );
    }

    final Widget chip;
    if (refreshed) {
      // The chip gives under a press, and its fill and label ease to a new
      // choice on the effects spring.
      final ease = AppMotion.effects(
        context,
        const AppMotionSpec(Duration.zero, Curves.linear),
      );
      chip = PhonePressable(
        pressedGive: ExpressivePressable.defaultPressedGive,
        // The finger presses it at once, even in a scroll view.
        builder: (context, onHighlightChanged) => PressTracker(
          enabled: enabled,
          onHighlightChanged: onHighlightChanged,
          child: TweenAnimationBuilder<double>(
            tween: Tween(end: isSelected ? 1 : 0),
            duration: ease.duration,
            curve: ease.curve,
            builder: (context, shown, _) {
              Color mix(Color Function(bool) role) => shown <= 0
                  ? role(false)
                  : shown >= 1
                  ? role(true)
                  : Color.lerp(role(false), role(true), shown)!;
              return chipWith(
                mix(fillFor),
                mix(foregroundFor),
                onHighlightChanged,
              );
            },
          ),
        ),
      );
    } else {
      chip = chipWith(fillFor(isSelected), foregroundFor(isSelected), null);
    }

    return expand ? Expanded(child: chip) : chip;
  }
}

/// One option of a [SettingsSegmentedChoice].
class SettingsSegmentOption<T> {
  const SettingsSegmentOption({
    required this.value,
    required this.label,
    this.icon,
  });

  final T value;
  final String label;
  final IconData? icon;
}

/// Single-select row of two to four related options that fits on one line.
///
/// Material 3 Expressive replaces the segmented button with a connected
/// button group spanning the row; reduced motion keeps the static
/// [SegmentedButton]. Mornye keeps its equal-width chips. Option sets that
/// wrap belong in a [SettingsChoiceGrid] instead.
class SettingsSegmentedChoice<T> extends StatelessWidget {
  const SettingsSegmentedChoice({
    super.key,
    required this.options,
    required this.selected,
    required this.onChanged,
    this.semanticLabel,
    this.enabled = true,
  });

  final List<SettingsSegmentOption<T>> options;
  final T selected;
  final ValueChanged<T> onChanged;
  final String? semanticLabel;

  /// False shows every option in its disabled style and ignores taps.
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    if (materialExpressiveEnabled(context)) {
      return _measured(
        context,
        MaterialExpressiveScope(
          skipAutofocus: true,
          child: LayoutBuilder(
            builder: (context, constraints) =>
                _expressive(context, constraints.maxWidth),
          ),
        ),
      );
    }
    if (MornyeSettingsForm.of(context) ||
        MornyeSettingsTheme.desktopList(context)) {
      return SettingsFormSegments(
        labels: [for (final option in options) option.label],
        selectedIndex: options.indexWhere((option) => option.value == selected),
        onChanged: (index) => onChanged(options[index].value),
        enabled: enabled,
      );
    }
    if (!context.isMornye) {
      return _measured(
        context,
        LayoutBuilder(
          builder: (context, constraints) =>
              _segmented(context, constraints.maxWidth),
        ),
      );
    }
    return Row(
      children: [
        for (final (index, option) in options.indexed) ...[
          if (index > 0) SizedBox(width: context.tokens.gapSm),
          SettingsChoiceChip(
            expand: true,
            layout: SettingsChipLayout.column,
            icon: option.icon,
            label: option.label,
            isSelected: option.value == selected,
            enabled: enabled,
            onTap: () => onChanged(option.value),
          ),
        ],
      ],
    );
  }

  /// On a tablet or a computer the choice spans its row up to a drawing's
  /// width, centred past it as the drawings are.
  Widget _measured(BuildContext context, Widget choice) =>
      materialWideLayout(context)
      ? Align(
          heightFactor: 1,
          child: ConstrainedBox(
            constraints: const BoxConstraints(
              maxWidth: settingsDrawingMaxWidth,
            ),
            child: choice,
          ),
        )
      : choice;

  /// The labels' widths in [style], unscaled by the choice's own fitting.
  List<double> _labelWidths(BuildContext context, TextStyle? style) {
    final painter = TextPainter(
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
      maxLines: 1,
    );
    final widths = [
      for (final option in options)
        (painter
              ..text = TextSpan(text: option.label, style: style)
              ..layout())
            .width,
    ];
    painter.dispose();
    return widths;
  }

  /// A label at [scale] of its size; at 1 the plain label, as before.
  Widget _label(
    SettingsSegmentOption<T> option,
    TextStyle? style,
    double scale,
  ) {
    if (scale == 1) return Text(option.label);
    final size = style?.fontSize ?? 14;
    return Text(option.label, style: TextStyle(fontSize: size * scale));
  }

  /// Rows of segments, stacked with a small gap when there is more than one.
  Widget _stack(List<Widget> rows) {
    if (rows.length == 1) return rows.single;
    return Semantics(
      container: true,
      label: semanticLabel,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 8,
        children: rows,
      ),
    );
  }

  Widget _expressive(BuildContext context, double width) {
    final resting = restingControlFill(context);
    final index = options.indexWhere((option) => option.value == selected);
    final style = M3ETheme.of(context).typeScale.labelMedium;
    // A small segment pads its label by 16 on each side; an icon and its
    // gap take 26 more.
    final fit = width.isFinite
        ? _SegmentFit.of(
            _labelWidths(context, style),
            icons: [for (final option in options) option.icon == null ? 0 : 26],
            paddings: (16, 8),
            gap: 2,
            width: width,
          )
        : _SegmentFit.single(options.length, 16);
    Widget row(List<int> members, List<double>? widths) {
      final chosen = members.indexOf(index);
      final group = M3EButtonGroup(
        type: M3EButtonGroupType.connected,
        style: M3EButtonStyle.filled,
        // Connected segments get no inflated target; keep 48 dp.
        size: fit.padding == 16
            ? M3EButtonSize.sm.copyWith(height: 48)
            : M3EButtonSize.sm.copyWith(height: 48, hPadding: fit.padding),
        // The default fill can be the colour of the box behind it. An
        // option not picked takes the choice chips' fill.
        decoration: M3EButtonDecoration(
          backgroundColor: WidgetStateProperty.resolveWith(
            (states) =>
                states.contains(WidgetState.selected) ||
                    states.contains(WidgetState.disabled)
                ? null
                : resting,
          ),
        ),
        selectedIndex: chosen < 0 ? null : chosen,
        selectionRequired: true,
        onSelectedIndexChanged: (index) {
          if (index != null) onChanged(options[members[index]].value);
        },
        semanticLabel: fit.rows.length == 1 ? semanticLabel : null,
        actions: [
          for (final (slot, member) in members.indexed)
            M3EButtonGroupAction(
              enabled: enabled,
              // The group's own touch minimum keeps a fixed width from
              // applying, so a segment's width is its floor instead.
              minWidth: widths?[slot],
              icon: options[member].icon == null
                  ? null
                  : AppIcon.adaptive(options[member].icon!, size: 18, fill: 0),
              selectedIcon: options[member].icon == null
                  ? null
                  : AppIcon.adaptive(options[member].icon!, size: 18, fill: 1),
              label: _label(options[member], style, fit.scale),
            ),
        ],
      );
      if (widths == null) return group;
      // Segments sized to their labels lay out at their own widths.
      return OverflowBox(
        fit: OverflowBoxFit.deferToChild,
        minWidth: 0,
        maxWidth: double.infinity,
        alignment: AlignmentDirectional.centerStart,
        child: group,
      );
    }

    return _stack([
      for (final (members, widths) in fit.rows) row(members, widths),
    ]);
  }

  Widget _segmented(BuildContext context, double width) {
    final style = Theme.of(context).textTheme.labelLarge;
    // A segment pads its label by 12 on each side and its border takes 1;
    // an icon and its gap take 26 more.
    final fit = width.isFinite
        ? _SegmentFit.of(
            _labelWidths(context, style),
            icons: [for (final option in options) option.icon == null ? 2 : 28],
            paddings: (12, 6),
            gap: 0,
            width: width,
            equalOnly: true,
          )
        : _SegmentFit.single(options.length, 12);
    return _stack([
      for (final (members, _) in fit.rows)
        SegmentedButton<T>(
          showSelectedIcon: false,
          expandedInsets: EdgeInsets.zero,
          style: fit.padding == 12
              ? null
              : SegmentedButton.styleFrom(
                  padding: EdgeInsets.symmetric(horizontal: fit.padding),
                ),
          emptySelectionAllowed: fit.rows.length > 1,
          segments: [
            for (final member in members)
              ButtonSegment(
                value: options[member].value,
                enabled: enabled,
                label: _label(options[member], style, fit.scale),
                icon: options[member].icon == null
                    ? null
                    : AppIcon(options[member].icon!),
              ),
          ],
          selected: fit.rows.length == 1
              ? {selected}
              : {
                  for (final member in members)
                    if (options[member].value == selected) selected,
                },
          onSelectionChanged: (value) {
            if (value.isNotEmpty) onChanged(value.first);
          },
        ),
    ]);
  }
}

/// How a segmented choice fits its labels into a width without cutting
/// any: equal segments while every label fits, then segments sized to
/// their labels, then a tighter side padding, then labels down to 85 %,
/// then more rows.
class _SegmentFit {
  const _SegmentFit(this.rows, this.scale, this.padding);

  _SegmentFit.single(int count, this.padding)
    : rows = [(List.generate(count, (index) => index), null)],
      scale = 1;

  /// [icons] is the room each option's icon takes beside its label, and
  /// [paddings] the side padding a segment has at rest and at its
  /// tightest.
  factory _SegmentFit.of(
    List<double> labels, {
    required List<double> icons,
    required (double, double) paddings,
    required double gap,
    required double width,
    bool equalOnly = false,
  }) {
    final count = labels.length;
    final (rest, tight) = paddings;
    for (var lines = 1; lines <= count; lines++) {
      final rows = [
        for (var line = 0; line < lines; line++)
          List.generate(
            (count * (line + 1) / lines).ceil() - (count * line / lines).ceil(),
            (slot) => (count * line / lines).ceil() + slot,
          ),
      ];
      bool fits(double padding, double scale) => rows.every((row) {
        final room = width - gap * (row.length - 1);
        final needs = _needs(row, labels, icons, padding, scale);
        return equalOnly
            ? needs.reduce(max) * row.length <= room
            : needs.reduce((a, b) => a + b) <= room;
      });
      // The largest label size, down to half, at which every row fits.
      double scaleAt(double padding) {
        if (fits(padding, 1)) return 1;
        var (low, high) = (0.5, 1.0);
        for (var step = 0; step < 12; step++) {
          final middle = (low + high) / 2;
          (low, high) = fits(padding, middle) ? (middle, high) : (low, middle);
        }
        return low;
      }

      final padding = fits(rest, 1) ? rest : tight;
      final scale = scaleAt(padding);
      if (scale < 0.85 && lines < count) continue;
      return _SegmentFit(
        [
          for (final row in rows)
            (
              row,
              equalOnly
                  ? null
                  : _widths(row, labels, icons, padding, gap, width, scale),
            ),
        ],
        scale,
        padding,
      );
    }
    return _SegmentFit.single(count, rest);
  }

  /// A little room past the measured text, so no glyph meets the edge.
  static const _slack = 4.0;

  /// The narrowest a segment gets: its touch target.
  static const _target = 48.0;

  static List<double> _needs(
    List<int> row,
    List<double> labels,
    List<double> icons,
    double padding,
    double scale,
  ) => [
    for (final i in row)
      max(_target, labels[i] * scale + icons[i] + 2 * padding + _slack),
  ];

  /// Each row's options and, when they cannot share it equally, their
  /// widths.
  final List<(List<int>, List<double>?)> rows;

  /// The size the labels take, 1 when they fit as they are.
  final double scale;

  /// The side padding of each segment.
  final double padding;

  static List<double>? _widths(
    List<int> row,
    List<double> labels,
    List<double> icons,
    double padding,
    double gap,
    double width,
    double scale,
  ) {
    final room = width - gap * (row.length - 1);
    final needs = _needs(row, labels, icons, padding, scale);
    if (needs.every((need) => need <= room / row.length)) return null;
    // What is left past the labels' needs is shared out evenly.
    final spare = (room - needs.reduce((a, b) => a + b)) / row.length;
    return [for (final need in needs) need + max(0.0, spare)];
  }
}

/// A setting with a few short choices: its title and description over a
/// connected choice, keyed by the stored value in [labels].
class SettingsSegmentedRow extends StatelessWidget {
  const SettingsSegmentedRow({
    super.key,
    required this.icon,
    required this.title,
    this.description,
    required this.labels,
    required this.selected,
    required this.onChanged,
    this.enabled = true,
    this.footer,
    this.showDivider = false,
  });

  final IconData icon;
  final String title;
  final String? description;
  final Map<String, String> labels;
  final String selected;
  final ValueChanged<String> onChanged;
  final bool enabled;

  /// A note under the choice, such as a warning about one option.
  final Widget? footer;
  final bool showDivider;

  @override
  Widget build(BuildContext context) {
    if (MornyeSettingsForm.of(context)) {
      final keys = labels.keys.toList();
      return SettingsSearchTarget(
        label: title,
        child: SettingsFormChoiceRow(
          title: title,
          labels: labels.values.toList(),
          selectedIndex: keys.indexOf(selected),
          onChanged: (index) => onChanged(keys[index]),
          note: description,
          footer: footer,
          enabled: enabled,
        ),
      );
    }
    final colorScheme = Theme.of(context).colorScheme;
    // Mornye rows carry no icon; the title starts at the row edge.
    final showIcon = !context.isMornye;
    final choice = context.isMornye
        ? MornyeSegmentedControl(
            labels: labels.values.toList(),
            selectedIndex: labels.keys.toList().indexOf(selected),
            onChanged: (index) => onChanged(labels.keys.elementAt(index)),
            samplesBackdrop: false,
          )
        : SettingsSegmentedChoice<String>(
            selected: selected,
            onChanged: onChanged,
            semanticLabel: title,
            options: [
              for (final MapEntry(:key, :value) in labels.entries)
                SettingsSegmentOption(value: key, label: value),
            ],
          );
    // A computer sets the choice at the row's end, beside its title, unless
    // the window is narrow.
    final control = IgnorePointer(
      ignoring: !enabled,
      child: ExcludeSemantics(excluding: !enabled, child: choice),
    );
    Widget row(bool beside) => Opacity(
      opacity: enabled ? 1 : 0.5,
      child: Padding(
        padding: EdgeInsets.symmetric(
          horizontal: context.tokens.rowPaddingH,
          vertical: context.tokens.rowPaddingVCompact,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                if (showIcon) ...[
                  AppIcon(
                    icon,
                    color: enabled
                        ? colorScheme.onSurfaceVariant
                        : colorScheme.outline,
                    size: 24,
                  ),
                  SizedBox(width: context.tokens.rowIconGap),
                ],
                _rowLabels(
                  context,
                  title: title,
                  subtitle: description,
                  disabled: !enabled,
                  segmented: true,
                ),
                if (beside) ...[
                  const SizedBox(width: 12),
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 420),
                    child: IntrinsicWidth(child: control),
                  ),
                ],
              ],
            ),
            if (!beside) ...[const SizedBox(height: 12), control],
            if (footer != null) ...[SizedBox(height: beside ? 6 : 12), footer!],
          ],
        ),
      ),
    );
    final content = MornyeSettingsTheme.desktopList(context)
        ? LayoutBuilder(
            builder: (context, constraints) => row(constraints.maxWidth >= 560),
          )
        : row(false);
    return SettingsSearchTarget(
      label: title,
      child: _rowWithDivider(
        context,
        showIcon: showIcon,
        showDivider: showDivider,
        child: content,
      ),
    );
  }
}

/// Lays out [SettingsChoiceChip]s in an even grid that reflows by width.
class SettingsChoiceGrid extends StatelessWidget {
  const SettingsChoiceGrid({super.key, required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    // The form stacks its radio buttons, as a native radio group does.
    if (MornyeSettingsForm.of(context)) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: children,
      );
    }
    final spacing = context.tokens.gapSm;
    if (MornyeSettingsTheme.desktopList(context)) {
      // A computer's capsules keep their own width and wrap from the edge.
      return LayoutBuilder(
        builder: (context, constraints) => SizedBox(
          width: constraints.maxWidth,
          child: Wrap(spacing: 8, runSpacing: 8, children: children),
        ),
      );
    }
    return LayoutBuilder(
      builder: (context, constraints) {
        final columns = (constraints.maxWidth / 320).floor().clamp(2, 4);
        final chipWidth =
            (constraints.maxWidth - spacing * (columns - 1)) / columns;
        // Full width even with one chip, so the row around it does not
        // shrink to its text. A label on two lines makes its whole row tall.
        return SizedBox(
          width: constraints.maxWidth,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            spacing: spacing,
            children: [
              for (var start = 0; start < children.length; start += columns)
                IntrinsicHeight(
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    spacing: spacing,
                    children: [
                      for (final child in children.skip(start).take(columns))
                        SizedBox(width: chipWidth, child: child),
                    ],
                  ),
                ),
            ],
          ),
        );
      },
    );
  }
}

/// Tone of a [SettingsInfoCard].
enum SettingsInfoTone { neutral, warning, error }

/// Inline explanatory or warning callout inside a settings page.
class SettingsInfoCard extends StatelessWidget {
  const SettingsInfoCard({
    super.key,
    required this.message,
    this.icon,
    this.title,
    this.tone = SettingsInfoTone.neutral,
    this.action,
    this.margin,
    this.glass = false,
  });

  final String message;
  final IconData? icon;
  final String? title;
  final SettingsInfoTone tone;

  /// Optional trailing action, e.g. a retry or "grant permission" button.
  final Widget? action;

  final EdgeInsetsGeometry? margin;

  /// Uses the shared glass surface in Mornye without changing Material cards.
  final bool glass;

  /// The desktop form's note: a small glyph in the tone's color, the title
  /// and message as plain text on the control column, without a card.
  Widget _formNote(BuildContext context) {
    final note = _plainNote(context);
    // Inside a form group the row is on the control column already.
    if (SettingsFormLabelColumn.maybeOf(context) != null) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 5),
        child: note,
      );
    }
    return LayoutBuilder(
      builder: (context, constraints) {
        final column = settingsFormColumn(constraints.maxWidth);
        return Padding(
          padding: EdgeInsetsDirectional.fromSTEB(
            column.controls,
            8,
            column.right,
            8,
          ),
          child: note,
        );
      },
    );
  }

  /// The note with no card: a small glyph in the tone's color before the
  /// title and message.
  Widget _plainNote(
    BuildContext context, {
    Color? messageColor,
    TextStyle? messageStyle,
  }) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final icon = this.icon;
    final title = this.title;
    final action = this.action;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (icon != null) ...[
          Padding(
            padding: const EdgeInsets.only(top: 1),
            child: AppIcon.adaptive(
              icon,
              size: 14,
              color: switch (tone) {
                SettingsInfoTone.neutral => colorScheme.onSurfaceVariant,
                SettingsInfoTone.warning when isDesktopPlatform =>
                  colorScheme.tertiary,
                SettingsInfoTone.warning => MornyeTheme.warningColor(context),
                SettingsInfoTone.error => colorScheme.error,
              },
            ),
          ),
          const SizedBox(width: 6),
        ],
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              if (title != null)
                Text(
                  title,
                  style: theme.textTheme.bodyLarge?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
              Text(
                message,
                style: (messageStyle ?? theme.textTheme.bodyMedium)?.copyWith(
                  color: messageColor,
                ),
              ),
              if (action != null) ...[
                const SizedBox(height: 6),
                Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: action,
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }

  /// A Mornye touch page: a note is plain text on the row text's edge, as an
  /// iOS group's footer; a warning or an error is a group of its own, with
  /// only its glyph in color.
  Widget _touchNote(BuildContext context) {
    final tokens = context.tokens;
    final note = _plainNote(
      context,
      messageColor: Theme.of(context).colorScheme.onSurfaceVariant,
      messageStyle: Theme.of(context).textTheme.bodySmall,
    );
    final outer = (margin ?? EdgeInsets.symmetric(vertical: tokens.gapXs))
        .resolve(Directionality.of(context));
    final vertical = EdgeInsets.only(top: outer.top, bottom: outer.bottom);
    // A margin without sides comes from a page that insets the note itself.
    final placed = margin != null && outer.horizontal == 0;
    if (tone != SettingsInfoTone.neutral) {
      return Padding(
        padding: vertical,
        child: SettingsGroup(
          margin: placed ? EdgeInsets.zero : null,
          children: [
            Padding(padding: EdgeInsets.all(tokens.gapLg), child: note),
          ],
        ),
      );
    }
    return LayoutBuilder(
      builder: (context, constraints) => Padding(
        padding:
            vertical +
            EdgeInsets.symmetric(
              horizontal:
                  (placed
                      ? 0
                      : settingsHorizontalInset(
                          context,
                          constraints.maxWidth,
                        )) +
                  tokens.rowPaddingH,
              vertical: tokens.gapSm,
            ),
        child: note,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (MornyeSettingsForm.of(context)) return _formNote(context);
    if (MornyeSettingsTheme.desktopList(context)) {
      // A computer's note is plain text under the rows it explains.
      final edge =
          MornyeSettingsTheme.desktopColumnEdge + context.tokens.rowPaddingH;
      return Padding(
        padding: EdgeInsets.symmetric(horizontal: edge, vertical: 8),
        child: _plainNote(
          context,
          messageColor: Theme.of(context).colorScheme.onSurfaceVariant,
        ),
      );
    }
    if (context.isMornye && !isDesktopPlatform) return _touchNote(context);
    final tokens = context.tokens;
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    // Material uses the solid container with its paired on-color, so the
    // text keeps its contrast; Mornye keeps its softer fills.
    final mornye = context.isMornye;
    final (background, foreground) = switch (tone) {
      SettingsInfoTone.neutral => (
        mornye
            ? colorScheme.surfaceContainerHighest.withValues(alpha: 0.5)
            // A phone's note takes the fill of the groups around it.
            : materialPhoneLayout(context)
            ? settingsGroupColor(context)
            : colorScheme.surfaceContainerHigh,
        colorScheme.onSurfaceVariant,
      ),
      SettingsInfoTone.warning => (
        mornye
            ? colorScheme.tertiaryContainer.withValues(alpha: 0.5)
            : colorScheme.tertiaryContainer,
        colorScheme.onTertiaryContainer,
      ),
      SettingsInfoTone.error => (
        mornye
            ? colorScheme.errorContainer.withValues(alpha: 0.6)
            : colorScheme.errorContainer,
        colorScheme.onErrorContainer,
      ),
    };

    final useGlass = glass && mornye;
    final textColor = useGlass ? colorScheme.onSurface : foreground;
    final content = Padding(
      padding: EdgeInsets.all(tokens.gapLg),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (icon != null) ...[
            AppIcon.adaptive(
              icon!,
              size: 20,
              color: useGlass ? colorScheme.primary : foreground,
            ),
            SizedBox(width: tokens.gapMd),
          ],
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                if (title != null) ...[
                  Text(
                    title!,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: textColor,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  SizedBox(height: tokens.gapXs),
                ],
                Text(
                  message,
                  style: theme.textTheme.bodySmall?.copyWith(color: textColor),
                ),
                if (action != null) ...[
                  SizedBox(height: tokens.gapSm),
                  Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: action!,
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
    final card = useGlass
        ? MornyeGlassPanel.overlay(child: content)
        : DecoratedBox(
            decoration: BoxDecoration(
              color: background,
              borderRadius: tokens.borderRadiusCard,
            ),
            child: content,
          );
    final resolved =
        (margin ??
                EdgeInsets.symmetric(
                  horizontal: tokens.gapLg,
                  vertical: tokens.gapXs,
                ))
            .resolve(Directionality.of(context));
    // Wide layouts center groups; the card keeps the same edges.
    return LayoutBuilder(
      builder: (context, constraints) {
        final wide =
            settingsHorizontalInset(context, constraints.maxWidth) - 16;
        return Padding(
          padding: resolved.copyWith(
            left: resolved.left + wide,
            right: resolved.right + wide,
          ),
          child: card,
        );
      },
    );
  }
}
