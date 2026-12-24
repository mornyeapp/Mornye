import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/services/automix_analyzer.dart';
import 'package:mornye/services/backend/rust_ffi_backend.dart';
import 'package:mornye/services/ffmpeg_desktop.dart';
import 'package:mornye/services/ffmpeg_models.dart';
import 'package:mornye/services/song_feature_analyzer.dart';
import 'package:mornye/services/song_features.dart';
import 'package:mornye/utils/desktop_platform.dart';

class _Decoder extends DesktopFFmpegRunner {
  final windows = <(String, String)>[];

  @override
  Future<({int id, Future<FFmpegSessionResult> completed})> start(
    List<String> arguments,
  ) async {
    String value(String flag) => arguments[arguments.indexOf(flag) + 1];
    windows.add((value('-ss'), value('-ar')));
    await File(arguments.last).writeAsBytes(Uint8List(44100));
    return (
      id: windows.length,
      completed: Future.value(
        FFmpegSessionResult(returnCode: 0, logs: () async => ''),
      ),
    );
  }
}

class _AnalysisBackend extends Fake implements RustFfiBackend {
  @override
  Future<T?> invokeMethod<T>(String method, [dynamic arguments]) async {
    expect(method, 'runNativeDataJob');
    final args = arguments as Map<Object?, Object?>;
    final result = switch (args['operation']) {
      'automix' => {'bpm': 120, 'phase': 0, 'confidence': 1, 'first_sound': 0},
      'audio_features' => {
        'version': SongFeatures.version,
        'features': List.filled(SongFeatures.length, 1),
      },
      _ => fail('Unexpected analysis request'),
    };
    return result as T;
  }
}

void main() {
  final messenger =
      TestWidgetsFlutterBinding.ensureInitialized().defaultBinaryMessenger;
  const paths = MethodChannel('plugins.flutter.io/path_provider');

  test(
    'analysis windows retain seek precision, order and file revision',
    () async {
      final temp = await Directory.systemTemp.createTemp('pcm-test-');
      final source = await File('${temp.path}/source').writeAsBytes([1]);
      final decoder = _Decoder();
      final mix = AutoMixAnalyzer();
      final features = SongFeatureAnalyzer();
      debugDesktopPlatformOverride = true;
      DesktopFFmpegRunner.debugShared = decoder;
      RustFfiBackend.debugShared = _AnalysisBackend();
      addTearDown(() async {
        features.dispose();
        mix.dispose();
        DesktopFFmpegRunner.debugShared = null;
        RustFfiBackend.debugShared = null;
        debugDesktopPlatformOverride = null;
        messenger.setMockMethodCallHandler(paths, null);
        await temp.delete(recursive: true);
      });
      messenger.setMockMethodCallHandler(paths, (_) async => temp.path);

      final grid = await mix.analyze(source.path, offset: 3.123456);
      expect(grid?.bpm, 120);
      expect(await mix.analyze(source.path, offset: 3.123456), same(grid));
      await source.writeAsBytes([1, 2]);
      expect(await mix.analyze(source.path, offset: 3.123456), isNotNull);
      final result = await features.analyze(source.path);
      expect(result.features, hasLength(SongFeatures.length));
      expect(decoder.windows, [
        ('3.123456', '11025'),
        ('3.123456', '11025'),
        ('30.000', '22050'),
        ('90.000', '22050'),
      ]);
      expect(await temp.list().map((file) => file.path).toList(), [
        source.path,
      ]);
    },
  );
}
