import 'package:mornye/widgets/selection_action_button.dart';

export 'package:mornye/models/selection_action_id.dart';

/// The bar's buttons before an order could be chosen, most used first. It
/// keeps those of them that apply and nothing else.
const _shippedRanks = [
  SelectionActionId.play,
  SelectionActionId.playNext,
  SelectionActionId.addToQueue,
  SelectionActionId.addToPlaylist,
];

/// The buttons a Material computer's one-line selection bar keeps beside
/// More.
const desktopSelectionSlots = 4;

/// The actions the saved [order] names, in its order, then the others in
/// the order the app ships. Unknown names are skipped.
List<SelectionActionId> selectionActionOrder(List<String> order) {
  final names = SelectionActionId.values.asNameMap();
  final named = <SelectionActionId>{for (final name in order) ?names[name]};
  return [
    ...named,
    ...SelectionActionId.values.where((id) => !named.contains(id)),
  ];
}

/// [order] with every action named, for a bar longer than the buttons it
/// shipped with: before an order is saved it fills in the app's order.
List<String> filledSelectionOrder(List<String> order) => [
  for (final id in selectionActionOrder(order)) id.name,
];

/// The selection bar's split of [actions], listed in the screen's order:
/// the buttons in view, then More's groups, destructive last.
typedef SelectionBarSplit = ({
  List<SelectionActionButton> inBar,
  List<List<SelectionActionButton>> more,
});

/// Splits [actions] for a bar with [slots] buttons beside More, by the
/// person's saved [order]. Until they save one, the bar keeps the buttons
/// it always had. A bar with room for every action shows them all.
/// Destructive buttons end the bar.
SelectionBarSplit splitSelectionActions(
  List<SelectionActionButton> actions, {
  required List<String> order,
  int slots = 3,
}) {
  final names = SelectionActionId.values.asNameMap();
  final chosen = order.any(names.containsKey);
  final ranks = selectionActionOrder(order);
  List<SelectionActionButton> sorted(Iterable<SelectionActionButton> list) {
    final kept = list.toList();
    if (!chosen) return kept;
    int rank(SelectionActionButton action) {
      final id = action.id;
      return id == null ? ranks.length : ranks.indexOf(id);
    }

    // Stable: a list sorts by index where two share a rank.
    final indexed = kept.indexed.toList()
      ..sort((a, b) {
        final byRank = rank(a.$2).compareTo(rank(b.$2));
        return byRank != 0 ? byRank : a.$1.compareTo(b.$1);
      });
    return [for (final (_, action) in indexed) action];
  }

  List<SelectionActionButton> lastDestructive(
    Iterable<SelectionActionButton> list,
  ) => [
    for (final action in list)
      if (!action.destructive) action,
    for (final action in list)
      if (action.destructive) action,
  ];

  if (actions.length <= slots + 1) {
    return (inBar: lastDestructive(sorted(actions)), more: const []);
  }
  final regular = [
    for (final action in actions)
      if (!action.destructive) action,
  ];
  final List<SelectionActionButton> inBar;
  if (chosen) {
    inBar = lastDestructive(sorted(actions).take(slots));
  } else {
    final ranked = [
      for (final id in _shippedRanks)
        for (final action in regular)
          if (action.id == id) action,
    ];
    inBar = (ranked.isEmpty ? regular : ranked).take(slots).toList();
  }
  final rest = sorted(actions.where((action) => !inBar.contains(action)));
  final more = [
    for (final group in SelectionActionGroup.values)
      [
        for (final action in rest)
          if (!action.destructive && action.group == group) action,
      ],
    [
      for (final action in rest)
        if (action.destructive) action,
    ],
  ]..removeWhere((group) => group.isEmpty);
  return (inBar: inBar, more: more);
}
