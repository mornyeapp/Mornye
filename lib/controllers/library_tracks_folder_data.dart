import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/misc.dart' show ProviderListenable;
import 'package:mornye/models/track.dart';
import 'package:mornye/controllers/track_history_snapshot.dart';
import 'package:mornye/providers/library_collections_provider.dart';
import 'package:mornye/providers/local_library_provider.dart';
import 'package:mornye/services/history_database.dart';

/// Collection providers replace their track list when its contents change.
/// Keep derived data across selection/layout rebuilds of the same snapshot.
class LibraryTracksFolderData {
  List<CollectionTrackEntry>? _entries;
  List<String> ids = const [];
  Set<String> keys = const {};
  List<Track> tracks = const [];
  LocalLibraryCoverBatchRequest? _coverRequest;
  LocalLibraryCoverBatchRequest get coverRequest => _coverRequest ??=
      LocalLibraryCoverBatchRequest(tracks.map(LocalLibraryCoverRequest.of));
  bool? _needsDesktopCoverLookup;
  bool get needsDesktopCoverLookup => _needsDesktopCoverLookup ??= tracks.any(
    (track) =>
        !collectionCoverIsPortable(LocalLibraryCoverRequest.of(track).cover),
  );
  int? _firstCoverIndex;
  String? get firstCover {
    final index = _firstCoverIndex ??= tracks.indexWhere(
      (track) => LocalLibraryCoverRequest.of(track).cover != null,
    );
    return index < 0 ? null : LocalLibraryCoverRequest.of(tracks[index]).cover;
  }

  final _history = TrackHistorySnapshot();
  HistoryBatchLookupRequest get historyRequest => _history.request;
  List<String> get historyLookupKeys => _history.lookupKeys;
  ProviderListenable<bool> Function(int index) get historyForRows =>
      _history.historyFor(tracks);
  List<Track>? _newestFirstTracks;
  List<String>? _resolvedIds;
  List<String?>? _resolvedCovers;
  List<String?>? _pendingCovers;
  Set<String>? _inHistoryKeys;
  List<bool> _inHistory = const [];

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
      ...?_entries,
    ]..sort((a, b) => b.addedAt.compareTo(a.addedAt)))
      entry.track,
  ];

  List<bool> inHistory(Set<String> existingKeys) {
    if (!setEquals(existingKeys, _inHistoryKeys)) {
      _inHistoryKeys = Set.of(existingKeys);
      _inHistory = [
        for (final key in historyLookupKeys) existingKeys.contains(key),
      ];
    }
    return _inHistory;
  }

  void update(List<CollectionTrackEntry> entries) {
    if (identical(entries, _entries)) return;
    _entries = entries;
    ids = List.unmodifiable(entries.map((entry) => entry.key));
    keys = Set.unmodifiable(ids);
    tracks = List.unmodifiable(entries.map((entry) => entry.track));
    _coverRequest = null;
    _needsDesktopCoverLookup = null;
    _firstCoverIndex = null;
    _pendingCovers = null;
    _history.update(tracks);
    _newestFirstTracks = null;
    _inHistoryKeys = null;
  }
}
