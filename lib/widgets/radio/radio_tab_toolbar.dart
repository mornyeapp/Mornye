import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart' show listEquals;
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/utils/adaptive_layout.dart';
import 'package:mornye/widgets/app_icon.dart';
import 'package:mornye/widgets/app_sliver_header.dart';
import 'package:mornye/widgets/desktop/compact_menu.dart' show CompactMenuPress;
import 'package:mornye/widgets/desktop/context_menu.dart'
    show ContextMenuAction;
import 'package:mornye/widgets/desktop/desktop_window.dart'
    show desktopWindowActive;
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/widgets/header_toolbar_actions.dart'
    show HeaderToolbarGroup, showHeaderMenu;
import 'package:mornye/widgets/library_view_toggle.dart' show LibraryPill;
import 'package:mornye/widgets/mornye_chrome.dart';

/// Set by the Radio tab on a computer. Each of its pages then leads with
/// [radioTabHeader], whose toolbar holds the page switcher.
class RadioTabScope extends InheritedWidget {
  const RadioTabScope({
    super.key,
    required this.labels,
    required this.selected,
    required this.onSelected,
    required super.child,
  });

  final List<String> labels;
  final int selected;
  final ValueChanged<int> onSelected;

  static RadioTabScope? _of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<RadioTabScope>();

  @override
  bool updateShouldNotify(RadioTabScope oldWidget) =>
      selected != oldWidget.selected || !listEquals(labels, oldWidget.labels);
}

/// Whether [context] is in a computer's Radio tab, whose toolbar holds the
/// page's buttons and search.
bool inRadioTabToolbar(BuildContext context) =>
    context.getInheritedWidgetOfExactType<RadioTabScope>() != null;

/// The header of a Radio tab page on a computer. Mornye: one pinned toolbar
/// with the page switcher in the middle and [buttons], then [search], at
/// the end, as a Library section's toolbar, over the large title. Material:
/// the large title, then one row with the switcher's pills at the start and
/// [search] and [buttons] at the end. Empty elsewhere, where the page keeps
/// its own search row.
List<Widget> radioTabHeader(
  BuildContext context, {
  List<Widget> buttons = const [],
  Widget? search,
}) {
  if (!inRadioTabToolbar(context)) return const [];
  if (!context.isMornye) {
    return [
      AppSliverHeader.tabRoot(
        title: context.l10n.navRadio,
        alignToContent: true,
      ),
      SliverToBoxAdapter(
        child: _MaterialRadioToolbar(buttons: buttons, search: search),
      ),
    ];
  }
  return [
    AppSliverHeader.tabRoot(
      title: context.l10n.navRadio,
      alignToContent: true,
      // Lined up with Home's title.
      contentInset: homeContentInset(context),
      desktopToolbar: _RadioTabToolbar(buttons: buttons, search: search),
    ),
  ];
}

/// The Radio tab's pages as pills, as a Material phone switches them:
/// [selection] gives each pill's fill, 1 on the shown page.
class RadioTabPills extends StatelessWidget {
  const RadioTabPills({
    super.key,
    required this.labels,
    required this.selected,
    required this.selection,
    required this.onSelected,
  });

  final List<String> labels;
  final int selected;
  final double Function(int index) selection;
  final ValueChanged<int> onSelected;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      for (final (index, label) in labels.indexed)
        LibraryPill(
          key: ValueKey('radio-page-pill-$index'),
          label: label,
          selection: selection(index),
          selected: selected == index,
          onTap: () => onSelected(index),
        ),
    ],
  );
}

/// A Material computer's row under the title: the pills at the start, the
/// search and the page's buttons at the end. A narrow pane scrolls the pills
/// and narrows the search.
class _MaterialRadioToolbar extends StatelessWidget {
  const _MaterialRadioToolbar({required this.buttons, required this.search});

  final List<Widget> buttons;
  final Widget? search;

  /// The search field's width, and its width in a narrow pane.
  static const double _searchWidth = 320;
  static const double _narrowSearchWidth = 220;

  @override
  Widget build(BuildContext context) {
    final scope = RadioTabScope._of(context)!;
    final inset = wideListInset(context);
    final search = this.search;
    return Padding(
      // Pills carry 4 of their gap on each side.
      padding: EdgeInsetsDirectional.fromSTEB(12 + inset, 4, 16 + inset, 4),
      child: LayoutBuilder(
        builder: (context, constraints) => Row(
          children: [
            Expanded(
              child: SingleChildScrollView(
                key: const ValueKey('radio-page-pills'),
                scrollDirection: Axis.horizontal,
                child: RadioTabPills(
                  labels: scope.labels,
                  selected: scope.selected,
                  selection: (index) => index == scope.selected ? 1 : 0,
                  onSelected: scope.onSelected,
                ),
              ),
            ),
            if (search != null) ...[
              const SizedBox(width: 12),
              SizedBox(
                width: constraints.maxWidth >= 760
                    ? _searchWidth
                    : _narrowSearchWidth,
                child: search,
              ),
            ],
            if (buttons.isNotEmpty) ...[
              const SizedBox(width: 8),
              HeaderToolbarGroup(children: buttons),
            ],
          ],
        ),
      ),
    );
  }
}

/// The toolbar's More button: [groups] open under it as it is pressed.
class RadioToolbarMoreButton extends StatelessWidget {
  const RadioToolbarMoreButton({super.key, required this.groups});

  /// The menu's rows, given the button to anchor submenus to.
  final List<List<ContextMenuAction>> Function(BuildContext button) groups;

  @override
  Widget build(BuildContext context) => Builder(
    builder: (button) => CompactMenuPress(
      onOpen: () => unawaited(showHeaderMenu(button, groups: groups(button))),
      builder: (context, onPressed) => IconButton(
        tooltip: MaterialLocalizations.of(context).moreButtonTooltip,
        icon: const AppIcon.adaptive(Icons.more_horiz),
        onPressed: onPressed,
      ),
    ),
  );
}

enum _Slot { switcher, tools }

class _RadioTabToolbar extends StatelessWidget {
  const _RadioTabToolbar({required this.buttons, required this.search});

  final List<Widget> buttons;
  final Widget? search;

  /// The search field's width, as on the Library sections' toolbars.
  static const double _searchWidth = 220;

  /// Room between the toolbar's buttons.
  static const double _gap = 9;

  /// Equal segments as wide as the longest label with room around it.
  static double _switcherWidth(BuildContext context, List<String> labels) {
    final style = Theme.of(
      context,
    ).textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w600);
    var widest = 0.0;
    for (final label in labels) {
      final painter = TextPainter(
        text: TextSpan(text: label, style: style),
        maxLines: 1,
        textDirection: Directionality.of(context),
        textScaler: MediaQuery.textScalerOf(context),
      )..layout();
      widest = math.max(widest, painter.width);
      painter.dispose();
    }
    return (labels.length * (widest + 32) + 6).clamp(240.0, 480.0);
  }

  @override
  Widget build(BuildContext context) {
    final scope = RadioTabScope._of(context)!;
    final colorScheme = Theme.of(context).colorScheme;
    final search = this.search;
    final tools = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final (index, button) in buttons.indexed) ...[
          if (index > 0) const SizedBox(width: _gap),
          button,
        ],
        if (search != null) ...[
          if (buttons.isNotEmpty) const SizedBox(width: _gap),
          Flexible(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: _searchWidth),
              child: search,
            ),
          ),
        ],
      ],
    );
    return ValueListenableBuilder<bool>(
      valueListenable: desktopWindowActive,
      // No tooltips, as on the other toolbars: a hover delay that never
      // ends keeps the labels for screen readers.
      builder: (context, active, _) => TooltipTheme(
        data: TooltipTheme.of(
          context,
        ).copyWith(waitDuration: const Duration(days: 1)),
        child: IconButtonTheme(
          data: IconButtonThemeData(
            style: MornyeToolbarDisc.style(colorScheme, active: active),
          ),
          child: CustomMultiChildLayout(
            delegate: _RadioTabToolbarLayout(Directionality.of(context)),
            children: [
              LayoutId(
                id: _Slot.switcher,
                child: SizedBox(
                  width: _switcherWidth(context, scope.labels),
                  child: MornyeSegmentedControl(
                    labels: scope.labels,
                    selectedIndex: scope.selected,
                    compact: true,
                    onChanged: scope.onSelected,
                  ),
                ),
              ),
              LayoutId(id: _Slot.tools, child: tools),
            ],
          ),
        ),
      ),
    );
  }
}

/// The switcher in the middle of the toolbar and the page's tools at its
/// end. A narrow window moves the switcher toward the start, then narrows
/// the search field.
class _RadioTabToolbarLayout extends MultiChildLayoutDelegate {
  _RadioTabToolbarLayout(this.direction);

  final TextDirection direction;

  /// The edges and gap of the desktop toolbar.
  static const double _start = 17;
  static const double _end = 8;
  static const double _gap = 12;

  @override
  void performLayout(Size size) {
    final switcher = layoutChild(_Slot.switcher, BoxConstraints.loose(size));
    final room = math.max(
      0.0,
      size.width - _start - switcher.width - _gap - _end,
    );
    final tools = layoutChild(
      _Slot.tools,
      BoxConstraints.loose(Size(room, size.height)),
    );
    final toolsStart = size.width - _end - tools.width;
    var start = (size.width - switcher.width) / 2;
    if (tools.width > 0 && start + switcher.width + _gap > toolsStart) {
      start = math.max(_start, toolsStart - _gap - switcher.width);
    }
    final rtl = direction == TextDirection.rtl;
    positionChild(
      _Slot.switcher,
      Offset(
        rtl ? size.width - start - switcher.width : start,
        (size.height - switcher.height) / 2,
      ),
    );
    positionChild(
      _Slot.tools,
      Offset(rtl ? _end : toolsStart, (size.height - tools.height) / 2),
    );
  }

  @override
  bool shouldRelayout(_RadioTabToolbarLayout oldDelegate) =>
      direction != oldDelegate.direction;
}
