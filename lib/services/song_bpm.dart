import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show MissingPluginException;
import 'package:mornye/services/audio_analysis_jobs.dart';
import 'package:mornye/services/ffmpeg_support.dart' show FFmpegExecution;
import 'package:mornye/services/pcm_analysis.dart';
import 'package:mornye/services/platform_bridge.dart';
import 'package:mornye/services/song_feature_analyzer.dart';
import 'package:mornye/services/song_tempo_estimate.dart';
import 'package:mornye/services/song_value_store.dart';
import 'package:mornye/utils/file_access.dart'
    show isContentUri, isCueVirtualPath;
import 'package:mornye/utils/int_utils.dart';
import 'package:mornye/utils/logger.dart';
import 'package:path_provider/path_provider.dart';

/// The slowest and fastest tempo a song can be said to have.
const int minSongBpm = 20, maxSongBpm = 400;

/// The songs whose tempo the listener tapped, in whole beats a minute.
class SongBpmStore extends SongValueStore<int> {
  SongBpmStore({super.read, super.write}) : super(backupKey);

  static final instance = SongBpmStore();

  /// The name of [exportJson]'s entry in the app's backup.
  static const backupKey = 'song_bpm_v1';

  @override
  Object encodeValue(int value) => value;

  @override
  int? decodeValue(Object? json) =>
      json is int && json >= minSongBpm && json <= maxSongBpm ? json : null;
}

/// The file or Android document a song at [source] can be measured from, given
/// the path the player [opened]; null for a stream and a part of a CUE file.
String? measurableSongPath(String source, {String? opened}) {
  if (isCueVirtualPath(source)) return null;
  if (isContentUri(source)) return source;
  final path = opened == null || opened.isEmpty ? source : opened;
  return path.contains('://') && !isContentUri(path) ? null : path;
}

/// Reads a song's tempo from its tags, else measures it from three short
/// parts of the song. All are read side by side, as someone is waiting for
/// the answer. The decoded sound is deleted at once.
class SongBpmMeter {
  SongBpmMeter({
    Future<int?> Function(String path)? readTag,
    Future<int?> Function(String path, Duration? duration)? measure,
  }) : _readTag = readTag ?? _tagOf,
       _measureOverride = measure;

  /// Weaker pulses are more often noise than a beat to follow.
  static const _minimumStrength = 0.08;
  static const _parts = 3;
  static const _kept = 100;

  final Future<int?> Function(String path) _readTag;
  final Future<int?> Function(String path, Duration? duration)?
  _measureOverride;
  final _log = AppLogger('SongBpm');
  final _answers = <String, Future<int?>>{};

  /// The song being measured, and which request that is.
  String? _measuring;
  int _request = 0;
  final _jobs = [
    for (var i = 0; i < _parts; i++)
      AudioAnalysisJobs<bool>(
        start: SongFeatureAnalyzer.startWindow,
        cancel: FFmpegExecution.cancel,
      ),
  ];

  /// The tempo of the song at [path], a file or an Android document, in
  /// whole beats a minute; null when it has no steady beat or no sound the
  /// app can read. A tempo found is kept while the app runs. Asking for
  /// another song ends the measuring of the last one, which answers null.
  Future<int?> bpmOf(String path, {Duration? duration}) {
    if (_answers[path] case final answer?) return answer;
    _stopMeasuring();
    _answers.remove(_measuring);
    _measuring = path;
    final request = ++_request;
    final answer = _find(path, duration).then((bpm) {
      if (request == _request) {
        _measuring = null;
        if (bpm == null) _answers.remove(path);
      }
      return bpm;
    });
    _answers[path] = answer;
    if (_answers.length > _kept) _answers.remove(_answers.keys.first);
    return answer;
  }

  Future<int?> _find(String path, Duration? duration) async {
    final request = _request;
    final measured = (_measureOverride ?? _measure)(path, duration);
    final tagged = await _readTag(path);
    if (tagged == null) return measured;
    if (request == _request) _stopMeasuring();
    return tagged;
  }

  void _stopMeasuring() {
    for (final jobs in _jobs) {
      jobs.invalidate();
    }
  }

  void dispose() {
    for (final jobs in _jobs) {
      jobs.dispose();
    }
  }

  static Future<int?> _tagOf(String path) async {
    try {
      final tags = await PlatformBridge.readFileMetadata(path);
      final bpm = readPositiveInt(tags['bpm']);
      return bpm != null && bpm >= minSongBpm && bpm <= maxSongBpm ? bpm : null;
    } on Object {
      // Without readable tags the sound itself is measured.
      return null;
    }
  }

  /// Where the parts start, in seconds, past most intros.
  static List<double> _offsets(Duration? duration) {
    final seconds = (duration?.inMilliseconds ?? 0) / 1000;
    if (seconds <= 0) return const [30, 75, 120];
    const length = songTempoWindowSeconds;
    if (seconds < length * 2) return const [0];
    return [
      for (final share in const [0.2, 0.45, 0.75]) seconds * share,
    ];
  }

  Future<int?> _measure(String path, Duration? duration) async {
    Directory? work;
    Future<Uint8List?> decode(int index, double offset) async {
      final part = File('${work!.path}/part$index.pcm');
      final decoded = await _jobs[index].decodeMonoPcm(
        path,
        part.path,
        offset: offset.toStringAsFixed(3),
        seconds: songTempoWindowSeconds,
        sampleRate: songTempoSampleRate,
      );
      // A later part may only have started past the end.
      return decoded && await part.exists() ? part.readAsBytes() : null;
    }

    try {
      final request = _request;
      work = await (await getTemporaryDirectory()).createTemp('song-bpm-');
      if (request != _request) return null;
      final parts = [
        ...(await Future.wait([
          for (final (index, offset) in _offsets(duration).indexed)
            decode(index, offset),
        ])).nonNulls,
      ];
      if (parts.isEmpty) return null;
      final tempo = await compute(estimateSongTempo, parts);
      return tempo == null || tempo.strength < _minimumStrength
          ? null
          : tempo.bpm.round();
    } on AudioAnalysisCancelled {
      // Another song plays now.
      return null;
    } on MissingPluginException {
      // No decoder on this host.
      return null;
    } on Object catch (error) {
      _log.w('The tempo could not be measured (${error.runtimeType})');
      return null;
    } finally {
      try {
        if (work != null && await work.exists()) {
          await work.delete(recursive: true);
        }
      } on FileSystemException {
        // The OS clears the temporary directory.
      }
    }
  }
}
