import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/services/media3_playback_deck.dart';
import 'package:mornye/services/playback_deck.dart';
import 'package:mornye/services/song_parts.dart';

/// Plays by the real clock. It is heard [latency] after a start or a seek.
class _Deck implements SongPartsDeck, QueuedPlaybackDeck {
  _Deck(this.name, {this.latency = Duration.zero, this.refuses = false});

  final String name;
  final Duration latency;
  final bool refuses;
  final calls = <String>[];
  final _states = StreamController<PlaybackDeckState>.broadcast();
  final _clock = Stopwatch();
  Duration _from = Duration.zero;
  Duration length = const Duration(minutes: 3);
  Completer<void>? loading;
  double volume = 1;
  bool disposed = false;

  @override
  PlaybackDeckState state = PlaybackDeckState.stopped;
  @override
  bool isDirect = false;

  Duration get position {
    final heard = _clock.elapsed - latency;
    return heard.isNegative ? _from : _from + heard;
  }

  void _start(Duration from) {
    _from = from;
    _clock
      ..stop()
      ..reset();
    if (state == PlaybackDeckState.playing) _clock.start();
  }

  void _load(String source) {
    calls.add(source);
    if (refuses) throw PlatformException(code: 'source_error');
    _start(Duration.zero);
  }

  @override
  bool get takesSongsApart => name == 'media3';
  @override
  Future<SongPartsReading> readSongParts() async =>
      const SongPartsReading(SongPartsState.ready);
  @override
  bool get canQueueNextSource => name == 'media3';
  @override
  Future<bool> queueNextSource(
    String source, {
    required double volume,
    required void Function() onStarted,
  }) async {
    calls.add('queue $source');
    return true;
  }

  @override
  Future<void> clearNextSource() async {}
  @override
  PlaybackTempoSupport get tempoSupport => PlaybackTempoSupport.full;
  @override
  bool get needsSourceReload => false;
  @override
  Stream<PlaybackDeckState> get onPlayerStateChanged => _states.stream;
  @override
  Stream<Duration> get onDurationChanged => const Stream.empty();
  @override
  Stream<Duration> get onPositionChanged => const Stream.empty();
  @override
  Stream<void> get onPlayerComplete => const Stream.empty();
  @override
  void startPositionUpdates(Duration interval, {bool Function()? wanted}) {}
  @override
  Future<void> configureOutput() async {}
  @override
  Future<void> setVolume(double volume) async => this.volume = volume;
  @override
  Future<void> setPlaybackRate(double rate) async {}
  @override
  Future<void> setNetworkSource(String url, {bool arriving = false}) async {
    await loading?.future;
    _load(url);
  }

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
    await loading?.future;
    _load(path);
  }

  @override
  Future<void> cancelPreparation() async {}

  void _become(PlaybackDeckState next) {
    state = next;
    _states.add(next);
  }

  @override
  Future<void> resume() async {
    _become(PlaybackDeckState.playing);
    _start(position);
  }

  @override
  Future<void> pause() async {
    final reached = position;
    _become(PlaybackDeckState.paused);
    _start(reached);
  }

  @override
  Future<void> seek(Duration position) async => _start(position);

  @override
  Future<void> stop() async {
    _become(PlaybackDeckState.stopped);
    _start(Duration.zero);
  }

  @override
  Future<bool> setNextDeck(PlaybackDeck? next) async => false;
  @override
  Future<Duration?> getCurrentPosition() async => position;
  @override
  Future<Duration?> getDuration() async => length;
  @override
  Future<void> dispose() async {
    disposed = true;
    await _states.close();
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late _Deck ordinary;
  late List<_Deck> media3;
  late Media3EngineDeck deck;
  late _Deck Function() next;

  Future<void> until(bool Function() reached) async {
    final waiting = Stopwatch()..start();
    while (!reached() && waiting.elapsed < const Duration(seconds: 6)) {
      await Future<void>.delayed(const Duration(milliseconds: 5));
    }
    expect(reached(), isTrue);
  }

  Future<void> settle() =>
      Future<void>.delayed(const Duration(milliseconds: 50));

  bool moved() => media3.isNotEmpty && identical(deck.activeDeck, media3.last);

  setUp(() {
    ordinary = _Deck('ordinary');
    media3 = [];
    next = () => _Deck('media3', latency: const Duration(milliseconds: 120));
    deck = Media3EngineDeck(
      audioplayers: ordinary,
      createMedia3: () {
        final created = next();
        media3.add(created);
        return created;
      },
    );
    playbackSongPartsModel.value = '/model';
  });

  tearDown(() async {
    await deck.dispose();
    playbackSongLevels.value = SongLevels.whole;
    playbackSongLevelsArmed.value = false;
    playbackSongPartsModel.value = null;
    playbackMedia3Engine.value = false;
    Media3PlaybackDeck.debugResetAvailability();
  });

  test('without a mixer or a model songs keep their engine', () async {
    playbackSongPartsModel.value = null;
    playbackSongLevelsArmed.value = true;
    await deck.setFileSource('/one.flac');
    await deck.resume();
    await settle();
    expect(media3, isEmpty);
    expect(deck.takesSongsApart, isTrue);
    expect((await deck.readSongParts()).state, SongPartsState.off);

    playbackSongLevelsArmed.value = false;
    playbackSongPartsModel.value = '/model';
    await settle();
    expect(media3, isEmpty);
    expect((await deck.readSongParts()).state, SongPartsState.off);
  });

  test('the song playing moves over without a pause', () async {
    final states = <PlaybackDeckState>[];
    await deck.setVolume(0.7);
    await deck.setFileSource('/one.flac');
    await deck.resume();
    await deck.seek(const Duration(seconds: 40));
    await settle();
    deck.onPlayerStateChanged.listen(states.add);

    playbackSongLevelsArmed.value = true;
    await settle();
    expect((await deck.readSongParts()).state, SongPartsState.preparing);
    expect(ordinary.state, PlaybackDeckState.playing);
    expect(media3.single.volume, 0);

    var before = Duration.zero;
    await until(() {
      if (!moved()) before = ordinary.position;
      return moved();
    });
    expect(
      (media3.single.position - before).inMilliseconds.abs(),
      lessThan(150),
    );
    await settle();
    expect(media3.single.volume, 0.7);
    expect(ordinary.state, PlaybackDeckState.stopped);
    expect(states, isEmpty);
    expect(deck.state, PlaybackDeckState.playing);
    expect((await deck.readSongParts()).state, SongPartsState.ready);
  });

  test('songs stay there while mixed, and then return', () async {
    playbackSongLevels.value = SongLevels.musicOnly;
    await deck.setFileSource('/one.flac');
    await deck.resume();
    expect(media3.single.calls, ['/one.flac']);
    expect(ordinary.calls, isEmpty);
    expect(
      await deck.queueNextSource('/two.flac', volume: 1, onStarted: () {}),
      isTrue,
    );

    // The song playing is not disturbed, the next one goes back.
    playbackSongLevels.value = SongLevels.whole;
    await settle();
    expect(moved(), isTrue);
    expect(
      await deck.queueNextSource('/two.flac', volume: 1, onStarted: () {}),
      isFalse,
    );
    await deck.setFileSource('/two.flac');
    expect(deck.activeDeck, same(ordinary));
    expect(media3.single.disposed, isTrue);
  });

  test('a paused song moves over and stays paused', () async {
    await deck.setFileSource('/one.flac');
    await deck.resume();
    await deck.seek(const Duration(seconds: 20));
    await deck.pause();
    playbackSongLevelsArmed.value = true;
    await until(moved);
    await settle();
    expect(deck.state, PlaybackDeckState.paused);
    expect(media3.single.position.inSeconds, 20);
  });

  test('a seek or a pause on the way is followed', () async {
    await deck.setFileSource('/one.flac');
    await deck.resume();
    playbackSongLevelsArmed.value = true;
    await Future<void>.delayed(const Duration(milliseconds: 80));
    await deck.seek(const Duration(seconds: 90));
    await Future<void>.delayed(const Duration(milliseconds: 80));
    await deck.pause();
    await until(moved);
    expect(deck.state, PlaybackDeckState.paused);
    expect(media3.single.position.inSeconds, 90);
  });

  test('a new song or a stop on the way ends the move', () async {
    final loading = Completer<void>();
    next = () => _Deck('media3')..loading = loading;
    await deck.setFileSource('/one.flac');
    await deck.resume();
    playbackSongLevelsArmed.value = true;
    await until(() => media3.isNotEmpty);
    await deck.stop();
    await settle();
    expect(media3.single.disposed, isTrue);
    expect(deck.activeDeck, same(ordinary));
    expect(deck.state, PlaybackDeckState.stopped);
    loading.complete();

    next = () => _Deck('media3');
    await deck.setFileSource('/two.flac');
    expect(media3.last.calls, ['/two.flac']);
    expect(moved(), isTrue);
  });

  test('a song media3 cannot open keeps playing', () async {
    next = () => _Deck('media3', refuses: true);
    await deck.setFileSource('/one.flac');
    await deck.resume();
    playbackSongLevelsArmed.value = true;
    await until(() => media3.isNotEmpty && media3.single.disposed);
    await settle();
    expect(deck.activeDeck, same(ordinary));
    expect(ordinary.state, PlaybackDeckState.playing);
    expect((await deck.readSongParts()).state, SongPartsState.unavailable);

    // The next one is tried and falls back as it loads.
    await deck.setFileSource('/two.flac');
    await deck.resume();
    await settle();
    expect(media3, hasLength(2));
    expect(media3.last.disposed, isTrue);
    expect(ordinary.calls, ['/one.flac', '/two.flac']);
    expect((await deck.readSongParts()).state, SongPartsState.unavailable);

    // One that belongs on media3 anyway reports its error.
    playbackMedia3Engine.value = true;
    await expectLater(
      deck.setFileSource('/three.flac'),
      throwsA(isA<PlatformException>()),
    );
  });

  test('a direct output keeps its songs', () async {
    playbackSongLevelsArmed.value = true;
    await deck.setFileSource('/one.flac', preferBitPerfect: true);
    ordinary.isDirect = true;
    await deck.resume();
    await settle();
    expect(media3, isEmpty);
    expect(deck.takesSongsApart, isFalse);
    expect((await deck.readSongParts()).state, SongPartsState.off);

    // Without the device the same request plays through the mixer.
    ordinary.isDirect = false;
    await deck.setFileSource('/two.flac', preferBitPerfect: true);
    await deck.resume();
    await until(moved);
    expect(media3.single.calls, ['/two.flac']);
  });

  test('a document opens through a new lease, or not at all', () async {
    await deck.setFileSource('/proc/self/fd/41');
    await deck.resume();
    playbackSongLevelsArmed.value = true;
    await settle();
    expect(media3, isEmpty);

    playbackSongLevelsArmed.value = false;
    var closed = false;
    deck.openAgain = (open) async {
      await open('/proc/self/fd/52');
      closed = true;
    };
    playbackSongLevelsArmed.value = true;
    await until(() => closed);
    expect(media3.single.calls, ['/proc/self/fd/52']);
    expect(moved(), isTrue);
  });

  test('the owner can keep a song where it is', () async {
    deck.openAgain = (_) async {};
    await deck.setFileSource('/one.flac');
    await deck.resume();
    playbackSongLevelsArmed.value = true;
    await settle();
    expect(media3, isEmpty);
  });
}
