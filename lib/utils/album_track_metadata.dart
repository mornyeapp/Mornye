import 'package:mornye/models/track.dart';
import 'package:mornye/utils/string_utils.dart';

/// Go to Album can start with only an ID. A song can also belong to a
/// different edition, so only borrow its album name when the IDs match.
String? resolveCatalogAlbumName({
  required String albumId,
  required String initialName,
  required Map<String, dynamic>? albumInfo,
  required List<dynamic> tracks,
}) {
  final name =
      normalizeOptionalString(albumInfo?['name']?.toString()) ??
      normalizeOptionalString(albumInfo?['album_name']?.toString()) ??
      normalizeOptionalString(initialName);
  if (name != null || albumId.isEmpty) return name;
  for (final song in tracks.whereType<Map<String, dynamic>>()) {
    if (song['album_id']?.toString() != albumId) continue;
    final title = normalizeOptionalString(
      (song['album_name'] ?? song['album'])?.toString(),
    );
    if (title != null) return title;
  }
  return null;
}

/// A song of a catalog album, from [data] as [albumTrackMetadata] gives it.
/// The fallbacks fill what the song leaves out with what the album says.
Track albumTrackFromMetadata(
  Map<String, dynamic> data, {
  required String albumId,
  String? artistId,
  String? albumType,
  int? totalTracks,
}) => Track(
  id: data['spotify_id'] as String? ?? '',
  name: data['name'] as String? ?? '',
  artistName: data['artists'] as String? ?? '',
  albumName: data['album_name'] as String? ?? '',
  albumArtist: data['album_artist'] as String?,
  artistId: (data['artist_id'] ?? data['artistId'])?.toString() ?? artistId,
  albumId: data['album_id']?.toString() ?? albumId,
  coverUrl: normalizeCoverReference(data['images']?.toString()),
  isrc: data['isrc'] as String?,
  duration: ((data['duration_ms'] as int? ?? 0) / 1000).round(),
  trackNumber: data['track_number'] as int?,
  discNumber: data['disc_number'] as int?,
  totalDiscs: data['total_discs'] as int?,
  releaseDate: data['release_date'] as String?,
  albumType:
      normalizeOptionalString(data['album_type']?.toString()) ?? albumType,
  totalTracks: data['total_tracks'] as int? ?? totalTracks,
  composer: data['composer']?.toString(),
  genre: data['genre']?.toString(),
  label: data['label']?.toString(),
  copyright: data['copyright']?.toString(),
  comment: data['comment']?.toString(),
  upc: normalizeOptionalString((data['upc'] ?? data['barcode'])?.toString()),
  audioQuality: data['audio_quality']?.toString(),
  audioModes: data['audio_modes']?.toString(),
  previewUrl: data['preview_url']?.toString(),
  externalUrl: catalogTrackPage(data),
  explicit: parseExplicitFlag(data['explicit']),
);

/// A recording returned inside a release can also carry its original album.
/// Use the release the listener opened for grouping and embedded artwork.
Map<String, dynamic> albumTrackMetadata(
  Map<String, dynamic> track, {
  required String albumName,
  required String albumId,
  String? coverUrl,
  int? totalTracks,
}) {
  final selected = normalizeOptionalString(albumName);
  final original = normalizeOptionalString(
    (track['album_name'] ?? track['album'])?.toString(),
  );
  final otherEdition =
      selected != null &&
      original != null &&
      selected.toLowerCase() != original.toLowerCase();
  final trackCover = normalizeCoverReference(
    (track['cover_url'] ?? track['images'])?.toString(),
  );
  final cover =
      (otherEdition ? null : trackCover) ?? normalizeCoverReference(coverUrl);
  return {
    ...track,
    'album_name': selected ?? original,
    'album_id': otherEdition ? albumId : track['album_id'] ?? albumId,
    'cover_url': cover,
    'images': cover,
    'total_tracks': totalTracks != null && totalTracks > 0
        ? totalTracks
        : otherEdition
        ? null
        : track['total_tracks'],
  };
}
