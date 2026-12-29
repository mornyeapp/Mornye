import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:mornye/services/audio_analysis_cache.dart';
import 'package:mornye/services/audio_analysis_ffmpeg.dart'
    show
        UnsupportedAudioAnalysisCodecException,
        unsupportedAudioAnalysisCodecLabel;
import 'package:mornye/services/audio_analysis_jobs.dart';
import 'package:mornye/services/audio_analysis_models.dart';
import 'package:mornye/services/audio_analysis_runner.dart';
import 'package:mornye/services/hires_check_service.dart';
import 'package:mornye/services/network_audio_analysis_input.dart';

/// How loud a song is at each moment and each height of its sound, read from
/// its spectrogram: [columns] moments, [rows] bands from 0 Hz up.
class SoundMap {
  const SoundMap(this.columns, this.rows, this.levels);

  static const mapColumns = 160;
  static const mapRows = 50;

  /// The brightness the spectrogram's palette has at each level.
  static const _lumas = [0.0, 0.036, 0.186, 0.282, 0.658, 0.763, 0.953, 1.0];
  static const _levels = [0.0, 0.13, 0.30, 0.60, 0.73, 0.78, 0.91, 1.0];
  static final _levelOfLuma = Float32List.fromList([
    for (var i = 0; i < 256; i++) _levelAt(i / 255),
  ]);

  static double _levelAt(double luma) {
    for (var i = 1; i < _lumas.length; i++) {
      if (luma > _lumas[i]) continue;
      final along = (luma - _lumas[i - 1]) / (_lumas[i] - _lumas[i - 1]);
      return _levels[i - 1] + (_levels[i] - _levels[i - 1]) * along;
    }
    return 1;
  }

  final int columns;
  final int rows;

  /// 0 for silence to 1, row by row within each column.
  final Float32List levels;

  /// Below this part of the heard range a place counts as silent.
  static const _silent = 0.07;

  /// What the middle of a song's sound becomes, so that a loud and a quiet
  /// master both leave most of the picture faint and only its peaks bright.
  static const _middle = 0.11;

  /// The part of a song's sound below its brightest places.
  static const _bright = 0.94;

  static Future<SoundMap?> of(ui.Image image) async {
    final data = await image.toByteData();
    if (data == null) return null;
    final bytes = data.buffer.asUint8List();
    final sums = Float32List(mapColumns * mapRows);
    final counts = Float32List(mapColumns * mapRows);
    // Every other pixel is plenty for bands this wide.
    for (var y = 0; y < image.height; y += 2) {
      final row = (image.height - 1 - y) * mapRows ~/ image.height;
      for (var x = 0; x < image.width; x += 2) {
        final at = (y * image.width + x) * 4;
        final luma =
            (bytes[at] * 77 + bytes[at + 1] * 150 + bytes[at + 2] * 29) >> 8;
        final cell = x * mapColumns ~/ image.width * mapRows + row;
        sums[cell] += _levelOfLuma[luma];
        counts[cell]++;
      }
    }
    var loudest = 0.0;
    for (var i = 0; i < sums.length; i++) {
      if (counts[i] > 0) sums[i] /= counts[i];
      loudest = math.max(loudest, sums[i]);
    }
    // The palette spans 120 dB; the lower part of it is not heard.
    final floor = math.max(0.0, loudest - 0.62);
    final span = math.max(0.05, loudest - floor);
    final heard = <double>[];
    for (var i = 0; i < sums.length; i++) {
      final level = ((sums[i] - floor) / span - _silent) / (1 - _silent);
      sums[i] = level.clamp(0.0, 1.0);
      if (sums[i] > 0) heard.add(sums[i]);
    }
    if (heard.isNotEmpty) {
      heard.sort();
      final bright = heard[(heard.length * _bright).floor()];
      final middle = (heard[heard.length ~/ 2] / bright).clamp(0.01, 0.99);
      final curve = (math.log(_middle) / math.log(middle)).clamp(1.0, 5.0);
      for (var i = 0; i < sums.length; i++) {
        sums[i] = math.pow(math.min(1, sums[i] / bright), curve).toDouble();
      }
    }
    return SoundMap(mapColumns, mapRows, sums);
  }

  /// The levels averaged into [across] moments of [up] bands each.
  Float32List levelsIn(int across, int up) {
    final result = Float32List(across * up);
    for (var column = 0; column < across; column++) {
      final left = column * columns ~/ across;
      final right = math.max(left + 1, (column + 1) * columns ~/ across);
      for (var row = 0; row < up; row++) {
        final low = row * rows ~/ up;
        final high = math.max(low + 1, (row + 1) * rows ~/ up);
        var sum = 0.0;
        for (var x = left; x < right; x++) {
          for (var y = low; y < high; y++) {
            sum += levels[x * rows + y];
          }
        }
        result[column * up + row] = sum / ((right - left) * (high - low));
      }
    }
    return result;
  }
}

/// Reads one song's sound: the numbers of its whole file, its spectrogram
/// and, for a lossless file, whether the file is what it claims. One tap runs
/// it all, and the result is kept for the next visit.
class SongSoundCheck extends ChangeNotifier {
  SongSoundCheck({AudioAnalysisRunner? runner})
    : _runner = runner ?? AudioAnalysisRunner();

  static const _extensions = {
    'flac', 'mp3', 'm4a', 'mp4', 'aac', 'ac3', 'eac3', 'opus', 'ogg', //
    'wav', 'wma', 'mka', 'wv', 'ape', 'tta', 'aif', 'aiff',
  };

  final AudioAnalysisRunner _runner;
  int _request = 0;
  bool _gone = false;
  String? _path;
  bool _authentic = false;
  AudioAnalysisData? _data;
  SoundMap? _map;
  ui.Image? _image;
  HiResCheckResult? _report;
  Object? _error;
  String? _unsupportedCodec;
  bool _working = false;
  bool _watched = false;

  /// Whether an earlier check of the song still has to be looked for.
  bool _unread = false;

  AudioAnalysisData? get data => _data;

  /// The drawing of the sound, which may come before the numbers.
  SoundMap? get map => _map;

  /// The spectrogram in colour, for saving it.
  ui.Image? get image => _image;

  /// What the Hi-Res checker found in a lossless file.
  HiResCheckResult? get report => _report;
  Object? get error => _error;
  bool get working => _working;

  /// The codec no analysis can read, if the song has one.
  String? get unsupportedCodec => _unsupportedCodec;

  /// Whether the last check ran on this visit, rather than being read back.
  bool get watched => _watched;

  /// Whether everything a check can find for this song is here.
  bool get isDone =>
      !_working && _data != null && (!_authentic || _report != null);

  /// Whether the song has a file that can be read.
  bool get canCheck => _path != null && _unsupportedCodec == null;

  static bool reads(String path) =>
      _extensions.contains(path.toLowerCase().split('.').last);

  /// Turns to the file at [path], or to none while it is gone. [authentic]
  /// says whether the Hi-Res checker reads its format. While the page is on
  /// its way in it is not yet [ready] for the result of an earlier check.
  void open(
    String? path, {
    String? codecHint,
    bool authentic = false,
    bool ready = true,
  }) {
    final wanted = path != null && reads(path) ? path : null;
    if (wanted != _path || authentic != _authentic) {
      _request++;
      _runner.cancel();
      _path = wanted;
      _authentic = authentic;
      _clear();
      _unsupportedCodec = wanted == null
          ? null
          : unsupportedAudioAnalysisCodecLabel(codecHint);
      _unread = canCheck;
      notifyListeners();
    }
    if (!_unread || !ready) return;
    _unread = false;
    if (!_working && _data == null) unawaited(_readBack(wanted!, _request));
  }

  void _clear() {
    _data = null;
    _map = null;
    _dropImage();
    _report = null;
    _error = null;
    _unsupportedCodec = null;
    _working = false;
    _watched = false;
  }

  void _dropImage() {
    _image?.dispose();
    _image = null;
  }

  bool _isStale(int request) => _gone || request != _request;

  void _guard(int request) {
    if (_isStale(request)) throw const AudioAnalysisCancelled();
  }

  /// Shows an earlier check of the file, without reading the file again.
  Future<void> _readBack(String path, int request) async {
    final release = AudioAnalysisDiskCache.cacheBudget.retain(
      AudioAnalysisDiskCache.cacheKey(path),
    );
    ui.Image? image;
    try {
      final data = await AudioAnalysisDiskCache.loadFromCache(
        path,
        _runner.networkInput,
      );
      _guard(request);
      if (data == null) return;
      image = await AudioAnalysisDiskCache.loadSpectrogramFromCache(
        path,
        channel: -1,
      );
      final map = image == null ? null : await SoundMap.of(image);
      final saved = _authentic
          ? await AudioAnalysisDiskCache.loadReport(path)
          : null;
      _guard(request);
      if (_working || map == null) return;
      _data = data;
      _map = map;
      _dropImage();
      _image = image;
      image = null;
      _report = saved == null ? null : HiResCheckResult.fromJson(saved);
      notifyListeners();
    } catch (_) {
      // Without a readable earlier check, the button offers a new one.
    } finally {
      image?.dispose();
      release();
      unawaited(AudioAnalysisDiskCache.trimCache());
    }
  }

  /// Reads the whole file. Another tap while it runs does nothing.
  Future<void> check() async {
    final path = _path;
    if (path == null || _working || !canCheck) return;
    final request = ++_request;
    _runner.cancel();
    _clear();
    _working = true;
    _watched = true;
    notifyListeners();
    final release = AudioAnalysisDiskCache.cacheBudget.retain(
      AudioAnalysisDiskCache.cacheKey(path),
    );
    try {
      await AudioAnalysisDiskCache.clearCache(path);
      // A song on a server is fetched once for both readers.
      NetworkAudioAnalysisInput.isNetwork(path)
          ? await _runner.networkInput.withFile(
              path,
              (local) => _read(local, path, request),
            )
          : await _read(path, path, request);
    } on AudioAnalysisCancelled {
      return;
    } on UnsupportedAudioAnalysisCodecException catch (error) {
      if (_isStale(request)) return;
      _clear();
      _unsupportedCodec = error.codecLabel;
      notifyListeners();
    } catch (error) {
      if (_isStale(request)) return;
      _clear();
      _error = error;
      notifyListeners();
    } finally {
      release();
      unawaited(AudioAnalysisDiskCache.trimCache());
    }
  }

  Future<void> _read(String file, String path, int request) async {
    // The drawing needs only half of the work, so it does not wait.
    Future<void> draw(ui.Image image) async {
      final map = await SoundMap.of(image);
      if (_isStale(request) || map == null) return;
      _map = map;
      notifyListeners();
    }

    Future<void>? drawn;
    final result = await _runner.runAnalysis(
      file,
      () => _isStale(request),
      sourcePath: path,
      onSpectrogram: (image) => drawn = draw(image),
    );
    await drawn;
    if (_isStale(request)) {
      result.spectrogramImage.dispose();
      return;
    }
    _dropImage();
    _image = result.spectrogramImage;
    await AudioAnalysisDiskCache.saveToCache(path, result.data);
    if (_isStale(request)) return;
    await AudioAnalysisDiskCache.saveSpectrogramToCache(
      path,
      result.spectrogramImage,
      channel: -1,
    );
    HiResCheckResult? report;
    if (_authentic) {
      try {
        final json = await HiResCheckService.read(file, detailed: true);
        report = HiResCheckResult.fromJson(json);
        await AudioAnalysisDiskCache.saveReport(path, json);
      } catch (_) {
        // The numbers stand on their own; a new check asks again.
      }
    }
    _guard(request);
    _data = result.data;
    _report = report;
    _working = false;
    notifyListeners();
  }

  @override
  void dispose() {
    _gone = true;
    _request++;
    _runner.dispose();
    _dropImage();
    super.dispose();
  }
}
