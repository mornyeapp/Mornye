import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/services/audio_analysis_cache.dart';
import 'package:mornye/widgets/app_content_card.dart';
import 'package:mornye/widgets/audio_analysis_widget.dart';

void main() {
  final binding = TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('plugins.flutter.io/path_provider');
  late Directory root;

  setUp(() async {
    root = await Directory.systemTemp.createTemp('analysis-card-');
    binding.defaultBinaryMessenger.setMockMethodCallHandler(
      channel,
      (_) async => '${root.path}/support',
    );
  });

  tearDown(() async {
    binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, null);
    await root.delete(recursive: true);
  });

  AudioAnalysisData data(String path, {required int bits}) => AudioAnalysisData(
    filePath: path,
    fileSize: 4,
    codec: bits > 0 ? 'flac' : 'mp3',
    sampleRate: 44100,
    channels: 2,
    bitsPerSample: bits,
    duration: 200,
    bitrate: 320000,
    bitDepth: bits > 0 ? '$bits-bit' : 'N/A',
    dynamicRange: 12,
    peakAmplitude: -1,
    rmsLevel: -13,
    totalSamples: 8820000,
  );

  Future<void> show(WidgetTester tester, {required int bits}) async {
    final path = '${root.path}/song.${bits > 0 ? 'flac' : 'mp3'}';
    await tester.runAsync(() async {
      await File(path).writeAsBytes([1, 2, 3, 4]);
      await AudioAnalysisDiskCache.saveToCache(path, data(path, bits: bits));
    });
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: SingleChildScrollView(
              child: AudioAnalysisCard(filePath: path),
            ),
          ),
        ),
      ),
    );
    for (var i = 0; i < 50 && find.text('Codec: ').evaluate().isEmpty; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump();
    }
    expect(find.text('Codec: '), findsOneWidget);
  }

  testWidgets('a lossy file shows no bit depth', (tester) async {
    await show(tester, bits: 0);
    expect(find.text('Bit Depth: '), findsNothing);
    expect(find.text('N/A'), findsNothing);
  });

  testWidgets('a lossless file shows its bit depth', (tester) async {
    await show(tester, bits: 24);
    expect(find.text('Bit Depth: '), findsOneWidget);
    expect(find.text('24-bit'), findsOneWidget);
  });

  for (final phone in [true, false]) {
    testWidgets('the entry box has ${phone ? 'no' : 'its'} outline on '
        '${phone ? 'a phone' : 'a tablet'}', (tester) async {
      tester.view
        ..physicalSize = phone ? const Size(390, 844) : const Size(800, 1280)
        ..devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Scaffold(
              body: AudioAnalysisCard(filePath: '${root.path}/none.flac'),
            ),
          ),
        ),
      );
      final title = find.text('Audio Quality Analysis');
      for (var i = 0; i < 50 && title.evaluate().isEmpty; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)),
        );
        await tester.pump();
      }
      expect(title, findsOneWidget);
      final shape =
          tester.widget<AppContentCard>(find.byType(AppContentCard)).shape
              as RoundedRectangleBorder;
      expect(shape.side.style, phone ? BorderStyle.none : BorderStyle.solid);
    });
  }
}
