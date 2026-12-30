import 'package:mornye/services/audio_analysis_jobs.dart';
import 'package:mornye/services/ffmpeg_support.dart';
import 'package:mornye/services/network_audio_analysis_input.dart';
import 'package:mornye/services/pcm_analysis.dart';
import 'package:mornye/services/platform_bridge.dart';
import 'package:mornye/services/playback_clip.dart';
import 'package:mornye/services/song_feature_analyzer.dart';
import 'package:mornye/services/word_timing/word_times.dart';
import 'package:mornye/utils/file_access.dart' show isCueVirtualPath;
import 'package:mornye/utils/lyrics_parser.dart';
import 'package:path_provider/path_provider.dart';

/// What to listen to, and the lyrics that are sung in it.
class WordTimingRequest {
  const WordTimingRequest({
    required this.source,
    required this.lyrics,
    this.duration,
    this.shift = Duration.zero,
  });

  final String source;
  final ParsedLyrics lyrics;
  final Duration? duration;

  /// How much later than its lyrics say the song is sung, as the person set
  /// it for this song. The answer keeps the lyrics' own clock.
  final Duration shift;

  /// The lines as the native job takes them.
  List<Map<String, Object>> toLines() {
    final lines = lyrics.lines;
    int at(Duration time) =>
        (time + shift).inMilliseconds.clamp(0, 1 << 40).toInt();
    return [
      for (final (index, line) in lines.indexed)
        {
          'start': at(line.time),
          'end': at(_endOf(index)),
          'words': wordTimingParts(line.text),
        },
    ];
  }

  Duration _endOf(int index) {
    final line = lyrics.lines[index];
    final end = line.end;
    if (end != null && end > line.time) return end;
    for (final next in lyrics.lines.skip(index + 1)) {
      if (next.time > line.time) return next.time;
    }
    final last = line.time + const Duration(seconds: 12);
    final length = duration;
    return length != null && length > line.time && length < last
        ? length
        : last;
  }
}

/// Listens to a song and finds when each word of its lyrics is sung. All of
/// it stays on this device; the decoded sound is deleted at once.
class SongWordTimer {
  static const _sampleRate = 16000;
  static const _maxSeconds = 3600;

  final _decoding = AudioAnalysisJobs<bool>(
    start: (arguments) => SongFeatureAnalyzer.startWindow(
      arguments,
      timeout: const Duration(minutes: 3),
    ),
    cancel: FFmpegExecution.cancel,
  );
  final _native = NativeAnalysisRequests();
  final _network = NetworkAudioAnalysisInput();
  final _cue = CueClipResolver(PlatformBridge.parseCueSheet);
  int _generation = 0;
  int _serial = 0;

  /// Stops the song being heard; its [time] throws [AudioAnalysisCancelled].
  void cancel() {
    _generation++;
    _decoding.invalidate();
    _native.cancel();
    _network.cancel();
  }

  void dispose() {
    cancel();
    _decoding.dispose();
  }

  /// The word times of [request], heard with the [model] file. Without a
  /// [language] the languages of the model are compared.
  Future<WordTimes> time(
    WordTimingRequest request, {
    required String model,
    String? language,
  }) async {
    final generation = _generation;
    void checkpoint() {
      if (generation != _generation) throw const AudioAnalysisCancelled();
    }

    Future<WordTimes> hear(String path, [PlaybackClip? clip]) async {
      final work = await (await getTemporaryDirectory()).createTemp(
        'word-timing-',
      );
      try {
        checkpoint();
        final sound = '${work.path}/song.pcm';
        final end = clip?.end;
        final length = clip == null || end == null
            ? _maxSeconds
            : ((end - clip.start).inMilliseconds / 1000).clamp(0, _maxSeconds);
        final decoded = await _decoding.decodeMonoPcm(
          path,
          sound,
          seconds: length,
          sampleRate: _sampleRate,
          offset: clip == null || clip.start == Duration.zero
              ? null
              : (clip.start.inMilliseconds / 1000).toStringAsFixed(3),
        );
        checkpoint();
        if (!decoded) throw const FormatException('Could not decode the song');
        final answer = await _native.run('word-timing-${_serial++}', {
          'operation': 'time_lyrics_words',
          'model': model,
          'path': sound,
          'language': ?language,
          'lines': request.toLines(),
        });
        checkpoint();
        return _read(answer, request);
      } catch (_) {
        checkpoint();
        rethrow;
      } finally {
        await work.delete(recursive: true);
      }
    }

    final source = request.source;
    if (NetworkAudioAnalysisInput.isNetwork(source)) {
      return _network.withFile(source, hear);
    }
    if (isCueVirtualPath(source)) {
      final track = await _cue.resolve(source);
      checkpoint();
      if (track == null) throw const FormatException('No such CUE track');
      return hear(track.audioSource, track.clip);
    }
    return hear(source);
  }

  static WordTimes _read(
    Map<String, dynamic> answer,
    WordTimingRequest request,
  ) {
    final lines = answer['lines'];
    if (lines is! List || lines.length != request.lyrics.lines.length) {
      throw StateError('Invalid word times');
    }
    final shift = request.shift.inMilliseconds;
    return WordTimes([
      for (final line in lines)
        line is List
            ? [
                for (final time in line)
                  ((time as num).toInt() - shift).clamp(0, 1 << 40).toInt(),
              ]
            : null,
    ]);
  }
}
