import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/theme/app_motion.dart';
import 'package:mornye/theme/app_tokens.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/desktop_platform.dart';

/// Whether the row or tile around a [RowActionReveal] is under the pointer,
/// and whether it keeps its actions showing (selected or current).
class RowActionScope extends InheritedWidget {
  const RowActionScope({
    super.key,
    required this.hovered,
    required this.pinned,
    required super.child,
  });

  final ValueListenable<bool> hovered;
  final bool pinned;

  static RowActionScope? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<RowActionScope>();

  @override
  bool updateShouldNotify(RowActionScope oldWidget) =>
      hovered != oldWidget.hovered || pinned != oldWidget.pinned;
}

/// Tracks the pointer over a row or tile on a Material computer, so the
/// [RowActionReveal]s in it show only while it is hovered or [pinned].
/// Elsewhere it returns [child] as it is.
class RowActionHost extends StatefulWidget {
  const RowActionHost({super.key, this.pinned = false, required this.child});

  final bool pinned;
  final Widget child;

  /// Whether rows reveal their actions here: a Material computer.
  static bool enabled(BuildContext context) =>
      isDesktopPlatform && !context.isMornye;

  @override
  State<RowActionHost> createState() => _RowActionHostState();
}

class _RowActionHostState extends State<RowActionHost> {
  final _hovered = ValueNotifier(false);

  @override
  void dispose() {
    _hovered.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!RowActionHost.enabled(context)) return widget.child;
    return MouseRegion(
      onEnter: (_) => _hovered.value = true,
      onExit: (_) => _hovered.value = false,
      child: RowActionScope(
        hovered: _hovered,
        pinned: widget.pinned,
        child: widget.child,
      ),
    );
  }
}

/// A row's quick action that shows while the row is hovered, selected,
/// current or holds keyboard focus, so a long list does not repeat it on
/// every row. It keeps its room while hidden, so the row never shifts.
/// Outside a [RowActionScope] it always shows.
class RowActionReveal extends StatefulWidget {
  const RowActionReveal({super.key, this.pinned = false, required this.child});

  /// Keeps [child] showing, as for the current song.
  final bool pinned;
  final Widget child;

  @override
  State<RowActionReveal> createState() => _RowActionRevealState();
}

class _RowActionRevealState extends State<RowActionReveal> {
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    final scope = RowActionScope.maybeOf(context);
    if (scope == null) return widget.child;
    final fade = AppMotion.effectsFast(
      context,
      AppMotionSpec(context.tokens.motionFast, Curves.linear),
    );
    final pinned = widget.pinned || scope.pinned || _focused;
    return Focus(
      canRequestFocus: false,
      skipTraversal: true,
      onFocusChange: (focused) => setState(() => _focused = focused),
      child: ValueListenableBuilder(
        valueListenable: scope.hovered,
        builder: (context, hovered, child) => AnimatedOpacity(
          opacity: hovered || pinned ? 1 : 0,
          duration: fade.duration,
          curve: fade.curve,
          child: child,
        ),
        child: widget.child,
      ),
    );
  }
}
