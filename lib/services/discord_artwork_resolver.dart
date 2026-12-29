import 'dart:io';

import 'package:audio_service/audio_service.dart';
import 'package:flutter/foundation.dart' show setEquals;
import 'package:mornye/models/track.dart';
import 'package:mornye/services/history_database.dart';
import 'package:mornye/services/platform_bridge.dart';
import 'package:mornye/utils/artist_utils.dart' show splitArtistNames;

/// Discord fetches images itself. Local artwork must never be sent as an asset
/// key, and private/signed URLs must not be published as listening activity.
String? discordPublicArtwork(String? value) {
  final uri = Uri.tryParse(value?.trim() ?? '');
  if (uri == null ||
      uri.scheme != 'https' ||
      uri.host.isEmpty ||
      uri.userInfo.isNotEmpty ||
      uri.hasFragment ||
      uri.toString().length > 300) {
    return null;
  }
  final host = uri.host.toLowerCase();
  if (!host.contains('.') ||
      host.endsWith('.local') ||
      host.endsWith('.localhost') ||
      host.endsWith('.internal') ||
      InternetAddress.tryParse(host) != null) {
    return null;
  }
  // Image CDN transforms are public, unlike authentication/signature params.
  const transforms = {
    'w',
    'h',
    'width',
    'height',
    'size',
    'quality',
    'q',
    'format',
    'fm',
    'fit',
    'crop',
    'auto',
  };
  if (uri.queryParametersAll.entries.any(
    (entry) =>
        !transforms.contains(entry.key.toLowerCase()) ||
        entry.value.any(
          (value) => !RegExp(r'^[a-zA-Z0-9,._-]{1,40}$').hasMatch(value),
        ),
  )) {
    return null;
  }
  return uri.toString();
}

String _normalized(String? text) =>
    (text ?? '').trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ');

/// The credited artists, whichever separator a tag or a catalog writes.
Set<String> _artists(String? text) => {
  for (final name in splitArtistNames(text ?? '')) _normalized(name),
};

/// The cover of [item] among [candidates]: from its own album, else from
/// another release of the same recording, such as the single. A remix must
/// not borrow a cover merely because it ranked first in search, so title and
/// artists always have to match, and another album also needs the length.
String? discordMatchedArtwork(MediaItem item, Iterable<Track> candidates) {
  final album = _normalized(item.album);
  final length = item.duration?.inSeconds;
  String? otherRelease;
  for (final track in candidates) {
    if (_normalized(track.name) != _normalized(item.title) ||
        !setEquals(_artists(track.artistName), _artists(item.artist))) {
      continue;
    }
    final apart = length == null || track.duration <= 0
        ? null
        : (length - track.duration).abs();
    if (apart != null && apart > 5) continue;
    final cover = discordPublicArtwork(track.coverUrl);
    if (cover == null) continue;
    if (album.isEmpty || _normalized(track.albumName) == album) return cover;
    if (apart != null && apart <= 3) otherRelease ??= cover;
  }
  return otherRelease;
}

class DiscordArtworkResolver {
  DiscordArtworkResolver({
    Future<String?> Function(MediaItem)? historyCover,
    Future<List<String>> Function()? providers,
    Future<List<Track>> Function(String provider, String query)? search,
  }) : _historyCover = historyCover ?? _fromHistory,
       _providers = providers ?? PlatformBridge.getMetadataProviderPriority,
       _search = search ?? _searchCatalog;

  static const _lookupTime = Duration(seconds: 20);

  /// A provider that has not answered by then leaves time for the next.
  static const _providerTime = Duration(seconds: 6);

  final Future<String?> Function(MediaItem) _historyCover;
  final Future<List<String>> Function() _providers;
  final Future<List<Track>> Function(String provider, String query) _search;
  final _cache = <String, ({String? url, DateTime expires})>{};
  final _pending = <String, Future<String?>>{};

  Future<String?> resolve(MediaItem item) async {
    final direct = discordPublicArtwork(item.artUri?.toString());
    if (direct != null) return direct;
    final key = [
      item.id,
      item.title,
      item.artist,
      item.album,
      item.artUri,
      item.duration,
    ].join('\u0000');
    final cached = _cache[key];
    if (cached != null && cached.expires.isAfter(DateTime.now())) {
      return cached.url;
    }
    if (_pending[key] case final pending?) return pending;
    final deadline = DateTime.now().add(_lookupTime);
    final request = _lookup(
      item,
      deadline,
    ).timeout(_lookupTime, onTimeout: () => null);
    _pending[key] = request;
    try {
      final url = await request;
      _cache.remove(key);
      while (_cache.length >= 64) {
        _cache.remove(_cache.keys.first);
      }
      _cache[key] = (
        url: url,
        expires: DateTime.now().add(Duration(minutes: url == null ? 5 : 60)),
      );
      return url;
    } finally {
      _pending.remove(key);
    }
  }

  Future<String?> _lookup(MediaItem item, DateTime deadline) async {
    try {
      final saved = discordPublicArtwork(await _historyCover(item));
      if (saved != null) return saved;
    } catch (_) {
      /* Library access must not block presence. */
    }
    if (item.title.trim().isEmpty || (item.artist ?? '').trim().isEmpty) {
      return null;
    }
    // One provider at a time: the combined search goes on until it has filled
    // its list, long after the first provider named the right song.
    for (final provider in await _providers()) {
      if (!DateTime.now().isBefore(deadline)) break;
      try {
        final cover = discordMatchedArtwork(
          item,
          await _search(
            provider,
            '${item.title} ${item.artist}',
          ).timeout(_providerTime),
        );
        if (cover != null) return cover;
      } catch (_) {
        /* The next provider may know the song. */
      }
    }
    return null;
  }

  static Future<String?> _fromHistory(MediaItem item) async {
    final source = item.extras?['source'];
    final row = source is String && source.isNotEmpty
        ? await HistoryDatabase.instance.findByFilePath(source)
        : await HistoryDatabase.instance.getById(item.id);
    return row?['coverUrl'] as String?;
  }

  static Future<List<Track>> _searchCatalog(
    String provider,
    String query,
  ) async => [
    for (final row in await PlatformBridge.searchTracksWithMetadataProvider(
      provider,
      query,
      limit: 8,
    ))
      Track.fromBackendMap(row),
  ];
}
