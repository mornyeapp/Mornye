import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:mornye/constants/app_info.dart';

/// The user agent sent with feed, chapter and episode requests.
const podcastUserAgent = '${AppInfo.appName}/${AppInfo.version}';

/// The first 16 hex digits of the SHA-1 of [value], the hash every podcast
/// id is built from.
String podcastHash16(String value) =>
    sha1.convert(utf8.encode(value)).toString().substring(0, 16);

String podcastShowId(String feedUrl) => 'podcast:${podcastHash16(feedUrl)}';

/// The 16 hex digits of a show id, used in episode ids and folder names.
String podcastShowHash(String showId) =>
    showId.startsWith('podcast:') ? showId.substring(8) : podcastHash16(showId);

/// The id of the episode of [showId] known by [key]: its guid, or its audio
/// URL when the feed gives no guid.
String podcastEpisodeId(String showId, String key) =>
    'episode:${podcastShowHash(showId)}:${podcastHash16(key)}';

/// The 16 hex digits that tell an episode apart inside its show.
String podcastEpisodeHash(String episodeId) {
  final last = episodeId.lastIndexOf(':');
  return last < 0 ? podcastHash16(episodeId) : episodeId.substring(last + 1);
}

enum PodcastEpisodeType {
  full,
  trailer,
  bonus;

  static PodcastEpisodeType parse(Object? value) {
    final name = value is String ? value.trim().toLowerCase() : '';
    for (final type in values) {
      if (type.name == name) return type;
    }
    return full;
  }
}

/// A chapter written inside the feed item itself.
@immutable
class PodcastInlineChapter {
  const PodcastInlineChapter({
    required this.start,
    required this.title,
    this.link,
    this.imageUrl,
  });

  final Duration start;
  final String title;
  final String? link;
  final String? imageUrl;

  Map<String, Object?> toJson() => {
    'startMs': start.inMilliseconds,
    'title': title,
    if (link != null) 'link': link,
    if (imageUrl != null) 'imageUrl': imageUrl,
  };

  static PodcastInlineChapter? fromJson(Object? json) {
    if (json is! Map) return null;
    final start = (json['startMs'] as num?)?.toInt();
    if (start == null) return null;
    return PodcastInlineChapter(
      start: Duration(milliseconds: start),
      title: json['title'] as String? ?? '',
      link: json['link'] as String?,
      imageUrl: json['imageUrl'] as String?,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is PodcastInlineChapter &&
      other.start == start &&
      other.title == title &&
      other.link == link &&
      other.imageUrl == imageUrl;

  @override
  int get hashCode => Object.hash(start, title, link, imageUrl);
}

/// A show as its feed describes it. [subscribedAt] is null while the show
/// is only previewed.
@immutable
class PodcastShow {
  const PodcastShow({
    required this.id,
    required this.feedUrl,
    required this.title,
    this.author = '',
    this.description = '',
    this.imageUrl,
    this.link,
    this.language,
    this.categories = const [],
    this.explicit = false,
    this.serial = false,
    this.subscribedAt,
    this.lastRefreshed,
    this.etag,
    this.lastModified,
  });

  final String id;
  final String feedUrl;
  final String title;
  final String author;

  /// May hold HTML.
  final String description;
  final String? imageUrl;
  final String? link;
  final String? language;
  final List<String> categories;
  final bool explicit;

  /// The feed asks for its episodes to be heard in order.
  final bool serial;
  final DateTime? subscribedAt;
  final DateTime? lastRefreshed;

  /// Validators the server sent with the last full answer, sent back on the
  /// next refresh so an unchanged feed answers 304.
  final String? etag;
  final String? lastModified;

  bool get isFollowed => subscribedAt != null;

  PodcastShow copyWith({
    String? feedUrl,
    String? title,
    String? author,
    String? description,
    String? imageUrl,
    String? link,
    String? language,
    List<String>? categories,
    bool? explicit,
    DateTime? subscribedAt,
    DateTime? lastRefreshed,
    String? etag,
    String? lastModified,
    bool clearValidators = false,
  }) => PodcastShow(
    id: id,
    feedUrl: feedUrl ?? this.feedUrl,
    title: title ?? this.title,
    author: author ?? this.author,
    description: description ?? this.description,
    imageUrl: imageUrl ?? this.imageUrl,
    link: link ?? this.link,
    language: language ?? this.language,
    categories: categories ?? this.categories,
    explicit: explicit ?? this.explicit,
    serial: serial,
    subscribedAt: subscribedAt ?? this.subscribedAt,
    lastRefreshed: lastRefreshed ?? this.lastRefreshed,
    etag: clearValidators ? etag : etag ?? this.etag,
    lastModified: clearValidators
        ? lastModified
        : lastModified ?? this.lastModified,
  );

  /// This show without its follow date, as a preview of it.
  PodcastShow get unfollowed => PodcastShow(
    id: id,
    feedUrl: feedUrl,
    title: title,
    author: author,
    description: description,
    imageUrl: imageUrl,
    link: link,
    language: language,
    categories: categories,
    explicit: explicit,
    serial: serial,
    lastRefreshed: lastRefreshed,
    etag: etag,
    lastModified: lastModified,
  );

  Map<String, Object?> toJson() => {
    'id': id,
    'feedUrl': feedUrl,
    'title': title,
    if (author.isNotEmpty) 'author': author,
    if (description.isNotEmpty) 'description': description,
    if (imageUrl != null) 'imageUrl': imageUrl,
    if (link != null) 'link': link,
    if (language != null) 'language': language,
    if (categories.isNotEmpty) 'categories': categories,
    if (explicit) 'explicit': true,
    if (serial) 'serial': true,
    if (subscribedAt != null)
      'subscribedAt': subscribedAt!.toUtc().toIso8601String(),
    if (lastRefreshed != null)
      'lastRefreshed': lastRefreshed!.toUtc().toIso8601String(),
    if (etag != null) 'etag': etag,
    if (lastModified != null) 'lastModified': lastModified,
  };

  static PodcastShow? fromJson(Object? json) {
    if (json is! Map) return null;
    final id = json['id'];
    final feedUrl = json['feedUrl'];
    if (id is! String || id.isEmpty || feedUrl is! String || feedUrl.isEmpty) {
      return null;
    }
    return PodcastShow(
      id: id,
      feedUrl: feedUrl,
      title: json['title'] as String? ?? '',
      author: json['author'] as String? ?? '',
      description: json['description'] as String? ?? '',
      imageUrl: json['imageUrl'] as String?,
      link: json['link'] as String?,
      language: json['language'] as String?,
      categories: [
        for (final category in json['categories'] as List? ?? const [])
          if (category is String) category,
      ],
      explicit: json['explicit'] == true,
      serial: json['serial'] == true,
      subscribedAt: _date(json['subscribedAt']),
      lastRefreshed: _date(json['lastRefreshed']),
      etag: json['etag'] as String?,
      lastModified: json['lastModified'] as String?,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is PodcastShow &&
      jsonEncode(other.toJson()) == jsonEncode(toJson());

  @override
  int get hashCode => jsonEncode(toJson()).hashCode;
}

/// One episode as its feed item describes it.
@immutable
class PodcastEpisode {
  const PodcastEpisode({
    required this.id,
    required this.showId,
    required this.guid,
    required this.title,
    required this.audioUrl,
    this.description = '',
    this.published,
    this.duration,
    this.mimeType,
    this.sizeBytes,
    this.imageUrl,
    this.season,
    this.number,
    this.type = PodcastEpisodeType.full,
    this.explicit = false,
    this.chaptersUrl,
    this.transcripts = const {},
    this.inlineChapters = const [],
    this.link,
  });

  final String id;
  final String showId;

  /// The feed's guid, or the audio URL when the item has none.
  final String guid;
  final String title;

  /// HTML show notes.
  final String description;
  final DateTime? published;
  final Duration? duration;
  final String audioUrl;
  final String? mimeType;
  final int? sizeBytes;
  final String? imageUrl;
  final int? season;
  final int? number;
  final PodcastEpisodeType type;
  final bool explicit;

  /// The JSON chapters file the feed points to.
  final String? chaptersUrl;

  /// Public transcript URLs and their MIME types, in feed order.
  final Map<String, String> transcripts;
  final List<PodcastInlineChapter> inlineChapters;
  final String? link;

  Map<String, Object?> toJson() => {
    'id': id,
    'showId': showId,
    'guid': guid,
    'title': title,
    if (description.isNotEmpty) 'description': description,
    if (published != null) 'published': published!.toUtc().toIso8601String(),
    if (duration != null) 'durationMs': duration!.inMilliseconds,
    'audioUrl': audioUrl,
    if (mimeType != null) 'mimeType': mimeType,
    if (sizeBytes != null) 'sizeBytes': sizeBytes,
    if (imageUrl != null) 'imageUrl': imageUrl,
    if (season != null) 'season': season,
    if (number != null) 'number': number,
    if (type != PodcastEpisodeType.full) 'type': type.name,
    if (explicit) 'explicit': true,
    if (chaptersUrl != null) 'chaptersUrl': chaptersUrl,
    if (transcripts.isNotEmpty) 'transcripts': transcripts,
    if (inlineChapters.isNotEmpty)
      'inlineChapters': [for (final c in inlineChapters) c.toJson()],
    if (link != null) 'link': link,
  };

  static PodcastEpisode? fromJson(Object? json) {
    if (json is! Map) return null;
    final id = json['id'];
    final showId = json['showId'];
    final audioUrl = json['audioUrl'];
    if (id is! String ||
        id.isEmpty ||
        showId is! String ||
        audioUrl is! String ||
        audioUrl.isEmpty) {
      return null;
    }
    final durationMs = (json['durationMs'] as num?)?.toInt();
    return PodcastEpisode(
      id: id,
      showId: showId,
      guid: json['guid'] as String? ?? audioUrl,
      title: json['title'] as String? ?? '',
      description: json['description'] as String? ?? '',
      published: _date(json['published']),
      duration: durationMs == null ? null : Duration(milliseconds: durationMs),
      audioUrl: audioUrl,
      mimeType: json['mimeType'] as String?,
      sizeBytes: (json['sizeBytes'] as num?)?.toInt(),
      imageUrl: json['imageUrl'] as String?,
      season: (json['season'] as num?)?.toInt(),
      number: (json['number'] as num?)?.toInt(),
      type: PodcastEpisodeType.parse(json['type']),
      explicit: json['explicit'] == true,
      chaptersUrl: json['chaptersUrl'] as String?,
      transcripts: {
        if (json['transcripts'] case final Map<Object?, Object?> entries)
          for (final entry in entries.entries)
            if (entry.key is String && entry.value is String)
              entry.key as String: entry.value as String,
      },
      inlineChapters: [
        for (final chapter in json['inlineChapters'] as List? ?? const [])
          ?PodcastInlineChapter.fromJson(chapter),
      ],
      link: json['link'] as String?,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is PodcastEpisode &&
      jsonEncode(other.toJson()) == jsonEncode(toJson());

  @override
  int get hashCode => jsonEncode(toJson()).hashCode;
}

/// A parsed feed: the show and its audio episodes, newest first.
@immutable
class PodcastFeed {
  const PodcastFeed({
    required this.show,
    required this.episodes,
    this.newFeedUrl,
    this.linkedEpisode,
  });

  final PodcastShow show;
  final List<PodcastEpisode> episodes;

  /// Where the feed says it has moved to, if it says so.
  final String? newFeedUrl;

  /// Only set on the preview opened from a particular episode link.
  final PodcastEpisode? linkedEpisode;

  /// Keep the full feed for Follow and leave the cached show preview alone.
  /// A directory can report a local calendar day while RSS includes a zone.
  PodcastFeed? forEpisode(String title, {DateTime? published}) {
    final spaces = RegExp(r'\s+');
    String normalize(String value) =>
        value.trim().toLowerCase().replaceAll(spaces, ' ');
    final requested = normalize(title);
    if (requested.isEmpty) return null;
    final matches = episodes
        .where((e) => normalize(e.title) == requested)
        .toList();
    DateTime day(DateTime d) => DateTime.utc(d.year, d.month, d.day);
    PodcastEpisode? selected;
    if (published == null) {
      selected = matches.singleOrNull;
    } else {
      final date = day(published);
      final sameDay = matches.where(
        (e) => e.published != null && day(e.published!.toUtc()) == date,
      );
      selected = sameDay.singleOrNull;
      if (selected == null) {
        final only = matches.singleOrNull;
        final time = only?.published?.toUtc();
        if (time == null || day(time).difference(date).inDays.abs() <= 1) {
          selected = only;
        }
      }
    }
    if (selected == null) return null;
    return PodcastFeed(
      show: show,
      episodes: episodes,
      newFeedUrl: newFeedUrl,
      linkedEpisode: selected,
    );
  }
}

DateTime? _date(Object? value) =>
    value is String ? DateTime.tryParse(value) : null;
