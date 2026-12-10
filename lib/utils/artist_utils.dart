/// Separators between credited artists in one artist string. Commas,
/// semicolons and NUL (several tag values read as one) need no spaces; "&",
/// "/", "x" and "×" need a space on both sides, so "AC/DC", "R&B" and
/// "Malcolm X" stay whole.
const _artistNameSeparatorSource =
    r'\s*[,;\u0000]\s*|\s+[&/x×]\s+|'
    r'\s+\b(?:feat(?:uring|ured|ure)?|ft|with)\.?(?=\s|$)\s*';

/// Group names that contain a separator. Written as one artist, they stay
/// one artist; tags with several values and the provider's separate artist
/// credits are still the reliable way to list a group next to others.
/// Compared case-insensitively, as whole names, with any spacing.
const knownArtistNamesWithSeparators = [
  'Above & Beyond',
  'Belle & Sebastian',
  'Blood, Sweat & Tears',
  'Brooks & Dunn',
  'Chase & Status',
  'Crosby, Stills & Nash',
  'Crosby, Stills, Nash & Young',
  'Daryl Hall & John Oates',
  'Earth, Wind & Fire',
  'Echo & the Bunnymen',
  'Emerson, Lake & Palmer',
  'Florence + the Machine',
  'Hall & Oates',
  'Iron & Wine',
  'Kool & the Gang',
  'Mumford & Sons',
  'Peter, Paul and Mary',
  'Peter, Paul & Mary',
  'Sam & Dave',
  'Simon & Garfunkel',
  'Sly & the Family Stone',
  'Tyler, the Creator',
];

final RegExp _knownArtistNamePattern = RegExp(
  '(?<![\\p{L}\\p{N}])(?:${knownArtistNamesWithSeparators.map((name) => RegExp.escape(name).replaceAll(' ', r'\s+')).join('|')})(?![\\p{L}\\p{N}])',
  caseSensitive: false,
  unicode: true,
);
final RegExp _protectedNamePlaceholder = RegExp('(\\d+)');

RegExp _artistNameSplitPattern = _buildArtistNameSplitPattern(const []);
List<String> _extraArtistSeparators = const [];

RegExp _buildArtistNameSplitPattern(List<String> extra) {
  final custom = [
    for (final separator in extra)
      if (separator.trim() case final trimmed when trimmed.isNotEmpty)
        trimmed.contains(RegExp(r'[\p{L}\p{N}]', unicode: true))
            ? '\\s+${RegExp.escape(trimmed)}\\s+'
            : '\\s*${RegExp.escape(trimmed)}\\s*',
  ];
  return RegExp(
    [_artistNameSeparatorSource, ...custom].join('|'),
    caseSensitive: false,
    unicode: true,
  );
}

/// Also split artist strings on [separators]: the artist and album-artist
/// separators chosen in the metadata settings, which downloads write into
/// tags. Empty values are ignored.
void configureArtistSeparators(Iterable<String> separators) {
  final next = {
    for (final separator in separators)
      if (separator.trim().isNotEmpty) separator,
  }.toList(growable: false);
  if (next.length == _extraArtistSeparators.length &&
      next.every(_extraArtistSeparators.contains)) {
    return;
  }
  _extraArtistSeparators = next;
  _artistNameSplitPattern = _buildArtistNameSplitPattern(next);
  _splitArtistCache.clear();
}

const artistTagModeJoined = 'joined';
const artistTagModeSplitVorbis = 'split_vorbis';
const artistTagModePrimary = 'primary';

const artistTagModes = {
  artistTagModeJoined,
  artistTagModeSplitVorbis,
  artistTagModePrimary,
};

// Same separator set as the Rust tag writer and the Android finalizer, so
// every write path stores the same primary artist. A standalone "x" needs
// spaces on both sides ("Malcolm X" stays).
final RegExp _primaryArtistSeparator = RegExp(
  r'\s*[,;&]\s*|\s+x\s+|\s+(?:feat(?:uring|ured|ure)?|ft|with)\.?(?:\s+|$)',
  caseSensitive: false,
);
final RegExp _metadataKeyPunctuation = RegExp(r'[^A-Z0-9]');
final RegExp _artistAndSeparator = RegExp(r'\s+and\s+', caseSensitive: false);
final _splitArtistCache = <(String, int?), List<String>>{};
const _maxSplitArtistCacheEntries = 512;

/// The artists an artist string credits, in order: "A, B", "A & B",
/// "A feat. B", "A / B", "A x B" and several tag values each list two. Known
/// group names that hold a separator ([knownArtistNamesWithSeparators]) stay
/// whole. This is the one splitter for artist identity: Library artists,
/// artist pages, statistics and "Go to artist" all use it, while the string
/// itself is still what a song shows.
List<String> splitArtistNames(String rawArtists, {int? creditedArtistCount}) {
  final raw = rawArtists.trim();
  if (raw.isEmpty) return const [];
  final cacheKey = (raw, creditedArtistCount);
  final cached = _splitArtistCache[cacheKey];
  if (cached != null) return cached;

  final protected = <String>[];
  final masked = raw.replaceAllMapped(_knownArtistNamePattern, (match) {
    protected.add(match[0]!);
    return '${protected.length - 1}';
  });
  final names = masked
      .split(_artistNameSplitPattern)
      .map(
        (part) => part
            .replaceAllMapped(
              _protectedNamePlaceholder,
              (match) => protected[int.parse(match[1]!)],
            )
            .trim(),
      )
      .where((part) => part.isNotEmpty)
      .toList(growable: false);
  // "and" can be part of a band's name. Only treat it as a separator when
  // the provider's separate artist IDs confirm that many credited artists.
  var result = names;
  if (creditedArtistCount != null && creditedArtistCount > names.length) {
    final expanded = names
        .expand((name) => name.split(_artistAndSeparator))
        .map((name) => name.trim())
        .where((name) => name.isNotEmpty)
        .toList(growable: false);
    if (expanded.length == creditedArtistCount) result = expanded;
  }
  if (_splitArtistCache.length >= _maxSplitArtistCacheEntries) {
    _splitArtistCache.remove(_splitArtistCache.keys.first);
  }
  _splitArtistCache[cacheKey] = result;
  return result;
}

String primaryArtistName(String artists, {String? albumArtist}) {
  final preferred = albumArtist?.trim() ?? '';
  final normalizedPreferred = preferred.toLowerCase();
  final useAlbumArtist =
      preferred.isNotEmpty &&
      normalizedPreferred != 'various artists' &&
      normalizedPreferred != 'various' &&
      normalizedPreferred != 'va';
  final source = useAlbumArtist ? preferred : artists.trim();
  final split = splitArtistNames(source);
  if (split.isNotEmpty) return split.first;

  final fallback = splitArtistNames(artists);
  return fallback.isNotEmpty ? fallback.first : artists.trim();
}

bool shouldSplitVorbisArtistTags(String mode) {
  return mode == artistTagModeSplitVorbis;
}

bool isPrimaryArtistTagMode(String mode) =>
    mode.trim().toLowerCase() == artistTagModePrimary;

/// The first credited artist, or the trimmed value when nothing separates it.
String primaryArtistTagValue(String rawArtists) {
  final trimmed = rawArtists.trim();
  for (final part in trimmed.split(_primaryArtistSeparator)) {
    final artist = part.trim();
    if (artist.isNotEmpty) return artist;
  }
  return trimmed;
}

/// Mode for rewriting tags that already exist or that the user typed (editor,
/// lyrics embedding). Primary is meant for provider credits at download and
/// re-enrichment time and would silently discard names here.
String artistTagModeForExistingTags(String mode) =>
    isPrimaryArtistTagMode(mode) ? artistTagModeJoined : mode;

/// Artist tag value written for [mode]. Joined and split modes keep the full
/// credit; Vorbis splitting happens in the writers.
String artistTagValueForMode(String value, String mode) =>
    isPrimaryArtistTagMode(mode) ? primaryArtistTagValue(value) : value;

/// Rewrites artist and album-artist entries of an embed metadata map for
/// [mode], whichever key spelling the caller used (ARTIST, album_artist,
/// "ALBUM ARTIST", albumArtist). Other entries and empty values are kept.
Map<String, String> applyArtistTagModeToMetadata(
  Map<String, String> metadata,
  String mode,
) {
  if (!isPrimaryArtistTagMode(mode)) return metadata;
  return {
    for (final entry in metadata.entries)
      entry.key: switch (entry.key.toUpperCase().replaceAll(
        _metadataKeyPunctuation,
        '',
      )) {
        'ARTIST' || 'ALBUMARTIST' when entry.value.trim().isNotEmpty =>
          primaryArtistTagValue(entry.value),
        _ => entry.value,
      },
  };
}

List<String> splitArtistTagValues(String rawArtists) {
  final seen = <String>{};
  final values = <String>[];
  for (final part in splitArtistNames(rawArtists)) {
    final key = part.toLowerCase();
    if (seen.add(key)) {
      values.add(part);
    }
  }

  if (values.isNotEmpty) {
    return values;
  }

  final trimmed = rawArtists.trim();
  return trimmed.isEmpty ? const [] : <String>[trimmed];
}
