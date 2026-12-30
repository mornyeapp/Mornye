import 'dart:async';
import 'dart:io';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/services/media_kind.dart';
import 'package:mornye/services/media_progress.dart';
import 'package:mornye/services/podcasts/podcast_database.dart';
import 'package:mornye/services/podcasts/podcast_downloads.dart';
import 'package:mornye/services/podcasts/podcast_folder.dart';
import 'package:mornye/services/podcasts/podcast_models.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

final _audio = Uint8List.fromList(List.generate(4000, (i) => i % 251));

/// Stands in for an Android storage tree: files become content URIs.
class _TreeWriter extends PodcastFolderWriter {
  final files = <String, Uint8List>{};
  final placed = <String>[];
  bool refuse = false;
  Future<void> Function()? beforePlace;

  @override
  Future<String> place(
    File file, {
    required String folder,
    required String showName,
    required String fileName,
    required String mimeType,
  }) async {
    if (refuse) throw const FileSystemException('No access');
    await beforePlace?.call();
    final uri = '$folder/document/$showName%2F$fileName';
    files[uri] = await file.readAsBytes();
    placed.add('$showName/$fileName $mimeType');
    await file.delete();
    return uri;
  }

  @override
  Future<bool> exists(String path) async =>
      files.containsKey(path) || await super.exists(path);

  @override
  Future<int?> size(String path) async =>
      files[path]?.length ?? await super.size(path);

  @override
  Future<void> delete(String path) async {
    if (files.remove(path) == null) await super.delete(path);
  }
}

Future<PodcastDownloadState> _settled(
  PodcastDownloads downloads,
  String id,
) async {
  await downloads.whenIdle();
  return downloads.stateOf(id).value;
}

void main() {
  late HttpServer server;
  late String base;
  late Database podcastDb;
  late Database progressDb;
  late PodcastDatabase database;
  late MediaProgressStore progress;
  late Directory root;
  final requests = <HttpRequest>[];
  final gates = <String, Completer<void>>{};
  var active = 0;
  var peak = 0;
  final work = <String>[];
  final show = PodcastShow(
    id: podcastShowId('https://example.com/feed.xml'),
    feedUrl: 'https://example.com/feed.xml',
    title: 'Example Show',
    subscribedAt: DateTime.utc(2026, 11, 25),
  );

  PodcastEpisode episode(String guid, String path, {String? mime}) =>
      PodcastEpisode(
        id: podcastEpisodeId(show.id, guid),
        showId: show.id,
        guid: guid,
        title: 'Episode $guid',
        audioUrl: '$base$path',
        mimeType: mime,
      );

  PodcastDownloads make({
    Future<List<ConnectivityResult>> Function()? connectivity,
    Stream<List<ConnectivityResult>>? changes,
    PodcastFolderWriter? folderWriter,
    Duration idleTimeout = const Duration(seconds: 5),
  }) => PodcastDownloads(
    database: database,
    root: () async => root,
    progress: progress,
    folderWriter: folderWriter,
    connectivity: connectivity ?? () async => [ConnectivityResult.wifi],
    connectivityChanges: changes ?? const Stream.empty(),
    beginWork: (title) async => work.add('begin $title'),
    endWork: () async => work.add('end'),
    idleTimeout: idleTimeout,
  );

  setUp(() async {
    requests.clear();
    gates.clear();
    work.clear();
    active = 0;
    peak = 0;
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    base = 'http://${server.address.host}:${server.port}';
    server.listen((request) async {
      requests.add(request);
      active++;
      if (active > peak) peak = active;
      final response = request.response;
      try {
        final path = request.uri.path;
        final gate = gates[path];
        if (gate != null) await gate.future;
        if (path.startsWith('/redirect/')) {
          final remaining = int.parse(request.uri.pathSegments.last);
          await response.redirect(
            Uri.parse(
              remaining == 1 ? '/one.mp3' : '/redirect/${remaining - 1}',
            ),
          );
          return;
        } else if (path.startsWith('/missing')) {
          response.statusCode = 404;
        } else if (path.startsWith('/page')) {
          response.headers.contentType = ContentType.html;
          response.write('<html></html>');
        } else if (path.startsWith('/stall')) {
          response.bufferOutput = false;
          response.headers.contentType = ContentType('audio', 'mpeg');
          response.contentLength = _audio.length;
          response.add(_audio.sublist(0, 1000));
          await response.flush();
          await Completer<void>().future.timeout(
            const Duration(seconds: 3),
            onTimeout: () {},
          );
        } else {
          final ignoreRange = path.startsWith('/norange');
          final range = request.headers.value('range');
          final match = RegExp(r'bytes=(\d+)-').firstMatch(range ?? '');
          response.headers.contentType = ContentType('audio', 'mpeg');
          if (match != null && !ignoreRange) {
            final start = int.parse(match.group(1)!);
            if (start >= _audio.length) {
              response.statusCode = 416;
              response.headers.set('content-range', 'bytes */${_audio.length}');
            } else {
              response.statusCode = 206;
              response.headers.set(
                'content-range',
                'bytes $start-${_audio.length - 1}/${_audio.length}',
              );
              response.contentLength = _audio.length - start;
              response.add(_audio.sublist(start));
            }
          } else {
            response.contentLength = _audio.length;
            response.add(_audio);
          }
        }
        await response.close();
      } on Object {
        // The client went away.
      } finally {
        active--;
      }
    });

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
    root = await Directory.systemTemp.createTemp('podcast_downloads_');
  });

  tearDown(() async {
    for (final gate in gates.values) {
      if (!gate.isCompleted) gate.complete();
    }
    await server.close(force: true);
    await podcastDb.close();
    await progressDb.close();
    if (await root.exists()) await root.delete(recursive: true);
  });

  test('downloads an enclosure through six redirects', () async {
    final one = episode('a', '/redirect/6');
    await database.saveFeed(show, [one], markNew: false);
    final downloads = make();
    await downloads.enqueue(one);
    expect(
      (await _settled(downloads, one.id)).phase,
      PodcastDownloadPhase.done,
    );
    expect(requests, hasLength(7));
    expect(await (await downloads.fileFor(one)).readAsBytes(), _audio);
  });

  test('downloads to the show folder through a part file', () async {
    final one = episode('a', '/audio/one.mp3');
    await database.saveFeed(show, [one], markNew: false);
    final downloads = make();
    await downloads.enqueue(one);
    final state = await _settled(downloads, one.id);

    expect(state.phase, PodcastDownloadPhase.done);
    final file = await downloads.fileFor(one);
    expect(
      file.path,
      '${root.path}/podcasts/${podcastShowHash(show.id)}/'
      '${podcastEpisodeHash(one.id)}.mp3',
    );
    expect(state.path, file.path);
    expect(await file.readAsBytes(), _audio);
    expect(await File('${file.path}.part').exists(), isFalse);
    final record = (await database.episode(one.id))!;
    expect(record.downloadState, 'done');
    expect(record.downloadedPath, file.path);
    expect(await downloads.downloadedPath(one.id), file.path);
    expect(await downloads.sizeOnDisk(), _audio.length);
    expect(work, ['begin Episode a', 'end']);
    expect(requests.single.headers.value('user-agent'), podcastUserAgent);
  });

  test('the extension follows the mime type when the link has none', () {
    expect(
      podcastFileExtension(episode('x', '/stream', mime: 'audio/mp4')),
      'm4a',
    );
    expect(podcastFileExtension(episode('x', '/a.opus?x=1')), 'opus');
    expect(podcastFileExtension(episode('x', '/stream')), 'mp3');
  });

  test('a part file resumes with a range request', () async {
    final one = episode('a', '/audio/one.mp3');
    final downloads = make();
    final file = await downloads.fileFor(one);
    await file.parent.create(recursive: true);
    await File('${file.path}.part').writeAsBytes(_audio.sublist(0, 1500));

    await downloads.enqueue(one);
    final state = await _settled(downloads, one.id);
    expect(state.phase, PodcastDownloadPhase.done);
    expect(requests.single.headers.value('range'), 'bytes=1500-');
    expect(await file.readAsBytes(), _audio);
  });

  test('a server that ignores the range starts over', () async {
    final one = episode('a', '/norange/one.mp3');
    final downloads = make();
    final file = await downloads.fileFor(one);
    await file.parent.create(recursive: true);
    await File('${file.path}.part').writeAsBytes(List.filled(1500, 9));

    await downloads.enqueue(one);
    expect(
      (await _settled(downloads, one.id)).phase,
      PodcastDownloadPhase.done,
    );
    expect(await file.readAsBytes(), _audio);
  });

  test('a complete part file answered 416 is finished', () async {
    final one = episode('a', '/audio/one.mp3');
    final downloads = make();
    final file = await downloads.fileFor(one);
    await file.parent.create(recursive: true);
    await File('${file.path}.part').writeAsBytes(_audio);

    await downloads.enqueue(one);
    expect(
      (await _settled(downloads, one.id)).phase,
      PodcastDownloadPhase.done,
    );
    expect(await file.readAsBytes(), _audio);
  });

  test('cancel stops a running download and deletes its part', () async {
    final one = episode('a', '/stall/one.mp3');
    final downloads = make();
    await downloads.enqueue(one);
    final state = downloads.stateOf(one.id);
    while (state.value.phase != PodcastDownloadPhase.running) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
    await downloads.cancel(one.id);
    await downloads.whenIdle();
    expect(state.value, PodcastDownloadState.none);
    final file = await downloads.fileFor(one);
    expect(await file.exists(), isFalse);
    expect(await File('${file.path}.part').exists(), isFalse);
    expect(work.last, 'end');
  });

  for (final pause in [false, true]) {
    test(
      'cancel frees the slot before headers arrive (Wi-Fi pause: $pause)',
      () async {
        final changes = StreamController<List<ConnectivityResult>>.broadcast(
          sync: true,
        );
        addTearDown(changes.close);
        final downloads = make(changes: changes.stream)
          ..networkMode = 'wifi_only';
        const path = '/gated/one.mp3';
        final gate = gates[path] = Completer<void>();
        final one = episode('one', path);
        await downloads.enqueue(one);
        while (requests.isEmpty) {
          await Future<void>.delayed(const Duration(milliseconds: 5));
        }
        if (pause) changes.add([ConnectivityResult.mobile]);
        await downloads.cancel(one.id);
        try {
          await downloads.whenIdle().timeout(const Duration(seconds: 1));
        } finally {
          gate.complete();
          await downloads.whenIdle();
        }
        expect(requests, hasLength(1));
        expect(downloads.current(one.id), PodcastDownloadState.none);
        expect(work.last, 'end');
      },
    );
  }

  test('two retries of a missing file queue one cancellable episode', () async {
    final downloads = make(
      connectivity: () async => [ConnectivityResult.mobile],
    );
    final one = episode('one', '/one.mp3');
    await downloads.enqueue(one);
    await downloads.whenIdle();
    await (await downloads.fileFor(one)).delete();
    downloads.networkMode = 'wifi_only';
    await Future.wait([downloads.enqueue(one), downloads.enqueue(one)]);
    await downloads.cancel(one.id);
    downloads.networkMode = 'any';
    await downloads.whenIdle();
    expect(requests, hasLength(1));
    expect(downloads.current(one.id), PodcastDownloadState.none);
  });

  test('a stalled body releases the slot and keeps the partial file', () async {
    final one = episode('one', '/stall/one.mp3');
    final downloads = make(idleTimeout: const Duration(milliseconds: 100));
    await downloads.enqueue(one);
    final state = await _settled(downloads, one.id);
    expect(state.failure, PodcastDownloadFailure.network);
    expect(state.received, 1000);
    final file = await downloads.fileFor(one);
    expect(await File('${file.path}.part').length(), 1000);
  });

  test('failures carry their kind', () async {
    final missing = episode('m', '/missing/x.mp3');
    final page = episode('p', '/page/x.mp3');
    final downloads = make();
    await downloads.enqueue(missing);
    await downloads.enqueue(page);
    await downloads.whenIdle();
    final missingState = downloads.stateOf(missing.id).value;
    expect(missingState.phase, PodcastDownloadPhase.failed);
    expect(missingState.failure, PodcastDownloadFailure.httpStatus);
    expect(missingState.status, 404);
    final pageState = downloads.stateOf(page.id).value;
    expect(pageState.failure, PodcastDownloadFailure.notAudio);
  });

  test('a connection cut short fails as network and keeps the part', () async {
    final raw = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(raw.close);
    raw.listen((socket) async {
      await socket.first;
      socket.add(
        'HTTP/1.1 200 OK\r\nContent-Type: audio/mpeg\r\n'
                'Content-Length: ${_audio.length}\r\n\r\n'
            .codeUnits,
      );
      socket.add(_audio.sublist(0, 700));
      await socket.flush();
      socket.destroy();
    });
    final cut = PodcastEpisode(
      id: podcastEpisodeId(show.id, 'cut'),
      showId: show.id,
      guid: 'cut',
      title: 'Cut',
      audioUrl: 'http://${raw.address.host}:${raw.port}/cut.mp3',
    );
    final downloads = make();
    await downloads.enqueue(cut);
    final state = await _settled(downloads, cut.id);
    expect(state.phase, PodcastDownloadPhase.failed);
    expect(state.failure, PodcastDownloadFailure.network);
    final part = File('${(await downloads.fileFor(cut)).path}.part');
    expect(await part.length(), 700);
  });

  test('at most two run at a time', () async {
    final episodes = [
      for (var i = 0; i < 4; i++) episode('e$i', '/gated$i/e.mp3'),
    ];
    for (var i = 0; i < 4; i++) {
      gates['/gated$i/e.mp3'] = Completer<void>();
    }
    final downloads = make();
    for (final item in episodes) {
      await downloads.enqueue(item);
    }
    while (requests.length < 2) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
    await Future<void>.delayed(const Duration(milliseconds: 100));
    expect(
      requests.map((request) => request.uri.path),
      unorderedEquals(['/gated0/e.mp3', '/gated1/e.mp3']),
    );
    expect(
      episodes.skip(2).map((episode) => downloads.current(episode.id).phase),
      everyElement(PodcastDownloadPhase.queued),
    );
    for (final gate in gates.values) {
      gate.complete();
    }
    await downloads.whenIdle();
    expect(peak, 2);
    expect(
      episodes.map((e) => downloads.stateOf(e.id).value.phase),
      everyElement(PodcastDownloadPhase.done),
    );
  });

  test('cancelling during a Wi-Fi check releases all idle waiters', () async {
    final checking = Completer<void>();
    final network = Completer<List<ConnectivityResult>>();
    final downloads = make(
      connectivity: () {
        checking.complete();
        return network.future;
      },
    )..networkMode = 'wifi_only';
    final one = episode('a', '/audio/one.mp3');
    final enqueue = downloads.enqueue(one);
    await checking.future;
    final idle = Future.wait([downloads.whenIdle(), downloads.whenIdle()]);
    await downloads.cancel(one.id);
    await idle.timeout(const Duration(seconds: 2));
    network.complete([ConnectivityResult.wifi]);
    await enqueue;
    expect(downloads.current(one.id), PodcastDownloadState.none);
    expect(requests, isEmpty);
    expect(work, isEmpty);
  });

  test('Wi-Fi only waits for Wi-Fi', () async {
    final changes = StreamController<List<ConnectivityResult>>.broadcast();
    addTearDown(changes.close);
    var network = [ConnectivityResult.mobile];
    final downloads = make(
      connectivity: () async => network,
      changes: changes.stream,
    )..networkMode = 'wifi_only';
    final one = episode('a', '/audio/one.mp3');
    await downloads.enqueue(one);
    await Future<void>.delayed(const Duration(milliseconds: 50));
    final state = downloads.stateOf(one.id);
    expect(state.value.phase, PodcastDownloadPhase.queued);
    expect(state.value.waitingForWifi, isTrue);
    expect(requests, isEmpty);

    network = [ConnectivityResult.wifi];
    changes.add(network);
    await downloads.whenIdle();
    expect(state.value.phase, PodcastDownloadPhase.done);
  });

  test('removePlayed deletes only finished episodes', () async {
    final heard = episode('h', '/audio/h.mp3');
    final open = episode('o', '/audio/o.mp3');
    await database.saveFeed(show, [heard, open], markNew: false);
    final downloads = make();
    await downloads.enqueue(heard);
    await downloads.enqueue(open);
    await downloads.whenIdle();
    await progress.setFinished(
      mediaId: heard.id,
      kind: MediaKind.episode,
      collectionId: show.id,
      finished: true,
    );
    await progress.save(
      mediaId: open.id,
      kind: MediaKind.episode,
      collectionId: show.id,
      position: const Duration(minutes: 1),
      duration: const Duration(minutes: 30),
    );

    expect(await downloads.removePlayed(), 1);
    expect(await (await downloads.fileFor(heard)).exists(), isFalse);
    expect(await (await downloads.fileFor(open)).exists(), isTrue);
    expect(downloads.stateOf(heard.id).value.phase, PodcastDownloadPhase.none);
    expect((await database.episode(heard.id))!.downloadState, isNull);
  });

  test('a new instance restores finished and queued downloads', () async {
    final done = episode('d', '/audio/d.mp3');
    final queued = episode('q', '/audio/q.mp3');
    await database.saveFeed(show, [done, queued], markNew: false);
    final first = make();
    await first.enqueue(done);
    await first.whenIdle();
    await database.setDownload(queued.id, state: 'queued');

    final second = make();
    await second.load();
    await second.whenIdle();
    expect(second.stateOf(done.id).value.phase, PodcastDownloadPhase.done);
    expect(second.stateOf(queued.id).value.phase, PodcastDownloadPhase.done);
    expect(requests, hasLength(2));
  });

  test('a download is found again after the app folder moved', () async {
    final one = episode('1', '/one.mp3');
    await database.saveFeed(show, [one], markNew: false);
    final before = make();
    await before.enqueue(one);
    await before.whenIdle();
    final old = (await database.episode(one.id))!.downloadedPath!;

    final moved = await Directory.systemTemp.createTemp('podcast_moved_');
    addTearDown(() => moved.delete(recursive: true));
    await root.delete(recursive: true);
    root = moved;
    final present = await make().fileFor(one);
    await present.parent.create(recursive: true);
    await present.writeAsBytes(_audio);

    final after = make();
    await after.load();
    expect(after.current(one.id).path, present.path);
    expect((await database.episode(one.id))!.downloadedPath, present.path);

    // A file that is gone there as well is forgotten.
    await present.delete();
    await database.setDownload(one.id, state: 'done', path: old);
    final gone = make();
    await gone.load();
    expect(gone.current(one.id).phase, PodcastDownloadPhase.none);
    expect((await database.episode(one.id))!.downloadState, isNull);
  });

  test('downloads on a missing drive are kept for its return', () async {
    final one = episode('1', '/one.mp3');
    await database.saveFeed(show, [one], markNew: false);
    final drive = Directory('${root.path}/drive');
    final path = '${drive.path}/Example Show/Episode.mp3';
    await database.setDownload(one.id, state: 'done', path: path);
    final away = make();
    await away.load();
    expect(away.current(one.id).phase, PodcastDownloadPhase.none);
    expect((await database.episode(one.id))!.downloadedPath, path);

    await File(path).create(recursive: true);
    final back = make();
    await back.load();
    expect(back.current(one.id).path, path);

    await File(path).delete();
    final deleted = make();
    await deleted.load();
    expect((await database.episode(one.id))!.downloadState, isNull);
  });

  group('a chosen folder', () {
    late Directory chosen;

    setUp(() async {
      chosen = await Directory.systemTemp.createTemp('podcast_folder_');
    });

    tearDown(() async {
      if (await chosen.exists()) await chosen.delete(recursive: true);
    });

    for (final cancel in [false, true]) {
      test('Wi-Fi loss during the final copy (cancel: $cancel)', () async {
        final changes = StreamController<List<ConnectivityResult>>.broadcast(
          sync: true,
        );
        addTearDown(changes.close);
        final placing = Completer<void>();
        final release = Completer<void>();
        final tree = _TreeWriter()
          ..beforePlace = () {
            if (!placing.isCompleted) placing.complete();
            return release.future;
          };
        final downloads = make(changes: changes.stream, folderWriter: tree)
          ..networkMode = 'wifi_only'
          ..folder = 'content://storage/tree/test';
        final one = episode('one', '/audio/one.mp3');
        await database.saveFeed(show, [one], markNew: false);
        await downloads.enqueue(one);
        await placing.future.timeout(const Duration(seconds: 2));
        changes.add([ConnectivityResult.mobile]);
        if (cancel) await downloads.cancel(one.id);
        release.complete();
        await downloads.whenIdle();
        expect(requests, hasLength(1));
        expect(tree.files, hasLength(cancel ? 0 : 1));
        expect(
          downloads.current(one.id).phase,
          cancel ? PodcastDownloadPhase.none : PodcastDownloadPhase.done,
        );
        expect(
          (await database.episode(one.id))!.downloadedPath,
          cancel ? isNull : isNotNull,
        );
      });
    }

    test('takes finished files by show and episode title', () async {
      final one = episode('a', '/audio/one.mp3');
      final two = PodcastEpisode(
        id: podcastEpisodeId(show.id, 'b'),
        showId: show.id,
        guid: 'b',
        title: 'Episode a',
        audioUrl: '$base/audio/two.mp3',
      );
      await database.saveFeed(show, [one, two], markNew: false);
      final downloads = make()..folder = chosen.path;
      await downloads.enqueue(one);
      await downloads.enqueue(two);
      await downloads.whenIdle();

      final first = '${chosen.path}/Example Show/Episode a.mp3';
      final second = '${chosen.path}/Example Show/Episode a (2).mp3';
      final paths = {
        downloads.stateOf(one.id).value.path,
        downloads.stateOf(two.id).value.path,
      };
      expect(paths, {first, second});
      expect(await File(first).readAsBytes(), _audio);
      expect(await (await downloads.fileFor(one)).exists(), isFalse);
      final saved = (await database.episode(one.id))!.downloadedPath!;
      expect(await downloads.downloadedPath(one.id), saved);
      expect(await downloads.sizeOnDisk(), _audio.length * 2);

      await downloads.remove(one);
      expect(await File(saved).exists(), isFalse);
      expect(await downloads.sizeOnDisk(), _audio.length);
    });

    test('an empty folder keeps files in the app', () async {
      final one = episode('a', '/audio/one.mp3');
      await database.saveFeed(show, [one], markNew: false);
      final downloads = make()
        ..folder = chosen.path
        ..folder = '';
      await downloads.enqueue(one);
      final state = await _settled(downloads, one.id);
      expect(state.path, (await downloads.fileFor(one)).path);
      expect(chosen.listSync(), isEmpty);
    });

    test('unfollowing deletes the files saved there', () async {
      final one = episode('a', '/audio/one.mp3');
      await database.saveFeed(show, [one], markNew: false);
      final downloads = make()..folder = chosen.path;
      await downloads.enqueue(one);
      final path = (await _settled(downloads, one.id)).path!;

      await downloads.removeShow(show.id);
      expect(await File(path).exists(), isFalse);
    });

    test('a storage tree keeps the content URI it gives', () async {
      final one = episode('a', '/audio/one.mp3', mime: 'audio/mpeg');
      await database.saveFeed(show, [one], markNew: false);
      final tree = _TreeWriter();
      const folder = 'content://storage/tree/primary%3APodcasts';
      final downloads = make(folderWriter: tree)..folder = folder;
      await downloads.enqueue(one);
      final state = await _settled(downloads, one.id);

      final uri = '$folder/document/Example Show%2FEpisode a.mp3';
      expect(state.path, uri);
      expect(tree.placed, ['Example Show/Episode a.mp3 audio/mpeg']);
      expect((await database.episode(one.id))!.downloadedPath, uri);
      expect(await downloads.downloadedPath(one.id), uri);

      final again = make(folderWriter: tree);
      await again.load();
      expect(again.stateOf(one.id).value.path, uri);
      expect(again.stateOf(one.id).value.received, _audio.length);

      await again.remove(one);
      expect(tree.files, isEmpty);
    });

    test('a folder that refuses the file leaves it in the app', () async {
      final one = episode('a', '/audio/one.mp3');
      await database.saveFeed(show, [one], markNew: false);
      final tree = _TreeWriter()..refuse = true;
      final downloads = make(folderWriter: tree)..folder = 'content://gone';
      await downloads.enqueue(one);
      final state = await _settled(downloads, one.id);
      expect(state.phase, PodcastDownloadPhase.done);
      expect(state.path, (await downloads.fileFor(one)).path);
      expect(await File(state.path!).readAsBytes(), _audio);
    });
  });

  group('podcastFolderInLibrary', () {
    test('matches the library folder and folders inside it', () {
      expect(podcastFolderInLibrary('/music', ['/music']), isTrue);
      expect(podcastFolderInLibrary('/music/shows', ['/music/']), isTrue);
      expect(podcastFolderInLibrary('/musicals', ['/music']), isFalse);
      expect(podcastFolderInLibrary('/data', ['', '/music']), isFalse);
    });

    test('reads a storage tree as the device path it names', () {
      const tree =
          'content://com.android.externalstorage.documents/tree/'
          'primary%3AMusic%2FShows';
      expect(podcastFolderPath(tree), '/storage/emulated/0/Music/Shows');
      expect(
        podcastFolderInLibrary(tree, ['/storage/emulated/0/Music']),
        isTrue,
      );
      expect(
        podcastFolderInLibrary(
          'content://com.android.externalstorage.documents/tree/'
          '1A2B-3C4D%3APodcasts',
          [
            'content://com.android.externalstorage.documents/tree/'
                'primary%3APodcasts',
          ],
        ),
        isFalse,
      );
    });
  });
}
