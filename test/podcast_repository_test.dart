import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/testing.dart';
import 'package:mornye/services/media_kind.dart';
import 'package:mornye/services/media_progress.dart';
import 'package:mornye/services/podcasts/podcast_database.dart';
import 'package:mornye/services/podcasts/podcast_downloads.dart';
import 'package:mornye/services/podcasts/podcast_feed_parser.dart';
import 'package:mornye/services/podcasts/podcast_models.dart';
import 'package:mornye/services/podcasts/podcast_repository.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

String _feed(List<String> guids, {String title = 'Example Show'}) {
  final items = StringBuffer();
  for (var i = 0; i < guids.length; i++) {
    final guid = guids[i];
    items.write(
      '<item><title>Episode $guid</title><guid>$guid</guid>'
      '<pubDate>Mon, ${(10 + guids.length - i).toString().padLeft(2, '0')} '
      'Nov 2026 10:00:00 GMT</pubDate>'
      '<enclosure url="https://cdn.example.com/$guid.mp3" type="audio/mpeg"/>'
      '</item>',
    );
  }
  return '<rss version="2.0"><channel><title>$title</title>'
      '<link>https://example.com/</link>$items</channel></rss>';
}

/// Answers by URL and records every request.
class _FakeWeb {
  final routes = <String, PodcastResponse Function(Map<String, String>)>{};
  final requests = <(Uri, Map<String, String>)>[];

  void page(
    String url,
    String body, {
    int status = 200,
    Map<String, String> headers = const {},
    String? finalUrl,
    bool movedPermanently = false,
  }) {
    routes[url] = (_) => PodcastResponse(
      status: status,
      headers: headers,
      body: Uint8List.fromList(utf8.encode(body)),
      finalUrl: Uri.parse(finalUrl ?? url),
      movedPermanently: movedPermanently,
    );
  }

  Future<PodcastResponse> fetch(
    Uri url, {
    Map<String, String> headers = const {},
  }) async {
    requests.add((url, headers));
    final route = routes[url.toString()];
    if (route == null) throw const SocketException('unreachable');
    return route(headers);
  }
}

void main() {
  late Database podcastDb;
  late Database progressDb;
  late PodcastDatabase database;
  late MediaProgressStore progress;
  late PodcastDownloads downloads;
  late Directory root;
  late _FakeWeb web;
  late PodcastRepository repository;
  const feedUrl = 'https://example.com/feed.xml';

  setUp(() async {
    sqfliteFfiInit();
    progressDb = await MediaProgressStore.openWithFactory(
      databaseFactoryFfi,
      inMemoryDatabasePath,
    );
    podcastDb = await PodcastDatabase.openWithFactory(
      databaseFactoryFfi,
      inMemoryDatabasePath,
    );
    database = PodcastDatabase.withDatabase(podcastDb);
    progress = MediaProgressStore.withDatabase(progressDb);
    root = await Directory.systemTemp.createTemp('podcast_repo_');
    downloads = PodcastDownloads(
      database: database,
      root: () async => root,
      progress: progress,
      client: MockClient((_) async => throw const SocketException('offline')),
      beginWork: (_) async {},
      endWork: () async {},
    );
    web = _FakeWeb();
    repository = PodcastRepository(
      fetch: web.fetch,
      database: database,
      downloads: downloads,
      progress: progress,
      clock: () => DateTime.utc(2026, 11, 25, 12),
    );
  });

  tearDown(() async {
    await podcastDb.close();
    await progressDb.close();
    if (await root.exists()) await root.delete(recursive: true);
  });

  test(
    'preview does not save; subscribe stores the show and episodes',
    () async {
      web.page(feedUrl, _feed(['a', 'b']));
      final preview = await repository.preview(feedUrl);
      expect(preview.show.isFollowed, isFalse);
      expect(await database.shows(), isEmpty);
      expect(repository.previewed(preview.show.id), same(preview));

      final show = await repository.subscribe(feedUrl);
      expect(show.id, podcastShowId(feedUrl));
      expect(show.subscribedAt, DateTime.utc(2026, 11, 25, 12));
      final stored = await database.episodesOf(show.id);
      expect(stored.map((r) => r.episode.guid), ['a', 'b']);
      expect(stored.every((r) => !r.isNew), isTrue);

      // Following again keeps the one show.
      await repository.subscribe('  $feedUrl ');
      expect(await database.shows(), hasLength(1));
    },
  );

  test('the default fetch tells permanent redirects apart', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    final agents = <String?>[];
    server.listen((request) {
      agents.add(request.headers.value('user-agent'));
      final response = request.response;
      switch (request.uri.path) {
        case '/old':
          response.statusCode = 301;
          response.headers.set('location', '/new');
        case '/temp':
          response.statusCode = 302;
          response.headers.set('location', '/old');
        case '/new':
          response.headers.set('etag', '"n"');
          response.write(_feed(['a']));
      }
      response.close();
    });
    final fetch = httpPodcastFetch();
    final base = 'http://${server.address.host}:${server.port}';

    final moved = await fetch(Uri.parse('$base/old'));
    expect(moved.status, 200);
    expect(moved.finalUrl.toString(), '$base/new');
    expect(moved.movedPermanently, isTrue);
    expect(moved.headers['etag'], '"n"');

    final temporary = await fetch(Uri.parse('$base/temp'));
    expect(temporary.finalUrl.toString(), '$base/new');
    expect(temporary.movedPermanently, isFalse);
    expect(
      agents,
      everyElement(startsWith('${podcastUserAgent.split('/').first}/')),
    );
  });

  test('feed:// and pcast:// links are normalised', () {
    expect(
      normalizePodcastLink('feed://example.com/rss').toString(),
      'https://example.com/rss',
    );
    expect(
      normalizePodcastLink('pcast://example.com/rss').toString(),
      'https://example.com/rss',
    );
    expect(
      normalizePodcastLink('feed:https://example.com/rss').toString(),
      'https://example.com/rss',
    );
    expect(
      normalizePodcastLink('example.com/rss').toString(),
      'https://example.com/rss',
    );
    expect(
      () => normalizePodcastLink('ftp://example.com/rss'),
      throwsA(isA<PodcastFeedException>()),
    );
  });

  test('a conditional refresh answered 304 changes no episode', () async {
    web.page(
      feedUrl,
      _feed(['a']),
      headers: {
        'etag': '"v1"',
        'last-modified': 'Mon, 23 Nov 2026 00:00:00 GMT',
      },
    );
    var show = await repository.subscribe(feedUrl);
    // The first fetch had validators; a refresh stores them.
    expect(await repository.refresh(show), isEmpty);
    show = (await database.show(show.id))!;
    expect(show.etag, '"v1"');

    web.routes[feedUrl] = (headers) {
      expect(headers['If-None-Match'], '"v1"');
      expect(headers['If-Modified-Since'], 'Mon, 23 Nov 2026 00:00:00 GMT');
      return PodcastResponse(
        status: 304,
        headers: const {},
        body: Uint8List(0),
        finalUrl: Uri.parse(feedUrl),
      );
    };
    final before = await database.episodesOf(show.id);
    expect(await repository.refresh(show), isEmpty);
    final after = await database.episodesOf(show.id);
    expect(after.map((r) => r.episode), before.map((r) => r.episode));
    expect((await database.show(show.id))!.etag, '"v1"');
  });

  for (final status in [200, 304]) {
    test('a show unfollowed during its refresh stays away ($status)', () async {
      web.page(feedUrl, _feed(['a']), headers: {'etag': '"v1"'});
      final show = await repository.subscribe(feedUrl);
      web.page(feedUrl, _feed(['b', 'a']), status: status);
      final refreshing = await database.show(show.id);
      await repository.unsubscribe(show.id);
      expect(await repository.refresh(refreshing!), isEmpty);
      expect(await database.shows(), isEmpty);
      expect(await database.latest(), isEmpty);
    });
  }

  test('a long feed is stored whole', () async {
    final guids = [for (var i = 0; i < 80; i++) 'episode-$i'];
    web.page(feedUrl, _feed(guids));
    final show = await repository.subscribe(feedUrl);
    final stored = await database.episodesOf(show.id);
    expect(stored.map((record) => record.episode.guid).toSet(), {...guids});
    expect(stored.every((r) => r.episode.title.startsWith('Episode')), isTrue);
  });

  test('a refresh writes only the episodes that changed', () async {
    Future<int> changes() async =>
        (await podcastDb.rawQuery('SELECT total_changes() AS n')).single['n']!
            as int;
    web.page(feedUrl, _feed(['b', 'a']));
    final show = await repository.subscribe(feedUrl);
    final before = await changes();
    await repository.refresh(show);
    // The show keeps the time of the check.
    expect(await changes(), before + 1);
    web.page(feedUrl, _feed(['c', 'b', 'a']));
    await repository.refresh(show);
    expect(await changes(), before + 3);
  });

  test('a refresh marks only added episodes new; seen clears them', () async {
    web.page(feedUrl, _feed(['a']));
    final show = await repository.subscribe(feedUrl);
    web.page(feedUrl, _feed(['c', 'b', 'a']));
    final added = await repository.refresh(show);
    expect(added.map((e) => e.guid), ['c', 'b']);
    final records = {
      for (final r in await database.episodesOf(show.id)) r.episode.guid: r,
    };
    expect(records['c']!.isNew, isTrue);
    expect(records['b']!.isNew, isTrue);
    expect(records['a']!.isNew, isFalse);
    expect((await database.counts())[show.id]!.newEpisodes, 2);

    expect(await repository.markEpisodeSeen(records['c']!.id), isTrue);
    expect((await database.counts())[show.id]!.newEpisodes, 1);
    expect(await repository.markShowSeen(show.id), isTrue);
    expect((await database.counts())[show.id]!.newEpisodes, 0);
  });

  test('a permanent redirect updates the stored feed link', () async {
    web.page(feedUrl, _feed(['a']));
    final show = await repository.subscribe(feedUrl);
    const moved = 'https://example.net/new-feed.xml';
    web.page(feedUrl, '', status: 301, headers: {'location': moved});
    web.page(moved, _feed(['b', 'a']));
    final added = await repository.refresh(show);
    expect(added.single.guid, 'b');
    final stored = (await database.show(show.id))!;
    expect(stored.feedUrl, moved);
    expect(stored.id, show.id);
    // Episode ids stay tied to the show, not to the new link.
    expect(added.single.id, podcastEpisodeId(show.id, 'b'));
    expect(await repository.followedShowFor(moved), isNotNull);
  });

  test('a temporary redirect keeps the stored feed link', () async {
    web.page(feedUrl, _feed(['a']));
    final show = await repository.subscribe(feedUrl);
    web.page(feedUrl, '', status: 302, headers: {'location': '/tmp.xml'});
    web.page('https://example.com/tmp.xml', _feed(['a']));
    await repository.refresh(show);
    expect((await database.show(show.id))!.feedUrl, feedUrl);
  });

  test('a fetch that followed a permanent redirect reports it', () async {
    web.page(feedUrl, _feed(['a']));
    final show = await repository.subscribe(feedUrl);
    web.page(
      feedUrl,
      _feed(['a']),
      finalUrl: 'https://example.org/feed',
      movedPermanently: true,
    );
    await repository.refresh(show);
    expect((await database.show(show.id))!.feedUrl, 'https://example.org/feed');
  });

  test('a web page that names a feed is followed once', () async {
    web.page(
      'https://example.com/show',
      '<!doctype html><html><head>'
          '<link rel="alternate" type="application/rss+xml" href="/rss">'
          '</head><body>Example Show</body></html>',
    );
    web.page('https://example.com/rss', _feed(['a']));
    final show = await repository.subscribe('https://example.com/show');
    expect(show.feedUrl, 'https://example.com/rss');
    expect(show.id, podcastShowId('https://example.com/rss'));

    // A page whose named feed is again a page stops there.
    web.page(
      'https://example.com/loop',
      '<html><head><link rel="alternate" type="application/rss+xml" '
          'href="/loop"></head></html>',
    );
    await expectLater(
      repository.preview('https://example.com/loop'),
      throwsA(
        isA<PodcastFeedException>().having(
          (e) => e.kind,
          'kind',
          PodcastFeedError.notAFeed,
        ),
      ),
    );
  });

  test('errors are typed', () async {
    web.page(feedUrl, 'gone', status: 404);
    await expectLater(
      repository.preview(feedUrl),
      throwsA(
        isA<PodcastFeedException>()
            .having((e) => e.kind, 'kind', PodcastFeedError.httpStatus)
            .having((e) => e.status, 'status', 404),
      ),
    );
    await expectLater(
      repository.preview('https://example.com/offline'),
      throwsA(
        isA<PodcastFeedException>().having(
          (e) => e.kind,
          'kind',
          PodcastFeedError.network,
        ),
      ),
    );
  });

  test('unsubscribe deletes episodes, downloads and progress', () async {
    web.page(feedUrl, _feed(['a', 'b']));
    final show = await repository.subscribe(feedUrl);
    final episode = (await database.episodesOf(show.id)).first.episode;
    final file = await downloads.fileFor(episode);
    await file.parent.create(recursive: true);
    await file.writeAsBytes([1, 2, 3]);
    await database.setDownload(episode.id, state: 'done', path: file.path);
    await progress.save(
      mediaId: episode.id,
      kind: MediaKind.episode,
      collectionId: show.id,
      position: const Duration(minutes: 3),
      duration: const Duration(minutes: 30),
    );
    await progress.setSpeed(show.id, 1.5);

    await repository.unsubscribe(show.id);
    expect(await database.shows(), isEmpty);
    expect(await database.episodesOf(show.id), isEmpty);
    expect(await file.exists(), isFalse);
    expect(await (await downloads.showDirectory(show.id)).exists(), isFalse);
    expect(await progress.forCollection(show.id), isEmpty);
    expect(await progress.speedFor(show.id), isNull);
  });

  test('refreshAll runs four feeds at a time and collects results', () async {
    var active = 0;
    var peak = 0;
    for (var i = 0; i < 7; i++) {
      final url = 'https://example.com/$i.xml';
      web.page(url, _feed(['a$i'], title: 'Show $i'));
      await repository.subscribe(url);
      web.page(url, _feed(['n$i', 'a$i'], title: 'Show $i'));
    }
    web.routes['https://example.com/6.xml'] = (_) => PodcastResponse(
      status: 500,
      headers: const {},
      body: Uint8List(0),
      finalUrl: Uri.parse('https://example.com/6.xml'),
    );
    final slow = PodcastRepository(
      fetch: (url, {headers = const {}}) async {
        active++;
        if (active > peak) peak = active;
        await Future<void>.delayed(const Duration(milliseconds: 20));
        active--;
        return web.fetch(url, headers: headers);
      },
      database: database,
      downloads: downloads,
      progress: progress,
    );
    final result = await slow.refreshAll();
    expect(peak, 4);
    expect(result.newEpisodes, hasLength(6));
    expect(result.newEpisodes.map((e) => e.episode.guid).toSet(), {
      'n0',
      'n1',
      'n2',
      'n3',
      'n4',
      'n5',
    });
    expect(
      result.failures.keys.single,
      podcastShowId('https://example.com/6.xml'),
    );
    expect(result.failures.values.single.status, 500);
  });

  test(
    'backup round trip restores shows; first refresh marks none new',
    () async {
      web.page(feedUrl, _feed(['a', 'b']), headers: {'etag': '"x"'});
      final show = await repository.subscribe(feedUrl);
      await repository.refresh(show);
      const place = Duration(minutes: 12);
      await progress.save(
        mediaId: 'episode:1',
        kind: MediaKind.episode,
        collectionId: show.id,
        position: place,
      );
      final backup = jsonEncode(await repository.exportJson());

      await repository.unsubscribe(show.id);
      expect(await progress.read('episode:1'), isNull);
      expect(await repository.restoreFromBackup(backup), 1);
      expect(await repository.restoreFromBackup(backup), 0);
      expect((await progress.read('episode:1'))?.position, place);
      final restored = (await database.show(show.id))!;
      expect(restored.title, 'Example Show');
      expect(restored.etag, isNull);

      final added = await repository.refresh(restored);
      expect(added, hasLength(2));
      expect((await database.counts())[show.id]!.newEpisodes, 0);
    },
  );
}
