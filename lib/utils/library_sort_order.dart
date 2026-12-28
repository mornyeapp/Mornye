/// The Library's orders: the way each one runs when it is first chosen, and
/// the way it runs turned round.
const _librarySortTurns = {
  'latest': 'oldest',
  'modified-newest': 'modified-oldest',
  'a-z': 'z-a',
  'artist-asc': 'artist-desc',
  'album-asc': 'album-desc',
  'genre-asc': 'genre-desc',
  'year-desc': 'year-asc',
  'release-newest': 'release-oldest',
  'duration-asc': 'duration-desc',
  'size-desc': 'size-asc',
  'quality-desc': 'quality-asc',
  'favorite-desc': 'favorite-asc',
};

/// Every order of [modes] once: the [current] one as it runs, the others as
/// they start.
List<String> librarySortChoices(Iterable<String> modes, String current) => [
  for (final MapEntry(key: start, value: turned) in _librarySortTurns.entries)
    if (modes.contains(start)) current == turned ? turned : start,
];

/// Both ways [mode] can run, the one it starts with first.
(String, String) librarySortWays(String mode) {
  for (final MapEntry(key: start, value: turned) in _librarySortTurns.entries) {
    if (mode == start || mode == turned) return (start, turned);
  }
  return (mode, mode);
}

/// Whether [mode] runs from low to high, old to new or A to Z.
bool librarySortAscends(String mode) =>
    mode == 'a-z' || mode.endsWith('oldest') || mode.endsWith('-asc');

final _namedWay = RegExp(r'^(.+?)\s*[(（](.+)[)）]$');

/// "Title (A-Z)" as the name of the order and the way it runs.
({String name, String? way}) splitLibrarySortLabel(String label) {
  final match = _namedWay.firstMatch(label);
  return match == null
      ? (name: label, way: null)
      : (name: match[1]!, way: match[2]);
}
