import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show ProviderListenable;
import 'package:mornye/models/track.dart';
import 'package:mornye/providers/download_history_provider.dart';
import 'package:mornye/services/history_database.dart';

typedef TrackHistoryForRow = ProviderListenable<bool> Function(int index);

/// Retains derived lookups while the immutable source list is unchanged.
/// Callers replace their list for metadata, order, or filter changes.
class TrackHistorySnapshot {
  List<Track>? _source;
  HistoryBatchLookupRequest request = HistoryBatchLookupRequest.snapshot([]);

  List<HistoryLookupRequest> get lookups => request.tracks;

  List<String> get lookupKeys => request.lookupKeys;

  static const _pageSize = 64;
  List<Track>? _pagedSource;
  late TrackHistoryForRow _pagedHistory;

  /// A long album or playlist needs only the history of rows near the
  /// viewport. Use positions in the original list so Find keeps a song's
  /// lookup even when its position in the results changes.
  TrackHistoryForRow pagedHistoryFor(List<Track> tracks) {
    if (identical(tracks, _pagedSource)) return _pagedHistory;
    _pagedSource = tracks;
    // An outgoing list can still build rows after its replacement arrives.
    final pages = <int, TrackHistoryForRow>{};
    return _pagedHistory = (index) {
      final start = index - index % _pageSize;
      final history = pages.putIfAbsent(start, () {
        final end = (start + _pageSize).clamp(0, tracks.length);
        return _rowsFor(
          HistoryBatchLookupRequest.snapshot(
            tracks.getRange(start, end).map(historyLookupForTrack),
          ),
        );
      });
      return history(index - start);
    };
  }

  /// Share one batch lookup while each mounted row watches just its song.
  /// Keep this order for lazy builders even if a later sort replaces [request].
  TrackHistoryForRow historyFor(List<Track> tracks) {
    update(tracks);
    return _rowsFor(request);
  }

  static TrackHistoryForRow _rowsFor(HistoryBatchLookupRequest request) {
    final keys = request.lookupKeys;
    final batch = downloadHistoryVisibleBatchExistsProvider(request);
    return (index) {
      final key = keys[index];
      return batch.select((existing) => existing.contains(key));
    };
  }

  void update(List<Track> tracks) {
    if (identical(tracks, _source)) return;
    _source = tracks;
    request = HistoryBatchLookupRequest.snapshot(
      tracks.map(historyLookupForTrack),
    );
  }
}
