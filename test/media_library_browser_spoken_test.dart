import 'dart:io';

import 'package:audio_service/audio_service.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/l10n/app_localizations.dart';
import 'package:mornye/services/audiobooks/audiobook_database.dart';
import 'package:mornye/services/audiobooks/audiobook_models.dart';
import 'package:mornye/services/history_database.dart';
import 'package:mornye/services/library_collections_database.dart';
import 'package:mornye/services/library_database.dart';
import 'package:mornye/services/library_search.dart';
import 'package:mornye/services/media_kind.dart';
import 'package:mornye/services/media_library_browser.dart';
import 'package:mornye/services/media_progress.dart';
import 'package:mornye/services/podcasts/podcast_database.dart';
import 'package:mornye/services/podcasts/podcast_models.dart';
import 'package:mornye/services/radio/radio_database.dart';
import 'package:mornye/services/radio/radio_station.dart';

class _Library implements LibraryDatabase {
  @override
  Future<List<LibrarySearchHit>> searchLibrary({
    required String query,
    required LibrarySearchKind kind,
    required bool includeLocal,
    String? source,
    String? sourceId,
    int limit = 40,
    int offset = 0,
    bool typosOnly = false,
    bool Function()? isCancelled,
  }) async => const [];

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _History implements HistoryDatabase {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Collections implements LibraryCollectionsDatabase {
  @override
  Future<List<({String id, String name, int trackCount, String? coverUrl})>>
  loadPlaylistSummaries() async => const [];

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Radio implements RadioDatabase {
  _Radio({this.saved = const [], this.recent = const []});

  final List<RadioStation> saved;
  final List<RadioStation> recent;
  final recorded = <String>[];

  @override
  Future<List<RadioStation>> favorites() async => saved;

  @override
  Future<List<RadioStation>> recents() async => recent;

  @override
  Future<void> recordRecent(RadioStation station, {DateTime? now}) async {
    recorded.add(station.id);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Podcasts implements PodcastDatabase {
  _Podcasts({this.followed = const [], this.episodes = const {}});

  final List<PodcastShow> followed;
  final Map<String, List<PodcastEpisodeRecord>> episodes;
  final cleared = <String>[];

  Iterable<PodcastEpisodeRecord> get _all => episodes.values.expand((e) => e);

  @override
  Future<List<PodcastShow>> shows() async => followed;

  @override
  Future<PodcastShow?> show(String id) async {
    for (final show in followed) {
      if (show.id == id) return show;
    }
    return null;
  }

  @override
  Future<List<PodcastEpisodeRecord>> episodesOf(
    String showId, {
    bool newestFirst = true,
    int? limit,
    int? offset,
  }) async => episodes[showId] ?? const [];

  @override
  Future<PodcastEpisodeRecord?> episode(String id) async {
    for (final record in _all) {
      if (record.id == id) return record;
    }
    return null;
  }

  @override
  Future<List<PodcastEpisodeRecord>> episodesByIds(List<String> ids) async => [
    for (final record in _all)
      if (ids.contains(record.id)) record,
  ];

  @override
  Future<bool> clearNew(String episodeId) async {
    cleared.add(episodeId);
    return true;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Books implements AudiobookDatabase {
  _Books([this.all = const []]);

  final List<Audiobook> all;

  @override
  Future<List<Audiobook>> books({String? folderId}) async => [...all];

  @override
  Future<Audiobook?> book(String id) async {
    for (final book in all) {
      if (book.id == id) return book;
    }
    return null;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Progress implements MediaProgressStore {
  _Progress([this.entries = const []]);

  final List<MediaProgress> entries;

  @override
  Future<List<MediaProgress>> unfinished({
    MediaKind? kind,
    int limit = 20,
  }) async => [
    for (final entry in entries)
      if (entry.kind == kind && entry.started && !entry.finished) entry,
  ].take(limit).toList();

  @override
  Future<Map<String, MediaProgress>> forCollection(String collectionId) async =>
      {
        for (final entry in entries)
          if (entry.collectionId == collectionId) entry.mediaId: entry,
      };

  @override
  Future<Map<String, Map<String, MediaProgress>>> forCollections(
    Iterable<String> collectionIds,
  ) async => {for (final id in collectionIds) id: await forCollection(id)};

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

final _when = DateTime.utc(2026, 12, 1);

RadioStation _station(String id, {String? name}) => RadioStation(
  id: id,
  name: name ?? 'Station $id',
  streamUrl: 'https://stream.example/$id',
  artUrl: 'https://art.example/$id.png',
);

PodcastShow _show(String id) => PodcastShow(
  id: id,
  feedUrl: 'https://feeds.example/$id.xml',
  title: 'Show $id',
  author: 'Host $id',
  imageUrl: 'https://art.example/$id.jpg',
);

PodcastEpisodeRecord _episode(String id, String showId, {String? path}) =>
    PodcastEpisodeRecord(
      episode: PodcastEpisode(
        id: id,
        showId: showId,
        guid: id,
        title: 'Episode $id',
        audioUrl: 'https://audio.example/$id.mp3',
        duration: const Duration(minutes: 30),
      ),
      downloadedPath: path,
    );

Audiobook _book(String id, {int parts = 2, String title = 'Book'}) => Audiobook(
  id: id,
  folderId: 'folder',
  rootSource: '/books/$id',
  title: '$title $id',
  author: 'Author $id',
  parts: [
    for (var i = 0; i < parts; i++)
      AudiobookPart(
        index: i,
        source: '/books/$id/part$i.m4b',
        title: 'Part ${i + 1}',
        duration: const Duration(hours: 1),
      ),
  ],
  addedAt: _when,
);

MediaProgress _heard(
  String mediaId,
  MediaKind kind,
  String collectionId, {
  Duration position = const Duration(minutes: 15),
  bool finished = false,
  DateTime? at,
}) => MediaProgress(
  mediaId: mediaId,
  kind: kind,
  collectionId: collectionId,
  position: position,
  duration: const Duration(hours: 1),
  finished: finished,
  updatedAt: at ?? _when,
);

MediaLibraryBrowser _browser({
  bool shows = true,
  _Radio? radio,
  _Podcasts? podcasts,
  _Books? books,
  _Progress? progress,
}) => MediaLibraryBrowser(
  library: _Library(),
  history: _History(),
  collections: _Collections(),
  includeLocal: () => true,
  strings: () => lookupAppLocalizations(const Locale('en')),
  showsSpoken: () => shows,
  radio: radio ?? _Radio(),
  podcasts: podcasts ?? _Podcasts(),
  audiobooks: books ?? _Books(),
  progress: progress ?? _Progress(),
  coverProvider: () async => null,
);

List<String> _titles(List<MediaItem> items) => [
  for (final item in items) item.title,
];

String? _group(MediaItem item) =>
    item.extras?['android.media.browse.CONTENT_STYLE_GROUP_TITLE_HINT']
        as String?;

const _status = 'android.media.extra.PLAYBACK_STATUS';
const _percent = 'androidx.media.MediaItem.Extras.COMPLETION_PERCENTAGE';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'without radio, podcasts or audiobooks the Library keeps its tabs',
    () async {
      final tabs = await _browser().children(AudioService.browsableRootId);
      expect(_titles(tabs), ['Songs', 'Albums', 'Artists', 'Playlists']);
    },
  );

  test(
    'the hidden Radio destination hides radio, podcasts and books too',
    () async {
      final browser = _browser(
        shows: false,
        radio: _Radio(saved: [_station('a')]),
        podcasts: _Podcasts(followed: [_show('s')]),
        books: _Books([_book('b')]),
      );
      final tabs = await browser.children(AudioService.browsableRootId);
      expect(_titles(tabs), ['Songs', 'Albums', 'Artists', 'Playlists']);
      expect(await browser.children(MediaLibraryBrowser.radioId), isEmpty);
      final station = MediaLibraryBrowser.radioId.replaceFirst(
        'radio',
        'station?list=favorites&id=a',
      );
      expect(await browser.queueFor(station), isNull);
    },
  );

  test(
    'the Library becomes one tab beside the kinds that have something',
    () async {
      final browser = _browser(
        radio: _Radio(recent: [_station('a')]),
        books: _Books([_book('b')]),
      );
      final tabs = await browser.children(AudioService.browsableRootId);
      expect(_titles(tabs), ['Library', 'Radio', 'Audiobooks']);
      expect(tabs.every((tab) => tab.playable == false), isTrue);

      final library = await browser.children(MediaLibraryBrowser.libraryId);
      expect(_titles(library), ['Songs', 'Albums', 'Artists', 'Playlists']);
    },
  );

  test(
    'Radio lists saved stations, then recent ones, and plays a list',
    () async {
      final radio = _Radio(
        saved: [_station('a'), _station('b')],
        recent: [_station('b'), _station('c')],
      );
      final browser = _browser(radio: radio);

      final items = await browser.children(MediaLibraryBrowser.radioId);
      expect(_titles(items), ['Station a', 'Station b', 'Station c']);
      expect(items.map(_group), [
        'Your stations',
        'Your stations',
        'Recently played',
      ]);
      expect(items.first.playable, isTrue);
      expect(items.first.artUri.toString(), 'https://art.example/a.png');

      final saved = (await browser.queueFor(items[1].id))!;
      expect([for (final item in saved.items) item.id], ['a', 'b']);
      expect(saved.index, 1);
      expect(saved.items[1].kind, MediaKind.radio);
      expect(saved.items[1].source, 'https://stream.example/b');

      final recent = (await browser.queueFor(items[2].id))!;
      expect([for (final item in recent.items) item.id], ['c']);
      await pumpEventQueue();
      expect(radio.recorded, ['b', 'c']);
    },
  );

  test('a station started while the app runs goes through the app', () async {
    final radio = _Radio(saved: [_station('a')]);
    final browser = _browser(radio: radio);
    final noted = <String>[];
    browser.onStation = (station) async => noted.add(station.id);

    final items = await browser.children(MediaLibraryBrowser.radioId);
    await browser.queueFor(items.single.id);
    await pumpEventQueue();
    expect(noted, ['a']);
    expect(radio.recorded, isEmpty);
  });

  test(
    'Podcasts continues unfinished episodes and lists followed shows',
    () async {
      final temp = Directory.systemTemp.createTempSync('browser-episodes');
      addTearDown(() => temp.deleteSync(recursive: true));
      final saved = File('${temp.path}/e2.mp3')..writeAsBytesSync([1, 2, 3]);
      final podcasts = _Podcasts(
        followed: [_show('s'), _show('t')],
        episodes: {
          's': [
            _episode('e1', 's'),
            _episode('e2', 's', path: saved.path),
            _episode('e3', 's', path: '${temp.path}/gone.mp3'),
          ],
          't': [_episode('f1', 't')],
        },
      );
      final progress = _Progress([
        _heard('e2', MediaKind.episode, 's'),
        _heard('e3', MediaKind.episode, 's', finished: true),
      ]);
      final browser = _browser(podcasts: podcasts, progress: progress);

      final tabs = await browser.children(AudioService.browsableRootId);
      expect(_titles(tabs), ['Library', 'Podcasts']);

      final items = await browser.children(MediaLibraryBrowser.podcastsId);
      expect(_titles(items), ['Episode e2', 'Show s', 'Show t']);
      expect(items.map(_group), [
        'Continue listening',
        'Your shows',
        'Your shows',
      ]);
      expect(items[0].playable, isTrue);
      expect(items[0].extras?[_status], 1);
      expect(items[0].extras?[_percent], 0.25);
      expect(items[1].playable, isFalse);
      expect(items[1].artist, 'Host s');

      // A Continue episode plays alone, from its downloaded file.
      final alone = (await browser.queueFor(items[0].id))!;
      expect(alone.items.single.source, saved.path);
      expect(alone.items.single.kind, MediaKind.episode);
      await pumpEventQueue();
      expect(podcasts.cleared, ['e2']);

      final episodes = await browser.children(items[1].id);
      expect(_titles(episodes), ['Episode e1', 'Episode e2', 'Episode e3']);
      expect([for (final item in episodes) item.extras?[_status]], [0, 1, 2]);

      // A show's episode plays on through the list; a file that is gone streams.
      final queue = (await browser.queueFor(episodes[2].id))!;
      expect(queue.index, 2);
      expect(
        [for (final item in queue.items) item.source],
        [
          'https://audio.example/e1.mp3',
          saved.path,
          'https://audio.example/e3.mp3',
        ],
      );
      // The player resumes each episode from its stored position.
      expect(queue.items.every((item) => item.collectionId == 's'), isTrue);
    },
  );

  test(
    'Audiobooks continues a book at the part where listening stopped',
    () async {
      final first = _book('a', title: 'Alpha');
      final second = _book('b', parts: 3, title: 'Beta');
      final progress = _Progress([
        _heard(second.partMediaId(0), MediaKind.book, 'b', finished: true),
        _heard(
          second.partMediaId(1),
          MediaKind.book,
          'b',
          position: const Duration(minutes: 30),
          at: _when.add(const Duration(minutes: 1)),
        ),
      ]);
      final browser = _browser(
        books: _Books([second, first]),
        progress: progress,
      );

      final items = await browser.children(MediaLibraryBrowser.audiobooksId);
      expect(_titles(items), ['Beta b', 'Alpha a', 'Beta b']);
      expect(items.map(_group), ['Continue', 'All books', 'All books']);
      expect(items[0].artist, 'Author b');
      expect(items[0].duration, const Duration(hours: 3));
      expect(items[0].extras?[_status], 1);
      expect(items[0].extras?[_percent], 0.5);
      expect(items[1].extras?[_status], 0);

      final resumed = (await browser.queueFor(items[0].id))!;
      expect(resumed.items, hasLength(3));
      expect(resumed.index, 1);
      expect(resumed.items[1].kind, MediaKind.book);
      expect(resumed.items[1].source, '/books/b/part1.m4b');

      final fresh = (await browser.queueFor(items[1].id))!;
      expect(fresh.index, 0);
    },
  );

  test('search finds stations, shows and books by name', () async {
    final browser = _browser(
      radio: _Radio(
        saved: [_station('a', name: 'Night Jazz')],
        recent: [_station('b', name: 'Morning News')],
      ),
      podcasts: _Podcasts(followed: [_show('jazz')]),
      books: _Books([_book('j', title: 'Jazz History')]),
    );

    final items = await browser.search('jazz');
    expect(_titles(items), ['Night Jazz', 'Show jazz', 'Jazz History j']);
    expect(items.map(_group), ['Radio', 'Podcasts', 'Audiobooks']);
    final queue = (await browser.queueFor(items.first.id))!;
    expect(queue.items[queue.index].id, 'a');
  });

  test(
    'a spoken request plays a station or book when no song matches',
    () async {
      final browser = _browser(
        radio: _Radio(recent: [_station('a', name: 'Night Jazz')]),
        podcasts: _Podcasts(
          followed: [_show('talk')],
          episodes: {
            'talk': [_episode('new', 'talk'), _episode('old', 'talk')],
          },
        ),
        books: _Books([_book('d', title: 'Dune')]),
      );

      final station = (await browser.queueForSearch('night jazz'))!;
      expect(station.items[station.index].kind, MediaKind.radio);

      final book = (await browser.queueForSearch('dune'))!;
      expect(book.items[book.index].source, '/books/d/part0.m4b');

      final show = (await browser.queueForSearch('show talk'))!;
      expect(show.items[show.index].id, 'new');

      expect(await browser.queueForSearch('nothing here'), isNull);
    },
  );
}
