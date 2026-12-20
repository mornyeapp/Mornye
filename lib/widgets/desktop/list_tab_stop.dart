import 'package:material_ui/material_ui.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/desktop_platform.dart';

/// Makes the items of a list or grid one stop for Tab on a Material
/// computer, as a computer's lists are: Tab enters on [entry]'s controls
/// and then leaves for the control after the list, and the arrow keys move
/// inside. Controls of [child] outside the items keep their own stops.
class ListTabStop extends StatelessWidget {
  const ListTabStop({
    super.key,
    required this.itemOf,
    required this.entry,
    required this.child,
  });

  /// The item a control at this context belongs to, or null.
  final BuildContext? Function(BuildContext control) itemOf;

  /// The item Tab enters on, or null for the first item.
  final BuildContext? Function() entry;

  /// A box or a sliver.
  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (!isDesktopPlatform || context.isMornye) return child;
    return FocusTraversalGroup(
      policy: _OneStopPolicy(itemOf: itemOf, entry: entry),
      child: child,
    );
  }
}

class _OneStopPolicy extends ReadingOrderTraversalPolicy {
  _OneStopPolicy({required this.itemOf, required this.entry});

  final BuildContext? Function(BuildContext control) itemOf;
  final BuildContext? Function() entry;

  @override
  Iterable<FocusNode> sortDescendants(
    Iterable<FocusNode> descendants,
    FocusNode currentNode,
  ) {
    final sorted = super.sortDescendants(descendants, currentNode).toList();
    final items = <FocusNode, BuildContext>{
      for (final node in sorted)
        if (node.context case final control?) node: ?itemOf(control),
    };
    if (items.isEmpty) return sorted;
    // Focus parked on the list after the arrows moved it: Tab leaves.
    final primary = FocusManager.instance.primaryFocus;
    final parked =
        primary is FocusScopeNode &&
        items.containsKey(currentNode) &&
        currentNode.ancestors.contains(primary);
    // The item the keys are in already, else the entry if it is built.
    var item = items[currentNode];
    if (item == null) {
      final wanted = entry();
      if (items.values.any((built) => identical(built, wanted))) item = wanted;
    }
    item ??= items.values.first;
    final first = items.keys.first;
    return [
      for (final node in sorted)
        if (!items.containsKey(node))
          node
        else if (node == first)
          for (final MapEntry(key: stop, value: built) in items.entries)
            if (parked ? stop == currentNode : identical(built, item)) stop,
    ];
  }
}
