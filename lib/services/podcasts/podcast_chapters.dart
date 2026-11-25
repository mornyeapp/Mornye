import 'dart:convert';

import 'package:mornye/services/media_chapters.dart';
import 'package:mornye/services/media_kind.dart';
import 'package:mornye/services/podcasts/podcast_feed_parser.dart';
import 'package:mornye/services/podcasts/podcast_models.dart';
import 'package:mornye/services/podcasts/podcast_repository.dart';

/// Reads a JSON chapters file: `{"chapters": [{"startTime", "title", "img",
/// "url", "endTime", "toc"}]}`. Entries with `toc: false` are left out;
/// relative links resolve against [source].
List<MediaChapter> parsePodcastChaptersJson(String text, {Uri? source}) {
  final Object? data;
  try {
    data = jsonDecode(text);
  } on FormatException {
    return const [];
  }
  final entries = data is Map ? data['chapters'] : data;
  if (entries is! List) return const [];
  String? link(Object? value) {
    if (value is! String || value.trim().isEmpty) return null;
    final uri = Uri.tryParse(value.trim());
    if (uri == null) return null;
    if (uri.hasScheme || source == null) return uri.toString();
    return source.resolveUri(uri).toString();
  }

  final chapters = <MediaChapter>[];
  for (final entry in entries) {
    if (entry is! Map || entry['toc'] == false) continue;
    final start = _seconds(entry['startTime']);
    if (start == null) continue;
    final end = _seconds(entry['endTime']);
    chapters.add(
      MediaChapter(
        title: (entry['title'] as Object?)?.toString().trim() ?? '',
        start: start,
        end: end != null && end > start ? end : null,
        artUri: link(entry['img']),
        link: link(entry['url']),
      ),
    );
  }
  chapters.sort((a, b) => a.start.compareTo(b.start));
  return chapters;
}

Duration? _seconds(Object? value) {
  final seconds = switch (value) {
    final num number => number.toDouble(),
    final String text => double.tryParse(text.trim()),
    _ => null,
  };
  if (seconds == null || seconds.isNaN || seconds < 0) {
    return value is String ? parseFeedDuration(value, allowZero: true) : null;
  }
  return Duration(milliseconds: (seconds * 1000).round());
}

/// The inline chapters of [episode] as [MediaChapter]s.
List<MediaChapter> podcastInlineChapters(PodcastEpisode episode) => [
  for (final chapter in episode.inlineChapters)
    MediaChapter(
      title: chapter.title,
      start: chapter.start,
      artUri: chapter.imageUrl,
      link: chapter.link,
    ),
];

/// The chapters of [episode]: its chapters file when it names one and that
/// can be read, else its inline chapters.
Future<List<MediaChapter>> loadPodcastChapters(
  PodcastEpisode episode, {
  required PodcastFetch fetch,
}) async {
  final url = episode.chaptersUrl;
  if (url != null) {
    final uri = Uri.tryParse(url);
    if (uri != null && uri.hasScheme) {
      try {
        final response = await fetch(
          uri,
          headers: const {'Accept': 'application/json+chapters, */*'},
        );
        if (response.status == 200) {
          final chapters = parsePodcastChaptersJson(
            utf8.decode(response.body, allowMalformed: true),
            source: response.finalUrl,
          );
          if (chapters.isNotEmpty) return chapters;
        }
      } on Exception {
        // Fall back to the inline chapters.
      }
    }
  }
  return podcastInlineChapters(episode);
}

/// Lets the player read episode chapters: finds the episode by the queue
/// item id among followed and lately previewed shows.
void installPodcastChapters({
  PodcastRepository? repository,
  PodcastRepository Function()? resolveRepository,
  PodcastFetch? fetch,
  PodcastFetch Function()? resolveFetch,
  MediaChapters? chapters,
}) {
  assert(
    repository != null || resolveRepository != null,
    'Provide repository or resolveRepository',
  );
  PodcastFetch? cachedFetch = fetch;
  (chapters ?? MediaChapters.instance).register(MediaKind.episode, (
    media,
  ) async {
    final repo = repository ?? resolveRepository!();
    final episode = await repo.findEpisode(media.id);
    if (episode == null) return const [];
    final read = cachedFetch ??= resolveFetch?.call() ?? httpPodcastFetch();
    return loadPodcastChapters(episode, fetch: read);
  });
}
