import 'dart:io';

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

/// The hash of no data. An address that carries it names no picture of the
/// artist, only what a service draws for someone without one.
const _hashOfNothing = 'd41d8cd98f00b204e9800998ecf8427e';

/// Whether [url] leads to such a stand-in, often only behind a redirect;
/// null when its server did not say.
Future<bool?> isStandInPicture(String url) async {
  if (url.contains(_hashOfNothing)) return true;
  const patience = Duration(seconds: 10);
  final client = HttpClient()..connectionTimeout = patience;
  try {
    final request = await client.headUrl(Uri.parse(url)).timeout(patience);
    final response = await request.close().timeout(patience);
    await response.drain<void>().timeout(patience);
    if (response.redirects.any(
      (hop) => hop.location.toString().contains(_hashOfNothing),
    )) {
      return true;
    }
    return response.statusCode == HttpStatus.ok ? false : null;
  } on Object {
    return null;
  } finally {
    client.close(force: true);
  }
}

/// Finds a Library artist's picture by name. Only a result with exactly the
/// same name counts, so a namesake's spelling variant or a tribute act never
/// lends its face; the person can still choose a picture by hand.
class ArtistPictureFinder {
  const ArtistPictureFinder({
    required this.sources,
    required this.search,
    this.isStandIn,
    this.maxSources = 2,
  });

  /// In the order they are asked, the Metadata Priority first.
  final List<ArtistPictureSource> sources;
  final ArtistPictureSearch search;

  /// Whether a link shows a stand-in; such a result has no picture.
  final Future<bool?> Function(String url)? isStandIn;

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
        if (picture != null && await isStandIn?.call(picture) != true) {
          return picture;
        }
      }
    }
    if (!answered && failure != null) throw failure;
    return null;
  }
}
