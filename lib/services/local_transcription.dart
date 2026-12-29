import 'dart:async';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:http/http.dart' as http;
import 'package:mornye/services/audiobooks/audiobook_probe.dart';
import 'package:mornye/services/ffmpeg_support.dart';
import 'package:mornye/services/spoken_transcript.dart';
import 'package:mornye/utils/lyrics_parser.dart';
import 'package:path_provider/path_provider.dart';
import 'package:whisper_ggml_plus/whisper_ggml_plus.dart';

/// A multilingual quantized model, installed only by an explicit download.
class LocalSpeechModel {
  LocalSpeechModel({Future<Directory> Function()? root})
    : _root = root ?? getApplicationSupportDirectory;

  static const size = 59707625;
  static const checksum =
      '422f1ae452ade6f30a004d7e5c6a43195e4433bc370bf23fac9cc591f01a8898';
  static const name = 'ggml-base-q5_1.bin';

  // The recognizer uses only the downloaded model. Native release bundles
  // leave out the plugin's optional voice activity detector.
  static TranscribeRequest request(String path) => TranscribeRequest(
    audio: path,
    language: 'auto',
    threads: Platform.numberOfProcessors.clamp(1, 4),
    vadMode: WhisperVadMode.disabled,
    // The native JSON decoder requires a string even with VAD disabled.
    vadModelPath: '',
  );

  static final url = Uri.https(
    'huggingface.co',
    '/ggerganov/whisper.cpp/resolve/main/$name',
  );
  final Future<Directory> Function() _root;
  late final Future<File> file = _resolveFile();

  Future<File> _resolveFile() async {
    final model = File('${(await _root()).path}/$name');
    // Only once, before any job can start writing to this path. An interrupted
    // process may have left most of the model on disk.
    final partial = File('${model.path}.part');
    if (await partial.exists()) await partial.delete();
    return model;
  }

  Future<bool> get installed async {
    final model = await file;
    return await model.exists() && await model.length() == size;
  }

  Future<void> remove() async {
    final model = await file;
    if (await model.exists()) await model.delete();
  }

  Future<void> download(
    http.Client client,
    void Function(double) progress, {
    bool Function()? cancelled,
  }) async {
    final target = await file;
    await target.parent.create(recursive: true);
    final partial = File('${target.path}.part');
    try {
      final response = await client
          .send(http.Request('GET', url))
          .timeout(const Duration(seconds: 45));
      if (response.statusCode != 200) {
        await response.stream.listen(null).cancel();
        throw const HttpException('Model download failed');
      }
      var received = 0;
      final sink = partial.openWrite();
      try {
        await sink.addStream(
          response.stream.timeout(const Duration(seconds: 45)).map((bytes) {
            received += bytes.length;
            if (received > size) throw const FormatException();
            progress(received / size);
            return bytes;
          }),
        );
      } finally {
        await sink.close();
      }
      if (cancelled?.call() == true) return;
      if (received != size ||
          (await sha256.bind(partial.openRead()).first).toString() !=
              checksum) {
        throw const FormatException('Invalid speech model');
      }
      if (cancelled?.call() != true) await partial.rename(target.path);
    } finally {
      if (await partial.exists()) await partial.delete();
    }
  }
}

typedef RecognizeSpeech =
    Future<List<LyricLine>> Function(String path, String model);

Future<List<LyricLine>> recognizeSpeech(String path, String model) async {
  const whisper = Whisper(model: WhisperModel.base);
  final response = await whisper.transcribe(
    modelPath: model,
    transcribeRequest: LocalSpeechModel.request(path),
  );
  return [
    for (final segment
        in response.segments ?? const <WhisperTranscribeSegment>[])
      if (segment.text.trim().isNotEmpty && segment.toTs > segment.fromTs)
        LyricLine(
          time: segment.fromTs,
          end: segment.toTs,
          text: segment.text.trim(),
        ),
  ];
}

/// Decode a small portion at a time. SAF read descriptors are single use.
Future<void> decodeSpeechChunk(
  String source,
  int start,
  int length,
  String path,
) async {
  final input = await audiobookProbeInput(source);
  if (input == null) throw const FormatException();
  final result = await FFmpegExecution.arguments([
    '-y',
    '-ss',
    '$start',
    '-i',
    input,
    '-t',
    '$length',
    '-map',
    '0:a:0',
    '-vn',
    '-ac',
    '1',
    '-ar',
    '16000',
    '-c:a',
    'pcm_s16le',
    path,
  ]);
  if (!result.success) throw const FormatException('Could not decode audio');
}

/// One native Whisper context is shared by the app. The caller owns the
/// job until run returns, including cleanup after a cancellation.
class LocalTranscription {
  LocalTranscription({
    required this.store,
    required this.model,
    this.recognize = recognizeSpeech,
    this.decode = decodeSpeechChunk,
    Future<Directory> Function()? temp,
  }) : _temp = temp ?? getTemporaryDirectory;

  static const chunkSeconds = 180;
  final TranscriptStore store;
  final LocalSpeechModel model;
  final RecognizeSpeech recognize;
  final Future<void> Function(String, int, int, String) decode;
  final Future<Directory> Function() _temp;
  bool _cancelled = false;
  bool _runningNative = false;

  void cancel() {
    _cancelled = true;
    if (_runningNative) {
      unawaited(
        const Whisper(
          model: WhisperModel.base,
        ).abort().catchError((Object _) {}),
      );
    }
  }

  Future<ParsedLyrics?> run({
    required String id,
    required String source,
    required Duration? duration,
    required void Function(double) progress,
  }) async {
    final modelFile = await model.file;
    if (!await model.installed) {
      throw const FormatException('Speech model missing');
    }
    final total = duration != null && duration > Duration.zero
        ? duration
        : (await probeAudiobookFile(source))?.duration;
    if (total == null || total <= Duration.zero) {
      throw const FormatException('Missing audio duration');
    }
    final seconds = (total.inMilliseconds / 1000).ceil();
    final temp = await (await _temp()).createTemp('mornye-speech-');
    final audio = File('${temp.path}/speech.wav');
    final lines = <LyricLine>[];
    final checkpoints = <String>[];
    var usedNative = false;
    try {
      for (var start = 0; start < seconds; start += chunkSeconds) {
        if (_cancelled) return null;
        final length = (seconds - start).clamp(1, chunkSeconds);
        final suffix = 'partial-$seconds-$start';
        checkpoints.add(suffix);
        var chunk = await store.read(id, suffix);
        if (chunk == null) {
          await decode(source, start, length, audio.path);
          if (_cancelled) return null;
          usedNative = _runningNative = recognize == recognizeSpeech;
          try {
            chunk = timedTranscript(
              await recognize(audio.path, modelFile.path),
            );
          } finally {
            _runningNative = false;
          }
          if (_cancelled) return null;
          await store.save(id, chunk, suffix: suffix);
        }
        final offset = Duration(seconds: start);
        for (final line in chunk.lines) {
          lines.add(
            LyricLine(
              time: offset + line.time,
              text: line.text,
              end: line.end == null ? null : offset + line.end!,
            ),
          );
        }
        progress((start + length) / seconds);
      }
      if (_cancelled) return null;
      final transcript = timedTranscript(lines);
      if (!transcript.isEmpty) await store.save(id, transcript);
      for (final suffix in checkpoints) {
        final checkpoint = await store.file(id, suffix);
        if (await checkpoint.exists()) await checkpoint.delete();
      }
      if (transcript.isEmpty) throw const FormatException('No speech detected');
      return transcript;
    } finally {
      if (await audio.exists()) await audio.delete();
      await temp.delete();
      if (usedNative) await const Whisper(model: WhisperModel.base).dispose();
    }
  }
}
