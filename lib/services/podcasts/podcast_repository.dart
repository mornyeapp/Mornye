import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:mornye/services/media_kind.dart';
import 'package:mornye/services/media_progress.dart';
import 'package:mornye/services/podcasts/podcast_database.dart';
import 'package:mornye/services/podcasts/podcast_downloads.dart';
import 'package:mornye/services/podcasts/podcast_feed_parser.dart';
import 'package:mornye/services/podcasts/podcast_models.dart';
import 'package:mornye/utils/ttl_cache.dart';

class PodcastResponse {
  const PodcastResponse({
    required this.status,
    required this.headers,
    required this.body,
    required this.finalUrl,
    this.movedPermanently = false,
  });

  final int status;

  /// Header names in lower case.
  final Map<String, String> headers;
  final Uint8List body;

  /// Where the answer came from after redirects.
  final Uri finalUrl;

  /// Whether every redirect on the way to [finalUrl] was permanent (301 or
  /// 308), so the stored feed link should follow it.
  final bool movedPermanently;
}

typedef PodcastFetch =
    Future<PodcastResponse> Function(Uri url, {Map<String, String> headers});

const podcastMaxResponseBytes = 16 << 20;

/// The default [PodcastFetch]: `package:http` with a 20 second timeout and a
/// 16 MiB cap. It follows up to five redirects itself, to tell permanent
/// ones apart.
PodcastFetch httpPodcastFetch([http.Client? client]) {
  final shared = client ?? http.Client();
  return (url, {headers = const {}}) async {
    final deadline = DateTime.now().add(const Duration(seconds: 20));
    Duration left() {
      final remaining = deadline.difference(DateTime.now());
      if (remaining <= Duration.zero) {
        throw const PodcastFeedException(PodcastFeedError.timeout);
      }
      return remaining;
    }

    var current = url;
    var permanent = true;
    var redirected = false;
    try {
      for (var hop = 0; hop <= 5; hop++) {
        final request = http.Request('GET', current)
          ..followRedirects = false
          ..headers.addAll({'User-Agent': podcastUserAgent, ...headers});
        final response = await shared.send(request).timeout(left());
        final location = response.headers['location'];
        if (response.isRedirect ||
            (_redirects(response.statusCode) && location != null)) {
          unawaited(response.stream.listen(null).cancel());
          if (location == null || hop == 5) break;
          redirected = true;
          if (response.statusCode != 301 && response.statusCode != 308) {
            permanent = false;
          }
          current = current.resolve(location);
          continue;
        }
        final body = await _readCapped(response.stream).timeout(left());
        return PodcastResponse(
          status: response.statusCode,
          headers: response.headers,
          body: body,
          finalUrl: current,
          movedPermanently: redirected && permanent,
        );
      }
      throw const PodcastFeedException(
        PodcastFeedError.network,
        detail: 'Too many redirects',
      );
    } on TimeoutException {
      throw const PodcastFeedException(PodcastFeedError.timeout);
    }
  };
}

bool _redirects(int status) =>
    status == 301 ||
    status == 302 ||
    status == 303 ||
    status == 307 ||
    status == 308;

Future<Uint8List> _readCapped(Stream<List<int>> stream) async {
  final builder = BytesBuilder(copy: false);
  await for (final chunk in stream) {
    builder.add(chunk);
    if (builder.length > podcastMaxResponseBytes) {
      throw const PodcastFeedException(PodcastFeedError.tooLarge);
    }
  }
  return builder.takeBytes();
}

/// Turns what people paste into a feed link: `feed:` and `pcast:` style
/// links become https, and a bare host gets https.
Uri normalizePodcastLink(String input) {
  var text = input.trim();
  if (text.isEmpty) {
    throw const PodcastFeedException(PodcastFeedError.invalidUrl);
  }
  final lower = text.toLowerCase();
  for (final scheme in const ['feed', 'pcast', 'itpc', 'podcast']) {
    if (lower.startsWith('$scheme://')) {
      text = 'https://${text.substring(scheme.length + 3)}';
      break;
    }
    if (lower.startsWith('$scheme:http')) {
      text = text.substring(scheme.length + 1);
      break;
    }
  }
  if (!text.contains('://')) text = 'https://$text';
  final uri = Uri.tryParse(text);
  if (uri == null ||
      (uri.scheme != 'http' && uri.scheme != 'https') ||
      uri.host.isEmpty) {
    throw const PodcastFeedException(PodcastFeedError.invalidUrl);
  }
  return uri;
}

@immutable
class PodcastNewEpisode {
  const PodcastNewEpisode(this.show, this.episode);

  final PodcastShow show;
  final PodcastEpisode episode;
}

/// What a refresh of every followed show found.
@immutable
class PodcastRefreshResult {
  const PodcastRefreshResult({
    this.newEpisodes = const [],
    this.failures = const {},
  });

  final List<PodcastNewEpisode> newEpisodes;

  /// Show id to what went wrong with its feed.
  final Map<String, PodcastFeedException> failures;
}

/// Follows shows by their feeds and keeps their episodes current.
class PodcastRepository {
  PodcastRepository({
    PodcastFetch? fetch,
    PodcastDatabase? database,
    PodcastDownloads? downloads,
    MediaProgressStore? progress,
    DateTime Function()? clock,
  }) : _fetch = fetch ?? httpPodcastFetch(),
       _database = database ?? PodcastDatabase.instance,
       _downloads = downloads ?? PodcastDownloads.instance,
       _progress = progress ?? MediaProgressStore.instance,
       _clock = clock ?? DateTime.now;

  final PodcastFetch _fetch;
  final PodcastDatabase _database;
  final PodcastDownloads _downloads;
  final MediaProgressStore _progress;
  final DateTime Function() _clock;

  /// Shows looked at but not followed live here, not in the database.
  final _previews = TtlCache<PodcastFeed>(
    const Duration(minutes: 30),
    maxEntries: 20,
  );
  final _previewsById = TtlCache<PodcastFeed>(
    const Duration(minutes: 30),
    maxEntries: 20,
  );

  PodcastDatabase get database => _database;

  /// Fetches and parses the feed [input] names without saving it. A web page
  /// that names a feed in its head is followed once.
  Future<PodcastFeed> preview(String input, {bool useCache = true}) async {
    final url = normalizePodcastLink(input);
    final key = url.toString();
    if (useCache) {
      final cached = _previews.get(key);
      if (cached != null) return cached;
    }
    final feed = await _fetchFeed(url, followPage: true);
    _previews.set(key, feed);
    _previews.set(feed.show.feedUrl, feed);
    _previewsById.set(feed.show.id, feed);
    return feed;
  }

  /// A show previewed lately, by its id.
  PodcastFeed? previewed(String showId) => _previewsById.get(showId);

  /// The episode [episodeId] of a followed or lately previewed show.
  Future<PodcastEpisode?> findEpisode(String episodeId) async {
    final stored = await _database.episode(episodeId);
    if (stored != null) return stored.episode;
    final hash = episodeId.split(':').length == 3
        ? episodeId.split(':')[1]
        : null;
    if (hash == null) return null;
    final feed = _previewsById.get('podcast:$hash');
    for (final episode in feed?.episodes ?? const <PodcastEpisode>[]) {
      if (episode.id == episodeId) return episode;
    }
    return null;
  }

  Future<PodcastFeed> _fetchFeed(Uri url, {required bool followPage}) async {
    final response = await _get(url);
    if (response.status != 200) {
      throw PodcastFeedException(
        PodcastFeedError.httpStatus,
        status: response.status,
      );
    }
    final feedUrl = response.movedPermanently ? response.finalUrl : url;
    try {
      return await parsePodcastFeedAsync(response.body, feedUrl);
    } on PodcastFeedException catch (error) {
      if (error.kind != PodcastFeedError.notAFeed ||
          !followPage ||
          !looksLikeHtml(response.body)) {
        rethrow;
      }
      final links = discoverFeedLinks(
        decodeFeedText(response.body),
        response.finalUrl,
      );
      if (links.isEmpty) rethrow;
      return _fetchFeed(links.first, followPage: false);
    }
  }

  /// One request, following raw 301/302/307/308 answers of a fetch that
  /// does not follow redirects itself.
  Future<PodcastResponse> _get(
    Uri url, {
    Map<String, String> headers = const {},
  }) async {
    var current = url;
    var permanent = true;
    var redirected = false;
    for (var hop = 0; hop <= 5; hop++) {
      final PodcastResponse response;
      try {
        response = await _fetch(current, headers: headers);
      } on PodcastFeedException {
        rethrow;
      } on TimeoutException {
        throw const PodcastFeedException(PodcastFeedError.timeout);
      } on Exception catch (error) {
        throw PodcastFeedException(
          PodcastFeedError.network,
          detail: error.runtimeType.toString(),
        );
      }
      final location = response.headers['location'];
      if (_redirects(response.status) && location != null && hop < 5) {
        redirected = true;
        if (response.status != 301 && response.status != 308) {
          permanent = false;
        }
        current = current.resolve(location);
        continue;
      }
      if (!redirected) return response;
      final followedMore = response.finalUrl != current;
      return PodcastResponse(
        status: response.status,
        headers: response.headers,
        body: response.body,
        finalUrl: response.finalUrl,
        movedPermanently:
            permanent && (!followedMore || response.movedPermanently),
      );
    }
    throw const PodcastFeedException(
      PodcastFeedError.network,
      detail: 'Too many redirects',
    );
  }

  /// The followed show whose feed is [feedUrl], by id or by stored link.
  Future<PodcastShow?> followedShowFor(String feedUrl) async {
    final byId = await _database.show(podcastShowId(feedUrl));
    if (byId != null) return byId;
    for (final show in await _database.shows()) {
      if (show.feedUrl == feedUrl) return show;
    }
    return null;
  }

  /// Follows the show [input] names. Following it again changes nothing.
  Future<PodcastShow> subscribe(String input) async {
    final url = normalizePodcastLink(input).toString();
    final known = await followedShowFor(url);
    if (known != null) return known;
    return subscribeFeed(await preview(input));
  }

  /// Follows a show already previewed. Its episodes are stored, none new.
  Future<PodcastShow> subscribeFeed(PodcastFeed feed) async {
    final known = await followedShowFor(feed.show.feedUrl);
    if (known != null) return known;
    final now = _clock();
    final show = feed.show.copyWith(subscribedAt: now, lastRefreshed: now);
    await _database.saveFeed(show, feed.episodes, markNew: false);
    return show;
  }

  /// Stops following [showId]: its episodes, downloads and progress go.
  Future<void> unsubscribe(String showId) async {
    await _downloads.removeShow(showId);
    await _database.deleteShow(showId);
    await _progress.removeCollection(showId);
  }

  /// Fetches [show]'s feed again with the validators of the last answer.
  /// An unchanged feed (304) only records the check time. Returns the
  /// episodes the feed added.
  Future<List<PodcastEpisode>> refresh(PodcastShow show) async {
    final url = Uri.parse(show.feedUrl);
    final response = await _get(
      url,
      headers: {
        if (show.etag != null) 'If-None-Match': show.etag!,
        if (show.lastModified != null) 'If-Modified-Since': show.lastModified!,
      },
    );
    final now = _clock();
    if (response.status == 304) {
      await _database.updateShow(show.copyWith(lastRefreshed: now));
      return const [];
    }
    if (response.status != 200) {
      throw PodcastFeedException(
        PodcastFeedError.httpStatus,
        status: response.status,
      );
    }
    var feedUrl = show.feedUrl;
    if (response.movedPermanently && response.finalUrl.toString() != feedUrl) {
      feedUrl = response.finalUrl.toString();
    }
    final feed = await parsePodcastFeedAsync(
      response.body,
      Uri.parse(feedUrl),
      showId: show.id,
    );
    if (feed.newFeedUrl case final moved?) feedUrl = moved;
    final parsed = feed.show;
    final updated = PodcastShow(
      id: show.id,
      feedUrl: feedUrl,
      title: parsed.title.isEmpty ? show.title : parsed.title,
      author: parsed.author,
      description: parsed.description,
      imageUrl: parsed.imageUrl ?? show.imageUrl,
      link: parsed.link,
      language: parsed.language,
      categories: parsed.categories,
      explicit: parsed.explicit,
      serial: parsed.serial,
      subscribedAt: show.subscribedAt ?? now,
      lastRefreshed: now,
      etag: response.headers['etag'],
      lastModified: response.headers['last-modified'],
    );
    // A show restored from a backup has no episodes yet: none of its
    // backlog is new.
    final hadEpisodes = (await _database.episodesOf(
      show.id,
      limit: 1,
    )).isNotEmpty;
    return _database.saveFeed(
      updated,
      feed.episodes,
      markNew: hadEpisodes,
      onlyFollowed: true,
    );
  }

  /// Refreshes every followed show, at most [parallel] feeds at a time.
  Future<PodcastRefreshResult> refreshAll({int parallel = 4}) async {
    final shows = await _database.shows();
    final found = <String, List<PodcastEpisode>>{};
    final failures = <String, PodcastFeedException>{};
    var next = 0;
    Future<void> worker() async {
      while (next < shows.length) {
        final show = shows[next++];
        try {
          found[show.id] = await refresh(show);
        } on PodcastFeedException catch (error) {
          failures[show.id] = error;
        } on Exception catch (error) {
          failures[show.id] = PodcastFeedException(
            PodcastFeedError.network,
            detail: error.runtimeType.toString(),
          );
        }
      }
    }

    await Future.wait([
      for (var i = 0; i < parallel && i < shows.length; i++) worker(),
    ]);
    final refreshed = {
      for (final show in await _database.shows()) show.id: show,
    };
    return PodcastRefreshResult(
      newEpisodes: [
        for (final show in shows)
          for (final episode in found[show.id] ?? const <PodcastEpisode>[])
            PodcastNewEpisode(refreshed[show.id] ?? show, episode),
      ],
      failures: failures,
    );
  }

  /// Clears the new marks of [showId], as when its page opens.
  Future<bool> markShowSeen(String showId) => _database.clearNewOfShow(showId);

  /// Clears the new mark of [episodeId], as when it starts playing.
  Future<bool> markEpisodeSeen(String episodeId) =>
      _database.clearNew(episodeId);

  /// Every followed show, how far each episode was played and the speed of
  /// each show, for the app's backup.
  Future<Map<String, Object?>> exportJson() async => {
    'version': 1,
    'shows': [for (final show in await _database.shows()) show.toJson()],
    ...await _progress.exportJson(MediaKind.episode),
  };

  /// Follows the shows of a backup made by [exportJson] that are not
  /// followed yet and puts back how far their episodes were played. The
  /// episodes arrive with the next refresh. Returns how many shows were
  /// added.
  Future<int> restoreFromBackup(Object? json) async {
    final Object? data = json is String ? jsonDecode(json) : json;
    if (data is! Map) return 0;
    await _progress.restoreFromBackup(MediaKind.episode, data);
    var added = 0;
    for (final entry in data['shows'] as List? ?? const []) {
      final show = PodcastShow.fromJson(entry);
      if (show == null || await _database.show(show.id) != null) continue;
      // Without validators the next refresh fetches the whole feed.
      await _database.putShow(
        show.copyWith(
          subscribedAt: show.subscribedAt ?? _clock(),
          clearValidators: true,
        ),
      );
      added++;
    }
    return added;
  }
}
