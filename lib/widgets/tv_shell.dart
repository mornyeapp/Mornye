import 'dart:async';

import 'package:cupertino_ui/cupertino_ui.dart' show CupertinoButton;
import 'package:material_ui/material_ui.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/widgets/mini_player.dart';

/// Remote destinations stay visible while the content and player own focus.
class TvShell extends StatefulWidget {
  const TvShell({
    super.key,
    required this.destinations,
    required this.selectedIndex,
    required this.onSelected,
    required this.child,
  });

  final List<NavigationDestination> destinations;
  final int selectedIndex;
  final ValueChanged<int> onSelected;
  final Widget child;

  @override
  State<TvShell> createState() => _TvShellState();
}

class _TvShellState extends State<TvShell> {
  final _destinations = <int, FocusNode>{};

  FocusNode _node(int index) => _destinations.putIfAbsent(index, () {
    final node = FocusNode(debugLabel: 'TV destination $index');
    return node..addListener(() => _show(node));
  });

  /// Back brings the focus here without the arrows that would scroll to it.
  void _show(FocusNode node) {
    final context = node.context;
    if (!node.hasPrimaryFocus || context == null) return;
    for (final edge in const [
      ScrollPositionAlignmentPolicy.keepVisibleAtStart,
      ScrollPositionAlignmentPolicy.keepVisibleAtEnd,
    ]) {
      unawaited(Scrollable.ensureVisible(context, alignmentPolicy: edge));
    }
  }

  @override
  void initState() {
    super.initState();
    _focusDestination(widget.selectedIndex);
  }

  @override
  void didUpdateWidget(TvShell oldWidget) {
    super.didUpdateWidget(oldWidget);
    // Back changes the place too, not only the rail.
    if (widget.selectedIndex != oldWidget.selectedIndex) {
      _focusDestination(widget.selectedIndex);
    }
  }

  void _focusDestination(int index) {
    // The nested tab Navigator mounts after the sidebar. Wait for its initial
    // focus pass before restoring the remote's destination.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      scheduleMicrotask(() {
        if (mounted) _node(index).requestFocus();
      });
    });
  }

  void _select(int index) {
    widget.onSelected(index);
    _focusDestination(index);
  }

  @override
  void dispose() {
    for (final node in _destinations.values) {
      node.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Row(
      children: [
        SizedBox(
          width: 112,
          child: ColoredBox(
            color: context.isMornye
                ? MornyeTheme.controlFill(context)
                : scheme.surfaceContainer,
            // Not a lazy list: Back needs a place that scrolled away.
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (var at = 0; at < widget.destinations.length; at++)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 4),
                      child: _destination(context, at),
                    ),
                ],
              ),
            ),
          ),
        ),
        Expanded(
          child: Column(
            children: [
              Expanded(child: widget.child),
              const MiniPlayer(),
            ],
          ),
        ),
      ],
    );
  }

  Widget _destination(BuildContext context, int index) {
    final destination = widget.destinations[index];
    final selected = index == widget.selectedIndex;
    final scheme = Theme.of(context).colorScheme;
    final content = Semantics(
      selected: selected,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          selected
              ? destination.selectedIcon ?? destination.icon
              : destination.icon,
          const SizedBox(height: 4),
          Text(destination.label, textAlign: TextAlign.center),
        ],
      ),
    );
    if (context.isMornye) {
      return CupertinoButton(
        focusNode: _node(index),
        autofocus: selected,
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 12),
        color: selected ? scheme.primary.withValues(alpha: 0.16) : null,
        onPressed: () => _select(index),
        child: DefaultTextStyle.merge(
          style: Theme.of(context).textTheme.labelLarge!.copyWith(
            color: selected ? scheme.primary : scheme.onSurface,
          ),
          child: IconTheme.merge(
            data: IconThemeData(
              color: selected ? scheme.primary : scheme.onSurface,
            ),
            child: content,
          ),
        ),
      );
    }
    return TextButton(
      focusNode: _node(index),
      autofocus: selected,
      style: TextButton.styleFrom(
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 12),
        backgroundColor: selected ? scheme.primaryContainer : null,
        foregroundColor: selected
            ? scheme.onPrimaryContainer
            : scheme.onSurface,
      ),
      onPressed: () => _select(index),
      child: content,
    );
  }
}
