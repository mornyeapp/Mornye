import 'dart:async';

import 'package:audio_service/audio_service.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/models/settings.dart';
import 'package:mornye/providers/music_player_provider.dart';
import 'package:mornye/services/app_state_database.dart';
import 'package:mornye/services/autoplay_history.dart';
import 'package:mornye/services/autoplay_personalization.dart';
import 'package:mornye/services/listening_statistics.dart';
import 'package:mornye/services/media_chapters.dart';
import 'package:mornye/services/media_kind.dart';
import 'package:mornye/services/media_progress.dart';
import 'package:mornye/services/music_player_service.dart';
import 'package:mornye/services/playback_deck.dart';
import 'package:mornye/services/remote_playback.dart';
import 'package:mornye/services/song_tempo_store.dart';
import 'package:mornye/services/stream_gateway.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'support/music_player_automix_harness.dart'
    show AudioNative, FakeAutoMixAnalyzer;
import 'support/virtual_time.dart';

class _Gateway implements StreamGateway {
  final opened = <String>[];
  final closed = <String>[];
  final info = ValueNotifier<LiveStreamInfo?>(null);

  static String urlOf(String id) => 'http://127.0.0.1:9/relay/${id.hashCode}';

  @override
  Future<String> open(PlayableMedia media) async {
    opened.add(media.id);
    return urlOf(media.id);
  }

  @override
  Future<void> close(String mediaId) async => closed.add(mediaId);

  @override
  ValueListenable<LiveStreamInfo?> get live => info;
}

class _OtherDevice extends Fake implements RemotePlayback {}

/// Keeps every saved queue; nothing reaches a database.
class _Sessions extends Fake implements AppStateDatabase {
  final saved = <String>[];

  @override
  Future<void> savePlaybackSession({
    required Uint8List mediaJson,
    required int index,
    required int positionMs,
    required bool shuffle,
    required String repeatMode,
  }) async => saved.add(String.fromCharCodes(mediaJson));

  @override
  Future<bool> updatePlaybackSessionState({
    required int index,
    required int positionMs,
    required bool shuffle,
    required String repeatMode,
  }) async => saved.isNotEmpty;

  @override
  Future<void> clearPlaybackSession() async {}

  @override
  Future<void> archivePlaybackSession(Map<String, dynamic> media) async {}
}

class _Learning extends AutoplayPersonalization {
  _Learning() : super(load: () async => null, save: (_) async {});

  final begun = <String>[];

  @override
  void begin(AutoplayLearningTrack track) {
    begun.add(track.source);
    super.begin(track);
  }
}

class _Recorder extends ListeningRecorder {
  _Recorder()
    : super(
        write: (_) async {},
        elapsed: () => Duration.zero,
        now: DateTime.now,
      );

  final tracks = <String>[];

  @override
  void update(
    ListeningTrack? track, {
    required bool playing,
    bool ended = false,
  }) {
    if (track != null) tracks.add(track.key);
    super.update(track, playing: playing, ended: ended);
  }
}

const _station = PlayableMedia(
  id: 'radio:custom:0123456789abcdef',
  kind: MediaKind.radio,
  collectionId: 'radio:custom:0123456789abcdef',
  source: 'https://stream.example.com/live',
  title: 'Example FM',
  artist: 'Example City',
);

const _episode = PlayableMedia(
  id: 'episode:aaaaaaaaaaaaaaaa:bbbbbbbbbbbbbbbb',
  kind: MediaKind.episode,
  collectionId: 'podcast:aaaaaaaaaaaaaaaa',
  source: '/podcasts/episode.mp3',
  title: 'Episode One',
  artist: 'Example Show',
  album: 'Example Show',
);

const _streamedEpisode = PlayableMedia(
  id: 'episode:aaaaaaaaaaaaaaaa:cccccccccccccccc',
  kind: MediaKind.episode,
  collectionId: 'podcast:aaaaaaaaaaaaaaaa',
  source: 'https://cdn.example.com/episode-two.mp3',
  title: 'Episode Two',
  artist: 'Example Show',
  album: 'Example Show',
);

const _book = 'book:dddddddddddddddd';

PlayableMedia _bookPart(int part) => PlayableMedia(
  id: '$_book:$part',
  kind: MediaKind.book,
  collectionId: _book,
  source: '/books/part$part.m4b',
  title: 'Part ${part + 1}',
  artist: 'Example Author',
  album: 'Example Book',
);

const _song = PlayableMedia(
  id: 'song',
  source: '/music/song.flac',
  title: 'Song',
  artist: 'Artist',
);

const _minute = Duration(minutes: 1);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  SharedPreferences.setMockInitialValues({});
  sqfliteFfiInit();

  late VirtualTime time;
  late AudioNative native;
  late _Gateway gateway;
  late _Sessions sessions;
  late _Learning learning;
  late _Recorder recorder;
  late Database database;
  late MediaProgressStore progress;
  late MediaChapters chapters;
  late SongTempoStore songTempos;
  late MusicPlayerRuntime runtime;
  late MusicPlayerHandler handler;
  late FakeAutoMixAnalyzer analyzer;
  late int autoplayLoads;

  setUp(() async {
    time = VirtualTime();
    autoMixStopwatch = time.stopwatch;
    addTearDown(() => autoMixStopwatch = Stopwatch.new);
    database = await MediaProgressStore.openWithFactory(
      databaseFactoryFfi,
      inMemoryDatabasePath,
    );
    progress = MediaProgressStore.withDatabase(database);
    gateway = _Gateway();
    sessions = _Sessions();
    learning = _Learning();
    recorder = _Recorder();
    chapters = MediaChapters();
    songTempos = SongTempoStore(read: () async => null, write: (_) async {});
    analyzer = FakeAutoMixAnalyzer();
    autoplayLoads = 0;
    time.zone.run(() {
      native = AudioNative(time.stopwatch)..install();
      runtime = MusicPlayerRuntime(
        settings: const AppSettings(
          musicHaptics: false,
          autoplay: false,
          autoMix: false,
          gaplessPlayback: false,
          autoplayPersonalization: true,
          skipForwardSeconds: 45,
          skipBackSeconds: 10,
          playbackSpeed: 1.25,
        ),
        dependencies: PlaybackDependencies(
          streamGateway: gateway,
          progressStore: progress,
          songTempoStore: songTempos,
          chapters: chapters,
          sessionDatabase: sessions,
          recorder: recorder,
          createPersonalization: () => learning,
        ),
      );
      runtime.configure(runtime.settings);
      handler = MusicPlayerHandler(
        runtime: runtime,
        autoMixAnalyzer: analyzer,
        autoplayLibraryLoader: (_) async {
          autoplayLoads++;
          return const [_song];
        },
        autoplayHistory: AutoplayHistory(
          read: () async => null,
          write: (_) async {},
        ),
      );
    });
  });

  tearDown(() async {
    await handler.dispose();
    await runtime.dispose();
    await database.close();
    playbackPitch.value = PlaybackPitch.none;
  });

  Future<void> eventually(
    Future<bool> Function() ready, {
    String reason = 'the expected state',
  }) async {
    // Up to 20 s of virtual time, past the longest reconnect wait.
    for (var i = 0; i < 1000; i++) {
      if (await ready()) return;
      await Future<void>.delayed(const Duration(milliseconds: 20));
    }
    fail('Playback did not reach $reason');
  }

  Future<void> until(bool Function() ready, {String reason = 'it'}) =>
      eventually(() async => ready(), reason: reason);

  String? source() => native.sources['music-player'];
  int? position() => native.positions['music-player'];
  List<MediaAction?> controls() => [
    for (final control in handler.playbackState.value.controls) control.action,
  ];

  void kindTest(String description, Future<void> Function() body) =>
      test(description, () => time.run(body));

  group('a station', () {
    kindTest('opens through the gateway, which closes it after', () async {
      await handler.setQueueAndPlay([_station, _song]);
      await until(() => source() == _Gateway.urlOf(_station.id));
      expect(gateway.opened, [_station.id]);
      final item = handler.mediaItem.value!;
      expect(item.isLive, isTrue);
      expect(item.duration, isNull);

      await handler.skipToNext();
      await until(() => source() == _song.source);
      expect(gateway.closed, contains(_station.id));
    });

    kindTest('has no artist to call unknown', () async {
      const plain = PlayableMedia(
        id: 'radio:custom:fedcba9876543210',
        kind: MediaKind.radio,
        collectionId: 'radio:custom:fedcba9876543210',
        source: 'https://plain.example.com/live',
        title: 'Plain FM',
        artist: '',
      );
      await handler.setQueueAndPlay([plain]);
      await until(() => source() == _Gateway.urlOf(plain.id));
      // Empty, so screens fall back to the station's own description.
      expect(handler.mediaItem.value!.artist, '');
    });

    kindTest('offers no seeking and ignores it', () async {
      await handler.setQueueAndPlay([_station]);
      await until(() => source() == _Gateway.urlOf(_station.id));
      await until(() => native.playing.contains('music-player'));
      final state = handler.playbackState.value;
      expect(state.systemActions, {
        MediaAction.skipToPrevious,
        MediaAction.skipToNext,
      });
      expect(controls(), [
        MediaAction.skipToPrevious,
        MediaAction.pause,
        MediaAction.skipToNext,
      ]);
      expect(state.androidCompactActionIndices, [0, 1, 2]);

      final seeks = native.calls.where((call) => call.$2 == 'seek').length;
      await handler.seek(const Duration(seconds: 40));
      await handler.fastForward();
      await handler.rewind();
      expect(native.calls.where((call) => call.$2 == 'seek'), hasLength(seeks));
      // An engine's length for the stream is ignored.
      await native.event('music-player', 'audio.onDuration', 90000);
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(handler.mediaItem.value!.duration, isNull);
      expect(handler.canSleepAtItemEnd, isFalse);
    });

    kindTest('reconnects when its stream ends instead of moving on', () async {
      await handler.setQueueAndPlay([_station, _song]);
      await until(() => native.playing.contains('music-player'));
      await native.complete('music-player');
      await until(() => gateway.opened.length == 2, reason: 'a reconnect');
      await until(() => native.playing.contains('music-player'));
      expect(handler.mediaItem.value!.id, _station.id);
      expect(handler.playbackState.value.queueIndex, 0);
      expect(source(), _Gateway.urlOf(_station.id));
    });

    kindTest('reports the failure after six reconnects in a row', () async {
      await handler.setQueueAndPlay([_station, _song]);
      // Each drop comes after the connection before it started playing.
      for (var attempt = 1; attempt <= 7; attempt++) {
        await until(
          () =>
              gateway.opened.length == attempt &&
              handler.playbackState.value.processingState ==
                  AudioProcessingState.ready,
          reason: 'connection $attempt',
        );
        await native.complete('music-player');
      }
      await until(
        () =>
            handler.playbackState.value.processingState ==
            AudioProcessingState.error,
        reason: 'the reported failure',
      );
      expect(handler.mediaItem.value!.id, _station.id);
    });

    kindTest('shows the title on air but never saves it', () async {
      await handler.setQueueAndPlay([_station]);
      await until(() => native.playing.contains('music-player'));
      gateway.info.value = LiveStreamInfo(
        mediaId: _station.id,
        title: 'Live Show Hour',
      );
      var item = handler.mediaItem.value!;
      expect(item.title, 'Example FM');
      expect(item.artist, 'Live Show Hour');
      expect(item.extras?['liveTitle'], 'Live Show Hour');
      expect(handler.queue.value.single.artist, 'Example City');

      await handler.pause();
      expect(sessions.saved, isNotEmpty);
      expect(sessions.saved.any((json) => json.contains('Live Show')), isFalse);

      // Another stream's title is not this station's.
      gateway.info.value = const LiveStreamInfo(mediaId: 'other', title: 'X');
      item = handler.mediaItem.value!;
      expect(item.artist, 'Example City');
      expect(item.extras?.containsKey('liveTitle'), isFalse);
    });

    kindTest('Previous goes to the item before, never to a start', () async {
      await handler.setQueueAndPlay([_song, _station], initialIndex: 1);
      await until(() => native.playing.contains('music-player'));
      handler.playbackState.add(
        handler.playbackState.value.copyWith(
          updatePosition: const Duration(seconds: 30),
        ),
      );
      await handler.skipToPrevious();
      await until(() => source() == _song.source);
    });

    kindTest('plays at 1 and restores the app speed for a song', () async {
      expect(playbackSpeed.value, 1.25);
      await handler.setQueueAndPlay([_station, _song]);
      await until(() => native.playing.contains('music-player'));
      expect(playbackSpeed.value, 1);
      await handler.skipToNext();
      await until(() => source() == _song.source);
      expect(playbackSpeed.value, 1.25);
    });
  });

  group('an episode', () {
    setUp(() {
      native.durations[_episode.source] = 60 * 60000;
    });

    Future<MediaProgress?> stored() => progress.read(_episode.id);

    kindTest('resumes where it stopped and saves on pause and seek', () async {
      await progress.save(
        mediaId: _episode.id,
        kind: MediaKind.episode,
        collectionId: _episode.collectionId!,
        position: _minute * 20,
        duration: _minute * 60,
      );
      await handler.setQueueAndPlay([_episode, _song]);
      await until(() => native.playing.contains('music-player'));
      expect(position(), (_minute * 20).inMilliseconds);

      native.positions['music-player'] = (_minute * 21).inMilliseconds;
      await handler.pause();
      await eventually(
        () async => (await stored())?.position == _minute * 21,
        reason: 'the pause save',
      );

      await handler.seek(_minute * 25);
      await eventually(
        () async => (await stored())?.position == _minute * 25,
        reason: 'the seek save',
      );

      await handler.play();
      await until(() => native.playing.contains('music-player'));
      native.positions['music-player'] = (_minute * 26).inMilliseconds;
      handler.playbackState.add(
        handler.playbackState.value.copyWith(updatePosition: _minute * 26),
      );
      await handler.skipToNext();
      await until(() => source() == _song.source);
      await eventually(
        () async =>
            ((await stored())?.position ?? Duration.zero) >= _minute * 26,
        reason: 'the save before the next item',
      );
      expect((await stored())!.finished, isFalse);
    });

    MusicPlayerController controller() =>
        MusicPlayerController(runtime: runtime);

    kindTest('keeps a mark made by hand while it is loaded', () async {
      await handler.setQueueAndPlay([_episode], initialPosition: _minute * 20);
      await until(() => position() == (_minute * 20).inMilliseconds);
      await until(() => handler.mediaItem.value?.duration == _minute * 60);
      await handler.pause();
      await controller().followMark({_episode.id}, finished: true);
      expect(position(), (_minute * 60).inMilliseconds);
      // Leaving it saves its place once more.
      await handler.setQueueAndPlay([_song]);
      await until(() => source() == _song.source);
      await eventually(() async => (await stored())?.finished ?? false);

      await handler.setQueueAndPlay([_episode], initialPosition: _minute * 20);
      await until(() => position() == (_minute * 20).inMilliseconds);
      await handler.pause();
      await controller().followMark({_episode.id}, finished: false);
      expect(position(), 0);
      // Another item stays where it is.
      await handler.seek(_minute * 5);
      await controller().followMark({_song.id}, finished: true);
      expect(position(), (_minute * 5).inMilliseconds);
    });

    kindTest('starts over with Previous before a restored one plays', () async {
      await progress.save(
        mediaId: _episode.id,
        kind: MediaKind.episode,
        collectionId: _episode.collectionId!,
        position: _minute * 20,
        duration: _minute * 60,
      );
      await handler.restoreSession(
        items: [_episode],
        index: 0,
        position: Duration.zero,
        shuffle: false,
      );
      await handler.skipToPrevious();
      expect(handler.playbackState.value.position, Duration.zero);
      await eventually(
        () async => (await stored())?.position == Duration.zero,
        reason: 'the start saved',
      );
      await handler.play();
      await until(() => native.playing.contains('music-player'));
      await Future<void>.delayed(const Duration(seconds: 2));
      expect(position() ?? 0, lessThan(_minute.inMilliseconds));
    });

    kindTest('starts at a given zero instead of resuming', () async {
      await progress.save(
        mediaId: _episode.id,
        kind: MediaKind.episode,
        collectionId: _episode.collectionId!,
        position: _minute * 20,
        duration: _minute * 60,
      );
      await handler.setQueueAndPlay([_episode], initialPosition: Duration.zero);
      await until(() => native.playing.contains('music-player'));
      expect(position() ?? 0, 0);

      await handler.setQueueAndPlay([_episode], initialPosition: _minute * 5);
      await until(() => position() == (_minute * 5).inMilliseconds);
    });

    kindTest('is marked finished when it completes', () async {
      await handler.setQueueAndPlay([_episode, _song]);
      await until(() => native.playing.contains('music-player'));
      await native.complete('music-player');
      await until(() => source() == _song.source);
      await eventually(
        () async => (await stored())?.finished ?? false,
        reason: 'the finished mark',
      );
    });

    kindTest('skips by the seconds the settings name', () async {
      await handler.setQueueAndPlay([_episode]);
      await until(() => native.playing.contains('music-player'));
      await handler.pause();
      await handler.seek(_minute * 10);
      await handler.fastForward();
      expect(position(), (_minute * 10).inMilliseconds + 45000);
      await handler.rewind();
      await handler.rewind();
      expect(position(), (_minute * 10).inMilliseconds + 25000);
      await handler.seek(const Duration(seconds: 4));
      await handler.rewind();
      expect(position(), 0);
    });

    kindTest('shows skip controls in the notification', () async {
      await handler.setQueueAndPlay([_episode, _song]);
      await until(() => native.playing.contains('music-player'));
      final state = handler.playbackState.value;
      expect(controls(), [
        MediaAction.rewind,
        MediaAction.pause,
        MediaAction.fastForward,
        MediaAction.skipToNext,
      ]);
      expect(state.androidCompactActionIndices, [0, 1, 2]);
      expect(
        state.systemActions,
        containsAll([
          MediaAction.seek,
          MediaAction.fastForward,
          MediaAction.rewind,
        ]),
      );

      await handler.skipToNext();
      await until(() => source() == _song.source);
      // A song keeps today's controls.
      expect(controls(), [
        MediaAction.custom,
        MediaAction.skipToPrevious,
        MediaAction.pause,
        MediaAction.skipToNext,
        MediaAction.custom,
      ]);
      expect(handler.playbackState.value.androidCompactActionIndices, [
        1,
        2,
        3,
      ]);
      expect(
        handler.playbackState.value.systemActions,
        isNot(contains(MediaAction.fastForward)),
      );
    });

    kindTest('streamed from its address opens through the gateway', () async {
      await handler.setQueueAndPlay([_streamedEpisode, _song]);
      await until(() => source() == _Gateway.urlOf(_streamedEpisode.id));
      await handler.skipToNext();
      await until(() => source() == _song.source);
      expect(gateway.closed, contains(_streamedEpisode.id));
    });
  });

  group('a song', () {
    kindTest('starts at zero, or at the position given', () async {
      native.durations[_song.source] = 4 * 60000;
      await handler.setQueueAndPlay([_song]);
      await until(() => native.playing.contains('music-player'));
      expect(position() ?? 0, 0);

      await handler.setQueueAndPlay([_song], initialPosition: _minute);
      await until(() => position() == _minute.inMilliseconds);
    });

    kindTest('Next on the last one starts over with Repeat all', () async {
      const other = PlayableMedia(
        id: 'other',
        source: '/music/other.flac',
        title: 'Other',
        artist: 'Artist',
      );
      await handler.setQueueAndPlay([_song, other], initialIndex: 1);
      await until(() => source() == other.source);
      // Without Repeat all it stays, and says that nothing follows.
      final ends = queueEndReached.value;
      await handler.skipToNext();
      expect(handler.playbackState.value.queueIndex, 1);
      expect(queueEndReached.value, ends + 1);
      await handler.setRepeatMode(AudioServiceRepeatMode.one);
      await handler.skipToNext();
      expect(handler.playbackState.value.queueIndex, 1);
      expect(queueEndReached.value, ends + 2);

      await handler.setRepeatMode(AudioServiceRepeatMode.all);
      await handler.skipToNext();
      await until(() => source() == _song.source);
      await handler.skipToNext();
      expect(queueEndReached.value, ends + 2);
      await until(() => source() == other.source);
      await handler.skipToNext();
      await until(() => source() == _song.source);

      await handler.setShuffleMode(AudioServiceShuffleMode.all);
      await handler.skipToNext();
      await handler.skipToNext();
      await until(() => handler.playbackState.value.queueIndex == 0);
    });

    kindTest(
      'plays at its own speed and pitch, the next at the app\'s',
      () async {
        const other = PlayableMedia(
          id: 'other',
          source: '/music/other.flac',
          title: 'Other',
          artist: 'Artist',
        );
        const own = SongTempo(speed: 1.5, keepPitch: false, pitch: 2);
        await songTempos.save(SongTempoStore.keyFor(_song), own);
        await progress.setSpeed(_book, 1.75);
        await handler.setQueueAndPlay([_song, other, _bookPart(0), _episode]);
        await until(() => native.playing.contains('music-player'));
        expect(handler.songTempo.value, own);
        expect(playbackSpeed.value, 1.5);
        expect(
          playbackPitch.value,
          const PlaybackPitch(semitones: 2, followsRate: true),
        );

        // A song without its own values plays at the settings.
        await handler.skipToNext();
        await until(() => source() == other.source);
        expect(handler.songTempo.value, isNull);
        expect(playbackSpeed.value, 1.25);
        expect(playbackPitch.value, PlaybackPitch.none);

        // Remembering applies at once, and changes follow.
        await handler.setSongTempo(const SongTempo(speed: 0.75));
        expect(playbackSpeed.value, 0.75);
        expect(songTempos.tempoFor(SongTempoStore.keyFor(other))?.speed, 0.75);
        await handler.setSongTempo(const SongTempo(speed: 0.75, pitch: -1));
        expect(playbackPitch.value, const PlaybackPitch(semitones: -1));
        // Forgetting returns to the settings.
        await handler.setSongTempo(null);
        expect(songTempos.tempoFor(SongTempoStore.keyFor(other)), isNull);
        expect(playbackSpeed.value, 1.25);
        expect(playbackPitch.value, PlaybackPitch.none);

        // A book keeps its own speed and voices their pitch; a song's values
        // never reach it, and the song API leaves it alone.
        await handler.skipToQueueItem(2);
        await until(() => source() == _bookPart(0).source);
        await until(
          () => playbackSpeed.value == 1.75,
          reason: 'the book speed',
        );
        expect(handler.songTempo.value, isNull);
        expect(playbackPitch.value, PlaybackPitch.none);
        await handler.setSongTempo(const SongTempo(speed: 0.5));
        expect(playbackSpeed.value, 1.75);

        // A show without a speed of its own plays at the app's speed.
        await handler.skipToQueueItem(3);
        await until(() => source() == _episode.source);
        await until(() => playbackSpeed.value == 1.25, reason: 'the app speed');
        expect(handler.songTempo.value, isNull);

        // Back to the remembered song, which starts at its own values.
        await handler.skipToQueueItem(0);
        await until(() => source() == _song.source);
        expect(playbackSpeed.value, 1.5);
        expect(
          playbackPitch.value,
          const PlaybackPitch(semitones: 2, followsRate: true),
        );
      },
    );

    kindTest('Play together sets its values aside until it ends', () async {
      const own = SongTempo(speed: 1.5, pitch: 2);
      await songTempos.save(SongTempoStore.keyFor(_song), own);
      await handler.setQueueAndPlay([_song]);
      await until(() => native.playing.contains('music-player'));
      expect(playbackSpeed.value, 1.5);

      runtime.overrideSettings((s) => s.copyWith(playbackSpeed: 1));
      expect(playbackSpeed.value, 1);
      expect(playbackPitch.value, PlaybackPitch.none);
      runtime.overrideSettings(null);
      expect(playbackSpeed.value, 1.5);
      expect(playbackPitch.value, const PlaybackPitch(semitones: 2));
    });

    kindTest(
      'values that finish loading late reach the playing song',
      () async {
        final stored = Completer<String?>();
        await handler.dispose();
        await runtime.dispose();
        songTempos = SongTempoStore(
          read: () => stored.future,
          write: (_) async {},
        );
        time.zone.run(() {
          runtime = MusicPlayerRuntime(
            settings: runtime.settings,
            dependencies: PlaybackDependencies(
              streamGateway: gateway,
              progressStore: progress,
              songTempoStore: songTempos,
              chapters: chapters,
              sessionDatabase: sessions,
              recorder: recorder,
              createPersonalization: _Learning.new,
            ),
          );
          runtime.configure(runtime.settings);
          handler = MusicPlayerHandler(
            runtime: runtime,
            autoMixAnalyzer: analyzer,
            autoplayHistory: AutoplayHistory(
              read: () async => null,
              write: (_) async {},
            ),
          );
        });
        await handler.setQueueAndPlay([_song]);
        await until(() => native.playing.contains('music-player'));
        expect(playbackSpeed.value, 1.25);
        stored.complete(
          '{"${SongTempoStore.keyFor(_song)}":{"s":0.5,"k":true,"p":0}}',
        );
        await until(() => playbackSpeed.value == 0.5, reason: 'the late speed');
        expect(handler.songTempo.value, const SongTempo(speed: 0.5));
      },
    );
  });

  group('music features', () {
    kindTest('learn and count songs only', () async {
      await handler.setQueueAndPlay([_episode, _station, _bookPart(0), _song]);
      await until(() => native.playing.contains('music-player'));
      await handler.skipToNext();
      await until(() => source() == _Gateway.urlOf(_station.id));
      await handler.skipToNext();
      await until(() => source() == _bookPart(0).source);
      expect(learning.begun, isEmpty);
      expect(recorder.tracks, isEmpty);

      await handler.skipToNext();
      await until(() => source() == _song.source);
      expect(learning.begun, [_song.source]);
      expect(recorder.tracks, contains(_song.source));
    });

    kindTest('Autoplay never follows an episode', () async {
      runtime.configure(runtime.settings.copyWith(autoplay: true));
      await handler.setQueueAndPlay([_episode]);
      await until(() => native.playing.contains('music-player'));
      await Future<void>.delayed(const Duration(seconds: 2));
      expect(autoplayLoads, 0);
      expect(handler.queue.value, hasLength(1));
    });

    kindTest('AutoMix never mixes an audiobook file', () async {
      runtime.configure(runtime.settings.copyWith(autoMix: true));
      native.durations[_bookPart(0).source] = 120000;
      await handler.setQueueAndPlay([_bookPart(0), _bookPart(1)]);
      await until(() => native.playing.contains('music-player'));
      await handler.seek(const Duration(seconds: 110));
      await Future<void>.delayed(const Duration(seconds: 5));
      expect(analyzer.calls, isEmpty);
      expect(native.live.where((id) => id.startsWith('music-mix-')), isEmpty);
    });
  });

  group('an audiobook', () {
    const chapterList = [
      MediaChapter(title: 'Opening', start: Duration.zero),
      MediaChapter(title: 'Middle', start: Duration(seconds: 10)),
      MediaChapter(title: 'Closing', start: Duration(seconds: 20)),
    ];

    setUp(() {
      chapters.register(MediaKind.book, (_) async => chapterList);
    });

    kindTest('plays its files in order with shuffle on', () async {
      await handler.setShuffleMode(AudioServiceShuffleMode.all);
      final parts = [for (var part = 0; part < 12; part++) _bookPart(part)];
      await handler.setQueueAndPlay(parts, initialIndex: 3);
      await until(() => handler.currentChapters.value.length == 3);
      expect(
        [for (final item in handler.queue.value) item.id],
        [for (final part in parts) part.id],
      );
      expect(handler.playbackState.value.queueIndex, 3);

      await handler.skipToPrevious();
      await until(() => handler.mediaItem.value?.id == _bookPart(2).id);

      // Repeat all left on for songs does not begin the book again.
      await handler.setRepeatMode(AudioServiceRepeatMode.all);
      await handler.skipToQueueItem(11);
      await until(() => handler.currentChapters.value.length == 3);
      await handler.seek(const Duration(seconds: 25));
      await handler.skipToNext();
      expect(handler.mediaItem.value?.id, _bookPart(11).id);
    });

    kindTest('stops when it is marked finished while it plays', () async {
      native.durations[_bookPart(0).source] = 60 * 60000;
      await handler.setQueueAndPlay([_bookPart(0), _bookPart(1)]);
      await until(() => native.playing.contains('music-player'));
      await until(() => handler.mediaItem.value?.duration == _minute * 60);
      await MusicPlayerController(runtime: runtime).followMark(
        {_bookPart(0).id, _bookPart(1).id},
        finished: true,
        pause: true,
      );
      expect(handler.playbackState.value.playing, isFalse);
      expect(handler.mediaItem.value?.id, _bookPart(0).id);
    });

    kindTest('pauses before the computer sleeps, not another device', () async {
      native.durations[_bookPart(0).source] = 60 * 60000;
      await handler.setQueueAndPlay([_bookPart(0)]);
      await until(() => native.playing.contains('music-player'));
      await MusicPlayerController(
        runtime: runtime,
        remote: _OtherDevice.new,
      ).pauseHere();
      expect(handler.playbackState.value.playing, isTrue);
      await MusicPlayerController(runtime: runtime).pauseHere();
      expect(handler.playbackState.value.playing, isFalse);
      expect(handler.mediaItem.value?.id, _bookPart(0).id);
    });

    kindTest('starts a file at a given zero, resumes the others', () async {
      for (final (part, minutes) in [(0, 7), (1, 12)]) {
        native.durations[_bookPart(part).source] = 60 * 60000;
        await progress.save(
          mediaId: _bookPart(part).id,
          kind: MediaKind.book,
          collectionId: _book,
          position: _minute * minutes,
          duration: _minute * 60,
        );
      }
      await handler.setQueueAndPlay(
        [_bookPart(0), _bookPart(1)],
        initialIndex: 1,
        initialPosition: Duration.zero,
      );
      await until(() => native.playing.contains('music-player'));
      expect(handler.mediaItem.value!.id, _bookPart(1).id);
      expect(position() ?? 0, 0);

      // Moving inside the queue still picks a file up where it stopped.
      await handler.skipToQueueItem(0);
      await until(
        () => position() == (_minute * 7).inMilliseconds,
        reason: 'the stored position of the first file',
      );
    });

    kindTest('plays at its own speed and keeps it', () async {
      await progress.setSpeed(_book, 1.5);
      await handler.setQueueAndPlay([_bookPart(0), _song]);
      await until(() => playbackSpeed.value == 1.5, reason: 'the book speed');
      expect(handler.collectionSpeed.value, 1.5);
      expect(runtime.settings.playbackSpeed, 1.25);

      await handler.setCollectionSpeed(1.75);
      expect(playbackSpeed.value, 1.75);
      expect(await progress.speedFor(_book), 1.75);

      // Next would move by chapter here.
      await handler.skipToQueueItem(1);
      await until(() => source() == _song.source);
      expect(playbackSpeed.value, 1.25);
      expect(handler.collectionSpeed.value, isNull);
    });

    kindTest('keeps the voice at its own pitch', () async {
      runtime.configure(
        runtime.settings.copyWith(playbackPitch: 3, playbackKeepPitch: false),
      );
      expect(playbackPitch.value.semitones, 3);
      await handler.setQueueAndPlay([_bookPart(0), _song]);
      await until(() => native.playing.contains('music-player'));
      expect(playbackPitch.value, PlaybackPitch.none);

      await handler.skipToQueueItem(1);
      await until(() => source() == _song.source);
      expect(
        playbackPitch.value,
        const PlaybackPitch(semitones: 3, followsRate: true),
      );
    });

    kindTest('Next and Previous move by chapter inside the file', () async {
      await handler.setQueueAndPlay([
        _song,
        _bookPart(0),
        _bookPart(1),
      ], initialIndex: 1);
      await until(() => handler.currentChapters.value.length == 3);
      await handler.pause();
      await handler.seek(const Duration(seconds: 12));
      await handler.skipToNext();
      expect(position(), 20000);
      await handler.skipToPrevious();
      expect(position(), 10000);
      await handler.skipToPrevious();
      expect(position(), 0);
      expect(handler.mediaItem.value!.id, _bookPart(0).id);
      // The first chapter's start leaves the file backwards.
      await handler.skipToPrevious();
      await until(() => source() == _song.source);

      await handler.skipToNext();
      await until(() => handler.mediaItem.value?.id == _bookPart(0).id);
      await until(() => handler.currentChapters.value.length == 3);
      await handler.pause();
      await handler.seek(const Duration(seconds: 25));
      // The last chapter leaves the file forwards.
      await handler.skipToNext();
      await until(() => handler.mediaItem.value?.id == _bookPart(1).id);
    });

    kindTest('sleeps at the end of the chapter that plays', () async {
      await handler.setQueueAndPlay([_bookPart(0)]);
      await until(() => handler.currentChapters.value.length == 3);
      await until(() => native.playing.contains('music-player'));
      await handler.seek(const Duration(seconds: 12));
      handler.setSleepTimerEndOfChapter();
      expect(handler.sleepTimerMode.value, SleepTimerMode.endOfChapter);
      native.positions['music-player'] = 18000;
      await Future<void>.delayed(const Duration(seconds: 1));
      expect(native.playing, contains('music-player'));
      native.positions['music-player'] = 20300;
      await until(() => !native.playing.contains('music-player'));
      expect(handler.playbackState.value.playing, isFalse);
      expect(handler.sleepTimerMode.value, SleepTimerMode.off);
      expect(handler.pausedBySleepTimer.value, isTrue);
    });
  });
}
