import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:fake_async/fake_async.dart';
import 'package:flutter/services.dart' show MethodChannel, PlatformException;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mornye/models/settings.dart';
import 'package:mornye/providers/music_player_provider.dart';
import 'package:mornye/providers/podcast_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/services/media_kind.dart';
import 'package:mornye/services/media_progress.dart';
import 'package:mornye/services/notification_service.dart';
import 'package:mornye/services/playable_media.dart';
import 'package:mornye/services/podcasts/podcast_database.dart';
import 'package:mornye/services/podcasts/podcast_downloads.dart';
import 'package:mornye/services/podcasts/podcast_refresher.dart';
import 'package:mornye/services/podcasts/podcast_repository.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'support/fixed_settings.dart';

String _feed(List<String> guids, {String title = 'Example Show'}) {
  final items = StringBuffer();
  for (var i = 0; i < guids.length; i++) {
    items.write(
      '<item><title>Episode ${guids[i]}</title><guid>${guids[i]}</guid>'
      '<pubDate>Mon, ${(10 + guids.length - i).toString().padLeft(2, '0')} '
      'Nov 2026 10:00:00 GMT</pubDate>'
      '<enclosure url="https://cdn.example.com/${guids[i]}.mp3" '
      'type="audio/mpeg"/></item>',
    );
  }
  return '<rss><channel><title>$title</title>'
      '<image><url>https://example.com/show.jpg</url></image>'
      '$items</channel></rss>';
}

class _Player extends MusicPlayerController {
  final queues = <List<PlayableMedia>>[];
  final starts = <int>[];
  final positions = <Duration?>[];
  final marks = <(Set<String>, bool)>[];

  @override
  Future<void> followMark(
    Set<String> ids, {
    required bool finished,
    bool pause = false,
  }) async => marks.add((ids, finished));

  @override
  Future<void> playAll(
    List<PlayableMedia> items, {
    int initialIndex = 0,
    Duration? initialPosition,
  }) async {
    queues.add(items);
    starts.add(initialIndex);
    positions.add(initialPosition);
  }
}

class _PodcastDatabase extends PodcastDatabase {
  _PodcastDatabase(super.database) : super.withDatabase();

  int episodeListReads = 0;
  int countReads = 0;

  @override
  Future<Map<String, PodcastShowCounts>> counts() {
    countReads++;
    return super.counts();
  }

  @override
  Future<List<PodcastEpisodeRecord>> episodesOf(
    String showId, {
    bool newestFirst = true,
    int? limit,
    int? offset,
  }) {
    episodeListReads++;
    return super.episodesOf(
      showId,
      newestFirst: newestFirst,
      limit: limit,
      offset: offset,
    );
  }
}

void main() {
  late Database podcastDb;
  late Database progressDb;
  late _PodcastDatabase database;
  late MediaProgressStore progress;
  late PodcastDownloads downloads;
  late Directory root;
  late Map<String, String> feeds;
  late _Player player;
  late List<List<PodcastNewEpisode>> notices;
  late ProviderContainer container;
  const feedUrl = 'https://example.com/feed.xml';

  Future<PodcastResponse> fetch(
    Uri url, {
    Map<String, String> headers = const {},
  }) async {
    final body = feeds[url.toString()];
    if (body == null) throw const SocketException('unreachable');
    return PodcastResponse(
      status: 200,
      headers: const {},
      body: Uint8List.fromList(utf8.encode(body)),
      finalUrl: url,
    );
  }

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
    database = _PodcastDatabase(podcastDb);
    progress = MediaProgressStore.withDatabase(progressDb);
    root = await Directory.systemTemp.createTemp('podcast_provider_');
    downloads = PodcastDownloads(
      database: database,
      root: () async => root,
      progress: progress,
      client: MockClient(
        (_) async => http.Response.bytes(
          const [1, 2, 3],
          200,
          headers: const {'content-length': '3', 'content-type': 'audio/mpeg'},
        ),
      ),
      connectivity: () async => const [],
      beginWork: (_) async {},
      endWork: () async {},
    );
    feeds = {
      feedUrl: _feed(['a', 'b']),
    };
    player = _Player();
    notices = [];
    container = ProviderContainer(
      overrides: [
        settingsProvider.overrideWith(
          () => FixedSettingsNotifier(
            const AppSettings(
              podcastNewEpisodeNotice: true,
              podcastAutoDownload: true,
            ),
          ),
        ),
        podcastDatabaseProvider.overrideWithValue(database),
        podcastProgressStoreProvider.overrideWithValue(progress),
        podcastDownloadsProvider.overrideWithValue(downloads),
        podcastFetchProvider.overrideWithValue(fetch),
        musicPlayerControllerProvider.overrideWithValue(player),
        podcastNewEpisodeNoticeProvider.overrideWithValue(
          (episodes) async => notices.add(episodes),
        ),
      ],
    );
    container.listen(podcastsProvider, (_, _) {});
  });

  tearDown(() async {
    container.dispose();
    await podcastDb.close();
    await progressDb.close();
    if (await root.exists()) await root.delete(recursive: true);
  });

  PodcastsNotifier notifier() => container.read(podcastsProvider.notifier);

  test('the shelves of the page are kept while it is away', () async {
    for (final provider in [podcastLatestProvider, podcastInProgressProvider]) {
      final page = container.listen(provider.future, (_, _) {});
      await page.read();
      page.close();
      await container.pump();
      final back = container.listen(provider, (_, _) {});
      expect(back.read().hasValue, isTrue);
    }
  });

  test(
    'Add by link reads and follows the feed supplied by an extension',
    () async {
      const page = 'https://example.org/show/1';
      const externalOnly = 'https://example.org/show/2';
      const overlap = 'https://example.org/old-handler/rss';
      feeds[overlap] = _feed(['original']);
      const channel = MethodChannel('com.zarz.mornye/backend');
      final messenger =
          TestWidgetsFlutterBinding.ensureInitialized().defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(channel, (call) async {
        final url = call.arguments is Map
            ? (call.arguments as Map)['url']
            : null;
        if (call.method == 'findURLHandler') {
          return url == feedUrl ? null : 'example.metadata';
        }
        if (call.method == 'handleURLWithExtension') {
          if (url == overlap) {
            throw PlatformException(code: 'UNSUPPORTED');
          }
          return url == page
              ? {'type': 'podcast', 'id': feedUrl}
              : {
                  'type': 'podcast_website',
                  'id': externalOnly,
                  'name': 'External show',
                };
        }
        return null;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      final feed = await container
          .listen(podcastPreviewProvider(page).future, (_, _) {})
          .read();
      expect(feed.show.feedUrl, feedUrl);
      expect(feed.episodes.first.audioUrl, endsWith('.mp3'));
      await notifier().followFeed(feed);
      await notifier().follow(feedUrl);
      expect((await database.shows()).single.feedUrl, feedUrl);
      final direct = await container
          .listen(podcastPreviewProvider(feedUrl).future, (_, _) {})
          .read();
      expect(direct.show.id, feed.show.id);
      final original = await container
          .listen(podcastPreviewProvider(overlap).future, (_, _) {})
          .read();
      expect(original.episodes.single.guid, 'original');
      await expectLater(
        container
            .listen(podcastPreviewProvider(externalOnly).future, (_, _) {})
            .read(),
        throwsA(
          isA<PodcastShowWithoutFeed>().having(
            (e) => e.page.toString(),
            'listening page',
            externalOnly,
          ),
        ),
      );
    },
  );

  Future<PodcastFeed> openEpisode(String key, String name, {String? date}) {
    final page = 'https://example.org/episode/$key';
    const channel = MethodChannel('com.zarz.mornye/backend');
    final messenger =
        TestWidgetsFlutterBinding.ensureInitialized().defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'findURLHandler') return 'example.metadata';
      if (call.method == 'handleURLWithExtension') {
        return {
          'type': 'podcast_episode',
          'id': feedUrl,
          'name': name,
          'episode_url': page,
          'episode_date': ?date,
        };
      }
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    return container
        .listen(podcastPreviewProvider(page).future, (_, _) {})
        .read();
  }

  test(
    'a podcast episode link selects one entry and follows the entire feed',
    () async {
      final feed = await openEpisode('b', ' episode   B ', date: '2026-11-11');
      expect(feed.linkedEpisode, feed.episodes.last);
      expect(feed.episodes.last.audioUrl, endsWith('/b.mp3'));
      final original = await container
          .read(podcastRepositoryProvider)
          .preview(feedUrl);
      expect(original.linkedEpisode, isNull);
      expect(await database.shows(), isEmpty);
      await notifier().followFeed(feed);
      expect(await database.episodesOf(feed.show.id), hasLength(2));
      feeds[feedUrl] = _feed(['c', 'a', 'b']);
      final newer = await openEpisode('c', 'Episode c', date: '2026-11-13');
      expect(newer.linkedEpisode, newer.episodes.first);
      expect(
        (await database.episode(newer.linkedEpisode!.id))!.episode.guid,
        'c',
      );
    },
  );

  test(
    'a podcast episode uses its date to disambiguate repeated titles',
    () async {
      feeds[feedUrl] = _feed(['a', 'b']).replaceFirst('Episode b', 'Episode a');
      final feed = await openEpisode('dated', 'Episode a', date: '2026-11-11');
      expect(feed.linkedEpisode, feed.episodes.last);
      expect(feed.episodes.last.guid, 'b');
      expect(
        feed.forEpisode('Episode a', published: DateTime.utc(2026, 11, 9)),
        isNull,
      );
    },
  );

  test(
    'unmatched and ambiguous podcast episodes keep the listening page',
    () async {
      feeds[feedUrl] = _feed(['a', 'b']).replaceFirst('Episode b', 'Episode a');
      for (final key in ['a', 'missing']) {
        await expectLater(
          openEpisode(key, 'Episode $key'),
          throwsA(
            isA<PodcastShowWithoutFeed>()
                .having((e) => e.episodeMissing, 'missing episode', true)
                .having((e) => e.page.path, 'episode page', '/episode/$key'),
          ),
        );
      }
      expect(await database.shows(), isEmpty);
    },
  );

  test('a podcast episode keeps its page if the feed has no audio', () async {
    feeds[feedUrl] = _feed([]);
    await expectLater(
      openEpisode('empty', 'Missing episode'),
      throwsA(
        isA<PodcastShowWithoutFeed>().having(
          (e) => e.page.path,
          'episode page',
          '/episode/empty',
        ),
      ),
    );
  });

  Future<List<PodcastEpisodeView>> episodes(PodcastEpisodesQuery query) async {
    final subscription = container.listen(
      podcastEpisodesProvider(query.showId).future,
      (_, _) {},
    );
    return query.arrange(await subscription.read());
  }

  test('follow, refresh and seen keep the per-show counts', () async {
    await notifier().reload();
    expect(container.read(podcastsProvider).isLoaded, isTrue);
    expect(container.read(podcastsProvider).shows, isEmpty);
    expect(database.countReads, 0);

    final show = await notifier().follow(feedUrl);
    expect(database.countReads, 1);
    var summary = container.read(podcastsProvider).byId(show.id)!;
    expect(summary.episodes, 2);
    expect(summary.newEpisodes, 0);
    expect(summary.unplayed, 2);
    expect(container.read(podcastsProvider).isFollowedFeed(feedUrl), isTrue);

    feeds[feedUrl] = _feed(['c', 'a', 'b']);
    final added = await notifier().refresh(show.id);
    expect(added.single.guid, 'c');
    summary = container.read(podcastsProvider).byId(show.id)!;
    expect(summary.episodes, 3);
    expect(summary.newEpisodes, 1);

    await notifier().markShowSeen(show.id);
    expect(container.read(podcastsProvider).byId(show.id)!.newEpisodes, 0);

    final first = (await database.episodesOf(show.id)).first.episode;
    await container.read(podcastActionsProvider).markPlayed(first, true);
    await notifier().reload();
    expect(container.read(podcastsProvider).byId(show.id)!.unplayed, 2);

    await notifier().unfollow(show.id);
    expect(container.read(podcastsProvider).shows, isEmpty);
  });

  test('episode lists merge progress and downloads, sort and filter', () async {
    final show = await notifier().follow(feedUrl);
    final all = await episodes(PodcastEpisodesQuery(show.id));
    expect(all.map((v) => v.episode.guid), ['a', 'b']);
    expect(all.every((v) => v.progress == null && !v.isDownloaded), isTrue);

    final actions = container.read(podcastActionsProvider);
    await actions.markPlayed(all.first.episode, true);
    expect(player.marks.single.$1, {all.first.id});
    expect(player.marks.single.$2, isTrue);
    await progress.save(
      mediaId: all.last.id,
      kind: MediaKind.episode,
      collectionId: show.id,
      position: const Duration(minutes: 2),
      duration: const Duration(minutes: 30),
    );
    await actions.download(all.last.episode);
    await downloads.whenIdle();

    final merged = await episodes(PodcastEpisodesQuery(show.id));
    expect(merged.first.isPlayed, isTrue);
    expect(merged.last.isInProgress, isTrue);
    expect(merged.last.isDownloaded, isTrue);
    expect(
      (await episodes(
        PodcastEpisodesQuery(show.id, filter: PodcastEpisodeFilter.unplayed),
      )).map((v) => v.episode.guid),
      ['b'],
    );
    expect(
      (await episodes(
        PodcastEpisodesQuery(show.id, filter: PodcastEpisodeFilter.downloaded),
      )).map((v) => v.episode.guid),
      ['b'],
    );
    expect(
      (await episodes(
        PodcastEpisodesQuery(show.id, sort: PodcastEpisodeSort.oldest),
      )).map((v) => v.episode.guid),
      ['b', 'a'],
    );

    final started = container.listen(
      podcastInProgressProvider.future,
      (_, _) {},
    );
    final inProgress = await started.read();
    expect(inProgress.single.episode.guid, 'b');
    expect(inProgress.single.show.title, 'Example Show');
    final latest = await container
        .listen(podcastLatestProvider.future, (_, _) {})
        .read();
    expect(latest.map((v) => v.episode.guid), ['a', 'b']);

    expect(
      container.read(podcastDownloadStateProvider(all.last.id)).phase,
      PodcastDownloadPhase.done,
    );
    expect((await started.read()).single.isDownloaded, isTrue);
    await actions.removeDownload(all.last.episode);
    expect(
      (await episodes(PodcastEpisodesQuery(show.id))).last.isDownloaded,
      isFalse,
    );
    expect((await started.read()).single.isDownloaded, isFalse);
    expect(
      container.read(podcastDownloadStateProvider(all.last.id)).phase,
      PodcastDownloadPhase.none,
    );

    await actions.markAllPlayed(show.id);
    expect(
      await episodes(
        PodcastEpisodesQuery(show.id, filter: PodcastEpisodeFilter.unplayed),
      ),
      isEmpty,
    );
  });

  test('position saves reuse feed rows until the show changes', () async {
    final show = await notifier().follow(feedUrl);
    final query = PodcastEpisodesQuery(show.id);
    final initial = await episodes(query);
    final reads = database.episodeListReads;
    for (final seconds in [10, 20, 30]) {
      final position = Duration(seconds: seconds);
      await progress.save(
        mediaId: initial.first.id,
        kind: MediaKind.episode,
        collectionId: show.id,
        position: position,
        duration: const Duration(minutes: 30),
      );
      final playing = await episodes(query);
      expect(playing.first.progress?.position, position);
    }
    expect(database.episodeListReads - reads, 0);

    feeds[feedUrl] = _feed(['c', 'a', 'b'], title: 'Updated Show');
    await notifier().refresh(show.id);
    final refreshed = await episodes(query);
    expect(refreshed.map((view) => view.episode.guid), ['c', 'a', 'b']);
    expect(refreshed.first.show.title, 'Updated Show');
    expect(refreshed.first.isNew, isTrue);
    await notifier().markShowSeen(show.id);
    expect((await episodes(query)).first.isNew, isFalse);
  });

  test('playing an episode queues the show and plays a download', () async {
    feeds[feedUrl] = _feed(['a']);
    final show = await notifier().follow(feedUrl);
    feeds[feedUrl] = _feed(['c', 'b', 'a']);
    await notifier().refresh(show.id);
    final stored = [
      for (final record in await database.episodesOf(show.id)) record.episode,
    ];
    final b = stored[1];
    await container.read(podcastActionsProvider).download(b);
    await downloads.whenIdle();

    final storedShow = (await database.show(show.id))!;
    await container
        .read(podcastActionsProvider)
        .playEpisode(b, storedShow, queue: stored);
    final queue = player.queues.single;
    expect(player.starts.single, 1);
    expect(queue.map((m) => m.id), stored.map((e) => e.id));
    expect(queue[1].source, (await downloads.fileFor(b)).path);
    expect(queue[0].source, 'https://cdn.example.com/c.mp3');
    expect(queue.every((m) => m.kind == MediaKind.episode), isTrue);
    expect(queue.every((m) => m.collectionId == show.id), isTrue);
    expect((await database.episode(b.id))!.isNew, isFalse);
    expect((await database.episode(stored[0].id))!.isNew, isTrue);
    // No position lets the player resume; a given one, zero too, is kept.
    expect(player.positions.single, isNull);
    await container
        .read(podcastActionsProvider)
        .playEpisode(b, storedShow, position: Duration.zero);
    expect(player.positions.last, Duration.zero);
  });

  test('a download is found for an episode still playing its link', () async {
    feeds[feedUrl] = _feed(['b', 'a']);
    final show = await notifier().follow(feedUrl);
    final stored = [
      for (final record in await database.episodesOf(show.id)) record.episode,
    ];
    final actions = container.read(podcastActionsProvider);
    expect(await actions.downloadedPath(stored[0].id), isNull);
    await actions.download(stored[0]);
    await downloads.whenIdle();
    expect(
      await actions.downloadedPath(stored[0].id),
      (await downloads.fileFor(stored[0])).path,
    );
    expect(await actions.downloadedPath(stored[1].id), isNull);
    expect(await actions.downloadedPath('missing'), isNull);
  });

  test('episodePlayable follows the queue item contract', () {
    final show = PodcastShow(
      id: podcastShowId(feedUrl),
      feedUrl: feedUrl,
      title: 'Example Show',
      imageUrl: 'https://example.com/show.jpg',
      categories: const ['Technology'],
    );
    final episode = PodcastEpisode(
      id: podcastEpisodeId(show.id, 'g'),
      showId: show.id,
      guid: 'g',
      title: 'Episode G',
      audioUrl: 'https://cdn.example.com/g.mp3',
      duration: const Duration(minutes: 42),
    );
    final media = episodePlayable(episode, show);
    expect(media.kind, MediaKind.episode);
    expect(media.id, episode.id);
    expect(media.collectionId, show.id);
    expect(media.source, episode.audioUrl);
    expect(media.title, 'Episode G');
    expect(media.artist, 'Example Show');
    expect(media.album, 'Example Show');
    expect(media.artUri, 'https://example.com/show.jpg');
    expect(media.duration, const Duration(minutes: 42));
    expect(
      episodePlayable(episode, show, downloadedPath: '/data/g.mp3').source,
      '/data/g.mp3',
    );
  });

  test('OPML import follows each feed once; backup round trip', () async {
    feeds['https://example.com/two.xml'] = _feed(['x'], title: 'Show Two');
    await notifier().follow(feedUrl);
    final opml = Uint8List.fromList(
      utf8.encode(
        '<opml version="2.0"><body>'
        '<outline text="One" xmlUrl="$feedUrl"/>'
        '<outline text="Two" xmlUrl="https://example.com/two.xml"/>'
        '<outline text="Gone" xmlUrl="https://example.com/gone.xml"/>'
        '</body></opml>',
      ),
    );
    final result = await notifier().importOpml(opml);
    expect(result.added.single.title, 'Show Two');
    expect(result.alreadyFollowed, 1);
    expect(
      result.failed['https://example.com/gone.xml']!.kind,
      PodcastFeedError.network,
    );
    expect(container.read(podcastsProvider).shows, hasLength(2));
    expect(await notifier().exportOpml(), contains('two.xml'));

    final backup = await notifier().exportJson();
    for (final summary in container.read(podcastsProvider).shows) {
      await notifier().unfollow(summary.id);
    }
    expect(await notifier().restoreFromBackup(jsonEncode(backup)), 2);
    expect(container.read(podcastsProvider).shows, hasLength(2));
  });

  test('the refresher notifies and downloads what refreshAll found', () async {
    final show = await notifier().follow(feedUrl);
    feeds[feedUrl] = _feed(['c', 'a', 'b']);
    await container.read(podcastRefresherProvider).checkAfterStartup();
    expect(notices.single.single.episode.guid, 'c');
    await downloads.whenIdle();
    final c = (await database.episodesOf(show.id)).first;
    expect(c.episode.guid, 'c');
    expect(downloads.stateOf(c.id).value.phase, PodcastDownloadPhase.done);
  });

  group('PodcastRefresher', () {
    test('waits three hours between resume checks', () async {
      var now = DateTime(2026, 11, 25, 9);
      var runs = 0;
      var notified = 0;
      var downloaded = 0;
      var removed = 0;
      var settings = (
        autoRefresh: true,
        newEpisodeNotice: false,
        autoDownload: false,
        removePlayedDownloads: true,
      );
      final found = PodcastRefreshResult(
        newEpisodes: [
          PodcastNewEpisode(
            const PodcastShow(id: 'podcast:1', feedUrl: feedUrl, title: 'S'),
            const PodcastEpisode(
              id: 'episode:1:1',
              showId: 'podcast:1',
              guid: '1',
              title: 'E',
              audioUrl: 'https://cdn.example.com/1.mp3',
            ),
          ),
        ],
      );
      final refresher = PodcastRefresher(
        refreshAll: () async {
          runs++;
          return found;
        },
        settings: () => settings,
        notify: (_) async => notified++,
        download: (_) async => downloaded++,
        removePlayed: () async => removed++,
        clock: () => now,
      );

      await refresher.checkOnResume();
      expect(runs, 0);
      await refresher.checkAfterStartup();
      await refresher.checkAfterStartup();
      expect(runs, 1);
      expect(removed, 1);
      expect((notified, downloaded), (0, 0));

      now = now.add(const Duration(hours: 2));
      await refresher.checkOnResume();
      expect(runs, 1);

      settings = (
        autoRefresh: true,
        newEpisodeNotice: true,
        autoDownload: true,
        removePlayedDownloads: false,
      );
      now = now.add(const Duration(hours: 1, minutes: 1));
      await refresher.checkOnResume();
      expect(runs, 2);
      expect((notified, downloaded, removed), (1, 1, 1));

      settings = (
        autoRefresh: false,
        newEpisodeNotice: true,
        autoDownload: true,
        removePlayedDownloads: false,
      );
      now = now.add(const Duration(hours: 4));
      await refresher.checkOnResume();
      expect(runs, 2);
    });

    test('checks again every few hours while the app stays open', () {
      fakeAsync((async) {
        var runs = 0;
        final start = DateTime(2026, 11, 25, 9);
        final refresher = PodcastRefresher(
          refreshAll: () async {
            runs++;
            return const PodcastRefreshResult();
          },
          settings: () => (
            autoRefresh: true,
            newEpisodeNotice: false,
            autoDownload: false,
            removePlayedDownloads: false,
          ),
          notify: (_) async {},
          download: (_) async {},
          clock: () => start.add(async.elapsed),
        );

        async.elapse(const Duration(hours: 7));
        expect(runs, 0);
        unawaited(refresher.checkAfterStartup());
        async.elapse(const Duration(hours: 2, minutes: 59));
        expect(runs, 1);
        async.elapse(const Duration(minutes: 1));
        expect(runs, 2);

        // A check on resume starts the wait anew.
        async.elapse(const Duration(hours: 2));
        unawaited(refresher.checkOnResume());
        async.elapse(const Duration(hours: 1));
        expect(runs, 3);

        refresher.dispose();
        expect(async.pendingTimers, isEmpty);
        async.elapse(const Duration(hours: 9));
        expect(runs, 3);
      });
    });

    test('newestPerShow keeps the newest of each show', () {
      PodcastNewEpisode found(String show, int day) => PodcastNewEpisode(
        PodcastShow(id: show, feedUrl: feedUrl, title: show),
        PodcastEpisode(
          id: '$show:$day',
          showId: show,
          guid: '$day',
          title: '$day',
          audioUrl: 'https://cdn.example.com/$day.mp3',
          published: DateTime.utc(2026, 11, day),
        ),
      );
      final kept = newestPerShow([
        found('one', 1),
        found('one', 3),
        found('one', 2),
        found('two', 5),
      ], perShow: 2);
      expect(kept.map((e) => e.episode.id), ['one:3', 'one:2', 'two:5']);
    });
  });

  test('the new episode notice collapses several into one', () {
    String label(int count) => '$count new';
    expect(
      NotificationService.newEpisodesContent([
        (showTitle: 'Example Show', episodeTitle: 'Episode 1'),
      ], countLabel: label),
      (title: 'Example Show', body: 'Episode 1'),
    );
    expect(
      NotificationService.newEpisodesContent([
        (showTitle: 'Example Show', episodeTitle: 'Episode 1'),
        (showTitle: 'Example Show', episodeTitle: 'Episode 2'),
      ], countLabel: label),
      (title: 'Example Show', body: '2 new'),
    );
    expect(
      NotificationService.newEpisodesContent([
        (showTitle: 'Example Show', episodeTitle: 'Episode 1'),
        (showTitle: 'Other Show', episodeTitle: 'Episode 9'),
        (showTitle: 'Example Show', episodeTitle: 'Episode 2'),
      ], countLabel: label),
      (title: '3 new', body: 'Example Show, Other Show'),
    );
  });
}
