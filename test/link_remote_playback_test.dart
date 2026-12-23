import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:audio_service/audio_service.dart';
import 'package:fake_async/fake_async.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:mornye/providers/music_player_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/models/settings.dart';
import 'package:mornye/services/cover_store.dart';
import 'package:mornye/services/link/features/link_desktop_remote.dart';
import 'package:mornye/services/link/features/link_handoff.dart';
import 'package:mornye/services/link/features/link_phone_features.dart';
import 'package:mornye/services/link/features/link_phone_files.dart';
import 'package:mornye/services/link/features/link_phone_options.dart';
import 'package:mornye/services/link/features/link_remote_playback.dart';
import 'package:mornye/services/link/features/link_track_refs.dart';
import 'package:mornye/services/link/features/link_track_resolver.dart';
import 'package:mornye/services/link/link_client_api.dart';
import 'package:mornye/services/link/link_permissions.dart';
import 'package:mornye/services/link/link_protocol.dart';
import 'package:mornye/services/music_player_service.dart';
import 'package:mornye/services/remote_playback.dart';

import 'support/link_fakes.dart';

/// The phone's player with its playback states pushed by the test.
class _Runtime extends MusicPlayerRuntime {
  _Runtime(this.states, {super.dependencies});

  final StreamController<PlaybackState> states;

  @override
  Stream<PlaybackState> playbackStateEvents() => states.stream;
}

class _PlaybackSettings extends SettingsNotifier {
  @override
  AppSettings build() => const AppSettings();

  @override
  void setAutoplay(bool enabled) => state = state.copyWith(autoplay: enabled);

  @override
  void setAutoMix(bool enabled) => state = state.copyWith(autoMix: enabled);
}

TrackRef _desktopSong(String id, {String? isrc}) => TrackRef(
  title: 'Song $id',
  artist: 'Artist',
  durationMs: 200000,
  isrc: isrc,
  songId: id,
  serverId: linkTestServer.serverId,
);

Map<String, dynamic> _state({bool playing = true, int index = 0}) => {
  'type': LinkMessageTypes.playerState,
  'state': LinkPlayerState(
    track: _desktopSong('s$index'),
    playing: playing,
    positionMs: 30000,
    durationMs: 200000,
    updatedMs: 1,
    queue: [_desktopSong('s0'), _desktopSong('s1')],
    index: index,
    shuffle: true,
    repeat: LinkRepeatMode.one,
    volume: 0.4,
  ).toJson(),
};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late FakeLinkClient client;
  late ProviderContainer container;
  late FakeLibraryLookup lookup;
  late LinkRemotePlayback playback;
  final artwork = <String>[];
  final extracted = <String>[];
  final prefetched = <String>[];
  Future<void> Function()? readMetadata;
  String? embeddedCover;
  var artworkUnavailable = false;
  var coverVersion = 0;
  Future<String?> Function(String)? extractCover;
  Future<void> Function(String)? fetchCover;
  Future<PlayableMedia?> Function(TrackRef, PlayableMedia?)? readDetails;
  late Directory coverDirectory;
  late CoverStore covers;

  setUp(() async {
    coverDirectory = await Directory.systemTemp.createTemp('link-covers-');
    covers = CoverStore(
      directory: () async => coverDirectory,
      fetch: (source, output) async {
        artwork.add(source);
        await fetchCover?.call(source);
        if (artworkUnavailable) throw StateError('offline');
        await output.writeAsBytes([
          0xFF,
          0xD8,
          0xFF,
          coverVersion,
          ...utf8.encode(source),
        ]);
      },
    );
    client = FakeLinkClient(
      onGet: (op, query) => null,
      onPost: (op, body) => {'resolved': 1, 'missing': <int>[]},
    );
    container = ProviderContainer(
      overrides: [linkPhoneClientProvider.overrideWithValue(client)],
    );
    container.listen(linkDesktopRemoteProvider, (_, next) {
      playback.update(next);
    });
    lookup = FakeLibraryLookup();
    artwork.clear();
    extracted.clear();
    prefetched.clear();
    readMetadata = null;
    embeddedCover = null;
    artworkUnavailable = false;
    coverVersion = 0;
    extractCover = null;
    fetchCover = null;
    readDetails = null;
    playback = LinkRemotePlayback(
      name: 'Studio PC',
      remote: container.read(linkDesktopRemoteProvider.notifier),
      handoff: LinkHandoff(
        client: client,
        player: FakePhonePlayer(),
        refs: LinkTrackRefCache(lookup: lookup, server: client.server),
        resolver: LinkTrackResolver(lookup: lookup, server: client.server),
      ),
      covers: covers,
      details: (track, local) =>
          readDetails?.call(track, local) ?? Future.value(local),
      extractArtwork: (source) async {
        extracted.add(source);
        if (extractCover case final extract?) return extract(source);
        return embeddedCover;
      },
      tick: const Duration(milliseconds: 10),
      prefetchMetadata: (source) async {
        prefetched.add(source);
        await readMetadata?.call();
      },
    );
    await Future<void>.delayed(Duration.zero);
  });

  tearDown(() async {
    playback.dispose();
    container.dispose();
    await covers.dispose();
    await coverDirectory.delete(recursive: true);
  });

  Future<void> settle() =>
      Future<void>.delayed(const Duration(milliseconds: 5));

  /// The current item once its cover shows.
  Future<MediaItem> withCover() => playback.mediaItems
      .firstWhere((item) => item?.artUri != null)
      .timeout(const Duration(seconds: 2))
      .then((item) => item!);

  String desktopCover(String songId) =>
      linkDesktopCoverSource(linkTestServer, songId);

  void showTrack(TrackRef track) => client.push({
    'type': LinkMessageTypes.playerState,
    'state': LinkPlayerState(
      track: track,
      queue: [track],
      index: 0,
      playing: false,
      positionMs: 0,
      updatedMs: 1,
    ).toJson(),
  });

  test(
    'download updates leave the active paused playback stream quiet',
    () async {
      client.onGet = (op, _) =>
          op == LinkOps.state ? _state(playing: false)['state'] : null;
      final localStates = StreamController<PlaybackState>.broadcast();
      addTearDown(localStates.close);
      final phone = ProviderContainer(
        overrides: [
          linkPhoneClientProvider.overrideWithValue(client),
          musicPlayerRuntimeProvider.overrideWithValue(
            _Runtime(
              localStates,
              dependencies: PlaybackDependencies(coverStore: covers),
            ),
          ),
          settingsProvider.overrideWith(_PlaybackSettings.new),
          linkHandoffProvider.overrideWithValue(
            LinkHandoff(
              client: client,
              player: FakePhonePlayer(),
              refs: LinkTrackRefCache(lookup: lookup, server: client.server),
              resolver: LinkTrackResolver(
                lookup: lookup,
                server: client.server,
              ),
            ),
          ),
        ],
      );
      addTearDown(phone.dispose);
      phone.listen(linkRemotePlaybackProvider, (_, _) {});
      phone.read(linkPlaysOnDesktopProvider.notifier).set(true);
      await settle();
      final active = phone.read(linkRemotePlaybackProvider)!;
      await active.mediaItems
          .firstWhere((item) => item?.artUri != null)
          .timeout(const Duration(seconds: 2));
      final states = <PlaybackState>[];
      final subscription = active.playbackStates.listen(states.add);
      addTearDown(subscription.cancel);
      await settle();
      expect(states.single.playing, isFalse);
      states.clear();
      for (var i = 1; i <= 3; i++) {
        client.push({
          'type': LinkMessageTypes.downloadsChanged,
          'items': [
            {
              'id': 'download',
              'title': 'Song',
              'status': 'downloading',
              'progress': i / 4,
            },
          ],
        });
        await settle();
      }
      expect(
        phone.read(linkDesktopRemoteProvider).downloads.single.progress,
        0.75,
      );
      expect(states, isEmpty);

      client.push(_state());
      await settle();
      expect(states.last.playing, isTrue);
      states.clear();
      client.setConnection(LinkConnectionState.disconnected);
      await settle();
      expect(states, isNotEmpty);
    },
  );

  test(
    'active remote preferences stay synchronized through reconnection',
    () async {
      var desktopAutoplay = true;
      var desktopAutoMix = true;
      client.onGet = (op, _) => op == LinkOps.state
          ? {
              ...(_state()['state'] as Map),
              'autoplay': desktopAutoplay,
              'autoMix': desktopAutoMix,
            }
          : null;
      client.onPost = (op, body) {
        final args = body['args'] as Map;
        if (body['action'] == LinkActions.autoplay) {
          desktopAutoplay = args['enabled'] as bool;
        }
        if (body['action'] == LinkActions.autoMix) {
          desktopAutoMix = args['enabled'] as bool;
        }
        return {'ok': true};
      };
      final localStates = StreamController<PlaybackState>.broadcast();
      addTearDown(localStates.close);
      final phone = ProviderContainer(
        overrides: [
          linkPhoneClientProvider.overrideWithValue(client),
          musicPlayerRuntimeProvider.overrideWithValue(_Runtime(localStates)),
          settingsProvider.overrideWith(_PlaybackSettings.new),
          linkHandoffProvider.overrideWithValue(
            LinkHandoff(
              client: client,
              player: FakePhonePlayer(),
              refs: LinkTrackRefCache(lookup: lookup),
              resolver: LinkTrackResolver(lookup: lookup),
            ),
          ),
        ],
      );
      addTearDown(phone.dispose);
      phone.listen(linkRemotePlaybackProvider, (_, _) {});
      phone.read(linkPlaysOnDesktopProvider.notifier).set(true);
      await settle();
      expect(phone.read(settingsProvider).autoplay, isTrue);
      expect(phone.read(settingsProvider).autoMix, isTrue);
      expect(client.posts, isEmpty);

      phone.read(settingsProvider.notifier).setAutoplay(false);
      phone.read(settingsProvider.notifier).setAutoMix(false);
      await settle();
      expect(desktopAutoplay, isFalse);
      expect(desktopAutoMix, isFalse);
      expect(client.posts, hasLength(2));

      client.setConnection(LinkConnectionState.disconnected);
      desktopAutoplay = true;
      client.setConnection(LinkConnectionState.connecting);
      client.setConnection(LinkConnectionState.connected);
      await settle();
      expect(phone.read(settingsProvider).autoplay, isTrue);
      expect(phone.read(linkPlaysOnDesktopProvider), isTrue);
      expect(
        client.posts,
        hasLength(2),
        reason: 'Refresh must not echo preferences',
      );
    },
  );

  test('shows the desktop song, queue and position as the player', () async {
    client.push(_state());
    await settle();

    final item = await withCover();
    expect(item.title, 'Song s0');
    expect(item.extras!['source'], linkDesktopSongSource(linkTestServer, 's0'));
    // Its cover comes from the desktop by the song's id, as a stored file.
    expect(item.extras!['artworkRef'], desktopCover('s0'));
    expect(item.artUri!.toFilePath(), covers.indexedFile(desktopCover('s0')));
    expect(p.isWithin(coverDirectory.path, item.artUri!.toFilePath()), isTrue);
    expect(artwork.first, contains('subsonic/cover/'));

    final queue = await playback.queues.first;
    expect(queue.map((item) => item.title), ['Song s0', 'Song s1']);

    final state = await playback.playbackStates.first;
    expect(state.playing, isTrue);
    expect(state.processingState, AudioProcessingState.ready);
    expect(state.queueIndex, 0);
    expect(state.position.inMilliseconds, greaterThanOrEqualTo(30000));
    expect(state.shuffleMode, AudioServiceShuffleMode.all);
    expect(state.repeatMode, AudioServiceRepeatMode.one);
    expect(await playback.volumes.first, 0.4);
  });

  test('a stored desktop cover shows from the first item', () async {
    final stored = await covers.file(desktopCover('s0'));
    artwork.clear();
    final shown = <Uri?>[];
    final subscription = playback.mediaItems.listen(
      (item) => shown.add(item?.artUri),
    );
    addTearDown(subscription.cancel);
    client.push(_state());
    await settle();

    // Every item of the song, from the first, shows the same stored file,
    // never a loopback URL, and the store fetched nothing again.
    expect(shown.whereType<Uri>(), isNotEmpty);
    expect(shown.skip(1), everyElement(Uri.file(stored!)));
    expect((await playback.queues.first).first.artUri, Uri.file(stored));
    expect(artwork, [desktopCover('s1')]);
  });

  test('a changed desktop cover replaces the shown one', () async {
    client.push(_state());
    final before = await withCover();
    coverVersion = 1;
    playback.refreshCover(desktopCover('s0'));
    final after = await playback.mediaItems
        .firstWhere((item) => item?.artUri != before.artUri)
        .timeout(const Duration(seconds: 2));
    expect(after!.artUri!.toFilePath(), covers.indexedFile(desktopCover('s0')));
    expect((await playback.queues.first).first.artUri, after.artUri);
  });

  test(
    'rapid remote skips retain artwork until the current lookup completes',
    () async {
      client.push(_state());
      final before = await withCover();
      final replies = <String, Completer<PlayableMedia?>>{};
      readDetails = (track, local) =>
          replies.putIfAbsent(track.title, Completer.new).future;
      final shown = <MediaItem?>[];
      final subscription = playback.mediaItems.listen(shown.add);
      addTearDown(subscription.cancel);
      const second = TrackRef(title: 'Phone B', artist: 'Artist');
      const third = TrackRef(title: 'Phone C', artist: 'Artist');
      showTrack(second);
      await settle();
      showTrack(third);
      await settle();
      final pending = (await playback.mediaItems.first)!;
      expect(pending.title, third.title);
      expect(pending.artUri, before.artUri);
      expect((await playback.queues.first).single.artUri, isNull);
      showTrack(third);
      await settle();
      expect(await playback.mediaItems.first, same(pending));

      Future<PlayableMedia> complete(TrackRef track) async {
        final cover = await File(
          '${coverDirectory.path}/${track.title}.jpg',
        ).writeAsBytes([1]);
        final media = PlayableMedia(
          id: track.title,
          source: '',
          title: track.title,
          artist: track.artist,
          artUri: cover.uri.toString(),
        );
        replies[track.title]!.complete(media);
        await settle();
        return media;
      }

      final current = await complete(third);
      expect(
        (await playback.mediaItems.first)!.artUri.toString(),
        current.artUri,
      );
      final count = shown.length;
      final late = await complete(second);
      expect(shown, hasLength(count));
      expect((await playback.mediaItems.first)!.title, third.title);
      expect(
        shown.whereType<MediaItem>().map((item) => item.artUri),
        everyElement(isNotNull),
      );
      expect(
        (await playback.queues.first).single.artUri.toString(),
        current.artUri,
      );

      showTrack(second);
      await settle();
      expect((await playback.mediaItems.first)!.artUri.toString(), late.artUri);
      client.push({
        'type': LinkMessageTypes.playerState,
        'state': const LinkPlayerState(
          playing: false,
          positionMs: 0,
          updatedMs: 1,
        ).toJson(),
      });
      await settle();
      expect(await playback.mediaItems.first, isNull);
    },
  );

  for (final failure in [false, true]) {
    test('a completed remote lookup clears a held cover ($failure)', () async {
      client.push(_state());
      final before = await withCover();
      final reply = Completer<PlayableMedia?>();
      readDetails = (_, _) => reply.future;
      const track = TrackRef(title: 'No artwork', artist: 'Artist');
      showTrack(track);
      await settle();
      expect((await playback.mediaItems.first)!.artUri, before.artUri);
      if (failure) {
        reply.completeError(StateError('unavailable'));
      } else {
        reply.complete(null);
      }
      await settle();
      final item = (await playback.mediaItems.first)!;
      expect(item.title, track.title);
      expect(item.artUri, isNull);
      showTrack(track);
      await settle();
      expect(await playback.mediaItems.first, same(item));
    });

    test(
      'a pending desktop cover stays gapless until it settles ($failure)',
      () async {
        client.push(_state());
        final before = await withCover();
        final reply = Completer<void>();
        fetchCover = (_) => reply.future;
        final track = _desktopSong('uncached');
        showTrack(track);
        await settle();
        expect(artwork, contains(desktopCover('uncached')));
        expect((await playback.mediaItems.first)!.artUri, before.artUri);
        expect((await playback.queues.first).single.artUri, isNull);
        if (failure) {
          reply.completeError(StateError('offline'));
        } else {
          reply.complete();
        }
        await settle();
        final item = (await playback.mediaItems.first)!;
        expect(item.title, track.title);
        expect(item.artUri, failure ? isNull : isNot(before.artUri));
        expect((await playback.queues.first).single.artUri, item.artUri);
      },
    );
  }

  test('changes to songs nobody shows fetch no covers', () async {
    client.push(_state());
    await withCover();
    await settle();
    final fetched = artwork.length;
    // As a desktop library job reports every song it changed.
    for (var i = 0; i < 50; i++) {
      playback.refreshCover(desktopCover('other$i'));
    }
    playback.refreshTracks();
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(artwork, hasLength(fetched));
  });

  test('a desktop song the phone has shows as its own file', () async {
    lookup.tracks.add(
      LinkLocalTrack(
        linkLocalMedia('mine', title: 'Song s0', artist: 'Artist'),
        isrc: 'USAAA0000001',
      ),
    );
    client.push({
      'type': LinkMessageTypes.playerState,
      'state': LinkPlayerState(
        track: _desktopSong('s0', isrc: 'USAAA0000001'),
        playing: false,
        positionMs: 0,
        updatedMs: 1,
        queue: [_desktopSong('s0', isrc: 'USAAA0000001')],
        index: 0,
        volume: 1,
      ).toJson(),
    });
    await settle();

    final item = await playback.mediaItems.first;
    expect(item!.id, 'mine');
    expect(item.extras!['source'], '/music/mine.flac');
  });

  test(
    'desktop edits stay authoritative when the phone has an older copy',
    () async {
      lookup.tracks.add(
        LinkLocalTrack(
          linkLocalMedia('mine', title: 'Old title', artist: 'Old artist'),
          isrc: 'USAAA0000001',
        ),
      );
      final track = TrackRef(
        title: 'Edited title',
        artist: 'Edited artist',
        album: 'Edited album',
        isrc: 'USAAA0000001',
        songId: 's0',
        serverId: linkTestServer.serverId,
      );
      client.push({
        'type': LinkMessageTypes.playerState,
        'state': LinkPlayerState(
          track: track,
          playing: false,
          positionMs: 34000,
          updatedMs: 1,
          queue: [track],
          index: 0,
          volume: 1,
        ).toJson(),
      });
      await settle();
      final item = (await playback.mediaItems.first)!;
      expect(item.id, 'mine');
      expect(item.title, 'Edited title');
      expect(item.artist, 'Edited artist');
      expect(item.album, 'Edited album');
      expect((await playback.queues.first).single.title, 'Edited title');
    },
  );

  for (final staleThumbnail in [false, true]) {
    test(
      'recovers matched phone artwork in both views ($staleThumbnail)',
      () async {
        final directory = await Directory.systemTemp.createTemp('link-cover-');
        addTearDown(() => directory.delete(recursive: true));
        final cover = await File(
          '${directory.path}/embedded.jpg',
        ).writeAsBytes([1]);
        embeddedCover = cover.path;
        lookup.tracks.add(
          LinkLocalTrack(
            PlayableMedia(
              id: 'mine',
              source: '/music/mine.flac',
              title: 'Song s0',
              artist: 'Artist',
              artUri: staleThumbnail
                  ? Uri.file('${directory.path}/missing.jpg').toString()
                  : null,
            ),
          ),
        );
        client.push(_state());
        await settle();

        final item = (await playback.mediaItems.first)!;
        final row = (await playback.queues.first).first;
        expect(item.id, 'mine');
        expect(item.extras!['source'], '/music/mine.flac');
        expect(item.artUri, cover.uri);
        expect(row.artUri, item.artUri);
        expect(extracted, ['/music/mine.flac']);
      },
    );
  }

  test('keeps a valid phone thumbnail without extracting again', () async {
    final directory = await Directory.systemTemp.createTemp('link-cover-');
    addTearDown(() => directory.delete(recursive: true));
    final cover = await File('${directory.path}/scanned.jpg').writeAsBytes([1]);
    lookup.tracks.add(
      LinkLocalTrack(
        PlayableMedia(
          id: 'mine',
          source: '/music/mine.flac',
          title: 'Song s0',
          artist: 'Artist',
          artUri: cover.uri.toString(),
        ),
      ),
    );
    client.push(_state());
    await settle();

    expect((await playback.mediaItems.first)!.artUri, cover.uri);
    expect(extracted, isEmpty);
  });

  test('a phone file without artwork borrows the desktop cover', () async {
    lookup.tracks.add(
      LinkLocalTrack(
        linkLocalMedia('mine', title: 'Song s0', artist: 'Artist'),
      ),
    );
    client.push(_state());
    await settle();

    final item = await withCover();
    expect(item.id, 'mine');
    expect(item.extras!['source'], '/music/mine.flac');
    expect(item.extras!['artworkRef'], desktopCover('s0'));
    expect(item.artUri!.toFilePath(), covers.indexedFile(desktopCover('s0')));
    expect((await playback.queues.first).first.artUri, item.artUri);
    expect(extracted, ['/music/mine.flac']);
  });

  group('next song metadata', () {
    final songs = [for (var i = 0; i < 4; i++) _desktopSong('s$i')];
    String source(int i) => linkDesktopSongSource(linkTestServer, 's$i');
    const wait = Duration(seconds: 2);

    void show(
      int index, {
      bool playing = true,
      bool shuffle = false,
      bool repeat = false,
    }) {
      playback.show(
        LinkPlayerState(
          track: songs[index],
          queue: songs,
          index: index,
          playing: playing,
          shuffle: shuffle,
          repeat: repeat ? LinkRepeatMode.one : LinkRepeatMode.none,
          updatedMs: 1,
        ),
      );
    }

    Future<void> loadQueue() async {
      show(0, playing: false);
      await playback.queues
          .firstWhere(
            (rows) =>
                rows.length == songs.length &&
                rows.every((row) => row.artUri != null),
          )
          .timeout(wait);
    }

    test(
      'reads only the next desktop song once during sequential playback',
      () async {
        await loadQueue();
        fakeAsync((time) {
          show(0, shuffle: true);
          time.elapse(wait);
          show(0, repeat: true);
          time.elapse(wait);
          show(0);
          show(0, playing: false);
          time.elapse(wait);
          show(3);
          time.elapse(wait);
          expect(prefetched, isEmpty);
          show(1);
          time.elapse(const Duration(milliseconds: 800));
          show(0);
          time.elapse(const Duration(milliseconds: 400));
          expect(prefetched, isEmpty);
          time.elapse(wait);
          show(0);
          time.elapse(wait);
          expect(prefetched, [source(1)]);
        });
      },
    );

    test(
      'skips a song the phone already has and respects catalog access',
      () async {
        lookup.tracks.add(
          LinkLocalTrack(linkLocalMedia('mine', title: 'Song s1')),
        );
        await loadQueue();
        fakeAsync((time) {
          show(0);
          time.elapse(wait);
          show(1);
          client.setHostPermissions({LinkPermission.player});
          time.elapse(wait);
          expect(prefetched, isEmpty);
          client.setHostPermissions({
            LinkPermission.player,
            LinkPermission.catalog,
          });
          show(1);
          time.elapse(wait);
          expect(prefetched, [source(2)]);
        });
      },
    );

    test('does not start a network read after the connection drops', () async {
      await loadQueue();
      fakeAsync((time) {
        show(0);
        client.setConnection(LinkConnectionState.disconnected);
        time.elapse(wait);
        expect(prefetched, isEmpty);
        client.setConnection(LinkConnectionState.connected);
        show(0);
        time.elapse(wait);
        expect(prefetched, [source(1)]);
      });
    });

    test(
      'coalesces skips, tolerates a failed read and stops on disposal',
      () async {
        await loadQueue();
        fakeAsync((time) {
          final pending = Completer<void>();
          readMetadata = () => pending.future;
          show(0);
          time.elapse(wait);
          show(1);
          show(2);
          time.elapse(wait);
          expect(prefetched, [source(1)]);
          readMetadata = null;
          pending.completeError(StateError('offline'));
          time.elapse(wait);
          expect(prefetched, [source(1), source(3)]);
          show(1);
          playback.dispose();
          time.elapse(wait);
          expect(prefetched, [source(1), source(3)]);
        });
      },
    );
  });

  test(
    'fetches the covers of the playing song and the next three only',
    () async {
      await settle();
      final songs = [for (var i = 0; i < 55; i++) _desktopSong('long$i')];
      client.push({
        'type': LinkMessageTypes.playerState,
        'state': LinkPlayerState(
          track: songs[5],
          queue: songs,
          index: 5,
          playing: false,
          positionMs: 0,
          updatedMs: 1,
          volume: 1,
        ).toJson(),
      });
      final queue = await playback.queues
          .firstWhere(
            (rows) =>
                rows.length == songs.length &&
                rows.where((row) => row.artUri != null).length == 4,
          )
          .timeout(const Duration(seconds: 2));
      expect(
        artwork,
        unorderedEquals([for (var i = 5; i < 9; i++) desktopCover('long$i')]),
      );
      for (final (i, row) in queue.indexed) {
        // Rows further away fetch their covers once they show.
        expect(row.extras!['artworkRef'], desktopCover('long$i'));
        expect(row.artUri != null, i >= 5 && i < 9);
      }
      expect((await playback.mediaItems.first)!.artUri, queue[5].artUri);
      final resolved = artwork.length;
      client.push({
        'type': LinkMessageTypes.playerState,
        'state': LinkPlayerState(
          track: songs[5],
          queue: songs,
          index: 5,
          playing: false,
          positionMs: 0,
          updatedMs: 2,
          volume: 1,
        ).toJson(),
      });
      await settle();
      expect(artwork, hasLength(resolved));
    },
  );

  test('retries failed artwork after reconnecting without looping', () async {
    artworkUnavailable = true;
    client.push(_state());
    await settle();
    expect((await playback.mediaItems.first)!.artUri, isNull);
    final failed = artwork.length;
    client.push(_state());
    await settle();
    expect(artwork, hasLength(failed));

    artworkUnavailable = false;
    client.onGet = (op, _) => op == LinkOps.state ? _state()['state'] : null;
    client.setConnection(LinkConnectionState.disconnected);
    client.setConnection(LinkConnectionState.connected);
    await settle();
    final item = await withCover();
    expect((await playback.queues.first).first.artUri, item.artUri);
    expect(artwork, hasLength(failed * 2));
  });

  test(
    'queue lookups stay bounded and stop scheduling after disposal',
    () async {
      final directory = await Directory.systemTemp.createTemp('link-cover-');
      addTearDown(() => directory.delete(recursive: true));
      final cover = await File('${directory.path}/a.jpg').writeAsBytes([1]);
      final pending = <Completer<String?>>[];
      extractCover = (_) {
        final reply = Completer<String?>();
        pending.add(reply);
        return reply.future;
      };
      String isrc(int i) => 'USAAA00000${i.toString().padLeft(2, '0')}';
      final songs = [
        for (var i = 0; i < 55; i++) _desktopSong('long$i', isrc: isrc(i)),
      ];
      for (var i = 0; i < 55; i++) {
        lookup.tracks.add(
          LinkLocalTrack(
            linkLocalMedia('mine$i', title: 'Song long$i'),
            isrc: isrc(i),
          ),
        );
      }
      client.push({
        'type': LinkMessageTypes.playerState,
        'state': LinkPlayerState(
          track: songs[5],
          queue: songs,
          index: 5,
          playing: false,
          positionMs: 0,
          updatedMs: 1,
          volume: 1,
        ).toJson(),
      });
      await settle();
      expect(pending, hasLength(4));
      pending.first.complete(cover.path);
      await settle();
      expect(pending, hasLength(5));
      expect((await playback.mediaItems.first)!.artUri, cover.uri);
      playback.dispose();
      final queue = await playback.queues.first;
      for (final reply in pending.skip(1)) {
        reply.complete(cover.path);
      }
      await settle();
      expect(pending, hasLength(5));
      expect(await playback.queues.first, same(queue));
    },
  );

  test('positions move while the desktop plays', () async {
    client.push(_state());
    await settle();
    final states = <PlaybackState>[];
    final subscription = playback.playbackStates.listen(states.add);
    await Future<void>.delayed(const Duration(milliseconds: 50));
    await subscription.cancel();
    expect(states.length, greaterThan(2));

    client.push(_state(playing: false));
    await settle();
    final paused = <PlaybackState>[];
    final quiet = playback.playbackStates.listen(paused.add);
    await Future<void>.delayed(const Duration(milliseconds: 50));
    await quiet.cancel();
    expect(paused, hasLength(1));
  });

  test('controls drive the desktop', () async {
    client.push(_state());
    await settle();
    client.posts.clear();

    await playback.pause();
    await playback.seek(const Duration(seconds: 12));
    await playback.jumpTo(1);
    await playback.setRepeatMode(AudioServiceRepeatMode.all);
    await playback.setVolume(0.7);

    expect(
      [for (final post in client.posts) post.body['action']],
      ['pause', 'seek', 'jump', 'repeat', 'volume'],
    );
    expect(
      client.posts.every((post) => !post.body.containsKey('target')),
      isTrue,
    );
    expect(client.posts[1].body['args'], {'positionMs': 12000});
    expect(client.posts[3].body['args'], {'mode': 'all'});
  });

  test('songs picked on the phone play and queue on the desktop', () async {
    await playback.playAll([
      linkDesktopMedia('a', title: 'A'),
      linkDesktopMedia('b', title: 'B'),
    ], initialIndex: 1);
    final play = client.posts.single;
    expect(play.op, LinkOps.handoffPlay);
    expect(play.body.containsKey('target'), isFalse);
    expect(play.body['index'], 1);
    expect(
      [for (final ref in play.body['queue'] as List) (ref as Map)['songId']],
      ['a', 'b'],
    );

    await playback.enqueue([linkDesktopMedia('c')], playNext: true);
    expect(client.posts.last.op, LinkOps.queueAdd);
    expect(client.posts.last.body.containsKey('target'), isFalse);
    expect(client.posts.last.body['next'], isTrue);
  });

  test('queue rows reorder and remove on the desktop', () async {
    // The first state read lands before this push.
    await settle();
    client.push({
      'type': LinkMessageTypes.playerState,
      'state': LinkPlayerState(
        track: _desktopSong('s0'),
        playing: true,
        positionMs: 0,
        updatedMs: 1,
        queue: [_desktopSong('s0'), _desktopSong('s1'), _desktopSong('s0')],
        index: 0,
      ).toJson(),
    });
    await settle();
    final rows = await playback.queues.first;
    // A song queued twice keeps two rows the queue sheet tells apart.
    expect(identical(rows[0], rows[2]), isFalse);
    client.posts.clear();

    await playback.moveQueueItem(1, 2);
    final moved = await playback.queues.first;
    expect(moved.map((item) => item.title), ['Song s0', 'Song s0', 'Song s1']);
    // Moved rows are the same objects in their new places.
    expect(identical(moved[1], rows[2]), isTrue);
    expect(identical(moved[2], rows[1]), isTrue);

    await playback.removeQueueItem(rows[2]);
    expect((await playback.queues.first).map((item) => item.title), [
      'Song s0',
      'Song s1',
    ]);
    expect(
      [for (final post in client.posts) post.body],
      [
        {
          'action': 'move',
          'args': {'from': 1, 'to': 2},
        },
        {
          'action': 'remove',
          'args': {'index': 1},
        },
      ],
    );
  });

  group('Clear upcoming on the desktop', () {
    void showFive() => client.push({
      'type': LinkMessageTypes.playerState,
      'state': LinkPlayerState(
        track: _desktopSong('s0'),
        playing: true,
        updatedMs: 1,
        queue: [for (var i = 0; i < 5; i++) _desktopSong('s$i')],
        index: 1,
      ).toJson(),
    });

    List<Object?> sentRemovals() => [
      for (final post in client.posts)
        if (post.body['action'] == LinkActions.remove) post.body['args'],
    ];

    test('an older desktop gets one removal at a time, last first', () async {
      await settle();
      showFive();
      await settle();
      final rows = await playback.queues.first;
      client.posts.clear();
      await playback.removeQueueItems(rows.sublist(2));
      // Each index still names its row when the ones after it went first.
      expect(sentRemovals(), [
        {'index': 4},
        {'index': 3},
        {'index': 2},
      ]);
      expect((await playback.queues.first).map((item) => item.title), [
        'Song s0',
        'Song s1',
      ]);
    });

    test('a desktop that takes several gets them in one command', () async {
      final batched = LinkRemotePlayback(
        name: 'Studio PC',
        remote: container.read(linkDesktopRemoteProvider.notifier),
        handoff: LinkHandoff(
          client: client,
          player: FakePhonePlayer(),
          refs: LinkTrackRefCache(lookup: lookup, server: client.server),
          resolver: LinkTrackResolver(lookup: lookup, server: client.server),
        ),
        covers: covers,
        removesMany: () => true,
      );
      addTearDown(batched.dispose);
      container.listen(linkDesktopRemoteProvider, (_, next) {
        batched.update(next);
      });
      await settle();
      showFive();
      await settle();
      final rows = await batched.queues.first;
      client.posts.clear();
      await batched.removeQueueItems(rows.sublist(2));
      expect(sentRemovals(), [
        {
          'indexes': [2, 3, 4],
        },
      ]);
      // The rows go at once, before the desktop's next state.
      expect((await batched.queues.first).map((item) => item.title), [
        'Song s0',
        'Song s1',
      ]);
    });
  });

  test('reports a song file on its way to the desktop', () async {
    final dir = await Directory.systemTemp.createTemp('link_remote_');
    addTearDown(() => dir.delete(recursive: true));
    final path = '${dir.path}/mine.flac';
    await File(path).writeAsBytes([1, 2, 3]);
    client.onPost = (op, body) => switch (op) {
      LinkOps.handoffPlay when body['check'] == true => {
        'resolved': 0,
        'missing': [0],
      },
      _ => {'resolved': 1, 'missing': <int>[]},
    };
    final sending = LinkRemotePlayback(
      name: 'Studio PC',
      remote: container.read(linkDesktopRemoteProvider.notifier),
      handoff: LinkHandoff(
        client: client,
        player: FakePhonePlayer(),
        refs: LinkTrackRefCache(lookup: lookup, server: client.server),
        resolver: LinkTrackResolver(lookup: lookup, server: client.server),
        files: LinkPhoneFiles(copyContentUri: (_) async => null),
      ),
      covers: covers,
    );
    addTearDown(sending.dispose);
    final transfers = <RemoteTransfer?>[];
    final subscription = sending.transfers.listen(transfers.add);
    addTearDown(subscription.cancel);

    await sending.playAll([
      PlayableMedia(
        id: 'mine',
        source: path,
        title: 'Mine',
        artist: 'Artist',
        album: 'Album',
      ),
    ]);
    await settle();
    expect(client.uploads, hasLength(1));
    expect(transfers.first, isNull);
    expect(transfers.whereType<RemoteTransfer>().last.fraction, 1);
    expect(transfers.last, isNull);
  });

  test('keeps the song and position until the desktop state arrives', () async {
    final sent = linkMediaItem(linkLocalMedia('sent', title: 'Sent'));
    final seeded = LinkRemotePlayback(
      name: 'Studio PC',
      remote: container.read(linkDesktopRemoteProvider.notifier),
      handoff: LinkHandoff(
        client: client,
        player: FakePhonePlayer(),
        refs: LinkTrackRefCache(lookup: lookup),
        resolver: LinkTrackResolver(lookup: lookup),
      ),
      covers: covers,
      initialItem: sent,
      initialState: PlaybackState(
        processingState: AudioProcessingState.ready,
        updatePosition: const Duration(seconds: 42),
      ),
    );
    addTearDown(seeded.dispose);
    seeded.update(const LinkRemoteState(loading: true));
    expect((await seeded.mediaItems.first)?.title, 'Sent');
    expect(
      (await seeded.playbackStates.first).updatePosition,
      const Duration(seconds: 42),
    );
  });

  group('a song just moved to the desktop', () {
    const sentRef = TrackRef(title: 'Sent', artist: 'Artist');

    LinkRemotePlayback seeded({Duration wait = linkHandoffArrivalWait}) {
      final seeded = LinkRemotePlayback(
        name: 'Studio PC',
        remote: container.read(linkDesktopRemoteProvider.notifier),
        handoff: LinkHandoff(
          client: client,
          player: FakePhonePlayer(),
          refs: LinkTrackRefCache(lookup: lookup),
          resolver: LinkTrackResolver(lookup: lookup),
        ),
        covers: covers,
        arriving: sentRef,
        arrivalWait: wait,
        initialItem: linkMediaItem(linkLocalMedia('sent', title: 'Sent')),
      );
      addTearDown(seeded.dispose);
      return seeded;
    }

    LinkRemoteState desktopPlaying(TrackRef track) => LinkRemoteState(
      connection: LinkConnectionState.connected,
      player: LinkPlayerState(
        track: track,
        playing: true,
        positionMs: 30000,
        durationMs: 200000,
        updatedMs: 1,
        queue: [track],
        index: 0,
        shuffle: false,
        repeat: LinkRepeatMode.none,
        volume: 1,
      ),
    );

    test('stays on screen until the desktop reports it', () async {
      final moved = seeded();
      moved.update(desktopPlaying(_desktopSong('old')));
      await settle();
      expect((await moved.mediaItems.first)?.title, 'Sent');
      expect((await moved.playbackStates.first).playing, isFalse);

      moved.update(desktopPlaying(sentRef));
      await settle();
      expect((await moved.mediaItems.first)?.title, 'Sent');
      expect((await moved.playbackStates.first).playing, isTrue);

      // The wait is over: later songs show as they play.
      moved.update(desktopPlaying(_desktopSong('next')));
      await settle();
      expect((await moved.mediaItems.first)?.title, 'Song next');
    });

    test('gives way when the desktop never reports it', () async {
      final moved = seeded(wait: const Duration(milliseconds: 1));
      moved.update(desktopPlaying(_desktopSong('old')));
      await Future<void>.delayed(const Duration(milliseconds: 20));
      await settle();
      expect((await moved.mediaItems.first)?.title, 'Song old');
    });
  });

  test('a failed command is logged, not thrown', () async {
    client.onPost = (op, body) => throw StateError('offline');
    client.push(_state());
    await settle();
    await expectLater(playback.next(), completes);
  });

  group('where the music plays', () {
    late _Runtime runtime;
    late ProviderContainer phone;

    setUp(() {
      final states = StreamController<PlaybackState>.broadcast(sync: true);
      addTearDown(() => states.close());
      runtime = _Runtime(states);
      phone = ProviderContainer(
        overrides: [
          linkPhoneClientProvider.overrideWithValue(client),
          musicPlayerRuntimeProvider.overrideWithValue(runtime),
        ],
      );
    });

    tearDown(() => phone.dispose());

    test('the phone takes over when its own player starts', () {
      phone.listen(linkPlaysOnDesktopProvider, (_, _) {});
      runtime.states.add(PlaybackState(playing: true));
      phone.read(linkPlaysOnDesktopProvider.notifier).set(true);
      // Pausing the phone after the handoff keeps the desktop.
      runtime.states.add(PlaybackState());
      expect(phone.read(linkPlaysOnDesktopProvider), isTrue);

      runtime.states.add(PlaybackState(playing: true));
      expect(phone.read(linkPlaysOnDesktopProvider), isFalse);
    });

    test('the phone takes over when the desktop cannot be reached', () {
      phone.listen(linkPlaysOnDesktopProvider, (_, _) {});
      phone.read(linkPlaysOnDesktopProvider.notifier).set(true);
      // The session pauses in the background and reconnects on return.
      client.setConnection(LinkConnectionState.disconnected);
      client.setConnection(LinkConnectionState.connecting);
      client.setConnection(LinkConnectionState.connected);
      expect(phone.read(linkPlaysOnDesktopProvider), isTrue);

      client.setConnection(LinkConnectionState.disconnected);
      client.setConnection(LinkConnectionState.connecting);
      client.setConnection(LinkConnectionState.disconnected);
      expect(phone.read(linkPlaysOnDesktopProvider), isFalse);
    });

    ProviderContainer phoneOf(FakeLinkClient desktop, {bool follow = true}) {
      final container = ProviderContainer(
        overrides: [
          linkPhoneClientProvider.overrideWithValue(desktop),
          musicPlayerRuntimeProvider.overrideWithValue(runtime),
          linkPhoneOptionsProvider.overrideWith(
            () => LinkPhoneOptionsNotifier(
              initial: LinkPhoneOptions(loaded: true, followDesktop: follow),
            ),
          ),
        ],
      );
      addTearDown(container.dispose);
      container.listen(linkPlaysOnDesktopProvider, (_, _) {});
      return container;
    }

    test('the phone follows the desktop when it starts playing', () async {
      final desktop = FakeLinkClient(
        onGet: (op, query) => _state(playing: false)['state'],
      );
      final follower = phoneOf(desktop);
      await settle();
      expect(follower.read(linkPlaysOnDesktopProvider), isFalse);

      desktop.push(_state());
      expect(follower.read(linkPlaysOnDesktopProvider), isTrue);
    });

    test('the phone follows a desktop that plays when it connects', () async {
      final desktop = FakeLinkClient(
        connectionState: LinkConnectionState.disconnected,
        onGet: (op, query) => _state()['state'],
      );
      final follower = phoneOf(desktop);
      await settle();
      expect(follower.read(linkPlaysOnDesktopProvider), isFalse);

      desktop.setConnection(LinkConnectionState.connecting);
      desktop.setConnection(LinkConnectionState.connected);
      await settle();
      expect(follower.read(linkPlaysOnDesktopProvider), isTrue);
    });

    test('the phone keeps its player when following is off', () async {
      final desktop = FakeLinkClient(
        onGet: (op, query) => _state(playing: false)['state'],
      );
      final follower = phoneOf(desktop, follow: false);
      await settle();

      desktop.push(_state());
      expect(follower.read(linkPlaysOnDesktopProvider), isFalse);
    });

    test('a phone that plays keeps its own player', () async {
      final desktop = FakeLinkClient(
        onGet: (op, query) => _state(playing: false)['state'],
      );
      final follower = phoneOf(desktop);
      runtime.states.add(PlaybackState(playing: true));
      await settle();

      desktop.push(_state());
      expect(follower.read(linkPlaysOnDesktopProvider), isFalse);
    });

    test('the phone starting pauses a desktop that plays', () async {
      final desktop = FakeLinkClient(onGet: (op, query) => _state()['state']);
      final follower = phoneOf(desktop);
      runtime.states.add(PlaybackState());
      await settle();
      expect(follower.read(linkPlaysOnDesktopProvider), isTrue);

      runtime.states.add(PlaybackState(playing: true));
      await settle();
      expect(follower.read(linkPlaysOnDesktopProvider), isFalse);
      expect(desktop.posts.single.op, LinkOps.command);
      expect(desktop.posts.single.body['action'], LinkActions.pause);
    });

    test('a late response cannot take over after changing computers', () async {
      final reply = Completer<Object?>();
      final first = FakeLinkClient(onGet: (_, _) => reply.future);
      final second = FakeLinkClient(
        onGet: (_, _) => _state(playing: false)['state'],
      );
      addTearDown(first.close);
      addTearDown(second.close);
      final switching = ProviderContainer(
        overrides: [
          linkPhoneClientProvider.overrideWith(
            (ref) => ref.watch(linkActiveClientProvider),
          ),
          musicPlayerRuntimeProvider.overrideWithValue(runtime),
          linkPhoneOptionsProvider.overrideWith(
            () => LinkPhoneOptionsNotifier(
              initial: const LinkPhoneOptions(
                loaded: true,
                followDesktop: true,
              ),
            ),
          ),
        ],
      );
      addTearDown(switching.dispose);
      final destination = switching.read(linkActiveClientProvider.notifier);
      destination.set(first);
      switching.listen(linkPlaysOnDesktopProvider, (_, _) {});
      expect(first.gets, contains(LinkOps.state));
      destination.set(second);
      await switching.pump();
      reply.complete(_state()['state']);
      await settle();
      expect(switching.read(linkPlaysOnDesktopProvider), isFalse);
      second.push(_state());
      expect(switching.read(linkPlaysOnDesktopProvider), isTrue);
    });

    test('forgetting the destination resets remote playback mode', () {
      final switching = ProviderContainer(
        overrides: [
          linkPhoneClientProvider.overrideWith(
            (ref) => ref.watch(linkActiveClientProvider),
          ),
          musicPlayerRuntimeProvider.overrideWithValue(runtime),
        ],
      );
      addTearDown(switching.dispose);
      switching.read(linkActiveClientProvider.notifier).set(client);
      switching.listen(linkPlaysOnDesktopProvider, (_, _) {});
      switching.read(linkPlaysOnDesktopProvider.notifier).set(true);
      expect(switching.read(linkPlaysOnDesktopProvider), isTrue);

      switching.read(linkActiveClientProvider.notifier).set(null);
      expect(switching.read(linkPlaysOnDesktopProvider), isFalse);
    });

    test('a phone the desktop pauses follows it', () async {
      final desktop = FakeLinkClient(
        onGet: (op, query) => _state(playing: false)['state'],
      );
      final follower = phoneOf(desktop);
      runtime.states.add(PlaybackState(playing: true));
      await settle();
      desktop.push(_state());
      expect(follower.read(linkPlaysOnDesktopProvider), isFalse);

      runtime.states.add(PlaybackState());
      await settle();
      expect(follower.read(linkPlaysOnDesktopProvider), isTrue);
      expect(desktop.posts, isEmpty);
    });

    test('a desktop that plays on does not take over again', () async {
      final desktop = FakeLinkClient(onGet: (op, query) => _state()['state']);
      final follower = phoneOf(desktop);
      await settle();
      expect(follower.read(linkPlaysOnDesktopProvider), isTrue);

      // Picking this phone stays while the desktop moves to its next song.
      follower.read(linkPlaysOnDesktopProvider.notifier).set(false);
      desktop.push(_state(index: 1));
      expect(follower.read(linkPlaysOnDesktopProvider), isFalse);

      // Pausing, then playing again is a new start.
      desktop.push(_state(playing: false, index: 1));
      desktop.push(_state(index: 1));
      expect(follower.read(linkPlaysOnDesktopProvider), isTrue);
    });

    test('the player screens follow the desktop only while it plays', () {
      phone.listen(linkRemotePlaybackProvider, (_, _) {});
      expect(phone.read(linkRemotePlaybackProvider), isNull);
      phone.read(linkPlaysOnDesktopProvider.notifier).set(true);
      expect(phone.read(linkRemotePlaybackProvider)?.name, 'Studio PC');
    });
  });
}
