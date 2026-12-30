import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/models/equalizer_settings.dart';
import 'package:mornye/services/media_kit_playback_deck.dart';
import 'package:mornye/services/media_kit_song_parts.dart';
import 'package:mornye/services/playback_equalizer.dart';
import 'package:mornye/services/song_parts.dart';

import 'support/fake_mpv_engine.dart';

class _Server implements SongPartsServer {
  final calls = <String>[];
  bool held = false;
  double? lag;
  SongPartsState state = SongPartsState.preparing;
  bool refuses = false;
  int _count = 0;

  @override
  Future<({int id, String url})> start({
    required String source,
    required String model,
    required Duration duration,
    required Duration position,
    required bool ahead,
    int? after,
  }) async {
    if (refuses) throw StateError('No parts');
    final id = ++_count;
    calls.add(
      'start $source ${position.inSeconds}'
      '${ahead ? ' ahead' : ''}${after == null ? '' : ' after $after'}',
    );
    return (id: id, url: 'http://127.0.0.1:4000/$id.wav');
  }

  @override
  Future<({bool held, double? lag})> reach(
    int id,
    Duration position, {
    required bool ahead,
  }) async {
    calls.add('reach $id ${position.inSeconds}${ahead ? ' ahead' : ''}');
    return (held: held, lag: lag);
  }

  @override
  Future<SongPartsReading> read(int id, Duration position) async =>
      SongPartsReading(state, vocals: 0.25);

  @override
  Future<void> playWhole(int id) async => calls.add('whole $id');
  @override
  Future<void> stop(int id) async => calls.add('stop $id');

  int count(String start) =>
      calls.where((call) => call.startsWith(start)).length;
}

Future<void> _wait(bool Function() done) async {
  for (var waited = 0; waited < 300 && !done(); waited++) {
    await Future<void>.delayed(const Duration(milliseconds: 5));
  }
  expect(done(), isTrue);
}

Future<void> _settle([int milliseconds = 60]) =>
    Future<void>.delayed(Duration(milliseconds: milliseconds));

void main() {
  late FakeMpvEngine engine;
  late _Server server;
  late MediaKitPlaybackDeck deck;

  String filters() => engine.properties['af'] ?? '';
  bool plays(int track) => engine.properties['aid'] == '$track';

  setUp(() {
    debugDefaultTargetPlatformOverride = TargetPlatform.linux;
    MediaKitPlaybackDeck.debugResetMissingFilters();
    playbackEqualizer.value = const EqualizerSettings();
    engine = FakeMpvEngine()
      ..properties['seeking'] = 'no'
      ..properties['aid'] = '1'
      ..properties['track-list/count'] = '1';
    server = _Server();
    deck = MediaKitPlaybackDeck(
      playerId: 'parts-test',
      engine: engine,
      songPartsServer: server,
    );
  });

  tearDown(() async {
    await deck.dispose();
    playbackSongLevelsArmed.value = false;
    playbackSongLevels.value = SongLevels.whole;
    playbackSongPartsModel.value = null;
    debugDefaultTargetPlatformOverride = null;
  });

  Future<void> play({String source = '/music/one.flac'}) async {
    await deck.setFileSource(source);
    await deck.resume();
  }

  /// Plays a song whose parts have taken over.
  Future<void> playParts({SongLevels levels = SongLevels.musicOnly}) async {
    playbackSongPartsModel.value = '/models/parts';
    await play();
    engine.position = const Duration(seconds: 12);
    server
      ..held = true
      ..state = SongPartsState.ready;
    playbackSongLevels.value = levels;
    playbackSongLevelsArmed.value = true;
    await _wait(() => plays(2));
    await _settle();
  }

  test('a model alone changes nothing that plays', () async {
    await play();
    final before = engine.calls.length;
    playbackSongPartsModel.value = '/models/parts';
    await _settle(150);
    expect(server.calls, isEmpty);
    expect(engine.calls.length, before);
    expect((await deck.readSongParts()).state, SongPartsState.off);
  });

  test('without a model nothing is taken apart', () async {
    await play();
    playbackSongLevelsArmed.value = true;
    await _settle(150);
    expect(server.calls, isEmpty);
  });

  test('the song plays on until its parts are there', () async {
    playbackSongPartsModel.value = '/models/parts';
    await play();
    engine.position = const Duration(seconds: 12);
    playbackSongLevelsArmed.value = true;
    await _wait(() => server.count('reach 1 12 ahead') > 1);
    expect(server.calls.first, 'start /music/one.flac 12 ahead');
    expect(filters(), isEmpty);
    expect((await deck.readSongParts()).state, SongPartsState.preparing);

    server
      ..held = true
      ..state = SongPartsState.ready;
    await _wait(() => plays(2));
    final swap = engine.calls.lastWhere((call) => call.first == 'commands');
    expect(swap[1], 'set audio-buffer 0.08');
    expect(swap[2], startsWith('set af @mornye_parts_in:'));
    expect(swap.skip(3), ['set aid 2', 'seek 0 relative+exact']);
    final reading = await deck.readSongParts();
    expect(reading.state, SongPartsState.ready);
    expect(reading.vocals, 0.25);
    expect(server.count('start'), 1);
  });

  test('a slider fades and leaves the levels alone after it', () async {
    await playParts(levels: SongLevels.whole);
    playbackSongLevels.value = const SongLevels(vocals: 0.25);
    await _wait(() => filters().contains('aeval'));
    expect(filters(), contains('val(2)*(1+(-0.875)*min(1,n/900))'));
    expect(filters(), contains('val(4)*(1+(0)*min(1,n/900))'));
    await _settle(400);
    expect(filters(), contains('pan=stereo|c0=1*c0+0.125*c2+1*c4+1*c6'));
    expect(filters(), contains('|c1=1*c1+0.125*c3+1*c5+1*c7'));
  });

  test('a fast slider sends only what can be heard', () async {
    await playParts(levels: SongLevels.whole);
    int writes() => engine.calls.where((call) => call[0] == 'commands').length;
    final before = writes();
    for (var step = 1; step <= 40; step++) {
      playbackSongLevels.value = SongLevels(vocals: 1 - step / 40);
    }
    await _settle(100);
    expect(writes() - before, 2);
    expect(filters(), contains('val(2)*(0.96'));
    expect(filters(), contains('+(-0.96'));
  });

  test('the equalizer stays behind the parts', () async {
    await playParts();
    playbackEqualizer.value = const EqualizerSettings(enabled: true);
    await _wait(() => filters().contains('mornye_dsp'));
    expect(
      filters().indexOf('mornye_parts_limit'),
      lessThan(filters().indexOf('mornye_format')),
    );
    expect(filters(), startsWith('@mornye_parts_in'));
    playbackEqualizer.value = const EqualizerSettings();
    await _wait(() => !filters().contains('mornye_dsp'));
    expect(filters(), contains('mornye_parts'));
  });

  test('a jump waits for the parts where that is a moment', () async {
    server.lag = 0.8;
    await playParts();
    server
      ..held = false
      ..state = SongPartsState.preparing;
    await deck.seek(const Duration(seconds: 60));
    expect(plays(2), isTrue);
    expect(server.calls, contains('reach 1 60'));
    expect(engine.calls, contains(equals(['seek', '60000'])));
  });

  test('on a slower computer the whole song plays after a jump', () async {
    server.lag = 3.5;
    await playParts();
    server
      ..held = false
      ..state = SongPartsState.preparing;
    await deck.seek(const Duration(seconds: 60));
    expect(plays(1), isTrue);
    expect(filters(), isEmpty);
    await _wait(() => server.count('reach 1 60 ahead') > 1);
    server.held = true;
    await _wait(() => plays(2));
    // The same track, not another one.
    expect(server.count('start'), 1);
    expect(engine.tracks, hasLength(1));
  });

  test('a computer that is too slow plays whole songs', () async {
    await playParts();
    server.state = SongPartsState.slow;
    await _wait(() => plays(1));
    expect(filters(), isEmpty);
    expect((await deck.readSongParts()).state, SongPartsState.slow);
    await _wait(() => server.count('stop 1') == 1);
    expect(engine.tracks, isEmpty);
    await play(source: '/music/two.flac');
    await _settle(150);
    expect(server.count('start'), 1);
    // Opening the mixer again tries once more.
    server.state = SongPartsState.ready;
    playbackSongLevelsArmed.value = false;
    playbackSongLevelsArmed.value = true;
    await _wait(() => plays(2));
  });

  test('a song without parts plays whole', () async {
    server.refuses = true;
    playbackSongPartsModel.value = '/models/parts';
    await play();
    playbackSongLevelsArmed.value = true;
    await _settle(150);
    expect((await deck.readSongParts()).state, SongPartsState.unavailable);
    expect(filters(), isEmpty);
    expect(plays(1), isTrue);
  });

  test('a song with more than two channels keeps them', () async {
    engine.properties['audio-params/channel-count'] = '6';
    playbackSongPartsModel.value = '/models/parts';
    await play();
    playbackSongLevelsArmed.value = true;
    await _settle(150);
    expect((await deck.readSongParts()).state, SongPartsState.unavailable);
    expect(server.calls, isEmpty);
  });

  test('a track mpv does not take plays nothing else', () async {
    engine.refuseTracks = true;
    server.held = true;
    playbackSongPartsModel.value = '/models/parts';
    await play();
    playbackSongLevelsArmed.value = true;
    await _wait(() => server.count('stop 1') == 1);
    expect((await deck.readSongParts()).state, SongPartsState.unavailable);
    expect(plays(1), isTrue);
  });

  test('errors about the parts are not errors of the song', () async {
    await playParts();
    final errors = <Object>[];
    deck.onPlayerStateChanged.listen(null, onError: errors.add);
    engine.errorEvents.add((
      prefix: 'stream',
      text: 'Failed to open http://127.0.0.1:4000/1.wav.',
    ));
    await _wait(() => plays(1));
    await _settle();
    expect(errors, isEmpty);
    expect(filters(), isEmpty);
    await deck.resume();
  });

  test('the parts stay to the end of the song nobody mixes', () async {
    await playParts();
    playbackSongLevels.value = SongLevels.whole;
    playbackSongLevelsArmed.value = false;
    await _wait(() => server.count('whole 1') == 1);
    expect(plays(2), isTrue);
    expect((await deck.readSongParts()).state, SongPartsState.off);
    await play(source: '/music/two.flac');
    expect(engine.properties['aid'], 'auto');
    expect(engine.properties['audio-buffer'], '0.2');
    expect(filters(), isEmpty);
    expect(server.count('stop 1'), 1);
  });

  test('the next song starts with its parts', () async {
    await playParts();
    var started = 0;
    await deck.queueNextSource(
      '/music/two.flac',
      volume: 1,
      onStarted: () => started++,
    );
    await _wait(() => server.count('start /music/two.flac 0 after 1') == 1);
    engine.calls.clear();
    await engine.advance();
    expect(started, 1);
    expect(
      engine.properties['file-local-options/audio-files'],
      r'http\://127.0.0.1\:4000/2.wav',
    );
    expect(engine.properties['aid'], 'auto');
    expect(filters(), contains('mornye_parts'));
    expect(server.count('stop 1'), 1);
    // Nothing the hook of mpv would wait for.
    expect(engine.calls.where((call) => call.first == 'command'), isEmpty);
  });

  test('a next song without parts yet starts whole', () async {
    await playParts();
    await deck.queueNextSource('/music/two.flac', volume: 1, onStarted: () {});
    await _wait(() => server.count('start /music/two.flac') == 1);
    server.held = false;
    await engine.advance();
    expect(filters(), isEmpty);
    expect(
      engine.properties.containsKey('file-local-options/audio-files'),
      isFalse,
    );
    expect((await deck.readSongParts()).state, SongPartsState.preparing);
  });

  test('a song opened with parts turned down waits for them', () async {
    server.lag = 0.8;
    await playParts();
    engine.calls.clear();
    engine.tracks.clear();
    await play(source: '/music/two.flac');
    expect(
      engine.calls,
      contains(
        equals(['option', 'audio-files', r'http\://127.0.0.1\:4000/2.wav']),
      ),
    );
    expect(filters(), contains('mornye_parts'));
    await _settle();
    expect(plays(2), isTrue);
  });

  test(
    'a surround song opened with parts goes back to its own track',
    () async {
      server.lag = 0.8;
      await playParts();
      engine.tracks.clear();
      engine.channels = 6;
      await play(source: '/music/two.flac');
      await _wait(() => plays(1));
      await _settle();
      expect((await deck.readSongParts()).state, SongPartsState.unavailable);
      expect(filters(), isNot(contains('mornye_parts')));
    },
  );

  test('previews and other systems play whole songs', () async {
    playbackSongPartsModel.value = '/models/parts';
    final preview = MediaKitPlaybackDeck(
      playerId: 'preview',
      engine: FakeMpvEngine(),
      songPartsAvailable: false,
      songPartsServer: server,
    );
    addTearDown(preview.dispose);
    expect(preview.takesSongsApart, isFalse);
    expect(deck.takesSongsApart, isTrue);
    debugDefaultTargetPlatformOverride = TargetPlatform.macOS;
    final mac = MediaKitPlaybackDeck(
      playerId: 'mac',
      engine: FakeMpvEngine(),
      songPartsServer: server,
    );
    addTearDown(mac.dispose);
    expect(mac.takesSongsApart, isFalse);
    debugDefaultTargetPlatformOverride = TargetPlatform.linux;
  });

  test('a libmpv that cannot mix takes nothing apart', () async {
    playbackSongPartsModel.value = '/models/parts';
    MediaKitPlaybackDeck.debugResetMissingFilters();
    final small = MediaKitPlaybackDeck(
      playerId: 'small',
      engine: FakeMpvEngine()..missingFilters = {'aeval'},
      songPartsServer: server,
    );
    addTearDown(small.dispose);
    await _settle();
    expect(small.takesSongsApart, isFalse);
    expect((await small.readSongParts()).state, SongPartsState.off);
  });
}
