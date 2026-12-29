import 'dart:async';

import 'package:mornye/services/audio_analysis_jobs.dart';
import 'package:mornye/services/ffmpeg_support.dart';
import 'package:mornye/services/platform_bridge.dart';

/// A timeout requests cancellation. Only session completion releases the PCM.
Future<({int id, Future<bool> completed})> startPcmWindow(
  List<String> arguments,
  Duration timeout,
) async {
  final session = await FFmpegExecution.start(arguments);
  final timer = Timer(
    timeout,
    () => unawaited(FFmpegExecution.cancel(session.id)),
  );
  return (
    id: session.id,
    completed: session.completed
        .then((result) => result.success)
        .whenComplete(timer.cancel),
  );
}

extension MonoPcmDecoder on AudioAnalysisJobs<bool> {
  /// Windowed analysis supplies its own seek precision. Haptics decodes from
  /// the beginning without seeking, including on non-seekable documents.
  Future<bool> decodeMonoPcm(
    String input,
    String output, {
    required num seconds,
    required int sampleRate,
    String? offset,
  }) => run([
    '-hide_banner',
    '-loglevel',
    'error',
    '-nostdin',
    '-y',
    '-threads',
    '1',
    if (offset != null) ...['-filter_threads', '1', '-ss', offset],
    '-i',
    input,
    '-t',
    '$seconds',
    '-vn',
    '-sn',
    '-dn',
    '-ac',
    '1',
    '-ar',
    '$sampleRate',
    '-c:a',
    'pcm_s16le',
    '-f',
    's16le',
    output,
  ]);
}

/// Owns only the native requests of one analyzer, independently of its
/// serialized decode sessions.
class NativeAnalysisRequests {
  final _active = <String>{};

  Future<Map<String, dynamic>> run(
    String id,
    Map<String, dynamic> request,
  ) async {
    _active.add(id);
    try {
      return await PlatformBridge.runNativeDataJob(request, requestId: id);
    } finally {
      _active.remove(id);
    }
  }

  void cancel() {
    for (final id in _active) {
      unawaited(_cancel(id));
    }
  }

  Future<void> _cancel(String id) async {
    try {
      await PlatformBridge.cancelNativeDataJob(id);
    } catch (_) {
      // Completion still owns temporary file cleanup.
    }
  }
}
