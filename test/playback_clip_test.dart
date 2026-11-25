import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/services/playback_clip.dart';
import 'package:mornye/services/playback_deck.dart';

Duration _s(num seconds) =>
    Duration(microseconds: (seconds * Duration.microsecondsPerSecond).round());

class _Deck implements QueuedPlaybackDeck {
  @override
  PlaybackDeckState state = PlaybackDeckState.stopped;
  Duration position = Duration.zero;
  Duration duration = _s(600);
  final calls = <String>[];
  final seeks = <Duration>[];
  bool Function()? wanted;
  bool queues = true;
  PlaybackDeck? nextDeck;
  final states = StreamController<PlaybackDeckState>.broadcast();
  final positions = StreamController<Duration>.broadcast();
  final durations = StreamController<Duration>.broadcast();
  final completions = StreamController<void>.broadcast();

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
  bool get canQueueNextSource => queues;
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
  Future<void> clearNextSource() async => calls.add('clear');
  @override
  void startPositionUpdates(Duration interval, {bool Function()? wanted}) =>
      this.wanted = wanted;
  @override
  Future<void> configureOutput() async {}
  @override
  Future<void> setVolume(double volume) async {}
  @override
  Future<void> setPlaybackRate(double rate) async {}
  @override
  Future<void> setNetworkSource(String url, {bool arriving = false}) async =>
      calls.add('network $url');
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
    calls.add('file $path');
    position = Duration.zero;
    durations.add(duration);
  }

  @override
  Future<void> cancelPreparation() async {}
  @override
  Future<void> resume() async {
    calls.add('resume');
    state = PlaybackDeckState.playing;
    states.add(state);
  }

  @override
  Future<void> pause() async {
    calls.add('pause');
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
    calls.add('stop');
    state = PlaybackDeckState.stopped;
    states.add(state);
  }

  @override
  Future<bool> setNextDeck(PlaybackDeck? next) async {
    nextDeck = next;
    return next != null;
  }

  @override
  Future<Duration?> getCurrentPosition() async => position;
  @override
  Future<Duration?> getDuration() async => duration;
  @override
  Future<void> dispose() async {
    await states.close();
    await positions.close();
    await durations.close();
    await completions.close();
  }
}

Future<void> _settle() => Future<void>.delayed(Duration.zero);

Map<String, dynamic> _sheet({String audio = '/music/album.flac'}) => {
  'audio_path': audio,
  'tracks': [
    {'number': 1, 'start_sec': 0.0, 'end_sec': 180.0},
    {'number': 2, 'start_sec': 182.0, 'end_sec': 300.0},
    {'number': 3, 'start_sec': 300.5, 'end_sec': -1.0},
  ],
};

void main() {
  group('PlaybackClip', () {
    const clip = PlaybackClip(
      start: Duration(seconds: 60),
      end: Duration(seconds: 90),
    );

    test('maps file time to song time inside the clip', () {
      expect(clip.lengthIn(null), const Duration(seconds: 30));
      expect(clip.songPosition(const Duration(seconds: 75)), _s(15));
      expect(clip.songPosition(const Duration(seconds: 10)), Duration.zero);
      expect(clip.songPosition(const Duration(seconds: 99)), _s(30));
      expect(clip.filePosition(_s(5)), _s(65));
      expect(clip.filePosition(_s(-5)), _s(60));
      expect(clip.filePosition(_s(45)), _s(90));
    });

    test('a last track runs to the end of the file', () {
      const last = PlaybackClip(start: Duration(seconds: 300));
      expect(last.lengthIn(null), isNull);
      expect(last.lengthIn(_s(420)), _s(120));
      expect(last.songPosition(_s(500), fileDuration: _s(420)), _s(120));
      expect(
        clip.runsInto(const PlaybackClip(start: Duration(seconds: 90))),
        isTrue,
      );
      expect(clip.runsInto(last), isFalse);
      expect(last.runsInto(last), isFalse);
    });
  });

  group('CueClipResolver', () {
    test('a track plays from its start to the next track start', () async {
      final reads = <String>[];
      final resolver = CueClipResolver((path) async {
        reads.add(path);
        return _sheet();
      });

      final second = await resolver.resolve('/music/album.cue#track02');
      expect(second?.audioSource, '/music/album.flac');
      expect(second?.clip, PlaybackClip(start: _s(182), end: _s(300.5)));
      final last = await resolver.resolve('/music/album.cue#track03');
      expect(last?.clip, PlaybackClip(start: _s(300.5)));
      final first = await resolver.resolve('/music/album.cue#track01');
      expect(first?.clip.runsInto(second!.clip), isTrue);
      expect(await resolver.resolve('/music/album.cue#track09'), isNull);
      expect(await resolver.resolve('/music/song.flac'), isNull);
      expect(reads, ['/music/album.cue']);
    });

    test('a document sheet plays its audio document', () async {
      final resolver = CueClipResolver(
        (_) async => _sheet(audio: 'content://music/document/album.flac'),
      );
      final track = await resolver.resolve(
        'content://music/document/album.cue#track01',
      );
      expect(track?.audioSource, 'content://music/document/album.flac');
    });

    test('a sheet that fails is read again next time', () async {
      var fail = true;
      var reads = 0;
      final resolver = CueClipResolver((_) async {
        reads++;
        return fail ? {'error': 'Audio file not found'} : _sheet();
      });
      expect(await resolver.resolve('/music/album.cue#track01'), isNull);
      fail = false;
      await _settle();
      expect(await resolver.resolve('/music/album.cue#track01'), isNotNull);
      expect(reads, 2);
    });

    test('a sheet is read again once its lifetime ends', () async {
      var now = DateTime(2026);
      var reads = 0;
      final resolver = CueClipResolver((_) async {
        reads++;
        return _sheet();
      }, now: () => now);
      await resolver.resolve('/music/album.cue#track01');
      now = now.add(const Duration(minutes: 11));
      await resolver.resolve('/music/album.cue#track01');
      expect(reads, 2);
    });
  });

  group('ClipPlaybackDeck', () {
    late _Deck inner;
    late ClipPlaybackDeck deck;
    late List<Duration> positions;
    late List<Duration> durations;
    late List<PlaybackDeckState> states;
    late int completions;

    setUp(() {
      inner = _Deck();
      deck = ClipPlaybackDeck(inner);
      positions = [];
      durations = [];
      states = [];
      completions = 0;
      deck.onPositionChanged.listen(positions.add);
      deck.onDurationChanged.listen(durations.add);
      deck.onPlayerStateChanged.listen(states.add);
      deck.onPlayerComplete.listen((_) => completions++);
    });
    tearDown(() => deck.dispose());

    Future<void> playClip(PlaybackClip clip) async {
      deck.clip = clip;
      await deck.setFileSource('/music/album.flac');
      await deck.resume();
      await _settle();
    }

    test('without a clip every value passes through', () async {
      await deck.setFileSource('/music/song.flac');
      await deck.resume();
      await _settle();
      expect(inner.seeks, isEmpty);
      inner.tick(_s(42));
      await _settle();
      expect(positions.last, _s(42));
      expect(durations.last, _s(600));
      inner.completions.add(null);
      await _settle();
      expect(completions, 1);
      expect(deck.canQueueNextSource, isTrue);
    });

    test('a clip starts at its start and reports song time', () async {
      await playClip(PlaybackClip(start: _s(182), end: _s(300.5)));
      expect(inner.seeks, [_s(182)]);
      expect(durations.last, _s(118.5));
      expect(await deck.getDuration(), _s(118.5));
      inner.tick(_s(200));
      await _settle();
      expect(positions.last, _s(18));
      expect(await deck.getCurrentPosition(), _s(18));
      await deck.seek(_s(30));
      expect(inner.seeks.last, _s(212));
    });

    test('the clip end pauses the file and completes the song', () async {
      await playClip(PlaybackClip(start: _s(182), end: _s(300.5)));
      inner.tick(_s(300.6));
      await _settle();
      await _settle();
      expect(inner.calls, contains('pause'));
      expect(completions, 1);
      expect(deck.state, PlaybackDeckState.completed);
      expect(states.last, PlaybackDeckState.completed);
      expect(states, isNot(contains(PlaybackDeckState.paused)));
      expect(positions.last, _s(118.5));
      inner.tick(_s(300.7));
      await _settle();
      expect(completions, 1);
      await deck.stop();
      await _settle();
      expect(deck.state, PlaybackDeckState.stopped);
    });

    test('a timer ends the clip between position ticks', () async {
      await playClip(PlaybackClip(start: _s(182), end: _s(300.5)));
      inner.tick(_s(300.3));
      await _settle();
      expect(completions, 0);
      inner.position = _s(300.5);
      await Future<void>.delayed(const Duration(milliseconds: 260));
      await _settle();
      expect(completions, 1);
    });

    test('a paused clip does not end on its timer', () async {
      await playClip(PlaybackClip(start: _s(182), end: _s(300.5)));
      inner.tick(_s(300.3));
      await _settle();
      await deck.pause();
      inner.position = _s(300.5);
      await Future<void>.delayed(const Duration(milliseconds: 260));
      expect(completions, 0);
    });

    test('ticks are read near the end whatever the player wants', () async {
      deck.startPositionUpdates(
        const Duration(milliseconds: 200),
        wanted: () => false,
      );
      await playClip(PlaybackClip(start: _s(182), end: _s(300.5)));
      inner.tick(_s(200));
      await _settle();
      expect(inner.wanted!(), isFalse);
      inner.tick(_s(299));
      await _settle();
      expect(inner.wanted!(), isTrue);
    });

    test('the next clip of the file plays on without a pause', () async {
      await playClip(PlaybackClip(start: _s(0), end: _s(182)));
      var started = 0;
      expect(
        deck.queueClip(PlaybackClip(start: _s(190)), onStarted: () {}),
        isFalse,
      );
      expect(
        deck.queueClip(
          PlaybackClip(start: _s(182), end: _s(300.5)),
          onStarted: () => started++,
        ),
        isTrue,
      );
      inner.tick(_s(182.05));
      await _settle();
      expect(started, 1);
      expect(completions, 0);
      expect(inner.calls, isNot(contains('pause')));
      expect(deck.activeClip, PlaybackClip(start: _s(182), end: _s(300.5)));
      inner.tick(_s(190));
      await _settle();
      expect(positions.last, _s(8));
      expect(inner.seeks, isEmpty);
    });

    test('a cleared next clip ends the song instead', () async {
      await playClip(PlaybackClip(start: _s(0), end: _s(182)));
      deck.queueClip(PlaybackClip(start: _s(182)), onStarted: () => fail('x'));
      await deck.clearNextSource();
      inner.tick(_s(182.1));
      await _settle();
      await _settle();
      expect(completions, 1);
    });

    test(
      'native queues and chains are kept off clips that end early',
      () async {
        await playClip(PlaybackClip(start: _s(0), end: _s(182)));
        expect(deck.canQueueNextSource, isFalse);
        expect(
          await deck.queueNextSource('/two.flac', volume: 1, onStarted: () {}),
          isFalse,
        );
        final next = ClipPlaybackDeck(_Deck());
        addTearDown(next.dispose);
        expect(await deck.setNextDeck(next), isFalse);
        expect(inner.nextDeck, isNull);

        await playClip(PlaybackClip(start: _s(300.5)));
        expect(deck.canQueueNextSource, isTrue);
        expect(await deck.setNextDeck(next), isTrue);
        expect(inner.nextDeck, same(next.inner));
      },
    );

    test('a last track completes at the end of the file', () async {
      await playClip(PlaybackClip(start: _s(300.5)));
      inner.tick(_s(500));
      await _settle();
      expect(positions.last, _s(199.5));
      expect(completions, 0);
      inner.completions.add(null);
      await _settle();
      expect(completions, 1);
    });
  });
}
