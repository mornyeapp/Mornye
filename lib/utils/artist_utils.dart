// Same separators as the Rust tag writer and the Android finalizer. A spaced
// "&", "x" or "feat." splits; "AC/DC", "R&B" and "Malcolm X" stay whole.
final RegExp _artistNameSplitPattern = RegExp(
  r'\s*[,;\u0000]\s*|\s+&\s+|\s+x\s+|\s+\b(?:feat(?:uring|ured|ure)?|ft|with)\.?(?=\s|$)\s*',
  caseSensitive: false,
);

const artistTagModeJoined = 'joined';
const artistTagModeSplitVorbis = 'split_vorbis';
const artistTagModePrimary = 'primary';

const artistTagModes = {
  artistTagModeJoined,
  artistTagModeSplitVorbis,
  artistTagModePrimary,
};

/// Group names that hold a separator. A credit that names one completely
/// keeps it whole, also beside other artists. Flat credits without IDs are
/// ambiguous, so only these names are kept. Keep in sync with
/// `ARTIST_GROUP_NAMES` in the Rust writer and `artistGroupNames` in
/// NativeFinalizationPolicy.kt; artist_utils_test.dart compares them.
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

final _artistGroupKeys = {
  for (final name in knownArtistNamesWithSeparators) name.toLowerCase(),
};
final _maxArtistGroupParts = knownArtistNamesWithSeparators
    .map((name) => name.split(_artistNameSplitPattern).length)
    .reduce((a, b) => a > b ? a : b);

/// [raw] cut at each separator into credits, a group name being one credit.
/// The separator after each credit is kept, so "&" can be rejoined.
List<({int start, int end, String join})> _artistCredits(String raw) {
  final starts = [0];
  final ends = <int>[];
  final joins = <String>[];
  for (final match in _artistNameSplitPattern.allMatches(raw)) {
    ends.add(match.start);
    starts.add(match.end);
    joins.add(match[0]!.trim());
  }
  ends.add(raw.length);
  joins.add('');
  String part(int index) =>
      raw.substring(starts[index], ends[index]).trim().toLowerCase();

  final credits = <({int start, int end, String join})>[];
  for (var i = 0; i < starts.length;) {
    var last = i;
    if (joins[i] == ',' || joins[i] == '&') {
      var key = part(i);
      for (
        var j = i + 1;
        j < starts.length && j - i < _maxArtistGroupParts;
        j++
      ) {
        final join = joins[j - 1];
        if (join != ',' && join != '&') break;
        key += '${join == ',' ? ',' : ' &'} ${part(j)}';
        if (_artistGroupKeys.contains(key)) last = j;
      }
    }
    credits.add((start: starts[i], end: ends[last], join: joins[last]));
    i = last + 1;
  }
  return credits;
}

/// The names of [credits], with credits joined by "&" kept as one name
/// unless [splitAmpersands].
List<String> _artistCreditNames(
  String raw,
  List<({int start, int end, String join})> credits, {
  required bool splitAmpersands,
}) {
  final names = <String>[];
  int? start;
  for (final credit in credits) {
    start ??= credit.start;
    if (!splitAmpersands && credit.join == '&') continue;
    final name = raw.substring(start, credit.end).trim();
    if (name.isNotEmpty) names.add(name);
    start = null;
  }
  return names;
}

final RegExp _metadataKeyPunctuation = RegExp(r'[^A-Z0-9]');
final RegExp _artistAndSeparator = RegExp(r'\s+and\s+', caseSensitive: false);
final _splitArtistCache = <(String, int?), List<String>>{};
const _maxSplitArtistCacheEntries = 512;

/// The artists an artist string credits, in order: "A, B", "A & B",
/// "A feat. B", "A x B" and several tag values each list two. Known group
/// names that hold a separator ([knownArtistNamesWithSeparators]) stay
/// whole. This is the one splitter for artist identity: Library artists,
/// artist pages, statistics and "Go to artist" all use it, while the string
/// itself is still what a song shows.
List<String> splitArtistNames(String rawArtists, {int? creditedArtistCount}) {
  final raw = rawArtists.trim();
  if (raw.isEmpty) return const [];
  final cacheKey = (raw, creditedArtistCount);
  final cached = _splitArtistCache[cacheKey];
  if (cached != null) return cached;

  final credits = _artistCredits(raw);
  // Prefer the credit boundaries confirmed by the provider's artist IDs.
  final unsplit = _artistCreditNames(raw, credits, splitAmpersands: false);
  final names = unsplit.length == creditedArtistCount || !raw.contains('&')
      ? unsplit
      : _artistCreditNames(raw, credits, splitAmpersands: true);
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
  return splitArtistNames(rawArtists).firstOrNull ?? rawArtists.trim();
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
