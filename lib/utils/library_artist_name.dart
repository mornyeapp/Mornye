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
