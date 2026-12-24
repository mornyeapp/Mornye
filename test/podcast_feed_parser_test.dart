import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/services/podcasts/podcast_feed_parser.dart';
import 'package:mornye/services/podcasts/podcast_models.dart';

Uint8List _bytes(String text) => Uint8List.fromList(utf8.encode(text));

final _feedUrl = Uri.parse('https://example.com/feeds/show.xml');

const _wellFormed = '''<?xml version="1.0" encoding="UTF-8"?>
<rss version="2.0"
  xmlns:itunes="http://example.com/dtds/podcast-1.0.dtd"
  xmlns:content="http://purl.org/rss/1.0/modules/content/"
  xmlns:podcast="https://example.org/namespace/1.0"
  xmlns:psc="http://example.org/simple-chapters">
  <channel>
    <title>Example Show</title>
    <link>https://example.com/show</link>
    <language>en-us</language>
    <description><![CDATA[<p>A show about <b>examples</b>.</p>]]></description>
    <itunes:author>Example Host</itunes:author>
    <itunes:image href="https://example.com/art.jpg"/>
    <itunes:explicit>false</itunes:explicit>
    <itunes:category text="Technology">
      <itunes:category text="Software"/>
    </itunes:category>
    <item>
      <title>Episode Two</title>
      <guid isPermaLink="false">ep-2</guid>
      <pubDate>Tue, 24 Nov 2026 10:00:00 +0000</pubDate>
      <itunes:duration>01:02:03</itunes:duration>
      <itunes:season>1</itunes:season>
      <itunes:episode>2</itunes:episode>
      <itunes:episodeType>full</itunes:episodeType>
      <itunes:explicit>yes</itunes:explicit>
      <itunes:image href="https://example.com/ep2.jpg"/>
      <description>Plain summary</description>
      <itunes:summary>Tag summary</itunes:summary>
      <content:encoded><![CDATA[<p>Full notes</p>]]></content:encoded>
      <enclosure url="https://cdn.example.com/ep2.mp3" length="123456" type="audio/mpeg"/>
      <podcast:chapters url="https://example.com/ep2.json" type="application/json+chapters"/>
      <podcast:transcript url="two.vtt" type="text/vtt"/>
      <podcast:transcript url="/two.txt" type="text/plain"/>
      <podcast:transcript url="file:///two.txt" type="text/plain"/>
      <psc:chapters version="1.2">
        <psc:chapter start="00:00:00.000" title="Intro"/>
        <psc:chapter start="00:05:30.500" title="Main part" href="https://example.com/main"/>
      </psc:chapters>
      <link>https://example.com/show/2</link>
    </item>
    <item>
      <title>Episode One</title>
      <guid>ep-1</guid>
      <pubDate>Mon, 23 Nov 2026 10:00:00 GMT</pubDate>
      <itunes:duration>1800</itunes:duration>
      <itunes:episodeType>trailer</itunes:episodeType>
      <itunes:summary>Only a tag summary</itunes:summary>
      <enclosure url="https://cdn.example.com/ep1.m4a" length="0" type="audio/x-m4a"/>
    </item>
  </channel>
</rss>''';

const _messy = '''
<rss version="2.0" xmlns:itunes="http://example.com/dtds/podcast-1.0.dtd">
<channel>
<title>Messy & Show</title>
<image><url>/img/cover.png</url></image>
<item>
  <title>Odd date</title>
  <pubDate>Wed, 4 Nov 26 9:05 EST</pubDate>
  <itunes:duration>45:30</itunes:duration>
  <enclosure url="/audio/odd.mp3" type="audio/mpeg"/>
</item>
<item>
  <title>No guid, untyped</title>
  <pubDate>2026-11-01T08:00:00+02:00</pubDate>
  <itunes:duration>3600.5</itunes:duration>
  <enclosure url="https://cdn.example.com/untyped.MP3?token=1"/>
</item>
<item>
  <title>Video only</title>
  <guid>video-1</guid>
  <enclosure url="https://cdn.example.com/clip.mp4" type="video/mp4"/>
</item>
<item>
  <title>First copy</title>
  <guid>dup</guid>
  <pubDate>Sun, 01 Nov 2026 07:00:00 PDT</pubDate>
  <enclosure url="https://cdn.example.com/a.mp3" type="audio/mpeg"/>
</item>
<item>
  <title>Second copy</title>
  <guid>dup</guid>
  <pubDate>Sun, 01 Nov 2026 07:00:00 PDT</pubDate>
  <enclosure url="https://cdn.example.com/b.mp3" type="audio/mpeg"/>
</item>
<item>
  <title>Undated</title>
  <guid>undated</guid>
  <itunes:duration>bad</itunes:duration>
  <enclosure url="https://cdn.example.com/u.ogg" type="AUDIO/OGG"/>
</item>
</channel>
</rss>''';

const _atom = '''<?xml version="1.0" encoding="utf-8"?>
<feed xmlns="http://www.w3.org/2005/Atom">
  <title>Example Atom Show</title>
  <subtitle>Atom description</subtitle>
  <link rel="alternate" href="https://example.com/atom"/>
  <author><name>Atom Host</name></author>
  <logo>https://example.com/logo.png</logo>
  <entry>
    <title>Atom Episode</title>
    <id>urn:uuid:atom-1</id>
    <published>2026-11-20T12:00:00Z</published>
    <summary>Entry summary</summary>
    <link rel="alternate" href="https://example.com/atom/1"/>
    <link rel="enclosure" href="https://cdn.example.com/atom1.opus" type="audio/opus" length="999"/>
  </entry>
  <entry>
    <title>Atom Video</title>
    <id>urn:uuid:atom-2</id>
    <link rel="enclosure" href="https://cdn.example.com/atom2.mp4" type="video/mp4"/>
  </entry>
</feed>''';

void main() {
  group('RSS', () {
    late PodcastFeed feed;
    setUp(() => feed = parsePodcastFeed(_bytes(_wellFormed), _feedUrl));

    test('reads the show', () {
      final show = feed.show;
      expect(show.id, podcastShowId(_feedUrl.toString()));
      expect(show.id, matches(RegExp(r'^podcast:[0-9a-f]{16}$')));
      expect(show.title, 'Example Show');
      expect(show.author, 'Example Host');
      expect(show.description, '<p>A show about <b>examples</b>.</p>');
      expect(show.imageUrl, 'https://example.com/art.jpg');
      expect(show.link, 'https://example.com/show');
      expect(show.language, 'en-us');
      expect(show.categories, ['Technology', 'Software']);
      expect(show.explicit, isFalse);
      expect(show.isFollowed, isFalse);
    });

    test('reads episodes newest first with every field', () {
      expect(feed.episodes.map((e) => e.title), ['Episode Two', 'Episode One']);
      final two = feed.episodes.first;
      expect(two.id, podcastEpisodeId(feed.show.id, 'ep-2'));
      expect(two.id, matches(RegExp(r'^episode:[0-9a-f]{16}:[0-9a-f]{16}$')));
      expect(two.id.split(':')[1], feed.show.id.split(':')[1]);
      expect(two.guid, 'ep-2');
      expect(two.description, '<p>Full notes</p>');
      expect(two.published, DateTime.utc(2026, 11, 24, 10));
      expect(two.duration, const Duration(hours: 1, minutes: 2, seconds: 3));
      expect(two.audioUrl, 'https://cdn.example.com/ep2.mp3');
      expect(two.mimeType, 'audio/mpeg');
      expect(two.sizeBytes, 123456);
      expect(two.imageUrl, 'https://example.com/ep2.jpg');
      expect(two.season, 1);
      expect(two.number, 2);
      expect(two.type, PodcastEpisodeType.full);
      expect(two.explicit, isTrue);
      expect(two.chaptersUrl, 'https://example.com/ep2.json');
      expect(two.link, 'https://example.com/show/2');
      expect(two.inlineChapters, const [
        PodcastInlineChapter(start: Duration.zero, title: 'Intro'),
        PodcastInlineChapter(
          start: Duration(minutes: 5, seconds: 30, milliseconds: 500),
          title: 'Main part',
          link: 'https://example.com/main',
        ),
      ]);

      final one = feed.episodes.last;
      expect(one.description, 'Only a tag summary');
      expect(one.duration, const Duration(minutes: 30));
      expect(one.type, PodcastEpisodeType.trailer);
      expect(one.sizeBytes, isNull);
      expect(one.explicit, isFalse);
    });

    test('episode transcripts resolve relative web links only', () {
      expect(feed.episodes.first.transcripts, {
        'https://example.com/feeds/two.vtt': 'text/vtt',
        'https://example.com/two.txt': 'text/plain',
      });
      expect(feed.episodes.last.transcripts, isEmpty);
    });

    test('models survive a JSON round trip', () {
      final show = feed.show.copyWith(
        subscribedAt: DateTime.utc(2026, 11, 25),
        etag: '"abc"',
      );
      expect(PodcastShow.fromJson(jsonDecode(jsonEncode(show.toJson()))), show);
      for (final episode in feed.episodes) {
        expect(
          PodcastEpisode.fromJson(jsonDecode(jsonEncode(episode.toJson()))),
          episode,
        );
      }
    });

    test('a feed can ask to be heard in order', () {
      expect(feed.show.serial, isFalse);
      final show = parsePodcastFeed(
        _bytes(
          _wellFormed.replaceFirst(
            '<itunes:explicit>',
            '<itunes:type>Serial</itunes:type><itunes:explicit>',
          ),
        ),
        _feedUrl,
      ).show;
      expect(show.serial, isTrue);
      expect(show.copyWith(title: 'Other').serial, isTrue);
      expect(PodcastShow.fromJson(show.toJson())?.serial, isTrue);
    });

    test('a known show id keeps episode ids stable', () {
      final moved = parsePodcastFeed(
        _bytes(_wellFormed),
        Uri.parse('https://example.net/moved.xml'),
        showId: feed.show.id,
      );
      expect(moved.show.id, feed.show.id);
      expect(moved.episodes.first.id, feed.episodes.first.id);
    });
  });

  group('a messy feed', () {
    late PodcastFeed feed;
    setUp(() => feed = parsePodcastFeed(_bytes(_messy), _feedUrl));

    test('survives a bare ampersand and resolves relative links', () {
      expect(feed.show.title, 'Messy & Show');
      expect(feed.show.imageUrl, 'https://example.com/img/cover.png');
      final odd = feed.episodes.firstWhere((e) => e.title == 'Odd date');
      expect(odd.audioUrl, 'https://example.com/audio/odd.mp3');
    });

    test('skips video, keeps untyped audio, keeps the first duplicate', () {
      final titles = feed.episodes.map((e) => e.title).toList();
      expect(titles, isNot(contains('Video only')));
      expect(titles, contains('No guid, untyped'));
      expect(titles, contains('First copy'));
      expect(titles, isNot(contains('Second copy')));
      expect(titles.last, 'Undated');
    });

    test('a missing guid falls back to the audio link', () {
      final untyped = feed.episodes.firstWhere(
        (e) => e.title == 'No guid, untyped',
      );
      expect(untyped.guid, 'https://cdn.example.com/untyped.MP3?token=1');
      expect(untyped.id, podcastEpisodeId(feed.show.id, untyped.audioUrl));
      expect(untyped.mimeType, isNull);
    });

    test('reads odd dates and durations', () {
      Duration? durationOf(String title) =>
          feed.episodes.firstWhere((e) => e.title == title).duration;
      DateTime? dateOf(String title) =>
          feed.episodes.firstWhere((e) => e.title == title).published;

      expect(dateOf('Odd date'), DateTime.utc(2026, 11, 4, 14, 5));
      expect(dateOf('No guid, untyped'), DateTime.utc(2026, 11, 1, 6));
      expect(dateOf('First copy'), DateTime.utc(2026, 11, 1, 14));
      expect(dateOf('Undated'), isNull);
      expect(durationOf('Odd date'), const Duration(minutes: 45, seconds: 30));
      expect(
        durationOf('No guid, untyped'),
        const Duration(hours: 1, milliseconds: 500),
      );
      expect(durationOf('Undated'), isNull);
    });
  });

  test('reads an Atom feed with audio enclosures only', () {
    final feed = parsePodcastFeed(_bytes(_atom), _feedUrl);
    expect(feed.show.title, 'Example Atom Show');
    expect(feed.show.author, 'Atom Host');
    expect(feed.show.description, 'Atom description');
    expect(feed.show.imageUrl, 'https://example.com/logo.png');
    expect(feed.show.link, 'https://example.com/atom');
    expect(feed.episodes, hasLength(1));
    final episode = feed.episodes.single;
    expect(episode.guid, 'urn:uuid:atom-1');
    expect(episode.audioUrl, 'https://cdn.example.com/atom1.opus');
    expect(episode.published, DateTime.utc(2026, 11, 20, 12));
    expect(episode.description, 'Entry summary');
    expect(episode.sizeBytes, 999);
    expect(episode.link, 'https://example.com/atom/1');
  });

  group('failures', () {
    PodcastFeedError? errorOf(String text) {
      try {
        parsePodcastFeed(_bytes(text), _feedUrl);
        return null;
      } on PodcastFeedException catch (error) {
        return error.kind;
      }
    }

    test('not a feed', () {
      expect(errorOf('{"json": true}'), PodcastFeedError.notAFeed);
      expect(
        errorOf('<html><head><title>Page</title></head></html>'),
        PodcastFeedError.notAFeed,
      );
      expect(errorOf('<rss><channel>'), PodcastFeedError.notAFeed);
      expect(errorOf(''), PodcastFeedError.notAFeed);
    });

    test('a feed without audio has no episodes', () {
      expect(
        errorOf(
          '<rss><channel><title>Example Show</title><item><title>x</title>'
          '<enclosure url="https://example.com/a.mp4" type="video/mp4"/>'
          '</item></channel></rss>',
        ),
        PodcastFeedError.noEpisodes,
      );
    });

    test('feed problems are told apart from network ones', () {
      expect(
        const PodcastFeedException(PodcastFeedError.notAFeed).isFeedProblem,
        isTrue,
      );
      expect(
        const PodcastFeedException(PodcastFeedError.network).isFeedProblem,
        isFalse,
      );
    });
  });

  test('a large feed parses on a background isolate', () async {
    final items = StringBuffer();
    for (var i = 0; i < 1500; i++) {
      items.write(
        '<item><title>Episode $i</title><guid>g$i</guid>'
        '<description>${'x' * 80}</description>'
        '<enclosure url="https://cdn.example.com/$i.mp3" type="audio/mpeg"/>'
        '</item>',
      );
    }
    final bytes = _bytes(
      '<rss><channel><title>Example Show</title>$items</channel></rss>',
    );
    expect(bytes.length, greaterThan(128 * 1024));
    final feed = await parsePodcastFeedAsync(bytes, _feedUrl);
    expect(feed.episodes, hasLength(1500));

    await expectLater(
      parsePodcastFeedAsync(_bytes('<html>${' ' * 200000}</html>'), _feedUrl),
      throwsA(
        isA<PodcastFeedException>().having(
          (e) => e.kind,
          'kind',
          PodcastFeedError.notAFeed,
        ),
      ),
    );
  });

  group('helpers', () {
    test('dates in several forms', () {
      expect(
        parseFeedDate('Tue, 03 Jun 2008 11:05:30 GMT'),
        DateTime.utc(2008, 6, 3, 11, 5, 30),
      );
      expect(
        parseFeedDate('03 June 2008 11:05:30 +0530'),
        DateTime.utc(2008, 6, 3, 5, 35, 30),
      );
      expect(
        parseFeedDate('Tue, 3 Jun 2008 11:05:30 CEST'),
        DateTime.utc(2008, 6, 3, 9, 5, 30),
      );
      expect(parseFeedDate('2008-06-03'), DateTime.utc(2008, 6, 3));
      expect(
        parseFeedDate('2008-06-03T11:05:30-07:00'),
        DateTime.utc(2008, 6, 3, 18, 5, 30),
      );
      expect(parseFeedDate('yesterday'), isNull);
      expect(parseFeedDate(null), isNull);
    });

    test('durations in several forms', () {
      expect(parseFeedDuration('1:00:00'), const Duration(hours: 1));
      expect(parseFeedDuration('90:00'), const Duration(minutes: 90));
      expect(parseFeedDuration('59'), const Duration(seconds: 59));
      expect(parseFeedDuration('0'), isNull);
      expect(parseFeedDuration('0', allowZero: true), Duration.zero);
      expect(parseFeedDuration('1:2:3:4'), isNull);
      expect(parseFeedDuration('-5'), isNull);
    });

    test('audio detection', () {
      expect(isPodcastAudio('audio/mpeg', 'https://example.com/a'), isTrue);
      expect(isPodcastAudio(null, 'https://example.com/a.m4a?x=1'), isTrue);
      expect(isPodcastAudio('', 'https://example.com/a.mp4'), isFalse);
      expect(isPodcastAudio('video/mp4', 'https://example.com/a.mp3'), isFalse);
      expect(isPodcastAudio(null, 'https://example.com/a'), isFalse);
    });

    test('a page names its feeds, RSS first', () {
      const page = '''<!doctype html><html><head>
        <link rel="alternate" type="application/atom+xml" href="/atom.xml">
        <link rel="alternate" type="application/rss+xml" href="feed.xml">
        <link rel="stylesheet" href="/style.css">
      </head><body></body></html>''';
      final pageUrl = Uri.parse('https://example.com/shows/one/');
      expect(discoverFeedLinks(page, pageUrl), [
        Uri.parse('https://example.com/shows/one/feed.xml'),
        Uri.parse('https://example.com/atom.xml'),
      ]);
      expect(looksLikeHtml(_bytes(page)), isTrue);
      expect(looksLikeHtml(_bytes(_wellFormed)), isFalse);
    });

    test('a single-byte declared encoding is honoured', () {
      final bytes = Uint8List.fromList([
        ...latin1.encode(
          '<?xml version="1.0" encoding="ISO-8859-1"?><rss><channel>'
          '<title>Café Show</title><item><guid>1</guid>'
          '<enclosure url="https://example.com/1.mp3" type="audio/mpeg"/>'
          '</item></channel></rss>',
        ),
      ]);
      expect(parsePodcastFeed(bytes, _feedUrl).show.title, 'Café Show');
    });
  });
}
