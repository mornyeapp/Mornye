import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:mornye/services/autoplay_taste.dart';
import 'package:mornye/services/backend/ffi_backend_transport.dart';
import 'package:mornye/services/backend/rust_ffi_backend.dart';
import 'package:mornye/services/cache_maintenance_service.dart';
import 'package:mornye/services/custom_font_service.dart';
import 'package:mornye/services/platform_bridge.dart';
import 'package:path_provider/path_provider.dart';

import '../test/support/autoplay_taste_fixture.dart';
import '../test/support/directory_stats_reference.dart';
import '../test/support/native_media_worker_fixture.dart';

Future<Map<String, Object>> _compare<T>(
  Future<T> Function() baseline,
  Future<T> Function() native,
  void Function(T expected, T actual) verify, {
  int pairs = 3,
}) async {
  final expected = await baseline();
  verify(expected, await native());
  final samples = <Map<String, Object>>[];
  for (var pair = 0; pair < pairs; pair++) {
    for (final useNative in pair.isEven ? [false, true] : [true, false]) {
      final clock = Stopwatch()..start();
      var lastTick = 0;
      var maxGap = 0;
      final heartbeat = Timer.periodic(const Duration(milliseconds: 10), (_) {
        final now = clock.elapsedMicroseconds;
        final gap = now - lastTick;
        if (gap > maxGap) maxGap = gap;
        lastTick = now;
      });
      late T result;
      try {
        result = await (useNative ? native() : baseline());
      } finally {
        clock.stop();
        heartbeat.cancel();
      }
      final tail = clock.elapsedMicroseconds - lastTick;
      if (tail > maxGap) maxGap = tail;
      verify(expected, result);
      samples.add({
        'pair': pair,
        'route': useNative ? 'native' : 'dart',
        'elapsed_ms': clock.elapsedMicroseconds / 1000,
        'heartbeat_max_gap_ms': maxGap / 1000,
      });
    }
  }
  return {'pairs': pairs, 'samples': samples, 'parity': true};
}

void _sameTaste(AutoplayTasteModel expected, AutoplayTasteModel actual) {
  expect(actual.tokens, expected.tokens);
  expect(actual.positives, expected.positives);
  expect(actual.through, expected.through);
  expect(actual.vectors.length, expected.vectors.length);
  var maxError = 0.0;
  for (var index = 0; index < actual.vectors.length; index++) {
    final error = (actual.vectors[index] - expected.vectors[index]).abs();
    if (error > maxError) maxError = error;
  }
  expect(maxError, lessThanOrEqualTo(1e-6));
}

/// The Dart trainer on a background isolate: what the native trainer is
/// compared with and timed against.
Future<AutoplayTasteModel> _trainTasteInDart(List<AutoplayTastePlay> plays) =>
    compute(trainAutoplayTaste, plays, debugLabel: 'autoplay-taste');

void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  Directory? desktopSupport;
  setUpAll(() async {
    if (Platform.isMacOS || Platform.isWindows || Platform.isLinux) {
      final root = await Directory.systemTemp.createTemp('backend-profile-');
      desktopSupport = root;
      RustFfiBackend.debugShared = RustFfiBackend(
        openTransport: FfiBackendTransport.open,
        loadConfig: () async => DesktopBackendConfig(
          appSupportDir: root.path,
          documentsDir: root.path,
          tempDir: root.path,
        ),
      );
    }
  });
  tearDownAll(() async {
    if (desktopSupport != null) {
      RustFfiBackend.debugShared = null;
      await desktopSupport!.delete(recursive: true);
    }
  });
  final results = <String, Object>{
    'platform': Platform.operatingSystem,
    'profile': kProfileMode,
    'measurement':
        'Full worker route, including DTO, bridge and hydration; '
        'one warmup followed by alternating pairs. Fixtures excluded.',
  };
  binding.reportData = {'native_backend_followup': results};

  testWidgets('music haptics return the same pulses through the native worker', (
    tester,
  ) async {
    final root = await (await getTemporaryDirectory()).createTemp(
      'haptic-parity-',
    );
    try {
      final pcm = await createHapticsFixture(root, 180);
      final expected = await dartHapticFields(pcm);
      expect(expected['times'], isNotEmpty);
      expect(hapticFields((await analyzePreparedHaptics(pcm))!), expected);
      results['haptics_pcm_180s'] = {
        'scope':
            'Decoded PCM file to candidate columns. Excludes FFmpeg and player cache.',
        ...await _compare<Map<String, dynamic>>(
          () => dartHapticFields(pcm),
          () => PlatformBridge.runNativeDataJob({
            'operation': 'analyze_music_haptics',
            'path': pcm.path,
          }),
          (expected, actual) => expect(actual, expected),
          pairs: 7,
        ),
      };
    } finally {
      await root.delete(recursive: true);
    }
  });

  testWidgets('imported font IDs survive a fresh service restore', (
    tester,
  ) async {
    final root = await (await getTemporaryDirectory()).createTemp(
      'font-parity-',
    );
    try {
      for (final asset in ['InterVariable', 'GoogleSansFlex']) {
        final data = await rootBundle.load('assets/fonts/$asset.ttf');
        final bytes = data.buffer.asUint8List(
          data.offsetInBytes,
          data.lengthInBytes,
        );
        // The padded file keeps the same SFNT tables but also exercises the
        // transport and digest cost of a multi-megabyte import.
        final samples = [
          bytes,
          if (asset == 'InterVariable')
            Uint8List(4 * 1024 * 1024)..setRange(0, bytes.length, bytes),
        ];
        for (final sample in samples) {
          results['font_${asset}_${sample.length}'] = await _compare<String>(
            () => dartFontId(sample),
            () => nativeFontId(sample),
            (expected, actual) => expect(actual, expected),
            pairs: 7,
          );
        }
        final id = await CustomFontService(
          directory: () async => root,
        ).import(bytes);
        expect(id, await dartFontId(bytes));
        expect(
          await CustomFontService(directory: () async => root).restore(id),
          'ImportedFont_$id',
        );
        results['font_restore_$asset'] = {
          'scope':
              'Cold service: stored file read, validation and digest, excluding Flutter font registration.',
          ...await _compare<String?>(
            () => restoreFontInDart(root, id),
            () => CustomFontService(
              directory: () async => root,
              loadFont: (_, _) async {},
            ).restore(id),
            (expected, actual) => expect(actual, expected),
            pairs: 7,
          ),
        };
      }
    } finally {
      await root.delete(recursive: true);
    }
  });

  testWidgets('directory statistics native parity and full-route timings', (
    tester,
  ) async {
    final temporary = await getTemporaryDirectory();
    await temporary.create(recursive: true);
    final root = await temporary.createTemp('stats-');
    try {
      final missing = await PlatformBridge.runNativeDataJob({
        'operation': 'directory_stats',
        'path': '${root.path}/missing',
        'follow_links': false,
      });
      expect(missing, {'file_count': 0, 'total_size_bytes': 0});
      for (final count in [100, 5000]) {
        final directory = Directory('${root.path}/$count');
        await createDirectoryStatsFixture(directory, count);
        for (final follow in [false, true]) {
          results['stats_${count}_follow_$follow'] = await _compare(
            () => scanDirectoryReference(directory, followLinks: follow),
            () => CacheMaintenanceService.scanDirectory(
              directory,
              followLinks: follow,
            ),
            (expected, actual) {
              expect(actual.fileCount, expected.fileCount);
              expect(actual.totalSizeBytes, expected.totalSizeBytes);
            },
          );
        }
      }
    } finally {
      await root.delete(recursive: true);
    }
  });

  testWidgets('native taste training preserves model across full routes', (
    tester,
  ) async {
    final empty = await PlatformBridge.runNativeDataJob({
      'operation': 'train_autoplay_taste',
      'plays': <Object?>[],
    });
    expect(empty['tokens'], isEmpty);
    final edge = autoplayTasteEdgeFixture();
    _sameTaste(
      await _trainTasteInDart(edge),
      await trainAutoplayTasteInBackground(edge),
    );
    for (final count in [500, 5000]) {
      final plays = autoplayTasteFixture(count);
      results['taste_$count'] = await _compare(
        () => _trainTasteInDart(plays),
        () => trainAutoplayTasteInBackground(plays),
        _sameTaste,
      );
    }
  });
}
