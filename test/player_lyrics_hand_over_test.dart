import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/providers/runtime_profile_provider.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/lyrics_parser.dart';
import 'package:mornye/widgets/lyric_supplement_transition.dart';
import 'package:mornye/widgets/player_lyrics.dart';

LyricLine _line(int second, String text, {required bool translated}) =>
    LyricLine(
      time: Duration(seconds: second),
      end: Duration(seconds: second + 3),
      text: text,
      words: [
        LyricWord(
          time: Duration(seconds: second),
          end: Duration(seconds: second + 3),
          text: text,
        ),
      ],
      translation: translated ? 'Meaning of $text' : null,
    );

void main() {
  test('a hand over keeps its ends', () {
    const curve = LyricHandOverCurve(0.9);
    expect(curve.transform(0), 0);
    expect(curve.transform(1), 1);
    // The leaving copy still covers most of the line halfway through.
    expect(curve.transform(0.5), greaterThan(0.5));
  });

  for (final mornye in [false, true]) {
    for (final translated in [false, true]) {
      testWidgets('a word-timed line changes without a flash '
          '(Mornye: $mornye, translated: $translated)', (tester) async {
        tester.view.physicalSize = const Size(400, 900);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        final preview = ValueNotifier<Duration?>(
          const Duration(milliseconds: 5990),
        );
        addTearDown(preview.dispose);
        final theme = mornye
            ? MornyeTheme.build(Brightness.dark)
            : ThemeData.dark();
        final page = GlobalKey();
        await tester.pumpWidget(
          ProviderScope(
            overrides: [lowEndDeviceProvider.overrideWithValue(false)],
            child: MaterialApp(
              theme: theme,
              home: RepaintBoundary(
                key: page,
                child: Material(
                  color: Colors.black,
                  child: SyncedLyricsView(
                    lyrics: ParsedLyrics(
                      synced: true,
                      wordSynced: true,
                      plainText: '',
                      lines: [
                        _line(0, 'Opening', translated: translated),
                        _line(3, 'Leaving', translated: translated),
                        _line(6, 'Arriving', translated: translated),
                        _line(9, 'Closing', translated: translated),
                      ],
                    ),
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
        await tester.pumpAndSettle();

        Rect rowOf(String text) => tester.getRect(
          find
              .ancestor(
                of: find.byWidgetPredicate(
                  (widget) =>
                      (widget is Text && widget.data == text) ||
                      (widget is Semantics && widget.properties.label == text),
                ),
                matching: find.byType(AnimatedOpacity),
              )
              .first,
        );
        Future<(int, int)> brightest() async {
          final boundary =
              page.currentContext!.findRenderObject()! as RenderRepaintBoundary;
          final rows = [rowOf('Leaving'), rowOf('Arriving')];
          return (await tester.runAsync(() async {
            final image = await boundary.toImage();
            final pixels = (await image.toByteData(
              format: ui.ImageByteFormat.rawRgba,
            ))!;
            int peak(Rect row) {
              var peak = 0;
              for (
                var y = math.max(0, row.top.floor());
                y < math.min(image.height, row.bottom.ceil());
                y++
              ) {
                for (var x = 0; x < image.width; x++) {
                  final offset = (y * image.width + x) * 4 + 1;
                  peak = math.max(peak, pixels.getUint8(offset));
                }
              }
              return peak;
            }

            final result = (peak(rows.first), peak(rows.last));
            image.dispose();
            return result;
          }))!;
        }

        final frames = [await brightest()];
        preview.value = const Duration(seconds: 6);
        await tester.pump();
        for (var frame = 0; frame < 27; frame++) {
          frames.add(await brightest());
          await tester.pump(const Duration(milliseconds: 16));
        }
        // The line sung before only fades; its row's scale may round by 4.
        var darkest = 255;
        for (final (leaving, _) in frames) {
          expect(leaving, lessThan(darkest + 5), reason: '$frames');
          darkest = math.min(darkest, leaving);
        }
        // The next one never drops far below where it starts and ends.
        final rest = math.min(frames.first.$2, frames.last.$2);
        for (final (_, arriving) in frames) {
          expect(arriving, greaterThan(rest * 0.9), reason: '$frames');
        }
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox.shrink());
      });
    }
  }
}
