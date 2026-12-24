import 'dart:async';
import 'dart:ui' as ui;

import 'package:audio_service/audio_service.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/providers/music_player_provider.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/lyrics_parser.dart';
import 'package:mornye/widgets/player_lyrics.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Rows that show white content through a fully transparent mask.
Future<List<int>> _leakedRows(
  WidgetTester tester, {
  required double height,
  required double pixelRatio,
}) async {
  final boundary = GlobalKey();
  await tester.pumpWidget(
    Directionality(
      textDirection: TextDirection.ltr,
      child: RepaintBoundary(
        key: boundary,
        child: ColoredBox(
          color: Colors.black,
          child: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: 100,
              height: height,
              child: ShaderMask(
                blendMode: BlendMode.dstIn,
                shaderCallback: (bounds) => const LinearGradient(
                  colors: [Color(0x00FFFFFF), Color(0x00FFFFFF)],
                ).createShader(bounds),
                child: const LyricsMaskEdgeClip(
                  child: ColoredBox(color: Colors.white),
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );
  return (await tester.runAsync(() async {
    final render =
        boundary.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final image = await render.toImage(pixelRatio: pixelRatio);
    final bytes = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
    final rows = [
      for (var y = 0; y < image.height; y++)
        if (bytes!.getUint8((y * image.width + 50) * 4) > 0) y,
    ];
    image.dispose();
    return rows;
  }))!;
}

void main() {
  setUpAll(() async {
    for (final (family, asset) in [
      ('Google Sans Flex', 'assets/fonts/GoogleSansFlex.ttf'),
      ('Inter', 'assets/fonts/InterVariable.ttf'),
    ]) {
      await (FontLoader(family)..addFont(rootBundle.load(asset))).load();
    }
  });

  for (final mornye in [false, true]) {
    final style = mornye ? 'Mornye' : 'Material';
    testWidgets('$style lyrics leave no cut letters at the viewport edges', (
      tester,
    ) async {
      SharedPreferences.setMockInitialValues({});
      tester.view.physicalSize = mornye
          ? const Size(420, 330)
          : const Size(394, 872);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final theme = mornye
          ? MornyeTheme.build(Brightness.dark)
          : AppTheme.dark();
      final boundary = GlobalKey();
      final playback = StreamController<PlaybackState>.broadcast();
      final preview = ValueNotifier<Duration?>(null);
      addTearDown(playback.close);
      addTearDown(preview.dispose);
      final lyrics = ParsedLyrics(
        synced: true,
        wordSynced: false,
        plainText: '',
        lines: List.generate(
          36,
          (index) => LyricLine(
            time: Duration(seconds: index),
            text: 'Sample for lines $index',
            translation: index % 5 == 1
                ? 'Long translation to get a dynamic line height'
                : null,
          ),
        ),
      );
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            playbackStateProvider.overrideWith((ref) => playback.stream),
          ],
          child: MaterialApp(
            theme: theme,
            localizationsDelegates: appLocalizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Scaffold(
              body: RepaintBoundary(
                key: boundary,
                child: SyncedLyricsView(
                  lyrics: lyrics,
                  seekPreview: preview,
                  colorScheme: theme.colorScheme,
                  isActive: true,
                  showPronunciation: false,
                  showTranslation: true,
                ),
              ),
            ),
          ),
        ),
      );
      Future<void> play(int index) async {
        playback.add(
          PlaybackState(
            processingState: AudioProcessingState.ready,
            updatePosition: Duration(seconds: index),
          ),
        );
        await tester.pump();
        await tester.pump();
      }

      Future<void> checkEdges() async {
        // A word sweep should never need to composite the entire viewport.
        for (final mask in tester.layers.whereType<ShaderMaskLayer>()) {
          expect(mask.maskRect!.height, lessThanOrEqualTo(30));
        }
        final render =
            boundary.currentContext!.findRenderObject()!
                as RenderRepaintBoundary;
        final ink = await tester.runAsync(() async {
          final image = await render.toImage(pixelRatio: 2);
          final bytes = await image.toByteData(
            format: ui.ImageByteFormat.rawRgba,
          );
          final width = image.width;
          final height = image.height;
          image.dispose();
          bool hasInk(int start, int end) {
            for (var i = start * width * 4 + 3; i < end * width * 4; i += 4) {
              if (bytes!.getUint8(i) > 0) return true;
            }
            return false;
          }

          return (
            hasInk(0, 12),
            hasInk(64, height - 64),
            hasInk(height - 12, height),
          );
        });
        expect(ink, (false, true, false));
      }

      await play(15);
      await tester.pumpAndSettle();
      // Upcoming lines trail their layout positions as the list scrolls.
      await play(16);
      await tester.pump(const Duration(milliseconds: 264));
      await checkEdges();
      await tester.pump(const Duration(milliseconds: 528));
      await play(17);
      await tester.pump(const Duration(milliseconds: 120));
      await checkEdges();
      await tester.pumpAndSettle();

      final scroll = tester
          .state<ScrollableState>(find.byType(Scrollable))
          .position;
      final viewport = tester.getRect(find.byKey(boundary));
      final line = find.text('Sample for lines 16');
      for (final edge in [viewport.top, viewport.bottom]) {
        scroll.jumpTo(scroll.pixels + tester.getCenter(line).dy - edge);
        await tester.pump();
        expect(tester.getCenter(line).dy, closeTo(edge, 0.1));
        await checkEdges();
      }
      await tester.pumpWidget(const SizedBox());
    });
  }

  for (final (height, pixelRatio) in const [
    (300.1, 2.0),
    (300.05, 2.0),
    (300.3, 1.875),
  ]) {
    testWidgets('no lyrics show through a mask edge at $height x $pixelRatio', (
      tester,
    ) async {
      expect(
        await _leakedRows(tester, height: height, pixelRatio: pixelRatio),
        isEmpty,
      );
    });
  }

  testWidgets('the clip stays valid in a slot shorter than its inset', (
    tester,
  ) async {
    expect(await _leakedRows(tester, height: 0.5, pixelRatio: 2), isEmpty);
    expect(tester.takeException(), isNull);
  });
}
