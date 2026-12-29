import 'dart:async';

import 'package:flutter/rendering.dart' show RenderAbstractViewport;
import 'package:material_ui/material_ui.dart';
import 'package:mornye/theme/app_motion.dart';
import 'package:mornye/theme/material_motion.dart';
import 'package:mornye/widgets/expressive_pressable.dart';
import 'package:mornye/widgets/opens_at.dart';
import 'package:mornye/widgets/settings_group.dart';

/// Tabs as one connected run, which scrolls to the side where the names need
/// more room than there is.
class ConnectedTabs<T extends Object> extends StatefulWidget {
  const ConnectedTabs({
    super.key,
    required this.tabs,
    required this.selected,
    required this.label,
    required this.onSelected,
    this.height = 44,
    this.padding = EdgeInsets.zero,
    this.color,
  });

  final List<T> tabs;
  final T selected;
  final String Function(T tab) label;
  final ValueChanged<T> onSelected;
  final double height;

  /// The margin the names scroll through.
  final EdgeInsets padding;

  /// Behind the other tabs, where a settings group's colour would not show.
  final Color? color;

  @override
  State<ConnectedTabs<T>> createState() => _ConnectedTabsState<T>();
}

class _ConnectedTabsState<T extends Object> extends State<ConnectedTabs<T>> {
  final _scroll = ScrollController();
  final _keys = <T, GlobalKey>{};
  _RevealTab? _reveal;
  bool _canMove = true;

  @override
  void didUpdateWidget(ConnectedTabs<T> oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.selected != widget.selected) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _show());
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _canMove =
        TickerMode.valuesOf(context).enabled &&
        !MaterialMotionScope.reduced(context);
    final reveal = _reveal;
    if (_canMove || reveal == null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      // A manual drag since the change belongs to the finger.
      if (!_canMove && _reveal == reveal) _show(moves: false);
    });
  }

  /// Moves only this strip, never the page it sits on.
  void _show({bool moves = true}) {
    if (!mounted || !_scroll.hasClients) return;
    final tab = _keys[widget.selected]?.currentContext?.findRenderObject();
    final position = _scroll.position;
    if (tab is! RenderBox) return;
    final viewport = RenderAbstractViewport.maybeOf(tab);
    if (viewport == null) return;
    final left = tab.localToGlobal(Offset.zero, ancestor: viewport).dx;
    if (!position.isScrollingNotifier.value &&
        left >= 0 &&
        left + tab.size.width <= position.viewportDimension) {
      return;
    }
    final target = viewport
        .getOffsetToReveal(tab, .5, axis: Axis.horizontal)
        .offset
        .clamp(position.minScrollExtent, position.maxScrollExtent);
    final motion = AppMotion.surface(context);
    // A pick can return to the start before the preceding reveal moves.
    // Jumping there also stops the old scroll from taking the tab away.
    if (!moves ||
        !_canMove ||
        target == position.pixels ||
        motion.duration == Duration.zero ||
        position is! ScrollPositionWithSingleContext) {
      position.jumpTo(target);
      return;
    }
    final reveal = _reveal = _RevealTab(position, target, motion);
    position.beginActivity(reveal);
    unawaited(
      reveal.done.then((_) {
        if (_reveal == reveal) _reveal = null;
      }),
    );
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final side = materialPhoneLayout(context) ? 14.0 : 18.0;
    // The page may open at a tab past the edge.
    return OpensAt(
      controller: _scroll,
      centers: false,
      item: () => _keys[widget.selected]?.currentContext?.findRenderObject(),
      child: SizedBox(
        height: widget.height,
        child: LayoutBuilder(
          builder: (context, constraints) => SingleChildScrollView(
            controller: _scroll,
            scrollDirection: Axis.horizontal,
            padding: widget.padding,
            clipBehavior: Clip.none,
            child: ConstrainedBox(
              constraints: BoxConstraints(
                minWidth: constraints.maxWidth.isFinite
                    ? constraints.maxWidth - widget.padding.horizontal
                    : 0,
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                spacing: 2,
                children: [
                  for (final (index, tab) in widget.tabs.indexed)
                    _Tab(
                      key: _keys.putIfAbsent(tab, GlobalKey.new),
                      label: widget.label(tab),
                      selected: tab == widget.selected,
                      first: index == 0,
                      last: index == widget.tabs.length - 1,
                      height: widget.height,
                      side: side,
                      color: widget.color ?? settingsGroupColor(context),
                      onTap: () => widget.onSelected(tab),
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

/// Unlike a fling, revealing the selection should leave all tabs tappable.
/// Flutter's normal hold/drag gesture still interrupts the scroll.
class _RevealTab extends DrivenScrollActivity {
  _RevealTab(
    ScrollPositionWithSingleContext super.position,
    double target,
    AppMotionSpec motion,
  ) : super(
        from: position.pixels,
        to: target,
        duration: motion.duration,
        curve: motion.curve,
        vsync: position.context.vsync,
      );

  @override
  bool get shouldIgnorePointer => false;
}

class _Tab extends StatelessWidget {
  const _Tab({
    super.key,
    required this.label,
    required this.selected,
    required this.first,
    required this.last,
    required this.height,
    required this.side,
    required this.color,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final bool first;
  final bool last;
  final double height;
  final double side;
  final Color color;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final motion = AppMotion.effects(
      context,
      const AppMotionSpec(Duration(milliseconds: 200), Curves.easeOutCubic),
    );
    final round = Radius.circular(height / 2);
    const tight = Radius.circular(8);
    BorderRadius corners({required bool selected}) => selected
        ? BorderRadius.all(round)
        : BorderRadiusDirectional.horizontal(
            start: first ? round : tight,
            end: last ? round : tight,
          ).resolve(Directionality.of(context));
    return Semantics(
      selected: selected,
      button: true,
      child: TweenAnimationBuilder<double>(
        tween: Tween(end: selected ? 1 : 0),
        duration: motion.duration,
        curve: motion.curve,
        builder: (context, on, child) => ExpressivePressable(
          color: Color.lerp(color, scheme.primary, on),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.lerp(
              corners(selected: false),
              corners(selected: true),
              on,
            )!,
          ),
          onTap: onTap,
          child: Container(
            height: height,
            alignment: Alignment.center,
            padding: EdgeInsets.symmetric(horizontal: side),
            child: MediaQuery.withClampedTextScaling(
              maxScaleFactor: 1.3,
              child: Text(
                label,
                maxLines: 1,
                style: Theme.of(context).textTheme.labelLarge?.copyWith(
                  fontSize: 14.5,
                  fontWeight: FontWeight.w600,
                  color: Color.lerp(
                    scheme.onSurfaceVariant,
                    scheme.onPrimary,
                    on,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
