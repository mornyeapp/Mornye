/// Ordered IDs for an immutable list. Each page supplies its ID format so
/// repeated songs can be selected separately.
class CatalogTrackSelection<T> {
  CatalogTrackSelection(this.idFor);

  final String Function(T, int) idFor;
  List<T>? _tracks;
  List<String> ids = const [];
  Set<String>? _valid;
  Map<String, int>? _positions;

  Set<String> get validIds => _valid ??= ids.toSet();

  /// A Library selection also needs the positions, so its map doubles as
  /// the membership check. A phone that just browses needs neither index.
  Map<String, int> positionsFor(List<T> tracks) {
    update(tracks);
    return _positions ??= {for (var i = 0; i < ids.length; i++) ids[i]: i};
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
    ids = [for (var i = 0; i < tracks.length; i++) idFor(tracks[i], i)];
    _valid = null;
    _positions = null;
    return true;
  }
}
