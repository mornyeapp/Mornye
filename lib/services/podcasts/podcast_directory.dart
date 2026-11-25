import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:mornye/services/podcasts/podcast_models.dart';
import 'package:mornye/utils/ttl_cache.dart';

/// The public podcast search index the directory reads.
const _directoryHost = 'itunes.apple.com';

/// One show the directory knows.
@immutable
class PodcastSearchResult {
  const PodcastSearchResult({
    required this.title,
    required this.author,
    required this.feedUrl,
    this.imageUrl,
    this.genre,
    this.episodeCount,
  });

  final String title;
  final String author;
  final String feedUrl;
  final String? imageUrl;
  final String? genre;
  final int? episodeCount;

  /// The id this show gets when followed.
  String get showId => podcastShowId(feedUrl);
}

enum PodcastDirectoryError { network, timeout, httpStatus, badAnswer }

class PodcastDirectoryException implements Exception {
  const PodcastDirectoryException(this.kind, {this.status});

  final PodcastDirectoryError kind;
  final int? status;

  @override
  String toString() =>
      'PodcastDirectoryException(${kind.name}'
      '${status == null ? '' : ', $status'})';
}

/// Finds shows by name and lists the top shows of a country.
class PodcastDirectory {
  PodcastDirectory({http.Client? client}) : _client = client ?? http.Client();

  static final instance = PodcastDirectory();

  final http.Client _client;
  final _searches = TtlCache<List<PodcastSearchResult>>(
    const Duration(minutes: 30),
    maxEntries: 50,
  );
  final _charts = TtlCache<List<PodcastSearchResult>>(
    const Duration(hours: 6),
    maxEntries: 20,
  );

  /// Shows matching [term] in the store of [country] (two letters).
  Future<List<PodcastSearchResult>> search(
    String term, {
    String country = 'us',
    int limit = 30,
  }) async {
    final query = term.trim();
    if (query.isEmpty) return const [];
    final key = '${country.toLowerCase()}|$limit|${query.toLowerCase()}';
    final cached = _searches.get(key);
    if (cached != null) return cached;
    final data = await _getJson(
      Uri.https(_directoryHost, '/search', {
        'media': 'podcast',
        'entity': 'podcast',
        'term': query,
        'limit': '${limit.clamp(1, 200)}',
        'country': country.toLowerCase(),
      }),
    );
    final results = _results(data);
    _searches.set(key, results);
    return results;
  }

  /// The top shows of [country], best first, optionally of one genre id.
  Future<List<PodcastSearchResult>> topChart({
    String country = 'us',
    int limit = 50,
    String? genreId,
  }) async {
    final code = country.toLowerCase();
    final count = limit.clamp(1, 200);
    final key = '$code|$count|${genreId ?? ''}';
    final cached = _charts.get(key);
    if (cached != null) return cached;
    final genre = genreId == null ? '' : '/genre=$genreId';
    final chart = await _getJson(
      Uri.https(
        _directoryHost,
        '/$code/rss/toppodcasts/limit=$count$genre/json',
      ),
    );
    final ids = _chartIds(chart);
    if (ids.isEmpty) return const [];
    final found = await _getJson(
      Uri.https(_directoryHost, '/lookup', {
        'id': ids.join(','),
        'entity': 'podcast',
        'country': code,
      }),
    );
    final byId = <String, PodcastSearchResult>{};
    final rows = found is Map ? found['results'] : null;
    for (final row in rows is List ? rows : const []) {
      if (row is! Map) continue;
      final result = _result(row);
      final id = row['collectionId'] ?? row['trackId'];
      if (result != null && id != null) byId['$id'] = result;
    }
    final results = List<PodcastSearchResult>.unmodifiable([
      for (final id in ids) ?byId[id],
    ]);
    _charts.set(key, results);
    return results;
  }

  /// The show ids of a chart answer. A one-entry chart gives an object
  /// where a longer one gives a list.
  static List<String> _chartIds(Object? data) {
    final feed = data is Map ? data['feed'] : null;
    final raw = feed is Map ? feed['entry'] : null;
    final entries = raw is List
        ? raw
        : (raw is Map ? [raw] : const <Object?>[]);
    final ids = <String>[];
    for (final entry in entries) {
      if (entry is! Map) continue;
      final id = entry['id'];
      final attributes = id is Map ? id['attributes'] : null;
      final value = attributes is Map ? attributes['im:id'] : null;
      if (value != null && '$value'.isNotEmpty) ids.add('$value');
    }
    return ids;
  }

  static List<PodcastSearchResult> _results(Object? data) {
    final rows = data is Map ? data['results'] : null;
    if (rows is! List) {
      throw const PodcastDirectoryException(PodcastDirectoryError.badAnswer);
    }
    return List.unmodifiable([
      for (final row in rows)
        if (row is Map) ?_result(row),
    ]);
  }

  static PodcastSearchResult? _result(Map<Object?, Object?> row) {
    final feedUrl = row['feedUrl'];
    if (feedUrl is! String || feedUrl.trim().isEmpty) return null;
    final uri = Uri.tryParse(feedUrl.trim());
    if (uri == null || !uri.hasScheme) return null;
    String? text(String key) {
      final value = row[key];
      return value is String && value.trim().isNotEmpty ? value.trim() : null;
    }

    return PodcastSearchResult(
      title: text('collectionName') ?? text('trackName') ?? '',
      author: text('artistName') ?? '',
      feedUrl: uri.toString(),
      imageUrl:
          text('artworkUrl600') ??
          text('artworkUrl100') ??
          text('artworkUrl60'),
      genre: text('primaryGenreName'),
      episodeCount: (row['trackCount'] as num?)?.toInt(),
    );
  }

  Future<Object?> _getJson(Uri url) async {
    final http.Response response;
    try {
      response = await _client
          .get(url, headers: const {'User-Agent': podcastUserAgent})
          .timeout(const Duration(seconds: 15));
    } on TimeoutException {
      throw const PodcastDirectoryException(PodcastDirectoryError.timeout);
    } on Exception {
      throw const PodcastDirectoryException(PodcastDirectoryError.network);
    }
    if (response.statusCode != 200) {
      throw PodcastDirectoryException(
        PodcastDirectoryError.httpStatus,
        status: response.statusCode,
      );
    }
    try {
      return jsonDecode(utf8.decode(response.bodyBytes, allowMalformed: true));
    } on FormatException {
      throw const PodcastDirectoryException(PodcastDirectoryError.badAnswer);
    }
  }
}
