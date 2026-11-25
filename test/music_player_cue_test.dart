import 'dart:async';
import 'dart:typed_data';

import 'package:audio_session/audio_session.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/models/settings.dart';
import 'package:mornye/services/app_state_database.dart';
import 'package:mornye/services/autoplay_personalization.dart';
import 'package:mornye/services/autoplay_ranker.dart';
import 'package:mornye/services/autoplay_taste.dart';
import 'package:mornye/services/listening_statistics.dart';
import 'package:mornye/services/music_player_service.dart';
import 'package:mornye/services/playback_deck.dart';
import 'package:mornye/services/source_deletion_events.dart';
import 'package:mornye/services/source_metadata_events.dart';
import 'package:mornye/services/suggestion_outcomes.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// One engine player: positions, states and completion arrive when a test
/// sends them.
class _FileDeck implements PlaybackDeck {
  _FileDeck(this.id);

  final String id;
  @override
  PlaybackDeckState state = PlaybackDeckState.stopped;
  Duration position = Duration.zero;
  final sources = <String>[];
  final seeks = <Duration>[];
  final volumes = <double>[];
  int disposals = 0;
  final positions = StreamController<Duration>.broadcast();
  final states = StreamController<PlaybackDeckState>.broadcast();
  final completions = StreamController<void>.broadcast();
  final durations = StreamController<Duration>.broadcast();

  void tick(Duration value) {
    position = value;
    positions.add(value);
  }

  @override
  bool get isDirect => false;
  @override
  PlaybackTempoSupport get tempoSupport => PlaybackTempoSupport.full;
  @override
  bool get needsSourceReload => false;
  @override
  Stream<PlaybackDeckState> get onPlayerStateChanged => states.stream;
  @override
  Stream<Duration> get onPositionChanged => positions.stream;
  @override
  Stream<Duration> get onDurationChanged => durations.stream;
  @override
  Stream<void> get onPlayerComplete => completions.stream;
  @override
  void startPositionUpdates(Duration interval, {bool Function()? wanted}) {}
  @override
  Future<void> configureOutput() async {}
  @override
  Future<void> setVolume(double volume) async => volumes.add(volume);
  @override
  Future<void> setPlaybackRate(double rate) async {}
  @override
  Future<void> setNetworkSource(String url, {bool arriving = false}) async =>
      sources.add(url);
  @override
  Future<void> setFileSource(
    String path, {
    bool preferBitPerfect = false,
    bool directUsb = false,
    bool allowDop = false,
    bool requiresDsd = false,
    bool allowFixedVolume = false,
    bool dapExclusive = false,
    int usbMaxSampleRate = 0,
    bool usbDitherHighPass = false,
  }) async {
    sources.add(path);
    position = Duration.zero;
  }

  @override
  Future<void> cancelPreparation() async {}
  @override
  Future<void> resume() async {
    state = PlaybackDeckState.playing;
    states.add(state);
  }

  @override
  Future<void> pause() async {
    state = PlaybackDeckState.paused;
    states.add(state);
  }

  @override
  Future<void> seek(Duration value) async {
    seeks.add(value);
    position = value;
  }

  @override
  Future<void> stop() async {
    state = PlaybackDeckState.stopped;
    states.add(state);
  }

  @override
  Future<bool> setNextDeck(PlaybackDeck? next) async => false;
  @override
  Future<Duration?> getCurrentPosition() async => position;
  @override
  Future<Duration?> getDuration() async => const Duration(minutes: 10);
  @override
  Future<void> dispose() async {
    disposals++;
    await positions.close();
    await states.close();
    await completions.close();
    await durations.close();
  }
}

class _Session implements AudioSession {
  final interruptions = StreamController<AudioInterruptionEvent>.broadcast();
  final noisy = StreamController<void>.broadcast();
  final devicesChanged = StreamController<AudioDevicesChangedEvent>.broadcast();

  Future<void> close() async {
    await interruptions.close();
    await noisy.close();
    await devicesChanged.close();
  }

  @override
  Future<Set<AudioDevice>> getDevices({
    bool includeInputs = true,
    bool includeOutputs = true,
  }) async => {};
  @override
  Stream<AudioDevicesChangedEvent> get devicesChangedEventStream =>
      devicesChanged.stream;
  @override
  Future<void> configure(AudioSessionConfiguration configuration) async {}
  @override
  Future<bool> setActive(
    bool active, {
    AVAudioSessionSetActiveOptions? avAudioSessionSetActiveOptions,
    AndroidAudioFocusGainType? androidAudioFocusGainType,
    AndroidAudioAttributes? androidAudioAttributes,
    bool? androidWillPauseWhenDucked,
    AudioSessionConfiguration fallbackConfiguration =
        const AudioSessionConfiguration.music(),
  }) async => true;
  @override
  Stream<AudioInterruptionEvent> get interruptionEventStream =>
      interruptions.stream;
  @override
  Stream<void> get becomingNoisyEventStream => noisy.stream;
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Sessions implements AppStateDatabase {
  int? positionMs;

  @override
  Future<Map<String, dynamic>?> getPlaybackSession() async => null;
  @override
  Future<void> savePlaybackSession({
    required Uint8List mediaJson,
    required int index,
    required int positionMs,
    required bool shuffle,
    required String repeatMode,
  }) async => this.positionMs = positionMs;
  @override
  Future<bool> updatePlaybackSessionState({
    required int index,
    required int positionMs,
    required bool shuffle,
    required String repeatMode,
  }) async {
    this.positionMs = positionMs;
    return true;
  }

  @override
  Future<void> clearPlaybackSession() async {}
  @override
  Future<void> archivePlaybackSession(Map<String, dynamic> media) async {}
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

const _sheet = '/music/Example Album/album.cue';
const _audio = '/music/Example Album/album.flac';

Map<String, dynamic> _parsedSheet() => {
  'audio_path': _audio,
  'tracks': [
    {'number': 1, 'start_sec': 0.0, 'end_sec': 200.0},
    {'number': 2, 'start_sec': 200.0, 'end_sec': 330.0},
    {'number': 3, 'start_sec': 330.0, 'end_sec': -1.0},
  ],
};

PlayableMedia _track(int number, String title, int seconds) => PlayableMedia(
  id: 'cue-$number',
  source: '$_sheet#track0$number',
  title: title,
  artist: 'Example Artist',
  album: 'Example Album',
  duration: Duration(seconds: seconds),
  format: 'cue+flac',
);

final _tracks = [
  _track(1, 'Opening', 199),
  // The Library rounds lengths down; the sheet's own length shows.
  _track(2, 'Middle', 129),
  _track(3, 'Closing', 270),
];

Future<void> _settle([int rounds = 1]) async {
  for (var i = 0; i < rounds; i++) {
    await Future<void>.delayed(Duration.zero);
  }
}

Future<void> _until(bool Function() ready) async {
  for (var i = 0; i < 200 && !ready(); i++) {
    await Future<void>.delayed(const Duration(milliseconds: 5));
  }
  expect(ready(), isTrue);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  SharedPreferences.setMockInitialValues({});

  late List<_FileDeck> decks;
  late List<String> sheetsRead;
  late _Sessions sessions;
  late Map<String, dynamic> Function() parse;

  setUp(() {
    decks = [];
    sheetsRead = [];
    sessions = _Sessions();
    parse = _parsedSheet;
  });

  Future<MusicPlayerHandler> player({
    AppSettings settings = const AppSettings(
      pauseOnMute: false,
      gaplessPlayback: false,
    ),
  }) async {
    final session = _Session();
    addTearDown(session.close);
    final runtime = MusicPlayerRuntime(
      settings: settings,
      dependencies: PlaybackDependencies(
        createPersonalization: AutoplayPersonalization.new,
        createTaste: AutoplayTaste.new,
        createRanker: AutoplayRanker.new,
        createSuggestionOutcomes: SuggestionOutcomes.new,
        createDeck: (id) {
          final deck = _FileDeck(id);
          decks.add(deck);
          return deck;
        },
        createCastDeck: (_, _) => _FileDeck('cast'),
        audioSession: () async => session,
        initializeHandler: (builder) async => builder(),
        synchronizePlaybackState: () async {},
        readMetadata: (_, {displayName}) async => {},
        recoverMissingFile: (_) async => null,
        recoverMovedDownload: (_, _, _) async => null,
        openPlaybackLease: (_) async => null,
        offlineCopy: (_) async => null,
        networkCache: () => null,
        parseCueSheet: (path) async {
          sheetsRead.add(path);
          return parse();
        },
        callActive: () async => false,
        sessionDatabase: sessions,
        recorder: ListeningRecorder(
          write: (_) async {},
          elapsed: () => Duration.zero,
          now: () => DateTime(2026),
        ),
        sourceDeletionEvents: SourceDeletionEvents(),
        sourceMetadataEvents: SourceMetadataEvents(),
        isAndroid: false,
        isIOS: false,
      ),
    );
    addTearDown(runtime.dispose);
    return runtime.initialize();
  }

  _FileDeck engine() => decks.first;

  test('a CUE track plays its part of the audio file', () async {
    final handler = await player();
    await handler.setQueueAndPlay(_tracks, initialIndex: 1);
    await _until(() => engine().state == PlaybackDeckState.playing);
    await _settle(3);

    expect(engine().sources, [_audio]);
    expect(engine().seeks, [const Duration(seconds: 200)]);
    expect(sheetsRead, [_sheet]);
    final item = handler.mediaItem.value!;
    expect(item.title, 'Middle');
    expect(item.extras?['source'], '$_sheet#track02');
    expect(item.duration, const Duration(seconds: 130));

    engine().tick(const Duration(seconds: 245));
    await _settle();
    expect(
      handler.playbackState.value.updatePosition,
      const Duration(seconds: 45),
    );

    await handler.seek(const Duration(seconds: 100));
    expect(engine().seeks.last, const Duration(seconds: 300));
  });

  test('a saved position inside a CUE track starts there', () async {
    final handler = await player();
    await handler.setQueueAndPlay(
      _tracks,
      initialIndex: 2,
      initialPosition: const Duration(seconds: 30),
    );
    await _until(() => engine().state == PlaybackDeckState.playing);
    expect(engine().seeks, [
      const Duration(seconds: 330),
      const Duration(seconds: 360),
    ]);
    // The session keeps the position in the song, not in the file.
    await _until(() => sessions.positionMs != null);
    expect(sessions.positionMs, 30000);
  });

  test('the end of a CUE track opens the next one where it starts', () async {
    final handler = await player();
    await handler.setQueueAndPlay(_tracks);
    await _until(() => engine().state == PlaybackDeckState.playing);
    expect(engine().seeks, isEmpty);

    engine().tick(const Duration(seconds: 200, milliseconds: 40));
    await _until(() => handler.mediaItem.value?.title == 'Middle');
    await _until(() => engine().state == PlaybackDeckState.playing);
    expect(engine().sources, [_audio, _audio]);
    expect(engine().seeks, [const Duration(seconds: 200)]);
    expect(handler.playbackState.value.queueIndex, 1);
  });

  test(
    'with gapless playback the next CUE track plays on in the same file',
    () async {
      final handler = await player(
        settings: const AppSettings(
          pauseOnMute: false,
          gaplessPlayback: true,
          autoMix: true,
        ),
      );
      await handler.setQueueAndPlay(_tracks);
      await _until(() => engine().state == PlaybackDeckState.playing);
      await _settle(3);

      // Inside the gapless lead, then past the end of the first track.
      engine().tick(const Duration(seconds: 185));
      await _settle(10);
      engine().tick(const Duration(seconds: 200, milliseconds: 20));
      await _until(() => handler.mediaItem.value?.title == 'Middle');

      expect(decks, hasLength(1), reason: 'no second deck, no AutoMix deck');
      expect(engine().sources, [_audio]);
      expect(engine().seeks, isEmpty);
      expect(engine().state, PlaybackDeckState.playing);
      expect(handler.playbackState.value.queueIndex, 1);
      expect(handler.mediaItem.value?.duration, const Duration(seconds: 130));

      engine().tick(const Duration(seconds: 210));
      await _settle();
      expect(
        handler.playbackState.value.updatePosition,
        const Duration(seconds: 10),
      );
    },
  );

  test('a CUE track whose sheet cannot be read loads nothing', () async {
    parse = () => {'error': 'Audio file not found for CUE sheet'};
    final handler = await player();
    await handler.setQueueAndPlay([_tracks.first]);
    await _settle(10);
    expect(engine().sources, isEmpty);
    expect(handler.playbackState.value.playing, isFalse);
  });
}
