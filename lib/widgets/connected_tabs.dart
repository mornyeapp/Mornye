import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:mornye/theme/app_motion.dart';
import 'package:mornye/widgets/expressive_pressable.dart';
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
  });

  final List<T> tabs;
  final T selected;
  final String Function(T tab) label;
  final ValueChanged<T> onSelected;
  final double height;

  /// The margin the names scroll through.
  final EdgeInsets padding;

  @override
  State<ConnectedTabs<T>> createState() => _ConnectedTabsState<T>();
}

class _ConnectedTabsState<T extends Object> extends State<ConnectedTabs<T>> {
  final _scroll = ScrollController();
  final _keys = <T, GlobalKey>{};

  @override
  void initState() {
    super.initState();
    // The page may open at a tab past the edge.
    if (widget.selected != widget.tabs.first) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _show(moves: false));
    }
  }

  @override
  void didUpdateWidget(ConnectedTabs<T> oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.selected != widget.selected) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _show());
    }
  }

  /// Moves only this strip, never the page it sits on.
  void _show({bool moves = true}) {
    if (!mounted || !_scroll.hasClients) return;
    final tab = _keys[widget.selected]?.currentContext?.findRenderObject();
    if (tab == null) return;
    final motion = AppMotion.surface(context);
    unawaited(
      _scroll.position.ensureVisible(
        tab,
        alignment: .5,
        duration: moves ? motion.duration : Duration.zero,
        curve: motion.curve,
      ),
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
    return SizedBox(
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
                    onTap: () => widget.onSelected(tab),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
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
    required this.onTap,
  });

  final String label;
  final bool selected;
  final bool first;
  final bool last;
  final double height;
  final double side;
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
          color: Color.lerp(settingsGroupColor(context), scheme.primary, on),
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
