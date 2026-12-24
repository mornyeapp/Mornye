import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show ProviderListenable;
import 'package:mornye/models/track.dart';
import 'package:mornye/providers/download_history_provider.dart';
import 'package:mornye/services/history_database.dart';

typedef TrackHistoryForRow = ProviderListenable<bool> Function(int index);

/// Retains derived lookups while the immutable source list is unchanged.
/// Callers replace their list for metadata, order, or filter changes.
class TrackHistorySnapshot {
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
        final request = HistoryBatchLookupRequest.snapshot(
          tracks.getRange(start, end).map(historyLookupForTrack),
        );
        final batch = downloadHistoryVisibleBatchExistsProvider(request);
        return (offset) {
          final key = request.lookupKeys[offset];
          return batch.select((existing) => existing.contains(key));
        };
      });
      return history(index - start);
    };
  }
}
