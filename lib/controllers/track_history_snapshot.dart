import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show ProviderListenable;
import 'package:mornye/models/track.dart';
import 'package:mornye/providers/download_history_provider.dart';
import 'package:mornye/services/history_database.dart';

/// Retains derived lookups while the immutable source list is unchanged.
/// Callers replace their list for metadata, order, or filter changes.
class TrackHistorySnapshot {
  List<Track>? _source;
  HistoryBatchLookupRequest request = HistoryBatchLookupRequest.snapshot([]);

  List<HistoryLookupRequest> get lookups => request.tracks;

  List<String> get lookupKeys => request.lookupKeys;

  /// Share one batch lookup while each mounted row watches just its song.
  /// Keep this order for lazy builders even if a later sort replaces [request].
  ProviderListenable<bool> Function(int index) historyFor(List<Track> tracks) {
    update(tracks);
    final keys = lookupKeys;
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
