import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/models/settings.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/theme/app_motion.dart';
import 'package:mornye/theme/material_motion.dart';
import 'package:mornye/widgets/app_icon.dart';
import 'package:mornye/widgets/player_artwork.dart';

import 'support/animated_cover.dart';
import 'support/fixed_settings.dart';

void main() {
  testWidgets('track animation follows motion settings and player visibility', (
    tester,
  ) async {
    final folder = await tester.runAsync(() async {
      final folder = await Directory.systemTemp.createTemp('player-cover-');
      await File(
        '${folder.path}/cover.gif',
      ).writeAsBytes(base64Decode(animatedCoverGif));
      await File('${folder.path}/poster.png').writeAsBytes(
        base64Decode(
          'iVBORw0KGgoAAAANSUhEUgAAAAIAAAACCAIAAAD91JpzAAAAEElEQVR4nGP8zwACTGCSAQANHQEDgslx/wAAAABJRU5ErkJggg==',
        ),
      );
      return folder;
    });
    final moving = '${folder!.path}/cover.gif';
    final poster = '${folder.path}/poster.png';
    addTearDown(() => folder.delete(recursive: true));
    for (final (enabled, reduced, disabled, visible) in [
      (true, false, false, true),
      (false, false, false, true),
      (true, true, false, true),
      (true, false, true, true),
      (true, false, false, false),
    ]) {
      await tester.pumpWidget(
        ProviderScope(
          key: ValueKey((enabled, reduced, disabled, visible)),
          overrides: [
            settingsProvider.overrideWith(
              () => FixedSettingsNotifier(
                AppSettings(motionArtworkEnabled: enabled),
              ),
            ),
          ],
          child: MediaQuery(
            data: MediaQueryData(
              reduceMotion: reduced,
              disableAnimations: disabled,
            ),
            child: TickerMode(
              enabled: visible,
              child: PlayerArtwork(
                artUri: poster,
                trackAnimation: moving,
                colorScheme: const ColorScheme.dark(),
              ),
            ),
          ),
        ),
      );
      final image = tester.widget<Image>(find.byType(Image)).image as FileImage;
      expect(
        image.file.path,
        enabled && !reduced && !disabled && visible ? moving : poster,
      );
    }
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('a large cover waits behind the small one already decoded', (
    tester,
  ) async {
    final path = await tester.runAsync(() async {
      final folder = await Directory.systemTemp.createTemp('player-cover-');
      final recorder = ui.PictureRecorder();
      Canvas(recorder).drawColor(Colors.teal, BlendMode.src);
      final image = await recorder.endRecording().toImage(400, 400);
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      image.dispose();
      final file = File('${folder.path}/cover.png');
      await file.writeAsBytes(bytes!.buffer.asUint8List());
      return file.path;
    });
    addTearDown(() => File(path!).parent.delete(recursive: true));
    addTearDown(PaintingBinding.instance.imageCache.clear);
    Widget cover({int? width, AppMotionSpec? crossfade}) => MediaQuery(
      data: const MediaQueryData(),
      child: Directionality(
        textDirection: TextDirection.ltr,
        child: PlayerArtwork(
          artUri: path,
          colorScheme: const ColorScheme.light(),
          cacheWidth: width,
          crossfade: crossfade,
        ),
      ),
    );
    const fade = AppMotionSpec(Duration(milliseconds: 200), Curves.linear);

    // Nothing at hand: the note, and no decode of a second size.
    await tester.pumpWidget(cover(width: 300));
    expect(find.byType(Image), findsOneWidget);
    await tester.pumpWidget(cover(width: 300, crossfade: fade));
    expect(find.byType(AppIcon), findsOneWidget);
    expect(find.byType(Image), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    PaintingBinding.instance.imageCache
      ..clear()
      ..clearLiveImages();

    await tester.runAsync(() async {
      await precacheImage(
        ResizeImage(
          FileImage(File(path!)),
          width: PlayerArtwork.miniCacheWidth,
        ),
        tester.element(find.byType(SizedBox)),
      );
    });
    for (final crossfade in [null, fade]) {
      await tester.pumpWidget(cover(width: 300, crossfade: crossfade));
      expect(find.byType(AppIcon), findsNothing);
      expect(
        tester.widgetList<RawImage>(find.byType(RawImage)).first.image?.width,
        PlayerArtwork.miniCacheWidth,
      );
      await tester.pumpWidget(const SizedBox());
      PaintingBinding.instance.imageCache.evict(
        await ResizeImage(
          FileImage(File(path!)),
          width: 300,
        ).obtainKey(ImageConfiguration.empty),
      );
    }
  });

  testWidgets('a cover that decodes late fades in, one at hand is there', (
    tester,
  ) async {
    final file = await tester.runAsync(() async {
      final folder = await Directory.systemTemp.createTemp('late-cover-');
      final recorder = ui.PictureRecorder();
      Canvas(recorder).drawColor(Colors.teal, BlendMode.src);
      final image = await recorder.endRecording().toImage(40, 40);
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      image.dispose();
      return File(
        '${folder.path}/cover.png',
      ).writeAsBytes(bytes!.buffer.asUint8List());
    });
    addTearDown(() => file!.parent.delete(recursive: true));
    final cache = PaintingBinding.instance.imageCache;
    addTearDown(cache.clear);
    double opacity() => tester
        .widgetList<FadeTransition>(
          find.ancestor(
            of: find.byType(RawImage),
            matching: find.byType(FadeTransition),
          ),
        )
        .fold(1, (all, fade) => all * fade.opacity.value);
    const crossfade = AppMotionSpec(Duration(milliseconds: 200), Curves.linear);
    for (final motion in [null, crossfade]) {
      cache
        ..clear()
        ..clearLiveImages();
      final cover = MaterialApp(
        home: PlayerArtwork(
          artUri: file!.path,
          colorScheme: const ColorScheme.light(),
          cacheWidth: PlayerArtwork.miniCacheWidth,
          crossfade: motion,
        ),
      );
      await tester.pumpWidget(cover);
      final drawn = find.byWidgetPredicate(
        (widget) => widget is RawImage && widget.image != null,
      );
      for (var i = 0; i < 20 && drawn.evaluate().isEmpty; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 10)),
        );
        await tester.pump();
      }
      expect(drawn, findsOneWidget);
      expect(opacity(), lessThan(0.1));
      await tester.pump(const Duration(seconds: 1));
      expect(opacity(), 1);

      await tester.pumpWidget(const SizedBox());
      await tester.pumpWidget(cover);
      expect(drawn, findsOneWidget);
      expect(opacity(), 1);
      await tester.pumpWidget(const SizedBox());
    }
  });

  Future<List<int>> transitionWidths(
    WidgetTester tester,
    List<Size> sizes,
    double devicePixelRatio, {
    MaterialMotionTier tier = MaterialMotionTier.flagship,
  }) async {
    final widths = <int>[];
    for (final size in sizes) {
      await tester.pumpWidget(
        MediaQuery(
          data: MediaQueryData(size: size, devicePixelRatio: devicePixelRatio),
          child: MaterialMotionScope(
            tier: tier,
            child: Builder(
              builder: (context) {
                widths.add(PlayerArtwork.transitionCacheWidth(context));
                return const SizedBox.shrink();
              },
            ),
          ),
        ),
      );
    }
    return widths;
  }

  testWidgets('player rotation shares one artwork decode size', (tester) async {
    final widths = await transitionWidths(tester, [
      const Size(400, 900),
      const Size(900, 400),
      const Size(400, 900),
    ], 3);
    expect(widths, [1782, 1782, 1782]);
  });

  testWidgets('a full-bleed cover decodes as tall as it is drawn', (
    tester,
  ) async {
    // 0.66 of a 914 dp screen is 603 dp, wider than the 411 dp screen.
    final widths = await transitionWidths(tester, [
      const Size(411, 914),
    ], 2.625);
    expect(widths.single, greaterThan((411 * 2.625).round()));
    expect(widths.single, (914 * 0.66 * 2.625).round());
  });

  testWidgets('a wide window follows its short side when that is larger', (
    tester,
  ) async {
    final widths = await transitionWidths(tester, [const Size(1000, 800)], 1);
    expect(widths.single, 800);
  });

  testWidgets('the artwork decode stops at 2048 pixels', (tester) async {
    final widths = await transitionWidths(tester, [const Size(400, 1000)], 4);
    expect(widths.single, 2048);
    // A smaller budget stays at the largest size covers are stored at.
    final small = await transitionWidths(
      tester,
      [const Size(400, 1000)],
      4,
      tier: MaterialMotionTier.mid,
    );
    expect(small.single, 1280);
  });

  testWidgets(
    'track changes retain the decoded cover while the next image loads',
    (tester) async {
      final cache = PaintingBinding.instance.imageCache;
      addTearDown(() {
        cache.clear();
        cache.clearLiveImages();
      });
      Future<ui.Image> pixel(Color color) async {
        final recorder = ui.PictureRecorder();
        Canvas(recorder).drawColor(color, BlendMode.src);
        final picture = recorder.endRecording();
        final image = await picture.toImage(1, 1);
        picture.dispose();
        return image;
      }

      final first = await tester.runAsync(() => pixel(Colors.red));
      final second = await tester.runAsync(() => pixel(Colors.blue));
      final pending = Completer<ImageInfo>();
      cache.putIfAbsent(
        FileImage(File('/cover-first.png')),
        () => OneFrameImageStreamCompleter(
          Future.value(ImageInfo(image: first!)),
        ),
      );
      cache.putIfAbsent(
        FileImage(File('/cover-second.png')),
        () => OneFrameImageStreamCompleter(pending.future),
      );
      Widget app(String path) => MaterialApp(
        home: PlayerArtwork(
          artUri: path,
          colorScheme: const ColorScheme.dark(),
        ),
      );
      await tester.pumpWidget(app('/cover-first.png'));
      await tester.pump();
      final displayed = tester.widget<RawImage>(find.byType(RawImage)).image;
      expect(displayed, isNotNull);
      await tester.pumpWidget(app('/cover-second.png'));
      expect(
        tester.widget<RawImage>(find.byType(RawImage)).image,
        same(displayed),
      );
      expect(find.byIcon(Icons.music_note), findsNothing);
      pending.complete(ImageInfo(image: second!));
      await tester.pumpAndSettle();
      expect(
        tester.widget<RawImage>(find.byType(RawImage)).image,
        isNot(same(displayed)),
      );
      expect(find.byIcon(Icons.music_note), findsNothing);
      await tester.pumpWidget(const SizedBox());
    },
  );

  for (final reducedMotion in [false, true]) {
    testWidgets('a crossfade reveals the next cover only once it has a frame '
        '(reduced motion: $reducedMotion)', (tester) async {
      final cache = PaintingBinding.instance.imageCache;
      addTearDown(() {
        cache.clear();
        cache.clearLiveImages();
      });
      Future<ui.Image> pixel(Color color) async {
        final recorder = ui.PictureRecorder();
        Canvas(recorder).drawColor(color, BlendMode.src);
        final picture = recorder.endRecording();
        final image = await picture.toImage(1, 1);
        picture.dispose();
        return image;
      }

      final first = await tester.runAsync(() => pixel(Colors.red));
      final second = await tester.runAsync(() => pixel(Colors.blue));
      final pending = Completer<ImageInfo>();
      cache.putIfAbsent(
        FileImage(File('/fade-first.png')),
        () => OneFrameImageStreamCompleter(
          Future.value(ImageInfo(image: first!)),
        ),
      );
      cache.putIfAbsent(
        FileImage(File('/fade-second.png')),
        () => OneFrameImageStreamCompleter(pending.future),
      );
      Widget app(String path) => MaterialApp(
        home: MediaQuery(
          data: MediaQueryData(disableAnimations: reducedMotion),
          child: PlayerArtwork(
            artUri: path,
            colorScheme: const ColorScheme.dark(),
            crossfade: const AppMotionSpec(
              Duration(milliseconds: 200),
              Curves.linear,
            ),
          ),
        ),
      );
      List<ui.Image?> shown() => [
        for (final image in tester.widgetList<RawImage>(find.byType(RawImage)))
          image.image,
      ];

      await tester.pumpWidget(app('/fade-first.png'));
      await tester.pump();
      final displayed = shown().single;
      expect(displayed, isNotNull);

      // The old cover stays while the next one decodes.
      await tester.pumpWidget(app('/fade-second.png'));
      await tester.pump(const Duration(milliseconds: 300));
      expect(shown(), [same(displayed)]);

      pending.complete(ImageInfo(image: second!));
      // The decoded frame lands a frame later; the fade starts after it.
      for (var frame = 0; frame < 6; frame++) {
        await tester.pump(const Duration(milliseconds: 16));
      }
      if (reducedMotion) {
        expect(shown().single, isNot(same(displayed)));
      } else {
        // Both covers paint mid-fade, the new one over the old one.
        expect(shown(), hasLength(2));
        expect(shown().first, same(displayed));
        final fade = tester.widget<FadeTransition>(
          find
              .ancestor(
                of: find.byType(RawImage).last,
                matching: find.byType(FadeTransition),
              )
              .first,
        );
        expect(fade.opacity.value, inExclusiveRange(0, 1));
      }

      await tester.pump(const Duration(milliseconds: 200));
      expect(shown().single, isNot(same(displayed)));
      expect(find.byIcon(Icons.music_note), findsNothing);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    });
  }

  testWidgets('a cover that comes while hidden swaps in without a fade', (
    tester,
  ) async {
    final cache = PaintingBinding.instance.imageCache;
    addTearDown(() {
      cache.clear();
      cache.clearLiveImages();
    });
    Future<ui.Image> pixel(Color color) async {
      final recorder = ui.PictureRecorder();
      Canvas(recorder).drawColor(color, BlendMode.src);
      final picture = recorder.endRecording();
      final image = await picture.toImage(1, 1);
      picture.dispose();
      return image;
    }

    for (final (path, color) in [
      ('/hidden-first.png', Colors.red),
      ('/hidden-second.png', Colors.blue),
    ]) {
      final image = await tester.runAsync(() => pixel(color));
      cache.putIfAbsent(
        FileImage(File(path)),
        () => OneFrameImageStreamCompleter(
          Future.value(ImageInfo(image: image!)),
        ),
      );
    }
    Widget app(String path, {bool hidden = false}) => MaterialApp(
      home: TickerMode(
        enabled: !hidden,
        child: PlayerArtwork(
          artUri: path,
          colorScheme: const ColorScheme.dark(),
          crossfade: const AppMotionSpec(
            Duration(milliseconds: 200),
            Curves.linear,
          ),
        ),
      ),
    );
    List<ui.Image?> shown() => [
      for (final image in tester.widgetList<RawImage>(find.byType(RawImage)))
        image.image,
    ];

    await tester.pumpWidget(app('/hidden-first.png'));
    await tester.pump();
    final displayed = shown().single;
    await tester.pumpWidget(app('/hidden-first.png', hidden: true));
    // Shown again with the next cover in the same frame, as a bar under a
    // closing player is.
    await tester.pumpWidget(app('/hidden-second.png'));
    for (var frame = 0; frame < 3; frame++) {
      await tester.pump();
    }
    expect(shown().single, isNot(same(displayed)));
    expect(tester.hasRunningAnimations, isFalse);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });

  for (final sameFrame in [false, true]) {
    testWidgets('a cover decoded under the player is ready on return '
        '(song changed as the bar hid: $sameFrame)', (tester) async {
      const path = '/pending-under-player.png';
      final cache = PaintingBinding.instance.imageCache;
      final pending = Completer<ImageInfo>();
      final key = FileImage(File(path));
      cache.putIfAbsent(
        key,
        () => OneFrameImageStreamCompleter(pending.future),
      );
      addTearDown(() => cache.evict(key));
      Widget bar(String? song, {bool hidden = false}) => MaterialApp(
        home: TickerMode(
          enabled: !hidden,
          child: PlayerArtwork(
            artUri: song,
            colorScheme: const ColorScheme.dark(),
            crossfade: const AppMotionSpec(
              Duration(milliseconds: 200),
              Curves.linear,
            ),
          ),
        ),
      );

      await tester.pumpWidget(bar(null));
      if (!sameFrame) await tester.pumpWidget(bar(path));
      await tester.pumpWidget(bar(path, hidden: true));
      final recorder = ui.PictureRecorder();
      Canvas(recorder).drawColor(Colors.blue, BlendMode.src);
      final picture = recorder.endRecording();
      pending.complete(ImageInfo(image: picture.toImageSync(1, 1)));
      picture.dispose();
      await tester.pump(const Duration(seconds: 1));
      await tester.pumpWidget(bar(path));
      await tester.pump();
      await tester.pump();
      expect(find.byType(RawImage), findsOneWidget);
      final incoming = tester.widget<FadeTransition>(
        find
            .ancestor(
              of: find.byType(RawImage),
              matching: find.byType(FadeTransition),
            )
            .first,
      );
      expect(incoming.opacity.value, 1);
      expect(tester.hasRunningAnimations, isFalse);
      await tester.pumpWidget(const SizedBox());
    });
  }

  testWidgets('a growing crossfade waits for the frame, then fades and grows', (
    tester,
  ) async {
    final cache = PaintingBinding.instance.imageCache;
    addTearDown(() {
      cache.clear();
      cache.clearLiveImages();
    });
    final image = await tester.runAsync(() async {
      final recorder = ui.PictureRecorder();
      Canvas(recorder).drawColor(Colors.green, BlendMode.src);
      final picture = recorder.endRecording();
      final result = await picture.toImage(1, 1);
      picture.dispose();
      return result;
    });
    final pending = Completer<ImageInfo>();
    cache.putIfAbsent(
      FileImage(File('/grow-first.png')),
      () => OneFrameImageStreamCompleter(
        Future.value(ImageInfo(image: image!.clone())),
      ),
    );
    cache.putIfAbsent(
      FileImage(File('/grow-second.png')),
      () => OneFrameImageStreamCompleter(pending.future),
    );
    Widget app(String path) => MaterialApp(
      home: PlayerArtwork(
        artUri: path,
        colorScheme: const ColorScheme.dark(),
        crossfade: const AppMotionSpec(
          Duration(milliseconds: 100),
          Curves.linear,
        ),
        crossfadeScale: const AppMotionSpec(
          Duration(milliseconds: 400),
          Curves.linear,
        ),
      ),
    );
    ({double opacity, double scale}) top() {
      final layer = find.byType(KeyedSubtree).last;
      return (
        opacity: tester
            .widget<FadeTransition>(
              find.descendant(of: layer, matching: find.byType(FadeTransition)),
            )
            .opacity
            .value,
        scale: tester
            .widget<ScaleTransition>(
              find
                  .descendant(of: layer, matching: find.byType(ScaleTransition))
                  .first,
            )
            .scale
            .value,
      );
    }

    await tester.pumpWidget(app('/grow-first.png'));
    await tester.pump();
    expect(top(), (opacity: 1.0, scale: 1.0));
    await tester.pumpWidget(app('/grow-second.png'));
    await tester.pump(const Duration(milliseconds: 300));
    // No frame yet: the new cover waits, hidden and small.
    expect(top(), (opacity: 0.0, scale: 0.94));

    pending.complete(ImageInfo(image: image!));
    for (var frame = 0; frame < 10; frame++) {
      await tester.pump(const Duration(milliseconds: 16));
    }
    // The fade is done well before the growth.
    expect(top().opacity, 1);
    expect(top().scale, inExclusiveRange(0.94, 1));
    await tester.pump(const Duration(milliseconds: 400));
    expect(top(), (opacity: 1.0, scale: 1.0));
    expect(find.byType(RawImage), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('a skip in the middle of a fade keeps fading from there', (
    tester,
  ) async {
    final cache = PaintingBinding.instance.imageCache;
    addTearDown(() {
      cache.clear();
      cache.clearLiveImages();
    });
    final image = await tester.runAsync(() async {
      final recorder = ui.PictureRecorder();
      Canvas(recorder).drawColor(Colors.green, BlendMode.src);
      final picture = recorder.endRecording();
      final result = await picture.toImage(1, 1);
      picture.dispose();
      return result;
    });
    for (final name in ['first', 'second', 'third']) {
      cache.putIfAbsent(
        FileImage(File('/skip-$name.png')),
        () => OneFrameImageStreamCompleter(
          Future.value(ImageInfo(image: image!.clone())),
        ),
      );
    }
    Widget app(String name) => MaterialApp(
      home: PlayerArtwork(
        artUri: '/skip-$name.png',
        colorScheme: const ColorScheme.dark(),
        crossfade: const AppMotionSpec(
          Duration(milliseconds: 200),
          Curves.linear,
        ),
      ),
    );
    List<double> opacities() => [
      for (final fade in tester.widgetList<FadeTransition>(
        find.descendant(
          of: find.byType(PlayerArtwork),
          matching: find.byType(FadeTransition),
        ),
      ))
        fade.opacity.value,
    ];

    await tester.pumpWidget(app('first'));
    await tester.pump();
    await tester.pumpWidget(app('second'));
    for (var frame = 0; frame < 6; frame++) {
      await tester.pump(const Duration(milliseconds: 16));
    }
    final halfway = opacities().last;
    expect(halfway, inExclusiveRange(0, 1));

    // The next song arrives mid-fade: the half-faded cover neither snaps
    // to full nor vanishes, and keeps fading in under the next one.
    await tester.pumpWidget(app('third'));
    expect(opacities(), [1, halfway, 0]);
    await tester.pump(const Duration(milliseconds: 16));
    expect(opacities()[1], greaterThan(halfway));

    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump(const Duration(milliseconds: 16));
    expect(opacities(), [1]);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    image!.dispose();
  });

  testWidgets('covers with no file show the placeholder without throwing', (
    tester,
  ) async {
    for (final uri in [
      'file://nas/covers/a.jpg',
      'file:///covers/a.jpg?size=large',
      'content://media/cover',
      'covers/a.jpg',
    ]) {
      await tester.pumpWidget(
        MaterialApp(
          home: PlayerArtwork(
            artUri: uri,
            colorScheme: const ColorScheme.dark(),
          ),
        ),
      );
      expect(tester.takeException(), isNull, reason: uri);
      expect(find.byType(Image), findsNothing, reason: uri);
      expect(
        find.byWidgetPredicate(
          (widget) => widget is AppIcon && widget.icon == Icons.music_note,
        ),
        findsOneWidget,
        reason: uri,
      );
    }
  });
}
