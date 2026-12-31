import 'package:audio_service/audio_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/providers/media_kinds_wiring.dart';

MediaItem _station(String id) => MediaItem(
  id: id,
  title: 'Station $id',
  isLive: true,
  extras: {'kind': 'radio', 'collectionId': id},
);

const _song = MediaItem(id: 'song', title: 'Song');

void main() {
  test('notes a station reached inside the same queue only', () {
    final noted = <String>[];
    final moves = StationMoves(noted.add);

    // A new queue: whatever started it already noted the station.
    moves.onItem(_station('radio:a'), 1);
    expect(noted, isEmpty);
    // The same station again, for example a title update.
    moves.onItem(_station('radio:a'), 1);
    expect(noted, isEmpty);
    // Next inside the queue.
    moves.onItem(_station('radio:b'), 1);
    expect(noted, ['radio:b']);
    // A song between two stations, then Previous back to a station.
    moves.onItem(_song, 1);
    moves.onItem(_station('radio:a'), 1);
    expect(noted, ['radio:b', 'radio:a']);
    // Another queue started by a play action.
    moves.onItem(_station('radio:c'), 2);
    expect(noted, ['radio:b', 'radio:a']);
    moves.onItem(null, 2);
    expect(noted, hasLength(2));
  });

  group('podcastFeedLink', () {
    test('reads feed and pcast links', () {
      expect(
        podcastFeedLink('feed://example.com/show/rss'),
        'http://example.com/show/rss',
      );
      expect(
        podcastFeedLink('feed:https://example.com/show.xml'),
        'https://example.com/show.xml',
      );
      expect(
        podcastFeedLink('pcast://example.com/podcast'),
        'http://example.com/podcast',
      );
      expect(podcastFeedLink('feed:nothing'), isNull);
    });

    test('takes web links that name a feed or an OPML file', () {
      for (final link in [
        'https://example.com/show.rss',
        'https://example.com/show.XML?key=1',
        'https://example.com/blog/feed',
        'https://example.com/blog/feed/',
        'http://example.com/shows.opml',
        'https://feeds.example.com/my-show',
        'https://Feeds.example.com/public/shows/123?limit=5',
        'https://rss.example.com/my-show/',
        'https://example.com/s/123/podcast/rss',
        'https://access.example.com/rss/my-show',
      ]) {
        expect(podcastFeedLink(' $link '), link, reason: link);
      }
    });

    test('leaves streams, pages and other links alone', () {
      for (final link in [
        'https://example.com/live.m3u',
        'https://example.com/live.m3u8',
        'https://example.com/live.pls',
        'https://example.com/stream.mp3',
        'https://example.com/stream.aac',
        'https://example.com/stream.ogg',
        'https://example.com',
        'https://example.com/album/123',
        'https://example.com/feeds',
        'https://example.com/feed/trending',
        'https://feeds.example.com',
        'https://feeds.example.com/',
        'https://feeds.example.com/stream/123.mp3',
        'https://rss.example.com/live.m3u8',
        'https://feedback.example.com/form',
        'file:///music/show.xml',
        'not a link',
      ]) {
        expect(podcastFeedLink(link), isNull, reason: link);
      }
    });
  });
}
