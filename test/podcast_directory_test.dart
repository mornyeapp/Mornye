import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mornye/services/podcasts/podcast_directory.dart';
import 'package:mornye/services/podcasts/podcast_models.dart';

Map<String, Object?> _row(int id, String name, {String? feedUrl}) => {
  'wrapperType': 'track',
  'kind': 'podcast',
  'collectionId': id,
  'collectionName': name,
  'artistName': 'Example Host',
  'feedUrl': ?feedUrl,
  'artworkUrl100': 'https://images.example.com/$id/100.jpg',
  'artworkUrl600': 'https://images.example.com/$id/600.jpg',
  'primaryGenreName': 'Technology',
  'trackCount': 42,
};

void main() {
  test('search maps results, drops rows without a feed and caches', () async {
    final requests = <Uri>[];
    final directory = PodcastDirectory(
      client: MockClient((request) async {
        requests.add(request.url);
        return http.Response(
          jsonEncode({
            'resultCount': 2,
            'results': [
              _row(1, 'Example Show', feedUrl: 'https://example.com/1.xml'),
              _row(2, 'No Feed Show'),
            ],
          }),
          200,
        );
      }),
    );
    final results = await directory.search('example', country: 'GB', limit: 5);
    expect(results, hasLength(1));
    final result = results.single;
    expect(result.title, 'Example Show');
    expect(result.author, 'Example Host');
    expect(result.feedUrl, 'https://example.com/1.xml');
    expect(result.imageUrl, 'https://images.example.com/1/600.jpg');
    expect(result.genre, 'Technology');
    expect(result.episodeCount, 42);
    expect(result.showId, podcastShowId('https://example.com/1.xml'));

    final url = requests.single;
    expect(url.scheme, 'https');
    expect(url.path, '/search');
    expect(url.queryParameters, {
      'media': 'podcast',
      'entity': 'podcast',
      'term': 'example',
      'limit': '5',
      'country': 'gb',
    });

    await directory.search('Example ', country: 'gb', limit: 5);
    expect(requests, hasLength(1));
    expect(await directory.search('  '), isEmpty);
  });

  test('the chart keeps its order through the lookup', () async {
    final requests = <Uri>[];
    final directory = PodcastDirectory(
      client: MockClient((request) async {
        requests.add(request.url);
        if (request.url.path.endsWith('/json')) {
          return http.Response(
            jsonEncode({
              'feed': {
                'entry': [
                  for (final id in ['30', '10', '20'])
                    {
                      'im:name': {'label': 'Show $id'},
                      'id': {
                        'label': 'https://example.com/id$id',
                        'attributes': {'im:id': id},
                      },
                    },
                ],
              },
            }),
            200,
          );
        }
        return http.Response(
          jsonEncode({
            'resultCount': 3,
            'results': [
              _row(10, 'Ten', feedUrl: 'https://example.com/10.xml'),
              _row(20, 'Twenty'),
              _row(30, 'Thirty', feedUrl: 'https://example.com/30.xml'),
            ],
          }),
          200,
        );
      }),
    );
    final chart = await directory.topChart(
      country: 'us',
      limit: 3,
      genreId: '1318',
    );
    expect(chart.map((r) => r.title), ['Thirty', 'Ten']);
    expect(requests.first.path, '/us/rss/toppodcasts/limit=3/genre=1318/json');
    expect(requests.last.path, '/lookup');
    expect(requests.last.queryParameters['id'], '30,10,20');
  });

  test('a one-entry chart answers with an object', () async {
    final directory = PodcastDirectory(
      client: MockClient((request) async {
        if (request.url.path.endsWith('/json')) {
          return http.Response(
            jsonEncode({
              'feed': {
                'entry': {
                  'id': {
                    'attributes': {'im:id': '7'},
                  },
                },
              },
            }),
            200,
          );
        }
        return http.Response(
          jsonEncode({
            'results': [_row(7, 'Seven', feedUrl: 'https://example.com/7.xml')],
          }),
          200,
        );
      }),
    );
    final chart = await directory.topChart(limit: 1);
    expect(chart.single.title, 'Seven');
  });

  test('errors are typed', () async {
    Future<PodcastDirectoryError?> kindOf(http.Response response) async {
      final directory = PodcastDirectory(
        client: MockClient((_) async => response),
      );
      try {
        await directory.search('example');
        return null;
      } on PodcastDirectoryException catch (error) {
        return error.kind;
      }
    }

    expect(
      await kindOf(http.Response('', 503)),
      PodcastDirectoryError.httpStatus,
    );
    expect(
      await kindOf(http.Response('<html>', 200)),
      PodcastDirectoryError.badAnswer,
    );
    expect(
      await kindOf(http.Response('{"x": 1}', 200)),
      PodcastDirectoryError.badAnswer,
    );

    final offline = PodcastDirectory(
      client: MockClient((_) async => throw http.ClientException('offline')),
    );
    await expectLater(
      offline.search('example'),
      throwsA(
        isA<PodcastDirectoryException>().having(
          (e) => e.kind,
          'kind',
          PodcastDirectoryError.network,
        ),
      ),
    );
  });
}
