import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/services/media_chapters.dart';
import 'package:mornye/services/media_kind.dart';
import 'package:mornye/services/media_progress.dart';
import 'package:mornye/services/playable_media.dart';
import 'package:mornye/services/podcasts/podcast_chapters.dart';
import 'package:mornye/services/podcasts/podcast_database.dart';
import 'package:mornye/services/podcasts/podcast_downloads.dart';
import 'package:mornye/services/podcasts/podcast_models.dart';
import 'package:mornye/services/podcasts/podcast_repository.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

const _chaptersJson = '''{
  "version": "1.2.0",
  "chapters": [
    {"startTime": 75.5, "title": "Second", "img": "art/2.jpg", "url": "https://example.com/2"},
    {"startTime": 0, "title": "First", "endTime": 75.5},
    {"startTime": 30, "title": "Hidden", "toc": false},
    {"title": "No start"},
    {"startTime": "120", "title": "Text start"}
  ]
}''';

PodcastEpisode _episode({String? chaptersUrl, bool inline = true}) =>
    PodcastEpisode(
      id: podcastEpisodeId('podcast:0123456789abcdef', 'one'),
      showId: 'podcast:0123456789abcdef',
      guid: 'one',
      title: 'Episode One',
      audioUrl: 'https://cdn.example.com/one.mp3',
      chaptersUrl: chaptersUrl,
      inlineChapters: inline
          ? const [
              PodcastInlineChapter(start: Duration.zero, title: 'Inline A'),
              PodcastInlineChapter(
                start: Duration(minutes: 2),
                title: 'Inline B',
                link: 'https://example.com/b',
              ),
            ]
          : const [],
    );

PodcastResponse _ok(String body, String url) => PodcastResponse(
  status: 200,
  headers: const {'content-type': 'application/json+chapters'},
  body: Uint8List.fromList(utf8.encode(body)),
  finalUrl: Uri.parse(url),
);

void main() {
  test('reads a JSON chapters file, skipping hidden entries', () {
    final chapters = parsePodcastChaptersJson(
      _chaptersJson,
      source: Uri.parse('https://example.com/ep/chapters.json'),
    );
    expect(chapters.map((c) => c.title), ['First', 'Second', 'Text start']);
    expect(chapters[0].start, Duration.zero);
    expect(chapters[0].end, const Duration(milliseconds: 75500));
    expect(chapters[1].start, const Duration(milliseconds: 75500));
    expect(chapters[1].artUri, 'https://example.com/ep/art/2.jpg');
    expect(chapters[1].link, 'https://example.com/2');
    expect(chapters[2].start, const Duration(minutes: 2));
    expect(parsePodcastChaptersJson('not json'), isEmpty);
    expect(parsePodcastChaptersJson('{"chapters": 3}'), isEmpty);
  });

  test('prefers the chapters file and falls back to inline chapters', () async {
    const url = 'https://example.com/ep/chapters.json';
    final fromFile = await loadPodcastChapters(
      _episode(chaptersUrl: url),
      fetch: (uri, {headers = const {}}) async => _ok(_chaptersJson, url),
    );
    expect(fromFile.first.title, 'First');

    final broken = await loadPodcastChapters(
      _episode(chaptersUrl: url),
      fetch: (uri, {headers = const {}}) async =>
          throw Exception('unreachable'),
    );
    expect(broken.map((c) => c.title), ['Inline A', 'Inline B']);
    expect(broken[1].start, const Duration(minutes: 2));
    expect(broken[1].link, 'https://example.com/b');

    final none = await loadPodcastChapters(
      _episode(inline: false),
      fetch: (uri, {headers = const {}}) async => fail('no fetch expected'),
    );
    expect(none, isEmpty);
  });

  test(
    'the installed loader finds a stored episode by queue item id',
    () async {
      sqfliteFfiInit();
      final db = await PodcastDatabase.openWithFactory(
        databaseFactoryFfi,
        inMemoryDatabasePath,
      );
      addTearDown(db.close);
      final database = PodcastDatabase.withDatabase(db);
      final episode = _episode();
      await database.saveFeed(
        PodcastShow(
          id: episode.showId,
          feedUrl: 'https://example.com/feed.xml',
          title: 'Example Show',
        ),
        [episode],
        markNew: false,
      );
      final repository = PodcastRepository(
        fetch: (uri, {headers = const {}}) async => fail('no fetch expected'),
        database: database,
        downloads: PodcastDownloads(database: database),
        progress: MediaProgressStore.withDatabase(db),
      );
      final chapters = MediaChapters();
      installPodcastChapters(
        repository: repository,
        chapters: chapters,
        fetch: (uri, {headers = const {}}) async => fail('no fetch expected'),
      );
      final found = await chapters.of(
        PlayableMedia(
          id: episode.id,
          source: episode.audioUrl,
          title: episode.title,
          artist: 'Example Show',
          kind: MediaKind.episode,
          collectionId: episode.showId,
        ),
      );
      expect(found.map((c) => c.title), ['Inline A', 'Inline B']);
      final unknown = await chapters.of(
        const PlayableMedia(
          id: 'episode:0000000000000000:0000000000000000',
          source: 'https://cdn.example.com/x.mp3',
          title: 'Other',
          artist: 'Other',
          kind: MediaKind.episode,
        ),
      );
      expect(unknown, isEmpty);
    },
  );
}
