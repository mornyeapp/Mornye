import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/models/library_artist_grouping.dart';
import 'package:mornye/models/library_database_models.dart';
import 'package:mornye/models/unified_library_item.dart';
import 'package:mornye/utils/library_artist_view.dart';

UnifiedLibraryItem _song(
  String title, {
  String artist = 'Ana',
  String? albumArtist = 'Ana',
  String album = 'Blue',
  int track = 1,
  String? date = '2020',
  int duration = 60,
  DateTime? added,
}) => UnifiedLibraryItem.fromLocalLibrary(
  LocalLibraryItem(
    id: title,
    trackName: title,
    artistName: artist,
    albumArtist: albumArtist,
    albumName: album,
    filePath: '/music/$title.flac',
    trackNumber: track,
    discNumber: 1,
    duration: duration,
    releaseDate: date,
    scannedAt: added ?? DateTime(2026, 11, 30),
  ),
);

List<String> _titles(Iterable<UnifiedLibraryItem> songs) => [
  for (final song in songs) song.trackName,
];

void main() {
  final songs = [
    _song('Second', track: 2),
    _song('First'),
    _song('Later', album: 'Red', date: '2024-05-01'),
    _song(
      'Guest',
      artist: 'Bea, Ana',
      albumArtist: 'Bea',
      album: 'Hers',
      date: '2026',
    ),
  ];

  test('own albums come newest first, others\' albums apart', () {
    final view = LibraryArtistView.of(songs, artist: 'ANA');
    expect(
      [for (final album in view.albums) album.album.name],
      ['Red', 'Blue'],
    );
    expect([for (final album in view.appearsOn) album.album.name], ['Hers']);
    expect(view.newest?.album.name, 'Red');
    // The Artists list counts the artist's own songs.
    expect(view.songCount, 3);
    expect(view.duration, const Duration(minutes: 3));
    expect(view.ranked, isFalse);
    expect(_titles(view.byAlbum), ['Later', 'First', 'Second', 'Guest']);
    expect(_titles(view.songs), _titles(view.byAlbum));
    expect(_titles(view.top(2)), ['Later', 'First']);
  });

  test('songs that credit the artist are own when tracks set the grouping', () {
    final view = LibraryArtistView.of(
      songs,
      artist: 'Ana',
      grouping: LibraryArtistGrouping.all,
    );
    expect(view.appearsOn, isEmpty);
    expect(view.songCount, 4);
    expect(view.newest?.album.name, 'Hers');
  });

  test('the songs played most lead, the rest follow album by album', () {
    final view = LibraryArtistView.of(
      songs,
      artist: 'Ana',
      plays: const {
        ('second', 'blue'): 4,
        ('first', 'blue'): 4,
        // Played as a single, whose album is not here.
        ('guest', 'guest'): 9,
        ('gone', 'blue'): 20,
      },
    );
    expect(view.played, 3);
    expect(view.ranked, isTrue);
    // Songs played equally often keep the album's order.
    expect(_titles(view.songs), ['Guest', 'First', 'Second', 'Later']);
    expect(_titles(view.byAlbum), ['Later', 'First', 'Second', 'Guest']);
  });

  test('an artist met only on others\' albums still counts their songs', () {
    final view = LibraryArtistView.of([songs.last], artist: 'Ana');
    expect(view.albums, isEmpty);
    expect(view.newest, isNull);
    expect(view.songCount, 1);
    expect(_titles(view.songs), ['Guest']);
  });

  test('without any year the album added last is the newest', () {
    final view = LibraryArtistView.of([
      _song('Old', album: 'A', date: null, added: DateTime(2026, 1, 1)),
      _song('New', album: 'B', date: null, added: DateTime(2026, 6, 1)),
    ], artist: 'Ana');
    expect(view.newest?.album.name, 'B');
  });

  test('names sort under their letter, "The" and accents aside', () {
    expect(artistLetter('The Lantern Club'), 'L');
    expect(artistLetter('The'), 'T');
    expect(artistLetter('Émile'), 'E');
    expect(artistLetter('2 Rivers'), '#');
    expect(artistLetter('東京'), '#');

    final index = ArtistLetterIndex<String>([
      '2 Rivers',
      'Mira',
      'The Lantern Club',
      'Émile',
      'Lowe',
      'eddy',
    ], (name) => name);
    final sections = index.sections('');
    expect(index.first, 'eddy');
    expect(index.named('The Lantern Club'), 'The Lantern Club');
    expect(index.sections('the').single.$2, ['The Lantern Club']);
    expect(index.favorites({'lowe', 'émile'}), ['Émile', 'Lowe']);
    expect(index.ranked((a, b) => 0).map((row) => row.entry), [
      'eddy',
      'Émile',
      'The Lantern Club',
      'Lowe',
      'Mira',
      '2 Rivers',
    ]);
    expect(
      [for (final (letter, names) in sections) (letter, names.join('|'))],
      [
        ('E', 'eddy|Émile'),
        ('L', 'The Lantern Club|Lowe'),
        ('M', 'Mira'),
        ('#', '2 Rivers'),
      ],
    );
  });

  test('artist search keys keep accents and ties keep the first entry', () {
    final index = ArtistLetterIndex([
      1,
      2,
      3,
    ], (n) => n == 2 ? 'Emile' : 'E\u0301mile');
    expect(index.named('E\u0301mile'), 1);
    expect(index.sections('émi').single.$2, [1, 3]);
    expect(index.sections('emi').single.$2, [2]);
    expect(index.favorites({'émile'}), [1, 3]);
  });
}
