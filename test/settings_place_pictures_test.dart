import 'dart:ui' as ui;

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/screens/settings/places/pictures/picture_canvas.dart';
import 'package:mornye/screens/settings/places/pictures/place_pictures.dart';
import 'package:mornye/screens/settings/places/place_motion.dart';
import 'package:mornye/screens/settings/places/settings_place.dart';
import 'package:mornye/utils/raster_snapshots.dart';

PictureLook _look({
  Brightness brightness = Brightness.dark,
  bool computer = false,
  bool still = false,
  TextDirection direction = TextDirection.ltr,
}) => PictureLook(
  scheme: ColorScheme.fromSeed(
    seedColor: const Color(0xFF6750A4),
    brightness: brightness,
  ),
  fontFamily: null,
  computer: computer,
  tablet: false,
  still: still,
  textDirection: direction,
);

// Not const, so that two of them are equal by value only.
PictureFacts _facts({double mix = .5}) => PictureFacts(
  songs: [
    for (var i = 0; i < 5; i++)
      PictureSong(title: 'Song $i', artist: 'Artist $i', album: 'Album'),
  ],
  songCount: 1284,
  equalizer: [for (var i = 0; i < 12; i++) i - 6.0],
  sameLoudness: true,
  mix: mix,
  autoplay: true,
  headphonesResume: true,
  movingBackground: true,
  lyricLine: true,
  romanize: true,
  translate: true,
  lyricsSources: const [
    PictureSource('a', 'Alpha'),
    PictureSource('b', 'Beta'),
  ],
  servers: 1,
  devices: 1,
  deviceConnected: true,
  looksForEpisodes: true,
  newEpisodes: 12,
  extensions: const [
    PictureSource('one', 'First'),
    PictureSource('two', 'Second'),
    PictureSource('three', 'Third'),
    PictureSource('four', 'Fourth'),
  ],
  files: const PictureFiles(
    folders: ['Music', PictureFiles.artist, PictureFiles.album],
    name: '${PictureFiles.title}.flac',
    folderCover: true,
  ),
  skippedTags: const ['isrc'],
  storage: const PictureStorage(
    songs: 18400000000,
    temporary: 640000000,
    covers: 412000000,
    movingCovers: 0,
    analysis: 96000000,
  ),
  backupOn: true,
  accounts: (lastfm: true, librefm: false, listenBrainz: false, discord: true),
  version: '1.2.3',
);

/// Paints [part] once; nothing is rasterized.
void _paint(
  PlacePictures pictures,
  SettingsPart part, {
  Size size = const Size(380, 226),
  double open = 1,
}) {
  final recorder = ui.PictureRecorder();
  pictures.paint(
    Canvas(recorder),
    part,
    const Offset(12, 20) & size,
    open: open,
    ground: pictures.look.scheme.primaryContainer,
    onGround: pictures.look.scheme.onPrimaryContainer,
  );
  recorder.endRecording().dispose();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const sizes = [Size(160, 86), Size(380, 226), Size(764, 340), Size(440, 460)];

  for (final (name, facts) in [
    ('an empty library', const PictureFacts()),
    ('a full one', _facts()),
  ]) {
    test('every picture paints with $name', () {
      for (final brightness in Brightness.values) {
        for (final still in [false, true]) {
          for (final computer in [false, true]) {
            final pictures = PlacePictures()
              ..look = _look(
                brightness: brightness,
                still: still,
                computer: computer,
              )
              ..facts = facts;
            for (final part in SettingsPart.values) {
              for (final size in sizes) {
                for (final open in [0.0, .5, 1.0]) {
                  expect(
                    () => _paint(pictures, part, size: size, open: open),
                    returnsNormally,
                    reason: '$part at $size, open $open',
                  );
                }
              }
              pictures.step(1 / 60);
            }
            pictures.dispose();
          }
        }
      }
    });
  }

  testWidgets('the small download cover waits for a surface to rasterize', (
    tester,
  ) async {
    const surface = MethodChannel('com.zarz.mornye/surface');
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(surface, (_) async => false);
    addTearDown(() {
      messenger.setMockMethodCallHandler(surface, null);
      RasterSnapshots.debugReset();
    });
    await RasterSnapshots.start();
    final motion = PlaceMotion();
    final kit = PictureCanvas();
    addTearDown(motion.dispose);
    addTearDown(kit.dispose);
    var repaints = 0;
    motion.addListener(() => repaints++);
    List<Symbol> draw() {
      final canvas = TestRecordingCanvas();
      kit
        ..canvas = canvas
        ..coarseCover(0, 26, 60, 20, 20, 0);
      return [
        for (final call in canvas.invocations) call.invocation.memberName,
      ];
    }

    final waiting = draw();
    expect(waiting, isNot(contains(#drawImageRect)));
    expect(waiting, contains(#drawPath));
    await messenger.handlePlatformMessage(
      surface.name,
      surface.codec.encodeMethodCall(const MethodCall('displayed', true)),
      (_) {},
    );
    expect(repaints, 1);
    expect(draw(), contains(#drawImageRect));
  });

  test('covers have the colors of the theme', () async {
    for (final seed in const [Color(0xFF6750A4), Color(0xFF2E7D32)]) {
      final scheme = ColorScheme.fromSeed(seedColor: seed);
      final kit = PictureCanvas()
        ..look = PictureLook(
          scheme: scheme,
          fontFamily: null,
          computer: false,
          tablet: false,
          still: true,
          textDirection: TextDirection.ltr,
        );
      final recorder = ui.PictureRecorder();
      kit
        ..canvas = Canvas(recorder)
        ..cover(0, 20, 20, 20)
        ..coarseCover(0, 26, 60, 20, 20, 0);
      final image = await recorder.endRecording().toImage(80, 40);
      final pixels = (await image.toByteData())!;
      // The middle of each lies on the large shape of the first cover.
      for (final x in [24, 64]) {
        final at = (20 * 80 + x) * 4;
        expect(
          Color.fromARGB(
            pixels.getUint8(at + 3),
            pixels.getUint8(at),
            pixels.getUint8(at + 1),
            pixels.getUint8(at + 2),
          ).toARGB32(),
          scheme.primary.toARGB32(),
        );
      }
      image.dispose();
      kit.dispose();
    }
  });

  test('every picture paints right to left', () {
    final pictures = PlacePictures()
      ..look = _look(direction: TextDirection.rtl)
      ..facts = _facts();
    addTearDown(pictures.dispose);
    for (final part in SettingsPart.values) {
      expect(() => _paint(pictures, part), returnsNormally, reason: '$part');
    }
  });

  test('facts are equal by what they say', () {
    expect(_facts(), _facts());
    expect(_facts().hashCode, _facts().hashCode);
    expect(_facts(), isNot(_facts(mix: .6)));
    expect(_facts(), isNot(const PictureFacts()));
    const words = PictureWords(home: 'Start');
    expect(_facts().copyWith(words: words).words.home, 'Start');
    expect(_facts().copyWith(words: words), isNot(_facts()));
    expect(_facts().copyWith(), _facts());
  });

  test('every picture comes to rest after a change', () {
    for (final part in SettingsPart.values) {
      final pictures = PlacePictures()..look = _look();
      _paint(pictures, part);
      for (var i = 0; i < 5; i++) {
        pictures.step(1 / 60);
        _paint(pictures, part);
      }
      pictures.facts = _facts();
      expect(pictures.isSettling, isTrue);
      var frames = 0;
      while (pictures.isSettling && frames < 600) {
        pictures.step(1 / 60, drift: 0);
        _paint(pictures, part);
        frames++;
      }
      expect(pictures.isSettling, isFalse, reason: '$part still moves');
      pictures.dispose();
    }
  });

  test('with reduced motion a change is there at once', () {
    for (final part in SettingsPart.values) {
      final pictures = PlacePictures()..look = _look(still: true);
      _paint(pictures, part);
      pictures.facts = _facts();
      for (var i = 0; i < 4; i++) {
        _paint(pictures, part);
        pictures.step(1 / 60);
      }
      expect(pictures.isSettling, isFalse, reason: '$part still moves');
      pictures.dispose();
    }
  });

  testWidgets('drifting pictures leave the display ticker and rest offscreen', (
    tester,
  ) async {
    final motion = PlaceMotion()..update(look: _look());
    addTearDown(motion.dispose);
    final grid = Object();
    final page = Object();
    motion.show(grid, true);
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 16));
    }
    expect(motion.isMoving, isTrue);
    expect(tester.hasRunningAnimations, isFalse);
    var repaints = 0;
    motion.addListener(() {
      repaints++;
      // The next line starts its own spring during an otherwise idle drift.
      _paint(motion.pictures, SettingsPart.reading);
    });
    for (var i = 0; i < 500; i++) {
      await tester.pump(const Duration(milliseconds: 8));
    }
    expect(repaints, inInclusiveRange(116, 118));

    motion.show(page, true);
    motion.show(grid, false);
    expect(motion.isMoving, isTrue);
    motion.show(page, false);
    expect(motion.isMoving, isFalse);
    motion.wake();
    expect(motion.isMoving, isFalse);
    motion.show(grid, true);
    await tester.pump(const Duration(seconds: 13));
    expect(motion.isMoving, isFalse);
  });
}
