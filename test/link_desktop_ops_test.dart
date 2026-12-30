import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/models/download_item.dart';
import 'package:mornye/models/track.dart';
import 'package:mornye/services/link/desktop/link_arriving_files.dart';
import 'package:mornye/services/link/desktop/link_catalog_index.dart';
import 'package:mornye/services/link/desktop/link_desktop_ops.dart';
import 'package:mornye/services/link/desktop/link_player.dart';
import 'package:mornye/services/link/link_host_router.dart';
import 'package:mornye/services/link/link_protocol.dart';
import 'package:mornye/services/playable_media.dart';

import 'support/link_desktop_fakes.dart';

void main() {
  late FakeLinkPlayer player;
  late FakeLinkDownloads downloads;
  late List<DownloadItem> items;
  late List<String> opened;
  late DesktopLinkCatalogIndex? index;
  late int now;
  late String received;
  late LinkHostRouter router;
  late LinkDesktopOps ops;
  late bool autoplay;
  late bool autoMix;

  final songs = [
    catalogSong('l:a'),
    catalogSong('l:b'),
    catalogSong('d:c'),
    catalogSong('l:d'),
  ];

  setUp(() {
    player = FakeLinkPlayer();
    downloads = FakeLinkDownloads();
    items = [];
    opened = [];
    index = DesktopLinkCatalogIndex(
      serverId: 'srv',
      songs: songs,
      covers: const {
        'l:a': '/covers/a.jpg',
        'd:c': 'https://example.com/c.jpg',
      },
    );
    now = 1000;
    received = '';
    autoplay = false;
    autoMix = false;
    router = LinkHostRouter();
    ops = LinkDesktopOps(
      player: player,
      downloads: downloads,
      downloadItems: () => items,
      openUrl: (url) async => opened.add(url),
      index: () => index,
      desktopName: () => 'Studio',
      deviceName: (id) => 'Phone $id',
      receivedDir: () => received,
      autoplay: () => autoplay,
      autoMix: () => autoMix,
      setAutoplay: (enabled) => autoplay = enabled,
      setAutoMix: (enabled) => autoMix = enabled,
      nowMs: () => now,
    )..register(router);
  });

  Future<Object?> call(
    String op, [
    Map<String, dynamic> args = const {},
    String deviceId = 'p1',
  ]) => router.dispatch(
    LinkRequest(requestId: 'r', op: op, deviceId: deviceId, args: args),
  );

  Matcher linkError(String code) =>
      isA<LinkException>().having((error) => error.code, 'code', code);

  LinkPlayerSnapshot snapshot({
    List<LinkPlayerItem>? queue,
    int index = 1,
    bool playing = true,
    int positionMs = 42000,
  }) => LinkPlayerSnapshot(
    queue: queue ?? [playerItem('a'), playerItem('b'), playerItem('x')],
    index: index,
    playing: playing,
    positionMs: positionMs,
    shuffle: true,
    repeat: LinkRepeatMode.all,
    volume: 0.5,
    updatedMs: 900,
  );

  test('registers every L2 op', () {
    for (final op in [
      LinkOps.state,
      LinkOps.command,
      LinkOps.handoffPlay,
      LinkOps.handoffAppend,
      LinkOps.handoffCurrent,
      LinkOps.queueAdd,
      LinkOps.downloads,
      LinkOps.open,
      LinkOps.resolve,
      LinkOps.getPlayQueue,
      LinkOps.savePlayQueue,
    ]) {
      expect(router.handles(op), isTrue, reason: op);
    }
  });

  test('state maps the desktop player with catalog ids', () async {
    player.current = snapshot();
    final json = await call(LinkOps.state) as Map<String, dynamic>;
    expect(json['playing'], isTrue);
    expect(json['positionMs'], 42000);
    expect(json['updatedMs'], 900);
    expect(json['index'], 1);
    expect(json['shuffle'], isTrue);
    expect(json['repeat'], 'all');
    expect(json['volume'], 0.5);
    expect(json['durationMs'], 200000);
    final track = json['track'] as Map<String, dynamic>;
    expect(track['title'], 'Title b');
    expect(track['songId'], 'l:b');
    expect(track['serverId'], 'srv');
    expect(track['matchKey'], 'title b|artist b');
    final queue = json['queue'] as List;
    expect(queue, hasLength(3));
    expect((queue.last as Map).containsKey('songId'), isFalse);
  });

  test('state retains its queue refs until entries or catalog change', () {
    final queue = [playerItem('a'), playerItem('b')];
    player.current = snapshot(queue: queue);
    final first = ops.state();
    player.current = snapshot(queue: queue, positionMs: 48000, playing: false);
    autoplay = true;
    autoMix = true;
    final next = ops.state();
    expect(identical(next.queue, first.queue), isTrue);
    expect(identical(next.track, next.queue[1]), isTrue);
    expect(next.positionMs, 48000);
    expect(next.playing, isFalse);
    expect(next.autoplay, isTrue);
    expect(next.autoMix, isTrue);
    queue[0] = const LinkPlayerItem(
      id: 'a',
      path: '/edited.flac',
      title: 'Edited',
      artist: 'Artist',
    );
    final edited = ops.state();
    expect(edited.queue.first.title, 'Edited');
    expect(identical(edited.queue, next.queue), isFalse);
    index = DesktopLinkCatalogIndex(
      serverId: 'new-server',
      songs: [
        const LinkCatalogSong(
          id: 'l:new',
          path: '/edited.flac',
          title: 'Edited',
          artist: 'Artist',
          album: 'Catalog album',
          durationMs: 12345,
          isrc: 'EXAMPLE123',
        ),
      ],
    );
    final cataloged = ops.state();
    expect(cataloged.queue.first.songId, 'l:new');
    expect(cataloged.queue.first.serverId, 'new-server');
    expect(cataloged.queue.first.album, 'Catalog album');
    expect(cataloged.queue.first.durationMs, 12345);
    expect(cataloged.queue.first.isrc, 'EXAMPLE123');
    expect(first.queue.first.title, 'Title a');
    expect(() => cataloged.queue.clear(), throwsUnsupportedError);
  });

  test(
    'handoff adopts playback modes and reports automation changes',
    () async {
      final reply = await call(LinkOps.handoffPlay, {
        'queue': [
          {'title': 'Title a', 'artist': 'Artist a'},
        ],
        'shuffle': true,
        'repeat': 'all',
        'autoplay': true,
        'autoMix': true,
      });
      expect(reply, containsPair('resolved', 1));
      expect(player.playedShuffle, isTrue);
      expect(player.calls, contains('repeat:all'));
      expect(ops.state().autoplay, isTrue);
      expect(ops.state().autoMix, isTrue);
      await call(LinkOps.command, {
        'action': LinkActions.autoplay,
        'args': {'enabled': false},
      });
      await call(LinkOps.command, {
        'action': LinkActions.autoMix,
        'args': {'enabled': false},
      });
      expect(ops.state().autoplay, isFalse);
      expect(ops.state().autoMix, isFalse);
    },
  );

  test('state sends a window of 200 around the current entry', () {
    final queue = [for (var i = 0; i < 500; i++) playerItem('q$i')];
    player.current = snapshot(queue: queue, index: 450);
    final state = ops.state();
    expect(state.queue, hasLength(LinkPlayerState.maxQueue));
    expect(state.queue.first.title, 'Title q300');
    expect(state.index, 150);
    expect(state.track!.title, 'Title q450');
  });

  group('command', () {
    setUp(() => player.current = snapshot());

    test('runs transport commands', () async {
      for (final command in [
        {'action': 'play'},
        {'action': 'pause'},
        {'action': 'toggle'},
        {'action': 'next'},
        {'action': 'previous'},
        {
          'action': 'seek',
          'args': {'positionMs': 5000},
        },
        {
          'action': 'volume',
          'args': {'value': 1.5},
        },
        {
          'action': 'shuffle',
          'args': {'enabled': false},
        },
        {
          'action': 'repeat',
          'args': {'mode': 'one'},
        },
        {
          'action': 'jump',
          'args': {'index': 2},
        },
      ]) {
        expect(await call(LinkOps.command, command), {'ok': true});
      }
      expect(player.calls, [
        'play',
        'pause',
        'pause',
        'next',
        'previous',
        'seek:5000',
        'volume:1.0',
        'shuffle:false',
        'repeat:one',
        'jump:2',
      ]);
    });

    test('rejects bad commands as invalid', () async {
      await expectLater(call(LinkOps.command), throwsA(linkError('invalid')));
      await expectLater(
        call(LinkOps.command, {'action': 'dance'}),
        throwsA(linkError('invalid')),
      );
      await expectLater(
        call(LinkOps.command, {'action': 'seek'}),
        throwsA(linkError('invalid')),
      );
      await expectLater(
        call(LinkOps.command, {
          'action': 'jump',
          'args': {'index': 3},
        }),
        throwsA(linkError('invalid')),
      );
      expect(player.calls, isEmpty);
    });

    test('moves and removes queue entries of the window', () async {
      final queue = [for (var i = 0; i < 500; i++) playerItem('q$i')];
      player.current = snapshot(queue: queue, index: 450);
      // The window starts at entry 300.
      await call(LinkOps.command, {
        'action': 'move',
        'args': {'from': 160, 'to': 151},
      });
      await call(LinkOps.command, {
        'action': 'remove',
        'args': {'index': 152},
      });
      expect(player.calls, ['move:460:451', 'remove:452']);
    });

    test('removes several entries of one window at once', () async {
      final queue = [for (var i = 0; i < 500; i++) playerItem('q$i')];
      player.current = snapshot(queue: queue, index: 450);
      // The window starts at entry 300; its 150 is the current song.
      await call(LinkOps.command, {
        'action': 'remove',
        'args': {
          'indexes': [151, 150, 199, 151],
        },
      });
      expect(player.calls, ['remove:451,499']);
      await expectLater(
        call(LinkOps.command, {
          'action': 'remove',
          'args': {
            'indexes': [150, 200],
          },
        }),
        throwsA(linkError('invalid')),
      );
      expect(player.calls, ['remove:451,499']);
    });

    test('keeps the current song and the window bounds', () async {
      for (final args in [
        {'index': 1},
        {'index': 3},
      ]) {
        await expectLater(
          call(LinkOps.command, {'action': 'remove', 'args': args}),
          throwsA(linkError('invalid')),
        );
      }
      await expectLater(
        call(LinkOps.command, {
          'action': 'move',
          'args': {'from': 0, 'to': 3},
        }),
        throwsA(linkError('invalid')),
      );
      expect(player.calls, isEmpty);
    });

    test('play_queue plays the handed-off queue', () async {
      await call(LinkOps.command, {
        'action': 'play_queue',
        'args': {
          'queue': [
            {'title': 'Title b', 'artist': 'Artist b', 'durationMs': 200000},
          ],
          'index': 0,
          'positionMs': 1000,
        },
      });
      expect(player.playedQueue!.single.id, 'b');
    });
  });

  group('handoff/play', () {
    test('plays the resolved songs from the requested entry', () async {
      final result = await call(LinkOps.handoffPlay, {
        'queue': [
          {'title': 'Title a', 'artist': 'Artist a', 'durationMs': 200000},
          {'title': 'Missing', 'artist': 'Nobody'},
          {'songId': 'd:c', 'serverId': 'srv', 'title': 'Title c'},
          {'title': 'Title d', 'artist': 'Artist d', 'durationMs': 200900},
        ],
        'index': 2,
        'positionMs': 61000,
        'playing': false,
      });
      expect(result, {
        'resolved': 3,
        'missing': [1],
        'handoffId': isA<String>(),
      });
      expect(player.playedQueue!.map((media) => media.id), ['a', 'c', 'd']);
      expect(player.playedQueue!.first.source, '/music/a.flac');
      expect(
        player.playedQueue!.first.artUri,
        Uri.file('/covers/a.jpg').toString(),
      );
      // A downloaded song's web cover shows as it is.
      expect(player.playedQueue![1].artUri, 'https://example.com/c.jpg');
      expect(player.playedIndex, 1);
      expect(player.playedPosition, const Duration(seconds: 61));
      expect(player.playedPlaying, isFalse);
    });

    test('starts at the next resolved entry from the start', () async {
      await call(LinkOps.handoffPlay, {
        'queue': [
          {'title': 'Title a', 'artist': 'Artist a'},
          {'title': 'Missing', 'artist': 'Nobody'},
          {'title': 'Title b', 'artist': 'Artist b'},
        ],
        'index': 1,
        'positionMs': 61000,
      });
      expect(player.playedIndex, 1);
      expect(player.playedPosition, Duration.zero);
      expect(player.playedPlaying, isTrue);
    });

    test('nothing resolved plays nothing', () async {
      final result = await call(LinkOps.handoffPlay, {
        'queue': [
          {'title': 'Missing', 'artist': 'Nobody'},
        ],
      });
      expect(result, {
        'resolved': 0,
        'missing': [0],
      });
      expect(player.calls, isEmpty);
    });

    test('needs a catalog and a queue', () async {
      await expectLater(
        call(LinkOps.handoffPlay),
        throwsA(linkError('invalid')),
      );
      index = null;
      await expectLater(
        call(LinkOps.handoffPlay, {'queue': <Object?>[]}),
        throwsA(linkError('unavailable')),
      );
    });

    test('check only reports what is missing', () async {
      final result = await call(LinkOps.handoffPlay, {
        'queue': [
          {'title': 'Title a', 'artist': 'Artist a'},
          {'title': 'Missing', 'artist': 'Nobody'},
        ],
        'check': true,
      });
      expect(result, {
        'resolved': 1,
        'missing': [1],
      });
      expect(player.calls, isEmpty);
    });
  });

  group('songs of a network source', () {
    late List<String> asked;
    late Future<PlayableMedia?> Function(TrackRef ref) lookup;

    setUp(() {
      asked = [];
      lookup = (ref) async {
        asked.add(ref.title);
        return PlayableMedia(
          id: 'row',
          source: 'network://source/song.flac',
          title: ref.title,
          artist: ref.artist,
          album: '',
        );
      };
      LinkDesktopOps(
        player: player,
        downloads: downloads,
        downloadItems: () => items,
        openUrl: (url) async {},
        index: () => index,
        desktopName: () => 'Studio',
        networkPlayable: (ref) => lookup(ref),
      ).register(router);
    });

    test('plays a song the catalog index lacks from the Library', () async {
      final result = await call(LinkOps.handoffPlay, {
        'queue': [
          {'title': 'On a network source', 'artist': 'Nobody'},
        ],
      });
      expect(result, containsPair('missing', isEmpty));
      expect(result, containsPair('resolved', 1));
      expect(player.playedQueue!.single.source, 'network://source/song.flac');
      expect(asked, ['On a network source']);
    });

    test('asks only for songs the catalog does not have', () async {
      await call(LinkOps.handoffPlay, {
        'queue': [
          {'title': 'Title a', 'artist': 'Artist a'},
          {'title': 'On a network source', 'artist': 'Nobody'},
        ],
      });
      expect(player.playedQueue!.length, 2);
      expect(asked, ['On a network source']);
    });

    test('a failed lookup leaves the song missing', () async {
      lookup = (ref) async => throw StateError('database closed');
      final result = await call(LinkOps.handoffPlay, {
        'queue': [
          {'title': 'On a network source', 'artist': 'Nobody'},
        ],
      });
      expect(result, {
        'resolved': 0,
        'missing': [0],
      });
    });
  });

  group('songs a phone uploaded', () {
    const fileId = '0123456789abcdef0123456789abcdef';
    late Directory dir;

    setUp(() async {
      dir = await Directory.systemTemp.createTemp('link_received_');
      received = dir.path;
      await File('${dir.path}/$fileId.flac').writeAsBytes([1]);
      // Partial uploads and foreign names are not songs.
      await File('${dir.path}/.$fileId.flac.1a2b.part').writeAsBytes([1]);
      await File('${dir.path}/notes.txt').writeAsBytes([1]);
    });

    tearDown(() => dir.delete(recursive: true));

    Map<String, dynamic> phoneSong(String title, {String? id = fileId}) => {
      'title': title,
      'artist': 'Phone',
      'album': 'Pocket',
      'durationMs': 180000,
      'fileId': ?id,
    };

    test('play from the uploaded file when the Library lacks them', () async {
      final result = await call(LinkOps.handoffPlay, {
        'queue': [
          phoneSong('Only on the phone'),
          phoneSong('Not sent', id: 'ffffffffffffffffffffffffffffffff'),
          {'title': 'Title b', 'artist': 'Artist b'},
        ],
        'index': 0,
        'positionMs': 5000,
      });
      expect(result, containsPair('missing', [1]));
      final first = player.playedQueue!.first;
      expect(first.source, '${dir.path}/$fileId.flac');
      expect(first.title, 'Only on the phone');
      expect(first.album, 'Pocket');
      expect(first.duration, const Duration(minutes: 3));
      expect(first.artUri, isNull);
      expect(player.playedQueue!.last.id, 'b');
      expect(player.playedPosition, const Duration(seconds: 5));
    });

    test('uploaded songs carry the cover their phone listed', () async {
      const other = 'eeeeeeeeeeeeeeeeeeeeeeeeeeeeeeee';
      await File('${dir.path}/$other.flac').writeAsBytes([1]);
      final asked = <Set<String>>[];
      LinkDesktopOps(
        player: player,
        downloads: downloads,
        downloadItems: () => items,
        openUrl: (url) async {},
        index: () => index,
        desktopName: () => 'Studio',
        receivedDir: () => received,
        phoneCovers: (fileIds) async {
          asked.add(fileIds);
          return {fileId: '/phones/covers/cover.jpg'};
        },
      ).register(router);

      await call(LinkOps.handoffPlay, {
        'queue': [
          phoneSong('With a cover'),
          phoneSong('Without one', id: other),
          {'title': 'Title b', 'artist': 'Artist b'},
        ],
      });
      final queue = player.playedQueue!;
      expect(queue[0].artUri, 'file:///phones/covers/cover.jpg');
      expect(queue[1].artUri, isNull);
      // Library songs keep their own covers; only uploads are looked up.
      expect(asked, [
        {fileId, other},
      ]);
    });

    test('plays a song still arriving through its stream', () async {
      const sending = 'ffffffffffffffffffffffffffffffff';
      final streams = <String, String>{};
      final arriving = LinkArrivingFiles(
        register: (path, {required url, required done}) => streams[path] = url,
      );
      addTearDown(arriving.close);
      await File('${dir.path}/.$sending.flac.9f.part').writeAsBytes([1]);
      LinkDesktopOps(
        player: player,
        downloads: downloads,
        downloadItems: () => items,
        openUrl: (url) async {},
        index: () => index,
        desktopName: () => 'Studio',
        receivedDir: () => received,
        arriving: arriving,
      ).register(router);

      final result = await call(LinkOps.handoffPlay, {
        'queue': [phoneSong('On its way', id: sending)],
        'index': 0,
        'arriving': [
          {'name': '$sending.flac', 'size': 4000000},
          {'name': '../escape.flac', 'size': 1},
        ],
      });
      expect(result, containsPair('missing', isEmpty));
      final path = '${dir.path}${Platform.pathSeparator}$sending.flac';
      expect(player.playedQueue!.single.source, path);
      expect(streams.keys, [path]);
      expect(streams[path], startsWith('http://127.0.0.1:'));
    });

    test('the Library copy wins over an uploaded file', () async {
      await call(LinkOps.handoffPlay, {
        'queue': [
          {...phoneSong('Title a'), 'artist': 'Artist a', 'durationMs': 200000},
        ],
      });
      expect(player.playedQueue!.single.source, '/music/a.flac');
    });

    test('a smaller copy plays only where the song itself is not', () async {
      const copied = 'cccccccccccccccccccccccccccccccc';
      final copy = '${dir.path}/$copied.$linkUploadCopyExtension';
      await File(copy).writeAsBytes([1]);
      await File(
        '${dir.path}/$fileId.$linkUploadCopyExtension',
      ).writeAsBytes([1]);
      final files = await linkReceivedFiles(dir.path);
      expect(files[fileId], '${dir.path}/$fileId.flac');
      expect(files[copied], copy);

      // The check names the entries it would play from a copy.
      final result = await call(LinkOps.handoffPlay, {
        'queue': [phoneSong('The song'), phoneSong('A copy', id: copied)],
        'check': true,
      });
      expect(result, {
        'resolved': 2,
        'missing': <int>[],
        'copies': [1],
      });
    });

    test('the song on its way wins over a copy received before', () async {
      final streams = <String, String>{};
      final arriving = LinkArrivingFiles(
        register: (path, {required url, required done}) => streams[path] = url,
      );
      addTearDown(arriving.close);
      await File('${dir.path}/$fileId.flac').delete();
      await File(
        '${dir.path}/$fileId.$linkUploadCopyExtension',
      ).writeAsBytes([1]);
      LinkDesktopOps(
        player: player,
        downloads: downloads,
        downloadItems: () => items,
        openUrl: (url) async {},
        index: () => index,
        desktopName: () => 'Studio',
        receivedDir: () => received,
        arriving: arriving,
      ).register(router);

      await call(LinkOps.handoffPlay, {
        'queue': [phoneSong('Sent again')],
        'index': 0,
        'arriving': [
          {'name': '$fileId.flac', 'size': 4000000},
        ],
      });
      expect(
        player.playedQueue!.single.source,
        '${dir.path}${Platform.pathSeparator}$fileId.flac',
      );
    });

    test('append queues more songs while that handoff plays', () async {
      final started = await call(LinkOps.handoffPlay, {
        'queue': [
          {'title': 'Title a', 'artist': 'Artist a'},
        ],
      });
      final handoffId = (started! as Map)['handoffId'];
      final result = await call(LinkOps.handoffAppend, {
        'handoffId': handoffId,
        'queue': [
          phoneSong('Sent later'),
          {'title': 'Missing', 'artist': 'Nobody'},
          {'title': 'Title b', 'artist': 'Artist b'},
        ],
      });
      expect(result, {'resolved': 2});
      expect(player.appended.single.map((media) => media.title), [
        'Sent later',
        'Title b',
      ]);
      expect(player.appendedAtEnd, [true]);
    });

    test('append refuses a queue that no longer plays', () async {
      await call(LinkOps.handoffPlay, {
        'queue': [
          {'title': 'Title a', 'artist': 'Artist a'},
        ],
      });
      await expectLater(
        call(LinkOps.handoffAppend, {
          'handoffId': 'old',
          'queue': [phoneSong('Late')],
        }),
        throwsA(linkError('invalid')),
      );
      expect(player.appended, isEmpty);
    });

    test('queue/add queues the songs it has, next when asked', () async {
      final result = await call(LinkOps.queueAdd, {
        'queue': [
          phoneSong('Sent'),
          {'title': 'Missing', 'artist': 'Nobody'},
          {'title': 'Title b', 'artist': 'Artist b'},
        ],
        'next': true,
      });
      expect(result, {'resolved': 2});
      expect(player.calls, ['playNext']);
      expect(player.appended.single.map((media) => media.title), [
        'Sent',
        'Title b',
      ]);
      await expectLater(call(LinkOps.queueAdd), throwsA(linkError('invalid')));
    });
  });

  test('handoff/current returns the desktop queue and position', () async {
    player.current = snapshot();
    final result = await call(LinkOps.handoffCurrent) as Map<String, dynamic>;
    expect(result['index'], 1);
    expect(result['positionMs'], 42000);
    expect(result['playing'], isTrue);
    expect((result['queue'] as List).first, {
      'title': 'Title a',
      'artist': 'Artist a',
      'album': 'Album',
      'durationMs': 200000,
      'matchKey': 'title a|artist a',
      'songId': 'l:a',
      'serverId': 'srv',
    });
  });

  group('downloads', () {
    Track track(String id) => Track(
      id: id,
      name: 'Song $id',
      artistName: 'Artist',
      albumName: 'Album',
      duration: 100,
    );

    test('GET summarizes the queue', () async {
      items = [
        DownloadItem(
          id: 'q1',
          track: track('1'),
          service: 'svc',
          status: DownloadStatus.downloading,
          progress: 0.4,
          createdAt: DateTime(2024),
        ),
        DownloadItem(
          id: 'q2',
          track: track('2'),
          service: 'svc',
          status: DownloadStatus.completed,
          createdAt: DateTime(2024),
        ),
      ];
      expect(await call(LinkOps.downloads, {'_method': 'GET'}), {
        'items': [
          {
            'id': 'q1',
            'title': 'Song 1',
            'artist': 'Artist',
            'status': 'downloading',
            'progress': 0.4,
          },
          {
            'id': 'q2',
            'title': 'Song 2',
            'artist': 'Artist',
            'status': 'completed',
            'progress': 1.0,
          },
        ],
      });
    });

    test('POST url resolves the link and queues its tracks', () async {
      downloads.resolved = (
        tracks: [track('1'), track('2')],
        playlistName: 'Mix',
      );
      expect(
        await call(LinkOps.downloads, {'url': 'https://example.com/a/1'}),
        {'queued': 2},
      );
      expect(downloads.urls, ['https://example.com/a/1']);
      expect(downloads.queued.single.playlistName, 'Mix');
    });

    test('POST url passes resolution errors through', () async {
      downloads.resolveError = const LinkException(
        'invalid',
        'url_not_recognized',
      );
      await expectLater(
        call(LinkOps.downloads, {'url': 'https://example.com/x'}),
        throwsA(linkError('invalid')),
      );
    });

    test('POST tracks queues them with the requested service', () async {
      expect(
        await call(LinkOps.downloads, {
          'tracks': [track('7').toJson()],
          'service': 'svc',
          'quality': 'LOSSLESS',
        }),
        {'queued': 1},
      );
      final queued = downloads.queued.single;
      expect(queued.tracks.single.id, '7');
      expect(queued.service, 'svc');
      expect(queued.quality, 'LOSSLESS');
    });

    test(
      'POST tracks keeps web covers and drops this computer\'s files',
      () async {
        for (final (cover, kept) in [
          ('https://example.com/cover.jpg', true),
          ('/etc/passwd', false),
          ('file:///etc/passwd', false),
          (r'C:\Example\state.json', false),
          ('content://example/1', false),
          ('network://example/1', false),
          ('http://127.0.0.1:8080/cover', false),
        ]) {
          await call(LinkOps.downloads, {
            'tracks': [
              {
                ...track('8').toJson(),
                'coverUrl': cover,
                'headerVideoUrl': cover,
                'previewUrl': cover,
              },
            ],
          });
          final queued = downloads.queued.last.tracks.single;
          final expected = kept ? cover : null;
          expect(queued.coverUrl, expected, reason: cover);
          expect(queued.headerVideoUrl, expected, reason: cover);
          expect(queued.previewUrl, expected, reason: cover);
        }
      },
    );

    test('POST without url or tracks is invalid', () async {
      await expectLater(call(LinkOps.downloads), throwsA(linkError('invalid')));
      await expectLater(
        call(LinkOps.downloads, {
          'tracks': ['nope'],
        }),
        throwsA(linkError('invalid')),
      );
    });
  });

  test('open accepts web, Spotify and app links only', () async {
    expect(await call(LinkOps.open, {'url': 'https://example.com/t/1'}), {
      'ok': true,
    });
    expect(await call(LinkOps.open, {'url': 'mornye://callback?x=1'}), {
      'ok': true,
    });
    for (final url in [
      'file:///etc/passwd',
      'javascript:alert(1)',
      'http://',
    ]) {
      await expectLater(
        call(LinkOps.open, {'url': url}),
        throwsA(linkError('invalid')),
        reason: url,
      );
    }
    expect(opened, ['https://example.com/t/1', 'mornye://callback?x=1']);
  });

  test('resolve maps refs to song ids in order', () async {
    expect(
      await call(LinkOps.resolve, {
        'tracks': [
          {'title': 'Title b', 'artist': 'Artist b', 'durationMs': 199000},
          {'title': 'Missing', 'artist': 'Nobody'},
          'garbage',
        ],
      }),
      {
        'songIds': ['l:b', null, null],
      },
    );
    index = null;
    await expectLater(
      call(LinkOps.resolve, {'tracks': <Object?>[]}),
      throwsA(linkError('unavailable')),
    );
  });

  group('Subsonic play queue', () {
    test('returns the desktop queue before any save', () async {
      player.current = snapshot(
        queue: [playerItem('a'), playerItem('x'), playerItem('b')],
        index: 2,
      );
      expect(await call(LinkOps.getPlayQueue), {
        'songIds': ['l:a', 'l:b'],
        'currentId': 'l:b',
        'positionMs': 42000,
        'changedMs': 1000,
        'changedBy': 'Studio',
      });
    });

    test('keeps a saved queue per device until the desktop changes', () async {
      // The player hands out the same list while its queue is unchanged.
      final queue = [playerItem('a'), playerItem('b'), playerItem('x')];
      player.current = snapshot(queue: queue);
      ops.observe(player.current);
      now = 2000;
      expect(
        await call(LinkOps.savePlayQueue, {
          'songs': [
            {'id': 'l:b'},
            {'id': 'd:c'},
            {'title': 'no id'},
          ],
          'currentId': 'd:c',
          'positionMs': 3000,
        }),
        <String, dynamic>{},
      );
      final saved = {
        'songIds': ['l:b', 'd:c'],
        'currentId': 'd:c',
        'positionMs': 3000,
        'changedMs': 2000,
        'changedBy': 'Phone p1',
      };
      expect(await call(LinkOps.getPlayQueue), saved);

      // Another device has its own queue.
      final other = await call(LinkOps.getPlayQueue, {}, 'p2') as Map;
      expect(other['changedBy'], 'Studio');

      // A position tick on the same queue keeps the saved one.
      now = 3000;
      ops.observe(snapshot(queue: queue, positionMs: 50000));
      expect(await call(LinkOps.getPlayQueue), saved);

      // A new desktop queue wins.
      final newer = snapshot(queue: [playerItem('d')], index: 0);
      player.current = newer;
      ops.observe(newer);
      expect(await call(LinkOps.getPlayQueue), {
        'songIds': ['l:d'],
        'currentId': 'l:d',
        'positionMs': 42000,
        'changedMs': 3000,
        'changedBy': 'Studio',
      });
    });
  });

  group('player state mapping', () {
    LinkPlayerState state0({int positionMs = 0, int updatedMs = 0}) =>
        LinkPlayerState(
          track: const TrackRef(title: 'A', artist: 'B'),
          playing: true,
          positionMs: positionMs,
          durationMs: 100000,
          updatedMs: updatedMs,
        );

    test('a position that playback explains is not a change', () {
      expect(
        linkPlayerStateChanged(
          state0(),
          state0(positionMs: 5000, updatedMs: 5000),
        ),
        isFalse,
      );
      expect(
        linkPlayerStateChanged(
          state0(),
          state0(positionMs: 30000, updatedMs: 5000),
        ),
        isTrue,
        reason: 'a seek',
      );
    });

    test('anything else is a change', () {
      final base = state0();
      expect(
        linkPlayerStateChanged(
          base,
          LinkPlayerState(
            track: base.track,
            playing: false,
            durationMs: base.durationMs,
            updatedMs: 0,
          ),
        ),
        isTrue,
      );
      expect(
        linkPlayerStateChanged(
          base,
          LinkPlayerState(
            track: const TrackRef(title: 'C', artist: 'B'),
            playing: true,
            durationMs: base.durationMs,
            updatedMs: 0,
          ),
        ),
        isTrue,
      );
    });

    test('handoff args carry the queue, index and position', () {
      expect(
        linkHandoffArgs(
          LinkPlayerState(
            track: const TrackRef(title: 'A', artist: 'B'),
            queue: const [TrackRef(title: 'A', artist: 'B')],
            index: 0,
            positionMs: 7,
            updatedMs: 0,
          ),
          playing: true,
        ),
        {
          'queue': [
            {'title': 'A', 'artist': 'B'},
          ],
          'index': 0,
          'positionMs': 7,
          'playing': true,
          'shuffle': false,
          'repeat': 'none',
        },
      );
    });

    test('queue windows stay inside the queue', () {
      expect(linkQueueWindow(10, 3), (start: 0, end: 10));
      expect(linkQueueWindow(500, 0), (start: 0, end: 200));
      expect(linkQueueWindow(500, 499), (start: 300, end: 500));
      expect(linkQueueWindow(500, -1), (start: 0, end: 200));
    });
  });
}
