/// Library sorts can be combined: the first mode decides the order and each
/// later one settles the ties left by the ones before it. A combined choice is
/// saved as one string of modes joined by commas, such as
/// `artist-asc,album-asc`, so a single mode saved earlier stays unchanged.
library;

/// Orders songs by disc, then track number. Only the song lists offer it.
const libraryTrackNumberSortMode = 'track-number';

const _defaultMode = 'latest';

/// The field each mode orders by. The modes of one field are two directions of
/// the same sort, so a combined choice holds at most one of them. Year and
/// release date share a field because both read the release date column.
const _sortFields = <String, String>{
  'latest': 'added',
  'oldest': 'added',
  'size-desc': 'size',
  'size-asc': 'size',
  'a-z': 'name',
  'z-a': 'name',
  'artist-asc': 'artist',
  'artist-desc': 'artist',
  'album-asc': 'album',
  'album-desc': 'album',
  'year-asc': 'release',
  'year-desc': 'release',
  'release-newest': 'release',
  'release-oldest': 'release',
  'genre-asc': 'genre',
  'genre-desc': 'genre',
  libraryTrackNumberSortMode: 'track',
};

/// The modes in [value], in the order they were picked. Unknown names and a
/// second mode of an already used field are skipped, and a value with no
/// usable mode is `latest`.
List<String> parseLibrarySortModes(Object? value) {
  if (value is! String) return const [_defaultMode];
  final modes = <String>[];
  final fields = <String>{};
  for (final part in value.split(',')) {
    final mode = part.trim();
    final field = _sortFields[mode];
    if (field != null && fields.add(field)) modes.add(mode);
  }
  return modes.isEmpty ? const [_defaultMode] : List.unmodifiable(modes);
}

/// [value] as it is saved: valid modes joined by commas.
String normalizeLibrarySortMode(Object? value) =>
    parseLibrarySortModes(value).join(',');

/// [modes] as one saved value.
String joinLibrarySortModes(Iterable<String> modes) =>
    normalizeLibrarySortMode(modes.join(','));

/// The mode that decides the order of a saved value.
String firstLibrarySortMode(Object? value) =>
    parseLibrarySortModes(value).first;

/// [modes] after a tap on [mode]. A tap adds it after the picks so far, a
/// second tap takes it back, and a mode of a field that is already picked
/// replaces that pick in place (the other direction of the same sort).
List<String> toggleLibrarySortMode(List<String> modes, String mode) {
  final field = _sortFields[mode];
  if (field == null) return modes;
  if (modes.contains(mode)) {
    return [
      for (final picked in modes)
        if (picked != mode) picked,
    ];
  }
  final index = modes.indexWhere((picked) => _sortFields[picked] == field);
  if (index < 0) return [...modes, mode];
  return [...modes]..[index] = mode;
}
