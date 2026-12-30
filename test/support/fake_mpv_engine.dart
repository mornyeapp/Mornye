import 'dart:async';

import 'package:mornye/services/media_kit_playback_deck.dart';

/// An in-memory libmpv for `MediaKitPlaybackDeck` tests on any host.
class FakeMpvEngine implements MpvEngine, MpvPlaylistEngine {
  final calls = <List<String>>[];
  final properties = <String, String>{};
  final completedEvents = StreamController<bool>.broadcast();
  final durationEvents = StreamController<Duration>.broadcast();
  final sampleRateEvents = StreamController<int>.broadcast();
  final errorEvents = StreamController<MpvLogError>.broadcast();
  final outputNoteEvents = StreamController<MpvOutputNote>.broadcast();
  @override
  Duration position = Duration.zero;
  double volume = 100;

  /// Duration reported when a source opens, or an error line instead.
  Duration? openDuration = const Duration(seconds: 90);
  int? openSampleRate;
  MpvLogError? openError;
  Completer<void>? openBarrier;
  Completer<void>? reloadBarrier;
  bool rejectFilters = false;

  /// The device refuses exclusive access: a source opened while
  /// `audio-exclusive` is on reports its duration, then loses its audio.
  bool refuseExclusive = false;
  bool disposed = false;
  String? queuedSource;
  Future<void> Function()? queuedStart;
  bool failAppend = false;

  @override
  Future<void> appendNext(
    String source,
    Future<void> Function() onStarting,
  ) async {
    calls.add(['append', source]);
    if (failAppend) throw StateError('Playlist rejected');
    queuedSource = source;
    queuedStart = onStarting;
  }

  @override
  Future<void> clearNext() async {
    calls.add(['clearNext']);
    queuedSource = null;
    queuedStart = null;
  }

  /// Moves to the queued song. mpv reports `seeking` until the song's first
  /// audio is ready; [started] false leaves it there for [finishStart].
  Future<void> advance({bool started = true}) async {
    final start = queuedStart;
    queuedStart = null;
    queuedSource = null;
    position = Duration.zero;
    properties.remove('seeking');
    await start?.call();
    properties['seeking'] = 'yes';
    durationEvents.add(openDuration!);
    if (started) finishStart();
  }

  void finishStart() => properties['seeking'] = 'no';

  @override
  Stream<bool> get completed => completedEvents.stream;
  @override
  Stream<Duration> get duration => durationEvents.stream;
  @override
  Stream<int> get sampleRate => sampleRateEvents.stream;
  @override
  Stream<MpvLogError> get errors => errorEvents.stream;
  @override
  Stream<MpvOutputNote> get outputNotes => outputNoteEvents.stream;

  @override
  Future<void> open(
    String source, {
    Map<String, String> options = const {},
  }) async {
    calls.add(['open', source]);
    for (final MapEntry(:key, :value) in options.entries) {
      calls.add(['option', key, value]);
    }
    if (options['audio-files'] case final file?) {
      _addTrack(file.replaceAll(r'\:', ':'));
      properties['aid'] = '2';
    }
    if (openBarrier case final barrier?) await barrier.future;
    scheduleMicrotask(() {
      if (openError case final error?) {
        errorEvents.add(error);
      } else {
        if (openDuration case final value?) durationEvents.add(value);
        if (openSampleRate case final rate?) sampleRateEvents.add(rate);
      }
      if (refuseExclusive &&
          (properties['audio-exclusive'] == 'yes' ||
              (properties['audio-device'] ?? '').startsWith('alsa/'))) {
        errorEvents
          ..add((
            prefix: 'ao',
            text: "Failed to initialize audio driver 'wasapi'",
          ))
          ..add((
            prefix: 'cplayer',
            text: 'Could not open/initialize audio device -> no sound.',
          ));
      }
    });
  }

  @override
  Future<void> play() async => calls.add(['play']);
  @override
  Future<void> pause() async => calls.add(['pause']);
  @override
  Future<void> seek(Duration position) async {
    calls.add(['seek', '${position.inMilliseconds}']);
    this.position = position;
  }

  @override
  Future<void> stop() async => calls.add(['stop']);
  @override
  Future<void> setVolume(double volume) async => this.volume = volume;
  @override
  Future<void> setSpeed(double speed) async => calls.add(['speed', '$speed']);

  /// libavfilter filters this libmpv lacks; mpv rejects `lavfi-NAME`.
  Set<String> missingFilters = {};

  @override
  Future<int> setProperty(String name, String value) async {
    calls.add(['set', name, value]);
    if (name == 'af') {
      if (missingFilters.any((filter) => value.contains('lavfi-$filter'))) {
        return -9;
      }
      if (rejectFilters && value.startsWith('@mornye_format')) return -7;
    }
    properties[name] = value;
    if (name == 'volume') volume = double.parse(value);
    return 0;
  }

  @override
  Future<String> getProperty(String name) async => properties[name] ?? '';

  @override
  Future<void> command(List<String> args) async {
    calls.add(['command', ...args]);
    if (args.first == 'ao-reload') await reloadBarrier?.future;
    if (args.first == 'audio-add' && !refuseTracks) _addTrack(args[1]);
    if (args.first == 'audio-remove') {
      tracks.remove(int.parse(args[1]));
      _describeTracks();
    }
  }

  @override
  Future<int> commands(List<List<String>> commands) async {
    calls.add(['commands', for (final command in commands) command.join(' ')]);
    var result = 0;
    for (final command in commands) {
      if (command.first != 'set') continue;
      final code = await setProperty(command[1], command[2]);
      if (code < 0) result = code;
    }
    return result;
  }

  /// The audio tracks added to the song's own, by their numbers.
  final tracks = <int, String>{};
  bool refuseTracks = false;

  void _addTrack(String url) {
    tracks[2 + tracks.length] = url;
    _describeTracks();
  }

  /// The channels of the song's own track.
  int channels = 2;

  void _describeTracks() {
    properties['track-list/count'] = '${tracks.length + 1}';
    for (final (index, id) in [1, ...tracks.keys].indexed) {
      properties['track-list/$index/type'] = 'audio';
      properties['track-list/$index/id'] = '$id';
      properties['track-list/$index/demux-channel-count'] = '$channels';
      properties['track-list/$index/external'] = id == 1 ? 'no' : 'yes';
      properties['track-list/$index/external-filename'] = tracks[id] ?? '';
    }
  }

  @override
  Future<void> dispose() async {
    disposed = true;
    await completedEvents.close();
    await durationEvents.close();
    await sampleRateEvents.close();
    await errorEvents.close();
    await outputNoteEvents.close();
  }

  Iterable<List<String>> get filterWrites =>
      calls.where((call) => call[0] == 'set' && call[1] == 'af');
}
