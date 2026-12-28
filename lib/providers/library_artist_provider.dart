import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mornye/providers/library_collections_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/services/listening_statistics.dart';
import 'package:mornye/utils/library_artist_name.dart';

/// Plays per song of a Library artist, read once each time their page opens
/// so that a song ending does not reorder the page under the listener.
final libraryArtistPlaysProvider = FutureProvider.autoDispose
    .family<ArtistPlays, String>((ref, artist) async {
      final counted = ref.watch(
        settingsProvider.select((s) => s.listeningStatisticsEnabled),
      );
      if (!counted) return const {};
      await listeningRecorder.flush();
      return ListeningStatisticsStore.instance.loadArtistPlays(artist);
    });

/// The names of the favorite artists, as [libraryArtistKey] writes them.
final favoriteArtistNamesProvider = Provider<Set<String>>((ref) {
  final favorites = ref.watch(
    libraryCollectionsProvider.select((state) => state.favoriteArtists),
  );
  return {for (final artist in favorites) libraryArtistKey(artist.name)};
});

/// Adds the Library artist [name] to the favorites, or takes every favorite
/// of that name out. Returns whether the artist is a favorite now.
Future<bool> toggleFavoriteLibraryArtist(
  WidgetRef ref,
  String name, {
  String? imageUrl,
}) async {
  final collections = ref.read(libraryCollectionsProvider.notifier);
  final kept = [
    ...ref.read(libraryCollectionsProvider).favoriteArtistsNamed(name),
  ];
  if (kept.isEmpty) {
    return collections.toggleFavoriteArtist(
      artistId: CollectionArtistEntry.idByName(name),
      providerId: null,
      name: name,
      imageUrl: imageUrl,
    );
  }
  for (final entry in kept) {
    await collections.removeFavoriteArtist(entry.key);
  }
  return false;
}
