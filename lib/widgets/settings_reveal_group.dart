import 'dart:math' as math;

import 'package:flutter/rendering.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/theme/app_motion.dart';
import 'package:mornye/theme/app_tokens.dart';
import 'package:mornye/widgets/app_icon.dart';
import 'package:mornye/widgets/settings_group.dart';
import 'package:mornye/widgets/settings_previews.dart';

/// The row a Settings search result is looking for on this page, or null
/// when the page was not opened from search.
String? settingsSearchTargetOf(BuildContext context) => context
    .findAncestorWidgetOfExactType<SettingsSearchHighlightScope>()
    ?.targetLabel;

/// The search label of a standard settings row, or null for a custom one.
String? settingsRowLabel(Widget row) => switch (row) {
  SettingsItem(:final title) => title,
  SettingsSwitchItem(:final title) => title,
  SettingsSegmentedRow(:final title) => title,
  SettingsSearchTarget(:final label) => label,
  SettingsReveal(:final label, :final child) =>
    label ?? settingsRowLabel(child),
  KeyedSubtree(:final child) => settingsRowLabel(child),
  _ => null,
};

/// A row that only matters while [visible], such as an option of a switch
/// that is off. In a [SettingsRevealGroup] it joins the run in place with
/// motion; elsewhere it grows and shrinks on its own. A Settings search that
/// lands on it shows it anyway, as the page did before it hid.
class SettingsReveal extends StatefulWidget {
  const SettingsReveal({
    super.key,
    required this.visible,
    this.label,
    required this.child,
  });

  final bool visible;

  /// The search label of a custom [child] that [settingsRowLabel] cannot read.
  final String? label;
  final Widget child;

  @override
  State<SettingsReveal> createState() => _SettingsRevealState();
}

bool _shows(SettingsReveal row, String? target) =>
    row.visible || (target != null && settingsRowLabel(row) == target);

class _SettingsRevealState extends State<SettingsReveal>
    with SingleTickerProviderStateMixin {
  late final String? _target = settingsSearchTargetOf(context);
  late final AnimationController _controller = AnimationController(
    vsync: this,
    value: _shows(widget, _target) ? 1 : 0,
  )..addStatusListener(_settled);

  void _settled(AnimationStatus status) {
    if (status.isDismissed && mounted) setState(() {});
  }

  @override
  void didUpdateWidget(SettingsReveal oldWidget) {
    super.didUpdateWidget(oldWidget);
    final visible = _shows(widget, _target);
    if (_shows(oldWidget, _target) != visible) {
      _animate(_controller, context, visible);
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!_shows(widget, _target) && _controller.isDismissed) {
      return const SizedBox.shrink();
    }
    return _RevealTransition(animation: _controller, child: widget.child);
  }
}

/// Moves [controller] to shown or hidden on the surface spring, which plays
/// at the animation speed setting and jumps with reduced motion.
void _animate(
  AnimationController controller,
  BuildContext context,
  bool visible,
) {
  final motion = AppMotion.surface(context);
  if (motion.duration == Duration.zero) {
    controller.value = visible ? 1 : 0;
  } else if (visible) {
    controller.animateTo(1, duration: motion.duration, curve: motion.curve);
  } else {
    // Backwards, so the controller ends dismissed and the row leaves.
    controller.animateBack(0, duration: motion.duration, curve: motion.leaving);
  }
}

class _RevealTransition extends StatelessWidget {
  const _RevealTransition({
    super.key,
    required this.animation,
    required this.child,
  });

  final AnimationController animation;
  final Widget child;

  // One tree shape at every value, so a row keeps its state as it settles.
  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: animation,
    child: child,
    builder: (context, child) {
      // A spring can pass its ends; the row never grows past its height.
      final shown = animation.value.clamp(0.0, 1.0);
      return ClipRect(
        clipBehavior: shown < 1 ? Clip.hardEdge : Clip.none,
        child: Align(
          alignment: Alignment.topCenter,
          heightFactor: shown,
          child: Opacity(opacity: shown, child: child),
        ),
      );
    },
  );
}

/// A connected settings group whose dependent rows ([SettingsReveal]) slide
/// in and out in place, and whose [advanced] rows wait behind one quiet
/// Advanced row. Advanced starts closed on every visit, and open when a
/// Settings search lands on one of its rows.
///
/// Keep the list's shape stable: wrap a conditional row in a
/// [SettingsReveal] instead of leaving it out, or give it a key.
class SettingsRevealGroup extends StatefulWidget {
  const SettingsRevealGroup({
    super.key,
    this.children = const [],
    this.advanced = const [],
    this.advancedLabels = const [],
  });

  final List<Widget> children;

  /// Rare or technical rows, shown after the Advanced row once it is open.
  final List<Widget> advanced;

  /// Search labels of custom [advanced] rows that [settingsRowLabel] cannot
  /// read, so a search for them opens Advanced.
  final List<String> advancedLabels;

  @override
  State<SettingsRevealGroup> createState() => _SettingsRevealGroupState();
}

class _SettingsRevealGroupState extends State<SettingsRevealGroup>
    with TickerProviderStateMixin {
  static const _advancedId = 'settings-advanced';

  final _controllers = <Object, AnimationController>{};
  late final String? _target = settingsSearchTargetOf(context);
  late bool _advancedOpen = _searchOpensAdvanced();

  // The advanced rows last given and how many applied, kept so the Advanced
  // row and its open rows leave with motion when a page takes them all away.
  late List<Widget> _advanced = widget.advanced;
  late int _advancedCount = widget.advanced.where(_applies).length;

  bool get _hasAdvanced => widget.advanced.any(_applies);

  bool _searchOpensAdvanced() {
    final target = _target;
    if (target == null) return false;
    return widget.advancedLabels.contains(target) ||
        widget.advanced.any((row) => settingsRowLabel(row) == target);
  }

  bool _applies(Widget row) => row is! SettingsReveal || _shows(row, _target);

  /// Every row with a stable identity and whether it shows now.
  List<({Object id, Widget child, bool visible})> _entries() => [
    for (final (index, row) in widget.children.indexed)
      (
        id: row.key ?? ('row', index),
        child: row is SettingsReveal ? row.child : row,
        visible: _applies(row),
      ),
    for (final (index, row) in _advanced.indexed)
      (
        id: row.key ?? ('advanced', index),
        child: row is SettingsReveal ? row.child : row,
        visible: _advancedOpen && widget.advanced.isNotEmpty && _applies(row),
      ),
  ];

  AnimationController _controllerFor(Object id, bool visible) =>
      _controllers.putIfAbsent(id, () {
        return AnimationController(vsync: this, value: visible ? 1 : 0)
          ..addStatusListener((status) {
            if (status.isDismissed && mounted) setState(() {});
          });
      });

  void _sync() {
    final rows = [
      for (final entry in _entries()) (entry.id, entry.visible),
      (_advancedId, _hasAdvanced),
    ];
    for (final (id, visible) in rows) {
      final controller = _controllerFor(id, visible);
      final showing =
          controller.status == AnimationStatus.forward ||
          controller.status == AnimationStatus.completed;
      if (showing != visible) {
        _animate(controller, context, visible);
      }
    }
  }

  @override
  void didUpdateWidget(SettingsRevealGroup oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.advanced.isNotEmpty) _advanced = widget.advanced;
    final count = widget.advanced.where(_applies).length;
    if (count > 0) _advancedCount = count;
    _sync();
  }

  void _toggleAdvanced() {
    setState(() => _advancedOpen = !_advancedOpen);
    _sync();
  }

  @override
  void dispose() {
    for (final controller in _controllers.values) {
      controller.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final rows = <Widget>[];
    void add(({Object id, Widget child, bool visible}) entry) {
      final controller = _controllerFor(entry.id, entry.visible);
      if (!entry.visible && controller.isDismissed) return;
      rows.add(
        KeyedSubtree(
          key: ValueKey(entry.id),
          child: _RevealTransition(animation: controller, child: entry.child),
        ),
      );
    }

    final entries = _entries();
    final ownRows = widget.children.length;
    // A drawing that leads the rows may stand beside them instead.
    final figure = _figureApplies(context, widget.children);
    entries.take(ownRows).forEach(add);
    final hasAdvanced = _hasAdvanced;
    final advancedRow = _controllerFor(_advancedId, hasAdvanced);
    if (hasAdvanced || !advancedRow.isDismissed) {
      rows.add(
        _RevealTransition(
          key: const ValueKey('settings-advanced-reveal'),
          animation: advancedRow,
          child: _AdvancedRow(
            key: const ValueKey(_advancedId),
            open: _advancedOpen,
            hidden: _advancedCount,
            onTap: _toggleAdvanced,
          ),
        ),
      );
    }
    entries.skip(ownRows).forEach(add);
    if (rows.isEmpty) return const SizedBox.shrink();
    final group = SettingsGroup(connected: true, children: rows);
    if (!figure) return group;
    return _FigureOrStack(stacked: group, rows: rows);
  }
}

/// The narrowest group, inside its page margins, that sets a drawing
/// beside its rows rather than above them.
const double settingsFigureBesideWidth = 600;

/// Whether a group of [children] sets its leading drawing beside the rest:
/// a wide Material layout and a drawing over at least one row.
bool _figureApplies(BuildContext context, List<Widget> children) =>
    children.length > 1 &&
    _leadsWithDrawing(children.first) &&
    materialWideLayout(context);

/// A drawing, or one in a reveal that shows it now; a hidden one leaves
/// the rows stacked rather than set a row beside the others.
bool _leadsWithDrawing(Widget first) =>
    first is SettingsDrawing ||
    first is SettingsReveal && first.visible && first.child is SettingsDrawing;

/// A plain group whose leading drawing stands beside its rows where the
/// page is wide enough; elsewhere exactly [SettingsGroup].
class SettingsFigureGroup extends StatelessWidget {
  const SettingsFigureGroup({
    super.key,
    this.connected,
    required this.children,
  });

  /// As [SettingsGroup.connected], for the stacked group.
  final bool? connected;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final group = SettingsGroup(connected: connected, children: children);
    if (!_figureApplies(context, children)) return group;
    return _FigureOrStack(stacked: group, rows: children);
  }
}

/// [stacked] in a narrow pane; otherwise the first of [rows], a drawing,
/// beside the others.
class _FigureOrStack extends StatelessWidget {
  const _FigureOrStack({required this.stacked, required this.rows});

  final Widget stacked;
  final List<Widget> rows;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final inset = settingsHorizontalInset(context, constraints.maxWidth);
      final width = constraints.maxWidth - inset * 2;
      if (width < settingsFigureBesideWidth) return stacked;
      return Padding(
        padding: EdgeInsets.symmetric(horizontal: inset, vertical: 4),
        // The drawing's own row leaves the run; the rows keep its order.
        child: SettingsFigureBeside(
          width: width,
          figure: rows.first,
          rows: rows.sublist(1),
        ),
      );
    },
  );
}

/// A group's rows with the drawing that explains them at their end, in a
/// box of its own at the width a phone gives it. The rows keep the page's
/// left edge, and the drawing stays put while rows appear and leave.
class SettingsFigureBeside extends StatefulWidget {
  const SettingsFigureBeside({
    super.key,
    required this.width,
    required this.figure,
    required this.rows,
  });

  /// The width both share.
  final double width;
  final Widget figure;

  /// The group's rows without the drawing's own.
  final List<Widget> rows;

  /// The drawing's share of [width], no wider than a phone's group; the
  /// rows keep about a phone's width at the narrowest.
  static double figureWidth(double width) => (width * 0.42).clamp(260, 360);

  @override
  State<SettingsFigureBeside> createState() => _SettingsFigureBesideState();
}

class _SettingsFigureBesideState extends State<SettingsFigureBeside> {
  final _firstRow = _FirstRowHeight();

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final rows = widget.rows;
    return _FigurePair(
      gap: tokens.gapMd,
      figureWidth: SettingsFigureBeside.figureWidth(widget.width),
      firstRow: _firstRow,
      textDirection: Directionality.of(context),
      children: [
        SettingsGroup(
          margin: EdgeInsets.zero,
          connected: true,
          children: [
            if (rows.isNotEmpty)
              _FirstRowProbe(height: _firstRow, child: rows.first),
            ...rows.skip(1),
          ],
        ),
        Material(
          key: const ValueKey('settings-figure-beside'),
          color: settingsGroupColor(context),
          borderRadius: tokens.borderRadiusCard,
          clipBehavior: Clip.antiAlias,
          // A drawing shorter than the row beside it sits in its middle.
          child: Center(child: widget.figure),
        ),
      ],
    );
  }
}

/// The last laid out height of a group's first row.
class _FirstRowHeight {
  double value = 0;
}

/// Records its child's height for the drawing beside the group.
class _FirstRowProbe extends SingleChildRenderObjectWidget {
  const _FirstRowProbe({required this.height, super.child});

  final _FirstRowHeight height;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderFirstRowProbe(height);

  @override
  void updateRenderObject(
    BuildContext context,
    _RenderFirstRowProbe renderObject,
  ) => renderObject.height = height;
}

class _RenderFirstRowProbe extends RenderProxyBox {
  _RenderFirstRowProbe(this.height);

  _FirstRowHeight height;

  @override
  void performLayout() {
    super.performLayout();
    height.value = size.height;
  }
}

/// Rows at the start and the drawing's box at the end, both from the top;
/// the box is at least as tall as the first row, so their edges line up.
class _FigurePair extends MultiChildRenderObjectWidget {
  const _FigurePair({
    required this.gap,
    required this.figureWidth,
    required this.firstRow,
    required this.textDirection,
    required super.children,
  });

  final double gap;
  final double figureWidth;
  final _FirstRowHeight firstRow;
  final TextDirection textDirection;

  @override
  RenderObject createRenderObject(BuildContext context) => _RenderFigurePair(
    gap: gap,
    figureWidth: figureWidth,
    firstRow: firstRow,
    textDirection: textDirection,
  );

  @override
  void updateRenderObject(
    BuildContext context,
    _RenderFigurePair renderObject,
  ) => renderObject
    ..gap = gap
    ..figureWidth = figureWidth
    ..firstRow = firstRow
    ..textDirection = textDirection;
}

class _FigurePairParentData extends ContainerBoxParentData<RenderBox> {}

class _RenderFigurePair extends RenderBox
    with
        ContainerRenderObjectMixin<RenderBox, _FigurePairParentData>,
        RenderBoxContainerDefaultsMixin<RenderBox, _FigurePairParentData> {
  _RenderFigurePair({
    required double gap,
    required double figureWidth,
    required this.firstRow,
    required TextDirection textDirection,
  }) : _gap = gap,
       _figureWidth = figureWidth,
       _textDirection = textDirection;

  _FirstRowHeight firstRow;

  double _gap;
  set gap(double value) {
    if (value == _gap) return;
    _gap = value;
    markNeedsLayout();
  }

  double _figureWidth;
  set figureWidth(double value) {
    if (value == _figureWidth) return;
    _figureWidth = value;
    markNeedsLayout();
  }

  TextDirection _textDirection;
  set textDirection(TextDirection value) {
    if (value == _textDirection) return;
    _textDirection = value;
    markNeedsLayout();
  }

  @override
  void setupParentData(RenderBox child) {
    if (child.parentData is! _FigurePairParentData) {
      child.parentData = _FigurePairParentData();
    }
  }

  @override
  void performLayout() {
    final rows = firstChild!;
    final figure = childAfter(rows)!;
    final width = constraints.maxWidth;
    final rowsWidth = math.max(0.0, width - _gap - _figureWidth);
    // The rows lay out first, so the probe has the first row's height.
    rows.layout(
      BoxConstraints.tightFor(width: rowsWidth),
      parentUsesSize: true,
    );
    figure.layout(
      BoxConstraints(
        minWidth: _figureWidth,
        maxWidth: _figureWidth,
        minHeight: firstRow.value,
      ),
      parentUsesSize: true,
    );
    final ltr = _textDirection == TextDirection.ltr;
    (rows.parentData! as _FigurePairParentData).offset = Offset(
      ltr ? 0 : width - rowsWidth,
      0,
    );
    (figure.parentData! as _FigurePairParentData).offset = Offset(
      ltr ? rowsWidth + _gap : 0,
      0,
    );
    size = constraints.constrain(
      Size(width, math.max(rows.size.height, figure.size.height)),
    );
  }

  @override
  void paint(PaintingContext context, Offset offset) =>
      defaultPaint(context, offset);

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) =>
      defaultHitTestChildren(result, position: position);
}

/// [settingsSectionSlivers] for a group whose first row may be a drawing
/// set beside the others on a wide screen.
List<Widget> settingsFigureSectionSlivers({
  required String title,
  required List<Widget> children,
}) => [
  SliverToBoxAdapter(child: SettingsSectionHeader(title: title)),
  SliverToBoxAdapter(child: SettingsFigureGroup(children: children)),
];

/// The quiet row that opens and closes a group's advanced options.
class _AdvancedRow extends StatelessWidget {
  const _AdvancedRow({
    super.key,
    required this.open,
    required this.hidden,
    required this.onTap,
  });

  final bool open;

  /// How many advanced rows apply now, said while they are closed.
  final int hidden;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final colorScheme = Theme.of(context).colorScheme;
    final turn = AppMotion.spatialFast(
      context,
      const AppMotionSpec(Duration.zero, Curves.linear),
    );
    return Semantics(
      expanded: open,
      child: SettingsItem(
        icon: Icons.more_horiz_rounded,
        title: l10n.settingsAdvanced,
        titleColor: colorScheme.onSurfaceVariant,
        subtitle: open ? null : l10n.settingsAdvancedCount(hidden),
        trailing: AnimatedRotation(
          turns: open ? 0.5 : 0,
          duration: turn.duration,
          curve: turn.curve,
          child: AppIcon(
            Icons.expand_more_rounded,
            size: 24,
            color: colorScheme.onSurfaceVariant,
          ),
        ),
        onTap: onTap,
      ),
    );
  }
}
