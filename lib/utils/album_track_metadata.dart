import 'package:mornye/utils/string_utils.dart';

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
