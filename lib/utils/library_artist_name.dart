import 'package:mornye/utils/artist_utils.dart';
import 'package:unorm_dart/unorm_dart.dart' as unicode;

final _spaces = RegExp(r'[\s\u0085]+');

/// Keep accents, punctuation and complete artist credits intact.
String libraryArtistName(String? value) {
  final name = (value ?? '').replaceAll(_spaces, ' ').trim();
  return name.codeUnits.every((c) => c < 128) ? name : unicode.nfc(name);
}

String libraryArtistKey(String? value) =>
    libraryArtistName(value).toLowerCase();

String libraryAlbumArtistKey(String? albumArtist, String? artist) {
  final key = libraryArtistKey(albumArtist);
  return key.isEmpty ? libraryArtistKey(artist) : key;
}

/// One entry per artist credited by either tag. Keep the spelling from the
/// album when a track repeats the same name, including case variants.
Map<String, String> libraryArtistCredits(String? albumArtist, String? artist) {
  final credits = <String, String>{};
  void add(String label) {
    for (final name in splitArtistNames(label)) {
      credits.putIfAbsent(name.toLowerCase(), () => name);
    }
  }

  final album = libraryArtistName(albumArtist);
  final track = libraryArtistName(artist);
  if (album.isNotEmpty) add(album);
  if (track.isNotEmpty && track != album) add(track);
  return credits;
}

/// Preserve the original search terms and index the artist spellings used
/// by the Artists page as well.
String libraryArtistSearchText(
  String? track,
  String? artist,
  String? album,
  String? albumArtist,
) {
  final owner = (albumArtist ?? '').trim().isEmpty ? artist : albumArtist;
  final fields = [track, artist, album, owner]
      .map((value) => (value ?? '').trim().toLowerCase())
      .where((value) => value.isNotEmpty)
      .toList();
  for (final key in [
    libraryArtistKey(artist),
    libraryAlbumArtistKey(owner, artist),
  ]) {
    if (key.isNotEmpty && !fields.contains(key)) fields.add(key);
  }
  return fields.join(' ');
}
