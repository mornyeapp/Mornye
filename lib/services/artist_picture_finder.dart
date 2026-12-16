import 'package:mornye/utils/library_artist_name.dart';
import 'package:mornye/utils/string_utils.dart';

/// One extension a name can be searched in, with its artist filter if it
/// names one.
typedef ArtistPictureSource = ({String id, String? filter});

typedef ArtistPictureSearch =
    Future<List<Map<String, dynamic>>> Function(
      ArtistPictureSource source,
      String query,
    );

/// Finds a Library artist's picture by name. Only a result with exactly the
/// same name counts, so a namesake's spelling variant or a tribute act never
/// lends its face; the person can still choose a picture by hand.
class ArtistPictureFinder {
  const ArtistPictureFinder({
    required this.sources,
    required this.search,
    this.maxSources = 2,
  });

  /// In the order they are asked, the Metadata Priority first.
  final List<ArtistPictureSource> sources;
  final ArtistPictureSearch search;

  /// Sources asked for one name at most: each is a request.
  final int maxSources;

  /// The picture's link, or null when no asked source has the artist with
  /// one. Throws when every asked source failed, so the name is asked again.
  Future<String?> find(String artist) async {
    final wanted = libraryArtistKey(artist);
    if (wanted.isEmpty) return null;
    var answered = false;
    Object? failure;
    for (final source in sources.take(maxSources)) {
      final List<Map<String, dynamic>> results;
      try {
        results = await search(source, artist);
      } catch (error) {
        failure = error;
        continue;
      }
      answered = true;
      for (final result in results) {
        final kind = '${result['item_type'] ?? ''}'.toLowerCase();
        if (kind.isNotEmpty && kind != 'artist') continue;
        if (libraryArtistKey(result['name']?.toString()) != wanted) continue;
        final picture = normalizeRemoteHttpUrl(
          (result['images'] ?? result['cover_url'])?.toString(),
        );
        if (picture != null) return picture;
      }
    }
    if (!answered && failure != null) throw failure;
    return null;
  }
}
