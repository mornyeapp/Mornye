import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mornye/models/library_collections.dart';
import 'package:mornye/services/library_directory_index.dart'
    show compareNaturally;
import 'package:mornye/utils/logger.dart';
import 'package:shared_preferences/shared_preferences.dart';

final _log = AppLogger('CollectionTrackSort');

/// How a playlist, Liked Songs or the Wishlist lists its songs. [custom] is
/// the saved order, the one Edit order changes. Every other sort can be
/// combined with the rest, see [sortCollectionEntries].
enum CollectionTrackSort {
  custom,
  title,
  artist,
  album,
  trackNumber,
  latest,
  release,
}

/// The sorts a collection can combine, in the order the sort sheet lists them.
const collectionCombinableSorts = <CollectionTrackSort>[
  CollectionTrackSort.title,
  CollectionTrackSort.artist,
  CollectionTrackSort.album,
  CollectionTrackSort.trackNumber,
  CollectionTrackSort.latest,
  CollectionTrackSort.release,
];

/// Release dates newest first; a song without one sorts last.
int _compareReleaseDates(String? first, String? second) {
  final firstDate = (first ?? '').trim();
  final secondDate = (second ?? '').trim();
  if (firstDate.isEmpty && secondDate.isEmpty) return 0;
  if (firstDate.isEmpty) return 1;
  if (secondDate.isEmpty) return -1;
  return secondDate.compareTo(firstDate);
}

/// The key of a user playlist in [collectionTrackSortsProvider]; Liked Songs
/// and the Wishlist use `loved` and `wishlist`.
String playlistTrackSortKey(String playlistId) => 'playlist:$playlistId';

typedef _Compare = int Function(CollectionTrackEntry a, CollectionTrackEntry b);

int _byName(String a, String b) => compareNaturally(a.trim(), b.trim());

/// A disc or track number that is missing or not positive is unknown.
int? _known(int? number) => number != null && number > 0 ? number : null;

/// Sorts after every real track number.
const _unnumbered = 1 << 30;

/// The order of an album: by disc, then by number. A song with no disc counts
/// as disc 1 and a song with no number comes after the numbered ones.
int _byDiscAndNumber(CollectionTrackEntry a, CollectionTrackEntry b) {
  final disc = (_known(a.track.discNumber) ?? 1).compareTo(
    _known(b.track.discNumber) ?? 1,
  );
  if (disc != 0) return disc;
  return (_known(a.track.trackNumber) ?? _unnumbered).compareTo(
    _known(b.track.trackNumber) ?? _unnumbered,
  );
}

/// What [sort] compares songs by.
_Compare _compareBy(CollectionTrackSort sort) => switch (sort) {
  CollectionTrackSort.custom => (a, b) => 0,
  CollectionTrackSort.title => (a, b) => _byName(a.track.name, b.track.name),
  CollectionTrackSort.artist => (a, b) => _byName(
    a.track.artistName,
    b.track.artistName,
  ),
  CollectionTrackSort.album => (a, b) => _byName(
    a.track.albumName,
    b.track.albumName,
  ),
  CollectionTrackSort.trackNumber => _byDiscAndNumber,
  CollectionTrackSort.latest => (a, b) => b.addedAt.compareTo(a.addedAt),
  CollectionTrackSort.release => (a, b) => _compareReleaseDates(
    a.track.releaseDate,
    b.track.releaseDate,
  ),
};

/// The order of one album's songs: disc and number, then title.
int _inTrackOrder(CollectionTrackEntry a, CollectionTrackEntry b) {
  final order = _byDiscAndNumber(a, b);
  return order != 0 ? order : _byName(a.track.name, b.track.name);
}

/// The order of a whole album: album name, then its songs in track order.
int _inAlbumOrder(CollectionTrackEntry a, CollectionTrackEntry b) {
  final album = _byName(a.track.albumName, b.track.albumName);
  return album != 0 ? album : _inTrackOrder(a, b);
}

/// How [sort] settles its own ties, as it does alone: an artist and a release
/// date keep each album together in track order, and an album lists its songs
/// by disc and number.
_Compare? _settleTies(CollectionTrackSort sort) => switch (sort) {
  CollectionTrackSort.artist || CollectionTrackSort.release => _inAlbumOrder,
  CollectionTrackSort.album => _inTrackOrder,
  _ => null,
};

/// [sorts] without [CollectionTrackSort.custom] and repeats, in the order of
/// their first pick.
List<CollectionTrackSort> _normalized(Iterable<CollectionTrackSort> sorts) => [
  for (final sort in sorts.toSet())
    if (sort != CollectionTrackSort.custom) sort,
];

/// [entries] as [sorts] list them. The first sort decides the order and each
/// later one settles the ties the sorts before it leave, in the order they
/// were picked. The last sort then settles what is left as it does alone (an
/// artist or release date by album order, an album by disc and number), and
/// songs that are still
/// tied keep the saved order. Names compare as a file manager does.
/// [CollectionTrackSort.custom] and repeated sorts add nothing, and without
/// sorts the saved order stays.
List<CollectionTrackEntry> sortCollectionEntries(
  List<CollectionTrackEntry> entries,
  List<CollectionTrackSort> sorts,
) {
  final picked = _normalized(sorts);
  if (picked.isEmpty || entries.length < 2) return entries;
  final steps = [for (final sort in picked) _compareBy(sort)];
  final settle = _settleTies(picked.last);
  int compare(CollectionTrackEntry a, CollectionTrackEntry b) {
    for (final step in steps) {
      final order = step(a, b);
      if (order != 0) return order;
    }
    return settle?.call(a, b) ?? 0;
  }

  final indexed = entries.indexed.toList()
    ..sort((a, b) {
      final order = compare(a.$2, b.$2);
      return order != 0 ? order : a.$1.compareTo(b.$1);
    });
  return [for (final (_, entry) in indexed) entry];
}

const List<CollectionTrackSort> _noSorts = [];

/// The sorts of [key] in [sorts], in the order they apply. None means the
/// saved order. A collection keeps the same list until its sorts change.
List<CollectionTrackSort> collectionTrackSortsIn(
  Map<String, List<CollectionTrackSort>> sorts,
  String key,
) => sorts[key] ?? _noSorts;

final collectionTrackSortsProvider =
    NotifierProvider<
      CollectionTrackSorts,
      Map<String, List<CollectionTrackSort>>
    >(CollectionTrackSorts.new);

/// The collections whose songs are not listed in their saved order.
class CollectionTrackSorts
    extends Notifier<Map<String, List<CollectionTrackSort>>> {
  static const _prefsKey = 'collection_track_sorts';
  Future<void>? _loading;

  @override
  Map<String, List<CollectionTrackSort>> build() {
    _loading = _load();
    return const {};
  }

  /// Reads a saved value: the list of sort names, or the one name that
  /// earlier versions saved. Unknown names are skipped.
  static List<CollectionTrackSort>? _decode(
    Object? value,
    Map<String, CollectionTrackSort> byName,
  ) {
    final sorts = <CollectionTrackSort>[];
    for (final name in value is List ? value : [value]) {
      final sort = name is String ? byName[name] : null;
      if (sort != null) sorts.add(sort);
    }
    final normalized = _normalized(sorts);
    return normalized.isEmpty
        ? null
        : List<CollectionTrackSort>.unmodifiable(normalized);
  }

  Future<void> _load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final json = jsonDecode(prefs.getString(_prefsKey) ?? '{}');
      if (json is! Map || json.isEmpty || !ref.mounted) return;
      final byName = CollectionTrackSort.values.asNameMap();
      final loaded = <String, List<CollectionTrackSort>>{};
      for (final entry in json.entries) {
        final key = entry.key;
        final sorts = key is String ? _decode(entry.value, byName) : null;
        if (sorts != null) loaded[key as String] = sorts;
      }
      state = {...loaded, ...state};
    } catch (error) {
      _log.w('Ignoring saved collection sorts: ${error.runtimeType}');
    }
  }

  /// Lists the songs of [key] by [sorts], the first deciding the order. No
  /// sorts, or only [CollectionTrackSort.custom], restore the saved order.
  void setSorts(String key, List<CollectionTrackSort> sorts) {
    final next = List<CollectionTrackSort>.unmodifiable(_normalized(sorts));
    if (listEquals(collectionTrackSortsIn(state, key), next)) return;
    state = {
      for (final entry in state.entries)
        if (entry.key != key) entry.key: entry.value,
      if (next.isNotEmpty) key: next,
    };
    unawaited(_save());
  }

  /// One sort alone, or the saved order for [CollectionTrackSort.custom].
  void setSort(String key, CollectionTrackSort sort) => setSorts(key, [sort]);

  Future<void> _save() async {
    try {
      await _loading;
      if (!ref.mounted) return;
      final saved = jsonEncode({
        for (final entry in state.entries)
          entry.key: [for (final sort in entry.value) sort.name],
      });
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_prefsKey, saved);
    } catch (error) {
      _log.w('Could not save the collection sort: ${error.runtimeType}');
    }
  }
}
