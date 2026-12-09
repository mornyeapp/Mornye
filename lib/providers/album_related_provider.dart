import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mornye/models/library_collections.dart';
import 'package:mornye/providers/library_browse_provider.dart';
import 'package:mornye/providers/library_genres_provider.dart';
import 'package:mornye/providers/library_song_reads.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/providers/track_provider.dart' show ArtistAlbum;
import 'package:mornye/services/library_database.dart';
import 'package:mornye/services/platform_bridge.dart';
import 'package:mornye/services/sqlite_helpers.dart' show normalizeLookupText;
import 'package:mornye/utils/artist_album_sort.dart';
import 'package:mornye/utils/genre_tags.dart';
import 'package:mornye/utils/provider_resource_ids.dart';
import 'package:mornye/utils/string_utils.dart';

/// The most covers a shelf under an album shows.
const albumRelatedShelfLimit = 12;

/// The other albums of a catalog album's artist: [providerId]'s artist
/// [artistId], without the album [albumId] named [albumName].
class CatalogArtistAlbumsRequest {
  const CatalogArtistAlbumsRequest({
    required this.providerId,
    required this.artistId,
    required this.albumId,
    required this.albumName,
  });

  final String providerId;
  final String artistId;
  final String albumId;
  final String albumName;

  @override
  bool operator ==(Object other) =>
      other is CatalogArtistAlbumsRequest &&
      other.providerId == providerId &&
      other.artistId == artistId &&
      other.albumId == albumId &&
      other.albumName == albumName;

  @override
  int get hashCode => Object.hash(providerId, artistId, albumId, albumName);
}

/// Reads an artist from a metadata provider. The bridge keeps the answer in
/// its metadata cache, which the artist page reads as well.
final providerArtistLoaderProvider =
    Provider<
      Future<Map<String, dynamic>> Function(String providerId, String artistId)
    >(
      (ref) =>
          (providerId, artistId) => PlatformBridge.getProviderMetadata(
            providerId,
            'artist',
            artistId,
          ),
    );

/// The newest albums of a catalog album's artist besides the album itself.
/// A failed lookup is not retried: the shelf simply stays away.
final catalogArtistAlbumsProvider = FutureProvider.autoDispose
    .family<List<ArtistAlbum>, CatalogArtistAlbumsRequest>((
      ref,
      request,
    ) async {
      final data = await ref.read(providerArtistLoaderProvider)(
        request.providerId,
        request.artistId,
      );
      return otherArtistAlbums(
        parseProviderArtistAlbums(data, providerId: request.providerId),
        albumId: request.albumId,
        albumName: request.albumName,
      );
    }, retry: (_, _) => null);

/// The albums of a provider's artist answer, read as the artist page does.
List<ArtistAlbum> parseProviderArtistAlbums(
  Map<String, dynamic> data, {
  required String providerId,
}) {
  final albums = data['albums'];
  if (albums is! List) return const [];
  return [
    for (final value in albums)
      if (value is Map) ?_parseArtistAlbum(value, providerId),
  ];
}

ArtistAlbum? _parseArtistAlbum(Map<dynamic, dynamic> data, String providerId) {
  final id = (data['id'] ?? '').toString();
  final name = (data['name'] ?? data['title'] ?? '').toString();
  if (id.isEmpty || name.isEmpty) return null;
  return ArtistAlbum(
    id: id,
    name: name,
    releaseDate: (data['release_date'] ?? '').toString(),
    totalTracks: int.tryParse(data['total_tracks']?.toString() ?? '') ?? 0,
    coverUrl: normalizeCoverReference(
      (data['cover_url'] ?? data['images'] ?? data['cover_art'])?.toString(),
    ),
    albumType: (data['album_type'] ?? data['type'] ?? 'album').toString(),
    artists: (data['artists'] ?? data['artist'] ?? '').toString(),
    providerId:
        normalizeOptionalString(data['provider_id']?.toString()) ?? providerId,
  );
}

/// [albums] without the album [albumId] or another edition of the same
/// name, newest first, at most [limit].
List<ArtistAlbum> otherArtistAlbums(
  Iterable<ArtistAlbum> albums, {
  required String albumId,
  required String albumName,
  int limit = albumRelatedShelfLimit,
}) {
  final currentId = stripPrefixedResourceId(albumId);
  final currentName = normalizeLookupText(albumName);
  final seen = <String>{};
  final kept = [
    for (final album in albums)
      if (stripPrefixedResourceId(album.id) != currentId &&
          normalizeLookupText(album.name) != currentName &&
          seen.add(album.id))
        album,
  ];
  return sortArtistAlbumsNewestFirst(kept).take(limit).toList(growable: false);
}

/// The Library read behind "More by" on a Library album: the artist's
/// albums, newest release first, a few more than a shelf shows so the album
/// itself can drop out.
LibraryBrowseRequest libraryArtistAlbumsRequest(String artist) => (
  artists: false,
  artist: artist,
  search: '',
  sort: 'year-desc',
  limit: albumRelatedShelfLimit + 4,
  completeness: null,
  source: null,
);

/// [albums] without the album named [albumName] by [artist], without
/// every album of [artist] when [skipArtist], and each album once even when
/// both downloads and the scanned Library hold it.
List<LibraryBrowseEntry> otherLibraryAlbums(
  Iterable<LibraryBrowseEntry> albums, {
  required String albumName,
  required String artist,
  bool skipArtist = false,
  int limit = albumRelatedShelfLimit,
}) {
  final currentName = normalizeLookupText(albumName);
  final currentArtist = normalizeLookupText(artist);
  final seen = <String>{};
  final kept = <LibraryBrowseEntry>[];
  for (final album in albums) {
    final name = normalizeLookupText(album.name);
    final albumArtist = normalizeLookupText(album.artist);
    if (albumArtist == currentArtist && (skipArtist || name == currentName)) {
      continue;
    }
    if (!seen.add('$albumArtist\u0000$name')) continue;
    kept.add(album);
    if (kept.length == limit) break;
  }
  return kept;
}

/// The genre tag most of an album's songs carry, null when none has one.
String? mostCommonGenre(Iterable<String?> genres) {
  final counts = <String, int>{};
  for (final genre in genres) {
    final value = genre?.trim() ?? '';
    if (value.isNotEmpty) counts.update(value, (n) => n + 1, ifAbsent: () => 1);
  }
  if (counts.isEmpty) return null;
  return counts.entries.reduce((a, b) => b.value > a.value ? b : a).key;
}

/// Albums of the Library sharing a genre with the album named [albumName]
/// by [artist], whose songs are tagged [genre].
class LibraryGenreAlbumsRequest {
  const LibraryGenreAlbumsRequest({
    required this.genre,
    required this.albumName,
    required this.artist,
  });

  final String genre;
  final String albumName;
  final String artist;

  @override
  bool operator ==(Object other) =>
      other is LibraryGenreAlbumsRequest &&
      other.genre == genre &&
      other.albumName == albumName &&
      other.artist == artist;

  @override
  int get hashCode => Object.hash(genre, albumName, artist);
}

/// How many albums of a genre the shelf reads before leaving out the
/// album's own artist.
const _genreAlbumsRead = 48;

/// Reads the Library albums with songs tagged one of the given genre tags,
/// the most recently added first.
final libraryGenreAlbumsLoaderProvider =
    Provider<
      Future<List<LibraryBrowseEntry>> Function(
        List<String> tags, {
        required bool includeLocal,
      })
    >(
      (ref) =>
          (tags, {required includeLocal}) async => [
            for (final row
                in (await LibraryDatabase.instance.getQueueAlbumPageResult(
                  QueueLibraryDbQuery(
                    includeSingleTrackAlbums: true,
                    combineAlbumSources: true,
                    genreTags: tags,
                    includeLocal: includeLocal,
                    limit: _genreAlbumsRead,
                  ),
                )).rows)
              LibraryBrowseEntry.fromRow(row, isArtist: false),
          ],
    );

/// Other artists' Library albums in the album's genre, by the Genres page's
/// grouping: a tag listing several genres counts under each.
final libraryGenreAlbumsProvider = FutureProvider.autoDispose
    .family<List<LibraryBrowseEntry>, LibraryGenreAlbumsRequest>((
      ref,
      request,
    ) async {
      final includeLocal = watchLibrarySongs(ref);
      final separator = ref.watch(
        settingsProvider.select((s) => s.metadataSeparators.genre),
      );
      final tagsByGenre = await ref.watch(libraryGenreTagsProvider.future);
      final tags = <String>{
        for (final name in splitGenreTag(request.genre, separator: separator))
          ...?tagsByGenre[normalizeLookupText(name)],
      };
      if (tags.isEmpty) return const [];
      final albums = await ref.read(libraryGenreAlbumsLoaderProvider)(
        tags.toList(growable: false),
        includeLocal: includeLocal,
      );
      return otherLibraryAlbums(
        albums,
        albumName: request.albumName,
        artist: request.artist,
        skipArtist: true,
      );
    }, retry: (_, _) => null);

/// The user's playlists holding any of [trackKeys], those holding the most
/// of them first, then the most recently changed.
List<UserPlaylistCollection> playlistsWithTracks(
  Iterable<UserPlaylistCollection> playlists,
  Set<String> trackKeys, {
  int limit = albumRelatedShelfLimit,
}) {
  if (trackKeys.isEmpty) return const [];
  final found = [
    for (final playlist in playlists)
      if (trackKeys.where(playlist.containsTrackKey).length case final count
          when count > 0)
        (playlist: playlist, count: count),
  ];
  found.sort((a, b) {
    final byCount = b.count.compareTo(a.count);
    return byCount != 0
        ? byCount
        : b.playlist.updatedAt.compareTo(a.playlist.updatedAt);
  });
  return [for (final entry in found.take(limit)) entry.playlist];
}
