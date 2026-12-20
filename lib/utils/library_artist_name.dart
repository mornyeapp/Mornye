import 'package:mornye/models/library_artist_grouping.dart';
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

/// An album stays under its complete credit. Track and combined views split
/// collaborators, counting a repeated name only once per song.
Map<String, String> libraryArtistCredits(
  String? albumArtist,
  String? artist, {
  LibraryArtistGrouping grouping = LibraryArtistGrouping.all,
}) {
  final album = libraryArtistName(albumArtist);
  if (grouping == LibraryArtistGrouping.album) {
    final owner = album.isEmpty ? libraryArtistName(artist) : album;
    return {if (owner.isNotEmpty) owner.toLowerCase(): owner};
  }
  final credits = <String, String>{};
  void add(String label) {
    for (final name in splitArtistNames(label)) {
      credits.putIfAbsent(name.toLowerCase(), () => name);
    }
  }

  final track = libraryArtistName(artist);
  if (album.isNotEmpty &&
      (grouping == LibraryArtistGrouping.all || track.isEmpty)) {
    add(album);
  }
  if (track.isNotEmpty && (track != album || credits.isEmpty)) add(track);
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
