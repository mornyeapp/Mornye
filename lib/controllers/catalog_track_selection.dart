import 'package:mornye/models/track.dart';

/// Ordered row IDs for a catalog album or playlist. Each page supplies its
/// own ID format so repeated appearances of a song can be selected separately.
class CatalogTrackSelection {
  CatalogTrackSelection(this.idFor);

  final String Function(Track, int) idFor;
  List<Track>? _tracks;
  List<String> ids = const [];
  Set<String> validIds = const {};

  void update(List<Track> tracks) {
    if (identical(_tracks, tracks)) return;
    _tracks = tracks;
    ids = [for (var i = 0; i < tracks.length; i++) idFor(tracks[i], i)];
    validIds = ids.toSet();
  }
}
