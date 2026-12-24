import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:html/parser.dart' as html;
import 'package:mornye/services/podcasts/podcast_models.dart';
import 'package:xml/xml.dart';

enum PodcastFeedError {
  invalidUrl,

  /// No answer: offline, a refused connection or a TLS failure.
  network,
  timeout,

  /// The server answered with an error status, kept in [PodcastFeedException.status].
  httpStatus,
  tooLarge,

  /// The answer is not an RSS or Atom feed.
  notAFeed,

  /// A feed, but without one playable audio episode.
  noEpisodes,
}

class PodcastFeedException implements Exception {
  const PodcastFeedException(this.kind, {this.status, this.detail});

  final PodcastFeedError kind;
  final int? status;
  final String? detail;

  /// Whether the feed itself is at fault, not the connection to it.
  bool get isFeedProblem =>
      kind == PodcastFeedError.notAFeed || kind == PodcastFeedError.noEpisodes;

  @override
  String toString() =>
      'PodcastFeedException(${kind.name}'
      '${status == null ? '' : ', $status'}'
      '${detail == null ? '' : ', $detail'})';
}

/// Feeds above this size are parsed on a background isolate.
const _backgroundParseBytes = 128 * 1024;

/// Parses [bytes] fetched from [feedUrl] off the UI isolate when large.
/// [showId] keeps the ids of a followed show whose feed link changed.
Future<PodcastFeed> parsePodcastFeedAsync(
  Uint8List bytes,
  Uri feedUrl, {
  String? showId,
}) async {
  if (bytes.length < _backgroundParseBytes) {
    return parsePodcastFeed(bytes, feedUrl, showId: showId);
  }
  final outcome = await compute(_parseInIsolate, (
    bytes: bytes,
    feedUrl: feedUrl.toString(),
    showId: showId,
  ));
  if (outcome is PodcastFeedException) throw outcome;
  return outcome as PodcastFeed;
}

Object _parseInIsolate(
  ({Uint8List bytes, String feedUrl, String? showId}) input,
) {
  try {
    return parsePodcastFeed(
      input.bytes,
      Uri.parse(input.feedUrl),
      showId: input.showId,
    );
  } on PodcastFeedException catch (error) {
    return error;
  }
}

/// Reads an RSS 2.0 or Atom feed. Items without an audio enclosure are left
/// out; of items sharing a guid the first is kept.
PodcastFeed parsePodcastFeed(Uint8List bytes, Uri feedUrl, {String? showId}) {
  final document = _parseXml(decodeFeedText(bytes));
  if (document == null) {
    throw const PodcastFeedException(PodcastFeedError.notAFeed);
  }
  final root = document.rootElement;
  final id = showId ?? podcastShowId(feedUrl.toString());
  final name = root.name.local.toLowerCase();
  final PodcastFeed feed;
  if (name == 'rss' || name == 'rdf') {
    feed = _readRss(root, feedUrl, id);
  } else if (name == 'feed') {
    feed = _readAtom(root, feedUrl, id);
  } else {
    throw const PodcastFeedException(PodcastFeedError.notAFeed);
  }
  if (feed.episodes.isEmpty) {
    throw const PodcastFeedException(PodcastFeedError.noEpisodes);
  }
  return feed;
}

/// Feed text from [bytes]: UTF-8 unless the XML declaration names a
/// single-byte encoding. Bad bytes become replacement characters.
String decodeFeedText(Uint8List bytes) {
  var start = 0;
  if (bytes.length >= 3 &&
      bytes[0] == 0xEF &&
      bytes[1] == 0xBB &&
      bytes[2] == 0xBF) {
    start = 3;
  }
  final head = latin1.decode(
    bytes.sublist(
      start,
      bytes.length < start + 200 ? bytes.length : start + 200,
    ),
    allowInvalid: true,
  );
  final encoding = RegExp(
    r'''encoding\s*=\s*["']([^"']+)["']''',
  ).firstMatch(head)?.group(1)?.toLowerCase();
  final body = bytes.sublist(start);
  if (encoding != null &&
      (encoding.contains('8859-1') ||
          encoding.contains('latin1') ||
          encoding.contains('1252'))) {
    return latin1.decode(body, allowInvalid: true);
  }
  return utf8.decode(body, allowMalformed: true);
}

XmlDocument? _parseXml(String text) {
  final trimmed = text.trimLeft();
  if (!trimmed.startsWith('<')) return null;
  try {
    return XmlDocument.parse(trimmed);
  } on XmlException {
    // Real feeds often carry bare ampersands or control characters.
    try {
      return XmlDocument.parse(_repairXml(trimmed));
    } on XmlException {
      return null;
    }
  }
}

String _repairXml(String text) => text
    .replaceAll(
      RegExp(
        r'&(?!(?:[a-zA-Z][a-zA-Z0-9]{0,31}|#[0-9]{1,7}|#x[0-9a-fA-F]{1,6});)',
      ),
      '&amp;',
    )
    .replaceAll(RegExp('[\x00-\x08\x0B\x0C\x0E-\x1F]'), '');

/// The namespaces the parser reads, matched by URI or, when a feed forgets
/// to declare one, by its usual prefix.
enum _Ns { none, tags, content, podcast, chapters, atom, media, dc, other }

_Ns _nsOf(XmlElement element) {
  final uri = element.name.namespaceUri?.toLowerCase();
  if (uri != null && uri.isNotEmpty) {
    if (uri.contains('/dtds/podcast-1.0')) return _Ns.tags;
    if (uri.contains('purl.org/rss/1.0/modules/content')) return _Ns.content;
    if (uri.contains('w3.org/2005/atom')) return _Ns.atom;
    if (uri.contains('purl.org/dc/elements')) return _Ns.dc;
    if (uri.contains('purl.org/rss/1.0') ||
        uri.contains('w3.org/1999/02/22-rdf')) {
      return _Ns.none;
    }
  }
  return switch (element.name.prefix?.toLowerCase()) {
    null || '' => _Ns.none,
    'itunes' => _Ns.tags,
    'content' => _Ns.content,
    'podcast' => _Ns.podcast,
    'psc' => _Ns.chapters,
    'atom' => _Ns.atom,
    'media' => _Ns.media,
    'dc' => _Ns.dc,
    _ => _Ns.other,
  };
}

bool _is(XmlElement element, String local, [_Ns ns = _Ns.none]) =>
    element.name.local == local && _nsOf(element) == ns;

XmlElement? _child(XmlElement parent, String local, [_Ns ns = _Ns.none]) {
  for (final element in parent.childElements) {
    if (_is(element, local, ns)) return element;
  }
  return null;
}

Iterable<XmlElement> _children(
  XmlElement parent,
  String local, [
  _Ns ns = _Ns.none,
]) => parent.childElements.where((element) => _is(element, local, ns));

String? _text(XmlElement parent, String local, [_Ns ns = _Ns.none]) {
  final element = _child(parent, local, ns);
  if (element == null) return null;
  final text = element.innerText.trim();
  return text.isEmpty ? null : text;
}

/// Show notes: markup written as elements is kept as markup.
String? _html(XmlElement parent, String local, [_Ns ns = _Ns.none]) {
  final element = _child(parent, local, ns);
  if (element == null) return null;
  final text = element.childElements.isEmpty
      ? element.innerText.trim()
      : element.innerXml.trim();
  return text.isEmpty ? null : text;
}

String? _attr(XmlElement? element, String name) {
  if (element == null) return null;
  for (final attribute in element.attributes) {
    if (attribute.name.local.toLowerCase() == name.toLowerCase()) {
      final value = attribute.value.trim();
      return value.isEmpty ? null : value;
    }
  }
  return null;
}

String? _resolve(Uri base, String? value) {
  if (value == null) return null;
  final trimmed = value.trim();
  if (trimmed.isEmpty) return null;
  final uri = Uri.tryParse(trimmed);
  if (uri == null) return null;
  if (uri.hasScheme) return uri.toString();
  try {
    return base.resolveUri(uri).toString();
  } on FormatException {
    return null;
  }
}

bool _yes(String? value) {
  final text = value?.trim().toLowerCase();
  return text == 'yes' || text == 'true' || text == 'explicit';
}

int? _int(String? value) =>
    value == null ? null : int.tryParse(value.trim().split('.').first);

bool _serial(XmlElement show) =>
    _text(show, 'type', _Ns.tags)?.toLowerCase() == 'serial';

PodcastFeed _readRss(XmlElement root, Uri feedUrl, String showId) {
  final channel = _child(root, 'channel');
  if (channel == null) {
    throw const PodcastFeedException(PodcastFeedError.notAFeed);
  }
  final imageElement = _child(channel, 'image');
  final show = PodcastShow(
    id: showId,
    feedUrl: feedUrl.toString(),
    title: _text(channel, 'title') ?? '',
    author:
        _text(channel, 'author', _Ns.tags) ??
        _text(channel, 'managingEditor') ??
        _text(channel, 'creator', _Ns.dc) ??
        _text(
          _child(channel, 'owner', _Ns.tags) ?? channel,
          'name',
          _Ns.tags,
        ) ??
        '',
    description:
        _html(channel, 'description') ??
        _html(channel, 'summary', _Ns.tags) ??
        _html(channel, 'encoded', _Ns.content) ??
        '',
    imageUrl: _resolve(
      feedUrl,
      _attr(_child(channel, 'image', _Ns.tags), 'href') ??
          (imageElement == null ? null : _text(imageElement, 'url')) ??
          _attr(_child(channel, 'thumbnail', _Ns.media), 'url'),
    ),
    link: _resolve(feedUrl, _text(channel, 'link')),
    language: _text(channel, 'language'),
    categories: _rssCategories(channel),
    explicit: _yes(_text(channel, 'explicit', _Ns.tags)),
    serial: _serial(channel),
  );
  final newFeedUrl = _resolve(
    feedUrl,
    _text(channel, 'new-feed-url', _Ns.tags),
  );
  var items = _children(channel, 'item');
  // RSS 1.0 keeps its items beside the channel.
  if (items.isEmpty) items = _children(root, 'item');
  final episodes = <PodcastEpisode>[];
  final seen = <String>{};
  for (final item in items) {
    final episode = _readRssItem(item, feedUrl, show);
    if (episode != null && seen.add(episode.id)) episodes.add(episode);
  }
  return PodcastFeed(
    show: show,
    episodes: _newestFirst(episodes),
    newFeedUrl: newFeedUrl == show.feedUrl ? null : newFeedUrl,
  );
}

List<String> _rssCategories(XmlElement channel) {
  final categories = <String>[];
  void add(String? value) {
    final text = value?.trim();
    if (text != null && text.isNotEmpty && !categories.contains(text)) {
      categories.add(text);
    }
  }

  void visit(XmlElement element) {
    add(_attr(element, 'text'));
    for (final child in _children(element, 'category', _Ns.tags)) {
      visit(child);
    }
  }

  for (final category in _children(channel, 'category', _Ns.tags)) {
    visit(category);
  }
  if (categories.isEmpty) {
    for (final category in _children(channel, 'category')) {
      add(category.innerText);
    }
  }
  return categories;
}

PodcastEpisode? _readRssItem(XmlElement item, Uri feedUrl, PodcastShow show) {
  String? audioUrl;
  String? mimeType;
  int? size;
  for (final enclosure in _children(item, 'enclosure')) {
    final url = _resolve(feedUrl, _attr(enclosure, 'url'));
    final type = _attr(enclosure, 'type');
    if (url != null && isPodcastAudio(type, url)) {
      audioUrl = url;
      mimeType = type?.toLowerCase();
      size = _int(_attr(enclosure, 'length'));
      break;
    }
  }
  if (audioUrl == null) {
    // Some feeds only carry a media content element.
    for (final content in item.findAllElements('content')) {
      if (_nsOf(content) != _Ns.media) continue;
      final url = _resolve(feedUrl, _attr(content, 'url'));
      final type = _attr(content, 'type');
      if (url != null && isPodcastAudio(type, url)) {
        audioUrl = url;
        mimeType = type?.toLowerCase();
        size = _int(_attr(content, 'fileSize'));
        break;
      }
    }
  }
  if (audioUrl == null) return null;
  final guid = _text(item, 'guid') ?? audioUrl;
  final chapters = _child(item, 'chapters', _Ns.podcast);
  return PodcastEpisode(
    id: podcastEpisodeId(show.id, guid),
    showId: show.id,
    guid: guid,
    title:
        _text(item, 'title') ??
        _text(item, 'title', _Ns.tags) ??
        _text(item, 'pubDate') ??
        '',
    description:
        _html(item, 'encoded', _Ns.content) ??
        _html(item, 'summary', _Ns.tags) ??
        _html(item, 'description') ??
        '',
    published: parseFeedDate(
      _text(item, 'pubDate') ??
          _text(item, 'date', _Ns.dc) ??
          _text(item, 'published', _Ns.atom),
    ),
    duration: parseFeedDuration(_text(item, 'duration', _Ns.tags)),
    audioUrl: audioUrl,
    mimeType: mimeType,
    sizeBytes: size != null && size > 0 ? size : null,
    imageUrl: _resolve(
      feedUrl,
      _attr(_child(item, 'image', _Ns.tags), 'href') ??
          _attr(_child(item, 'thumbnail', _Ns.media), 'url'),
    ),
    season: _int(_text(item, 'season', _Ns.tags)),
    number: _int(_text(item, 'episode', _Ns.tags)),
    type: PodcastEpisodeType.parse(_text(item, 'episodeType', _Ns.tags)),
    explicit: _yes(_text(item, 'explicit', _Ns.tags)) || show.explicit,
    chaptersUrl: _resolve(feedUrl, _attr(chapters, 'url')),
    transcripts: {
      for (final tag in _children(item, 'transcript', _Ns.podcast))
        if (_resolve(feedUrl, _attr(tag, 'url')) case final url?)
          if (url.startsWith('https://') || url.startsWith('http://'))
            url: _attr(tag, 'type')?.toLowerCase() ?? '',
    },
    inlineChapters: _inlineChapters(item, feedUrl),
    link: _resolve(feedUrl, _text(item, 'link')),
  );
}

List<PodcastInlineChapter> _inlineChapters(XmlElement item, Uri feedUrl) {
  final list = _child(item, 'chapters', _Ns.chapters);
  if (list == null) return const [];
  final chapters = <PodcastInlineChapter>[];
  for (final chapter in _children(list, 'chapter', _Ns.chapters)) {
    final start = parseFeedDuration(_attr(chapter, 'start'), allowZero: true);
    if (start == null) continue;
    chapters.add(
      PodcastInlineChapter(
        start: start,
        title: _attr(chapter, 'title') ?? '',
        link: _resolve(feedUrl, _attr(chapter, 'href')),
        imageUrl: _resolve(feedUrl, _attr(chapter, 'image')),
      ),
    );
  }
  chapters.sort((a, b) => a.start.compareTo(b.start));
  return chapters;
}

PodcastFeed _readAtom(XmlElement feed, Uri feedUrl, String showId) {
  String? linkOf(XmlElement parent, String rel) {
    for (final link in _children(parent, 'link', _nsOf(parent))) {
      if ((_attr(link, 'rel') ?? 'alternate') == rel) {
        return _resolve(feedUrl, _attr(link, 'href'));
      }
    }
    return null;
  }

  final ns = _nsOf(feed);
  final authorElement = _child(feed, 'author', ns);
  final show = PodcastShow(
    id: showId,
    feedUrl: feedUrl.toString(),
    title: _text(feed, 'title', ns) ?? '',
    author:
        (authorElement == null ? null : _text(authorElement, 'name', ns)) ??
        _text(feed, 'author', _Ns.tags) ??
        '',
    description:
        _text(feed, 'subtitle', ns) ?? _text(feed, 'summary', _Ns.tags) ?? '',
    imageUrl: _resolve(
      feedUrl,
      _attr(_child(feed, 'image', _Ns.tags), 'href') ??
          _text(feed, 'logo', ns) ??
          _text(feed, 'icon', ns),
    ),
    link: linkOf(feed, 'alternate'),
    language: _attr(feed, 'lang'),
    categories: [
      for (final category in _children(feed, 'category', ns))
        ?(_attr(category, 'label') ?? _attr(category, 'term')),
    ],
    explicit: _yes(_text(feed, 'explicit', _Ns.tags)),
    serial: _serial(feed),
  );
  final episodes = <PodcastEpisode>[];
  final seen = <String>{};
  for (final entry in _children(feed, 'entry', ns)) {
    String? audioUrl;
    String? mimeType;
    int? size;
    for (final link in _children(entry, 'link', ns)) {
      if (_attr(link, 'rel') != 'enclosure') continue;
      final url = _resolve(feedUrl, _attr(link, 'href'));
      final type = _attr(link, 'type');
      if (url != null && isPodcastAudio(type, url)) {
        audioUrl = url;
        mimeType = type?.toLowerCase();
        size = _int(_attr(link, 'length'));
        break;
      }
    }
    if (audioUrl == null) continue;
    final guid = _text(entry, 'id', ns) ?? audioUrl;
    final episode = PodcastEpisode(
      id: podcastEpisodeId(showId, guid),
      showId: showId,
      guid: guid,
      title: _text(entry, 'title', ns) ?? '',
      description:
          _html(entry, 'content', ns) ??
          _html(entry, 'summary', _Ns.tags) ??
          _html(entry, 'summary', ns) ??
          '',
      published: parseFeedDate(
        _text(entry, 'published', ns) ?? _text(entry, 'updated', ns),
      ),
      duration: parseFeedDuration(_text(entry, 'duration', _Ns.tags)),
      audioUrl: audioUrl,
      mimeType: mimeType,
      sizeBytes: size != null && size > 0 ? size : null,
      imageUrl: _resolve(
        feedUrl,
        _attr(_child(entry, 'image', _Ns.tags), 'href'),
      ),
      explicit: _yes(_text(entry, 'explicit', _Ns.tags)) || show.explicit,
      link: linkOf(entry, 'alternate'),
    );
    if (seen.add(episode.id)) episodes.add(episode);
  }
  return PodcastFeed(show: show, episodes: _newestFirst(episodes));
}

/// Sorts by date, newest first; undated items keep their feed order after
/// the dated ones.
List<PodcastEpisode> _newestFirst(List<PodcastEpisode> episodes) {
  final indexed = [for (var i = 0; i < episodes.length; i++) (i, episodes[i])];
  indexed.sort((a, b) {
    final da = a.$2.published;
    final db = b.$2.published;
    if (da != null && db != null) {
      final order = db.compareTo(da);
      if (order != 0) return order;
    } else if (da != null) {
      return -1;
    } else if (db != null) {
      return 1;
    }
    return a.$1.compareTo(b.$1);
  });
  return List.unmodifiable([for (final entry in indexed) entry.$2]);
}

const podcastAudioExtensions = {
  'mp3',
  'm4a',
  'm4b',
  'aac',
  'ogg',
  'oga',
  'opus',
  'flac',
  'wav',
  'aif',
  'aiff',
  'mp2',
  'mpga',
  'mka',
  'wma',
};

/// The extension at the end of the path of [url], lower case, or null.
String? podcastUrlExtension(String url) {
  final path = Uri.tryParse(url)?.path ?? url;
  final slash = path.lastIndexOf('/');
  final name = path.substring(slash + 1);
  final dot = name.lastIndexOf('.');
  if (dot < 0 || dot == name.length - 1) return null;
  return name.substring(dot + 1).toLowerCase();
}

/// Whether an enclosure of [type] at [url] is audio: an audio type, or no
/// useful type and a URL that ends in an audio extension. Video is never.
bool isPodcastAudio(String? type, String url) {
  final mime = type?.trim().toLowerCase() ?? '';
  if (mime.startsWith('audio/')) return true;
  final untyped =
      mime.isEmpty ||
      mime == 'application/octet-stream' ||
      mime == 'binary/octet-stream';
  return untyped && podcastAudioExtensions.contains(podcastUrlExtension(url));
}

const _months = {
  'jan': 1,
  'feb': 2,
  'mar': 3,
  'apr': 4,
  'may': 5,
  'jun': 6,
  'jul': 7,
  'aug': 8,
  'sep': 9,
  'oct': 10,
  'nov': 11,
  'dec': 12,
};

/// Offsets in minutes of the zone names feeds use.
const _zones = {
  'ut': 0,
  'utc': 0,
  'gmt': 0,
  'z': 0,
  'est': -300,
  'edt': -240,
  'cst': -360,
  'cdt': -300,
  'mst': -420,
  'mdt': -360,
  'pst': -480,
  'pdt': -420,
  'akst': -540,
  'akdt': -480,
  'hst': -600,
  'ast': -240,
  'adt': -180,
  'nst': -210,
  'ndt': -150,
  'bst': 60,
  'ist': 330,
  'wet': 0,
  'west': 60,
  'cet': 60,
  'cest': 120,
  'met': 60,
  'mest': 120,
  'eet': 120,
  'eest': 180,
  'msk': 180,
  'jst': 540,
  'kst': 540,
  'hkt': 480,
  'sgt': 480,
  'awst': 480,
  'acst': 570,
  'acdt': 630,
  'aest': 600,
  'aedt': 660,
  'nzst': 720,
  'nzdt': 780,
};

final _rfc822 = RegExp(
  r'^(?:[a-z]+\.?,?\s*)?(\d{1,2})[\s-]+([a-z]+)\.?[\s-]+(\d{2,4})'
  r'(?:[\sT]+(\d{1,2}):(\d{1,2})(?::(\d{1,2})(?:\.\d+)?)?)?'
  r'\s*([+-]\d{1,2}:?\d{2}|[a-z]{1,5})?',
  caseSensitive: false,
);

/// A feed date in RFC 822 / 2822 form, with numeric or named zones, or in
/// ISO 8601. Returns UTC, or null when it cannot be read.
DateTime? parseFeedDate(String? value) {
  final text = value?.trim();
  if (text == null || text.isEmpty) return null;
  final iso = DateTime.tryParse(text);
  if (iso != null) {
    // A date without a zone is read as UTC, not as this device's time.
    return iso.isUtc
        ? iso
        : DateTime.utc(
            iso.year,
            iso.month,
            iso.day,
            iso.hour,
            iso.minute,
            iso.second,
            iso.millisecond,
          );
  }
  final match = _rfc822.firstMatch(text);
  if (match == null) return null;
  final day = int.parse(match.group(1)!);
  final month =
      _months[match.group(2)!.toLowerCase().padRight(3).substring(0, 3)];
  var year = int.parse(match.group(3)!);
  if (month == null || day < 1 || day > 31) return null;
  if (year < 100) year += year < 70 ? 2000 : 1900;
  final hour = int.tryParse(match.group(4) ?? '') ?? 0;
  final minute = int.tryParse(match.group(5) ?? '') ?? 0;
  final second = int.tryParse(match.group(6) ?? '') ?? 0;
  if (hour > 23 || minute > 59 || second > 60) return null;
  final zone = match.group(7);
  var offset = 0;
  if (zone != null) {
    if (zone.startsWith('+') || zone.startsWith('-')) {
      final digits = zone.substring(1).replaceAll(':', '');
      final hours = int.parse(digits.substring(0, digits.length - 2));
      final minutes = int.parse(digits.substring(digits.length - 2));
      offset = (hours * 60 + minutes) * (zone.startsWith('-') ? -1 : 1);
    } else {
      offset = _zones[zone.toLowerCase()] ?? 0;
    }
  }
  return DateTime.utc(
    year,
    month,
    day,
    hour,
    minute,
    second,
  ).subtract(Duration(minutes: offset));
}

/// A duration as `HH:MM:SS`, `MM:SS` or plain seconds, each with optional
/// fractions. Zero or unreadable gives null unless [allowZero].
Duration? parseFeedDuration(String? value, {bool allowZero = false}) {
  final text = value?.trim();
  if (text == null || text.isEmpty) return null;
  final parts = text.split(':');
  if (parts.length > 3) return null;
  var millis = 0.0;
  for (final part in parts) {
    final number = double.tryParse(part.trim().replaceAll(',', '.'));
    if (number == null || number < 0 || number.isNaN || number.isInfinite) {
      return null;
    }
    millis = millis * 60 + number * 1000;
  }
  final duration = Duration(milliseconds: millis.round());
  if (duration == Duration.zero && !allowZero) return null;
  return duration;
}

/// The feed links a web page names in its head, best first: RSS before
/// Atom. Relative links are resolved against [pageUrl].
List<Uri> discoverFeedLinks(String page, Uri pageUrl) {
  final document = html.parse(page);
  final rss = <Uri>[];
  final atom = <Uri>[];
  for (final link in document.querySelectorAll('link')) {
    final rel = (link.attributes['rel'] ?? '').toLowerCase().split(
      RegExp(r'\s+'),
    );
    if (!rel.contains('alternate')) continue;
    final type = (link.attributes['type'] ?? '').toLowerCase().trim();
    final href = _resolve(pageUrl, link.attributes['href']);
    final uri = href == null ? null : Uri.tryParse(href);
    if (uri == null || !uri.hasScheme) continue;
    if (type == 'application/rss+xml' || type == 'application/x-rss+xml') {
      rss.add(uri);
    } else if (type == 'application/atom+xml') {
      atom.add(uri);
    }
  }
  return [...rss, ...atom];
}

/// Whether [bytes] look like an HTML page rather than XML.
bool looksLikeHtml(Uint8List bytes) {
  final head = latin1
      .decode(bytes.length > 1024 ? bytes.sublist(0, 1024) : bytes)
      .trimLeft()
      .toLowerCase();
  return head.startsWith('<!doctype html') ||
      head.startsWith('<html') ||
      head.contains('<head');
}
