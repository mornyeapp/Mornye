import 'package:mornye/models/track.dart';
import 'package:mornye/providers/extension_provider.dart';

bool looksLikeUrlOrSpotifyUri(String text) =>
    text.startsWith('http') || text.startsWith('spotify:');

class HomeSearchResultBuckets {
  final List<Track> realTracks;
  final List<int> realTrackIndexes;
  final List<Track> albumItems;
  final List<Track> playlistItems;
  final List<Track> artistItems;

  HomeSearchResultBuckets({
    required this.realTracks,
    required this.realTrackIndexes,
    required this.albumItems,
    required this.playlistItems,
    required this.artistItems,
  });

  // A repeated song keeps its own position in the original search results.
  late final desktopTrackIds = [
    for (var i = 0; i < realTracks.length; i++)
      '${realTracks[i].id}#${realTrackIndexes[i]}',
  ];

  HomeSearchSortOption? _order;
  HomeSearchResultBuckets? _sorted;

  /// List and grid share the current ordering of this result set.
  HomeSearchResultBuckets sorted(HomeSearchSortOption option) {
    if (option == HomeSearchSortOption.defaultOrder) return this;
    if (option == _order) return _sorted!;

    List<T> order<T>(List<T> items, Track Function(T) song) =>
        sortHomeSearchItems<T>(
          items: items,
          option: option,
          nameOf: (item) => song(item).name,
          artistOf: (item) => song(item).artistName,
          durationOf: (item) => song(item).duration,
          dateOf: (item) => song(item).releaseDate,
          albumOf: (item) => song(item).albumName,
          discOf: (item) => song(item).discNumber,
          trackOf: (item) => song(item).trackNumber,
        );

    List<Track> collections(List<Track> items) {
      if (items.length < 2 ||
          option == HomeSearchSortOption.durationAsc ||
          option == HomeSearchSortOption.durationDesc) {
        return items;
      }
      return order(items, (item) => item);
    }

    final songs = order<int>(
      List.generate(realTracks.length, (i) => i, growable: false),
      (i) => realTracks[i],
    );
    final sorted = HomeSearchResultBuckets(
      realTracks: [for (final i in songs) realTracks[i]],
      realTrackIndexes: [for (final i in songs) realTrackIndexes[i]],
      albumItems: collections(albumItems),
      playlistItems: collections(playlistItems),
      artistItems: collections(artistItems),
    );
    _order = option;
    return _sorted = sorted;
  }
}

HomeSearchResultBuckets bucketHomeSearchResults(List<Track> tracks) {
  final realTracks = <Track>[];
  final realTrackIndexes = <int>[];
  final albumItems = <Track>[];
  final playlistItems = <Track>[];
  final artistItems = <Track>[];

  for (var index = 0; index < tracks.length; index++) {
    final track = tracks[index];
    if (!track.isCollection) {
      realTracks.add(track);
      realTrackIndexes.add(index);
    }
    if (track.isAlbumItem) albumItems.add(track);
    if (track.isPlaylistItem) playlistItems.add(track);
    if (track.isArtistItem) artistItems.add(track);
  }

  return HomeSearchResultBuckets(
    realTracks: realTracks,
    realTrackIndexes: realTrackIndexes,
    albumItems: albumItems,
    playlistItems: playlistItems,
    artistItems: artistItems,
  );
}

enum HomeSearchSortOption {
  defaultOrder,
  titleAsc,
  titleDesc,
  artistAsc,
  artistDesc,
  durationAsc,
  durationDesc,
  dateAsc,
  dateDesc,
}

List<T> sortHomeSearchItems<T>({
  required List<T> items,
  required HomeSearchSortOption option,
  required String Function(T) nameOf,
  required String Function(T) artistOf,
  required int Function(T) durationOf,
  required String? Function(T) dateOf,
  String Function(T)? albumOf,
  int? Function(T)? discOf,
  int? Function(T)? trackOf,
}) {
  List<T> byText(String Function(T) read, {required bool descending}) {
    // Normalize each title or artist once, outside the sort comparisons.
    final keyed = [for (final item in items) (read(item).toLowerCase(), item)];
    keyed.sort(
      (a, b) => descending ? b.$1.compareTo(a.$1) : a.$1.compareTo(b.$1),
    );
    return [for (final entry in keyed) entry.$2];
  }

  switch (option) {
    case HomeSearchSortOption.defaultOrder:
      return items;
    case HomeSearchSortOption.titleAsc:
    case HomeSearchSortOption.titleDesc:
      return byText(
        nameOf,
        descending: option == HomeSearchSortOption.titleDesc,
      );
    case HomeSearchSortOption.artistAsc:
    case HomeSearchSortOption.artistDesc:
      return byText(
        artistOf,
        descending: option == HomeSearchSortOption.artistDesc,
      );
    case HomeSearchSortOption.durationAsc:
      return List.of(items)
        ..sort((a, b) => durationOf(a).compareTo(durationOf(b)));
    case HomeSearchSortOption.durationDesc:
      return List.of(items)
        ..sort((a, b) => durationOf(b).compareTo(durationOf(a)));
    case HomeSearchSortOption.dateAsc:
    case HomeSearchSortOption.dateDesc:
      // Normalize once. Undated songs stay last and songs of the same
      // album stay in track order even when the newest albums come first.
      final newest = option == HomeSearchSortOption.dateDesc;
      final keyed = [
        for (final item in items)
          (
            item: item,
            date: (dateOf(item) ?? '').trim(),
            album: (albumOf?.call(item) ?? '').toLowerCase(),
            disc: discOf?.call(item) ?? 1,
            number: trackOf?.call(item) ?? 999,
            name: nameOf(item).toLowerCase(),
          ),
      ];
      keyed.sort((a, b) {
        if (a.date.isEmpty != b.date.isEmpty) return a.date.isEmpty ? 1 : -1;
        final date = a.date.compareTo(b.date);
        if (date != 0) return newest ? -date : date;
        final album = a.album.compareTo(b.album);
        if (album != 0) return album;
        final disc = a.disc.compareTo(b.disc);
        if (disc != 0) return disc;
        final number = a.number.compareTo(b.number);
        return number != 0 ? number : a.name.compareTo(b.name);
      });
      return [for (final entry in keyed) entry.item];
  }
}

/// Provider and filter selection rules shared by the home search surface and
/// its provider dropdown.
class HomeSearchProviderPolicy {
  const HomeSearchProviderPolicy._();

  static String? resolveProvider(
    String? explicitSearchProvider,
    List<Extension> extensions,
  ) {
    return resolveSearchExtension(extensions, explicitSearchProvider)?.id;
  }

  static bool hasProvider(
    String? explicitSearchProvider,
    List<Extension> extensions,
  ) {
    return resolveProvider(explicitSearchProvider, extensions) != null;
  }

  static String? sanitizeFilter(
    String? filter,
    String? currentSearchProvider,
    List<Extension> extensions,
  ) {
    if (filter == null || filter.isEmpty) {
      return null;
    }

    final canonicalFilter = canonicalFilterId(filter);
    if (currentSearchProvider == null || currentSearchProvider.isEmpty) {
      return switch (canonicalFilter) {
        'track' || 'artist' || 'album' || 'playlist' => canonicalFilter,
        _ => null,
      };
    }

    final extension = extensions
        .where(
          (candidate) =>
              candidate.id == currentSearchProvider && candidate.enabled,
        )
        .firstOrNull;
    final filters = extension?.searchBehavior?.filters;
    if (filters == null || filters.isEmpty) {
      return null;
    }

    return extension?.searchBehavior?.filterIdForKind(canonicalFilter);
  }

  static String canonicalFilterId(String value) =>
      canonicalExtensionSearchFilterId(value);

  static String? preferredFilter(
    String preferredSearchTab,
    String? currentSearchProvider,
    List<Extension> extensions,
  ) {
    final preferred = switch (preferredSearchTab) {
      'track' => 'track',
      'artist' => 'artist',
      'album' => 'album',
      'playlist' => 'playlist',
      _ => null,
    };

    return sanitizeFilter(preferred, currentSearchProvider, extensions);
  }

  static String displayFilterSelection(
    String? selectedSearchFilter,
    String preferredSearchTab,
    String? currentSearchProvider,
    List<Extension> extensions,
  ) {
    if (selectedSearchFilter == 'all') {
      return 'all';
    }
    if (selectedSearchFilter != null && selectedSearchFilter.isNotEmpty) {
      return sanitizeFilter(
            selectedSearchFilter,
            currentSearchProvider,
            extensions,
          ) ??
          'all';
    }
    return preferredFilter(
          preferredSearchTab,
          currentSearchProvider,
          extensions,
        ) ??
        'all';
  }
}
