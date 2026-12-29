import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:mornye/models/automix_options.dart';
import 'package:mornye/services/audio_analysis_jobs.dart';
import 'package:mornye/services/automix_analysis.dart';
import 'package:mornye/services/ffmpeg_support.dart';
import 'package:mornye/services/pcm_analysis.dart';
import 'package:mornye/utils/logger.dart';

/// Only short head/tail windows are decoded. Summaries are bounded in memory;
/// raw PCM is deleted immediately and is never added to the user's library.
class AutoMixAnalyzer {
  static const windowSeconds = 24.0;
  final _log = AppLogger('AutoMixAnalyzer');
  final _cache = <String, AutoMixBeatGrid>{};
  final _jobs = AudioAnalysisJobs<bool>(
    start: (arguments) =>
        startPcmWindow(arguments, const Duration(seconds: 20)),
    cancel: FFmpegExecution.cancel,
  );
  int _generation = 0;
  final _nativeRequests = NativeAnalysisRequests();

  void cancel() {
    _generation++;
    _jobs.invalidate();
    _nativeRequests.cancel();
  }

  void dispose() {
    _generation++;
    _jobs.dispose();
    _nativeRequests.cancel();
    _cache.clear();
  }

  /// Retry nearby windows only when the first grid is uncertain. Agreement
  /// with its tempo and phase is required before extrapolating back into the
  /// actual transition window, so a later tempo change cannot move its cue.
  /// [matching] sets how uncertain the nearby window itself may be.
  Future<AutoMixBeatGrid?> analyzeTransition(
    String path, {
    double offset = 0,
    AutoMixMatching matching = AutoMixMatching.standard,
  }) async {
    final generation = _generation;
    final first = await analyze(path, offset: offset);
    if (generation != _generation) return null;
    if (first == null || first.reliable) return first;
    if (first.bpm < 60 || first.bpm > 180 || first.confidence < 0.25) {
      return first;
    }
    final attempted = <double>{offset};
    for (final distance in [6.0, 12.0]) {
      final nearby = offset > 0
          ? (offset - distance).clamp(0.0, offset)
          : distance;
      if (!attempted.add(nearby)) continue;
      final candidate = await analyze(path, offset: nearby);
      if (generation != _generation) return null;
      if (candidate == null || !candidate.confirms(matching)) continue;
      if ((candidate.bpm / first.bpm - 1).abs() > 0.02) continue;
      final phase = candidate.phase + nearby - offset;
      // Check both edges. A coincident first beat with a drifting tempo must
      // not be promoted to a reliable grid across the rest of the window.
      double errorAt(double time) {
        final predicted =
            phase +
            ((time - phase) / candidate.period).round() * candidate.period;
        final measured =
            first.phase +
            ((time - first.phase) / first.period).round() * first.period;
        final difference = predicted - measured;
        return (difference - (difference / first.period).round() * first.period)
            .abs();
      }

      if (errorAt(first.phase) > 0.04 ||
          errorAt(first.beatAtOrAfter(windowSeconds - 1)) > 0.04) {
        continue;
      }
      _log.d('AutoMix recovered a consistent beat grid from a nearby window');
      return AutoMixBeatGrid(
        bpm: candidate.bpm,
        phase: phase,
        confidence: candidate.confidence,
        firstSound: first.firstSound,
        confirmed: true,
      );
    }
    return first;
  }

  Future<AutoMixBeatGrid?> analyze(String path, {double offset = 0}) async {
    final generation = _generation;
    Directory? work;
    try {
      final stat = await File(path).stat();
      if (stat.type != FileSystemEntityType.file) {
        _log.w('AutoMix beat analysis unavailable: input is not a file');
        return null;
      }
      final key =
          '$path:${stat.size}:${stat.modified.microsecondsSinceEpoch}:$offset';
      final cached = _cache.remove(key);
      if (cached != null) {
        _cache[key] = cached;
        return cached;
      }
      if (generation != _generation) return null;
      work = await (await getTemporaryDirectory()).createTemp('automix-');
      final output = File('${work.path}/window.pcm');
      final success = await _jobs.decodeMonoPcm(
        path,
        output.path,
        offset: offset.toStringAsFixed(6),
        seconds: windowSeconds,
        sampleRate: 11025,
      );
      if (generation != _generation) return null;
      if (!success) {
        _log.w('AutoMix beat analysis unavailable: native decoding failed');
        return null;
      }
      final window = await output.stat();
      if (window.type != FileSystemEntityType.file) {
        _log.w('AutoMix beat analysis unavailable: decoded window is missing');
        return null;
      }
      if (window.size > 11025 * 2 * 25) {
        _log.w(
          'AutoMix beat analysis unavailable: decoded window exceeds limit',
        );
        return null;
      }
      late final AutoMixBeatGrid grid;
      try {
        final result = await _nativeRequests.run('automix-${work.path}', {
          'operation': 'automix',
          'path': output.path,
        });
        double field(String key) {
          final value = (result[key] as num).toDouble();
          if (!value.isFinite) throw StateError('Invalid AutoMix beat grid');
          return value;
        }

        grid = AutoMixBeatGrid(
          bpm: field('bpm'),
          phase: field('phase'),
          confidence: field('confidence'),
          firstSound: field('first_sound'),
        );
      } on MissingPluginException {
        grid = await compute(analyzeAutoMixPcm, await output.readAsBytes());
      }
      if (generation != _generation) return null;
      _cache[key] = grid;
      while (_cache.length > 16) {
        _cache.remove(_cache.keys.first);
      }
      return grid;
    } on AudioAnalysisCancelled {
      return null;
    } on Object catch (error) {
      if (generation != _generation) return null;
      // Unsupported/corrupt input must not interrupt ordinary playback.
      _log.w('AutoMix beat analysis unavailable (${error.runtimeType})');
      return null;
    } finally {
      if (work != null && await work.exists()) {
        await work.delete(recursive: true);
      }
    }
  }
}
