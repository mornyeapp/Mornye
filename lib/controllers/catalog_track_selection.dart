/// Ordered row IDs for an immutable album or playlist snapshot. Each page
/// supplies its ID format so repeated songs can be selected separately.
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

  void update(List<T> tracks) {
    if (identical(_tracks, tracks)) return;
    _tracks = tracks;
    ids = [for (var i = 0; i < tracks.length; i++) idFor(tracks[i], i)];
    _valid = null;
    _positions = null;
  }
}
