import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mornye/models/unified_library_item.dart';
import 'package:mornye/providers/library_song_reads.dart';
import 'package:mornye/services/library_queue_store.dart'
    show libraryCreditedArtistKeys;
import 'package:mornye/utils/artist_utils.dart';
import 'package:mornye/utils/library_artist_name.dart';

/// Whether [item] is a song of the artist [artistKey] (a name as the
/// database compares it): one of the names the album artist or the song's
/// artist tag lists.
bool libraryItemCreditsArtist(UnifiedLibraryItem item, String artistKey) {
  final albumArtist =
      item.historyItem?.albumArtist ?? item.localItem?.albumArtist;
  final owner = libraryAlbumArtistKey(albumArtist, item.artistName);
  if (owner == artistKey ||
      libraryCreditedArtistKeys(owner).contains(artistKey)) {
    return true;
  }
  return splitArtistNames(
    item.artistName,
  ).any((name) => libraryArtistKey(name) == artistKey);
}

/// Every Library song of the artist with the given name, by title: the
/// songs of the artist's albums and the songs that credit the artist on
/// other albums.
final libraryArtistSongsProvider = FutureProvider.autoDispose
    .family<List<UnifiedLibraryItem>, String>((ref, artist) async {
      final includeLocal = watchLibrarySongs(ref);
      final key = libraryArtistKey(artist);
      if (key.isEmpty) return const [];
      final songs = await readLibrarySongs(
        includeLocal: includeLocal,
        creditedArtist: artist,
      );
      return [
        for (final song in songs)
          if (libraryItemCreditsArtist(song, key)) song,
      ];
    });

/// Every Library song, by title, for the desktop All Artists page.
final libraryAllSongsProvider =
    FutureProvider.autoDispose<List<UnifiedLibraryItem>>(
      (ref) => readLibrarySongs(includeLocal: watchLibrarySongs(ref)),
    );
