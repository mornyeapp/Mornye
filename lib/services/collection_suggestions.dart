import 'package:mornye/models/extension.dart';
import 'package:mornye/models/track.dart';

/// Songs suggested under an album, single or playlist and how they were
/// found.
class CollectionSuggestions {
  const CollectionSuggestions({required this.tracks, required this.related});

  static const empty = CollectionSuggestions(tracks: [], related: false);

  final List<Track> tracks;

  /// From an extension's `getRelatedTracks`; false for songs searched by
  /// the collection's artists.
  final bool related;
}

/// Where suggestions come from: an extension that suggests related songs,
/// else a metadata provider searched by the collection's artists.
class CollectionSuggestionSource {
  const CollectionSuggestionSource({
    required this.extensionId,
    required this.related,
    this.searchExtensionId,
  });

  final String extensionId;
  final bool related;

  /// The metadata provider searched by artist when a [related] source fails
  /// or has no songs like these. Null without one.
  final String? searchExtensionId;
}

/// How many songs a collection shows as suggestions.
const collectionSuggestionCount = 10;

/// How many collection songs a request starts from. Extensions make about
/// one request per seed (a few send megabytes each), and a refresh moves on
/// to other seeds.
const collectionSuggestionSeedCount = 3;

/// The extension to ask for suggestions like [seeds]: an enabled one with
/// `relatedTracks`, the earliest in the metadata provider order, as the
/// person ranked them. Among those the order does not rank, the one most
/// seeds came from (it can use their IDs instead of looking them up).
/// Without one, the first enabled metadata provider searches by artist.
CollectionSuggestionSource? collectionSuggestionSource(
  ExtensionState state,
  List<Track> seeds,
) {
  final enabled = [
    for (final extension in state.extensions)
      if (extension.enabled) extension,
  ];
  int rank(Extension extension) {
    final index = state.metadataProviderPriority.indexOf(extension.id);
    return index < 0 ? state.metadataProviderPriority.length : index;
  }

  final related = enabled.where((e) => e.hasRelatedTracks).toList()
    ..sort((a, b) {
      final byRank = rank(a).compareTo(rank(b));
      if (byRank != 0) return byRank;
      int from(Extension extension) =>
          seeds.where((seed) => seed.source == extension.id).length;
      return from(b).compareTo(from(a));
    });
  final search = enabled.where((e) => e.hasMetadataProvider).toList()
    ..sort((a, b) => rank(a).compareTo(rank(b)));
  if (related.isNotEmpty) {
    return CollectionSuggestionSource(
      extensionId: related.first.id,
      related: true,
      // The same extension when it can search: its songs match its seeds.
      searchExtensionId: related.first.hasMetadataProvider
          ? related.first.id
          : search.firstOrNull?.id,
    );
  }
  if (search.isEmpty) return null;
  return CollectionSuggestionSource(
    extensionId: search.first.id,
    related: false,
  );
}

/// The extension IDs [collectionSuggestionSource] chooses between, so a
/// change of anything else in [state] keeps loaded suggestions.
String collectionSuggestionSourceKey(ExtensionState state) => [
  for (final extension in state.extensions)
    if (extension.enabled &&
        (extension.hasRelatedTracks || extension.hasMetadataProvider))
      '${extension.id}:${extension.hasRelatedTracks}',
  ...state.metadataProviderPriority,
].join(',');

/// Up to [count] of [tracks] (most important first) to start from, one per
/// artist while others remain. [round] moves on to later songs, so a
/// refresh suggests from another part of the collection.
List<Track> collectionSuggestionSeeds(
  List<Track> tracks, {
  int round = 0,
  int count = collectionSuggestionSeedCount,
}) {
  if (tracks.isEmpty) return const [];
  final start = (round * count) % tracks.length;
  final rotated = [...tracks.skip(start), ...tracks.take(start)];
  final seeds = <Track>[];
  final artists = <String>{};
  for (final track in rotated) {
    if (seeds.length == count) break;
    if (artists.add(_artistKey(track.artistName))) seeds.add(track);
  }
  for (final track in rotated) {
    if (seeds.length == count) break;
    if (!seeds.contains(track)) seeds.add(track);
  }
  return seeds;
}

/// A seed as `getRelatedTracks` takes it.
Map<String, dynamic> collectionSuggestionSeedJson(Track track) => {
  'id': track.id,
  'name': track.name,
  'artists': track.artistName,
  'album_name': track.albumName,
  'isrc': track.isrc,
  'duration_ms': track.duration * 1000,
  'provider_id': track.source,
};

/// [candidates] without songs already in [collection] or repeated, at most
/// [limit].
List<Track> filterCollectionSuggestions(
  Iterable<Track> candidates,
  Iterable<Track> collection, {
  int limit = collectionSuggestionCount,
}) => _filterByKeys(candidates, collectionSuggestionKeys(collection), limit);

/// What identifies the songs of [collection], as
/// [filterCollectionSuggestions] matches them.
Set<String> collectionSuggestionKeys(Iterable<Track> collection) => {
  for (final track in collection) ..._trackKeys(track),
};

List<Track> _filterByKeys(
  Iterable<Track> candidates,
  Set<String> collectionKeys,
  int limit,
) {
  final seen = <String>{};
  final result = <Track>[];
  for (final track in candidates) {
    if (result.length == limit) break;
    if (track.name.trim().isEmpty) continue;
    final keys = _trackKeys(track);
    if (keys.any((key) => collectionKeys.contains(key) || seen.contains(key))) {
      continue;
    }
    seen.addAll(keys);
    result.add(track);
  }
  return result;
}

/// [filterCollectionSuggestions] for a page that rebuilds: keeps the
/// collection's keys while its songs' titles, artists and ISRCs stay the
/// same, and the result while the candidate tracks and order stay the same.
class CollectionSuggestionFilter {
  List<Track> _collection = const [];
  Set<String>? _keys;
  List<Track>? _candidates;
  List<Track> _result = const [];

  List<Track> call(List<Track> candidates, List<Track> collection) {
    var keys = _keys;
    if (keys == null || !_sameMatchFields(_collection, collection)) {
      _collection = List.of(collection, growable: false);
      keys = _keys = collectionSuggestionKeys(collection);
      _candidates = null;
    }
    if (!_sameCandidates(_candidates, candidates)) {
      _candidates = List.of(candidates, growable: false);
      _result = _filterByKeys(candidates, keys, collectionSuggestionCount);
    }
    return _result;
  }

  static bool _sameCandidates(List<Track>? previous, List<Track> next) {
    if (previous == null || previous.length != next.length) return false;
    for (var i = 0; i < next.length; i++) {
      if (!identical(previous[i], next[i])) return false;
    }
    return true;
  }

  static bool _sameMatchFields(List<Track> previous, List<Track> next) {
    if (previous.length != next.length) return false;
    for (var i = 0; i < next.length; i++) {
      final a = previous[i];
      final b = next[i];
      if (identical(a, b)) continue;
      if (a.name != b.name ||
          a.artistName != b.artistName ||
          a.isrc != b.isrc) {
        return false;
      }
    }
    return true;
  }
}

/// Takes one song from each list in turn, so no artist's search fills the
/// suggestions.
List<T> interleaveSuggestions<T>(List<List<T>> lists) {
  final result = <T>[];
  for (var i = 0; lists.any((list) => i < list.length); i++) {
    for (final list in lists) {
      if (i < list.length) result.add(list[i]);
    }
  }
  return result;
}

/// The artists [seeds] were searched by when no extension suggests related
/// songs: each distinct first artist once, in seed order.
List<String> collectionSuggestionArtists(List<Track> seeds) {
  final keys = <String>{};
  return [
    for (final seed in seeds)
      if (_primaryArtist(seed.artistName) case final artist
          when artist.isNotEmpty && keys.add(artist.toLowerCase()))
        artist,
  ];
}

/// Loads suggestions for [tracks] (most important first) from [source].
/// [related] asks an extension for songs like the seeds; [search] finds
/// songs by an artist, also when [related] fails or finds none. At most
/// [limit] come back.
Future<CollectionSuggestions> loadCollectionSuggestions({
  required List<Track> tracks,
  required CollectionSuggestionSource source,
  required int round,
  required Future<List<Map<String, dynamic>>> Function(
    String extensionId,
    List<Map<String, dynamic>> seeds,
    int limit,
  )
  related,
  required Future<List<Map<String, dynamic>>> Function(
    String extensionId,
    String query,
  )
  search,
  int limit = collectionSuggestionCount,
}) async {
  final seeds = collectionSuggestionSeeds(tracks, round: round);
  if (seeds.isEmpty) return CollectionSuggestions.empty;
  // Ask for more than shown: some are already in the collection.
  final asked = limit * 3;
  final searchId = source.related
      ? source.searchExtensionId
      : source.extensionId;
  if (source.related) {
    var found = const <Track>[];
    try {
      final results = await related(source.extensionId, [
        for (final seed in seeds) collectionSuggestionSeedJson(seed),
      ], asked);
      found = filterCollectionSuggestions(
        results.map((map) => Track.fromBackendMap(map)),
        tracks,
        limit: limit,
      );
    } on Object {
      // A service with no songs like these may fail instead of answering
      // none; the artists' own songs are suggested then.
      if (searchId == null) rethrow;
    }
    if (found.isNotEmpty || searchId == null) {
      return CollectionSuggestions(tracks: found, related: true);
    }
  }
  final artists = collectionSuggestionArtists(seeds).take(3).toList();
  final lists = await Future.wait([
    for (final artist in artists)
      search(searchId!, artist).then(
        (results) => [
          for (final map in results)
            if (Track.fromBackendMap(map) case final track
                when _artistKey(
                  track.artistName,
                ).contains(artist.toLowerCase()))
              track,
        ],
        onError: (Object _) => <Track>[],
      ),
  ]);
  return CollectionSuggestions(
    tracks: filterCollectionSuggestions(
      interleaveSuggestions(lists),
      tracks,
      limit: limit,
    ),
    related: false,
  );
}

String _primaryArtist(String artists) => artists
    .split(RegExp(r'\s*(?:,|;|&| feat\.? | ft\.? | x )\s*'))
    .first
    .trim();

String _artistKey(String artists) => artists.trim().toLowerCase();

String _titleKey(String name) => name
    .toLowerCase()
    .replaceAll(RegExp(r'\s*[(\[].*?[)\]]'), '')
    .replaceAll(RegExp(r'\s+'), ' ')
    .trim();

/// What identifies [track] across sources: its ISRC, and its title with its
/// first artist.
List<String> _trackKeys(Track track) => [
  if (track.isrc?.trim() case final isrc? when isrc.isNotEmpty)
    'isrc:${isrc.toUpperCase()}',
  'name:${_titleKey(track.name)}|${_primaryArtist(track.artistName).toLowerCase()}',
];
