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

  const HomeSearchResultBuckets({
    required this.realTracks,
    required this.realTrackIndexes,
    required this.albumItems,
    required this.playlistItems,
    required this.artistItems,
  });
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
  releaseAlbumNewest,
  releaseAlbumOldest,
}

/// Release dates for the release-album sorts, in the chosen direction. A
/// song without a release date always sorts last, in both directions.
int _compareSearchReleaseDates(
  String? first,
  String? second, {
  required bool newest,
}) {
  final firstDate = (first ?? '').trim();
  final secondDate = (second ?? '').trim();
  if (firstDate.isEmpty && secondDate.isEmpty) return 0;
  if (firstDate.isEmpty) return 1;
  if (secondDate.isEmpty) return -1;
  final order = firstDate.compareTo(secondDate);
  return newest ? -order : order;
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
      return List.of(items)
        ..sort((a, b) => (dateOf(a) ?? '').compareTo(dateOf(b) ?? ''));
    case HomeSearchSortOption.dateDesc:
      return List.of(items)
        ..sort((a, b) => (dateOf(b) ?? '').compareTo(dateOf(a) ?? ''));
    case HomeSearchSortOption.releaseAlbumNewest:
    case HomeSearchSortOption.releaseAlbumOldest:
      final newest = option == HomeSearchSortOption.releaseAlbumNewest;
      return List.of(items)..sort((a, b) {
        final date = _compareSearchReleaseDates(
          dateOf(a),
          dateOf(b),
          newest: newest,
        );
        if (date != 0) return date;
        final album = (albumOf?.call(a) ?? '').toLowerCase().compareTo(
          (albumOf?.call(b) ?? '').toLowerCase(),
        );
        if (album != 0) return album;
        final disc = (discOf?.call(a) ?? 1).compareTo(discOf?.call(b) ?? 1);
        if (disc != 0) return disc;
        final number = (trackOf?.call(a) ?? 999).compareTo(
          trackOf?.call(b) ?? 999,
        );
        if (number != 0) return number;
        return nameOf(a).toLowerCase().compareTo(nameOf(b).toLowerCase());
      });
  }
}

/// Provider and filter selection rules shared by the home search surface and
/// its provider dropdown.
class HomeSearchProviderPolicy {
  const HomeSearchProviderPolicy._();

  static Extension? defaultExtension(List<Extension> extensions) {
    return defaultSearchExtension(extensions);
  }

  static String? resolveProvider(
    String? explicitSearchProvider,
    List<Extension> extensions,
  ) {
    final explicit = explicitSearchProvider?.trim();
    if (explicit != null &&
        explicit.isNotEmpty &&
        extensions.any(
          (extension) =>
              extension.enabled &&
              extension.hasCustomSearch &&
              extension.id == explicit,
        )) {
      return explicit;
    }
    return defaultExtension(extensions)?.id;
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
