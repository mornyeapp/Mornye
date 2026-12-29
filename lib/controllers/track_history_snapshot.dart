import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show ProviderListenable;
import 'package:mornye/models/track.dart';
import 'package:mornye/providers/download_history_provider.dart';
import 'package:mornye/services/history_database.dart';

typedef TrackHistoryForRow = ProviderListenable<bool> Function(int index);

/// Retains derived lookups while the immutable source list is unchanged.
/// Callers replace their list for metadata, order, or filter changes.
class TrackHistorySnapshot {
  /// With the [WidgetRef] of a page, its opened lookups live as long as that
  /// page and their neighbours start early. Without one a lookup lives as
  /// long as its rows.
  TrackHistorySnapshot([this._page]);

  static const _pageSize = 64;
  final WidgetRef? _page;
  List<Track>? _pagedSource;
  TrackHistoryForRow? _pagedHistory;
  List<ProviderSubscription<void>> _kept = [];

  /// Lets go of the list and its lookups.
  void clear() {
    _pagedSource = null;
    _pagedHistory = null;
    for (final lookup in _kept) {
      lookup.close();
    }
    _kept = [];
  }

  /// A long album or playlist needs only the history of rows near the
  /// viewport. Use positions in the original list so Find keeps a song's
  /// lookup even when its position in the results changes.
  TrackHistoryForRow pagedHistoryFor(List<Track> tracks) {
    if (identical(tracks, _pagedSource)) return _pagedHistory!;
    clear();
    _pagedSource = tracks;
    final kept = _kept;
    // An outgoing list can still build rows after its replacement arrives.
    final pages = <int, TrackHistoryForRow>{};

    TrackHistoryForRow open(int start) => pages.putIfAbsent(start, () {
      final end = (start + _pageSize).clamp(0, tracks.length);
      final request = HistoryBatchLookupRequest.snapshot(
        tracks.getRange(start, end).map(historyLookupForTrack),
      );
      final batch = downloadHistoryVisibleBatchExistsProvider(request);
      final page = _page;
      if (page != null && identical(kept, _kept) && page.context.mounted) {
        // Paused, it keeps the answer without asking the database again at
        // every download. A row that comes back brings it up to date.
        kept.add(page.listenManual(batch, (_, _) {})..pause());
      }
      return (offset) {
        final key = request.lookupKeys[offset];
        return batch.select((existing) => existing.contains(key));
      };
    });

    return _pagedHistory = (index) {
      final offset = index % _pageSize;
      final start = index - offset;
      final history = open(start);
      if (_page != null) {
        // The answer should be there before a scroll reaches its rows.
        final next = offset < _pageSize ~/ 2
            ? start - _pageSize
            : start + _pageSize;
        if (next >= 0 && next < tracks.length) open(next);
      }
      return history(offset);
    };
  }
}
