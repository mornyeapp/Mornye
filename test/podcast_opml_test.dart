import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/services/podcasts/podcast_models.dart';
import 'package:mornye/services/podcasts/podcast_opml.dart';

Uint8List _bytes(String text) => Uint8List.fromList(utf8.encode(text));

void main() {
  test('export then import keeps every followed show', () {
    final shows = [
      PodcastShow(
        id: podcastShowId('https://example.com/a.xml'),
        feedUrl: 'https://example.com/a.xml',
        title: 'Example Show & Friends',
        link: 'https://example.com/a',
      ),
      PodcastShow(
        id: podcastShowId('https://example.com/b.xml?x=1&y=2'),
        feedUrl: 'https://example.com/b.xml?x=1&y=2',
        title: 'Second "Show"',
      ),
    ];
    final text = buildPodcastOpml(shows, now: DateTime.utc(2026, 11, 25, 8));
    expect(text, contains('<opml version="2.0">'));
    expect(text, contains('Wed, 25 Nov 2026 08:00:00 GMT'));
    final entries = parsePodcastOpml(_bytes(text));
    expect(entries.map((e) => e.feedUrl), [
      'https://example.com/a.xml',
      'https://example.com/b.xml?x=1&y=2',
    ]);
    expect(entries.map((e) => e.title), [
      'Example Show & Friends',
      'Second "Show"',
    ]);
  });

  test('imports nested outlines and tolerates odd files', () {
    const odd = '''
<opml version="1.0">
  <body>
    <outline text="Group">
      <outline text="Inner Show" xmlurl="https://example.com/inner.xml"/>
      <outline text="Deeper">
        <outline title="Deep Show" XMLURL="https://example.com/deep.xml?a=1&b=2"/>
      </outline>
    </outline>
    <outline text="Web link" type="link" url="https://example.com/page"/>
    <outline text="Duplicate" xmlUrl="https://example.com/inner.xml"/>
    <outline text="Broken" xmlUrl="not a url"/>
  </body>
</opml>''';
    final entries = parsePodcastOpml(_bytes(odd));
    expect(entries.map((e) => e.feedUrl), [
      'https://example.com/inner.xml',
      'https://example.com/deep.xml?a=1&b=2',
    ]);
    expect(entries.last.title, 'Deep Show');
  });

  test('an empty OPML file is fine; something else is not OPML', () {
    expect(parsePodcastOpml(_bytes('<opml><body/></opml>')), isEmpty);
    expect(
      () => parsePodcastOpml(_bytes('hello')),
      throwsA(isA<PodcastOpmlException>()),
    );
    expect(
      () => parsePodcastOpml(_bytes('<rss><channel/></rss>')),
      throwsA(isA<PodcastOpmlException>()),
    );
  });
}
