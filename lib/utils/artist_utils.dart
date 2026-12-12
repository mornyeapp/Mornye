final RegExp _artistNameSplitPattern = RegExp(
  r'\s*[,;]\s*|\s+x\s+|\s+\b(?:feat(?:uring|ured|ure)?|ft|with)\.?(?=\s|$)\s*',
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

// Flat credits without IDs are ambiguous. Match complete names only, even
// inside a collaboration. Keep in sync with the Rust and Android writers.
const _ampersandGroups = {'above & beyond', 'simon & garfunkel'};
final _ampersand = RegExp(r'\s+&\s+');

Iterable<String> _splitAmpersands(String credit) sync* {
  final parts = credit.split(_ampersand);
  for (var i = 0; i < parts.length; i++) {
    if (i + 1 < parts.length) {
      final pair = '${parts[i]} & ${parts[i + 1]}';
      if (_ampersandGroups.contains(pair.toLowerCase())) {
        yield pair;
        i++;
        continue;
      }
    }
    yield parts[i];
  }
}

final RegExp _metadataKeyPunctuation = RegExp(r'[^A-Z0-9]');
final RegExp _artistAndSeparator = RegExp(r'\s+and\s+', caseSensitive: false);
final _splitArtistCache = <(String, int?), List<String>>{};
const _maxSplitArtistCacheEntries = 512;

List<String> splitArtistNames(String rawArtists, {int? creditedArtistCount}) {
  final raw = rawArtists.trim();
  if (raw.isEmpty) return const [];
  final cacheKey = (raw, creditedArtistCount);
  final cached = _splitArtistCache[cacheKey];
  if (cached != null) return cached;

  final credits = raw
      .split(_artistNameSplitPattern)
      .map((part) => part.trim())
      .where((part) => part.isNotEmpty)
      .toList(growable: false);
  // Prefer the credit boundaries confirmed by the provider's artist IDs.
  final names = credits.length == creditedArtistCount || !raw.contains('&')
      ? credits
      : credits.expand(_splitAmpersands).toList(growable: false);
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
