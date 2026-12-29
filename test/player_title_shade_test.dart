import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:audio_service/audio_service.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/models/settings.dart';
import 'package:mornye/widgets/material_player_backdrop.dart';
import 'package:mornye/widgets/player_metadata_title.dart';

import 'support/queue_player.dart';

const _key = ValueKey('page');
const _page = Size(400, 800);

/// The cover's box on [_page], which ends here.
const _foot = 800 * 0.56;

double _luminance(Color color) => color.computeLuminance();

double _contrast(Color a, Color b) {
  final (one, other) = (_luminance(a), _luminance(b));
  return (math.max(one, other) + 0.05) / (math.min(one, other) + 0.05);
}

Future<File> _plainCover(Directory folder, Color color) async {
  final recorder = ui.PictureRecorder();
  Canvas(recorder).drawColor(color, BlendMode.src);
  final image = await recorder.endRecording().toImage(64, 64);
  final png = await image.toByteData(format: ui.ImageByteFormat.png);
  image.dispose();
  return File('${folder.path}/${color.toARGB32()}.png')
    ..writeAsBytesSync(png!.buffer.asUint8List());
}

void main() {
  late Directory folder;
  late Map<Color, File> covers;

  setUpAll(() async {
    folder = Directory.systemTemp.createTempSync('title_shade');
    covers = {
      for (final color in [Colors.white, Colors.black])
        color: await _plainCover(folder, color),
    };
  });
  tearDownAll(() => folder.deleteSync(recursive: true));

  Future<Uint8List> capture(
    WidgetTester tester,
    Color cover,
    ColorScheme scheme, {
    double? titleTop,
  }) async {
    tester.view.physicalSize = _page;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final top = ValueNotifier<double?>(titleTop);
    addTearDown(top.dispose);
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          home: RepaintBoundary(
            key: _key,
            child: MaterialPlayerBackdrop(
              mediaItem: MediaItem(
                id: 'song',
                title: 'Song',
                artUri: Uri.file(covers[cover]!.path),
              ),
              colorScheme: scheme,
              showArtwork: true,
              titleTop: top,
            ),
          ),
        ),
      ),
    );
    bool ready() => tester
        .widgetList<RawImage>(find.byType(RawImage))
        .every((image) => image.image != null);
    for (var i = 0; i < 100 && (i < 4 || !ready()); i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 5)),
      );
      await tester.pump(const Duration(milliseconds: 50));
    }
    expect(ready(), isTrue);
    final page = tester.renderObject<RenderRepaintBoundary>(find.byKey(_key));
    final bytes = await tester.runAsync(() async {
      final image = await page.toImage();
      final data = await image.toByteData();
      image.dispose();
      return data!.buffer.asUint8List();
    });
    // The next one starts from an empty page.
    await tester.pumpWidget(const SizedBox());
    return bytes!;
  }

  Color at(Uint8List page, double y) {
    final i = (y.floor() * _page.width.toInt() + 200) * 4;
    return Color.fromARGB(255, page[i], page[i + 1], page[i + 2]);
  }

  for (final brightness in Brightness.values) {
    for (final cover in [Colors.white, Colors.black]) {
      testWidgets(
        'the title reads on a ${cover == Colors.white ? 'white' : 'black'} '
        'cover in ${brightness.name}',
        (tester) async {
          final scheme = ColorScheme.fromSeed(
            seedColor: Colors.teal,
            brightness: brightness,
          );
          // High on the cover, as with two lines of title and one of lyrics.
          for (final top in [_foot - 130, _foot - 90, _foot - 40]) {
            final page = await capture(tester, cover, scheme, titleTop: top);
            for (var y = top; y < top + 64; y += 4) {
              final behind = at(page, y);
              expect(
                _contrast(scheme.onSurface, behind),
                greaterThan(4.5),
                reason: 'title at $top, row $y',
              );
              // The artist's line starts under the title's first, and reads
              // as on the blurred page under the cover (4.35:1 at worst).
              if (y < top + 34) continue;
              expect(
                _contrast(scheme.onSurfaceVariant, behind),
                greaterThan(4.3),
                reason: 'artist under a title at $top, row $y',
              );
            }
          }
        },
      );
    }
  }

  testWidgets('the cover stays bare well above the title, and whole where '
      'the title lies under it', (tester) async {
    final scheme = ColorScheme.fromSeed(
      seedColor: Colors.teal,
      brightness: Brightness.dark,
    );
    final bare = await capture(tester, Colors.white, scheme);
    final shaded = await capture(tester, Colors.white, scheme, titleTop: 360);
    final under = await capture(
      tester,
      Colors.white,
      scheme,
      titleTop: _foot + 20,
    );
    final untouched = 190 * _page.width.toInt() * 4;
    expect(shaded.sublist(0, untouched), bare.sublist(0, untouched));
    expect(at(shaded, 352), isNot(at(bare, 352)));
    expect(under, bare);
  });

  testWidgets('the shade knows where the title starts, on any title', (
    tester,
  ) async {
    Future<void> check(String title, {double textScale = 1}) async {
      await pumpQueuePlayer(
        tester,
        QueuePlayer([queueSong(title), queueSong('Next')]),
        settings: const AppSettings(playerCoverStyle: 'fullscreen'),
        textScale: textScale,
      );
      final backdrop = tester.widget<MaterialPlayerBackdrop>(
        find.byType(MaterialPlayerBackdrop),
      );
      expect(
        backdrop.titleTop!.value,
        closeTo(tester.getTopLeft(find.byType(PlayerMetadataTitle)).dy, 0.5),
        reason: '$title at $textScale',
      );
      await tester.pumpWidget(const SizedBox());
    }

    await check('One');
    await check('A long title that needs a second line on this phone');
    await check('One', textScale: 1.4);
  });
}
