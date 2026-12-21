import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart' show ValueListenable, listEquals;
import 'package:flutter/scheduler.dart' show SchedulerBinding;
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/theme/app_motion.dart';
import 'package:mornye/utils/adaptive_layout.dart';
import 'package:mornye/widgets/app_choice_chip.dart' show AppChoiceChipGroup;
import 'package:mornye/widgets/app_icon.dart';
import 'package:mornye/widgets/app_sliver_header.dart';
import 'package:mornye/widgets/desktop/compact_menu.dart' show CompactMenuPress;
import 'package:mornye/widgets/desktop/context_menu.dart'
    show ContextMenuAction;
import 'package:mornye/widgets/desktop/desktop_top_row.dart';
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

/// The buttons and search field a page hands a Material computer's toolbar.
@immutable
class RadioTabTools {
  const RadioTabTools({required this.buttons, required this.search});

  final List<Widget> buttons;
  final Widget? search;
}

/// Where a page of a Material computer's Radio tab hands over its tools.
class RadioTabToolsSlot extends InheritedWidget {
  const RadioTabToolsSlot({
    super.key,
    required this.tools,
    required super.child,
  });

  final ValueNotifier<RadioTabTools?> tools;

  @override
  bool updateShouldNotify(RadioTabToolsSlot oldWidget) =>
      tools != oldWidget.tools;
}

/// The header of a Radio tab page on a computer. Mornye: one pinned toolbar
/// with the page switcher in the middle and [buttons], then [search], at
/// the end, as a Library section's toolbar, over the large title. Material:
/// the tab holds the title and the row of pills over its pages, and the
/// page hands [search] and [buttons] to the row's end. Empty elsewhere,
/// where the page keeps its own search row.
List<Widget> radioTabHeader(
  BuildContext context, {
  List<Widget> buttons = const [],
  Widget? search,
}) {
  if (!inRadioTabToolbar(context)) return const [];
  if (!context.isMornye) {
    final slot = context.getInheritedWidgetOfExactType<RadioTabToolsSlot>();
    if (slot == null) return const [];
    return [
      SliverToBoxAdapter(
        child: _ToolsHandOver(
          slot: slot.tools,
          tools: RadioTabTools(buttons: buttons, search: search),
        ),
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
class RadioTabPills extends StatefulWidget {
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
  State<RadioTabPills> createState() => _RadioTabPillsState();
}

class _RadioTabPillsState extends State<RadioTabPills> {
  late List<GlobalKey> _keys = _keysFor(widget.labels);

  static List<GlobalKey> _keysFor(List<String> labels) => [
    for (final _ in labels) GlobalKey(),
  ];

  @override
  void didUpdateWidget(RadioTabPills oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.labels.length != oldWidget.labels.length) {
      _keys = _keysFor(widget.labels);
    }
    final selected = widget.selected;
    if (selected == oldWidget.selected) return;
    final forward = selected > oldWidget.selected;
    // A row too narrow for every pill scrolls the chosen one into view.
    SchedulerBinding.instance.addPostFrameCallback((_) {
      final pill = _keys.elementAtOrNull(selected)?.currentContext;
      final position = pill == null ? null : Scrollable.maybeOf(pill)?.position;
      final box = pill?.findRenderObject();
      if (!mounted || position == null || box == null) return;
      if (position.axis != Axis.horizontal) return;
      final ease = AppMotion.effects(
        context,
        const AppMotionSpec(Duration.zero, Curves.linear),
      );
      unawaited(
        position.ensureVisible(
          box,
          duration: ease.duration,
          curve: ease.curve,
          alignmentPolicy: forward
              ? ScrollPositionAlignmentPolicy.keepVisibleAtEnd
              : ScrollPositionAlignmentPolicy.keepVisibleAtStart,
        ),
      );
    });
  }

  // A tap's chosen fill travels to the new pill; a swipe's follows it.
  @override
  Widget build(BuildContext context) => AppChoiceChipGroup(
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final (index, label) in widget.labels.indexed)
          KeyedSubtree(
            key: _keys[index],
            child: LibraryPill(
              key: ValueKey('radio-page-pill-$index'),
              label: label,
              selection: widget.selection(index),
              selected: widget.selected == index,
              onTap: () => widget.onSelected(index),
            ),
          ),
      ],
    ),
  );
}

/// Hands [tools] to the toolbar after each build of its page, which the
/// toolbar above the pages cannot rebuild in.
class _ToolsHandOver extends StatefulWidget {
  const _ToolsHandOver({required this.slot, required this.tools});

  final ValueNotifier<RadioTabTools?> slot;
  final RadioTabTools tools;

  @override
  State<_ToolsHandOver> createState() => _ToolsHandOverState();
}

class _ToolsHandOverState extends State<_ToolsHandOver> {
  @override
  Widget build(BuildContext context) {
    final ValueNotifier<RadioTabTools?> slot = widget.slot;
    final tools = widget.tools;
    SchedulerBinding.instance.addPostFrameCallback((_) {
      if (mounted) slot.value = tools;
    });
    return const SizedBox.shrink();
  }
}

/// A Material computer's Radio header, held over the pages: the large title,
/// then one row with the pills at the start and the shown page's [tools] at
/// the end, which crossfade as a page changes. The pills follow
/// [RadioTabScope].
class MaterialRadioTabBar extends StatelessWidget {
  const MaterialRadioTabBar({super.key, required this.tools});

  final ValueListenable<RadioTabTools?> tools;

  @override
  Widget build(BuildContext context) => CustomScrollView(
    shrinkWrap: true,
    primary: false,
    physics: const NeverScrollableScrollPhysics(),
    slivers: [
      AppSliverHeader.tabRoot(
        title: context.l10n.navRadio,
        alignToContent: true,
      ),
      SliverToBoxAdapter(child: _MaterialRadioToolbar(tools: tools)),
    ],
  );
}

/// A Material computer's row under the title. A narrow pane narrows the
/// search; one too narrow for the pills beside it sets the tools on a line
/// of their own, as a phone does.
class _MaterialRadioToolbar extends StatelessWidget {
  const _MaterialRadioToolbar({required this.tools});

  final ValueListenable<RadioTabTools?> tools;

  static const double _searchWidth = 320;
  static const double _narrowSearchWidth = 220;

  /// The row's height: the tonal buttons'.
  static const double _height = 40;

  /// The most any page's buttons take after the search: two and their gaps.
  static const double _buttonsReserve = 8 + 2 * _height + 8;

  /// The most any page's tools take beside the pills. Fixed, so a page
  /// change never moves them to another line.
  static const double _toolsReserve = 12 + _narrowSearchWidth + _buttonsReserve;

  /// The pills' width as [LibraryPill] sets them: each label with 16 on
  /// each side and 4 of the gap beyond.
  static double _pillsWidth(BuildContext context, List<String> labels) {
    final style = Theme.of(context).textTheme.labelLarge;
    var width = 0.0;
    for (final label in labels) {
      final painter = TextPainter(
        text: TextSpan(text: label, style: style),
        textDirection: Directionality.of(context),
        textScaler: MediaQuery.textScalerOf(context),
        maxLines: 1,
      )..layout();
      width += painter.width + 40;
      painter.dispose();
    }
    return width;
  }

  @override
  Widget build(BuildContext context) {
    final scope = RadioTabScope._of(context)!;
    final inset = wideListInset(context);
    final motion = AppMotion.effects(
      context,
      const AppMotionSpec(Duration.zero, Curves.linear),
    );
    final pills = SingleChildScrollView(
      key: const ValueKey('radio-page-pills'),
      scrollDirection: Axis.horizontal,
      child: RadioTabPills(
        labels: scope.labels,
        selected: scope.selected,
        selection: (index) => index == scope.selected ? 1 : 0,
        onSelected: scope.onSelected,
      ),
    );
    Widget switcher({required bool beside, required double searchWidth}) =>
        ValueListenableBuilder<RadioTabTools?>(
          valueListenable: tools,
          // Keyed by page: a page's tools arriving or changing update in
          // place, and only a page change crossfades them.
          builder: (context, tools, _) => AnimatedSwitcher(
            duration: motion.duration,
            switchInCurve: motion.curve,
            switchOutCurve: motion.curve,
            layoutBuilder: (current, previous) => Stack(
              alignment: beside
                  ? AlignmentDirectional.centerEnd
                  : AlignmentDirectional.centerStart,
              children: [...previous, ?current],
            ),
            child: KeyedSubtree(
              key: ValueKey(scope.selected),
              child: tools == null
                  ? const SizedBox(height: _height)
                  : _tools(tools, beside: beside, searchWidth: searchWidth),
            ),
          ),
        );
    return Padding(
      // Pills carry 4 of their gap on each side.
      padding: EdgeInsetsDirectional.fromSTEB(12 + inset, 4, 16 + inset, 4),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final width = constraints.maxWidth;
          if (width >= _pillsWidth(context, scope.labels) + _toolsReserve) {
            return Row(
              children: [
                Expanded(child: pills),
                switcher(
                  beside: true,
                  searchWidth: width >= 760 ? _searchWidth : _narrowSearchWidth,
                ),
              ],
            );
          }
          // The tools start under the first pill's edge.
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              pills,
              Padding(
                padding: const EdgeInsetsDirectional.fromSTEB(4, 4, 0, 4),
                child: switcher(
                  beside: false,
                  searchWidth: math.min(
                    _searchWidth,
                    width - 4 - _buttonsReserve,
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _tools(
    RadioTabTools tools, {
    required bool beside,
    required double searchWidth,
  }) {
    final search = tools.search;
    return SizedBox(
      height: _height,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (search != null) ...[
            if (beside) const SizedBox(width: 12),
            SizedBox(width: searchWidth, child: search),
          ],
          if (tools.buttons.isNotEmpty) ...[
            const SizedBox(width: 8),
            HeaderToolbarGroup(children: tools.buttons),
          ],
        ],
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
  static const double _narrowSearchWidth = 100;

  /// Room between the toolbar's buttons.
  static const double _gap = 9;

  /// Equal segments as wide as the longest label, with room around it or
  /// just enough to read.
  static ({double wide, double snug}) _switcherWidths(
    BuildContext context,
    List<String> labels,
  ) {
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
    final wide = (labels.length * (widest + 32) + 6).clamp(240.0, 480.0);
    return (wide: wide, snug: math.min(wide, labels.length * (widest + 8) + 6));
  }

  @override
  Widget build(BuildContext context) {
    final scope = RadioTabScope._of(context)!;
    final colorScheme = Theme.of(context).colorScheme;
    final search = this.search;
    final switcher = _switcherWidths(context, scope.labels);
    final buttonRoom = DesktopWindowButtonRoom.trailingOf(context);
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
            delegate: _RadioTabToolbarLayout(
              Directionality.of(context),
              end: math.max(8, buttonRoom),
              // Beside the window buttons a narrow window has no room for
              // the wide segments and the tools.
              narrowing: buttonRoom == 0
                  ? null
                  : (
                      snug: switcher.snug,
                      tools:
                          buttons.length * (36 + _gap) +
                          (search == null ? 0 : _narrowSearchWidth),
                    ),
            ),
            children: [
              LayoutId(
                id: _Slot.switcher,
                child: SizedBox(
                  width: switcher.wide,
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
  _RadioTabToolbarLayout(
    this.direction, {
    required this.end,
    required this.narrowing,
  });

  final TextDirection direction;

  /// The edges and gap of the desktop toolbar. Its end also clears the
  /// window buttons where the page has them.
  final double end;
  static const double _start = 17;
  static const double _gap = 12;

  /// The narrowest switcher that keeps its labels, and the room the tools
  /// need beside it. Null leaves the switcher its width.
  final ({double snug, double tools})? narrowing;

  @override
  void performLayout(Size size) {
    final bar = math.max(0.0, size.width - _start - end);
    final narrowing = this.narrowing;
    final switcher = layoutChild(
      _Slot.switcher,
      BoxConstraints.loose(
        narrowing == null
            ? size
            : Size(
                math.max(
                  math.min(narrowing.snug, bar),
                  bar - _gap - narrowing.tools,
                ),
                size.height,
              ),
      ),
    );
    final room = math.max(0.0, bar - switcher.width - _gap);
    final tools = layoutChild(
      _Slot.tools,
      BoxConstraints.loose(Size(room, size.height)),
    );
    final toolsStart = size.width - end - tools.width;
    var start = (size.width - switcher.width) / 2;
    if (tools.width > 0 && start + switcher.width + _gap > toolsStart) {
      start = math.max(_start, toolsStart - _gap - switcher.width);
    } else if (narrowing != null) {
      start = math.min(start, _start + bar - switcher.width);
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
      Offset(rtl ? end : toolsStart, (size.height - tools.height) / 2),
    );
  }

  @override
  bool shouldRelayout(_RadioTabToolbarLayout oldDelegate) =>
      direction != oldDelegate.direction ||
      end != oldDelegate.end ||
      narrowing != oldDelegate.narrowing;
}
