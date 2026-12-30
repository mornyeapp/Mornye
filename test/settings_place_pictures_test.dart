import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/models/playback_output.dart';
import 'package:mornye/models/lock_look_ready.dart';
import 'package:mornye/models/player_look.dart';
import 'package:mornye/models/player_look_ready.dart';
import 'package:mornye/screens/settings/places/pictures/picture_canvas.dart';
import 'package:mornye/screens/settings/places/pictures/picture_type.dart';
import 'package:mornye/screens/settings/places/pictures/place_pictures.dart';
import 'package:mornye/screens/settings/places/place_motion.dart';
import 'package:mornye/screens/settings/places/settings_place.dart';
import 'package:mornye/utils/raster_snapshots.dart';

PictureLook _look({
  Brightness brightness = Brightness.dark,
  bool computer = false,
  bool tablet = false,
  bool still = false,
  double pixelRatio = 1,
  TextDirection direction = TextDirection.ltr,
}) => PictureLook(
  scheme: ColorScheme.fromSeed(
    seedColor: const Color(0xFF6750A4),
    brightness: brightness,
  ),
  fontFamily: null,
  computer: computer,
  tablet: tablet,
  still: still,
  textDirection: direction,
  pixelRatio: pixelRatio,
);

// Not const, so that two of them are equal by value only.
PictureFacts _facts({
  double mix = .5,
  PlayerLook? player,
  PlayerLook? lockLook,
  bool coverWhole = false,
}) => PictureFacts(
  player: player,
  lockLook: lockLook,
  coverWhole: coverWhole,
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

  test('word masks follow the ink and only draw the current frame', () async {
    final type = PictureType()..dress(_look());
    addTearDown(type.dispose);
    const lines = ['A B'];
    final first = type.movingWords(lines, 700)!;
    first.add('A', 0, 24, 20, Colors.red);
    final next = type.movingWords(lines, 700)!;
    expect(next, same(first));
    const color = Color(0x8000ff00);
    next.add('B', 48, 24, 20, color);
    final recorder = ui.PictureRecorder();
    next.paint(Canvas(recorder));
    final picture = recorder.endRecording();
    final image = await picture.toImage(96, 36);
    picture.dispose();
    final data = (await image.toByteData())!.buffer.asUint8List();
    image.dispose();
    var green = 0;
    var outside = 0;
    for (var i = 0; i < data.length; i += 4) {
      if (i ~/ 4 % 96 < 40) outside += data[i + 3];
      if (data[i + 1] > green) green = data[i + 1];
    }
    expect(outside, 0);
    expect(green, closeTo(128, 1));
    type.dress(_look(direction: TextDirection.rtl));
    expect(type.movingWords(lines, 700), isNot(same(first)));
    expect(type.movingWords(['W' * 100], 700), isNull);
  });

  testWidgets('memory pressure frees the word mask until its next use', (
    tester,
  ) async {
    final motion = PlaceMotion()..update(look: _look(pixelRatio: 2.625));
    final masks = <ui.Image>[];
    final previous = ui.Image.onCreate;
    ui.Image.onCreate = (image) {
      previous?.call(image);
      if (image.width > 512 && image.height > 256) masks.add(image);
    };
    try {
      final pictures = motion.pictures;
      void draw() {
        pictures.paint(
          TestRecordingCanvas(),
          SettingsPart.reading,
          const Rect.fromLTWH(0, 0, 320, 200),
          open: .5,
          tile: const Size(160, 106),
          head: const Size(380, 226),
          ground: Colors.black,
          onGround: Colors.white,
        );
      }

      draw();
      draw();
      expect(masks, hasLength(1));
      expect(masks.single.debugDisposed, isFalse);
      tester.binding.handleMemoryPressure();
      tester.binding.handleMemoryPressure();
      await tester.pump();
      expect(masks.single.debugDisposed, isTrue);
      expect(motion.isMoving, isFalse);
      draw();
      expect(masks, hasLength(2));
      expect(masks.last.debugDisposed, isFalse);
      pictures.look = _look(pixelRatio: 2.625, direction: TextDirection.rtl);
      draw();
      expect(masks, hasLength(3));
      expect(masks[1].debugDisposed, isTrue);
    } finally {
      ui.Image.onCreate = previous;
      motion.dispose();
    }
    expect(masks.last.debugDisposed, isTrue);
    tester.binding.handleMemoryPressure();
  });

  test('the lyrics preview keeps native text at rest and at low density', () {
    final pictures = PlacePictures();
    addTearDown(pictures.dispose);
    List<Symbol> draw(double ratio, double open) {
      pictures.look = _look(pixelRatio: ratio);
      final canvas = TestRecordingCanvas();
      pictures.paint(
        canvas,
        SettingsPart.reading,
        const Rect.fromLTWH(0, 0, 320, 200),
        open: open,
        tile: const Size(160, 106),
        head: const Size(380, 226),
        ground: Colors.black,
        onGround: Colors.white,
      );
      return [
        for (final entry in canvas.invocations) entry.invocation.memberName,
      ];
    }

    for (final value in [0.0, 1.0]) {
      expect(draw(3, value), contains(#drawParagraph));
      expect(draw(3, value), isNot(contains(#drawAtlas)));
    }
    expect(draw(1, .5), contains(#drawParagraph));
    expect(draw(1, .5), isNot(contains(#drawAtlas)));
    expect(draw(2.625, .5).where((op) => op == #drawAtlas), hasLength(1));
    pictures.facts = const PictureFacts(lyricsScale: 1.4);
    expect(draw(2.625, 1).where((op) => op == #drawAtlas), hasLength(1));
    pictures.step(1 / 120, drift: 0);
    expect(draw(1, 1), contains(#drawParagraph));
    pictures.step(1.5, drift: 0);
    expect(draw(2.625, 1), contains(#drawParagraph));
    expect(draw(2.625, 1), isNot(contains(#drawAtlas)));
  });

  test('painting a label also measures it for the next size', () {
    final type = PictureType()..dress(_look());
    addTearDown(type.dispose);
    final canvas = TestRecordingCanvas();
    for (final limit in [double.infinity, 300.0]) {
      type.clear();
      final width = type.paint(
        canvas,
        'Label',
        0,
        0,
        16,
        500,
        Colors.blue,
        maxWidth: limit,
      );
      expect(type.widthOf('Label', 32, 500), closeTo(width * 2, .001));
      expect(type.cachedParagraphs, 1);
      final clipped = type.paint(
        canvas,
        'Label',
        0,
        0,
        16,
        500,
        Colors.blue,
        maxWidth: width / 2,
      );
      expect(clipped, lessThanOrEqualTo(width / 2));
      expect(type.widthOf('Label', 16, 500), closeTo(width, .001));
      expect(type.cachedParagraphs, 2);
    }
  });

  test('the word mask reuses the paragraphs measured for wrapping', () {
    final type = PictureType()..dress(_look());
    addTearDown(type.dispose);
    type.widthOf('First', 1, 700);
    type.widthOf('Next', 1, 700);
    expect(type.cachedParagraphs, 2);
    expect(type.movingWords(const ['First Next'], 700), isNotNull);
    expect(type.cachedParagraphs, 2);
  });

  test('pictures reuse paragraphs while the painted colour stays the same', () {
    final type = PictureType()..dress(_look());
    addTearDown(type.dispose);
    for (final icon in [false, true]) {
      Object paragraph(double alpha) {
        final canvas = TestRecordingCanvas();
        final color = Colors.black.withValues(alpha: alpha);
        if (icon) {
          type.paintGlyph(canvas, Icons.home_outlined, 36, color);
        } else {
          type.paint(canvas, 'Sample', 1, 2, 32, 700, color);
        }
        return canvas.invocations
                .singleWhere(
                  (entry) => entry.invocation.memberName == #drawParagraph,
                )
                .invocation
                .positionalArguments
                .first
            as Object;
      }

      final first = paragraph(1);
      expect(paragraph(.9999), same(first));
      expect(paragraph(.99), isNot(same(first)));
    }
  });

  for (final (part, before, after) in [
    (SettingsPart.text, const Size(350, 279.99), const Size(350, 280.01)),
    (SettingsPart.language, const Size(270, 145.69), const Size(270, 145.71)),
    (SettingsPart.language, const Size(400, 259.99), const Size(400, 260.01)),
    (SettingsPart.language, const Size(559.99, 330), const Size(560.01, 330)),
  ]) {
    test('the first words of ${part.name} stay in place across $before', () {
      final pictures = PlacePictures()
        ..look = _look()
        ..facts = _facts();
      addTearDown(pictures.dispose);
      Offset first(Size size) {
        final canvas = TestRecordingCanvas();
        pictures.paint(
          canvas,
          part,
          Offset.zero & size,
          open: .52,
          ground: pictures.look.scheme.primaryContainer,
          onGround: pictures.look.scheme.onPrimaryContainer,
        );
        final move = canvas.invocations.firstWhere(
          (entry) => entry.invocation.memberName == #translate,
        );
        final args = move.invocation.positionalArguments;
        return Offset(args.first as double, args.last as double);
      }

      final start = first(before);
      expect((first(after) - start).distance, lessThan(.25));
      expect(first(before), start);
    });
  }

  for (final (name, facts) in [
    ('an empty library', const PictureFacts()),
    ('a full one', _facts()),
    for (final output in PlaybackOutput.values) ...[
      (
        '${output.name} at work',
        PictureFacts(
          hasDirectOutput: true,
          output: output,
          usbDac: true,
          songRate: 192000,
        ),
      ),
      (
        '${output.name} refused or without its DAC',
        PictureFacts(
          hasDirectOutput: true,
          output: output,
          outputRefused: true,
        ),
      ),
    ],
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

  for (final computer in const [false, true]) {
    final where = computer ? 'a computer' : 'a phone';
    test('every player people can choose is drawn on $where', () {
      final pictures = PlacePictures()
        ..look = _look(computer: computer, pixelRatio: 2)
        ..facts = _facts();
      final open = <ui.Image>{};
      final (made, freed) = (ui.Image.onCreate, ui.Image.onDispose);
      ui.Image.onCreate = (image) {
        made?.call(image);
        if (image.width > 300) open.add(image);
      };
      ui.Image.onDispose = (image) {
        freed?.call(image);
        open.remove(image);
      };
      int images() {
        final canvas = TestRecordingCanvas();
        pictures.paint(
          canvas,
          SettingsPart.player,
          const Rect.fromLTWH(0, 0, 380, 226),
          open: 1,
          ground: Colors.black,
          onGround: Colors.white,
        );
        return canvas.invocations
            .where((call) => call.invocation.memberName == #drawImageRect)
            .length;
      }

      try {
        expect(images(), 0);
        for (final look in readyPlayerLooks) {
          if (look.isClassic) continue;
          final first = pictures.facts.player == null;
          pictures.facts = _facts(player: look);
          var most = images();
          expect(pictures.isSettling, isTrue, reason: look.id);
          for (var i = 0; i < 600 && pictures.isSettling; i++) {
            pictures.step(1 / 60);
            most = math.max(most, images());
          }
          expect(pictures.isSettling, isFalse, reason: look.id);
          // The one before it is gone, and its images with the next change.
          final rest = images();
          expect(rest, greaterThan(0), reason: look.id);
          expect(rest, first ? most : lessThan(most), reason: look.id);
          expect(open.length, lessThanOrEqualTo(4), reason: look.id);
        }
        pictures.dispose();
        expect(open, isEmpty);
      } finally {
        ui.Image.onCreate = made;
        ui.Image.onDispose = freed;
      }
    });
  }

  for (final where in const ['a phone', 'a tablet', 'a computer']) {
    test('the lock screen people chose is drawn on $where', () async {
      await initializeDateFormatting('en');
      final pictures = PlacePictures()
        ..look = _look(
          computer: where == 'a computer',
          tablet: where == 'a tablet',
        )
        ..facts = _facts();
      addTearDown(pictures.dispose);
      _paint(pictures, SettingsPart.lock);
      for (final look in readyLockLooks) {
        if (lockStyleOf(look) != null) continue;
        pictures.facts = _facts(lockLook: look);
        expect(pictures.isSettling, isTrue, reason: look.id);
        for (var i = 0; i < 600 && pictures.isSettling; i++) {
          pictures.step(1 / 60);
          _paint(pictures, SettingsPart.lock);
        }
        expect(pictures.isSettling, isFalse, reason: look.id);
      }
    });
  }

  testWidgets('covers and moving words wait for a surface to rasterize', (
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
    const lines = ['A B'];
    expect(kit.type.movingWords(lines, 700), isNull);
    expect(waiting, isNot(contains(#drawImageRect)));
    expect(waiting, contains(#drawPath));
    await messenger.handlePlatformMessage(
      surface.name,
      surface.codec.encodeMethodCall(const MethodCall('displayed', true)),
      (_) {},
    );
    expect(repaints, 1);
    expect(draw(), contains(#drawImageRect));
    expect(kit.type.movingWords(lines, 700), isNotNull);
  });

  for (final (part, size) in const [
    (SettingsPart.theme, Size(354, 162)),
    (SettingsPart.layout, Size(172, 95)),
    (SettingsPart.player, Size(172, 95)),
  ]) {
    test('${part.name} skips the hidden end of its miniature app', () async {
      final pictures = PlacePictures()
        ..look = _look(still: true)
        ..facts = _facts();
      addTearDown(pictures.dispose);
      final room = Offset.zero & size;
      void draw(Canvas canvas, double bottom) {
        pictures.paint(
          canvas,
          part,
          room,
          open: 0,
          ground: pictures.look.scheme.primaryContainer,
          onGround: pictures.look.scheme.onPrimaryContainer,
          visibleBottom: bottom,
        );
      }

      int commands(double bottom) {
        final canvas = TestRecordingCanvas();
        draw(canvas, bottom);
        return canvas.invocations.length;
      }

      Future<Uint8List> pixels(double clip, double bottom) async {
        final recorder = ui.PictureRecorder();
        final canvas = Canvas(recorder)
          ..scale(2)
          ..clipRect(Rect.fromLTWH(0, 0, size.width, clip));
        draw(canvas, bottom);
        final picture = recorder.endRecording();
        final image = await picture.toImage(
          (2 * size.width).ceil(),
          (2 * clip).ceil(),
        );
        final data = await image.toByteData();
        image.dispose();
        picture.dispose();
        return data!.buffer.asUint8List();
      }

      for (final clip in [size.height, size.height * 1.2, size.height * 1.8]) {
        // A part sliding upward exposes more of the same miniature.
        expect(await pixels(clip, clip), await pixels(clip, double.infinity));
      }
      expect(commands(size.height), lessThan(commands(double.infinity)));
    });
  }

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
    expect(_facts(), isNot(_facts(coverWhole: true)));
    expect(_facts(), isNot(_facts(lockLook: readyLockLooks.last)));
    expect(
      _facts(lockLook: readyLockLooks.last).copyWith().lockLook,
      readyLockLooks.last,
    );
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

  testWidgets('closing Settings mid-opening never restarts a disposed clock', (
    tester,
  ) async {
    final grid = Object();
    final place = Object();
    final motion = PlaceMotion()
      ..update(look: _look(), drift: false)
      ..show(grid, true)
      ..show(place, true);
    await tester.pump();
    expect(motion.isMoving, isTrue);
    // The scope can go before either viewer finishes unmounting.
    motion.dispose();
    motion.show(grid, false);
    motion.show(place, false);
    expect(tester.hasRunningAnimations, isFalse);
  });
}
