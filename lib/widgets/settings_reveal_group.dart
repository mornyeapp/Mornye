import 'dart:math' show max;

import 'package:flutter/scheduler.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/theme/app_motion.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/widgets/settings_choice_item.dart';
import 'package:mornye/widgets/settings_group.dart';
import 'package:mornye/widgets/settings_part_scope.dart';
import 'package:mornye/widgets/settings_percent_slider.dart';
import 'package:mornye/widgets/settings_previews.dart' show SettingsDrawing;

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
  SettingsChoiceItem(:final title) => title,
  SettingsPercentSlider(:final title) => title,
  SettingsSearchTarget(:final label) => label,
  SettingsRowLabel(:final label) => label,
  SettingsReveal(:final label, :final child) =>
    label ?? settingsRowLabel(child),
  KeyedSubtree(:final child) => settingsRowLabel(child),
  SettingsDimmed(:final child) => settingsRowLabel(child),
  _RevealTransition(:final child) => settingsRowLabel(child),
  _ => null,
};

/// Names a custom row for the search, which cannot read its title.
class SettingsRowLabel extends StatelessWidget {
  const SettingsRowLabel({super.key, required this.label, required this.child});

  final String label;
  final Widget child;

  @override
  Widget build(BuildContext context) => child;
}

bool _isDrawing(Widget row) => switch (row) {
  SettingsReveal(:final child) => _isDrawing(child),
  KeyedSubtree(:final child) => _isDrawing(child),
  _RevealTransition(:final child) => _isDrawing(child),
  _ => row is SettingsDrawing,
};

/// The [rows] of a group that a place of Settings shows: no drawing, and
/// for a search only the rows it found.
List<Widget> settingsPartRows(SettingsPartScope part, List<Widget> rows) {
  final only = part.only;
  final shown = [
    for (final row in rows)
      if (!_isDrawing(row) &&
          (only == null || only.contains(settingsRowLabel(row))))
        row,
  ];
  if (only != null) {
    part.found?.add([for (final row in shown) ?settingsRowLabel(row)]);
  }
  return shown;
}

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

/// Room for a part a page only sometimes has, such as a notice or a whole
/// section: it grows in when [child] comes, and the last one shrinks away
/// when there is none.
class SettingsRevealSlot extends StatefulWidget {
  const SettingsRevealSlot({super.key, required this.child}) : hasRows = false;

  /// A titled section of [children], or none unless it is [visible].
  SettingsRevealSlot.section({
    super.key,
    required bool visible,
    required String title,
    bool? connected,
    required List<Widget> children,
  }) : hasRows = true,
       child = visible
           ? Column(
               mainAxisSize: MainAxisSize.min,
               crossAxisAlignment: CrossAxisAlignment.stretch,
               children: [
                 Builder(
                   // A search lifts the rows out without their title.
                   builder: (context) =>
                       SettingsPartScope.maybeOf(context)?.only == null
                       ? SettingsSectionHeader(title: title)
                       : const SizedBox.shrink(),
                 ),
                 SettingsMovingGroup(connected: connected, children: children),
               ],
             )
           : null;

  final Widget? child;

  /// Whether a Settings search can find rows in it.
  final bool hasRows;

  @override
  State<SettingsRevealSlot> createState() => _SettingsRevealSlotState();
}

class _SettingsRevealSlotState extends State<SettingsRevealSlot> {
  Widget _last = const SizedBox.shrink();

  @override
  Widget build(BuildContext context) => SettingsReveal(
    visible: widget.child != null,
    child: _last = widget.child ?? _last,
  );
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
          alignment: AlignmentDirectional.topStart,
          heightFactor: shown,
          child: Opacity(opacity: shown, child: child),
        ),
      );
    },
  );
}

/// A connected settings group whose dependent rows ([SettingsReveal]) slide
/// in and out in place.
///
/// Keep the list's shape stable: wrap a conditional row in a
/// [SettingsReveal] instead of leaving it out, or give it a key.
class SettingsRevealGroup extends StatefulWidget {
  const SettingsRevealGroup({super.key, this.children = const []});

  final List<Widget> children;

  @override
  State<SettingsRevealGroup> createState() => _SettingsRevealGroupState();
}

class _SettingsRevealGroupState extends State<SettingsRevealGroup>
    with TickerProviderStateMixin {
  final _controllers = <Object, AnimationController>{};
  late final String? _target = settingsSearchTargetOf(context);

  bool _applies(Widget row) =>
      row is! SettingsReveal ||
      _shows(row, _target) ||
      (SettingsPartScope.maybeOf(
            context,
          )?.only?.contains(settingsRowLabel(row)) ??
          false);

  /// Every row with a stable identity and whether it shows now.
  List<({Object id, Widget child, bool visible})> _entries() => [
    for (final (index, row) in widget.children.indexed)
      (
        id: row.key ?? ('row', index),
        child: switch (row) {
          SettingsReveal(:final label?, :final child) => SettingsRowLabel(
            label: label,
            child: child,
          ),
          SettingsReveal(:final child) => child,
          _ => row,
        },
        visible: _applies(row),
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
    for (final (:id, child: _, :visible) in _entries()) {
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
  void didChangeDependencies() {
    super.didChangeDependencies();
    _sync();
  }

  @override
  void didUpdateWidget(SettingsRevealGroup oldWidget) {
    super.didUpdateWidget(oldWidget);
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

    _entries().forEach(add);
    if (rows.isEmpty) return const SizedBox.shrink();
    // A leading drawing heads the rows at every width, as on a phone.
    return SettingsGroup(connected: true, children: rows);
  }
}

/// A settings group whose rows come and go with motion: the page builds the
/// list it wants, and a row it adds or leaves out grows or shrinks in its
/// place. Television takes the rows as they are.
class SettingsMovingGroup extends StatelessWidget {
  const SettingsMovingGroup({
    super.key,
    this.connected,
    this.glass = false,
    required this.children,
  });

  final bool? connected;
  final bool glass;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => SettingsMovingRows(
    rows: children,
    builder: (context, rows) => SettingsGroup(
      connected: connected ?? settingsGroupHasRows(children),
      glass: glass,
      children: rows,
    ),
  );
}

/// The [rows] of a page's group, with the ones that are coming or going, for
/// a [builder] that draws the group.
class SettingsMovingRows extends StatefulWidget {
  const SettingsMovingRows({
    super.key,
    required this.rows,
    required this.builder,
  });

  final List<Widget> rows;
  final Widget Function(BuildContext context, List<Widget> rows) builder;

  @override
  State<SettingsMovingRows> createState() => _SettingsMovingRowsState();
}

class _MovingRow {
  _MovingRow(this.child);

  /// Keeps the row's state while its place in the group changes.
  final key = GlobalKey();
  Widget child;

  /// Null for a row that never moved or has come in.
  AnimationController? motion;
  bool leaving = false;
}

class _SettingsMovingRowsState extends State<SettingsMovingRows>
    with TickerProviderStateMixin {
  late List<_MovingRow> _rows = [
    for (final child in widget.rows) _MovingRow(child),
  ];

  /// Whether two rows are one: by title, or by mark where the title tells
  /// the state, as an account's name does.
  static bool _same(Widget a, Widget b) =>
      a.runtimeType == b.runtimeType &&
      a.key == b.key &&
      (settingsRowLabel(a) == settingsRowLabel(b) || _sameMark(a, b));

  static bool _sameMark(Widget a, Widget b) => switch ((a, b)) {
    (final SettingsItem a, final SettingsItem b) =>
      (a.icon != null || a.leading != null) &&
          a.icon == b.icon &&
          a.leading.runtimeType == b.leading.runtimeType,
    _ => false,
  };

  @override
  void didUpdateWidget(SettingsMovingRows oldWidget) {
    super.didUpdateWidget(oldWidget);
    final next = widget.rows;
    // A usual rebuild has the same rows in the same places.
    if (!_rows.any((row) => row.leaving) &&
        next.length == _rows.length &&
        [
          for (final (index, row) in _rows.indexed)
            row.child.runtimeType == next[index].runtimeType,
        ].every((same) => same)) {
      for (final (index, row) in _rows.indexed) {
        row.child = next[index];
      }
      return;
    }
    _merge(next);
  }

  /// Puts [next] in place, with the rows it leaves out where they were.
  void _merge(List<Widget> next) {
    final old = _rows;
    // The longest run of rows both lists have, from each pair of places on.
    final run = List.generate(
      old.length + 1,
      (_) => List.filled(next.length + 1, 0),
    );
    for (var i = old.length - 1; i >= 0; i--) {
      for (var j = next.length - 1; j >= 0; j--) {
        run[i][j] = _same(old[i].child, next[j])
            ? run[i + 1][j + 1] + 1
            : max(run[i + 1][j], run[i][j + 1]);
      }
    }
    final rows = <_MovingRow>[];
    var i = 0;
    var j = 0;
    while (i < old.length || j < next.length) {
      if (i < old.length &&
          j < next.length &&
          _same(old[i].child, next[j]) &&
          run[i][j] == run[i + 1][j + 1] + 1) {
        final row = old[i++]..child = next[j++];
        if (row.leaving) _move(row, visible: true);
        rows.add(row);
      } else if (j >= next.length ||
          (i < old.length && run[i + 1][j] >= run[i][j + 1])) {
        final row = old[i++];
        if (!row.leaving) _move(row, visible: false);
        rows.add(row);
      } else {
        final row = _MovingRow(next[j++]);
        _move(row, visible: true);
        rows.add(row);
      }
    }
    _rows = rows;
    _tidy();
  }

  void _move(_MovingRow row, {required bool visible}) {
    row.leaving = !visible;
    final motion = row.motion ??= AnimationController(
      vsync: this,
      value: visible ? 0 : 1,
    )..addStatusListener((_) => _settled(row));
    _animate(motion, context, visible);
  }

  void _settled(_MovingRow row) {
    // Without motion the end comes during a build, which tidies by itself.
    if (!mounted || row.motion!.isAnimating) return;
    if (SchedulerBinding.instance.schedulerPhase ==
        SchedulerPhase.transientCallbacks) {
      setState(_tidy);
    }
  }

  void _tidy() {
    for (final row in _rows) {
      final motion = row.motion;
      if (motion == null || motion.isAnimating) continue;
      if (row.leaving || motion.isCompleted) {
        motion.dispose();
        row.motion = null;
      }
    }
    _rows.removeWhere((row) => row.leaving && row.motion == null);
  }

  @override
  void dispose() {
    for (final row in _rows) {
      row.motion?.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.builder(
    context,
    // Spacers and dividers belong to a hand-built form, which stays whole.
    !(context.isMornye || materialRefreshedLayout(context)) ||
            widget.rows.any((row) => row is SizedBox || row is Divider)
        ? widget.rows
        : [
            for (final row in _rows)
              if (row.motion case final motion?)
                _RevealTransition(
                  key: ObjectKey(row),
                  animation: motion,
                  child: KeyedSubtree(key: row.key, child: row.child),
                )
              else
                KeyedSubtree(key: row.key, child: row.child),
          ],
  );
}
