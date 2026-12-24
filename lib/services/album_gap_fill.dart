import 'dart:async';

import 'package:mornye/models/track.dart';

/// A Library album that misses songs, as its tags tell.
class AlbumGap {
  const AlbumGap({
    required this.name,
    required this.artist,
    required this.slots,
    this.expected,
    this.discTotals = const {},
    this.discs,
  });

  /// From the [rows] of the album's songs: `disc`, `track_number`,
  /// `total_tracks` and `total_discs` each.
  factory AlbumGap.fromRows({
    required String name,
    required String artist,
    required Iterable<Map<String, Object?>> rows,
    int? expected,
  }) {
    final slots = <(int, int)>{};
    final discTotals = <int, int>{};
    int? discs;
    for (final row in rows) {
      final disc = _count(row['disc']) ?? 1;
      final track = _count(row['track_number']) ?? 0;
      if (track <= 0) continue;
      slots.add((disc, track));
      final total = _count(row['total_tracks']) ?? 0;
      if (total > (discTotals[disc] ?? 0)) discTotals[disc] = total;
      final of = _count(row['total_discs']) ?? 0;
      if (of > (discs ?? 0)) discs = of;
    }
    return AlbumGap(
      name: name,
      artist: artist,
      expected: expected,
      slots: slots,
      discTotals: discTotals,
      discs: discs,
    );
  }

  final String name;
  final String artist;

  /// How many songs the album has in all, when its tags agree on it.
  final int? expected;

  /// How many songs are missing, when [expected] is known.
  int? get missing => switch (expected) {
    final total? when total > slots.length => total - slots.length,
    _ => null,
  };

  /// The (disc, track number) places the Library holds.
  final Set<(int, int)> slots;

  /// The songs the tags give a disc, by disc. Some tags count the whole
  /// album here instead.
  final Map<int, int> discTotals;

  /// The discs the tags give the album.
  final int? discs;
}

/// What a search for the Library's missing songs found.
class AlbumGapFill {
  const AlbumGapFill({
    this.tracks = const [],
    this.albums = 0,
    this.unmatched = 0,
  });

  final List<Track> tracks;

  /// Albums whose missing songs were found.
  final int albums;

  /// Albums no catalog has in the edition the Library holds.
  final int unmatched;
}

final _notWord = RegExp(r'[^\p{L}\p{N}\s]', unicode: true);
final _spaces = RegExp(r'\s+');

String _plain(Object? value) => '${value ?? ''}'
    .toLowerCase()
    .replaceAll(_notWord, ' ')
    .replaceAll(_spaces, ' ')
    .trim();

int? _count(Object? value) => switch (value) {
  final num count => count.toInt(),
  final String text => int.tryParse(text),
  _ => null,
};

/// The catalog albums among search [results] that may be [album], likeliest
/// first: the same name, by the same artist where a result names one, and
/// not known to hold another number of songs than [album] expects.
List<Map<String, dynamic>> catalogAlbumCandidates(
  List<Map<String, dynamic>> results,
  AlbumGap album, {
  int limit = 2,
}) {
  final name = _plain(album.name);
  final artist = _plain(album.artist);
  if (name.isEmpty) return const [];
  final sure = <Map<String, dynamic>>[];
  final maybe = <Map<String, dynamic>>[];
  for (final result in results) {
    // A search may answer songs and artists of that name as well.
    final kind = '${result['item_type'] ?? ''}'.toLowerCase();
    if (kind.isNotEmpty && kind != 'album') continue;
    if (_plain(result['name']) != name) continue;
    final by = _plain(result['artists'] ?? result['artist']);
    if (artist.isNotEmpty &&
        by.isNotEmpty &&
        !by.contains(artist) &&
        !artist.contains(by)) {
      continue;
    }
    final songs = _count(result['total_tracks'] ?? result['totalTracks']);
    final expected = album.expected;
    if (songs == null || songs <= 0 || expected == null) {
      maybe.add(result);
    } else if (songs == expected) {
      sure.add(result);
    }
  }
  return [...sure, ...maybe].take(limit).toList(growable: false);
}

/// The songs of a catalog album ([tracks], in album order) that [album]
/// holds no place for. Null when it is another edition: not the number of
/// songs [album] expects (in all, or else disc by disc), or without a place
/// the Library holds.
List<Track>? missingAlbumSongs(AlbumGap album, List<Track> tracks) {
  if (tracks.isEmpty) return null;
  // A catalog that numbers no song lists them in order on one disc.
  final numbered = tracks.any((track) => (track.trackNumber ?? 0) > 0);
  final places = <(int, int), Track>{};
  for (final (index, track) in tracks.indexed) {
    final number = numbered ? track.trackNumber ?? 0 : index + 1;
    final disc = track.discNumber ?? 0;
    final place = (disc > 0 ? disc : 1, number);
    if (number <= 0 || places.containsKey(place)) return null;
    places[place] = track;
  }
  final expected = album.expected;
  if (expected != null) {
    if (places.length != expected) return null;
  } else {
    // Tags that do not add up to one count still give each disc its own.
    if (album.discTotals.isEmpty || places.length <= album.slots.length) {
      return null;
    }
    final onDisc = <int, int>{};
    for (final (disc, _) in places.keys) {
      onDisc[disc] = (onDisc[disc] ?? 0) + 1;
    }
    final discs = album.discs;
    if (discs != null && onDisc.length != discs) return null;
    for (final MapEntry(key: disc, value: total) in album.discTotals.entries) {
      if (onDisc[disc] != total && places.length != total) return null;
    }
  }
  if (!album.slots.every(places.containsKey)) return null;
  return [
    for (final MapEntry(key: place, value: track) in places.entries)
      if (!album.slots.contains(place)) track,
  ];
}

/// The missing songs of [album] from the first of [providers] that has it
/// in the Library's edition, or null. [search] finds albums by a query and
/// [songs] lists a found album's songs; a failing one counts as no answer.
Future<List<Track>?> lookUpAlbumGap(
  AlbumGap album, {
  required List<String> providers,
  required Future<List<Map<String, dynamic>>> Function(
    String providerId,
    String query,
  )
  search,
  required Future<List<Track>> Function(
    String providerId,
    Map<String, dynamic> album,
  )
  songs,
}) async {
  final query = album.artist.isEmpty
      ? album.name
      : '${album.name} ${album.artist}';
  for (final provider in providers) {
    var found = const <Map<String, dynamic>>[];
    try {
      found = catalogAlbumCandidates(await search(provider, query), album);
    } on Object {
      continue;
    }
    for (final candidate in found) {
      final owner = '${candidate['provider_id'] ?? candidate['source'] ?? ''}'
          .trim();
      try {
        final missing = missingAlbumSongs(
          album,
          await songs(owner.isEmpty ? provider : owner, candidate),
        );
        if (missing != null) return missing;
      } on Object {
        continue;
      }
    }
  }
  return null;
}

/// Looks every album of [albums] up with [lookUp], [parallel] at a time.
/// [lookUp] answers an album's missing songs, or null when no catalog has
/// it. [onProgress] hears how many are done, and the search ends early once
/// [cancelled] says so.
Future<AlbumGapFill> findMissingAlbumSongs(
  List<AlbumGap> albums, {
  required Future<List<Track>?> Function(AlbumGap album) lookUp,
  void Function(int done)? onProgress,
  bool Function()? cancelled,
  int parallel = 3,
}) async {
  final found = List<List<Track>?>.filled(albums.length, null);
  var next = 0;
  var done = 0;
  Future<void> work() async {
    while (next < albums.length && !(cancelled?.call() ?? false)) {
      final index = next++;
      try {
        found[index] = await lookUp(albums[index]);
      } on Object {
        // Counted with the albums no catalog has.
      }
      done++;
      onProgress?.call(done);
    }
  }

  await Future.wait([for (var i = 0; i < parallel; i++) work()]);
  final tracks = [for (final songs in found) ...?songs];
  final matched = found.where((songs) => songs?.isNotEmpty ?? false).length;
  return AlbumGapFill(
    tracks: tracks,
    albums: matched,
    unmatched: done - found.where((songs) => songs != null).length,
  );
}
