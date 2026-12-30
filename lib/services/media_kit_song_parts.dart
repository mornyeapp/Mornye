import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:mornye/services/media_kit_playback_deck.dart' show MpvEngine;
import 'package:mornye/services/platform_bridge.dart';
import 'package:mornye/services/song_parts.dart';
import 'package:mornye/utils/logger.dart';

final _log = AppLogger('MediaKitSongParts');

/// What takes songs apart: the desktop backend, or a stand-in in tests. It
/// serves a song as one more audio file with a stereo pair for each part.
abstract interface class SongPartsServer {
  Future<({int id, String url})> start({
    required String source,
    required String model,
    required Duration duration,
    required Duration position,
    required bool ahead,
    int? after,
  });

  /// Whether the parts are held at [position], and how long new ones take in
  /// seconds. [ahead] while the whole song plays until they are there.
  Future<({bool held, double? lag})> reach(
    int id,
    Duration position, {
    required bool ahead,
  });
  Future<SongPartsReading> read(int id, Duration position);
  Future<void> playWhole(int id);
  Future<void> stop(int id);
}

class BackendSongPartsServer implements SongPartsServer {
  const BackendSongPartsServer();

  static double _seconds(Duration value) => value.inMicroseconds / 1e6;

  @override
  Future<({int id, String url})> start({
    required String source,
    required String model,
    required Duration duration,
    required Duration position,
    required bool ahead,
    int? after,
  }) async {
    final reply = await PlatformBridge.startSongParts(
      source: source,
      model: model,
      duration: _seconds(duration),
      position: _seconds(position),
      ahead: ahead,
      after: after,
    );
    return (id: reply['id'] as int, url: reply['url'] as String);
  }

  @override
  Future<({bool held, double? lag})> reach(
    int id,
    Duration position, {
    required bool ahead,
  }) async {
    final reply = await PlatformBridge.reachSongParts(
      id,
      _seconds(position),
      ahead: ahead,
    );
    return (
      held: reply['held'] == true,
      lag: (reply['lag'] as num?)?.toDouble(),
    );
  }

  @override
  Future<SongPartsReading> read(int id, Duration position) async =>
      SongPartsReading.fromReply(
        await PlatformBridge.readSongParts(id, _seconds(position)),
      );

  @override
  Future<void> playWhole(int id) => PlatformBridge.playSongPartsWhole(id);

  @override
  Future<void> stop(int id) => PlatformBridge.stopSongParts(id);
}

/// The mpv filters that turn the four pairs into a song at [levels]. A
/// slider sets them again, which mpv does without losing a sample.
@immutable
class MpvPartsMix {
  const MpvPartsMix(this.levels, {this.from});

  final SongLevels levels;

  /// The levels before these, which fade into them.
  final SongLevels? from;

  /// The libavfilter filters it needs.
  static const filters = {'pan', 'aeval', 'alimiter'};

  /// The order the pairs come in.
  static const _pairs = [
    SongPart.other,
    SongPart.vocals,
    SongPart.drums,
    SongPart.bass,
  ];

  /// About 20 ms.
  static const _fadeSamples = 900;

  static double _gain(double level) =>
      math.pow(level.clamp(0.0, 1.0), 1.5).toDouble();

  static String _number(double value) {
    final text = value.toStringAsFixed(5);
    return text.replaceFirst(RegExp(r'\.?0+$'), '');
  }

  String _side(int side) => [
    for (final (index, part) in _pairs.indexed)
      () {
        final channel = index * 2 + side;
        final gain = _gain(levels.of(part));
        final from = this.from;
        if (from == null) return '${_number(gain)}*c$channel';
        final before = _gain(from.of(part));
        final step = _number(gain - before);
        return 'val($channel)*(${_number(before)}+($step)'
            '*min(1,n/$_fadeSamples))';
      }(),
  ].join('+');

  String get spec => [
    // The whole song passes as "other" in the moment before the parts.
    '@mornye_parts_in:format=format=floatp:channels=7.1',
    from == null
        ? '@mornye_parts:lavfi=[pan=stereo|c0=${_side(0)}|c1=${_side(1)}]'
        : "@mornye_parts:lavfi=[aeval=exprs='${_side(0)}|${_side(1)}'"
              ':c=stereo]',
    // Some parts alone can be louder than all of them were. A filter of its
    // own, so it runs on while the levels change.
    '@mornye_parts_limit:lavfi='
        '[alimiter=limit=1:attack=5:release=60:level=0]',
  ].join(',');
}

/// The deck as [MpvSongParts] sees it.
abstract interface class MpvSongPartsPlayer {
  MpvEngine get engine;

  /// The song that is open, or null.
  String? get openSource;
  bool get isPlaying;
  bool get takesSongsApart;

  /// Whether the output's buffer is the deck's to choose.
  bool get ownsBuffer;
  Duration? get songDuration;
  Future<Duration> songPosition();

  /// Sets the filters with [mix] in front, or without one, between other
  /// commands that belong to the same moment. [starting] inside the hook of
  /// a file that loads.
  Future<bool> setPartsMix(
    MpvPartsMix? mix, {
    List<List<String>> before,
    List<List<String>> after,
    bool starting,
  });
}

class _Song {
  _Song(this.id, this.url, this.model);

  final int id;
  final String url;
  final String model;

  /// mpv's numbers of this and of the song's own audio track.
  String? track;
  String? plainTrack;

  /// The channels of the song's own.
  int channels = 0;

  /// The rest of it comes as one part.
  bool whole = false;
}

/// Plays the parts of a song through libmpv: they come as a second audio
/// track of the file that plays, so everything else about it stays as it
/// is. The deck plays the song's own track until the parts are there.
class MpvSongParts {
  MpvSongParts(this._player, this._server);

  final MpvSongPartsPlayer _player;
  final SongPartsServer _server;

  /// A jump waits for its parts up to this many seconds. On a slower
  /// computer the whole song plays until they are there.
  static const _longestWait = 1.5;

  /// Seconds between a level and the ear, with [_packets].
  static const _buffer = '0.08';
  static const _ownBuffer = '0.2';
  static const _packets = 'max_size=4096';
  static const _fileOptions = {
    // The server answers once it has the place.
    'network-timeout': '30',
    // About six seconds, so a jump does not wait for what nobody hears.
    'demuxer-max-bytes': '8388608',
  };
  static const _preparing = Duration(milliseconds: 100);
  static const _watching = Duration(milliseconds: 500);
  static const _fadeStep = Duration(milliseconds: 25);
  static const _fadeEnd = Duration(milliseconds: 300);

  SongPartsOrder _order = currentSongPartsOrder();

  /// The parts that play, those that will take over, and the next song's.
  _Song? _on;
  _Song? _coming;
  _Song? _next;
  String? _queued;
  MpvPartsMix? _mix;

  /// Why this song plays whole.
  SongPartsState? _verdict;
  bool _slow = false;
  double? _lag;
  bool _waiting = false;

  /// Counts the songs and whatever else makes work under way pointless.
  int _revision = 0;
  bool _touched = false;
  bool _shortBuffer = false;
  bool _disposed = false;
  Future<void> _work = Future.value();
  Timer? _timer;
  Timer? _fadeTimer;
  Timer? _fadeEndTimer;
  bool _fadeAgain = false;

  bool get _wanted =>
      _order.model != null &&
      (_order.armed || _order.levels != SongLevels.whole) &&
      _player.takesSongsApart;

  bool get _turnedDown => _order.levels != SongLevels.whole;

  bool _waitsFor(double? lag) =>
      _turnedDown && lag != null && lag <= _longestWait;

  /// True while the player stands still until the parts are there.
  bool get isWaiting => _waiting;

  /// Whether [text], from mpv's log, is about the parts.
  bool isAbout(String text) =>
      text.contains('mornye_parts') ||
      [
        _on,
        _coming,
        _next,
      ].any((song) => song != null && text.contains(song.url));

  /// Runs [work] after what is under way. The parts never fail a song.
  Future<void> _run(Future<void> Function() work) {
    final run = _work.then((_) => work());
    return _work = run.catchError((Object error) {
      _log.w('Song parts: $error');
    });
  }

  void orderChanged() {
    final before = _order;
    _order = currentSongPartsOrder();
    if (_order == before || _disposed) return;
    if ((_order.armed && !before.armed) || _order.model != before.model) {
      // Worth another try.
      _slow = false;
      _verdict = null;
    }
    if (_order.levels != before.levels) _levelsChanged();
    // A model alone changes nothing that plays.
    if (!_wanted && _on == null && _coming == null && _next == null) return;
    _poke();
  }

  void _poke() {
    _timer?.cancel();
    _timer = null;
    if (_disposed) return;
    final revision = _revision;
    unawaited(
      _run(() async {
        if (revision != _revision || _disposed) return;
        try {
          await _step(revision);
        } catch (error) {
          _log.w('Song parts unavailable: $error');
          if (revision == _revision) {
            await _giveUp(SongPartsState.unavailable);
          }
        }
        if (revision != _revision || _disposed) return;
        if (!_wanted || _verdict != null || _player.openSource == null) return;
        final plays = _on?.whole == false && _coming == null;
        if (plays && !_player.isPlaying) return;
        _timer ??= Timer(plays ? _watching : _preparing, _poke);
      }),
    );
  }

  Future<void> _step(int revision) async {
    final source = _player.openSource;
    if (source == null || _verdict != null) return;
    final on = _on;
    final model = _order.model;
    if (!_wanted || model == null) {
      _drop(_coming);
      _drop(_next);
      _coming = _next = null;
      if (on != null && !on.whole) {
        on.whole = true;
        await _server.playWhole(on.id);
      }
      return;
    }
    // Empty while the file still loads.
    if ((await _player.engine.getProperty('seeking')).isEmpty) return;
    // The model hears two channels; a song with more keeps them.
    if (on != null &&
        on.track == null &&
        (!await _find(on) || on.channels > 2)) {
      return _giveUp(SongPartsState.unavailable);
    }
    if (_coming == null && (on == null || on.whole || on.model != model)) {
      final channels = int.tryParse(
        await _player.engine.getProperty('audio-params/channel-count'),
      );
      if (on == null && channels != null && channels > 2) {
        return _giveUp(SongPartsState.unavailable);
      }
      final song = await _start(
        source,
        model,
        position: await _player.songPosition(),
        duration: _player.songDuration ?? Duration.zero,
        ahead: _player.isPlaying,
      );
      if (revision != _revision) return _drop(song);
      _coming = song;
    }
    final song = _coming ?? on!;
    final position = await _player.songPosition();
    if (song == _coming) {
      final reply = await _server.reach(
        song.id,
        position,
        ahead: _player.isPlaying,
      );
      _lag = reply.lag ?? _lag;
      if (revision != _revision) return;
      if (reply.held) return _swap(song, revision);
    }
    final state = (await _server.read(song.id, position)).state;
    if (revision != _revision) return;
    if (state == SongPartsState.slow || state == SongPartsState.unavailable) {
      return _giveUp(state);
    }
    if (song == _on) {
      if (state == SongPartsState.ready) _waiting = false;
      final queued = _queued;
      if (queued != null && _next == null) {
        final next = await _start(queued, model, after: song.id);
        if (revision != _revision || queued != _queued) return _drop(next);
        _next = next;
      }
    }
  }

  Future<_Song> _start(
    String source,
    String model, {
    Duration position = Duration.zero,
    Duration duration = Duration.zero,
    bool ahead = false,
    int? after,
  }) async {
    final (:id, :url) = await _server.start(
      source: source,
      model: model,
      duration: duration,
      position: position,
      ahead: ahead,
      after: after,
    );
    return _Song(id, url, model);
  }

  void _drop(_Song? song) {
    if (song == null) return;
    unawaited(
      _server.stop(song.id).catchError((Object error) {
        _log.w('Closing song parts: $error');
      }),
    );
  }

  /// Finds the number mpv gave the track of [song]. False without one, or
  /// when another track plays although [song] should.
  Future<bool> _find(_Song song) async {
    final engine = _player.engine;
    final count =
        int.tryParse(await engine.getProperty('track-list/count')) ?? 0;
    for (var i = 0; i < count; i++) {
      Future<String> get(String name) =>
          engine.getProperty('track-list/$i/$name');
      if (await get('type') != 'audio') continue;
      if (await get('external') != 'yes') {
        if (song.plainTrack != null) continue;
        song.plainTrack = await get('id');
        song.channels = int.tryParse(await get('demux-channel-count')) ?? 0;
      } else if (await get('external-filename') == song.url) {
        song.track = await get('id');
      }
    }
    final track = song.track;
    if (track == null || song.plainTrack == null) return false;
    return song != _on || await engine.getProperty('aid') == track;
  }

  /// The small packets of the parts, which would hold a level back.
  Future<void> _usePackets() async {
    if (_touched) return;
    _touched = true;
    await _player.engine.command(const [
      'change-list',
      'demuxer-lavf-o',
      'append',
      _packets,
    ]);
  }

  Future<void> _swap(_Song song, int revision) async {
    final engine = _player.engine;
    if (song.track == null) {
      await _usePackets();
      for (final MapEntry(:key, :value) in _fileOptions.entries) {
        await engine.setProperty('file-local-options/$key', value);
      }
      if (revision != _revision) return;
      await engine.command(['audio-add', song.url, 'auto']);
      if (revision != _revision) return;
      if (!await _find(song)) return _giveUp(SongPartsState.unavailable);
    }
    final track = song.track!;
    final buffer = _player.ownsBuffer && !_shortBuffer;
    _shortBuffer |= buffer;
    if (revision != _revision) return;
    final before = _on;
    final mix = MpvPartsMix(_order.levels);
    final set = await _player.setPartsMix(
      mix,
      before: [
        if (buffer) const ['set', 'audio-buffer', _buffer],
      ],
      after: [
        ['set', 'aid', track],
        // libmpv up to 0.40 reads a new track from its start otherwise.
        const ['seek', '0', 'relative+exact'],
      ],
    );
    if (revision != _revision) return;
    _mix = mix;
    _on = song;
    _coming = null;
    if (!set || await engine.getProperty('aid') != track) {
      _drop(before);
      return _giveUp(SongPartsState.unavailable);
    }
    if (before != null) await _forget(before);
    if (mix.levels != _order.levels) _levelsChanged();
  }

  Future<void> _forget(_Song song) async {
    final track = song.track;
    if (track != null) {
      await _player.engine.command(['audio-remove', track]);
    }
    _drop(song);
  }

  /// Plays the song's own track.
  Future<void> _playPlain() async {
    final on = _on;
    _on = null;
    _waiting = false;
    if (on == null && _mix == null) return;
    _mix = null;
    await _player.setPartsMix(
      null,
      before: [
        if (on != null) ['set', 'aid', on.plainTrack ?? '1'],
      ],
    );
  }

  Future<void> _giveUp(SongPartsState verdict) async {
    _log.i('This song plays whole: ${verdict.name}');
    _verdict = verdict;
    _slow |= verdict == SongPartsState.slow;
    final songs = [_on, _coming];
    _drop(_next);
    _coming = _next = null;
    await _playPlain();
    for (final song in songs) {
      if (song != null) await _forget(song);
    }
  }

  /// mpv refused the filters or the track of the parts.
  void failed() {
    if (_on == null && _coming == null) return;
    final revision = _revision;
    unawaited(
      _run(() async {
        if (revision == _revision && _verdict == null) {
          await _giveUp(SongPartsState.unavailable);
        }
      }),
    );
  }

  /// A slider moves faster than anybody hears: one step each [_fadeStep].
  void _levelsChanged() {
    if (_on == null || _on!.whole) return;
    if (_fadeTimer != null) {
      _fadeAgain = true;
      return;
    }
    _fadeTimer = Timer(_fadeStep, () {
      _fadeTimer = null;
      if (_fadeAgain) {
        _fadeAgain = false;
        _levelsChanged();
      }
    });
    _fadeEndTimer?.cancel();
    _fadeEndTimer = Timer(_fadeEnd, _setLevels);
    _setLevels(fade: true);
  }

  /// Without [fade] the same levels again, or a jump would hear the fade
  /// once more.
  void _setLevels({bool fade = false}) {
    final on = _on;
    final before = _mix;
    if (_disposed || on == null || on.whole || before == null) return;
    final levels = _order.levels;
    if (fade && levels == before.levels) return;
    final mix = MpvPartsMix(levels, from: fade ? before.levels : null);
    _mix = mix;
    unawaited(
      _player.setPartsMix(mix).then((set) {
        if (!set) failed();
      }),
    );
  }

  /// Lets the engine [jump] to [position].
  Future<void> seek(Duration position, Future<void> Function() jump) async {
    if (_on == null) {
      // A swap under way was for another place.
      if (_wanted) _revision++;
      await jump();
      if (_wanted) _poke();
      return;
    }
    var jumped = false;
    Object? failure;
    StackTrace? trace;
    Future<void> go() async {
      jumped = true;
      try {
        await jump();
      } catch (error, stack) {
        (failure, trace) = (error, stack);
      }
    }

    await _run(() async {
      final on = _on;
      if (on == null) return go();
      if (on.whole || _waitsFor(_lag)) {
        _waiting = !on.whole;
        await go();
        await _server.reach(on.id, position, ahead: false);
        return;
      }
      final reply = await _server.reach(
        on.id,
        position,
        ahead: _player.isPlaying,
      );
      if (!reply.held && _coming == null) {
        await _playPlain();
        _coming = on;
      }
      return go();
    });
    if (!jumped) await go();
    if (failure case final error?) Error.throwWithStackTrace(error, trace!);
    _poke();
  }

  Map<String, String> _asFile(_Song song) => {
    ..._fileOptions,
    'audio-files': defaultTargetPlatform == TargetPlatform.windows
        ? song.url
        : song.url.replaceAll(':', r'\:'),
  };

  /// Options for opening [source]. A song that starts with parts turned
  /// down waits for them, where that takes only a moment.
  Future<Map<String, String>> opening(String source) async {
    final model = _order.model;
    if (!_wanted || model == null || _slow || !_waitsFor(_lag)) return const {};
    var options = const <String, String>{};
    final revision = _revision;
    await _run(() async {
      final song = await _start(source, model);
      if (revision != _revision) return _drop(song);
      final mix = MpvPartsMix(_order.levels);
      await _usePackets();
      if (_player.ownsBuffer && !_shortBuffer) {
        _shortBuffer = true;
        await _player.engine.setProperty('audio-buffer', _buffer);
      }
      if (!await _player.setPartsMix(mix) || revision != _revision) {
        return _drop(song);
      }
      _mix = mix;
      _on = song;
      options = _asFile(song);
    });
    return options;
  }

  /// The song is open.
  void opened() {
    if (_slow) _verdict = SongPartsState.slow;
    if (_wanted) _poke();
  }

  void playingChanged() {
    if (_on != null || _coming != null) _poke();
  }

  /// [source] follows without a gap.
  void queued(String? source) {
    _queued = source;
    _drop(_next);
    _next = null;
    if (source != null && _wanted) _poke();
  }

  /// The queued song begins. Inside mpv's hook, which nothing else may wait
  /// for.
  Future<void> nextStarts() async {
    _revision++;
    final songs = [_on, _coming];
    final next = _next;
    _on = _coming = _next = null;
    _queued = null;
    _waiting = false;
    _verdict = _slow ? SongPartsState.slow : null;
    try {
      if (next != null && _wanted && !_slow) {
        final reply = await _server.reach(next.id, Duration.zero, ahead: false);
        if (reply.held || _waitsFor(reply.lag)) {
          _on = next;
        } else {
          _coming = next;
        }
      } else {
        _drop(next);
      }
      if (_on case final on?) {
        for (final MapEntry(:key, :value) in _asFile(on).entries) {
          await _player.engine.setProperty('file-local-options/$key', value);
        }
      }
    } catch (error) {
      _log.w('The next song plays whole: $error');
      _on = null;
      _drop(next);
    }
    final mix = _on == null ? null : MpvPartsMix(_order.levels);
    if (_touched) await _player.engine.setProperty('aid', 'auto');
    if (mix != null || _mix != null) {
      _mix = mix;
      await _player.setPartsMix(mix, starting: true);
    }
    songs.forEach(_drop);
  }

  /// The song is closed, or about to be opened again.
  Future<void> closed() async {
    _revision++;
    _timer?.cancel();
    _timer = null;
    _fadeTimer?.cancel();
    _fadeTimer = null;
    _fadeEndTimer?.cancel();
    _fadeAgain = false;
    [_on, _coming, _next].forEach(_drop);
    _on = _coming = _next = null;
    _queued = null;
    _verdict = null;
    _waiting = false;
    if (!_touched) return;
    await _player.engine.setProperty('aid', 'auto');
    if (_shortBuffer && !_wanted) {
      _shortBuffer = false;
      if (_player.ownsBuffer) {
        await _player.engine.setProperty('audio-buffer', _ownBuffer);
      }
    }
    if (_mix != null) {
      _mix = null;
      await _player.setPartsMix(null);
    }
  }

  Future<SongPartsReading> read() async {
    if (!_wanted || _player.openSource == null) return SongPartsReading.off;
    if (_verdict case final verdict?) return SongPartsReading(verdict);
    final on = _on;
    if (on == null || on.whole) {
      return const SongPartsReading(SongPartsState.preparing);
    }
    try {
      return await _server.read(on.id, await _player.songPosition());
    } catch (_) {
      // The next step says why.
      return const SongPartsReading(SongPartsState.preparing);
    }
  }

  Future<void> dispose() async {
    await closed();
    _disposed = true;
  }
}
