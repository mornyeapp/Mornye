import 'dart:collection';

/// Share one immutable order with the table, drag actions and selection.
/// A phone that just browses needs neither the set nor the positions.
class CatalogTrackOrder extends UnmodifiableListView<String> {
  factory CatalogTrackOrder(List<String> ids) =>
      ids is CatalogTrackOrder ? ids : CatalogTrackOrder._(ids);

  CatalogTrackOrder._(super.source);

  late final validIds = toSet();
  late final positions = {for (var i = 0; i < length; i++) this[i]: i};

  // A slide or Shift range looks up both ends on every move. Keep normal
  // first-match semantics when a source supplies repeated IDs.
  @override
  int indexOf(Object? element, [int start = 0]) {
    if (positions.length != length) return super.indexOf(element, start);
    final index = positions[element];
    return index != null && index >= start ? index : -1;
  }
}

/// Ordered IDs for an immutable list. Each page supplies its ID format so
/// repeated songs can be selected separately.
class CatalogTrackSelection<T> {
  CatalogTrackSelection(this.idFor);

  final String Function(T, int) idFor;
  List<T>? _tracks;
  CatalogTrackOrder _order = CatalogTrackOrder(const []);
  CatalogTrackOrder get ids => _order;
  Set<String> get validIds => _order.validIds;

  /// A Library selection also needs the positions, so its map doubles as
  /// the membership check. A phone that just browses needs neither index.
  Map<String, int> positionsFor(List<T> tracks) {
    update(tracks);
    return _order.positions;
  }

  /// Return rows in display order even when tapped in reverse. For a bulk
  /// selection or repeated IDs, walk the cached IDs instead of sorting.
  List<T> selectedInOrder(List<T> tracks, Set<String> selected) {
    if (selected.isEmpty) return const [];
    update(tracks);
    if (selected.length * 2 < ids.length) {
      final positions = positionsFor(tracks);
      if (positions.length == ids.length) {
        final indices = [for (final id in selected) ?positions[id]]..sort();
        return [for (final i in indices) tracks[i]];
      }
    }
    return [
      for (var i = 0; i < ids.length; i++)
        if (selected.contains(ids[i])) tracks[i],
    ];
  }

  /// Returns whether the row IDs were rebuilt for a different list.
  bool update(List<T> tracks) {
    if (identical(_tracks, tracks)) return false;
    _tracks = tracks;
    _order = CatalogTrackOrder([
      for (var i = 0; i < tracks.length; i++) idFor(tracks[i], i),
    ]);
    return true;
  }
}
