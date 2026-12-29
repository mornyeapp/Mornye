import 'package:flutter_riverpod/flutter_riverpod.dart' show WidgetRef;
import 'package:mornye/controllers/catalog_track_selection.dart';
import 'package:mornye/controllers/track_history_snapshot.dart';
import 'package:mornye/models/track.dart';
import 'package:mornye/providers/library_collections_provider.dart';
import 'package:mornye/providers/local_library_provider.dart';

/// Collection providers replace their track list when its contents change.
/// Keep derived data across selection/layout rebuilds of the same snapshot.
class LibraryTracksFolderData {
  /// The page's [ref] keeps the history of songs once seen.
  LibraryTracksFolderData([WidgetRef? ref])
    : _history = TrackHistorySnapshot(ref);

  final _rows = CatalogTrackSelection<CollectionTrackEntry>(
    (entry, _) => entry.key,
  );
  List<CollectionTrackEntry> _entries = const [];
  List<String> get ids => _rows.ids;
  List<Track> tracks = const [];

  int? indexOf(String? key) =>
      key == null ? null : _rows.positionsFor(_entries)[key];
  Iterable<Track> selectedTracks(Set<String> selected) =>
      _rows.selectedInOrder(_entries, selected).map((entry) => entry.track);

  LocalLibraryCoverBatchRequest? _coverRequest;
  LocalLibraryCoverBatchRequest get coverRequest => _coverRequest ??=
      LocalLibraryCoverBatchRequest(tracks.map(LocalLibraryCoverRequest.of));
  bool? _needsDesktopCoverLookup;
  bool get needsDesktopCoverLookup => _needsDesktopCoverLookup ??= tracks.any(
    (track) =>
        !collectionCoverIsPortable(LocalLibraryCoverRequest.of(track).cover),
  );

  /// The stored cover of the first song, as the Library's tile takes it.
  String? get firstCover =>
      tracks.isEmpty ? null : LocalLibraryCoverRequest.of(tracks.first).cover;

  final TrackHistorySnapshot _history;

  TrackHistoryForRow get historyForRows => _history.pagedHistoryFor(tracks);
  List<Track>? _newestFirstTracks;
  List<String>? _resolvedIds;
  List<String?>? _resolvedCovers;
  List<String?>? _pendingCovers;

  /// Keep the last resolved covers visible while a changed list loads.
  /// Only a new order needs to match the old answers by entry key.
  List<String?>? desktopCovers(List<String?>? resolved) {
    if (resolved != null && resolved.length == ids.length) {
      _resolvedIds = ids;
      _resolvedCovers = resolved;
      _pendingCovers = null;
    }
    final previous = _resolvedCovers;
    if (previous == null || identical(ids, _resolvedIds)) return previous;
    if (_pendingCovers case final pending?) return pending;
    final byId = Map.fromIterables(_resolvedIds!, previous);
    return _pendingCovers = [
      for (var i = 0; i < ids.length; i++)
        byId.containsKey(ids[i]) ? byId[ids[i]] : tracks[i].coverUrl,
    ];
  }

  /// The tracks by `addedAt`, newest first.
  List<Track> get newestFirstTracks => _newestFirstTracks ??= [
    for (final entry in [
      ..._entries,
    ]..sort((a, b) => b.addedAt.compareTo(a.addedAt)))
      entry.track,
  ];

  void update(List<CollectionTrackEntry> entries) {
    if (!_rows.update(entries)) return;
    _entries = entries;
    tracks = List.unmodifiable(entries.map((entry) => entry.track));
    _coverRequest = null;
    _needsDesktopCoverLookup = null;
    _pendingCovers = null;
    _newestFirstTracks = null;
  }
}
