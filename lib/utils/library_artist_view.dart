import 'package:flutter/foundation.dart' show mergeSort;
import 'package:mornye/models/library_artist_grouping.dart';
import 'package:mornye/models/unified_library_item.dart';
import 'package:mornye/services/listening_statistics.dart' show ArtistPlays;
import 'package:mornye/utils/library_artist_name.dart';
import 'package:mornye/widgets/desktop/artist_album_sections.dart';

/// What a Library artist's page shows of the songs that credit them.
class LibraryArtistView {
  const LibraryArtistView._({
    required this.albums,
    required this.appearsOn,
    required this.songs,
    required this.byAlbum,
    required this.played,
    required this.songCount,
    required this.duration,
  });

  factory LibraryArtistView.of(
    List<UnifiedLibraryItem> items, {
    required String artist,
    LibraryArtistGrouping grouping = LibraryArtistGrouping.album,
    ArtistPlays plays = const {},
  }) {
    final key = libraryArtistKey(artist);
    final own = <UnifiedLibraryItem>[];
    final guest = <UnifiedLibraryItem>[];
    for (final item in items) {
      final credits = libraryArtistCredits(
        item.historyItem?.albumArtist ?? item.localItem?.albumArtist,
        item.artistName,
        grouping: grouping,
      );
      (credits.containsKey(key) ? own : guest).add(item);
    }
    bool inAlbum(UnifiedLibraryItem item) => item.albumName.trim().isNotEmpty;
    final albums = artistAlbumSections([
      ...own.where(inAlbum),
    ], sort: 'year-desc');
    final appearsOn = artistAlbumSections([
      ...guest.where(inAlbum),
    ], sort: 'year-desc');

    final playsOf = _playCounts(items, plays);
    final ordered = [
      for (final album in albums) ...album.items,
      for (final album in appearsOn) ...album.items,
      for (final item in items)
        if (!inAlbum(item)) item,
    ];
    final played = [
      for (final item in ordered)
        if (playsOf(item) > 0) item,
    ];
    // A stable sort: songs played equally often keep the albums' order.
    final place = {for (final (index, item) in played.indexed) item.id: index};
    played.sort((a, b) {
      final byPlays = playsOf(b).compareTo(playsOf(a));
      return byPlays != 0 ? byPlays : place[a.id]!.compareTo(place[b.id]!);
    });
    final counted = own.isEmpty ? items : own;
    return LibraryArtistView._(
      albums: albums,
      appearsOn: appearsOn,
      songs: [
        ...played,
        for (final item in ordered)
          if (!place.containsKey(item.id)) item,
      ],
      byAlbum: ordered,
      played: played.length,
      songCount: counted.length,
      duration: Duration(
        seconds: counted.fold(0, (sum, item) => sum + (secondsOf(item) ?? 0)),
      ),
    );
  }

  static int? secondsOf(UnifiedLibraryItem item) =>
      item.historyItem?.duration ?? item.localItem?.duration;

  /// The artist's own albums, newest first.
  final List<ArtistAlbumSection> albums;

  /// Albums of others with songs that credit the artist, newest first.
  final List<ArtistAlbumSection> appearsOn;

  /// Every song: the most played first, then album by album.
  final List<UnifiedLibraryItem> songs;

  /// Every song, album by album.
  final List<UnifiedLibraryItem> byAlbum;

  /// How many of [songs] have been played.
  final int played;

  /// Songs and their length as the Artists list counts them.
  final int songCount;
  final Duration duration;

  /// Enough listening to call the first songs the most played.
  bool get ranked => played >= 3;

  /// The first songs the page itself lists.
  List<UnifiedLibraryItem> top(int count) => [...songs.take(count)];

  /// The latest release, or without any year the album added last.
  ArtistAlbumSection? get newest {
    ArtistAlbumSection? newest;
    for (final album in albums) {
      final current = newest;
      if (current == null) {
        newest = album;
        continue;
      }
      final byYear = (album.year ?? 0).compareTo(current.year ?? 0);
      if (byYear > 0 || (byYear == 0 && album.latest.isAfter(current.latest))) {
        newest = album;
      }
    }
    return newest;
  }

  static int Function(UnifiedLibraryItem item) _playCounts(
    List<UnifiedLibraryItem> items,
    ArtistPlays plays,
  ) {
    if (plays.isEmpty) return (_) => 0;
    (String, String) songKey(UnifiedLibraryItem item) => (
      item.trackName.trim().toLowerCase(),
      item.albumName.trim().toLowerCase(),
    );
    final here = {for (final item in items) songKey(item)};
    // Plays of an album title that is not here, a single for one, count for
    // the song of that name.
    final byTitle = <String, int>{};
    for (final MapEntry(:key, value: count) in plays.entries) {
      if (!here.contains(key)) {
        byTitle[key.$1] = (byTitle[key.$1] ?? 0) + count;
      }
    }
    return (item) {
      final key = songKey(item);
      return plays[key] ?? byTitle[key.$1] ?? 0;
    };
  }
}

/// The heading a name sorts under in a letter list: A to Z, or "#".
String artistLetter(String name) => _initial(artistSortName(name));

String _initial(String sorted) {
  if (sorted.isEmpty) return '#';
  final letter = _plainLetter(sorted.runes.first);
  return letter ?? '#';
}

/// [name] in lower case without a leading "The".
String artistSortName(String name) => _withoutArticle(libraryArtistKey(name));

String _withoutArticle(String key) {
  return key.startsWith('the ') && key.length > 4 ? key.substring(4) : key;
}

const _accents = {
  'a': 'àáâãäåāăą',
  'c': 'çćĉċč',
  'd': 'ďđð',
  'e': 'èéêëēĕėęě',
  'g': 'ĝğġģ',
  'h': 'ĥħ',
  'i': 'ìíîïĩīĭįı',
  'j': 'ĵ',
  'k': 'ķ',
  'l': 'ĺļľŀł',
  'n': 'ñńņňŋ',
  'o': 'òóôõöøōŏő',
  'r': 'ŕŗř',
  's': 'śŝşšș',
  't': 'ţťŧț',
  'u': 'ùúûüũūŭůűų',
  'w': 'ŵ',
  'y': 'ýÿŷ',
  'z': 'źżž',
};

String? _plainLetter(int rune) {
  final letter = String.fromCharCode(rune);
  if (rune >= 0x61 && rune <= 0x7a) return letter.toUpperCase();
  for (final MapEntry(:key, :value) in _accents.entries) {
    if (value.contains(letter)) return key.toUpperCase();
  }
  return null;
}

/// An alphabetical view of one collection. Filtering, choosing a row and
/// resizing a pane can all reuse the same spelling and order.
class ArtistLetterIndex<T> {
  ArtistLetterIndex(Iterable<T> entries, String Function(T) nameOf) {
    for (final entry in entries) {
      final name = nameOf(entry);
      final key = libraryArtistKey(name);
      final sort = _withoutArticle(key);
      _byName.putIfAbsent(name, () => entry);
      _names.add((key: key, sort: sort, letter: _initial(sort), entry: entry));
    }
    mergeSort(
      _names,
      compare: (a, b) {
        if (a.letter != b.letter) {
          if (a.letter == '#') return 1;
          if (b.letter == '#') return -1;
          return a.letter.compareTo(b.letter);
        }
        return a.sort.compareTo(b.sort);
      },
    );
  }

  final _byName = <String, T>{};
  final _names = <({String key, String sort, String letter, T entry})>[];

  T? named(String name) => _byName[name];
  T? get first => _names.firstOrNull?.entry;

  /// Match the whole name, including "The", even though it sorts without it.
  List<(String, List<T>)> sections(String query) {
    final result = <(String, List<T>)>[];
    for (final name in _names) {
      if (query.isNotEmpty && !name.key.contains(query)) continue;
      if (result.isEmpty || result.last.$1 != name.letter) {
        result.add((name.letter, []));
      }
      result.last.$2.add(name.entry);
    }
    return result;
  }

  List<T> favorites(Set<String> names) => names.isEmpty
      ? const []
      : [
          for (final name in _names)
            if (names.contains(name.key)) name.entry,
        ];

  /// Keep alphabetical order on ties, and the search keys for later typing.
  List<({String key, T entry})> ranked(Comparator<T> compare) {
    final rows = [
      for (final name in _names) (key: name.key, entry: name.entry),
    ];
    mergeSort(rows, compare: (a, b) => compare(a.entry, b.entry));
    return rows;
  }
}
