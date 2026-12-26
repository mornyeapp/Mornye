import 'package:mornye/constants/music_services.dart';
import 'package:mornye/models/extension.dart';
import 'package:mornye/models/track.dart';

final _spotifyTrackIdPattern = RegExp(r'^[A-Za-z0-9]{22}$');
final _fixedCatalogOrigin = RegExp(r'^https?://[^/?#{}\s]+/');

/// A track's page on the streaming service its id came from.
class ServiceTrackLink {
  const ServiceTrackLink(this.service, this.id) : _page = null;

  const ServiceTrackLink._catalog(this.service, this.id, this._page);

  final String? _page;

  /// The source of the catalog entry, if known.
  final String service;

  /// The service's own track id, without a `service:` prefix.
  final String id;

  String? get serviceName => switch (service) {
    MusicServices.deezer => 'Deezer',
    MusicServices.tidal => 'Tidal',
    MusicServices.qobuz => 'Qobuz',
    MusicServices.spotify => 'Spotify',
    _ => null,
  };

  String get webUrl =>
      _page ??
      switch (service) {
        MusicServices.deezer => 'https://www.deezer.com/track/$id',
        _ when _legacyMusicDomains.contains(service) =>
          'https://music.$service.com/tracks/${Uri.encodeComponent(id)}',
        MusicServices.tidal => 'https://listen.tidal.com/track/$id',
        MusicServices.qobuz => 'https://play.qobuz.com/track/$id',
        _ => 'https://open.spotify.com/track/$id',
      };

  /// The service app's own link, tried before [webUrl].
  Uri get appUri => switch (service) {
    _ when _page != null || _legacyMusicDomains.contains(service) => Uri.parse(
      webUrl,
    ),
    MusicServices.deezer => Uri.parse('deezer://www.deezer.com/track/$id'),
    MusicServices.tidal => Uri.parse('tidal://track/$id'),
    MusicServices.qobuz => Uri.parse('qobuz://track/$id'),
    _ => Uri.parse('spotify:track:$id'),
  };
}

const _streamingServices = {
  MusicServices.spotify,
  MusicServices.deezer,
  MusicServices.tidal,
  MusicServices.qobuz,
  ..._legacyMusicDomains,
};

const _legacyMusicDomains = {
  // Only fixed legacy service keys may be used as catalog domain labels.
  // A newly installed extension must supply its own track page.
  MusicServices.amazon,
};

/// The service [value] names through a prefix, a service URL or a Spotify
/// id, or [fallbackService] when it names none.
String serviceForTrackId(String value, {required String fallbackService}) {
  final raw = value.trim();
  if (raw.isEmpty) return fallbackService;
  if (raw.startsWith('deezer:')) return MusicServices.deezer;
  if (raw.startsWith('tidal:')) return MusicServices.tidal;
  if (raw.startsWith('qobuz:')) return MusicServices.qobuz;
  if (raw.startsWith('spotify:')) return MusicServices.spotify;
  if (_spotifyTrackIdPattern.hasMatch(raw)) return MusicServices.spotify;

  final uri = Uri.tryParse(raw);
  if (uri != null) {
    final host = uri.host.toLowerCase();
    if (host.contains('spotify.com')) return MusicServices.spotify;
    if (host.contains('deezer.com')) return MusicServices.deezer;
    if (host.contains('tidal.com')) return MusicServices.tidal;
    if (host.contains('qobuz.com')) return MusicServices.qobuz;
  }
  return fallbackService;
}

/// [value] without its `service:` prefix or Spotify URL wrapping.
String displayServiceTrackId(String value) {
  final raw = value.trim();
  if (raw.isEmpty) return raw;

  if (raw.startsWith('deezer:')) return raw.substring('deezer:'.length);
  if (raw.startsWith('tidal:')) return raw.substring('tidal:'.length);
  if (raw.startsWith('qobuz:')) return raw.substring('qobuz:'.length);
  if (_spotifyTrackIdPattern.hasMatch(raw)) return raw;

  if (raw.startsWith('spotify:')) {
    final last = raw.split(':').last.trim();
    if (_spotifyTrackIdPattern.hasMatch(last)) return last;
    return raw;
  }

  final uri = Uri.tryParse(raw);
  if (uri != null &&
      uri.host.contains('spotify.com') &&
      uri.pathSegments.length >= 2 &&
      uri.pathSegments.first == 'track') {
    final candidate = uri.pathSegments[1].trim();
    if (_spotifyTrackIdPattern.hasMatch(candidate)) return candidate;
  }
  return raw;
}

/// Older saved tracks may have only an ID. Use the source's own manifest
/// when available, keeping the ID out of the URL's scheme and authority.
String? _pageFromTemplate(Track track, Iterable<Extension> extensions) {
  final source = track.source?.trim() ?? '';
  if (source.isEmpty) return null;
  final extension = extensions
      .where((item) => item.enabled && item.id == source)
      .firstOrNull;
  final templates = extension?.capabilities['shareUrlTemplates'];
  final page = templates is Map ? templates['track'] : null;
  if (page is! String ||
      !page.contains('{id}') ||
      !_fixedCatalogOrigin.hasMatch(page)) {
    return null;
  }
  final raw = track.id.trim();
  final id = raw.startsWith('$source:')
      ? raw.substring(source.length + 1)
      : raw;
  if (id.isEmpty || id == '.' || id == '..' || id.contains(RegExp(r'[:/\\]'))) {
    return null;
  }
  final url = page.replaceAll('{id}', Uri.encodeComponent(id));
  if (url.contains('{') || url.contains('}')) return null;
  return trackPageUrl(url);
}

/// Prefer the catalog's track page, including any region or track selector.
/// Older entries can still use a recognized service's fixed ID format.
ServiceTrackLink? serviceTrackLinkFor(
  Track track, {
  Iterable<Extension> extensions = const [],
}) {
  if (track.isCollection) return null;
  final source = track.source?.trim().toLowerCase() ?? '';
  final page =
      trackPageUrl(track.externalUrl) ?? _pageFromTemplate(track, extensions);
  if (page != null) {
    return ServiceTrackLink._catalog(source, track.id, page);
  }
  final fallback = _streamingServices.contains(source) ? source : '';
  final service = serviceForTrackId(track.id, fallbackService: fallback);
  if (service.isNotEmpty) {
    final id = displayServiceTrackId(track.id);
    if (id.isNotEmpty && !id.contains('/') && !id.contains(':')) {
      return ServiceTrackLink(service, id);
    }
  }
  final deezerId = track.deezerId?.trim() ?? '';
  if (RegExp(r'^\d+$').hasMatch(deezerId)) {
    return ServiceTrackLink(MusicServices.deezer, deezerId);
  }
  return null;
}

/// The catalog page of the artist [artistId] on its streaming service, or
/// null when the id does not say which service it belongs to (an
/// extension's own id).
String? serviceArtistUrlFor(String artistId) {
  final raw = artistId.trim();
  final service = serviceForTrackId(raw, fallbackService: '');
  if (service.isEmpty) return null;
  final uri = Uri.tryParse(raw);
  if (uri != null && uri.scheme.startsWith('http') && uri.host.isNotEmpty) {
    return uri.pathSegments.contains('artist') ? raw : null;
  }
  final id = displayServiceTrackId(raw);
  if (id.isEmpty || id.contains('/') || id.contains(':')) return null;
  return switch (service) {
    MusicServices.deezer => 'https://www.deezer.com/artist/$id',
    MusicServices.tidal => 'https://listen.tidal.com/artist/$id',
    MusicServices.qobuz => 'https://play.qobuz.com/artist/$id',
    MusicServices.spotify => 'https://open.spotify.com/artist/$id',
    _ => null,
  };
}
