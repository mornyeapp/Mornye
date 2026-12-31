import 'package:flutter/foundation.dart';
import 'package:mornye/services/podcasts/podcast_feed_parser.dart';
import 'package:mornye/services/podcasts/podcast_models.dart';
import 'package:xml/xml.dart';

/// One show listed in an OPML file.
@immutable
class PodcastOpmlEntry {
  const PodcastOpmlEntry({required this.feedUrl, this.title = ''});

  final String feedUrl;
  final String title;
}

class PodcastOpmlException implements Exception {
  const PodcastOpmlException();

  @override
  String toString() => 'PodcastOpmlException: not an OPML file';
}

/// The feeds an OPML file lists, outlines nested at any depth, each feed
/// once. Attribute names are matched without regard to case.
List<PodcastOpmlEntry> parsePodcastOpml(Uint8List bytes) {
  var text = decodeFeedText(bytes).trimLeft();
  XmlDocument document;
  try {
    document = XmlDocument.parse(text);
  } on XmlException {
    text = text.replaceAll(
      RegExp(
        r'&(?!(?:[a-zA-Z][a-zA-Z0-9]{0,31}|#[0-9]{1,7}|#x[0-9a-fA-F]{1,6});)',
      ),
      '&amp;',
    );
    try {
      document = XmlDocument.parse(text);
    } on XmlException {
      throw const PodcastOpmlException();
    }
  }
  final entries = <PodcastOpmlEntry>[];
  final seen = <String>{};
  for (final outline in document.descendantElements) {
    if (outline.name.local.toLowerCase() != 'outline') continue;
    String? attribute(String name) {
      for (final attr in outline.attributes) {
        if (attr.name.local.toLowerCase() == name) {
          final value = attr.value.trim();
          return value.isEmpty ? null : value;
        }
      }
      return null;
    }

    final url = attribute('xmlurl');
    if (url == null) continue;
    final uri = Uri.tryParse(url);
    if (uri == null || !uri.hasScheme || uri.host.isEmpty) continue;
    if (!seen.add(url)) continue;
    entries.add(
      PodcastOpmlEntry(
        feedUrl: url,
        title: attribute('title') ?? attribute('text') ?? '',
      ),
    );
  }
  if (entries.isEmpty && document.rootElement.name.local != 'opml') {
    throw const PodcastOpmlException();
  }
  return entries;
}

/// An OPML 2.0 file listing [shows].
String buildPodcastOpml(
  List<PodcastShow> shows, {
  String title = 'Podcasts',
  DateTime? now,
}) {
  final builder = XmlNodeBuilder();
  builder.processing('xml', 'version="1.0" encoding="UTF-8"');
  builder.element(
    'opml',
    attributes: {'version': '2.0'},
    nest: () {
      builder.element(
        'head',
        nest: () {
          builder.element('title', nest: title);
          builder.element(
            'dateCreated',
            nest: _rfc822((now ?? DateTime.now()).toUtc()),
          );
        },
      );
      builder.element(
        'body',
        nest: () {
          for (final show in shows) {
            builder.element(
              'outline',
              attributes: {
                'type': 'rss',
                'text': show.title,
                'title': show.title,
                'xmlUrl': show.feedUrl,
                if (show.link != null) 'htmlUrl': show.link!,
              },
            );
          }
        },
      );
    },
  );
  return builder.buildDocument().toXmlString(pretty: true);
}

String _rfc822(DateTime utc) {
  const days = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
  const months = [
    'Jan',
    'Feb',
    'Mar',
    'Apr',
    'May',
    'Jun',
    'Jul',
    'Aug',
    'Sep',
    'Oct',
    'Nov',
    'Dec',
  ];
  String two(int value) => value.toString().padLeft(2, '0');
  return '${days[utc.weekday - 1]}, ${two(utc.day)} ${months[utc.month - 1]} '
      '${utc.year} ${two(utc.hour)}:${two(utc.minute)}:${two(utc.second)} GMT';
}
