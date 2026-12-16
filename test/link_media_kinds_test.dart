import 'dart:async';

import 'package:audio_service/audio_service.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/services/cover_store.dart';
import 'package:mornye/services/link/desktop/link_catalog_index.dart';
import 'package:mornye/services/link/desktop/link_desktop_ops.dart';
import 'package:mornye/services/link/desktop/link_phone_playback.dart';
import 'package:mornye/services/link/desktop/link_player.dart';
import 'package:mornye/services/link/features/link_desktop_remote.dart';
import 'package:mornye/services/link/features/link_handoff.dart';
import 'package:mornye/services/link/features/link_phone_features.dart';
import 'package:mornye/services/link/features/link_phone_player.dart';
import 'package:mornye/services/link/features/link_remote_playback.dart';
import 'package:mornye/services/link/features/link_track_refs.dart';
import 'package:mornye/services/link/features/link_track_resolver.dart';
import 'package:mornye/services/link/link_clock_offset.dart';
import 'package:mornye/services/link/link_host_router.dart';
import 'package:mornye/services/link/link_protocol.dart';
import 'package:mornye/services/link/together/link_together_coordinator.dart';
import 'package:mornye/services/link/together/link_together_deck.dart';
import 'package:mornye/services/link/together/link_together_follower.dart';
import 'package:mornye/services/link/together/link_together_protocol.dart';
import 'package:mornye/services/media_kind.dart';
import 'package:mornye/services/playable_media.dart';
import 'package:mornye/services/remote_media_session.dart';
import 'package:mornye/services/remote_playback.dart';

import 'support/link_desktop_fakes.dart';
import 'support/link_fakes.dart';

const _stationId = 'radio:custom:0123456789abcdef';

MediaItem _station([String title = 'Night Station']) => MediaItem(
  id: _stationId,
  title: title,
  artist: '',
  isLive: true,
  extras: const {
    'source': 'https://example.com/stream',
    'kind': 'radio',
    'collectionId': _stationId,
  },
);

MediaItem _episode() => const MediaItem(
  id: 'episode:0123456789abcdef:fedcba9876543210',
  title: 'Episode One',
  artist: 'A Show',
  album: 'A Show',
  duration: Duration(minutes: 40),
  extras: {
    'source': 'https://example.com/episode-one.mp3',
    'kind': 'episode',
    'collectionId': 'podcast:0123456789abcdef',
  },
);

MediaItem _song(String id) =>
    linkMediaItem(linkLocalMedia(id, title: 'Song $id'));

const _stationRef = TrackRef(
  title: 'Night Station',
  artist: '',
  kind: MediaKind.radio,
);

/// A player of fixed reports for Play together.
class _Deck implements LinkTogetherDeck {
  _Deck(this.report);

  LinkTogetherReport report;
  final calls = <String>[];

  @override
  LinkTogetherReport read() => report;

  @override
  Stream<void> get changes => const Stream.empty();

  @override
  int get length => 1;

  @override
  TrackRef? refAt(int index) => report.track;

  @override
  Future<void> play() async => calls.add('play');

  @override
  Future<void> pause() async => calls.add('pause');

  @override
  Future<void> seek(Duration position) async => calls.add('seek');

  @override
  Future<void> next() async => calls.add('next');

  @override
  Future<void> previous() async => calls.add('previous');

  @override
  Future<void> setRepeat(LinkRepeatMode mode) async => calls.add('repeat');

  @override
  Future<void> prepare(int index, Duration position) async =>
      calls.add('prepare');

  @override
  bool get canNudge => false;

  @override
  void setRate(double factor) {}

  @override
  void begin({required bool follower}) {}

  @override
  void end() {}
}

/// The computer as the coordinator reaches it, answering one report.
class _Peer implements LinkTogetherPeer {
  _Peer(this.report);

  LinkTogetherReport report;
  final cues = <LinkTogetherCue>[];
  final commands = <String>[];

  @override
  Future<LinkTogetherReport> read() async => report;

  @override
  Future<bool> rejoin(LinkTogetherCue cue) async {
    cues.add(cue);
    return true;
  }

  @override
  Future<void> nudge(double factor, int durationMs) async {}

  @override
  Future<void> command(LinkCommand command) async =>
      commands.add(command.action);
}

/// The titles of a sent queue.
List<String?> _titles(Object? queue) => [
  for (final ref in queue as List) TrackRef.fromJson(ref)?.title,
];

/// A remote device whose song and state the test pushes.
class _Remote implements RemotePlayback {
  final items = StreamController<MediaItem?>.broadcast(sync: true);
  final states = StreamController<PlaybackState>.broadcast(sync: true);
  final seeks = <Duration>[];

  Future<void> close() async {
    await items.close();
    await states.close();
  }

  @override
  String get name => 'Studio PC';

  @override
  Stream<MediaItem?> get mediaItems => items.stream;

  @override
  Stream<PlaybackState> get playbackStates => states.stream;

  @override
  Stream<List<MediaItem>> get queues => const Stream.empty();

  @override
  Stream<double> get volumes => const Stream.empty();

  @override
  Future<void> seek(Duration position) async => seeks.add(position);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  group('track refs', () {
    test('a station travels with its kind and nothing to match on', () {
      final ref = linkTrackRefFromMediaItem(_station(), server: linkTestServer);
      expect(ref.kind, MediaKind.radio);
      expect(ref.matchKey, isNull);
      expect(ref.isrc, isNull);
      expect(ref.songId, isNull);
      final json = ref.toJson();
      expect(json['kind'], 'radio');
      expect(TrackRef.fromJson(json), ref);
    });

    test('a song ref keeps its old shape', () {
      final ref = linkTrackRefFromMediaItem(_song('a'));
      expect(ref.kind, MediaKind.song);
      expect(ref.matchKey, isNotNull);
      expect(ref.toJson().containsKey('kind'), isFalse);
      expect(TrackRef.fromJson(ref.toJson())!.kind, MediaKind.song);
    });

    test('the song list keeps the current song or moves to the next', () {
      final items = [_song('a'), _station(), _song('b'), _episode()];
      expect(linkSongsOf(items, 2).index, 1);
      expect(linkSongsOf(items, 2).items.map((item) => item.id), ['a', 'b']);
      // The station is current: the next song stands in.
      expect(linkSongsOf(items, 1).index, 1);
      // Nothing after the episode: the last song before it.
      expect(linkSongsOf(items, 3).index, 1);
      expect(linkSongsOf([_station()], 0).index, -1);
    });

    test('the resolver and the ref cache look nothing up for a station', () {
      final lookup = FakeLibraryLookup([
        LinkLocalTrack(linkLocalMedia('n', title: 'Night Station', artist: '')),
      ]);
      final resolver = LinkTrackResolver(
        lookup: lookup,
        server: linkTestServer,
      );
      final refs = LinkTrackRefCache(lookup: lookup, server: linkTestServer);
      return () async {
        expect(await resolver.resolve(_stationRef), isNull);
        final ref = await refs.resolve(_station());
        expect(ref.kind, MediaKind.radio);
        expect(ref.fileId, isNull);
        expect(lookup.queries, isEmpty);
      }();
    });
  });

  group('handoff', () {
    LinkHandoff handoff(FakeLinkClient client, FakePhonePlayer player) {
      final records = FakeLibraryLookup();
      return LinkHandoff(
        client: client,
        player: player,
        refs: LinkTrackRefCache(lookup: records, server: client.server),
        resolver: LinkTrackResolver(lookup: records, server: client.server),
      );
    }

    test('Play on desktop refuses a station without asking', () async {
      final player = FakePhonePlayer(
        LinkPhoneSnapshot(
          queue: [_song('a'), _station()],
          index: 1,
          playing: true,
        ),
      );
      final client = FakeLinkClient();
      final sender = handoff(client, player);
      expect(await sender.playOnDesktop(), isNull);
      expect(await sender.shareQueueWithDesktop(), isNull);
      expect(client.posts, isEmpty);
      expect(player.calls, isEmpty);
    });

    test(
      'Play on desktop sends only the songs around the current one',
      () async {
        final player = FakePhonePlayer(
          LinkPhoneSnapshot(
            queue: [_song('a'), _station(), _song('b'), _episode(), _song('c')],
            index: 2,
            playing: true,
            positionMs: 5000,
          ),
        );
        final client = FakeLinkClient(
          onPost: (op, body) => {'resolved': 3, 'missing': <int>[]},
        );
        final result = await handoff(client, player).playOnDesktop();
        final body = client.posts.single.body;
        expect(_titles(body['queue']), ['Song a', 'Song b', 'Song c']);
        expect(body['index'], 1);
        expect(body['positionMs'], 5000);
        expect(result!.started, isTrue);
        expect(player.calls, ['pause']);
      },
    );

    test('a song queue goes as before', () async {
      final player = FakePhonePlayer(
        LinkPhoneSnapshot(
          queue: [_song('a'), _song('b')],
          index: 1,
          playing: true,
        ),
      );
      final client = FakeLinkClient(
        onPost: (op, body) => {'resolved': 2, 'missing': <int>[]},
      );
      await handoff(client, player).playOnDesktop();
      final body = client.posts.single.body;
      expect((body['queue'] as List).length, 2);
      expect(body['index'], 1);
    });

    test('picks for the desktop leave out what it cannot play', () async {
      final client = FakeLinkClient(
        onPost: (op, body) => {'resolved': 1, 'missing': <int>[]},
      );
      final sender = handoff(client, FakePhonePlayer());
      expect(
        await sender.playItemsOnDesktop([_song('a'), _station()], index: 1),
        isNull,
      );
      expect(await sender.addToDesktopQueue([_station(), _episode()]), 0);
      expect(client.posts, isEmpty);
      await sender.addToDesktopQueue([_station(), _song('a')]);
      final added = client.posts.single;
      expect(added.op, LinkOps.queueAdd);
      expect(_titles(added.body['queue']), ['Song a']);
    });

    test(
      'a station in a queue from the desktop is not reported missing',
      () async {
        final player = FakePhonePlayer();
        final result = await handoff(FakeLinkClient(), player).play(
          LinkHandoffQueue(
            queue: [
              _stationRef,
              TrackRef(
                title: 'Song x',
                artist: 'Artist',
                songId: 's1',
                serverId: linkTestServer.serverId,
              ),
            ],
            index: 0,
            positionMs: 9000,
            playing: true,
          ),
        );
        expect(result.played, 1);
        expect(result.skipped, isEmpty);
        expect(player.played!.items.single.title, 'Song x');
        // The station was current: the song starts from its beginning.
        expect(player.played!.position, Duration.zero);
      },
    );
  });

  group('desktop', () {
    const radioItem = LinkPlayerItem(
      id: _stationId,
      path: 'https://example.com/stream',
      title: 'Night Station',
      artist: '',
      kind: MediaKind.radio,
    );

    test('the state names a station without a catalog match', () {
      final index = DesktopLinkCatalogIndex(
        serverId: 'srv',
        songs: [catalogSong('l:a')],
      );
      final state = linkPlayerState(
        LinkPlayerSnapshot(
          queue: [playerItem('a'), radioItem],
          index: 1,
          playing: true,
          updatedMs: 1,
        ),
        index: index,
      );
      expect(state.track!.kind, MediaKind.radio);
      expect(state.track!.songId, isNull);
      expect(state.track!.matchKey, isNull);
      expect(state.queue.first.songId, 'l:a');
      expect(state.index, 1);
    });

    test('a handoff from the desktop carries only songs', () {
      final song = linkTrackRef(playerItem('a'));
      final other = linkTrackRef(playerItem('b'));
      LinkPlayerState state(int index) => LinkPlayerState(
        track: [song, _stationRef, other][index],
        updatedMs: 1,
        queue: [song, _stationRef, other],
        index: index,
      );
      final onSong = linkHandoffArgs(state(2));
      expect((onSong['queue'] as List).length, 2);
      expect(onSong['index'], 1);
      final onStation = linkHandoffArgs(state(1));
      expect(onStation['queue'], isEmpty);
      expect(onStation['index'], -1);
    });

    test(
      'handoff/play leaves a station out without calling it missing',
      () async {
        final player = FakeLinkPlayer();
        final router = LinkHostRouter();
        LinkDesktopOps(
          player: player,
          downloads: FakeLinkDownloads(),
          downloadItems: () => const [],
          openUrl: (_) async {},
          index: () => DesktopLinkCatalogIndex(
            serverId: 'srv',
            songs: [catalogSong('l:a'), catalogSong('l:b')],
          ),
          desktopName: () => 'Studio',
        ).register(router);
        final result = await router.dispatch(
          LinkRequest(
            requestId: 'r',
            op: LinkOps.handoffPlay,
            deviceId: 'p1',
            args: {
              'queue': [
                {'title': 'Title a', 'artist': 'Artist a'},
                // A station named like a Library song still never matches.
                {'title': 'Title b', 'artist': 'Artist b', 'kind': 'radio'},
                {'title': 'Missing', 'artist': 'Nobody'},
              ],
              'index': 0,
            },
          ),
        );
        expect(result, {
          'resolved': 1,
          'missing': [2],
          'handoffId': isA<String>(),
        });
        expect(player.playedQueue!.map((media) => media.id), ['a']);
      },
    );
  });

  group('mirrored player', () {
    test('a station shows as described, live, without a lookup', () async {
      final looked = <TrackRef>[];
      final playback = LinkPhonePlayback(
        name: 'Phone',
        send: (_) async => true,
        resolve: (ref) async {
          looked.add(ref);
          return null;
        },
        playHere: (_, _) async {},
        enqueueHere: (_, _) async {},
        covers: CoverStore(fetch: (_, _) async => fail('No network cover')),
        nowMs: () => 1000,
      );
      addTearDown(playback.dispose);
      playback.show(
        const LinkPlayerState(
          track: _stationRef,
          playing: true,
          updatedMs: 1000,
          queue: [_stationRef],
          index: 0,
        ),
      );
      await pumpEventQueue();
      final item = await playback.mediaItems.first;
      expect(item!.title, 'Night Station');
      expect(mediaKindOf(item), MediaKind.radio);
      expect(item.isLive, isTrue);
      expect(looked, isEmpty);
    });

    test(
      'a station picked while the desktop plays starts on the phone',
      () async {
        final client = FakeLinkClient();
        final container = ProviderContainer(
          overrides: [linkPhoneClientProvider.overrideWithValue(client)],
        );
        addTearDown(container.dispose);
        final lookup = FakeLibraryLookup();
        final here = <({List<PlayableMedia> items, int index})>[];
        final playback = LinkRemotePlayback(
          name: 'Studio PC',
          remote: container.read(linkDesktopRemoteProvider.notifier),
          handoff: LinkHandoff(
            client: client,
            player: FakePhonePlayer(),
            refs: LinkTrackRefCache(lookup: lookup, server: client.server),
            resolver: LinkTrackResolver(lookup: lookup, server: client.server),
          ),
          playHere: (items, index) async =>
              here.add((items: items, index: index)),
          covers: CoverStore(fetch: (_, _) async {}),
        );
        addTearDown(playback.dispose);
        const station = PlayableMedia(
          id: _stationId,
          source: 'https://example.com/stream',
          title: 'Night Station',
          artist: '',
          kind: MediaKind.radio,
          collectionId: _stationId,
        );
        await playback.playAll([station]);
        expect(here.single.items.single.id, _stationId);
        expect(here.single.index, 0);
        expect(client.posts, isEmpty);
      },
    );
  });

  group('system session for a remote player', () {
    test('a station drops seeking and a song brings it back', () async {
      final remote = _Remote();
      addTearDown(remote.close);
      final session = RemoteMediaSession(
        remote,
        local: BaseAudioHandler(),
        onLocal: () {},
      );
      addTearDown(session.dispose);
      remote.states.add(PlaybackState(playing: true));
      expect(
        session.playbackState.value.systemActions,
        contains(MediaAction.seek),
      );
      remote.items.add(_station());
      expect(
        session.playbackState.value.systemActions,
        isNot(contains(MediaAction.seek)),
      );
      await session.seek(const Duration(seconds: 30));
      expect(remote.seeks, isEmpty);
      remote.items.add(_song('a'));
      expect(
        session.playbackState.value.systemActions,
        contains(MediaAction.seek),
      );
      await session.seek(const Duration(seconds: 30));
      expect(remote.seeks, [const Duration(seconds: 30)]);
    });
  });

  group('Play together', () {
    test('a station never counts as the same track as a song', () {
      const song = TrackRef(title: 'Night Station', artist: '');
      expect(linkTogetherSameTrack(song, _stationRef), isFalse);
      expect(linkTogetherSameTrack(_stationRef, _stationRef), isTrue);
    });

    test('a follower is never cued to a station', () async {
      final deck = _Deck(
        const LinkTogetherReport(nowMs: 1, track: _stationRef, index: 0),
      );
      final follower = LinkTogetherFollower(deck: deck, nowMs: () => 1);
      expect(follower.find(_stationRef), isNull);
      expect(
        await follower.rejoin(
          const LinkTogetherCue(
            track: _stationRef,
            positionMs: 0,
            atMs: 1,
            playing: true,
          ),
        ),
        isFalse,
      );
      expect(deck.calls, isNot(contains('prepare')));
    });

    LinkClockOffset clock() {
      final offset = LinkTogetherCoordinator.linkTogetherClock();
      for (var i = 0; i < 4; i++) {
        offset.add(sentMs: 1000, receivedMs: 1010, remoteMs: 1005);
      }
      return offset;
    }

    const song = TrackRef(title: 'One', artist: 'Artist');

    test(
      'the session ends when the leading phone moves to a station',
      () async {
        final phone = _Deck(
          const LinkTogetherReport(
            nowMs: 1000,
            track: _stationRef,
            index: 0,
            playing: true,
            ready: true,
          ),
        );
        final desktop = _Peer(
          const LinkTogetherReport(
            nowMs: 1000,
            track: song,
            index: 0,
            playing: true,
            ready: true,
            positionMs: 5000,
            durationMs: 200000,
          ),
        );
        final ended = <LinkTogetherEnd>[];
        final coordinator = LinkTogetherCoordinator(
          phoneLeads: true,
          phone: phone,
          desktop: desktop,
          shiftMs: () => 0,
          onEnded: ended.add,
          nowMs: () => 1000,
          clock: clock(),
          pollInterval: const Duration(hours: 1),
        );
        addTearDown(coordinator.stop);
        coordinator.start(desktop.report);
        await pumpEventQueue();
        expect(ended, [LinkTogetherEnd.leftOnPhone]);
        expect(desktop.cues, isEmpty);
      },
    );

    test('a song leader keeps the session and cues the follower', () async {
      final phone = _Deck(
        const LinkTogetherReport(
          nowMs: 1000,
          track: song,
          index: 0,
          playing: true,
          ready: true,
          positionMs: 5000,
          durationMs: 200000,
        ),
      );
      final desktop = _Peer(
        const LinkTogetherReport(
          nowMs: 1000,
          track: TrackRef(title: 'Two', artist: 'Artist'),
          index: 1,
          ready: true,
          durationMs: 200000,
        ),
      );
      final ended = <LinkTogetherEnd>[];
      final coordinator = LinkTogetherCoordinator(
        phoneLeads: true,
        phone: phone,
        desktop: desktop,
        shiftMs: () => 0,
        onEnded: ended.add,
        nowMs: () => 1000,
        clock: clock(),
        pollInterval: const Duration(hours: 1),
      );
      addTearDown(coordinator.stop);
      coordinator.start(desktop.report);
      await pumpEventQueue();
      expect(ended, isEmpty);
      expect(desktop.cues.single.track, song);
    });

    test(
      'the session ends when the following desktop moves to a station',
      () async {
        final phone = _Deck(
          const LinkTogetherReport(
            nowMs: 1000,
            track: song,
            index: 0,
            playing: true,
            ready: true,
            positionMs: 5000,
            durationMs: 200000,
          ),
        );
        final desktop = _Peer(
          const LinkTogetherReport(
            nowMs: 1000,
            track: song,
            index: 0,
            playing: true,
            ready: true,
            positionMs: 5000,
            durationMs: 200000,
          ),
        );
        final ended = <LinkTogetherEnd>[];
        final coordinator = LinkTogetherCoordinator(
          phoneLeads: true,
          phone: phone,
          desktop: desktop,
          shiftMs: () => 0,
          onEnded: ended.add,
          nowMs: () => 1000,
          clock: clock(),
          pollInterval: const Duration(hours: 1),
        );
        addTearDown(coordinator.stop);
        coordinator.start(desktop.report);
        await pumpEventQueue();
        expect(ended, isEmpty);
        coordinator.onDesktopReport(
          const LinkTogetherReport(
            nowMs: 1001,
            track: _stationRef,
            index: 0,
            playing: true,
            ready: true,
          ),
        );
        await pumpEventQueue();
        expect(ended, [LinkTogetherEnd.leftOnDesktop]);
      },
    );
  });
}
