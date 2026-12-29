import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:audio_service/audio_service.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/providers/music_player_provider.dart';
import 'package:mornye/providers/runtime_profile_provider.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/lyrics_parser.dart';
import 'package:mornye/widgets/player_lyrics.dart';

const _short = Duration(milliseconds: 2900);

/// Shows one line: a short word, then [word], sung from two seconds in
/// until [end].
Future<ValueNotifier<Duration?>> _pumpWord(
  WidgetTester tester,
  String word, {
  required bool mornye,
  Duration end = const Duration(seconds: 6),
  bool lowEnd = false,
}) async {
  tester.view.physicalSize = const Size(600, 1000);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final preview = ValueNotifier<Duration?>(Duration.zero);
  addTearDown(preview.dispose);
  final theme = mornye ? MornyeTheme.build(Brightness.dark) : AppTheme.dark();
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        playbackStateProvider.overrideWith(
          (ref) => Stream.value(PlaybackState()),
        ),
        lowEndDeviceProvider.overrideWithValue(lowEnd),
      ],
      child: MaterialApp(
        theme: theme,
        home: Scaffold(
          body: SyncedLyricsView(
            lyrics: ParsedLyrics(
              synced: true,
              wordSynced: true,
              plainText: '',
              lines: [
                LyricLine(
                  time: Duration.zero,
                  end: const Duration(seconds: 20),
                  text: 'HH $word',
                  words: [
                    const LyricWord(
                      time: Duration.zero,
                      end: Duration(milliseconds: 500),
                      text: 'HH ',
                    ),
                    LyricWord(
                      time: const Duration(seconds: 2),
                      end: end,
                      text: word,
                    ),
                  ],
                ),
              ],
            ),
            seekPreview: preview,
            colorScheme: theme.colorScheme,
            isActive: true,
            showPronunciation: false,
            showTranslation: false,
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return preview;
}

Finder _paint(String word) => find.descendant(
  of: find.byWidgetPredicate(
    (widget) => widget is Semantics && widget.properties.label == 'HH $word',
  ),
  matching: find.byType(CustomPaint),
);

/// The letters the painter moves one by one, or null for a whole word.
List<Rect>? _letters(WidgetTester tester, String word) {
  // Inspect the painter payload without adding production test hooks.
  final painter = tester.widget<CustomPaint>(_paint(word)).painter as dynamic;
  // ignore: avoid_dynamic_calls
  final boxes = painter.letterBoxes as List<List<Rect>?>;
  return boxes.isEmpty ? null : boxes.last;
}

// Raised letters reach above the line's own box.
const _above = 12;
const _scale = 4;

(int, int) _imageSize(WidgetTester tester, String word) {
  final size = tester.getSize(_paint(word));
  return (size.width.ceil() * _scale, (size.height.ceil() + _above) * _scale);
}

Future<Uint8List> _pixels(WidgetTester tester, String word) async {
  final painter = tester.widget<CustomPaint>(_paint(word)).painter!;
  final size = tester.getSize(_paint(word));
  final (width, height) = _imageSize(tester, word);
  return (await tester.runAsync(() async {
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder)
      ..scale(_scale.toDouble())
      ..translate(0, _above.toDouble());
    painter.paint(canvas, size);
    final picture = recorder.endRecording();
    final image = await picture.toImage(width, height);
    final bytes = (await image.toByteData(format: ui.ImageByteFormat.rawRgba))!;
    image.dispose();
    picture.dispose();
    return bytes.buffer.asUint8List();
  }))!;
}

/// How far the ink of each of [boxes] reaches up.
Future<List<int>> _tops(
  WidgetTester tester,
  String word,
  List<Rect> boxes,
) async {
  final (width, height) = _imageSize(tester, word);
  final pixels = await _pixels(tester, word);
  return [
    for (final box in boxes)
      () {
        for (var y = 0; y < height; y++) {
          final from = ((box.left + 1) * _scale).ceil();
          for (var x = from; x < (box.right - 1) * _scale; x++) {
            if (pixels[(y * width + x) * 4 + 3] >= 0x60) return y;
          }
        }
        return height;
      }(),
  ];
}

void main() {
  for (final mornye in [false, true]) {
    final style = mornye ? 'Mornye' : 'Material';

    testWidgets('$style raises a held word letter by letter', (tester) async {
      const word = 'HHHH';
      final position = await _pumpWord(tester, word, mornye: mornye);
      Future<List<int>> at(int milliseconds) async {
        position.value = Duration(milliseconds: milliseconds);
        await tester.pump();
        return _tops(tester, word, _letters(tester, word)!);
      }

      final waiting = await at(1500);
      expect(waiting.toSet(), hasLength(1));

      // The sweep has just passed the second of four letters.
      final middle = await at(4050);
      expect(middle[0], lessThan(waiting[0]));
      expect(middle[1], lessThan(waiting[1]));
      expect(middle[3], waiting[3]);
      expect(middle[2], greaterThan(middle[1]));

      // They settle in the same order, and stand level when the word ends.
      final settling = await at(5700);
      expect(settling[0], greaterThan(settling[3]));
      final sung = await at(6000);
      expect(sung.toSet(), hasLength(1));
      expect(sung[0], lessThan(waiting[0]));
      expect(sung[0], greaterThan(middle[0]));
      expect(await at(7000), everyElement(closeTo(sung[0], 1)));
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('a held word in a right-to-left script rises from the right', (
    tester,
  ) async {
    const word = 'ההההה';
    final position = await _pumpWord(tester, word, mornye: true);
    position.value = const Duration(milliseconds: 3500);
    await tester.pump();
    final letters = _letters(tester, word)!;
    expect(letters.first.left, greaterThan(letters.last.left));
    final tops = await _tops(tester, word, letters);
    expect(tops.first, lessThan(tops.last));
  });

  for (final (word, letters) in [
    ('home, ', 5),
    // An accent and a joined emoji stay with their letter.
    ('cafe\u0301', 4),
    ('사랑해', 3),
    ('とおく', 3),
    // Joined letters would come apart.
    ('الشباك', null),
    ('नमस्ते', null),
    ('H', null),
  ]) {
    testWidgets('"$word" moves in ${letters ?? 'one'} part(s)', (tester) async {
      await _pumpWord(tester, word, mornye: true);
      expect(_letters(tester, word)?.length, letters);
    });
  }

  testWidgets('letters drawn one by one match the word drawn whole', (
    tester,
  ) async {
    // A font whose letters reach into the next one, and past the line's end.
    await tester.runAsync(() async {
      final font = await File('assets/fonts/GoogleSansFlex.ttf').readAsBytes();
      final loader = FontLoader('Google Sans Flex')
        ..addFont(Future.value(ByteData.sublistView(font)));
      await loader.load();
    });
    const word = 'offWolf';
    final position = await _pumpWord(tester, word, mornye: false);
    Future<Uint8List> at(int milliseconds) async {
      position.value = Duration(milliseconds: milliseconds);
      await tester.pump();
      return _pixels(tester, word);
    }

    expect(_letters(tester, word), hasLength(word.length));
    // The letters take over 180 ms before the word and stand level then.
    final whole = await at(1810);
    final letters = await at(1830);
    var worst = 0;
    for (var i = 0; i < whole.length; i++) {
      worst = math.max(worst, (whole[i] - letters[i]).abs());
    }
    // Overlapping letters may differ by the rounding of their blend.
    expect(worst, lessThan(24));

    // The last "f" is not cut at the end of the line.
    final box = _letters(tester, word)!.last;
    final tops = await _tops(tester, word, [
      Rect.fromLTRB(box.right - 1, box.top, box.right + 2, box.bottom),
    ]);
    expect(tops.single, lessThan(box.bottom * _scale));
  });

  testWidgets('a short word and a low-end device keep the word whole', (
    tester,
  ) async {
    await _pumpWord(tester, 'home', mornye: true, end: _short);
    expect(_letters(tester, 'home'), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    await _pumpWord(tester, 'home', mornye: true, lowEnd: true);
    expect(_letters(tester, 'home'), isNull);
  });
}
