import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mornye/constants/app_info.dart';
import 'package:mornye/services/radio/radio_directory.dart';

const _pool = 'all.api.example.com';

Map<String, Object?> _entry(
  String uuid,
  String name, {
  String url = '',
  String resolved = '',
  String tags = '',
  String codec = 'MP3',
}) => {
  'stationuuid': uuid,
  'name': name,
  'url': url,
  'url_resolved': resolved,
  'homepage': 'https://example.com/',
  'favicon': 'https://example.com/icon.png',
  'tags': tags,
  'country': 'Exampleland',
  'countrycode': 'ex',
  'language': 'english,german',
  'votes': 12,
  'clickcount': '7',
  'codec': codec,
  'bitrate': 128,
  'hls': 0,
};

http.Response _json(Object body, [int status = 200]) => http.Response(
  jsonEncode(body),
  status,
  headers: {'content-type': 'application/json'},
);

/// Always picks the first open mirror, so a test knows which one is used.
class _FirstRandom implements math.Random {
  @override
  int nextInt(int max) => 0;

  @override
  bool nextBool() => false;

  @override
  double nextDouble() => 0;
}

void main() {
  late List<Uri> requests;
  late List<http.Request> fullRequests;

  RadioDirectory directory(
    Future<http.Response> Function(http.Request request) handler, {
    List<String> mirrors = const ['m1.api.example.com', 'm2.api.example.com'],
  }) {
    return RadioDirectory(
      poolHost: _pool,
      random: _FirstRandom(),
      timeout: const Duration(milliseconds: 200),
      client: MockClient((request) async {
        requests.add(request.url);
        fullRequests.add(request);
        if (request.url.host == _pool && request.url.path == '/json/servers') {
          return _json([
            for (final name in mirrors) {'ip': '192.0.2.1', 'name': name},
          ]);
        }
        return handler(request);
      }),
    );
  }

  setUp(() {
    requests = [];
    fullRequests = [];
  });

  test('discovers a mirror, keeps it and sends the app user agent', () async {
    final client = directory((request) async => _json(const []));

    await client.search(const RadioStationQuery(name: 'jazz'));
    await client.search(const RadioStationQuery(name: 'rock'));

    expect(requests.map((uri) => '${uri.host}${uri.path}'), [
      '$_pool/json/servers',
      'm1.api.example.com/json/stations/search',
      'm1.api.example.com/json/stations/search',
    ]);
    expect(client.currentMirror, 'm1.api.example.com');
    expect(
      fullRequests.last.headers['User-Agent'],
      '${AppInfo.appName}/${AppInfo.version}',
    );
  });

  test('ignores listed servers outside the pool domain', () async {
    final client = directory(
      (request) async => _json(const []),
      mirrors: const ['evil.example.net', 'm2.api.example.com'],
    );

    await client.topByClicks(limit: 5);

    expect(requests.last.host, 'm2.api.example.com');
    expect(requests.last.path, '/json/stations/topclick/5');
    expect(requests.last.queryParameters['hidebroken'], 'true');
  });

  test('moves to another mirror when one fails, then stays there', () async {
    final client = directory((request) async {
      if (request.url.host == 'm1.api.example.com') {
        return http.Response('down', 503);
      }
      return _json([_entry('u1', 'One', resolved: 'https://s.example.com/1')]);
    });

    final stations = await client.topByVotes(limit: 3);
    await client.tags(limit: 2);

    expect(stations.single.name, 'One');
    expect(requests.map((uri) => uri.host).skip(1), [
      'm1.api.example.com',
      'm2.api.example.com',
      'm2.api.example.com',
    ]);
    expect(client.currentMirror, 'm2.api.example.com');
  });

  test('falls back to the pool host when the server list fails', () async {
    final client = RadioDirectory(
      poolHost: _pool,
      client: MockClient((request) async {
        requests.add(request.url);
        if (request.url.path == '/json/servers') {
          return http.Response('nope', 500);
        }
        return _json(const []);
      }),
    );

    await client.countries();

    expect(requests.map((uri) => '${uri.host}${uri.path}'), [
      '$_pool/json/servers',
      '$_pool/json/countries',
    ]);
  });

  test('sends search filters as the directory names them', () async {
    final client = directory((request) async => _json(const []));

    await client.search(
      const RadioStationQuery(
        name: ' jazz ',
        countryCode: 'de',
        tag: 'smooth jazz',
        language: 'german',
        codec: 'AAC',
        bitrateMin: 128,
        limit: 20,
        offset: 40,
      ),
    );

    expect(requests.last.queryParameters, {
      'name': 'jazz',
      'countrycode': 'DE',
      'tag': 'smooth jazz',
      'tagExact': 'true',
      'language': 'german',
      'codec': 'AAC',
      'bitrateMin': '128',
      'order': 'clickcount',
      'reverse': 'true',
      'limit': '20',
      'offset': '40',
      'hidebroken': 'true',
    });
  });

  test('top of a country and stations by tag use the search', () async {
    final client = directory((request) async => _json(const []));

    await client.topInCountry('id', order: RadioStationOrder.votes);
    expect(requests.last.path, '/json/stations/search');
    expect(requests.last.queryParameters['countrycode'], 'ID');
    expect(requests.last.queryParameters['order'], 'votes');

    await client.byTag('news');
    expect(requests.last.queryParameters['tag'], 'news');
    expect(requests.last.queryParameters['tagExact'], 'true');
  });

  test('tidies entries and drops broken and repeated ones', () async {
    final client = directory(
      (request) async => _json([
        _entry(
          'u1',
          '  Morning   Show ',
          url: 'https://s.example.com/list.m3u',
          resolved: 'https://S.example.com/live/',
          tags: 'Jazz, ,smooth jazz,jazz',
          codec: 'UNKNOWN',
        ),
        _entry('u2', 'Same Stream', resolved: 'https://s.example.com/live'),
        _entry('u3', '   ', resolved: 'https://s.example.com/3'),
        _entry('u4', 'No Stream'),
        _entry('u5', 'Bad Scheme', resolved: 'rtsp://s.example.com/5'),
        _entry('u6', 'Plain Link', url: 'http://s.example.com/6'),
        {'name': 'No id', 'url_resolved': 'https://s.example.com/7'},
        'not a station',
      ]),
    );

    final stations = await client.search(const RadioStationQuery());

    expect(stations.map((station) => station.id), ['radio:u1', 'radio:u6']);
    final first = stations.first;
    expect(first.name, 'Morning Show');
    expect(first.streamUrl, 'https://S.example.com/live/');
    expect(first.tags, ['jazz', 'smooth jazz']);
    expect(first.codec, isEmpty);
    expect(first.countryCode, 'EX');
    expect(first.language, 'english,german');
    expect(first.directoryId, 'u1');
    expect(first.clicks, 7);
    expect(first.votes, 12);
    expect(first.bitrate, 128);
    expect(first.hls, isFalse);
    expect(stations.last.streamUrl, 'http://s.example.com/6');
  });

  test('answers are cached per request', () async {
    final client = directory(
      (request) async =>
          _json([_entry('u1', 'One', resolved: 'https://s.example.com/1')]),
    );

    await client.search(const RadioStationQuery(name: 'one'));
    await client.search(const RadioStationQuery(name: 'one'));
    await client.search(const RadioStationQuery(name: 'two'));
    await client.countries();
    await client.countries();

    expect(
      requests.where((uri) => uri.path == '/json/stations/search').length,
      2,
    );
    expect(requests.where((uri) => uri.path == '/json/countries').length, 1);
  });

  test('country and tag lists are read and tidied', () async {
    final client = directory((request) async {
      if (request.url.path == '/json/countries') {
        expect(request.url.queryParameters['order'], 'stationcount');
        return _json([
          {'name': 'Exampleland', 'iso_3166_1': 'ex', 'stationcount': 40},
          {'name': '', 'iso_3166_1': 'XX', 'stationcount': 1},
          {'name': 'Long', 'iso_3166_1': 'XYZ', 'stationcount': 1},
        ]);
      }
      expect(request.url.queryParameters['limit'], '2');
      return _json([
        {'name': ' Pop ', 'stationcount': 50},
        {'name': 'pop', 'stationcount': 3},
        {'name': 'news', 'stationcount': 20},
      ]);
    });

    final countries = await client.countries();
    final tags = await client.tags(limit: 2);

    expect(countries.single.code, 'EX');
    expect(countries.single.stationCount, 40);
    expect(tags.map((tag) => tag.name), ['pop', 'news']);
    expect(tags.first.stationCount, 50);
  });

  test('stations by uuid are never cached and keep repeats', () async {
    final client = directory(
      (request) async => _json([
        _entry('u1', 'One', resolved: 'https://s.example.com/same'),
        _entry('u2', 'Two', resolved: 'https://s.example.com/same'),
      ]),
    );

    final first = await client.byUuids(['u1', ' u2 ', 'u1', '']);
    await client.byUuids(['u1', 'u2']);

    expect(first.map((station) => station.id), ['radio:u1', 'radio:u2']);
    final calls = requests
        .where((uri) => uri.path == '/json/stations/byuuid')
        .toList();
    expect(calls.length, 2);
    expect(calls.first.queryParameters['uuids'], 'u1,u2');
    expect(await client.byUuids(const []), isEmpty);
  });

  test('the click report calls the url endpoint of the station', () async {
    final client = directory(
      (request) async => _json({'ok': true, 'url': 'https://s.example.com'}),
    );

    await client.reportClick('u1');

    expect(requests.last.path, '/json/url/u1');
  });

  group('typed errors', () {
    Future<RadioDirectoryFailure> failureOf(
      Future<http.Response> Function(http.Request request) handler,
    ) async {
      final client = directory(handler);
      try {
        await client.search(const RadioStationQuery(name: 'x'));
      } on RadioDirectoryException catch (error) {
        return error.failure;
      }
      fail('expected a RadioDirectoryException');
    }

    test('a server error after every mirror', () async {
      expect(
        await failureOf((request) async => http.Response('x', 502)),
        RadioDirectoryFailure.server,
      );
      // Two mirrors and the pool host, then it gives up.
      expect(requests.where((uri) => uri.path != '/json/servers').length, 3);
    });

    test('no network', () async {
      expect(
        await failureOf(
          (request) async => throw const SocketException('unreachable'),
        ),
        RadioDirectoryFailure.offline,
      );
    });

    test('a client failure counts as offline', () async {
      expect(
        await failureOf(
          (request) async => throw http.ClientException('closed'),
        ),
        RadioDirectoryFailure.offline,
      );
    });

    test('a slow answer', () async {
      expect(
        await failureOf((request) async {
          await Future<void>.delayed(const Duration(seconds: 1));
          return _json(const []);
        }),
        RadioDirectoryFailure.timeout,
      );
    });

    test('an answer that is not JSON or not a list', () async {
      expect(
        await failureOf((request) async => http.Response('<html>', 200)),
        RadioDirectoryFailure.badAnswer,
      );
      expect(
        await failureOf((request) async => _json({'stations': <Object>[]})),
        RadioDirectoryFailure.badAnswer,
      );
    });
  });
}
