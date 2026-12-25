import 'package:material_ui/material_ui.dart';
import 'package:mornye/theme/app_motion.dart';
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
  const _RevealTransition({required this.animation, required this.child});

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
