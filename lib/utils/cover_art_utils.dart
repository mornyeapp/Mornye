import 'dart:io';
import 'dart:math' as math;

/// Whether the URL host [host] names this device (`localhost`, 127/8,
/// `::1`): a cover URL there ends with the process that serves it.
bool isLoopbackHost(String host) {
  final name = host.toLowerCase();
  return name == 'localhost' ||
      (InternetAddress.tryParse(name)?.isLoopback ?? false);
}

/// The short sides, in pixels, covers are asked for: rows and shelves, then
/// a phone's full width. A wider decode takes the address as it is.
const List<int> coverSides = [640, 1280];

/// An address whose last part starts with the picture's size, such as
/// `/3000x3000bb.jpg`. A long query may be signed and is left alone.
final RegExp _sizedCoverRegex = RegExp(
  r'^(https?://[^?#]*/)(\d{3,5})x(\d{3,5})'
  r'(?=[^\d/?#][^/?#]*(?:\?[^#]{0,40})?$)',
);

/// [url] for a picture of [side] pixels, or null when the address names no
/// size or one that is hardly larger.
String? sizedCoverUrl(String url, int side) {
  final match = _sizedCoverRegex.firstMatch(url);
  if (match == null) return null;
  final width = int.parse(match[2]!);
  final height = int.parse(match[3]!);
  final short = math.min(width, height);
  if (short * 4 < side * 5) return null;
  int scaled(int length) => (length * side / short).round();
  return '${match[1]}${scaled(width)}x${scaled(height)}'
      '${url.substring(match.end)}';
}

/// The cover cache's key for [url] decoded at [width] or [height] pixels.
/// The cache reads the size from it and downloads no larger picture. Null
/// stands for the address itself.
String? coverCacheKey(String url, {int? width, int? height}) {
  final extent = math.max(width ?? 0, height ?? 0);
  if (extent <= 0) return null;
  _noteCoverSize(url, (width, height));
  for (final side in coverSides) {
    if (extent > side) continue;
    return sizedCoverUrl(url, side) == null ? null : '$url#cover-$side';
  }
  return null;
}

/// The sizes the latest covers were decoded at, by address.
final _coverSizes = <String, Set<(int?, int?)>>{};
const _coverSizesKept = 400;

void _noteCoverSize(String url, (int?, int?) size) {
  final sizes = _coverSizes.remove(url) ?? {};
  if (_coverSizes.length >= _coverSizesKept) {
    _coverSizes.remove(_coverSizes.keys.first);
  }
  _coverSizes[url] = sizes..add(size);
}

/// The sizes, as width and height, [url] was lately asked for in. A page
/// opened from a card finds the card's picture in memory with them.
Iterable<(int?, int?)> lateCoverSizes(String url) =>
    _coverSizes[url] ?? const [];

/// The size [key] asks for, when [coverCacheKey] made it for [url].
int? coverSideOf(String url, String? key) {
  if (key == null || !key.startsWith('$url#cover-')) return null;
  return int.tryParse(key.substring(url.length + '#cover-'.length));
}

/// Deezer CDN cover size pattern: /WxH-q-p-o-n.jpg
final RegExp _deezerCoverSizeRegex = RegExp(
  r'/(\d+)x(\d+)-(\d+)-(\d+)-(\d+)-(\d+)\.jpg$',
);

/// Upgrades a Spotify/Deezer cover URL to a display-quality resolution.
/// Existing Deezer URLs at or above 1000px are preserved so provider
/// extensions can supply higher-resolution artwork without being downgraded.
/// Non-matching URLs pass through unchanged.
String? highResCoverUrl(String? url) {
  if (url == null) return null;
  if (url.contains('ab67616d00001e02')) {
    return url.replaceAll('ab67616d00001e02', 'ab67616d0000b273');
  }
  if (url.contains('cdn-images.dzcdn.net') &&
      _deezerCoverSizeRegex.hasMatch(url)) {
    return url.replaceAllMapped(_deezerCoverSizeRegex, (m) {
      final width = int.tryParse(m[1] ?? '') ?? 0;
      final height = int.tryParse(m[2] ?? '') ?? 0;
      if (width >= 1000 && height >= 1000) return m[0]!;
      return '/1000x1000-${m[3]}-${m[4]}-${m[5]}-${m[6]}.jpg';
    });
  }
  return url;
}
