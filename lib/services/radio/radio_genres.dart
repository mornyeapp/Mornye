import 'package:mornye/services/radio/radio_station.dart';

/// Directory tags offered as genres everywhere, the most used ones that
/// read as one.
const radioGenreTags = [
  'pop',
  'rock',
  'news',
  'talk',
  'jazz',
  'classical',
  'dance',
  'electronic',
  'oldies',
  '80s',
  '90s',
  'country',
  'house',
  'folk',
  'alternative',
  'soul',
  'chillout',
  'metal',
  'ambient',
  'sports',
];

/// Spellings of one genre; a list offers the spelling most of its stations
/// use, because the directory matches a tag exactly.
const _sameGenre = {
  '1960s': '60s',
  '1970s': '70s',
  '1980s': '80s',
  '1990s': '90s',
  '2000s': '00s',
  'jpop': 'j-pop',
  'kpop': 'k-pop',
  'hiphop': 'hip hop',
  'hip-hop': 'hip hop',
  'pop music': 'pop',
  'rock music': 'rock',
  'classical music': 'classical',
  'chill': 'chillout',
  'christmas music': 'christmas',
  'regional mexicana': 'regional mexican',
  'música regional': 'regional mexican',
  'música popular mexicana': 'regional mexican',
};

/// Frequent tags that say nothing about what a station plays.
const _notGenres = {
  'music',
  'radio',
  'fm',
  'am',
  'dab',
  'aac',
  'mp3',
  'live',
  'online',
  'internet',
  'internet radio',
  'web radio',
  'webradio',
  'online radio',
  'streaming',
  'station',
  'free',
  'hd',
  '24/7',
  'variety',
  'various',
  'misc',
  'other',
  'undefined',
  'unknown',
  'popular',
  'international',
  'full service',
  'local',
  'local radio',
  'local music',
  'local news',
  'regional',
  'regional radio',
  'community',
  'community radio',
  'public radio',
  'public service',
  'university radio',
  'college radio',
  'commercial',
  'non-commercial',
  'information',
  'entertainment',
  'culture',
  'young people',
  'charts',
  'top hits',
  'top charts',
  'national',
  'música',
  'música en español',
  'estación',
  'entretenimiento',
  'moi merino',
  'radio france',
  'europe',
  'london',
  'cdmx',
  'valle de méxico',
  'américa',
  'norteamérica',
  'latinoamérica',
  'far-east',
  'rest-asia',
  'rest-europe',
  'western-europe',
  'eastern-europe',
  'central-europe',
  'northern-europe',
  'southern-europe',
  'south-america',
  'central-america',
  'north-america',
  'africa',
  'usa',
  'uk',
  'brasil',
  'deutschland',
  'españa',
  'italia',
  'méxico',
  'mexico',
};

/// The genres among [station]'s own tags, without the words that name its
/// place, its language or nothing at all.
List<String> radioStationGenres(RadioStation station) {
  final places = _placesOf(station);
  return [
    for (final tag in station.tags)
      if (tag.toLowerCase() case final word
          when !_notGenres.contains(word) && !_namesPlace(word, places))
        tag,
  ];
}

Set<String> _placesOf(RadioStation station) => {
  for (final place in [station.country, station.region, station.countryCode])
    if (place.isNotEmpty) place.toLowerCase(),
  for (final language in station.language.split(','))
    if (language.trim().isNotEmpty) language.trim().toLowerCase(),
};

bool _namesPlace(String tag, Set<String> places) => places.any(
  (place) =>
      tag == place ||
      tag.startsWith(place.length < 4 ? '$place ' : place) ||
      place.startsWith('$tag '),
);

/// How many owners a tag needs among a country's stations to be a genre
/// there: one owner's tags on all its streams are not.
const _minimumOwners = 3;

/// The genres to narrow [stations], a country's most played ones, by: what
/// its own stations play, most common first, then [radioGenreTags] up to
/// [limit]. A tag that names the place or the language is left out.
List<String> radioGenresOf(Iterable<RadioStation> stations, {int limit = 14}) {
  final owners = <String, Set<String>>{};
  final spellings = <String, Map<String, int>>{};
  final places = <String>{};
  for (final station in stations) {
    places.addAll(_placesOf(station));
    final owner =
        RadioStation.streamUri(station.homepage)?.host ??
        RadioStation.streamUri(station.streamUrl)?.host ??
        station.id;
    for (final raw in station.tags) {
      final tag = raw.toLowerCase();
      final genre = _sameGenre[tag] ?? tag;
      if (_notGenres.contains(tag)) continue;
      (owners[genre] ??= {}).add(owner);
      final spelled = spellings[genre] ??= {};
      spelled[tag] = (spelled[tag] ?? 0) + 1;
    }
  }
  String spelling(String genre) {
    final spelled = spellings[genre]!.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    return spelled.first.key;
  }

  final own = [
    for (final entry in owners.entries)
      if (entry.value.length >= _minimumOwners &&
          !_namesPlace(entry.key, places))
        entry.key,
  ];
  final order = {for (final (index, genre) in own.indexed) genre: index};
  own.sort((a, b) {
    final byOwners = owners[b]!.length.compareTo(owners[a]!.length);
    return byOwners != 0 ? byOwners : order[a]!.compareTo(order[b]!);
  });
  return List.unmodifiable(
    [
      for (final genre in own) spelling(genre),
      for (final genre in radioGenreTags)
        if (!own.contains(genre)) genre,
    ].take(limit),
  );
}
