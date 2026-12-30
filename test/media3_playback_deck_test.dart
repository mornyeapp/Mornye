import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/models/equalizer_settings.dart';
import 'package:mornye/models/output_tuning.dart';
import 'package:mornye/services/media3_playback_deck.dart';
import 'package:mornye/services/music_playback_deck.dart';
import 'package:mornye/services/playback_deck.dart';
import 'package:mornye/services/playback_equalizer.dart';
import 'package:mornye/services/song_parts.dart';
import 'package:mornye/utils/logger.dart';

const _channel = MethodChannel('com.zarz.mornye/media3_player');

TestDefaultBinaryMessenger get _messenger =>
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

Future<void> _settle() => Future<void>.delayed(Duration.zero);

/// The native side of the channel contract: replies, event sinks and the
/// `superseded` rule for a source still preparing.
class _Native {
  _Native() {
    _messenger.setMockMethodCallHandler(_channel, _handle);
  }

  final calls = <MethodCall>[];
  final sinks = <String, MockStreamHandlerEventSink>{};
  final cancelled = <String>[];
  final replies = <String, Future<Object?> Function(MethodCall call)>{};
  bool holdSource = false;
  bool ignoreClear = false;
  Completer<Object?>? pendingSource;
  int position = 0;

  List<String> get methods => [for (final call in calls) call.method];
  int count(String method) => methods.where((name) => name == method).length;
  Map<Object?, Object?> last(String method) =>
      calls.lastWhere((call) => call.method == method).arguments
          as Map<Object?, Object?>;

  void _supersede() {
    final pending = pendingSource;
    pendingSource = null;
    if (pending != null && !pending.isCompleted) {
      pending.completeError(PlatformException(code: 'superseded'));
    }
  }

  Future<Object?> _handle(MethodCall call) async {
    calls.add(call);
    final arguments = call.arguments as Map<Object?, Object?>;
    final id = arguments['playerId']! as String;
    final reply = replies[call.method];
    if (reply != null) return reply(call);
    switch (call.method) {
      case 'create':
        _messenger.setMockStreamHandler(
          EventChannel('com.zarz.mornye/media3_player/events/$id'),
          MockStreamHandler.inline(
            onListen: (_, sink) => sinks[id] = sink,
            onCancel: (_) => cancelled.add(id),
          ),
        );
        return {'audioSessionId': 7};
      case 'setSource':
        _supersede();
        if (!holdSource) return {'durationMs': 180000};
        return (pendingSource = Completer<Object?>()).future;
      case 'clearSource':
        if (!ignoreClear) _supersede();
        return null;
      case 'stop':
      case 'dispose':
        _supersede();
        return null;
      case 'queueNext':
        return true;
      case 'getPosition':
        return position;
      case 'getDuration':
        return 180000;
      default:
        return null;
    }
  }

  Future<void> emit(String playerId, Map<String, Object?> event) async {
    sinks[playerId]!.success(event);
    await _settle();
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late _Native native;
  late Media3PlaybackDeck deck;

  setUp(() {
    native = _Native();
    deck = Media3PlaybackDeck(playerId: 'one');
  });

  tearDown(() async {
    await deck.dispose();
    _messenger.setMockMethodCallHandler(_channel, null);
    playbackOutputVolume.value = 1;
    playbackEqualizer.value = const EqualizerSettings();
    playbackOutputTuning.value = const OutputTuning();
    playbackSongLevels.value = SongLevels.whole;
    playbackSongLevelsArmed.value = false;
    playbackSongPartsModel.value = null;
    Media3PlaybackDeck.debugResetAvailability();
  });

  test('loads a local file and reports its duration', () async {
    final durations = <Duration>[];
    deck.onDurationChanged.listen(durations.add);
    expect(deck.canQueueNextSource, isFalse);
    await deck.configureOutput();
    await deck.setFileSource('/music/song.flac');

    expect(native.methods.first, 'create');
    expect(native.last('setSource'), {
      'playerId': 'one',
      'uri': '/music/song.flac',
      'isLocal': true,
    });
    expect(durations, [const Duration(minutes: 3)]);
    expect(await deck.getDuration(), const Duration(minutes: 3));
    expect(deck.isDirect, isFalse);
    expect(deck.needsSourceReload, isFalse);
    expect(deck.canQueueNextSource, isTrue);
    expect(await deck.setNextDeck(Media3PlaybackDeck(playerId: 'two')), false);
  });

  test('a format and buffer set by hand arrive before the song', () async {
    playbackOutputTuning.value = const OutputTuning(
      trackFormat: OutputSampleFormat.float32,
      trackBufferMs: 500,
    );
    await deck.setFileSource('/music/song.flac');
    expect(native.last('setOutput'), {
      'playerId': 'one',
      'bits': 32,
      'bufferMs': 500,
    });
    expect(
      native.methods.indexOf('setOutput'),
      lessThan(native.methods.indexOf('setSource')),
    );
    playbackOutputTuning.value = const OutputTuning();
    await _settle();
    expect(native.last('setOutput')['bits'], 0);
    // A value of another output is not this player's business.
    playbackOutputTuning.value = const OutputTuning(usbBits: 24);
    await _settle();
    expect(native.count('setOutput'), 2);
  });

  test(
    'the mixer retry is local to one file and never enters the native queue',
    () async {
      final engine = Media3EngineDeck(
        audioplayers: Media3PlaybackDeck(playerId: 'standby'),
        createMedia3: () => deck,
      );
      addTearDown(engine.dispose);
      addTearDown(() => playbackMedia3Engine.value = false);
      playbackMedia3Engine.value = true;
      await engine.retryFile('/proc/self/fd/8', AndroidMixer.compatibility);
      expect(native.last('setSource'), {
        'playerId': 'one',
        'uri': '/proc/self/fd/8',
        'isLocal': true,
        'compatibility': true,
      });
      expect(engine.canQueueNextSource, isFalse);
      expect(
        await engine.queueNextSource('/next.flac', volume: 1, onStarted: () {}),
        isFalse,
      );
      expect(native.count('queueNext'), 0);
      await engine.setFileSource('/proc/self/fd/8');
      expect(native.last('setSource'), isNot(contains('compatibility')));
      expect(engine.canQueueNextSource, isTrue);
    },
  );

  test('without values set by hand nothing is sent', () async {
    await deck.setFileSource('/music/song.flac');
    expect(native.count('setOutput'), 0);
  });

  test('loads a stream as a remote source', () async {
    await deck.setNetworkSource('https://example.com/song.flac');
    expect(native.last('setSource'), {
      'playerId': 'one',
      'uri': 'https://example.com/song.flac',
      'isLocal': false,
    });
  });

  test('a newer source supersedes one still preparing', () async {
    native.holdSource = true;
    final first = deck.setFileSource('/first.flac');
    await _settle();
    native.holdSource = false;
    await deck.setFileSource('/second.flac');
    await expectLater(first, completes);

    expect(native.last('setSource')['uri'], '/second.flac');
    expect(deck.canQueueNextSource, isTrue);
    await deck.resume();
    expect(deck.state, PlaybackDeckState.playing);
  });

  test(
    'a late stop cannot restore an older source or clear the new queue',
    () async {
      await deck.setFileSource('/original.flac');
      await deck.queueNextSource('/old-next.flac', volume: 1, onStarted: () {});
      final reply = Completer<Object?>();
      native.replies['stop'] = (_) => reply.future;
      final old = deck.setFileSource('/old.flac');
      await _settle();
      native.replies.remove('stop');
      await deck.setFileSource('/new.flac');
      await deck.queueNextSource('/new-next.flac', volume: 1, onStarted: () {});
      reply.complete(null);
      await old;
      expect(native.last('setSource')['uri'], '/new.flac');
      expect(native.methods.last, 'queueNext');
    },
  );

  test('cancelPreparation also abandons a pending stop', () async {
    await deck.setFileSource('/original.flac');
    await deck.resume();
    final reply = Completer<Object?>();
    native.replies['stop'] = (_) => reply.future;
    final load = deck.setFileSource('/cancelled.flac');
    await _settle();
    await deck.cancelPreparation();
    await expectLater(load.timeout(const Duration(seconds: 1)), completes);
    expect(deck.state, PlaybackDeckState.stopped);
    reply.complete(null);
    await _settle();
    expect(native.count('setSource'), 1);
    expect(deck.canQueueNextSource, isFalse);
  });

  test('overlapping stops clear a queued song exactly once', () async {
    await deck.setFileSource('/original.flac');
    await deck.queueNextSource('/next.flac', volume: 1, onStarted: () {});
    await Future.wait([deck.stop(), deck.stop()]);
    expect(native.count('clearNext'), 1);
    expect(deck.state, PlaybackDeckState.stopped);
  });

  test('a delayed stop cannot clear a replacement queue', () async {
    await deck.setFileSource('/original.flac');
    await deck.queueNextSource('/old.flac', volume: 1, onStarted: () {});
    final reply = Completer<Object?>();
    native.replies['stop'] = (_) => reply.future;
    final stopping = deck.stop();
    await _settle();
    var started = false;
    expect(
      await deck.queueNextSource(
        '/new.flac',
        volume: 1,
        onStarted: () => started = true,
      ),
      isTrue,
    );
    reply.complete(null);
    await stopping;
    expect(native.methods.last, 'queueNext');
    await native.emit('one', {'event': 'transition'});
    expect(started, isTrue);
  });

  test(
    'late position and duration reads cannot describe the next song',
    () async {
      await deck.setFileSource('/original.flac');
      final reply = Completer<Object?>();
      native.replies['getPosition'] = native.replies['getDuration'] = (_) =>
          reply.future;
      final position = deck.getCurrentPosition();
      final duration = deck.getDuration();
      await _settle();
      await deck.setFileSource('/next.flac');
      reply.complete(30000);
      expect(await position, isNull);
      expect(await duration, isNull);
    },
  );

  test('cancelPreparation stops waiting for the source at once', () async {
    native
      ..holdSource = true
      ..ignoreClear = true;
    final load = deck.setFileSource('/slow.flac');
    await _settle();
    await deck.cancelPreparation();
    await expectLater(load, completes);
    expect(native.methods, contains('clearSource'));

    // A late reply for the abandoned source changes nothing.
    native.pendingSource!.complete({'durationMs': 1000});
    await _settle();
    expect(deck.canQueueNextSource, isFalse);
    await deck.resume();
    expect(native.methods, isNot(contains('play')));
  });

  test('a waiting output is not a frozen playing renderer', () async {
    expect(await deck.isOutputPlaying(), isFalse);
    expect(native.count('isPlaying'), 0);
    await deck.setFileSource('/song.flac');
    await deck.resume();
    native.replies['isPlaying'] = (_) async => false;
    expect(await deck.isOutputPlaying(), isFalse);
    expect(deck.state, PlaybackDeckState.playing);
    native.replies['isPlaying'] = (_) async => true;
    expect(await deck.isOutputPlaying(), isTrue);
    await deck.pause();
    expect(await deck.isOutputPlaying(), isFalse);
    expect(native.count('isPlaying'), 2);
  });

  test('transport follows the native player and its state events', () async {
    final states = <PlaybackDeckState>[];
    final positions = <Duration>[];
    deck.onPlayerStateChanged.listen(states.add);
    deck.onPositionChanged.listen(positions.add);
    await deck.setFileSource('/song.flac');
    await deck.setPlaybackRate(1.25);
    expect(native.last('setPlaybackParameters')['speed'], 1.25);
    expect(native.last('setPlaybackParameters')['pitch'], 1);

    await deck.resume();
    expect(native.methods.last, 'play');
    expect(deck.state, PlaybackDeckState.playing);

    native.position = 12000;
    await deck.pause();
    await _settle();
    expect(deck.state, PlaybackDeckState.paused);
    expect(positions.last, const Duration(seconds: 12));

    await deck.seek(const Duration(seconds: 30));
    await _settle();
    expect(native.last('seek')['positionMs'], 30000);
    expect(positions.last, const Duration(seconds: 30));

    await deck.stop();
    await _settle();
    expect(deck.state, PlaybackDeckState.stopped);
    expect(states, [
      PlaybackDeckState.playing,
      PlaybackDeckState.paused,
      PlaybackDeckState.stopped,
    ]);

    // Echoes of a state the deck already has are not repeated.
    await native.emit('one', {'event': 'state', 'state': 'stopped'});
    await native.emit('one', {'event': 'state', 'state': 'playing'});
    expect(states.skip(3), [PlaybackDeckState.playing]);
    expect(deck.state, PlaybackDeckState.playing);
  });

  test(
    'a delayed seek reply cannot overwrite a newer seek on the same stream',
    () async {
      final positions = <Duration>[];
      deck.onPositionChanged.listen(positions.add);
      await deck.setNetworkSource('http://127.0.0.1:1234/song.opus');
      final reply = Completer<Object?>();
      native.replies['seek'] = (_) => reply.future;
      final first = deck.seek(const Duration(seconds: 30));
      await _settle();
      expect(native.count('seek'), 1);
      native.replies.remove('seek');
      await deck.seek(const Duration(seconds: 5));
      reply.complete(null);
      await first;
      await _settle();
      expect(positions, [const Duration(seconds: 5)]);
    },
  );

  for (final gapless in [false, true]) {
    test(
      'a delayed seek cannot move the next song (gapless: $gapless)',
      () async {
        final positions = <Duration>[];
        deck.onPositionChanged.listen(positions.add);
        await deck.setFileSource('/one.flac');
        final reply = Completer<Object?>();
        native.replies['seek'] = (_) => reply.future;
        final seek = deck.seek(const Duration(seconds: 30));
        await _settle();
        expect(native.count('seek'), 1);
        if (gapless) {
          await deck.queueNextSource('/two.flac', volume: 1, onStarted: () {});
          await native.emit('one', {'event': 'transition'});
        } else {
          await deck.setFileSource('/two.flac');
        }
        reply.complete(null);
        await seek;
        await _settle();
        expect(positions, isEmpty);
      },
    );
  }

  test('volume includes the in-app output volume, live', () async {
    playbackOutputVolume.value = 0.5;
    await deck.setVolume(0.8);
    expect(native.last('setVolume')['volume'] as double, closeTo(0.4, 1e-9));

    playbackOutputVolume.value = 0.51;
    await _settle();
    expect(native.last('setVolume')['volume'] as double, closeTo(0.408, 1e-9));

    playbackOutputVolume.value = 1;
    await _settle();
    expect(native.last('setVolume')['volume'] as double, closeTo(0.8, 1e-9));
  });

  test('the sleep timer softens the song and the next one queued', () async {
    addTearDown(() => playbackSleepGain.value = 1);
    await deck.setFileSource('/one.flac');
    await deck.setVolume(0.8);
    playbackSleepGain.value = 0.5;
    await _settle();
    expect(native.last('setVolume')['volume'] as double, closeTo(0.4, 1e-9));

    await deck.queueNextSource('/two.flac', volume: 1, onStarted: () {});
    expect(native.last('queueNext')['volume'] as double, closeTo(0.5, 1e-9));
    playbackSleepGain.value = 0.25;
    await _settle();
    await native.emit('one', {'event': 'transition'});
    await _settle();
    expect(native.last('setVolume')['volume'] as double, closeTo(0.25, 1e-9));

    playbackSleepGain.value = 1;
    await _settle();
    expect(native.last('setVolume')['volume'] as double, closeTo(1, 1e-9));
  });

  test('a source that fails to load makes resume throw', () async {
    native.replies['setSource'] = (_) async => throw PlatformException(
      code: 'source_error',
      message: 'Android could not open this audio source.',
      details: {'errorCode': 'ERROR_CODE_IO_FILE_NOT_FOUND'},
    );
    await expectLater(
      deck.setFileSource('/missing.flac'),
      throwsA(
        isA<PlatformException>().having((e) => e.code, 'code', 'source_error'),
      ),
    );
    await expectLater(deck.resume(), throwsA(isA<PlatformException>()));
    expect(native.methods, isNot(contains('play')));
    expect(deck.canQueueNextSource, isFalse);
  });

  test('a runtime failure arrives as an error and blocks resume', () async {
    final errors = <Object>[];
    deck.onPlayerStateChanged.listen((_) {}, onError: errors.add);
    await deck.setFileSource('/song.flac');
    await deck.resume();

    const diagnostic =
        'Playback failed: ERROR_CODE_DECODING_FAILED '
        '(java.lang.IllegalStateException at example.Decoder.render:42)';
    await native.emit('one', {
      'event': 'trace',
      'level': 'error',
      'message': diagnostic,
    });
    final export = await LogBuffer().exportWithDeviceInfo();
    expect(export, contains('[ERROR] [Media3Deck]'));
    expect(export, contains(diagnostic));
    expect(deck.state, PlaybackDeckState.playing);

    await native.emit('one', {
      'event': 'error',
      'message': 'Android could not play this audio.',
      'errorCode': 'ERROR_CODE_DECODING_FAILED',
      'prepared': true,
    });
    expect(
      errors.single,
      isA<Media3PlaybackException>()
          .having(
            (e) => e.message,
            'message',
            'Android could not play this audio.',
          )
          .having((e) => e.errorCode, 'errorCode', 'ERROR_CODE_DECODING_FAILED')
          .having((e) => e.prepared, 'prepared', isTrue),
    );
    expect(deck.state, PlaybackDeckState.paused);
    expect(deck.canQueueNextSource, isFalse);
    await expectLater(deck.resume(), throwsA(isA<Media3PlaybackException>()));

    // The next source starts clean.
    await deck.setFileSource('/next.flac');
    await deck.resume();
    expect(deck.state, PlaybackDeckState.playing);
  });

  test('errors while a source prepares fail only its load', () async {
    final errors = <Object>[];
    deck.onPlayerStateChanged.listen((_) {}, onError: errors.add);
    native.holdSource = true;
    final load = deck.setFileSource('/song.flac');
    await _settle();
    await native.emit('one', {
      'event': 'error',
      'message': 'Android could not open this audio source.',
      'prepared': false,
    });
    native.pendingSource!.complete({'durationMs': 1000});
    await load;
    expect(errors, isEmpty);
  });

  test('queues the next song and starts it on transition', () async {
    playbackOutputVolume.value = 0.5;
    await deck.setFileSource('/one.flac');
    await deck.resume();
    var started = 0;
    expect(
      await deck.queueNextSource(
        '/two.flac',
        volume: 0.6,
        onStarted: () => started++,
      ),
      isTrue,
    );
    final queued = native.last('queueNext');
    expect(queued['uri'], '/two.flac');
    expect(queued['isLocal'], isTrue);
    expect(queued['volume'] as double, closeTo(0.3, 1e-9));

    await native.emit('one', {'event': 'transition'});
    expect(started, 1);
    // A transition no one expects starts nothing.
    await native.emit('one', {'event': 'transition'});
    expect(started, 1);

    expect(
      await deck.queueNextSource(
        'https://example.com/three.flac',
        volume: 1,
        onStarted: () => started++,
      ),
      isTrue,
    );
    expect(native.last('queueNext')['isLocal'], isFalse);
    await deck.clearNextSource();
    expect(native.methods.last, 'clearNext');
    await native.emit('one', {'event': 'transition'});
    expect(started, 1);

    native.replies['queueNext'] = (_) async => false;
    expect(
      await deck.queueNextSource(
        '/four.flac',
        volume: 1,
        onStarted: () => started++,
      ),
      isFalse,
    );
  });

  test('the end of the last song completes the deck', () async {
    final states = <PlaybackDeckState>[];
    var completions = 0;
    deck.onPlayerStateChanged.listen(states.add);
    deck.onPlayerComplete.listen((_) => completions++);
    await deck.setFileSource('/song.flac');
    await deck.resume();
    await native.emit('one', {'event': 'completed'});
    await native.emit('one', {'event': 'state', 'state': 'completed'});
    expect(completions, 1);
    expect(states, [PlaybackDeckState.playing, PlaybackDeckState.completed]);
  });

  test('duration events update the known duration', () async {
    final durations = <Duration>[];
    deck.onDurationChanged.listen(durations.add);
    await deck.setFileSource('/song.flac');
    await native.emit('one', {'event': 'duration', 'durationMs': 200000});
    expect(durations.last, const Duration(seconds: 200));
  });

  test('position updates run while playing and honor wanted', () async {
    final positions = <Duration>[];
    deck.onPositionChanged.listen(positions.add);
    var wanted = false;
    deck.startPositionUpdates(
      const Duration(milliseconds: 10),
      wanted: () => wanted,
    );
    await deck.setFileSource('/song.flac');
    await Future<void>.delayed(const Duration(milliseconds: 40));
    await deck.resume();
    await Future<void>.delayed(const Duration(milliseconds: 40));
    expect(native.count('getPosition'), 0);

    wanted = true;
    native.position = 5000;
    await Future<void>.delayed(const Duration(milliseconds: 40));
    expect(positions, contains(const Duration(seconds: 5)));

    await deck.pause();
    final reads = native.count('getPosition');
    await Future<void>.delayed(const Duration(milliseconds: 40));
    expect(native.count('getPosition'), reads);
  });

  test('applies the equalizer and reports its failures', () async {
    const settings = EqualizerSettings(enabled: true);
    playbackEqualizer.value = settings;
    await deck.setFileSource('/song.flac');
    await deck.resume();
    final methods = native.methods;
    expect(methods.indexOf('setEqualizer'), lessThan(methods.indexOf('play')));
    expect(native.last('setEqualizer')['configuration'], settings.toNative());
    expect(equalizerApplied(deck.playerId), isTrue);
    expect(playbackEqualizerError.value, isNull);

    native.replies['setEqualizer'] = (_) async =>
        throw PlatformException(code: 'equalizer', message: 'Needs Android 9');
    playbackEqualizer.value = const EqualizerSettings(enabled: true, preamp: 3);
    await Future<void>.delayed(const Duration(milliseconds: 80));
    expect(playbackEqualizerError.value, contains('Needs Android 9'));
    expect(equalizerApplied(deck.playerId), isFalse);

    await deck.dispose();
    expect(playbackEqualizerError.value, isNull);
  });

  test('a late output failure only affects the matching EQ revision', () async {
    const saved = EqualizerSettings(enabled: true, preamp: -2);
    playbackEqualizer.value = saved;
    await deck.setFileSource('/song.flac');
    await deck.resume();
    final first = native.last('setEqualizer')['revision'];
    expect(first, isA<int>());
    playbackEqualizer.value = saved.copyWith(preamp: -1);
    await Future<void>.delayed(const Duration(milliseconds: 80));
    final current = native.last('setEqualizer')['revision'];
    expect(current, isNot(first));
    await native.emit('one', {'event': 'equalizerError', 'revision': first});
    expect(equalizerApplied(deck.playerId), isTrue);
    expect(playbackEqualizerError.value, isNull);
    await native.emit('one', {'event': 'equalizerError', 'revision': current});
    expect(equalizerApplied(deck.playerId), isFalse);
    expect(playbackEqualizerError.value, isNotNull);
    expect(native.count('play'), 1);
    expect(native.count('setSource'), 1);

    await deck.setFileSource('/next.flac');
    expect(equalizerApplied(deck.playerId), isTrue);
    expect(playbackEqualizerError.value, isNull);
  });

  test('skip silence reaches the player before its first source', () async {
    addTearDown(() => playbackSkipSilence.value = false);
    playbackSkipSilence.value = true;
    await deck.setFileSource('/song.flac');
    final methods = native.methods;
    expect(
      methods.indexOf('setSkipSilence'),
      lessThan(methods.indexOf('setSource')),
    );
    expect(native.last('setSkipSilence'), {'playerId': 'one', 'enabled': true});

    playbackSkipSilence.value = false;
    await _settle();
    expect(native.last('setSkipSilence')['enabled'], isFalse);
    expect(native.count('setSkipSilence'), 2);
  });

  test('skip silence is sent only when it differs from off', () async {
    addTearDown(() => playbackSkipSilence.value = false);
    await deck.setFileSource('/song.flac');
    expect(native.methods, isNot(contains('setSkipSilence')));

    playbackSkipSilence.value = true;
    await _settle();
    expect(native.last('setSkipSilence')['enabled'], isTrue);

    native.replies['setSkipSilence'] = (_) async =>
        throw MissingPluginException();
    playbackSkipSilence.value = false;
    await _settle();
    await deck.resume();
    expect(native.count('play'), 1);
  });

  test('a deck never created sends nothing for skip silence', () async {
    addTearDown(() => playbackSkipSilence.value = false);
    playbackSkipSilence.value = true;
    await _settle();
    expect(native.calls, isEmpty);
  });

  test(
    'spatial audio off reaches the player before its first source',
    () async {
      addTearDown(() => playbackSpatialAudio.value = true);
      playbackSpatialAudio.value = false;
      await deck.setFileSource('/song.flac');
      final methods = native.methods;
      expect(
        methods.indexOf('setSpatialAudio'),
        lessThan(methods.indexOf('setSource')),
      );
      expect(native.last('setSpatialAudio'), {
        'playerId': 'one',
        'enabled': false,
      });

      playbackSpatialAudio.value = true;
      await _settle();
      expect(native.last('setSpatialAudio'), {
        'playerId': 'one',
        'enabled': true,
      });
      expect(native.count('setSpatialAudio'), 2);
    },
  );

  test('spatial audio is sent only when it differs from auto', () async {
    addTearDown(() => playbackSpatialAudio.value = true);
    await deck.setFileSource('/song.flac');
    expect(native.methods, isNot(contains('setSpatialAudio')));

    playbackSpatialAudio.value = false;
    await _settle();
    expect(native.last('setSpatialAudio')['enabled'], isFalse);

    // An older native player without the method keeps playing.
    native.replies['setSpatialAudio'] = (_) async =>
        throw MissingPluginException();
    playbackSpatialAudio.value = true;
    await _settle();
    await deck.resume();
    expect(native.count('play'), 1);
  });

  test('a deck never created sends nothing for spatial audio', () async {
    addTearDown(() => playbackSpatialAudio.value = true);
    playbackSpatialAudio.value = false;
    await _settle();
    expect(native.calls, isEmpty);
  });

  test('speed and pitch reach the player before its first source', () async {
    addTearDown(() {
      playbackSpeed.value = 1;
      playbackPitch.value = PlaybackPitch.none;
    });
    playbackSpeed.value = 1.5;
    playbackPitch.value = const PlaybackPitch(semitones: 12);
    await deck.setFileSource('/song.flac');
    final methods = native.methods;
    expect(
      methods.indexOf('setPlaybackParameters'),
      lessThan(methods.indexOf('setSource')),
    );
    expect(native.last('setPlaybackParameters'), {
      'playerId': 'one',
      'speed': 1.5,
      'pitch': 2.0,
    });

    // AutoMix's rate is relative to the speed; a following pitch takes the
    // effective rate.
    playbackPitch.value = const PlaybackPitch(followsRate: true);
    await deck.setPlaybackRate(1.1);
    expect(native.last('setPlaybackParameters')['speed'], closeTo(1.65, 1e-9));
    expect(native.last('setPlaybackParameters')['pitch'], closeTo(1.65, 1e-9));

    // Live while paused, without starting playback.
    playbackSpeed.value = 0.75;
    await _settle();
    expect(native.last('setPlaybackParameters')['speed'], closeTo(0.825, 1e-9));
    expect(native.methods, isNot(contains('play')));
    expect(deck.tempoSupport, PlaybackTempoSupport.full);
  });

  test('normal speed and pitch are never sent', () async {
    await deck.setFileSource('/song.flac');
    await deck.setPlaybackRate(1);
    playbackPitch.value = const PlaybackPitch(followsRate: true);
    addTearDown(() => playbackPitch.value = PlaybackPitch.none);
    await _settle();
    expect(native.methods, isNot(contains('setPlaybackParameters')));
  });

  test('a deck never created sends nothing for speed', () async {
    addTearDown(() => playbackSpeed.value = 1);
    playbackSpeed.value = 2;
    await _settle();
    expect(native.calls, isEmpty);
  });

  test('a disabled equalizer is never sent', () async {
    await deck.setFileSource('/song.flac');
    playbackEqualizer.value = const EqualizerSettings(preamp: 2);
    await Future<void>.delayed(const Duration(milliseconds: 80));
    expect(native.methods, isNot(contains('setEqualizer')));
  });

  group('a volume above full', () {
    final gain = math.pow(10, 4.4 / 20).toDouble();
    final raise = math.pow(10, 4.5 / 20).toDouble();
    double volume() => (native.last('setVolume')['volume']! as num).toDouble();
    Map<Object?, Object?> configuration() =>
        native.last('setEqualizer')['configuration']! as Map<Object?, Object?>;

    test('rises through the platform stage, apart from the filters', () async {
      await deck.setFileSource('/song.flac');
      await deck.setVolume(gain);
      expect(volume(), 1);
      await Future<void>.delayed(const Duration(milliseconds: 80));
      expect(configuration()['enabled'], isTrue);
      expect(configuration()['limiter'], isTrue);
      expect(configuration()['inputGain'], closeTo(4.5, 1e-9));
      expect(configuration()['boostGain'], closeTo(4.5, 1e-9));
      expect(volume(), closeTo(gain / raise, 1e-9));

      await deck.setVolume(0.5);
      expect(volume(), closeTo(0.5 / raise, 1e-9));
      await Future<void>.delayed(const Duration(milliseconds: 80));
      expect(configuration()['enabled'], isFalse);
      expect(configuration(), isNot(contains('boostGain')));
      expect(volume(), closeTo(0.5, 1e-9));
    });

    test('a queued song plays under the raise and takes its own', () async {
      await deck.setFileSource('/one.flac');
      await deck.setVolume(gain);
      await Future<void>.delayed(const Duration(milliseconds: 80));
      var started = false;
      expect(
        await deck.queueNextSource(
          '/two.flac',
          volume: 2,
          onStarted: () => started = true,
        ),
        isTrue,
      );
      // Queued at the raise playing now: 2 is 6.02 dB, 4.5 of them raised.
      expect(
        (native.last('queueNext')['volume']! as num).toDouble(),
        closeTo(1, 1e-9),
      );
      await native.emit('one', {'event': 'transition'});
      expect(started, isTrue);
      await Future<void>.delayed(const Duration(milliseconds: 80));
      expect(configuration()['boostGain'], closeTo(6.5, 1e-9));
      expect(volume(), closeTo(2 / math.pow(10, 6.5 / 20), 1e-9));
    });

    test('a refused raise leaves the song at full volume', () async {
      native.replies['setEqualizer'] = (_) async =>
          throw PlatformException(code: 'equalizer', message: 'Android 9');
      await deck.setFileSource('/song.flac');
      await deck.setVolume(gain);
      await Future<void>.delayed(const Duration(milliseconds: 80));
      expect(playbackEqualizerError.value, isNull);
      expect(volume(), 1);
      expect(deck.maximumAppliedGain, 1);
    });

    test('a delayed output failure also removes the volume offset', () async {
      await deck.setFileSource('/song.flac');
      await deck.setVolume(gain);
      await Future<void>.delayed(const Duration(milliseconds: 80));
      expect(volume(), closeTo(gain / raise, 1e-9));
      await native.emit('one', {
        'event': 'equalizerError',
        'revision': native.last('setEqualizer')['revision'],
      });
      expect(volume(), 1);
      expect(deck.maximumAppliedGain, 1);
      expect(playbackEqualizerError.value, isNull);
    });
  });

  test('DSD needs the USB output', () async {
    await expectLater(
      deck.setFileSource('/song.dsf', requiresDsd: true),
      throwsA(isA<UsbDsdUnavailable>()),
    );
    expect(native.methods, isNot(contains('setSource')));
  });

  test('dispose releases the player once', () async {
    await deck.setFileSource('/song.flac');
    await Future.wait([deck.dispose(), deck.dispose()]);
    expect(native.count('dispose'), 1);
    expect(native.cancelled, ['one']);
    expect(deck.state, PlaybackDeckState.disposed);

    final calls = native.calls.length;
    await deck.resume();
    await deck.setVolume(1);
    await deck.stop();
    expect(native.calls, hasLength(calls));
  });

  test('dispose during preparation ends the load quietly', () async {
    native.holdSource = true;
    final load = deck.setFileSource('/song.flac');
    await _settle();
    await deck.dispose();
    await expectLater(load, completes);
  });

  test('the levels of the mixer come before the first source', () async {
    playbackSongPartsModel.value = '/model';
    await deck.setFileSource('/one.flac');
    expect(native.count('setSongParts'), 0);
    expect((await deck.readSongParts()).state, SongPartsState.off);

    playbackSongLevels.value = const SongLevels(vocals: 0, drums: 0.5);
    await _settle();
    const levels = {'vocals': 0.0, 'drums': 0.5, 'bass': 1.0, 'other': 1.0};
    expect(native.last('setSongParts'), {
      'playerId': 'one',
      ...levels,
      'armed': false,
      'model': '/model',
    });

    final second = Media3PlaybackDeck(playerId: 'two');
    addTearDown(second.dispose);
    await second.setFileSource('/two.flac');
    final methods = [
      for (final call in native.calls)
        if ((call.arguments as Map)['playerId'] == 'two') call.method,
    ];
    expect(
      methods.indexOf('setSongParts'),
      allOf(isNonNegative, lessThan(methods.indexOf('setSource'))),
    );
  });

  test('a slider sends only its latest level once one is answered', () async {
    await deck.setFileSource('/one.flac');
    playbackSongPartsModel.value = '/model';
    final answering = Completer<Object?>();
    native.replies['setSongParts'] = (_) => answering.future;
    for (var level = 9; level >= 4; level--) {
      playbackSongLevels.value = SongLevels(bass: level / 10);
      await _settle();
    }
    answering.complete();
    await _settle();
    await _settle();
    expect(native.count('setSongParts'), 2);
    expect(native.last('setSongParts')['bass'], 0.4);
  });

  test('what the player says of the parts, and what it refuses', () async {
    await deck.setFileSource('/one.flac');
    native.replies['getSongParts'] = (_) async => {
      'state': 'ready',
      'vocals': 0.2,
      'other': 0.1,
    };
    final reading = await deck.readSongParts();
    expect(reading.state, SongPartsState.ready);
    expect((reading.vocals, reading.drums, reading.other), (0.2, 0.0, 0.1));

    native.replies['setSongParts'] = (_) async =>
        throw PlatformException(code: 'failed');
    playbackSongLevelsArmed.value = true;
    await _settle();
    await _settle();
    expect((await deck.readSongParts()).state, SongPartsState.unavailable);
  });

  test('a deck never used releases nothing', () async {
    final unused = Media3PlaybackDeck(playerId: 'unused');
    await unused.dispose();
    expect(native.calls, isEmpty);
  });

  test('a build without the native player reports it missing', () async {
    _messenger.setMockMethodCallHandler(_channel, null);
    expect(Media3PlaybackDeck.isAvailable, isTrue);
    await expectLater(
      deck.setFileSource('/song.flac'),
      throwsA(isA<MissingPluginException>()),
    );
    expect(Media3PlaybackDeck.isAvailable, isFalse);
  });
}
