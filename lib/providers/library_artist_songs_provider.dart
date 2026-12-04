import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mornye/models/unified_library_item.dart';
import 'package:mornye/providers/library_song_reads.dart';
import 'package:mornye/utils/artist_utils.dart';
import 'package:mornye/utils/library_artist_name.dart';

/// Whether [item] is a song of the artist [artistKey] (a name as the
/// database compares it): the album artist, or one of the names the song's
/// artist tag lists.
bool libraryItemCreditsArtist(UnifiedLibraryItem item, String artistKey) {
  final requested = splitArtistNames(
    artistKey,
  ).map(libraryArtistKey).where((key) => key.isNotEmpty).toSet();
  if (requested.isEmpty) {
    final key = libraryArtistKey(artistKey);
    if (key.isNotEmpty) requested.add(key);
  }
  if (requested.isEmpty) return false;

  final albumArtist =
      item.historyItem?.albumArtist ?? item.localItem?.albumArtist;
  final albumCredits = splitArtistNames(albumArtist ?? '');
  if (albumCredits.any((name) => requested.contains(libraryArtistKey(name)))) {
    return true;
  }
  if (albumCredits.isEmpty &&
      requested.contains(libraryArtistKey(albumArtist))) {
    return true;
  }
  return splitArtistNames(
    item.artistName,
  ).any((name) => requested.contains(libraryArtistKey(name)));
}

/// Reads every song credited to [artist]. Query each individual name in a
/// joined legacy credit, then de-duplicate physical Library items by ID.
Future<List<UnifiedLibraryItem>> readLibraryArtistSongs({
  required String artist,
  required bool includeLocal,
}) async {
  final key = libraryArtistKey(artist);
  if (key.isEmpty) return const [];

  final names = splitArtistNames(artist);
  final queryNames = names.isEmpty ? [artist] : names;
  final byId = <String, UnifiedLibraryItem>{};
  for (final name in queryNames) {
    final songs = await readLibrarySongs(
      includeLocal: includeLocal,
      creditedArtist: name,
    );
    for (final song in songs) {
      byId.putIfAbsent(song.id, () => song);
    }
  }
  return [
    for (final song in byId.values)
      if (libraryItemCreditsArtist(song, artist)) song,
  ];
}

/// Every Library song of the artist with the given name, by title: the
/// songs of the artist's albums and the songs that credit the artist on
/// other albums.
final libraryArtistSongsProvider = FutureProvider.autoDispose
    .family<List<UnifiedLibraryItem>, String>(
      (ref, artist) => readLibraryArtistSongs(
        artist: artist,
        includeLocal: watchLibrarySongs(ref),
      ),
    );

/// Every Library song, by title, for the desktop All Artists page.
final libraryAllSongsProvider =
    FutureProvider.autoDispose<List<UnifiedLibraryItem>>(
      (ref) => readLibrarySongs(includeLocal: watchLibrarySongs(ref)),
    );
