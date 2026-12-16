import 'dart:io';
import 'dart:math';

import 'package:mornye/services/autoplay_personalization.dart';
import 'package:mornye/services/autoplay_signal.dart';
import 'package:mornye/services/listening_statistics.dart' show listeningDay;
import 'package:mornye/services/music_player_service.dart'
    show rankAutoplayTracks;
import 'package:mornye/services/playable_media.dart';
import 'package:mornye/services/sqlite_helpers.dart' show normalizeLookupText;
import 'package:mornye/utils/artist_utils.dart' show splitArtistTagValues;
import 'package:mornye/utils/file_access.dart'
    show isContentUri, stripCueTrackSuffix;

/// A Library with fewer playable songs than this gets no mixes.
const libraryMixMinLibrary = 30;

/// The most mixes Home shows.
const libraryMixMaxCount = 12;

/// The most mixes of the genres played most, leaving room for the other
/// kinds. One more genre, a different one each day, may follow them.
const _maxGenreMixes = 5;

/// Genre mixes made before the other kinds get their turn.
const _leadGenreMixes = 3;

const _maxDecadeMixes = 2;

/// The most artist mixes in a tagged Library; one without tags gets three.
const _maxArtistMixes = 2;

/// Songs an artist needs to name a mix in a tagged Library.
const _minAnchorSongs = 5;

/// The artists played most that the day's artist mixes are picked from.
const _anchorChoices = 4;

/// The artists played most whose unplayed songs make the Deep Cuts mix.
const _deepCutArtists = 10;

/// Songs added within this many days make the New Additions mix.
const libraryMixFreshDays = 30;

/// Songs a decade needs, in its two main genres, before it can be a mix.
const _minDecadeCore = 25;

/// A mix shorter than this is left out.
const libraryMixMinSongs = 20;

/// The length a mix aims for when its pool has enough songs.
const libraryMixTargetSongs = 40;

/// The largest share of a mix one artist may take.
const _artistShare = 0.2;

/// Songs a genre needs before it can be a mix of its own.
const _minClusterCore = 12;

/// Songs ranked per mix, so a large Library ranks in bounded time.
const _poolLimit = 1500;

/// Played songs needed before the favorites mix appears.
const libraryMixFavoritesMinPlayed = 8;

/// How much each hint of taste counts, in plays, when listening statistics
/// are off: a loved song, a song in the saved queue, a song of an album
/// opened lately.
const _lovedPlays = 3.0, _queuedPlays = 1.0, _albumPlays = 0.5;

/// Mixes sharing more of their songs than this are one mix twice.
const _maxOverlap = 0.6;

/// The most artist radio stations a shelf holds.
const _maxRadios = 2;

/// The artists played most that the day's stations are seeded from.
const _radioChoices = 6;

/// Songs the artist a station is named after needs.
const _minRadioSeedSongs = 8;

/// Songs a similar artist needs to join a station, and the most similar
/// artists one holds. A station needs two.
const _minRadioArtistSongs = 3;
const _maxRadioArtists = 4;

/// How alike two artists' genre tags must be (the cosine of their genre
/// counts), or how close Autoplay's learned taste places them, to be alike.
const _minGenreLikeness = 0.5;
const _minSessionLikeness = 0.4;

/// Mixes made from what was added or played when, not from what songs
/// sound like.
const _discoveries = {
  LibraryMixKind.fresh,
  LibraryMixKind.rediscover,
  LibraryMixKind.discover,
  LibraryMixKind.deepCuts,
};

enum LibraryMixKind {
  favorites,
  genre,
  artist,

  /// Songs released in one decade, in its main genres.
  decade,

  /// Songs added to the Library lately.
  fresh,

  /// Songs played often before the last 90 days and not since.
  rediscover,

  /// Songs never played, from the genres played most.
  discover,

  /// Songs released in one year: this one, or the last.
  year,

  /// Songs not played lately by the artists played most.
  deepCuts,

  /// Songs of an artist played most, by turns with songs of artists like
  /// them: a radio station.
  artistRadio,
}

/// One generated mix: what it is named after and its songs in play order.
class LibraryMix {
  const LibraryMix({
    required this.kind,
    required this.key,
    required this.label,
    required this.artists,
    required this.songIds,
  });

  final LibraryMixKind kind;

  /// Stable identity: the genre family, the anchor artist's lookup key, the
  /// decade's first year, the year, or the kind's name.
  final String key;

  /// The genre, artist, decade or year the title names; empty for the
  /// other kinds.
  final String label;

  /// The artists heard most in the mix, most first, for its subtitle. A
  /// station's: its own artist, then the similar ones, most alike first.
  final List<String> artists;

  /// Library ids as [UnifiedLibraryItem] spells them (`dl_` or `local_`).
  final List<String> songIds;

  Map<String, Object?> toJson() => {
    'kind': kind.name,
    'key': key,
    'label': label,
    'artists': artists,
    'songs': songIds,
  };

  static LibraryMix? fromJson(Object? json) {
    if (json is! Map) return null;
    final kind = LibraryMixKind.values
        .where((kind) => kind.name == json['kind'])
        .firstOrNull;
    final key = json['key'], label = json['label'];
    final artists = json['artists'], songs = json['songs'];
    if (kind == null ||
        key is! String ||
        label is! String ||
        artists is! List ||
        songs is! List) {
      return null;
    }
    return LibraryMix(
      kind: kind,
      key: key,
      label: label,
      artists: artists.whereType<String>().toList(growable: false),
      songIds: songs.whereType<String>().toList(growable: false),
    );
  }
}

/// What [buildLibraryMixes] works from. Plain data only, so building can
/// run on a worker isolate.
class LibraryMixRequest {
  const LibraryMixRequest({
    required this.songs,
    required this.at,
    this.plays = const {},
    this.pastPlays = const {},
    this.years = const {},
    this.added = const {},
    this.signals = const [],
    this.preference,
    this.weights = const {},
    this.exists,
    this.artistVector,
  });

  /// Every Library song, its id spelled as [LibraryMix.songIds] spells it.
  final List<PlayableMedia> songs;

  /// When the mixes are made; its day seeds their order.
  final DateTime at;

  /// How much the listener plays each song, by id, recent plays counting
  /// more. Absent songs count as unplayed.
  final Map<String, double> plays;

  /// Plays from a year ago up to where [plays] begins, by id.
  final Map<String, double> pastPlays;

  /// Release years by id, where the tags give one.
  final Map<String, int> years;

  /// When each song came into the Library, by id.
  final Map<String, DateTime> added;

  /// What Autoplay knows beyond metadata, such as how songs sound.
  final List<AutoplaySignal> signals;

  /// Autoplay's learned preferences, while learning is on.
  final AutoplayPreferenceModel? preference;

  /// Autoplay's learned weights of the score parts.
  final Map<String, double> weights;

  /// Whether a song's file can still play; [libraryMixFileExists] when
  /// null.
  final bool Function(String source)? exists;

  /// Where Autoplay's learned taste places an artist, by name: artists
  /// played in the same sessions sit close. Null while learning is off.
  final List<double>? Function(String artist)? artistVector;
}

/// Whether a mix may hold [source]: a file that still exists, or a content
/// URI, which only the platform can check and the player skips when gone.
bool libraryMixFileExists(String source) {
  if (isContentUri(source)) return true;
  try {
    return File(stripCueTrackSuffix(source)).existsSync();
  } on Object {
    return false;
  }
}

/// What the app keeps of the listener's taste besides listening
/// statistics, so the mixes still know favorites while statistics are off.
class LibraryMixHints {
  const LibraryMixHints({
    this.loved = const [],
    this.liked = const [],
    this.queued = const [],
    this.albums = const [],
  });

  final List<({String artist, String title})> loved;

  /// Autoplay's learning log while learning is on: songs as normalized
  /// `artist|title`, how much each listen was liked, and when.
  final List<({String song, double reward, DateTime at})> liked;

  /// Sources of the saved queue's songs, up to the one playing.
  final List<String> queued;

  /// Albums opened lately; the artist when known.
  final List<({String album, String? artist})> albums;
}

/// Plays by song id that [hints] stand for, as [LibraryMixRequest.plays]
/// counts them: liked listens of the last 90 days by how much they were
/// liked, those of the last 14 counting twice.
Map<String, double> libraryMixHintPlays(
  List<PlayableMedia> songs,
  LibraryMixHints hints,
  DateTime now,
) {
  String songKey(String artist, String title) =>
      '${normalizeLookupText(artist)}|${normalizeLookupText(title)}';
  final bySong = <String, double>{}, bySource = <String, double>{};
  for (final song in hints.loved) {
    final key = songKey(song.artist, song.title);
    bySong[key] = (bySong[key] ?? 0) + _lovedPlays;
  }
  for (final listen in hints.liked) {
    final age = now.difference(listen.at);
    if (listen.reward <= 0 || age.inDays >= 90) continue;
    bySong[listen.song] =
        (bySong[listen.song] ?? 0) + listen.reward * (age.inDays < 14 ? 2 : 1);
  }
  for (final source in hints.queued) {
    bySource[source] = (bySource[source] ?? 0) + _queuedPlays;
  }
  final albums = <String, Set<String>>{};
  for (final album in hints.albums) {
    final name = normalizeLookupText(album.album);
    if (name.isEmpty) continue;
    albums
        .putIfAbsent(name, () => {})
        .add(normalizeLookupText(album.artist ?? ''));
  }
  final plays = <String, double>{};
  for (final song in songs) {
    var heard =
        (bySong[songKey(song.artist, song.title)] ?? 0) +
        (bySource[song.source] ?? 0);
    final artist = normalizeLookupText(song.artist);
    if (albums[normalizeLookupText(song.album)]?.any(
          (album) => album.isEmpty || artist.contains(album),
        ) ??
        false) {
      heard += _albumPlays;
    }
    if (heard > 0) plays[song.id] = heard;
  }
  return plays;
}

// Genre families: each name matches whole words of a tag. When several
// match, the one ending last wins, since a genre's last word usually names
// its family ("pop rap" is rap, "dance pop" is pop), and the longer name
// breaks a tie ("j rock" over "rock").
const _genreFamilies = <(String, String, List<String>)>[
  (
    'hiphop',
    'Hip-Hop',
    [
      'hip hop',
      'hiphop',
      'rap',
      'trap',
      'drill',
      'grime',
      'boom bap',
      'phonk',
      'gangsta',
    ],
  ),
  (
    'rnb',
    'R&B',
    ['rnb', 'soul', 'neo soul', 'funk', 'motown', 'new jack swing'],
  ),
  (
    'pop',
    'Pop',
    [
      'pop',
      'synthpop',
      'electropop',
      'europop',
      'teen pop',
      'top 40',
      'mandopop',
      'cantopop',
      'opm',
    ],
  ),
  ('kpop', 'K-Pop', ['k pop', 'kpop', 'korean pop']),
  (
    'jpop',
    'J-Pop',
    [
      'j pop',
      'jpop',
      'j rock',
      'jrock',
      'anime',
      'anisong',
      'city pop',
      'vocaloid',
      'visual kei',
    ],
  ),
  (
    'rock',
    'Rock',
    ['rock', 'grunge', 'rockabilly', 'britpop', 'garage rock', 'post rock'],
  ),
  (
    'metal',
    'Metal',
    ['metal', 'metalcore', 'deathcore', 'djent', 'thrash', 'doom'],
  ),
  ('punk', 'Punk', ['punk', 'emo', 'hardcore', 'screamo']),
  (
    'indie',
    'Indie & Alternative',
    [
      'indie',
      'alternative',
      'alt',
      'shoegaze',
      'dream pop',
      'bedroom pop',
      'indie pop',
      'indie rock',
      'alternative rock',
      'alt rock',
    ],
  ),
  (
    'electronic',
    'Electronic',
    [
      'electronic',
      'electronica',
      'edm',
      'house',
      'techno',
      'trance',
      'dubstep',
      'dnb',
      'jungle',
      'electro',
      'dance',
      'disco',
      'garage',
      'synthwave',
      'idm',
      'hardstyle',
      'future bass',
      'eurodance',
      'breakbeat',
      'club',
    ],
  ),
  (
    'chill',
    'Chill & Lo-Fi',
    [
      'lofi',
      'lo fi',
      'chillhop',
      'chill',
      'chillout',
      'chillwave',
      'ambient',
      'downtempo',
      'trip hop',
      'new age',
      'lounge',
    ],
  ),
  (
    'jazz',
    'Jazz',
    ['jazz', 'bebop', 'swing', 'bossa nova', 'big band', 'smooth jazz'],
  ),
  ('blues', 'Blues', ['blues']),
  (
    'classical',
    'Classical',
    [
      'classical',
      'orchestral',
      'orchestra',
      'baroque',
      'opera',
      'symphony',
      'chamber music',
    ],
  ),
  (
    'soundtrack',
    'Soundtrack',
    [
      'soundtrack',
      'ost',
      'score',
      'film score',
      'video game music',
      'game music',
      'vgm',
      'musical',
      'show tunes',
    ],
  ),
  (
    'country',
    'Country',
    ['country', 'bluegrass', 'americana', 'honky tonk', 'country pop'],
  ),
  (
    'folk',
    'Folk & Acoustic',
    ['folk', 'acoustic', 'singer songwriter', 'indie folk'],
  ),
  (
    'latin',
    'Latin',
    [
      'latin',
      'latino',
      'latin pop',
      'reggaeton',
      'salsa',
      'bachata',
      'cumbia',
      'merengue',
      'dembow',
      'corridos',
      'regional mexican',
      'banda',
      'urbano latino',
      'samba',
      'sertanejo',
      'mpb',
      'tango',
    ],
  ),
  ('reggae', 'Reggae', ['reggae', 'dancehall', 'dub', 'ska']),
  (
    'afro',
    'Afrobeats',
    [
      'afrobeats',
      'afrobeat',
      'afropop',
      'afro pop',
      'afro',
      'amapiano',
      'highlife',
      'afroswing',
    ],
  ),
  (
    'gospel',
    'Gospel & Worship',
    ['gospel', 'worship', 'christian', 'ccm', 'praise'],
  ),
  ('dangdut', 'Dangdut', ['dangdut', 'koplo', 'campursari']),
];

/// Tags that say nothing about how a song sounds.
const _ignoredGenres = {
  'other',
  'others',
  'unknown',
  'misc',
  'miscellaneous',
  'music',
  'general',
  'various',
  'none',
  'genre',
  'default',
  'undefined',
  'unclassifiable',
};

final _tagSeparators = RegExp(r'[,;/|&\\\u0000]');
final _rhythmAndBlues = RegExp(
  r"\br\s*(?:&|'n'|n|and)\s*b\b",
  caseSensitive: false,
);
final _drumAndBass = RegExp(
  r'\bdrum\s*(?:&|n|and)\s*bass\b',
  caseSensitive: false,
);
final _nonWord = RegExp(r'[^\p{L}\p{N}]+', unicode: true);
final _numeric = RegExp(r'^\d+$');

/// The display name of a genre family key, such as `Hip-Hop` for
/// `hiphop`, or null for a tag outside the known families.
String? libraryGenreFamilyLabel(String key) {
  for (final (family, label, _) in _genreFamilies) {
    if (family == key) return label;
  }
  return null;
}

/// The genre families a tag such as `Hip-Hop/Rap; R&B` names, in tag
/// order: `hiphop` and `rnb` here. A part outside the known families keeps
/// its own family, `tag:` and its normalized words.
List<String> libraryGenreFamilies(String? tag) => _familiesOf(tag, null);

List<String> _familiesOf(String? tag, Map<String, String>? labels) {
  final protected = (tag ?? '')
      .replaceAll(_rhythmAndBlues, 'RnB')
      .replaceAll(_drumAndBass, 'DnB');
  final families = <String>[];
  for (final part in protected.split(_tagSeparators)) {
    final text = part.toLowerCase().replaceAll(_nonWord, ' ').trim();
    if (text.isEmpty ||
        text.length > 40 ||
        _numeric.hasMatch(text) ||
        _ignoredGenres.contains(text)) {
      continue;
    }
    final family = _familyOf(text) ?? 'tag:$text';
    if (family.startsWith('tag:')) labels?.putIfAbsent(family, part.trim);
    if (!families.contains(family)) families.add(family);
  }
  return families;
}

String? _familyOf(String text) {
  final padded = ' $text ';
  String? best;
  var bestEnd = -1, bestLength = 0;
  for (final (family, _, names) in _genreFamilies) {
    for (final name in names) {
      final at = padded.lastIndexOf(' $name ');
      if (at < 0) continue;
      final end = at + name.length;
      if (end > bestEnd || (end == bestEnd && name.length > bestLength)) {
        best = family;
        bestEnd = end;
        bestLength = name.length;
      }
    }
  }
  return best;
}

String _artistKey(String artist) => normalizeLookupText(artist);

bool _remote(String source) =>
    source.startsWith('http://') ||
    source.startsWith('https://') ||
    source.startsWith('network://');

/// A stable 32-bit FNV-1a hash, since [String.hashCode] may change between
/// runs.
int stableTextHash(String value) {
  var hash = 0x811c9dc5;
  for (final unit in value.codeUnits) {
    hash = ((hash ^ unit) * 0x01000193) & 0xffffffff;
  }
  return hash;
}

/// Adds what a mix knows beyond Autoplay: how much the listener plays a
/// song, the artist an artist mix is named after and the artists credited
/// with them, and a small cost for songs earlier mixes already hold.
class _MixSignal extends AutoplaySignal {
  _MixSignal({
    required this.plays,
    required this.maxPlays,
    required this.used,
    this.anchor = '',
    this.credits = const {},
  });

  final Map<String, double> plays;
  final double maxPlays;
  final Set<String> used;
  final String anchor;
  final Set<String> credits;

  @override
  String get name => 'mix';

  @override
  double score(PlayableMedia candidate) {
    var score = 0.0;
    final heard = plays[candidate.id] ?? 0;
    if (heard > 0 && maxPlays > 0) {
      score += 2.5 * log(1 + heard) / log(1 + maxPlays);
    }
    if (used.contains(candidate.id)) score -= 1.5;
    if (anchor.isNotEmpty) {
      if (_artistKey(candidate.artist) == anchor) {
        score += 2;
      } else if (splitArtistTagValues(
        candidate.artist,
      ).any((name) => credits.contains(_artistKey(name)))) {
        score += 1;
      }
    }
    return score;
  }
}

/// Builds the day's mixes from [request]: a favorites mix of the most
/// played songs and songs like them, one mix per genre family the listener
/// plays most and one more for the day, the songs added lately, songs
/// played before and not since, unplayed songs of the favorite genres and
/// artists, the newest year, decades, mixes of the artists played most and
/// stations of them with artists like them. Songs are picked with
/// Autoplay's ranking, as if Autoplay continued from the mix's best known
/// songs, so the mix keeps its genre and spaces its artists. The same
/// request on the same day gives the same mixes.
List<LibraryMix> buildLibraryMixes(LibraryMixRequest request) =>
    _MixBuilder(request).build();

class _MixBuilder {
  _MixBuilder(this.request)
    : exists = request.exists ?? libraryMixFileExists,
      day = listeningDay(request.at);

  final LibraryMixRequest request;
  final bool Function(String) exists;
  final String day;

  /// Display names of `tag:` families, as first spelled in the Library.
  final labels = <String, String>{};
  final familiesById = <String, List<String>>{};
  final tagsById = <String, String>{};

  /// Songs ranked by their families instead of their raw tags, so `Rap` and
  /// `Hip-Hop` count as one genre in the genre part of the score.
  final songs = <PlayableMedia>[];
  final familySongs = <String, List<PlayableMedia>>{};
  final familyPlays = <String, double>{};
  final artistSongs = <String, List<PlayableMedia>>{};
  final artistNames = <String, String>{};

  /// Families of each artist's tagged songs, with their counts.
  final artistFamilies = <String, Map<String, int>>{};

  /// Songs by the first year of their release decade.
  final decadeSongs = <int, List<PlayableMedia>>{};
  final used = <String>{};
  double maxPlays = 0;

  double plays(PlayableMedia song) => request.plays[song.id] ?? 0;

  int byPlays(PlayableMedia a, PlayableMedia b) {
    final order = plays(b).compareTo(plays(a));
    return order != 0 ? order : a.id.compareTo(b.id);
  }

  /// [songs] most played first, in an order for the day when unplayed.
  List<PlayableMedia> _byPlays(Iterable<PlayableMedia> songs, Random random) {
    final ordered = songs.toList()..shuffle(random);
    if (ordered.any((song) => plays(song) > 0)) ordered.sort(byPlays);
    return ordered;
  }

  /// The song as learning knows it, with its own genre tag.
  AutoplayLearningTrack _learning(PlayableMedia media) => AutoplayLearningTrack(
    source: media.source,
    title: media.title,
    artist: media.artist,
    album: media.album,
    genre: tagsById[media.id] ?? '',
    duration: media.duration,
  );

  List<LibraryMix> build() {
    _index();
    if (songs.length < libraryMixMinLibrary) return const [];
    // Made in the order of who keeps the songs two mixes share: favorites,
    // then genres, before the kinds that cut across them.
    final made = <LibraryMix>[];
    List<LibraryMix> make<T>(
      Iterable<T> keys,
      LibraryMix? Function(T) build,
      int count,
    ) {
      final added = <LibraryMix>[];
      for (final key in keys) {
        if (added.length == count) break;
        final mix = build(key);
        if (_add(made, mix)) added.add(mix!);
      }
      return added;
    }

    final favorites = make([_favorites], (build) => build(), 1);
    final ranked = _families();
    final tried = <String>{};
    LibraryMix? genreMix(String family) {
      tried.add(family);
      return _genreMix(family);
    }

    final genres = make(ranked, genreMix, _maxGenreMixes);
    final found = make(
      [_fresh, _rediscover, _discover, _deepCuts, _yearMix],
      (build) => build(),
      5,
    );
    final decades = make(_decades(), _decadeMix, _maxDecadeMixes);
    // Where tags are missing or little else came out, the artists played
    // most anchor up to three mixes of their own.
    final tagged = songs.where((song) => familiesById[song.id]!.isNotEmpty);
    final sparse = made.length < 3 || tagged.length * 2 < songs.length;
    final artists = make(
      _mixArtists(sparse: sparse),
      (artist) =>
          made.any((mix) => mix.key == artist) ? null : _artistMix(artist),
      sparse ? 3 : _maxArtistMixes,
    );
    // One genre past those played most, a different one each day.
    final others = [
      for (final family in ranked)
        if (!tried.contains(family)) family,
    ]..shuffle(_random(LibraryMixKind.genre, 'rotation'));
    final extra = make(others, genreMix, 1);
    // Made last, so the other mixes stay as they were without stations.
    // Artists without a mix of their own today come first.
    final named = {for (final mix in artists) mix.key};
    final seeds = _radioSeeds();
    final radios = make(
      [
        ...seeds.where((artist) => !named.contains(artist)),
        ...seeds.where(named.contains),
      ],
      _radio,
      _maxRadios,
    );
    // Every kind gets a turn before any gets more, so a full shelf is
    // varied before it is deep.
    final mixes = [
      ...favorites,
      ...genres.take(_leadGenreMixes),
      ...found,
      ...decades.take(1),
      ...artists.take(1),
      ...radios.take(1),
      ...genres.skip(_leadGenreMixes),
      ...decades.skip(1),
      ...artists.skip(1),
      ...radios.skip(1),
      ...extra,
    ].take(libraryMixMaxCount).toList();
    // Favorites lead and the two mixes played most follow. Discoveries, which
    // no play count brings forward, then take turns with the rest by plays.
    double weight(LibraryMix mix) =>
        mix.songIds.fold(0.0, (sum, id) => sum + (request.plays[id] ?? 0));
    final rest =
        [
          for (final (index, mix) in mixes.indexed)
            if (mix.kind != LibraryMixKind.favorites &&
                !_discoveries.contains(mix.kind))
              (mix: mix, index: index, weight: weight(mix)),
        ]..sort((a, b) {
          final order = b.weight.compareTo(a.weight);
          return order != 0 ? order : a.index.compareTo(b.index);
        });
    final discoveries = [
      for (final mix in mixes)
        if (_discoveries.contains(mix.kind)) mix,
    ];
    final later = [for (final entry in rest.skip(2)) entry.mix];
    return [
      ...mixes.where((mix) => mix.kind == LibraryMixKind.favorites),
      for (final entry in rest.take(2)) entry.mix,
      for (var i = 0; i < max(discoveries.length, later.length); i++) ...[
        if (i < discoveries.length) discoveries[i],
        if (i < later.length) later[i],
      ],
    ];
  }

  /// Genres with enough songs for a mix, the ones played most first.
  List<String> _families() =>
      [
        for (final MapEntry(:key, :value) in familySongs.entries)
          if (value.length >= _minClusterCore) key,
      ]..sort((a, b) {
        final order = _familyScore(b).compareTo(_familyScore(a));
        return order != 0 ? order : a.compareTo(b);
      });

  void _index() {
    final seen = <String>{};
    final tags = <String, List<String>>{};
    final raw = <PlayableMedia>[];
    for (final song in request.songs) {
      if (song.source.isEmpty || _remote(song.source) || !seen.add(song.id)) {
        continue;
      }
      final families = tags[song.genre ?? ''] ??= _familiesOf(
        song.genre,
        labels,
      );
      familiesById[song.id] = families;
      tagsById[song.id] = song.genre ?? '';
      final artist = _artistKey(song.artist);
      artistNames.putIfAbsent(artist, () => song.artist.trim());
      final counts = artistFamilies[artist] ??= {};
      for (final family in families) {
        counts[family] = (counts[family] ?? 0) + 1;
      }
      raw.add(song);
    }
    for (final song in raw) {
      var families = familiesById[song.id]!;
      final artist = _artistKey(song.artist);
      if (families.isEmpty) {
        // An untagged song takes its artist's most tagged family.
        final counts = artistFamilies[artist]!;
        if (counts.isNotEmpty) {
          final top = counts.entries.reduce(
            (a, b) =>
                b.value > a.value ||
                    (b.value == a.value && b.key.compareTo(a.key) < 0)
                ? b
                : a,
          );
          families = familiesById[song.id] = [top.key];
        }
      }
      final ranked = PlayableMedia(
        id: song.id,
        source: song.source,
        title: song.title,
        artist: song.artist,
        album: song.album,
        duration: song.duration,
        genre: families.join(';'),
      );
      songs.add(ranked);
      (artistSongs[artist] ??= []).add(ranked);
      final heard = plays(ranked);
      if (heard > maxPlays) maxPlays = heard;
      for (final family in families) {
        (familySongs[family] ??= []).add(ranked);
        familyPlays[family] =
            (familyPlays[family] ?? 0) + heard / families.length;
      }
      final year = request.years[song.id];
      if (year != null && year >= 1900 && year <= request.at.year) {
        (decadeSongs[year ~/ 10 * 10] ??= []).add(ranked);
      }
    }
  }

  /// Plays first; among unplayed genres the larger one leads.
  double _familyScore(String family) =>
      (familyPlays[family] ?? 0) + 0.01 * familySongs[family]!.length;

  /// Adds [mix] unless it repeats one already made. Discoveries are told
  /// apart from each other only: forgotten or unplayed songs naturally sit
  /// in the genre mixes too, and still make a mix of their own.
  bool _add(List<LibraryMix> mixes, LibraryMix? mix) {
    if (mix == null) return false;
    final songs = mix.songIds.toSet();
    final discovery = _discoveries.contains(mix.kind);
    for (final other in mixes) {
      if (_discoveries.contains(other.kind) != discovery) continue;
      final shared = other.songIds.where(songs.contains).length;
      if (shared > _maxOverlap * min(songs.length, other.songIds.length)) {
        return false;
      }
    }
    mixes.add(mix);
    used.addAll(songs);
    return true;
  }

  Random _random(LibraryMixKind kind, String key) =>
      Random(stableTextHash('$day|${kind.name}|$key'));

  LibraryMix? _favorites() {
    final played = songs.where((song) => plays(song) > 0).toList()
      ..sort(byPlays);
    if (played.length < libraryMixFavoritesMinPlayed) return null;
    // The genres of the favorites, weighted by plays, bring songs like them.
    final weights = <String, double>{};
    for (final song in played.take(50)) {
      final families = familiesById[song.id]!;
      for (final family in families) {
        weights[family] =
            (weights[family] ?? 0) + plays(song) / families.length;
      }
    }
    final families = weights.keys.toList()
      ..sort((a, b) => weights[b]!.compareTo(weights[a]!));
    final pool = <PlayableMedia>{
      ...played.take(100),
      for (final family in families.take(3)) ...familySongs[family]!,
      if (families.isEmpty) ...songs,
    };
    return _mix(
      kind: LibraryMixKind.favorites,
      key: 'favorites',
      label: '',
      pool: pool.toList(),
      seeds: played.take(12).toList(),
    );
  }

  LibraryMix? _genreMix(String family) {
    final core = familySongs[family]!;
    final pool = <PlayableMedia>{...core};
    if (core.length < libraryMixMinSongs) {
      // A small genre adds its own artists' other songs, never whole
      // neighboring genres: one J-Rock band must not open a J-Pop mix to
      // every rock song in the Library. Too few even then, it is no mix.
      for (final song in core) {
        final artist = _artistKey(song.artist);
        if (artist.isNotEmpty) pool.addAll(artistSongs[artist]!);
      }
    }
    return _mix(
      kind: LibraryMixKind.genre,
      key: family,
      label: labels[family] ?? libraryGenreFamilyLabel(family) ?? family,
      pool: pool.toList(),
      seeds: _seeds(core, _random(LibraryMixKind.genre, family)),
    );
  }

  /// Artists by plays, then by songs, with enough songs to anchor a mix.
  List<String> _anchorArtists() {
    final heard = {
      for (final MapEntry(:key, :value) in artistSongs.entries)
        key: value.fold(0.0, (sum, song) => sum + plays(song)),
    };
    return [
      for (final MapEntry(:key, :value) in artistSongs.entries)
        if (key.isNotEmpty && value.length >= 3) key,
    ]..sort((a, b) {
      final order = heard[b]!.compareTo(heard[a]!);
      if (order != 0) return order;
      final size = artistSongs[b]!.length.compareTo(artistSongs[a]!.length);
      return size != 0 ? size : a.compareTo(b);
    });
  }

  /// Artists that may name a mix. A [sparse] shelf takes the artists played
  /// most; otherwise the played ones with enough songs, from a different
  /// one of the leading few each day.
  List<String> _mixArtists({required bool sparse}) {
    final anchors = _anchorArtists();
    if (sparse) return anchors;
    final heard = [
      for (final artist in anchors)
        if (artistSongs[artist]!.length >= _minAnchorSongs &&
            artistSongs[artist]!.any((song) => plays(song) > 0))
          artist,
    ].take(_anchorChoices).toList();
    if (heard.isEmpty) return heard;
    final start = _random(
      LibraryMixKind.artist,
      'rotation',
    ).nextInt(heard.length);
    return [...heard.skip(start), ...heard.take(start)];
  }

  LibraryMix? _artistMix(String artist) {
    final own = artistSongs[artist]!;
    final families = (artistFamilies[artist] ?? const {}).keys.toList();
    final pool = <PlayableMedia>{
      ...own,
      for (final family in families) ...familySongs[family] ?? const [],
      // Without tags, any untagged song may sit beside the artist.
      if (families.isEmpty)
        ...songs.where((song) => familiesById[song.id]!.isEmpty),
    };
    final name = artistNames[artist] ?? artist;
    return _mix(
      kind: LibraryMixKind.artist,
      key: artist,
      label: name,
      pool: pool.toList(),
      seeds: _byPlays(own, _random(LibraryMixKind.artist, artist)),
      anchor: artist,
      credits: {
        for (final credit in splitArtistTagValues(name)) _artistKey(credit),
      },
    );
  }

  /// Artists that may name a station: those played most with songs enough,
  /// from a different one of the leading few each day.
  List<String> _radioSeeds() {
    final heard = [
      for (final artist in _anchorArtists())
        if (artistSongs[artist]!.length >= _minRadioSeedSongs &&
            artistSongs[artist]!.any((song) => plays(song) > 0))
          artist,
    ].take(_radioChoices).toList();
    if (heard.isEmpty) return heard;
    final start = _random(
      LibraryMixKind.artistRadio,
      'rotation',
    ).nextInt(heard.length);
    return [...heard.skip(start), ...heard.take(start)];
  }

  /// The cosine of two vectors, or null when either is missing or empty.
  static double? _cosine(List<double>? a, List<double>? b) {
    if (a == null || b == null || a.length != b.length) return null;
    var dot = 0.0, left = 0.0, right = 0.0;
    for (var k = 0; k < a.length; k++) {
      dot += a[k] * b[k];
      left += a[k] * a[k];
      right += b[k] * b[k];
    }
    return left > 0 && right > 0 ? dot / sqrt(left * right) : null;
  }

  /// The cosine of two artists' genre counts; 0 when either is untagged.
  double _genreLikeness(Map<String, int> a, Map<String, int> b) {
    var dot = 0.0, left = 0.0, right = 0.0;
    for (final MapEntry(:key, :value) in a.entries) {
      dot += value * (b[key] ?? 0);
      left += value * value;
    }
    for (final value in b.values) {
      right += value * value;
    }
    return left > 0 && right > 0 ? dot / sqrt(left * right) : 0;
  }

  /// Up to [_maxRadioArtists] artists like [seed], most alike first: their
  /// genre tags match, or Autoplay's taste places them close because they
  /// are played in the same sessions. Artists played apart stay out, and
  /// so do those credited with the seed.
  List<String> _similarArtists(String seed) {
    final vector = request.artistVector;
    final seedVector = vector?.call(artistNames[seed] ?? seed);
    final seedFamilies = artistFamilies[seed] ?? const {};
    final seedCredits = {
      for (final credit in splitArtistTagValues(artistNames[seed] ?? seed))
        _artistKey(credit),
    };
    final scores = <String, double>{};
    final heard = <String, double>{};
    for (final MapEntry(key: artist, value: own) in artistSongs.entries) {
      if (artist.isEmpty ||
          artist == seed ||
          own.length < _minRadioArtistSongs ||
          splitArtistTagValues(
            artistNames[artist] ?? artist,
          ).any((credit) => seedCredits.contains(_artistKey(credit)))) {
        continue;
      }
      final session = seedVector == null
          ? null
          : _cosine(seedVector, vector!(artistNames[artist] ?? artist));
      if (session != null && session < 0) continue;
      final genre = _genreLikeness(
        seedFamilies,
        artistFamilies[artist] ?? const {},
      );
      if (genre < _minGenreLikeness && (session ?? 0) < _minSessionLikeness) {
        continue;
      }
      scores[artist] = genre + 1.5 * (session ?? 0);
      heard[artist] = own.fold(0.0, (sum, song) => sum + plays(song));
    }
    return (scores.keys.toList()..sort((a, b) {
          var order = scores[b]!.compareTo(scores[a]!);
          if (order != 0) return order;
          order = heard[b]!.compareTo(heard[a]!);
          if (order != 0) return order;
          order = artistSongs[b]!.length.compareTo(artistSongs[a]!.length);
          return order != 0 ? order : a.compareTo(b);
        }))
        .take(_maxRadioArtists)
        .toList();
  }

  /// Up to [count] of [songs] whose files exist, drawn for the day, the
  /// songs played more coming likelier.
  List<PlayableMedia> _draw(
    List<PlayableMedia> songs,
    int count,
    Random random,
  ) {
    // Weighted sampling: each song's key is a random number to the power
    // of one over its weight, and the largest keys are drawn.
    final keyed =
        [
          for (final song in songs)
            (song: song, key: pow(random.nextDouble(), 1 / (1 + plays(song)))),
        ]..sort((a, b) {
          final order = b.key.compareTo(a.key);
          return order != 0 ? order : a.song.id.compareTo(b.song.id);
        });
    final drawn = <PlayableMedia>[];
    for (final (:song, key: _) in keyed) {
      if (drawn.length == count) break;
      if (exists(song.source)) drawn.add(song);
    }
    return drawn;
  }

  /// A station of [seed]: about half its songs by the seed, who opens it and
  /// never plays twice in a row, the rest by similar artists by turns.
  /// Without two similar artists it is no station.
  LibraryMix? _radio(String seed) {
    final similar = _similarArtists(seed);
    if (similar.length < 2) return null;
    final random = _random(LibraryMixKind.artistRadio, seed);
    var own = _draw(artistSongs[seed]!, libraryMixTargetSongs ~/ 2, random);
    final room = min(libraryMixTargetSongs - own.length, 2 * own.length);
    final drawn = [
      for (final artist in similar) _draw(artistSongs[artist]!, room, random),
    ];
    // One song of each similar artist a round, until the room is full.
    final others = <PlayableMedia>[];
    final joined = <String>[];
    for (var round = 0; others.length < room; round++) {
      var added = false;
      for (final (index, songs) in drawn.indexed) {
        if (round >= songs.length || others.length == room) continue;
        others.add(songs[round]);
        if (round == 0) joined.add(similar[index]);
        added = true;
      }
      if (!added) break;
    }
    if (joined.length < 2) return null;
    // Never two seed songs in a row.
    if (own.length > others.length) own = own.sublist(0, others.length);
    final total = own.length + others.length;
    if (total < libraryMixMinSongs) return null;
    final songs = <PlayableMedia>[];
    var next = 0;
    for (var index = 0; index < own.length; index++) {
      songs.add(own[index]);
      final slot = ((index + 1) * total / own.length).round();
      while (songs.length < slot && next < others.length) {
        songs.add(others[next++]);
      }
    }
    songs.addAll(others.skip(next));
    final name = artistNames[seed] ?? seed;
    return LibraryMix(
      kind: LibraryMixKind.artistRadio,
      key: seed,
      label: name,
      artists: [name, for (final artist in joined) artistNames[artist]!],
      songIds: [for (final song in songs) song.id],
    );
  }

  /// Songs added within [libraryMixFreshDays], newest first as the seeds.
  /// A Library mostly added lately has nothing to set them apart from.
  LibraryMix? _fresh() {
    final since = request.at.subtract(
      const Duration(days: libraryMixFreshDays),
    );
    final fresh = [
      for (final song in songs)
        if (request.added[song.id]?.isAfter(since) ?? false) song,
    ];
    if (fresh.length < libraryMixMinSongs || fresh.length * 2 > songs.length) {
      return null;
    }
    final newest = fresh.toList()
      ..sort((a, b) {
        final order = request.added[b.id]!.compareTo(request.added[a.id]!);
        return order != 0 ? order : a.id.compareTo(b.id);
      });
    return _mix(
      kind: LibraryMixKind.fresh,
      key: LibraryMixKind.fresh.name,
      label: '',
      pool: fresh,
      seeds: newest,
    );
  }

  /// Songs played before the last 90 days and not since, the ones played
  /// most then first.
  LibraryMix? _rediscover() {
    final past = request.pastPlays;
    final forgotten = [
      for (final song in songs)
        if ((past[song.id] ?? 0) > 0 && plays(song) <= 0) song,
    ];
    if (forgotten.length < libraryMixMinSongs) return null;
    forgotten.sort((a, b) {
      final order = past[b.id]!.compareTo(past[a.id]!);
      return order != 0 ? order : a.id.compareTo(b.id);
    });
    return _mix(
      kind: LibraryMixKind.rediscover,
      key: LibraryMixKind.rediscover.name,
      label: '',
      pool: forgotten,
      seeds: forgotten,
    );
  }

  /// Songs never played, from the three genres played most. Without plays
  /// there is no taste to discover from.
  LibraryMix? _discover() {
    final past = request.pastPlays;
    bool unheard(PlayableMedia song) =>
        plays(song) <= 0 && (past[song.id] ?? 0) <= 0;
    final families =
        [
          for (final MapEntry(:key, :value) in familyPlays.entries)
            if (value > 0) key,
        ]..sort((a, b) {
          final order = familyPlays[b]!.compareTo(familyPlays[a]!);
          return order != 0 ? order : a.compareTo(b);
        });
    final pool = <PlayableMedia>{
      for (final family in families.take(3))
        ...familySongs[family]!.where(unheard),
    }.toList();
    if (pool.length < libraryMixMinSongs) return null;
    final key = LibraryMixKind.discover.name;
    return _mix(
      kind: LibraryMixKind.discover,
      key: key,
      label: '',
      pool: pool,
      seeds: _byPlays(pool, _random(LibraryMixKind.discover, key)),
    );
  }

  /// Songs not played lately by the artists played most: the rest of what
  /// the listener already likes.
  LibraryMix? _deepCuts() {
    final heard = <String, double>{};
    for (final MapEntry(key: artist, value: own) in artistSongs.entries) {
      final total = own.fold(0.0, (sum, song) => sum + plays(song));
      if (artist.isNotEmpty && total > 0) heard[artist] = total;
    }
    final artists = heard.keys.toList()
      ..sort((a, b) {
        final order = heard[b]!.compareTo(heard[a]!);
        return order != 0 ? order : a.compareTo(b);
      });
    final pool = [
      for (final artist in artists.take(_deepCutArtists))
        for (final song in artistSongs[artist]!)
          if (plays(song) <= 0) song,
    ];
    if (pool.length < libraryMixMinSongs) return null;
    final key = LibraryMixKind.deepCuts.name;
    return _mix(
      kind: LibraryMixKind.deepCuts,
      key: key,
      label: '',
      pool: pool,
      seeds: _byPlays(pool, _random(LibraryMixKind.deepCuts, key)),
    );
  }

  /// Songs released this year, or last year when this one has too few. A
  /// Library mostly of that year has nothing to set them apart from.
  LibraryMix? _yearMix() {
    for (final year in [request.at.year, request.at.year - 1]) {
      final core = [
        for (final song in songs)
          if (request.years[song.id] == year) song,
      ];
      if (core.length < libraryMixMinSongs || core.length * 2 > songs.length) {
        continue;
      }
      final key = '$year';
      return _mix(
        kind: LibraryMixKind.year,
        key: key,
        label: key,
        pool: core,
        seeds: _seeds(core, _random(LibraryMixKind.year, key)),
      );
    }
    return null;
  }

  /// Decades by plays, then by songs, newest first when equal, with enough
  /// songs in their main genres.
  List<int> _decades() {
    final heard = {
      for (final MapEntry(:key, :value) in decadeSongs.entries)
        key: value.fold(0.0, (sum, song) => sum + plays(song)),
    };
    return [
      for (final decade in decadeSongs.keys)
        if (_decadeCore(decade).length >= _minDecadeCore) decade,
    ]..sort((a, b) {
      final order = heard[b]!.compareTo(heard[a]!);
      if (order != 0) return order;
      final size = decadeSongs[b]!.length.compareTo(decadeSongs[a]!.length);
      return size != 0 ? size : b.compareTo(a);
    });
  }

  /// The decade's songs in its two genres played most, or largest when
  /// unplayed, so an era mix keeps one sound instead of every genre of its
  /// years. Untagged songs stay out.
  List<PlayableMedia> _decadeCore(int decade) {
    final weights = <String, double>{};
    for (final song in decadeSongs[decade]!) {
      final families = familiesById[song.id]!;
      for (final family in families) {
        weights[family] =
            (weights[family] ?? 0) + (1 + plays(song)) / families.length;
      }
    }
    final top =
        (weights.keys.toList()..sort((a, b) {
              final order = weights[b]!.compareTo(weights[a]!);
              return order != 0 ? order : a.compareTo(b);
            }))
            .take(2)
            .toSet();
    return [
      for (final song in decadeSongs[decade]!)
        if (familiesById[song.id]!.any(top.contains)) song,
    ];
  }

  LibraryMix? _decadeMix(int decade) {
    final core = _decadeCore(decade);
    final key = '$decade';
    return _mix(
      kind: LibraryMixKind.decade,
      key: key,
      label: key,
      pool: core,
      seeds: _seeds(core, _random(LibraryMixKind.decade, key)),
    );
  }

  /// The most played song of each of the genre's most played artists, or a
  /// song picked for the day when nothing in it was played.
  List<PlayableMedia> _seeds(List<PlayableMedia> core, Random random) {
    final ordered = _byPlays(core, random);
    final best = <String, PlayableMedia>{};
    for (final song in ordered) {
      if (plays(song) <= 0) break;
      best.putIfAbsent(_artistKey(song.artist), () => song);
    }
    final seeds = best.values.take(4).toList();
    return seeds.isNotEmpty ? seeds : ordered;
  }

  LibraryMix? _mix({
    required LibraryMixKind kind,
    required String key,
    required String label,
    required List<PlayableMedia> pool,
    required List<PlayableMedia> seeds,
    String anchor = '',
    Set<String> credits = const {},
  }) {
    final random = _random(kind, key);
    final songs = _compose(
      pool: pool,
      seeds: seeds,
      random: random,
      signal: _MixSignal(
        plays: request.plays,
        maxPlays: maxPlays,
        used: used,
        anchor: anchor,
        credits: credits,
      ),
    );
    if (songs.length < libraryMixMinSongs) return null;
    return LibraryMix(
      kind: kind,
      key: key,
      label: label,
      artists: _headliners(songs),
      songIds: [for (final song in songs) song.id],
    );
  }

  /// Picks songs as Autoplay refills its queue: the mix so far is the
  /// session, so genre fit, artist fatigue and spacing, album spreading and
  /// the signals apply as they do while playing. On top, no artist takes
  /// more than [_artistShare] of the mix or plays twice in a row, and songs
  /// whose files are gone are skipped.
  List<PlayableMedia> _compose({
    required List<PlayableMedia> pool,
    required List<PlayableMedia> seeds,
    required Random random,
    required _MixSignal signal,
  }) {
    var candidates = pool;
    if (pool.length > _poolLimit) {
      // The songs played most, then a sample for the day of the rest.
      final heard = pool.where((song) => plays(song) > 0).toList()
        ..sort(byPlays);
      final rest = pool.where((song) => plays(song) <= 0).toList()
        ..shuffle(random);
      candidates = {
        ...seeds.take(4),
        ...heard.take(_poolLimit ~/ 2),
        ...rest,
      }.take(_poolLimit).toList();
    }
    final target = min(libraryMixTargetSongs, candidates.length);
    final cap = max(2, (target * _artistShare).ceil());
    final mix = <PlayableMedia>[];
    final counts = <String, int>{};
    final excluded = <String>{};
    for (final seed in seeds) {
      if (exists(seed.source)) {
        mix.add(seed);
        counts[_artistKey(seed.artist)] = 1;
        break;
      }
      excluded.add(seed.source);
    }
    if (mix.isEmpty) return const [];
    final model = request.preference;
    final signals = [signal, ...request.signals];
    while (mix.length < target) {
      final capped = {
        for (final song in candidates)
          if ((counts[_artistKey(song.artist)] ?? 0) >= cap) song.source,
      };
      final previous = _learning(mix.last);
      final picks = rankAutoplayTracks(
        seed: mix.first,
        candidates: candidates,
        followSessionMood: false,
        upcoming: mix.sublist(1),
        recent: const [],
        dismissedSources: {...excluded, ...capped},
        random: random,
        limit: min(6, target - mix.length),
        preferenceAdjustment: model == null
            ? null
            : (song) => model.rankAdjustment(
                _learning(song),
                previous: previous,
                at: request.at,
              ),
        signals: signals,
        weights: request.weights,
      );
      var added = 0;
      for (final pick in picks) {
        final song = pick.media;
        final artist = _artistKey(song.artist);
        if ((counts[artist] ?? 0) >= cap) continue;
        // Left for a later refill, once another artist sits between.
        if (artist.isNotEmpty && artist == _artistKey(mix.last.artist)) {
          continue;
        }
        if (!exists(song.source)) {
          excluded.add(song.source);
          continue;
        }
        mix.add(song);
        counts[artist] = (counts[artist] ?? 0) + 1;
        added++;
      }
      // Only artists that would repeat or exceed their share are left.
      if (added == 0) break;
    }
    return mix;
  }

  /// The three artists heard most in [mix], by songs, then plays.
  List<String> _headliners(List<PlayableMedia> mix) {
    final count = <String, int>{};
    final heard = <String, double>{};
    for (final song in mix) {
      final artist = _artistKey(song.artist);
      if (artist.isEmpty) continue;
      count[artist] = (count[artist] ?? 0) + 1;
      heard[artist] = (heard[artist] ?? 0) + plays(song);
    }
    final artists = count.keys.toList()
      ..sort((a, b) {
        final order = count[b]!.compareTo(count[a]!);
        return order != 0 ? order : heard[b]!.compareTo(heard[a]!);
      });
    return [for (final artist in artists.take(3)) artistNames[artist]!];
  }
}
