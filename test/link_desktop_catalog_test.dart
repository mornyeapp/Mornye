import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/models/library_database_models.dart';
import 'package:mornye/services/link/desktop/link_catalog_exporter.dart';
import 'package:mornye/services/link/desktop/link_catalog_index.dart';
import 'package:mornye/services/link/desktop/link_web_covers.dart';
import 'package:mornye/services/link/link_protocol.dart';

void main() {
  late Directory temp;
  late String song;
  late String download;
  late String cover;

  setUp(() {
    temp = Directory.systemTemp.createTempSync('link_catalog_test');
    song = '${temp.path}/One.flac';
    download = '${temp.path}/Two.mp3';
    cover = '${temp.path}/cover.jpg';
    File(song).writeAsBytesSync(List.filled(64, 1));
    File(download).writeAsBytesSync(List.filled(32, 2));
    File(cover).writeAsBytesSync(const [0xFF, 0xD8]);
    Directory('${temp.path}/folder.flac').createSync();
  });

  tearDown(() => temp.deleteSync(recursive: true));

  Map<String, dynamic> local(
    String id,
    String? path, [
    Map<String, Object?>? extra,
  ]) => {
    'source': 'local',
    'item': {
      'id': id,
      'trackName': 'Track $id',
      'artistName': 'Artist',
      'filePath': path,
      ...?extra,
    },
  };

  List<Map<String, dynamic>> rows() => [
    local('1', song, {
      'albumName': 'Album',
      'albumArtist': 'Album Artist',
      'trackNumber': 3,
      'discNumber': 1,
      'releaseDate': '2021-04-02',
      'genre': 'Jazz',
      'duration': 245,
      'fileSize': 1234,
      'bitrate': 900,
      'sampleRate': 44100,
      'bitDepth': 16,
      'isrc': 'us-abc-21-00001',
      'coverPath': cover,
      'scannedAt': '2024-01-02T03:04:05.000Z',
    }),
    {
      'source': 'downloaded',
      'item': {
        'id': 'h9',
        'trackName': 'Downloaded',
        'artistName': 'Someone',
        'filePath': 'EXISTS:$download',
        'coverUrl': 'https://example.com/cover.jpg',
        'downloadedAt': '2024-02-03T00:00:00.000Z',
        'format': 'MP3',
      },
    },
    local('missing', '${temp.path}/gone.flac'),
    local('content', 'content://media/external/audio/7'),
    local('smb', 'smb://nas/music/a.flac'),
    local('relative', 'music/a.flac'),
    local('folder', '${temp.path}/folder.flac'),
    local('empty', null),
  ];

  List<Map<String, dynamic>> decode(LinkCatalogPage page) =>
      const LineSplitter()
          .convert(utf8.decode(page.bytes))
          .map((line) => jsonDecode(line) as Map<String, dynamic>)
          .toList();

  test('maps readable local files and documents and omits the rest', () {
    final page = mapLinkCatalogRows(rows(), supportsDocuments: true);
    expect(page.songs.map((song) => song.id), ['l:1', 'd:h9', 'l:content']);
    final lines = decode(page);
    expect(lines, hasLength(3));

    final first = lines.first;
    expect(first.keys.toList(), [
      'id',
      'title',
      'artist',
      'albumArtist',
      'album',
      'albumKey',
      'track',
      'disc',
      'year',
      'genre',
      'durationMs',
      'path',
      'size',
      'suffix',
      'bitRate',
      'sampleRate',
      'bitDepth',
      'channels',
      'isrc',
      'matchKey',
      'coverPath',
      'webCoverPath',
      'addedMs',
      'trackGain',
      'albumGain',
      'trackPeak',
      'albumPeak',
      'explicit',
    ]);
    expect(first['id'], 'l:1');
    expect(first['title'], 'Track 1');
    expect(first['artist'], 'Artist');
    expect(first['albumArtist'], 'Album Artist');
    expect(first['album'], 'Album');
    expect(first['albumKey'], 'album artist|album');
    expect(first['track'], 3);
    expect(first['disc'], 1);
    expect(first['year'], 2021);
    expect(first['genre'], 'Jazz');
    expect(first['durationMs'], 245000);
    expect(first['path'], song);
    expect(first['size'], 1234);
    expect(first['suffix'], 'flac');
    expect(first['bitRate'], 900);
    expect(first['sampleRate'], 44100);
    expect(first['bitDepth'], 16);
    expect(first['isrc'], 'USABC2100001');
    expect(first['matchKey'], 'track 1|artist');
    expect(first['coverPath'], cover);
    expect(
      first['addedMs'],
      DateTime.parse('2024-01-02T03:04:05.000Z').millisecondsSinceEpoch,
    );
    expect(first['explicit'], isFalse);
    // The desktop player keeps the web cover the catalog drops.
    expect(page.covers, [cover, 'https://example.com/cover.jpg', null]);

    final second = lines[1];
    expect(second['path'], download);
    expect(second['size'], 32, reason: 'falls back to the file size');
    expect(second['suffix'], 'mp3');
    expect(second['albumKey'], isNull);
    expect(second['coverPath'], isNull);
    expect(second['webCoverPath'], isNull, reason: 'no copy is held yet');
    expect(page.webCoverSongs, [
      (
        path: download,
        stamp: linkPictureStamp(download, FileStat.statSync(download)),
        url: 'https://example.com/cover.jpg',
      ),
    ]);

    final document = lines.last;
    expect(document['path'], 'content://media/external/audio/7');
    expect(document['title'], 'Track content');
    expect(document['size'], isNull, reason: 'the row knows no size');
    expect(document['suffix'], isNull);
  });

  test('makes each song loose key off the UI isolate', () {
    final page = mapLinkCatalogRows(rows());
    expect(page.looseKeys, [
      for (final song in page.songs) linkLooseKey(song.title, song.artist),
    ]);
  });

  test('shares storage access documents from their rows alone', () {
    const uri =
        'content://com.android.externalstorage.documents/tree/primary%3AMusic'
        '/document/primary%3AMusic%2FBand%2FCaf%C3%A9.flac';
    const saved = 'content://com.example.documents/document/42';
    final page = mapLinkCatalogRows([
      local('saf', uri, {
        'trackName': null,
        'fileSize': 4096,
        'duration': 200,
        'bitDepth': 24,
        'coverPath': cover,
      }),
      {
        'source': 'downloaded',
        'item': {
          'id': 'h1',
          'trackName': 'Saved',
          'artistName': 'Someone',
          'filePath': saved,
          'safFileName': 'Saved.m4a',
          'coverUrl': 'https://example.com/saved.jpg',
          'format': 'MP3',
        },
      },
      // Network storage and a Link device's songs stay out.
      local('nas', 'network://nas-1/Music/a.flac'),
      local('link', 'network://link-phone-1/f1.flac'),
    ], supportsDocuments: true);
    expect(page.songs.map((song) => song.id), ['l:saf', 'd:h1']);
    expect(page.songs.first.path, uri);
    final lines = decode(page);
    expect(lines.first['path'], uri);
    expect(lines.first['title'], 'Café', reason: 'named by its document');
    expect(lines.first['size'], 4096);
    expect(lines.first['suffix'], 'flac');
    expect(lines.first['durationMs'], 200000);
    expect(lines.first['bitDepth'], 24);
    expect(lines.first['coverPath'], cover);
    expect(lines.last['path'], saved);
    expect(lines.last['suffix'], 'm4a', reason: 'from its saved name');
    expect(lines.last['size'], isNull);
    expect(lines.last['webCoverPath'], isNull);
    // Telling whether a document embeds a picture would mean reading it.
    expect(page.webCoverSongs, isEmpty);
    expect(page.covers, [cover, 'https://example.com/saved.jpg']);
  });

  group('web covers', () {
    const webUrl = 'https://example.com/album.jpg';
    late String held;
    late String unknown;

    String stamp(String path) =>
        linkPictureStamp(path, FileStat.statSync(path));

    setUp(() {
      held = '${temp.path}/${linkCoverUrlId(webUrl)}.jpg';
      unknown = '${temp.path}/Three.m4a';
      File(unknown).writeAsBytesSync(List.filled(16, 3));
    });

    Map<String, dynamic> downloaded(
      String id, {
      String? coverUrl,
      String? file,
    }) => {
      'source': 'downloaded',
      'item': {
        'id': id,
        'trackName': 'Track $id',
        'artistName': 'Artist',
        'filePath': file ?? download,
        'coverUrl': ?coverUrl,
      },
    };

    /// Each line's `coverPath` and `webCoverPath`.
    List<(Object?, Object?)> coverFields(Iterable<String> lines) => [
      for (final line in lines)
        if (jsonDecode(line) case final Map<String, dynamic> json)
          (json['coverPath'], json['webCoverPath']),
    ];

    List<(Object?, Object?)> pageCovers(LinkCatalogPage page) =>
        coverFields(const LineSplitter().convert(utf8.decode(page.bytes)));

    test('only a song whose file has no picture names the copy held', () {
      final page = mapLinkCatalogRows(
        [
          downloaded('bare', coverUrl: webUrl),
          // The same address, but the file embeds its own picture.
          downloaded('embeds', coverUrl: webUrl, file: song),
          downloaded('unknown', coverUrl: webUrl, file: unknown),
          downloaded('plain', coverUrl: 'http://example.com/plain.jpg'),
          downloaded('none'),
        ],
        webCovers: {linkCoverUrlId(webUrl): held},
        pictures: {stamp(download): false, stamp(song): true},
      );

      // The copy stays out of `coverPath`, so the server tries it last.
      expect(pageCovers(page), [
        (null, held),
        (null, null),
        (null, null),
        (null, null),
        (null, null),
      ]);
      // Every https cover is reported, so the store can ask about its file.
      expect(page.webCoverSongs, [
        (path: download, stamp: stamp(download), url: webUrl),
        (path: song, stamp: stamp(song), url: webUrl),
        (path: unknown, stamp: stamp(unknown), url: webUrl),
      ]);
      // The desktop player keeps showing the web cover itself.
      expect(page.covers, [
        webUrl,
        webUrl,
        webUrl,
        'http://example.com/plain.jpg',
        null,
      ]);
    });

    test('a changed file is asked about again', () {
      final before = stamp(download);
      File(download).writeAsBytesSync(List.filled(48, 2));
      final page = mapLinkCatalogRows(
        [downloaded('bare', coverUrl: webUrl)],
        webCovers: {linkCoverUrlId(webUrl): held},
        pictures: {before: false},
      );

      expect(pageCovers(page), [(null, null)]);
      expect(page.webCoverSongs.single.stamp, isNot(before));
    });

    test('a local cover file is kept and wants no web cover', () {
      final page = mapLinkCatalogRows(
        [
          local('1', song, {'coverPath': cover, 'coverUrl': webUrl}),
          downloaded('2', coverUrl: cover),
        ],
        webCovers: {linkCoverUrlId(webUrl): held},
        pictures: {stamp(song): false, stamp(download): false},
      );

      expect(pageCovers(page), [(cover, null), (cover, null)]);
      expect(page.webCoverSongs, isEmpty);
      expect(page.covers, [cover, cover]);
    });

    test('a web cover on a local or private address is not fetched', () {
      const urls = [
        'https://localhost/a.jpg',
        'https://127.0.0.1/a.jpg',
        'https://192.168.1.2/a.jpg',
        'https://[::1]/a.jpg',
      ];
      final page = mapLinkCatalogRows(
        [for (final url in urls) downloaded(url, coverUrl: url)],
        pictures: {stamp(download): false},
      );

      expect(pageCovers(page), List.filled(urls.length, (null, null)));
      expect(page.webCoverSongs, isEmpty);
      expect(page.covers, urls, reason: 'the desktop player keeps them');
    });

    test('an export names the copies held when it starts', () async {
      var listed = 0;
      var asked = 0;
      final exporter = LinkCatalogExporter(
        directory: () async => Directory('${temp.path}/out'),
        mapPage: (rows, webCovers, pictures) async =>
            mapLinkCatalogRows(rows, webCovers: webCovers, pictures: pictures),
        webCovers: () async {
          listed++;
          return {linkCoverUrlId(webUrl): held};
        },
        pictures: () async {
          asked++;
          return {stamp(download): false, stamp(song): true};
        },
        pageSize: 1,
        loadPage: (query) async => QueueLibraryDbPage(
          rows: [
            downloaded('a', coverUrl: webUrl),
            downloaded('b', coverUrl: webUrl, file: song),
          ].skip(query.offset).take(query.limit).toList(),
          nextCursor: null,
        ),
      );

      final export = await exporter.export(includeLocal: true, serverId: 's');

      expect((listed, asked), (1, 1), reason: 'once for every page');
      final lines = File(export.path).readAsLinesSync().skip(1);
      expect(coverFields(lines), [(null, held), (null, null)]);
      expect(export.webCoverSongs.map((song) => song.path), [download, song]);
      expect(export.index.coverFor('d:a'), webUrl);
    });

    test('the digest follows every song field, not the header or where '
        'pages start', () async {
      var now = 1;
      var library = <Map<String, dynamic>>[];
      var copies = <String, String>{};
      final exporter = LinkCatalogExporter(
        directory: () async => Directory('${temp.path}/out'),
        nowMs: () => now++,
        mapPage: (rows, webCovers, pictures) async =>
            mapLinkCatalogRows(rows, webCovers: webCovers, pictures: pictures),
        webCovers: () async => copies,
        pictures: () async => {stamp(download): false},
        pageSize: 2,
        loadPage: (query) async => QueueLibraryDbPage(
          rows: library.skip(query.offset).take(query.limit).toList(),
          nextCursor: null,
        ),
      );
      Future<(String, String)> export() async {
        final export = await exporter.export(includeLocal: true, serverId: 's');
        return (export.digest, File(export.path).readAsLinesSync().first);
      }

      library = [
        local('1', song, {'coverPath': cover}),
        downloaded('2', coverUrl: webUrl),
        local('3', unknown),
      ];
      final (first, header) = await export();
      final (again, nextHeader) = await export();
      expect(again, first);
      expect(nextHeader, isNot(header), reason: 'generatedMs is new');

      // A row the exporter leaves out moves where the pages start.
      library = [local('phone', 'network://phone/a.flac'), ...library];
      expect((await export()).$1, first);

      // A web cover copy arrived: the song names it as webCoverPath.
      copies = {linkCoverUrlId(webUrl): held};
      final (named, _) = await export();
      expect(named, isNot(first));

      // The local cover file went: coverPath is null now.
      File(cover).deleteSync();
      final (uncovered, _) = await export();
      expect(uncovered, isNot(named));

      library = [
        ...library.take(3),
        local('3', unknown, {'trackName': 'Renamed'}),
      ];
      expect((await export()).$1, isNot(uncovered));
    });
  });

  test('writes the header with the final count and pages by cursor', () async {
    final all = rows();
    final queries = <QueueLibraryDbQuery>[];
    final exporter = LinkCatalogExporter(
      pageSize: 3,
      nowMs: () => 1700000000000,
      directory: () async => Directory('${temp.path}/out'),
      mapPage: (rows, webCovers, pictures) async => mapLinkCatalogRows(
        rows,
        webCovers: webCovers,
        pictures: pictures,
        supportsDocuments: true,
      ),
      loadPage: (query) async {
        queries.add(query);
        final page = all.skip(query.offset).take(query.limit).toList();
        return QueueLibraryDbPage(
          rows: page,
          nextCursor: QueueLibraryDbCursor([query.offset + page.length]),
        );
      },
    );

    final export = await exporter.export(includeLocal: true, serverId: 'srv');

    expect(queries.map((query) => query.offset), [0, 3, 6]);
    expect(queries.first.cursor, isNull);
    expect(queries[1].cursor, const QueueLibraryDbCursor([3]));
    expect(queries.every((query) => query.includeLocal), isTrue);
    expect(queries.every((query) => query.excludeNetwork), isTrue);
    expect(export.count, 3);
    expect(export.path, endsWith('catalog.ndjson'));
    expect(File('${export.path}.part').existsSync(), isFalse);

    final lines = File(export.path).readAsLinesSync();
    expect(lines, hasLength(4));
    expect(jsonDecode(lines.first), {
      'catalogVersion': 1,
      'generatedMs': 1700000000000,
      'count': 3,
    });
    expect((jsonDecode(lines[1]) as Map)['id'], 'l:1');
    expect((jsonDecode(lines[2]) as Map)['id'], 'd:h9');
    expect((jsonDecode(lines[3]) as Map)['id'], 'l:content');

    expect(export.index.serverId, 'srv');
    expect(export.index.length, 3);
    expect(export.index.coverFor('l:1'), cover);
    expect(export.index.coverFor('d:h9'), 'https://example.com/cover.jpg');
    expect(export.index.songIdForPath(download), 'd:h9');
    expect(
      export.index.songIdForPath('content://media/external/audio/7'),
      'l:content',
    );
  });

  test('an empty Library still writes a valid header', () async {
    final exporter = LinkCatalogExporter(
      nowMs: () => 5,
      directory: () async => Directory('${temp.path}/empty'),
      mapPage: (rows, webCovers, pictures) async =>
          mapLinkCatalogRows(rows, webCovers: webCovers, pictures: pictures),
      loadPage: (_) async =>
          const QueueLibraryDbPage(rows: [], nextCursor: null),
    );
    final export = await exporter.export(includeLocal: false, serverId: 's');
    final lines = File(export.path).readAsLinesSync();
    expect(lines, hasLength(1));
    expect((jsonDecode(lines.single) as Map)['count'], 0);
  });

  test('accepts file URIs and rejects other schemes', () {
    expect(linkLocalFilePath(Uri.file(song).toString()), song);
    expect(linkLocalFilePath('EXISTS:$song'), song);
    expect(linkLocalFilePath('content://a/b'), isNull);
    expect(linkLocalFilePath('relative/path.flac'), isNull);
    expect(linkLocalFilePath(null), isNull);
    expect(
      linkSharedSongPath(' content://a/b ', supportsDocuments: true),
      'content://a/b',
    );
    expect(
      linkSharedSongPath('EXISTS:content://a/b', supportsDocuments: false),
      isNull,
    );
    expect(
      mapLinkCatalogRows(
        rows(),
        supportsDocuments: false,
      ).songs.map((s) => s.id),
      ['l:1', 'd:h9'],
    );
    expect(linkSharedSongPath('EXISTS:$song'), song);
    expect(linkSharedSongPath('network://nas/a.flac'), isNull);
    expect(linkSharedSongPath('relative/path.flac'), isNull);
    expect(linkSharedSongPath(null), isNull);
  });
}
