import 'dart:async';
import 'dart:ui' show AppExitResponse;

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/models/equalizer_settings.dart';
import 'package:mornye/models/output_tuning.dart';
import 'package:mornye/services/alsa_output_devices.dart';
import 'package:mornye/services/media_kit_playback_deck.dart';
import 'package:mornye/services/music_playback_deck.dart';
import 'package:mornye/services/playback_deck.dart';
import 'package:mornye/services/playback_equalizer.dart';

import 'support/fake_mpv_engine.dart';

Future<void> _settle() =>
    Future<void>.delayed(const Duration(milliseconds: 150));

/// Waits up to two seconds for [done], then for what follows it.
Future<void> _settleOnce(bool Function() done) async {
  for (var waited = 0; waited < 200 && !done(); waited++) {
    await Future<void>.delayed(const Duration(milliseconds: 10));
  }
  await _settle();
}

bool _refused() =>
    playbackExclusiveStatus.value == ExclusiveOutputStatus.unavailable;

void main() {
  late FakeMpvEngine engine;
  late MediaKitPlaybackDeck deck;

  setUp(() {
    MediaKitPlaybackDeck.debugResetMissingFilters();
    playbackEqualizer.value = const EqualizerSettings();
    playbackEqualizerError.value = null;
    playbackOutputVolume.value = 1;
    engine = FakeMpvEngine();
    deck = MediaKitPlaybackDeck(playerId: 'mpv-test', engine: engine);
  });

  tearDown(() async {
    await deck.dispose();
    playbackEqualizer.value = const EqualizerSettings();
    playbackOutputVolume.value = 1;
  });

  test('loads a file paused and reports its duration', () async {
    final durations = <Duration>[];
    deck.onDurationChanged.listen(durations.add);
    await deck.setFileSource('/music/song.flac');
    expect(
      engine.calls,
      containsAllInOrder([
        ['stop'],
        ['open', '/music/song.flac'],
      ]),
    );
    expect(await deck.getDuration(), const Duration(seconds: 90));
    expect(durations, [const Duration(seconds: 90)]);
    expect(engine.calls.where((c) => c.first == 'play'), isEmpty);
  });

  group('Windows file preparation', () {
    setUp(() => debugDefaultTargetPlatformOverride = TargetPlatform.windows);
    tearDown(() => debugDefaultTargetPlatformOverride = null);

    test('a duration without audio at EOF is not a playable file', () async {
      engine.properties['eof-reached'] = 'yes';
      await expectLater(
        deck.setFileSource(r'\\?\C:\Music\Song #1.m4a'),
        throwsA(isA<MediaKitFileException>()),
      );
      expect(engine.calls.where((c) => c.first == 'play'), isEmpty);
      expect(deck.state, PlaybackDeckState.stopped);
    }, timeout: const Timeout(Duration(seconds: 3)));

    test('the new file needs its own audio even at the same rate', () async {
      engine.openSampleRate = 48000;
      await deck.setFileSource('/first.flac');
      engine.openSampleRate = null;
      var ready = false;
      final load = deck.setFileSource('/second.flac').then((_) => ready = true);
      await Future<void>.delayed(Duration.zero);
      expect(ready, isFalse);
      engine.sampleRateEvents.add(48000);
      await load;
      expect(ready, isTrue);
    });

    test('audio can start before its duration is known', () async {
      engine.openDuration = null;
      engine.openSampleRate = 44100;
      await deck.setFileSource('/copied.aac');
      expect(await deck.getDuration(), isNull);
      await deck.resume();
      expect(deck.state, PlaybackDeckState.playing);
    }, timeout: const Timeout(Duration(seconds: 3)));

    test(
      'a missing sample-rate event falls back to the active decoder',
      () async {
        engine.properties['audio-params/samplerate'] = '48000';
        await deck.setFileSource('/copied.flac');
        await deck.resume();
        expect(deck.state, PlaybackDeckState.playing);
      },
      timeout: const Timeout(Duration(seconds: 3)),
    );

    test('cancelling a file check leaves streams on their own path', () async {
      final load = deck.setFileSource('/slow.flac');
      await Future<void>.delayed(Duration.zero);
      await deck.cancelPreparation();
      await load;
      await deck.setNetworkSource('https://example.org/song');
      await deck.resume();
      expect(deck.state, PlaybackDeckState.playing);
    });

    test('output failures do not request a file conversion', () async {
      engine.openError = (
        prefix: 'cplayer',
        text: 'Could not open/initialize audio device -> no sound.',
      );
      await expectLater(
        deck.setFileSource('/song.flac'),
        throwsA(
          allOf(
            isA<MediaKitSourceException>(),
            isNot(isA<MediaKitFileException>()),
          ),
        ),
      );
    });

    test(
      'a gapless file ending before any audio reports a file error',
      () async {
        final errors = <Object>[];
        final completed = <bool>[];
        deck.onPlayerStateChanged.listen((_) {}, onError: errors.add);
        deck.onPlayerComplete.listen((_) => completed.add(true));
        engine.openSampleRate = 48000;
        await deck.setFileSource('/first.flac');
        await deck.resume();
        await deck.queueNextSource('/second.flac', volume: 1, onStarted: () {});
        await engine.advance(started: false);
        engine.completedEvents.add(true);
        await Future<void>.delayed(Duration.zero);
        expect(errors.single, isA<MediaKitFileException>());
        expect(completed, isEmpty);
      },
    );
  });

  test('transport changes the reported state', () async {
    final states = <PlaybackDeckState>[];
    deck.onPlayerStateChanged.listen(states.add);
    await deck.setFileSource('/song.flac');
    await deck.resume();
    expect(deck.state, PlaybackDeckState.playing);
    await deck.pause();
    expect(deck.state, PlaybackDeckState.paused);
    await deck.resume();
    engine.completedEvents.add(true);
    await Future<void>.delayed(Duration.zero);
    expect(deck.state, PlaybackDeckState.completed);
    expect(states, [
      PlaybackDeckState.stopped,
      PlaybackDeckState.playing,
      PlaybackDeckState.paused,
      PlaybackDeckState.playing,
      PlaybackDeckState.completed,
    ]);
  });

  test(
    'native gapless keeps one exclusive output and changes gain at load',
    () async {
      playbackExclusiveOutput.value = true;
      addTearDown(() => playbackExclusiveOutput.value = false);
      await deck.configureOutput();
      await deck.setFileSource('/first.flac');
      await deck.setVolume(0.8);
      await deck.resume();
      final events = <String>[];
      deck.onPlayerComplete.listen((_) => events.add('done'));
      final originalVolume = engine.volume;
      final opens = engine.calls.where((call) => call.first == 'open').length;
      expect(
        await deck.queueNextSource(
          '/second.flac',
          volume: 0.4,
          onStarted: () => events.add('next'),
        ),
        isTrue,
      );
      expect(engine.properties['gapless-audio'], 'weak');
      expect(engine.properties['audio-exclusive'], 'yes');
      expect(engine.volume, originalVolume);
      engine.completedEvents.add(true);
      await Future<void>.delayed(Duration.zero);
      expect(events, isEmpty);
      await engine.advance(started: false);
      await _settle();
      expect(events, ['next']);
      expect(deck.state, PlaybackDeckState.playing);
      expect(engine.volume, closeTo(100 * 0.7368063, 0.001));
      expect(
        engine.calls.where((call) => call.first == 'open'),
        hasLength(opens),
      );
      // mpv keeps the open device only if the option still reads `weak`
      // when the queued song's first audio is ready.
      expect(engine.properties['gapless-audio'], 'weak');
      engine.finishStart();
      await _settle();
      expect(engine.properties['gapless-audio'], 'no');
      engine.completedEvents.add(true);
      await Future<void>.delayed(Duration.zero);
      expect(events, ['next', 'done']);
    },
  );

  test('cancelled and replaced native successors cannot start late', () async {
    await deck.setFileSource('/first.flac');
    await deck.resume();
    final events = <String>[];
    await deck.queueNextSource(
      '/second.flac',
      volume: 0.5,
      onStarted: () => events.add('second'),
    );
    final stale = engine.queuedStart!;
    await deck.clearNextSource();
    await stale();
    expect(events, isEmpty);
    expect(engine.queuedSource, isNull);
    await deck.queueNextSource(
      '/third.flac',
      volume: 1,
      onStarted: () => events.add('third'),
    );
    await stale();
    expect(engine.queuedSource, '/third.flac');
    await engine.advance();
    await Future<void>.delayed(Duration.zero);
    expect(events, hasLength(1));
    await deck.dispose();
    final calls = engine.calls.length;
    await deck.clearNextSource();
    await stale();
    expect(engine.calls, hasLength(calls));
  });

  test(
    'a rejected native playlist leaves ordinary completion available',
    () async {
      await deck.setFileSource('/first.flac');
      await deck.resume();
      engine.failAppend = true;
      await expectLater(
        deck.queueNextSource(
          '/next.flac',
          volume: 1,
          onStarted: () => fail('Rejected source must not start'),
        ),
        throwsStateError,
      );
      expect(engine.queuedSource, isNull);
      expect(engine.properties['gapless-audio'], 'no');
      engine.completedEvents.add(true);
      await Future<void>.delayed(Duration.zero);
      expect(deck.state, PlaybackDeckState.completed);
    },
  );

  test('positions are published on a timer while playing', () async {
    final positions = <Duration>[];
    deck.onPositionChanged.listen(positions.add);
    deck.startPositionUpdates(const Duration(milliseconds: 10));
    await deck.setFileSource('/song.flac');
    engine.position = const Duration(seconds: 3);
    await Future<void>.delayed(const Duration(milliseconds: 40));
    expect(positions, isEmpty);
    await deck.resume();
    await Future<void>.delayed(const Duration(milliseconds: 40));
    expect(positions, isNotEmpty);
    expect(positions.last, const Duration(seconds: 3));
  });

  test('the position timer runs only while playing', () async {
    const interval = Duration(milliseconds: 10);
    final timers = <Timer>[];
    final positions = <Duration>[];
    bool ticking() => timers.any((timer) => timer.isActive);
    await runZoned(
      () async {
        deck.onPositionChanged.listen(positions.add);
        deck.startPositionUpdates(interval);
        expect(ticking(), isFalse);
        await deck.setFileSource('/song.flac');
        expect(ticking(), isFalse);
        await deck.resume();
        expect(ticking(), isTrue);
        await Future<void>.delayed(const Duration(milliseconds: 40));
        expect(positions, isNotEmpty);
        await deck.pause();
        expect(ticking(), isFalse);
        // A tick from just before the pause may still be in delivery.
        await Future<void>.delayed(Duration.zero);
        positions.clear();
        await Future<void>.delayed(const Duration(milliseconds: 40));
        expect(positions, isEmpty);
        await deck.resume();
        expect(ticking(), isTrue);
        await Future<void>.delayed(const Duration(milliseconds: 40));
        expect(positions, isNotEmpty);
        engine.completedEvents.add(true);
        await Future<void>.delayed(Duration.zero);
        expect(deck.state, PlaybackDeckState.completed);
        expect(ticking(), isFalse);
        await deck.resume();
        await deck.stop();
        expect(ticking(), isFalse);
      },
      zoneSpecification: ZoneSpecification(
        createPeriodicTimer: (self, parent, zone, period, callback) {
          final timer = parent.createPeriodicTimer(zone, period, callback);
          if (period == interval) timers.add(timer);
          return timer;
        },
      ),
    );
    // One timer for each of the three times the deck played.
    expect(timers, hasLength(3));
  });

  test(
    'a source that fails to open throws, DSD as UsbDsdUnavailable',
    () async {
      engine.openError = (prefix: 'cplayer', text: 'Failed to recognize file');
      await expectLater(
        deck.setFileSource('/broken.flac'),
        throwsA(isA<MediaKitSourceException>()),
      );
      await expectLater(
        deck.setFileSource('/song.dsf', requiresDsd: true),
        throwsA(isA<UsbDsdUnavailable>()),
      );
      engine.openError = null;
      await deck.setFileSource('/song.dsf', requiresDsd: true);
      expect(await deck.getDuration(), const Duration(seconds: 90));
    },
  );

  test('a runtime source error fails the next resume', () async {
    final errors = <Object>[];
    deck.onPlayerStateChanged.listen((_) {}, onError: errors.add);
    await deck.setFileSource('/song.flac');
    await deck.resume();
    engine.errorEvents.add((prefix: 'ad', text: 'Error decoding frame'));
    await Future<void>.delayed(Duration.zero);
    expect(errors, isEmpty);
    engine.errorEvents.add((prefix: 'stream', text: 'Read error'));
    await Future<void>.delayed(Duration.zero);
    expect(errors.single, isA<MediaKitSourceException>());
    await expectLater(deck.resume(), throwsA(isA<MediaKitSourceException>()));
  });

  for (final diagnostic in [
    (prefix: 'ffmpeg', text: 'Incorrect BOM value'),
    (prefix: 'ffmpeg/demuxer', text: 'Error reading frame TIT2, skipped'),
    (prefix: 'ad', text: 'Error decoding frame'),
    (
      prefix: 'cplayer',
      text: r'Can not open external file \\?\D:\Music\100% Hits\Song.lrc.',
    ),
  ]) {
    test(
      'recoverable ${diagnostic.prefix} error does not abort opening',
      () async {
        engine.openError = diagnostic;
        final errors = <Object>[];
        final subscription = deck.onPlayerStateChanged.listen(
          (_) {},
          onError: errors.add,
        );
        addTearDown(subscription.cancel);
        final loaded = expectLater(
          deck.setFileSource('/tagged.mp3'),
          completes,
        );
        await Future<void>.delayed(Duration.zero);
        engine.durationEvents.add(const Duration(seconds: 90));
        await loaded;
        expect(await deck.getDuration(), const Duration(seconds: 90));
        await deck.resume();
        expect(deck.state, PlaybackDeckState.playing);
        expect(errors, isEmpty);
        expect(
          engine.calls.where((call) => call.first == 'stop'),
          hasLength(1),
        );
      },
    );
  }

  test(
    'a fatal opening error after a tag diagnostic still rejects the source',
    () async {
      engine.openError = (prefix: 'ffmpeg', text: 'Incorrect BOM value');
      final failed = expectLater(
        deck.setFileSource('/broken.mp3'),
        throwsA(
          isA<MediaKitSourceException>().having(
            (error) => error.message,
            'fatal error',
            contains('Failed to recognize file'),
          ),
        ),
      );
      await Future<void>.delayed(Duration.zero);
      engine.errorEvents.add((
        prefix: 'cplayer',
        text: 'Failed to recognize file',
      ));
      await failed;
    },
  );

  test(
    'volume is scaled by the in-app output volume on a cubic curve',
    () async {
      await deck.setVolume(0.8);
      expect(engine.volume, closeTo(100 * 0.9283, 0.01));
      playbackOutputVolume.value = 0.5;
      await Future<void>.delayed(Duration.zero);
      // 0.8 * 0.5 = 0.4 linear gain; mpv's volume is cubic.
      expect(engine.volume, closeTo(100 * 0.7368, 0.01));
      // The sleep timer's last minute comes on top: 0.4 * 0.5.
      addTearDown(() => playbackSleepGain.value = 1);
      playbackSleepGain.value = 0.5;
      await Future<void>.delayed(Duration.zero);
      expect(engine.volume, closeTo(100 * 0.5848, 0.01));
      playbackSleepGain.value = 1;
      await deck.setVolume(0);
      expect(engine.volume, 0);
    },
  );

  test('equalizer changes set the chain while playing', () async {
    await _settle();
    expect(engine.filterWrites.single, ['set', 'af', '']);

    playbackEqualizer.value = const EqualizerSettings(enabled: true);
    await _settle();
    expect(
      engine.properties['af'],
      contains('@mornye_dsp:lavfi=[volume@pre=precision=float:volume=0dB,'),
    );

    await deck.setFileSource('/song.flac');
    await deck.resume();
    playbackEqualizer.value = playbackEqualizer.value.copyWith(preamp: -2);
    await _settle();
    expect(engine.properties['af'], contains('volume=-2dB'));

    var writes = engine.filterWrites.length;
    for (final gain in [-1.0, -1.5, -2.0]) {
      playbackEqualizer.value = playbackEqualizer.value.copyWith(
        gains: [0, 0, 0, 0, 0, 0, 0, 0, 0, gain],
      );
    }
    await _settle();
    expect(engine.filterWrites.length, writes + 1);
    expect(
      engine.properties['af'],
      contains('equalizer@band9=f=16000:t=q:w=1.4142:g=-2,'),
    );

    // An identical chain, here from a new rate below every band, is not set
    // again.
    writes = engine.filterWrites.length;
    engine.sampleRateEvents.add(48000);
    await _settle();
    expect(engine.filterWrites.length, writes);
    expect(playbackEqualizerError.value, isNull);

    playbackEqualizer.value = const EqualizerSettings();
    await _settle();
    expect(engine.properties['af'], '');
  });

  test('filters libmpv lacks are probed once and left out', () async {
    MediaKitPlaybackDeck.debugResetMissingFilters();
    addTearDown(MediaKitPlaybackDeck.debugResetMissingFilters);
    engine.missingFilters = {'volume', 'stereotools', 'alimiter'};
    await deck.setVolume(1);
    playbackEqualizer.value = const EqualizerSettings(
      enabled: true,
    ).copyWith(gains: [6, 0, 0, 0, 0, 0, 0, 0, 0, 0], balance: 0.5);
    await _settle();
    final af = engine.properties['af']!;
    expect(af, contains('equalizer@band0'));
    expect(af, isNot(contains('volume@pre')));
    expect(af, isNot(contains('stereotools')));
    // The -6 dB headroom moves to mpv's cubic volume.
    expect(engine.volume, closeTo(100 * 0.7943, 0.01));
    expect(playbackEqualizerError.value, contains('balance'));

    final probes = engine.filterWrites
        .where((call) => call[2].startsWith('@mornye_probe'))
        .length;
    // Volume, balance, compressor, limiter and the two shelves.
    expect(probes, 6);
    final other = FakeMpvEngine()..missingFilters = engine.missingFilters;
    final second = MediaKitPlaybackDeck(playerId: 'mpv-other', engine: other);
    await _settle();
    expect(
      other.filterWrites.where((call) => call[2].startsWith('@mornye_probe')),
      isEmpty,
    );
    await second.dispose();
  });

  test('a chain mpv disabled is set again on the next change', () async {
    playbackEqualizer.value = const EqualizerSettings(enabled: true);
    await _settle();
    engine.errorEvents.add((
      prefix: 'af',
      text: 'Disabling filter mornye_dsp because it has failed.',
    ));
    await Future<void>.delayed(Duration.zero);
    expect(playbackEqualizerError.value, contains('mornye_dsp'));
    final writes = engine.filterWrites.length;
    // Same chain as before: a rate change that leaves every band in place.
    engine.sampleRateEvents.add(48000);
    await _settle();
    expect(engine.filterWrites.length, writes + 1);
    expect(playbackEqualizerError.value, isNull);
  });

  test('a new sample rate rebuilds the bands', () async {
    playbackEqualizer.value = const EqualizerSettings(
      enabled: true,
    ).withBandCount(31);
    await _settle();
    expect(engine.properties['af'], contains('f=19845'));
    engine.sampleRateEvents.add(96000);
    await _settle();
    expect(engine.properties['af'], contains('f=20000'));
  });

  test('filter failures are reported for this player only', () async {
    engine.rejectFilters = true;
    playbackEqualizer.value = const EqualizerSettings(enabled: true);
    await _settle();
    expect(playbackEqualizerError.value, contains('mpv error -7'));
    engine.rejectFilters = false;
    playbackEqualizer.value = const EqualizerSettings();
    await _settle();
    expect(playbackEqualizerError.value, isNull);

    playbackEqualizer.value = const EqualizerSettings(enabled: true);
    await _settle();
    engine.errorEvents.add((
      prefix: 'ffmpeg/Parsed_equalizer_0',
      text: 'Invalid frequency',
    ));
    await Future<void>.delayed(Duration.zero);
    expect(playbackEqualizerError.value, contains('Invalid frequency'));
    await deck.dispose();
    expect(playbackEqualizerError.value, isNull);
    expect(engine.disposed, isTrue);
  });

  group('speed and pitch', () {
    tearDown(() {
      playbackSpeed.value = 1;
      playbackPitch.value = PlaybackPitch.none;
    });

    List<String> speeds() => [
      for (final call in engine.calls)
        if (call[0] == 'speed') call[1],
    ];

    test('the speed multiplies the rate, live and while paused', () async {
      await deck.setFileSource('/song.flac');
      await _settle();
      expect(speeds(), isEmpty);
      playbackSpeed.value = 1.5;
      await _settle();
      expect(speeds(), ['1.5']);
      await deck.setPlaybackRate(1.1);
      expect(double.parse(speeds().last), closeTo(1.65, 1e-9));
      // Pitch kept: mpv's own correction, the default, stays on.
      expect(engine.properties, isNot(contains('audio-pitch-correction')));
      expect(engine.calls.where((call) => call[0] == 'play'), isEmpty);
      expect(deck.tempoSupport, PlaybackTempoSupport.full);
    });

    test('a following pitch turns mpv pitch correction off', () async {
      playbackPitch.value = const PlaybackPitch(followsRate: true);
      await _settle();
      expect(engine.properties['audio-pitch-correction'], 'no');
      expect(engine.properties['af'], '');
      playbackPitch.value = PlaybackPitch.none;
      await _settle();
      expect(engine.properties['audio-pitch-correction'], 'yes');
    });

    test('a shift joins the equalizer chain through rubberband', () async {
      playbackEqualizer.value = const EqualizerSettings(enabled: true);
      playbackSpeed.value = 1.25;
      playbackPitch.value = const PlaybackPitch(semitones: 12);
      await _settle();
      final af = engine.properties['af']!;
      expect(af, contains('equalizer@band9'));
      expect(af, endsWith('rubberband@pitch=pitch=2:pitchq=quality]'));
      expect(speeds().last, '1.25');
      // Speed changes leave a rubberband chain as it is.
      final writes = engine.filterWrites.length;
      playbackSpeed.value = 1.5;
      await _settle();
      expect(engine.filterWrites.length, writes);
      expect(speeds().last, '1.5');
      // Turning the equalizer off keeps the shift.
      playbackEqualizer.value = const EqualizerSettings();
      await _settle();
      expect(
        engine.properties['af'],
        '@mornye_format:format=format=floatp,'
        '@mornye_dsp:lavfi=[rubberband@pitch=pitch=2:pitchq=quality]',
      );
      playbackPitch.value = PlaybackPitch.none;
      await _settle();
      expect(engine.properties['af'], '');
    });

    test('without rubberband the shift resamples through scaletempo', () async {
      engine.missingFilters = {'rubberband'};
      playbackSpeed.value = 1.5;
      playbackPitch.value = const PlaybackPitch(semitones: 12);
      await _settle();
      expect(
        engine.filterWrites.where(
          (call) => call[2].startsWith('@mornye_probe'),
        ),
        [
          ['set', 'af', '@mornye_probe:lavfi-rubberband'],
        ],
      );
      expect(engine.properties['af'], '@mornye_tempo:scaletempo=scale=0.75');
      expect(engine.properties['audio-pitch-correction'], 'no');
      expect(speeds().last, '2.0');
      expect(deck.tempoSupport, PlaybackTempoSupport.full);
      // The chain follows each speed.
      await deck.setPlaybackRate(0.5);
      expect(engine.properties['af'], '@mornye_tempo:scaletempo=scale=0.375');
    });

    test(
      'a refused shift reports speed only and keeps the equalizer',
      () async {
        var notices = 0;
        void counted() => notices++;
        playbackTempoSupportRevision.addListener(counted);
        addTearDown(() => playbackTempoSupportRevision.removeListener(counted));
        engine.rejectFilters = true;
        playbackSpeed.value = 1.25;
        playbackPitch.value = const PlaybackPitch(semitones: 3);
        await _settle();
        expect(deck.tempoSupport, PlaybackTempoSupport.speedOnly);
        expect(notices, 1);
        expect(engine.properties['af'], '');
        expect(speeds().last, '1.25');
        expect(playbackEqualizerError.value, isNull);
        engine.rejectFilters = false;
        playbackPitch.value = const PlaybackPitch(semitones: 4);
        await _settle();
        expect(deck.tempoSupport, PlaybackTempoSupport.full);
        expect(engine.properties['af'], contains('rubberband@pitch'));
      },
    );

    test('a deck created later starts at the current values', () async {
      playbackSpeed.value = 0.75;
      final other = FakeMpvEngine();
      final second = MediaKitPlaybackDeck(playerId: 'mpv-late', engine: other);
      await Future<void>.delayed(Duration.zero);
      expect(other.calls.where((call) => call[0] == 'speed'), [
        ['speed', '0.75'],
      ]);
      await second.dispose();
    });
  });

  group('quitting', () {
    test('stops the engine and waits until its output is closed', () async {
      final positions = <Duration>[];
      final states = <PlaybackDeckState>[];
      deck.onPositionChanged.listen(positions.add);
      deck.startPositionUpdates(const Duration(milliseconds: 10));
      await deck.setFileSource('/song.flac');
      await deck.resume();
      engine.position = const Duration(seconds: 3);
      // libmpv closes the output a moment after `stop` returns.
      engine.properties['current-ao'] = 'wasapi';
      Timer(
        const Duration(milliseconds: 40),
        () => engine.properties.remove('current-ao'),
      );
      deck.onPlayerStateChanged.listen(states.add);

      await MediaKitPlaybackDeck.releaseOutputs();

      expect(engine.calls.last, ['stop']);
      expect(engine.properties, isNot(contains('current-ao')));
      // The stopped engine reports zero, which is not where the song was.
      engine.position = Duration.zero;
      positions.clear();
      await Future<void>.delayed(const Duration(milliseconds: 40));
      expect(positions, isEmpty);
      expect(await deck.getCurrentPosition(), const Duration(seconds: 3));
      // No state change the player would save as the end of the song.
      expect(states, isEmpty);
      expect(deck.state, PlaybackDeckState.playing);

      // A song opened after a quit that did not happen plays as usual.
      await deck.setFileSource('/next.flac');
      await deck.resume();
      await Future<void>.delayed(const Duration(milliseconds: 40));
      expect(positions, isNotEmpty);
      expect(await deck.getCurrentPosition(), Duration.zero);
    });

    test('does not wait past the timeout for an output left open', () async {
      await deck.setFileSource('/song.flac');
      await deck.resume();
      engine.properties['current-ao'] = 'wasapi';
      final watch = Stopwatch()..start();
      await MediaKitPlaybackDeck.releaseOutputs(
        timeout: const Duration(milliseconds: 60),
      );
      expect(engine.calls, contains(equals(['stop'])));
      expect(watch.elapsedMilliseconds, lessThan(1000));
    });

    testWidgets('a quit request closes the output and lets the app quit', (
      tester,
    ) async {
      MediaKitPlaybackDeck.releaseOutputsOnExit();
      final response = await tester.runAsync(
        tester.binding.handleRequestAppExit,
      );
      expect(response, AppExitResponse.exit);
      expect(engine.calls, contains(equals(['stop'])));
    });

    test('leaves a disposed deck alone', () async {
      final other = FakeMpvEngine();
      final disposed = MediaKitPlaybackDeck(playerId: 'gone', engine: other);
      await disposed.dispose();
      other.calls.clear();
      await MediaKitPlaybackDeck.releaseOutputs();
      expect(other.calls, isEmpty);
    });
  });

  group('exclusive output', () {
    tearDown(() {
      playbackExclusiveOutput.value = false;
      playbackExclusiveStatus.value = ExclusiveOutputStatus.pending;
      playbackOutputTuning.value = const OutputTuning();
    });

    int reloads() => engine.calls
        .where((call) => call[0] == 'command' && call[1] == 'ao-reload')
        .length;

    test('each source opens in exclusive mode while it is on', () async {
      playbackExclusiveOutput.value = true;
      await deck.configureOutput();
      await deck.setFileSource('/song.flac');
      expect(engine.properties['audio-exclusive'], 'yes');
      expect(playbackExclusiveStatus.value, ExclusiveOutputStatus.active);
      // Nothing was open yet, so the output needed no reload.
      expect(reloads(), 0);
    });

    test('a change during playback reopens the output at once', () async {
      await deck.configureOutput();
      await deck.setFileSource('/song.flac');
      await deck.resume();
      playbackExclusiveOutput.value = true;
      await _settle();
      expect(engine.properties['audio-exclusive'], 'yes');
      expect(reloads(), 1);
      expect(playbackExclusiveStatus.value, ExclusiveOutputStatus.active);

      playbackExclusiveOutput.value = false;
      await _settle();
      expect(engine.properties['audio-exclusive'], 'no');
      expect(reloads(), 2);
      expect(playbackExclusiveStatus.value, ExclusiveOutputStatus.pending);
    });

    test(
      'values set by hand hold only while the output is exclusive',
      () async {
        playbackOutputTuning.value = const OutputTuning(
          computerRate: 96000,
          computerFormat: OutputSampleFormat.pcm32,
          computerBufferMs: 400,
        );
        await deck.configureOutput();
        await deck.setFileSource('/song.flac');
        await deck.resume();
        // The system's mixer has a format of its own.
        expect(engine.properties.containsKey('audio-samplerate'), isFalse);

        playbackExclusiveOutput.value = true;
        await _settle();
        expect(engine.properties['audio-samplerate'], '96000');
        expect(engine.properties['audio-format'], 's32');
        expect(engine.properties['audio-buffer'], '0.4');
        expect(engine.properties.containsKey('alsa-buffer-time'), isFalse);
        expect(reloads(), 1);

        playbackExclusiveOutput.value = false;
        await _settle();
        expect(engine.properties['audio-samplerate'], '0');
        expect(engine.properties['audio-format'], 'no');
        expect(engine.properties['audio-buffer'], '0.2');
      },
    );

    test('a value changed during playback reopens the output once', () async {
      playbackExclusiveOutput.value = true;
      await deck.configureOutput();
      await deck.setFileSource('/song.flac');
      await deck.resume();
      final writes = engine.calls.where((call) => call[0] == 'set').length;
      playbackOutputTuning.value = const OutputTuning(computerRate: 48000);
      await _settle();
      expect(engine.properties['audio-samplerate'], '48000');
      expect(reloads(), 1);
      expect(engine.calls.where((call) => call[0] == 'set').skip(writes), [
        ['set', 'audio-samplerate', '48000'],
      ]);
      // A value of another output changes nothing here.
      playbackOutputTuning.value = const OutputTuning(
        computerRate: 48000,
        aaudioBursts: 4,
      );
      await _settle();
      expect(reloads(), 1);
    });

    test('a refused device plays with the mixer\'s own values', () async {
      playbackOutputTuning.value = const OutputTuning(computerRate: 96000);
      engine.refuseExclusive = true;
      playbackExclusiveOutput.value = true;
      await deck.configureOutput();
      await deck.setFileSource('/song.flac');
      await deck.resume();
      await _settleOnce(_refused);
      expect(engine.properties['audio-samplerate'], '0');
    });

    test('a refused device plays the source through the mixer', () async {
      engine.refuseExclusive = true;
      final errors = <Object>[];
      deck.onPlayerStateChanged.listen((_) {}, onError: errors.add);
      playbackExclusiveOutput.value = true;
      await deck.configureOutput();
      await deck.setFileSource('/song.flac');
      await _settle();
      expect(playbackExclusiveStatus.value, ExclusiveOutputStatus.unavailable);
      expect(engine.properties['audio-exclusive'], 'no');
      expect(engine.calls.where((call) => call[0] == 'open'), hasLength(2));
      // The driver lines are not source failures.
      await deck.resume();
      expect(errors, isEmpty);

      // The next source tries exclusive mode again.
      engine.refuseExclusive = false;
      await deck.configureOutput();
      await deck.setFileSource('/next.flac');
      expect(engine.properties['audio-exclusive'], 'yes');
      expect(playbackExclusiveStatus.value, ExclusiveOutputStatus.active);
    });

    test('a device lost while playing resumes where it was', () async {
      playbackExclusiveOutput.value = true;
      await deck.configureOutput();
      await deck.setFileSource('/song.flac');
      await deck.resume();
      await deck.queueNextSource(
        '/next.flac',
        volume: 1,
        onStarted: () =>
            fail('Output recovery must cancel the stale successor'),
      );
      engine.calls.clear();
      engine.position = const Duration(seconds: 30);
      engine.errorEvents.add((
        prefix: 'cplayer',
        text: 'Could not open/initialize audio device -> no sound.',
      ));
      await _settle();
      // The equalizer may also set its chain; the transport is these calls.
      expect(engine.calls.where((call) => !call.contains('af')), [
        ['set', 'audio-exclusive', 'no'],
        ['clearNext'],
        ['set', 'gapless-audio', 'no'],
        ['open', '/song.flac'],
        ['seek', '30000'],
        ['play'],
      ]);
      expect(deck.state, PlaybackDeckState.playing);
      expect(engine.queuedSource, isNull);

      // Without exclusive mode the same line is a source failure.
      final errors = <Object>[];
      deck.onPlayerStateChanged.listen((_) {}, onError: errors.add);
      engine.errorEvents.add((
        prefix: 'cplayer',
        text: 'Could not open/initialize audio device -> no sound.',
      ));
      await _settle();
      expect(errors, hasLength(1));
    });

    test('a song refused as it loads plays once it is started', () async {
      playbackExclusiveOutput.value = true;
      await deck.configureOutput();
      await deck.setFileSource('/song.flac');
      // The output fails after the duration came in, before the player
      // starts the song, and the song opens again only after that.
      final reopened = Completer<void>();
      engine.openBarrier = reopened;
      engine.errorEvents.add((
        prefix: 'cplayer',
        text: 'Could not open/initialize audio device -> no sound.',
      ));
      await Future<void>.delayed(Duration.zero);
      await deck.resume();
      reopened.complete();
      await _settle();
      final calls = engine.calls;
      expect(
        calls.lastIndexWhere((call) => call[0] == 'play'),
        greaterThan(calls.lastIndexWhere((call) => call[0] == 'open')),
      );
      expect(deck.state, PlaybackDeckState.playing);
    });

    test('the rest of a refusal is not a source failure', () async {
      playbackExclusiveOutput.value = true;
      await deck.configureOutput();
      final errors = <Object>[];
      deck.onPlayerStateChanged.listen((_) {}, onError: errors.add);
      await deck.setFileSource('/song.flac');
      await deck.resume();
      engine.errorEvents
        ..add((
          prefix: 'cplayer',
          text: 'Could not open/initialize audio device -> no sound.',
        ))
        ..add((
          prefix: 'ao',
          text: "Failed to initialize audio driver 'wasapi'",
        ))
        ..add((
          prefix: 'cplayer',
          text: 'Could not open/initialize audio device -> no sound.',
        ));
      await _settle();
      expect(errors, isEmpty);
      expect(engine.calls.where((call) => call[0] == 'open'), hasLength(2));
      expect(deck.state, PlaybackDeckState.playing);
    });

    test('in exclusive mode the deck applies the Windows volume', () async {
      addTearDown(() => playbackSoftwareOutputGain.value = 1);
      playbackExclusiveOutput.value = true;
      await deck.configureOutput();
      await deck.setFileSource('/song.flac');
      await deck.resume();
      expect(engine.volume, closeTo(100, 0.001));
      // Windows sets this output's volume in software: 1/8 is half on
      // mpv's cubic scale.
      playbackSoftwareOutputGain.value = 0.125;
      await _settle();
      expect(engine.volume, closeTo(50, 0.001));

      // Shared, Windows applies it itself.
      playbackSoftwareOutputGain.value = 0;
      final reloaded = engine.reloadBarrier = Completer<void>();
      playbackExclusiveOutput.value = false;
      await _settle();
      expect(engine.calls.last, ['command', 'ao-reload']);
      await deck.setVolume(1);
      expect(engine.volume, 0);
      reloaded.complete();
      await _settle();
      expect(engine.volume, closeTo(100, 0.001));
      playbackSoftwareOutputGain.value = 0.5;
      await _settle();
      expect(engine.volume, closeTo(100, 0.001));
    });

    test('a refused device gives the volume back to Windows', () async {
      addTearDown(() => playbackSoftwareOutputGain.value = 1);
      playbackSoftwareOutputGain.value = 0.125;
      playbackExclusiveOutput.value = true;
      await deck.configureOutput();
      await deck.setFileSource('/song.flac');
      await deck.resume();
      expect(engine.volume, closeTo(50, 0.001));
      final reopened = engine.openBarrier = Completer<void>();
      engine.errorEvents.add((
        prefix: 'cplayer',
        text: 'Could not open/initialize audio device -> no sound.',
      ));
      await _settle();
      expect(playbackExclusiveStatus.value, ExclusiveOutputStatus.unavailable);
      expect(engine.volume, closeTo(50, 0.001));
      reopened.complete();
      await _settle();
      expect(engine.volume, closeTo(100, 0.001));
    });

    group('a song that never starts', () {
      setUp(() {
        MediaKitPlaybackDeck.debugStallTimeout = const Duration(
          milliseconds: 60,
        );
      });
      tearDown(() => MediaKitPlaybackDeck.debugStallTimeout = null);

      test('plays shared where it was', () async {
        playbackExclusiveOutput.value = true;
        await deck.configureOutput();
        await deck.setFileSource('/song.flac');
        await deck.resume();
        engine.calls.clear();
        // The driver took the stream and never started it: no position,
        // and no error from mpv.
        await _settleOnce(_refused);
        expect(engine.calls.where((call) => !call.contains('af')), [
          ['set', 'audio-exclusive', 'no'],
          ['clearNext'],
          ['set', 'gapless-audio', 'no'],
          ['open', '/song.flac'],
          ['play'],
        ]);
        expect(
          playbackExclusiveStatus.value,
          ExclusiveOutputStatus.unavailable,
        );
        expect(deck.state, PlaybackDeckState.playing);
      });

      test('a moving, waiting or paused song keeps exclusive mode', () async {
        playbackExclusiveOutput.value = true;
        await deck.configureOutput();
        await deck.setFileSource('/song.flac');
        await deck.resume();
        final playing = Timer.periodic(const Duration(milliseconds: 5), (_) {
          engine.position += const Duration(milliseconds: 5);
        });
        await _settle();
        playing.cancel();

        // A stream that waits for data has not stalled.
        engine.properties['paused-for-cache'] = 'yes';
        await _settle();
        engine.properties.remove('paused-for-cache');

        // Nor has a paused song.
        await deck.pause();
        await _settle();

        expect(engine.properties['audio-exclusive'], 'yes');
        expect(engine.calls.where((call) => call[0] == 'open'), hasLength(1));
        expect(playbackExclusiveStatus.value, ExclusiveOutputStatus.active);
      });

      test('a song this engine cannot decode is not the output', () async {
        playbackExclusiveOutput.value = true;
        await deck.configureOutput();
        await deck.setFileSource('/dolby.m4a');
        engine.errorEvents.add((
          prefix: 'ad',
          text: "Failed to initialize a decoder for codec 'ac4'.",
        ));
        await deck.resume();
        await _settle();
        expect(engine.properties['audio-exclusive'], 'yes');
        expect(playbackExclusiveStatus.value, ExclusiveOutputStatus.active);

        // The next song is watched again.
        await deck.setFileSource('/song.flac');
        await deck.resume();
        await _settleOnce(_refused);
        expect(_refused(), isTrue);
      });
    });

    group('on Windows', () {
      setUp(() {
        debugDefaultTargetPlatformOverride = TargetPlatform.windows;
        engine.openSampleRate = 48000;
        MediaKitPlaybackDeck.debugResetRefusedOutput();
        playbackOutputDevice.value = 'bluetooth';
      });
      tearDown(() {
        debugDefaultTargetPlatformOverride = null;
        MediaKitPlaybackDeck.debugResetRefusedOutput();
        playbackOutputDevice.value = '';
        playbackOutputDeviceQuery = () async => null;
      });

      int opens() => engine.calls.where((call) => call[0] == 'open').length;

      test('uses the mixer while the endpoint volume is unknown', () async {
        addTearDown(() => playbackSoftwareOutputGain.value = 1);
        playbackSoftwareOutputGain.value = 0;
        playbackExclusiveOutput.value = true;
        await deck.configureOutput();
        await deck.setFileSource('/song.flac');
        await deck.resume();
        expect(engine.volume, 0);

        playbackSoftwareOutputGain.value = null;
        await _settle();
        expect(engine.properties['audio-exclusive'], 'no');
        expect(engine.volume, 100);
        expect(
          playbackExclusiveStatus.value,
          ExclusiveOutputStatus.unavailable,
        );

        playbackSoftwareOutputGain.value = 0.125;
        await _settle();
        expect(engine.properties['audio-exclusive'], 'yes');
        expect(engine.volume, closeTo(50, 0.001));
      });

      test(
        'a device that refused plays shared until the output changes',
        () async {
          engine.refuseExclusive = true;
          playbackExclusiveOutput.value = true;
          await deck.configureOutput();
          await deck.setFileSource('/song.flac');
          await _settle();
          await deck.resume();
          expect(
            playbackExclusiveStatus.value,
            ExclusiveOutputStatus.unavailable,
          );
          expect(engine.properties['audio-exclusive'], 'no');

          // The next song opens shared at once, without failing first.
          engine.calls.clear();
          await deck.configureOutput();
          await deck.setFileSource('/next.flac');
          await _settle();
          expect(opens(), 1);
          expect(engine.properties['audio-exclusive'], 'no');
          expect(
            playbackExclusiveStatus.value,
            ExclusiveOutputStatus.unavailable,
          );

          // Another default output: the next song tries exclusive mode.
          engine.refuseExclusive = false;
          playbackOutputDevice.value = 'speakers';
          expect(playbackExclusiveStatus.value, ExclusiveOutputStatus.pending);
          await deck.configureOutput();
          await deck.setFileSource('/third.flac');
          expect(engine.properties['audio-exclusive'], 'yes');
          expect(playbackExclusiveStatus.value, ExclusiveOutputStatus.active);
        },
      );

      test(
        'remembers the device Windows names as the one that refused',
        () async {
          // mpv already opened the new default; its change arrives later.
          playbackOutputDevice.value = 'speakers';
          playbackOutputDeviceQuery = () async => 'bluetooth';
          engine.refuseExclusive = true;
          playbackExclusiveOutput.value = true;
          await deck.configureOutput();
          await deck.setFileSource('/song.flac');
          await _settle();
          playbackOutputDevice.value = 'bluetooth';
          expect(
            playbackExclusiveStatus.value,
            ExclusiveOutputStatus.unavailable,
          );
          engine.calls.clear();
          await deck.setFileSource('/next.flac');
          await _settle();
          expect(opens(), 1);
          expect(engine.properties['audio-exclusive'], 'no');
        },
      );

      test('turning the setting on again tries the device again', () async {
        engine.refuseExclusive = true;
        playbackExclusiveOutput.value = true;
        await deck.configureOutput();
        await deck.setFileSource('/song.flac');
        await _settle();
        engine.refuseExclusive = false;
        playbackExclusiveOutput.value = false;
        await _settle();
        playbackExclusiveOutput.value = true;
        await _settle();
        await deck.setFileSource('/next.flac');
        expect(engine.properties['audio-exclusive'], 'yes');
        expect(playbackExclusiveStatus.value, ExclusiveOutputStatus.active);
      });

      test('a device that never starts a song counts as refusing', () async {
        MediaKitPlaybackDeck.debugStallTimeout = const Duration(
          milliseconds: 60,
        );
        addTearDown(() => MediaKitPlaybackDeck.debugStallTimeout = null);
        playbackExclusiveOutput.value = true;
        await deck.configureOutput();
        await deck.setFileSource('/song.flac');
        await deck.resume();
        await _settleOnce(_refused);
        expect(_refused(), isTrue);

        // The next song plays shared there at once.
        engine.calls.clear();
        await deck.configureOutput();
        await deck.setFileSource('/next.flac');
        expect(opens(), 1);
        expect(engine.properties['audio-exclusive'], 'no');
      });

      test(
        'the ending song keeps its output while the next one loads',
        () async {
          engine.refuseExclusive = true;
          playbackExclusiveOutput.value = true;
          await deck.configureOutput();
          await deck.setFileSource('/song.flac');
          await _settle();
          await deck.resume();
          engine.refuseExclusive = false;
          playbackOutputDevice.value = 'speakers';
          engine.calls.clear();
          await deck.configureOutput();
          // Setting it now would reopen the ending song's output.
          bool exclusiveOn(List<String> call) =>
              call[0] == 'set' &&
              call[1] == 'audio-exclusive' &&
              call[2] == 'yes';
          expect(engine.calls.where(exclusiveOn), isEmpty);
          await deck.setFileSource('/next.flac');
          final calls = engine.calls;
          final stop = calls.indexWhere((call) => call[0] == 'stop');
          final set = calls.indexWhere(exclusiveOn);
          final open = calls.indexWhere((call) => call[0] == 'open');
          expect(stop, greaterThanOrEqualTo(0));
          expect(set, greaterThan(stop));
          expect(open, greaterThan(set));
          expect(
            calls.where(
              (call) => call[0] == 'command' && call[1] == 'ao-reload',
            ),
            isEmpty,
          );
        },
      );
    });

    test(
      'pausing during shared output recovery keeps playback paused',
      () async {
        playbackExclusiveOutput.value = true;
        await deck.configureOutput();
        await deck.setFileSource('/song.flac');
        await deck.resume();
        final reopened = Completer<void>();
        engine.openBarrier = reopened;
        engine.errorEvents.add((
          prefix: 'cplayer',
          text: 'Could not open/initialize audio device -> no sound.',
        ));
        await Future<void>.delayed(Duration.zero);
        expect(engine.calls.where((call) => call[0] == 'open'), hasLength(2));
        await deck.pause();
        reopened.complete();
        await _settle();
        expect(deck.state, PlaybackDeckState.paused);
        expect(engine.calls.where((call) => call[0] == 'play'), hasLength(1));
      },
    );

    group('on Linux', () {
      const device = 'alsa/hw:CARD=PCH,DEV=0';
      setUp(() {
        debugDefaultTargetPlatformOverride = TargetPlatform.linux;
        playbackExclusiveDevice.value = device;
      });
      tearDown(() {
        debugDefaultTargetPlatformOverride = null;
        playbackExclusiveDevice.value = '';
      });

      test('opens the ALSA device and returns to the mixer', () async {
        playbackExclusiveOutput.value = true;
        await deck.configureOutput();
        await deck.setFileSource('/song.flac');
        await deck.resume();
        expect(engine.properties['audio-device'], device);
        expect(engine.properties.containsKey('audio-exclusive'), isFalse);
        expect(playbackExclusiveStatus.value, ExclusiveOutputStatus.active);

        playbackExclusiveOutput.value = false;
        await _settle();
        expect(engine.properties['audio-device'], 'auto');
        expect(reloads(), 1);
        expect(playbackExclusiveStatus.value, ExclusiveOutputStatus.pending);
      });

      test('a busy device plays through the sound server', () async {
        engine.refuseExclusive = true;
        playbackExclusiveOutput.value = true;
        await deck.configureOutput();
        await deck.setFileSource('/song.flac');
        await _settle();
        expect(engine.properties['audio-device'], 'auto');
        expect(
          playbackExclusiveStatus.value,
          ExclusiveOutputStatus.unavailable,
        );
      });

      test('no known device keeps the shared output', () async {
        playbackExclusiveDevice.value = '';
        playbackExclusiveOutput.value = true;
        await deck.configureOutput();
        await deck.setFileSource('/song.flac');
        expect(engine.properties['audio-device'], 'auto');
        expect(playbackExclusiveStatus.value, ExclusiveOutputStatus.pending);

        // The device list arrives: the output switches to it.
        playbackExclusiveDevice.value = device;
        await _settle();
        expect(engine.properties['audio-device'], device);
      });
    });
  });

  test('ALSA playback devices come from /proc/asound', () {
    const cards = '''
 0 [PCH            ]: HDA-Intel - HDA Intel PCH
                      HDA Intel PCH at 0xf7f10000 irq 32
 1 [DAC            ]: USB-Audio - USB Audio DAC
                      Generic USB Audio DAC at usb-0000:00:14.0-2, high speed
''';
    const pcm = '''
00-00: ALC892 Analog : ALC892 Analog : playback 1 : capture 1
00-02: ALC892 Alt Analog : ALC892 Alt Analog : capture 1
01-00: USB Audio : USB Audio : playback 1
''';
    final devices = parseAlsaOutputDevices(cards: cards, pcm: pcm);
    expect(devices.map((device) => device.id), [
      'alsa/hw:CARD=PCH,DEV=0',
      'alsa/hw:CARD=DAC,DEV=0',
    ]);
    expect(devices.map((device) => device.label), [
      'HDA Intel PCH: ALC892 Analog',
      'USB Audio DAC: USB Audio',
    ]);
  });
}
