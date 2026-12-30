import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:cached_network_image/cached_network_image.dart'
    show MultiImageStreamCompleter;
import 'package:flutter/rendering.dart'
    show OffsetLayer, RenderCustomPaint, debugOnProfilePaint;
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/models/settings.dart';
import 'package:mornye/services/cover_cache_manager.dart';
import 'package:mornye/theme/material_motion.dart';
import 'package:mornye/widgets/app_switch.dart';
import 'package:mornye/widgets/cached_cover_image.dart';
import 'package:mornye/widgets/expressive_seek_track.dart';
import 'package:mornye/widgets/player_gesture_regions.dart';
import 'package:mornye/widgets/player_playback_controls.dart'
    show PlayerPlaybackModeToolbar;
import 'package:mornye/widgets/player_queue_sheet.dart';
import 'package:mornye/widgets/up_next/up_next_covers.dart';
import 'package:mornye/widgets/up_next/up_next_look.dart' show inkOn;
import 'package:mornye/widgets/up_next/up_next_page.dart';
import 'package:mornye/widgets/up_next/up_next_scene.dart';
import 'package:mornye/widgets/up_next/up_next_stage.dart';

import 'support/animated_cover.dart';
import 'support/queue_player.dart';

/// Two played songs, the playing one, three after it and two similar ones.
QueuePlayer _player({int current = 2}) => QueuePlayer(
  [
    for (final title in ['One', 'Two', 'Three', 'Four', 'Five', 'Six'])
      queueSong(title),
    for (final title in ['Seven', 'Eight']) queueSong(title, suggested: true),
  ],
  current: current,
  position: const Duration(seconds: 20),
);

Finder _row(String title) => find.bySemanticsLabel('$title, Artist');

Finder _key(String key) => find.byKey(ValueKey(key));

List<RenderCustomPaint> _layers(WidgetTester tester) {
  final page = find.byType(UpNextPage);
  final size = tester.getSize(page);
  return tester
      .renderObjectList<RenderCustomPaint>(
        find.descendant(of: page, matching: find.byType(CustomPaint)),
      )
      .where((render) => render.size == size && render.painter != null)
      .toList();
}

(UpNextScene, ScrollController) _list(WidgetTester tester) {
  final rows = find.byType(UpNextRows);
  final scroll = tester.widget<CustomScrollView>(
    find.ancestor(of: rows, matching: find.byType(CustomScrollView)),
  );
  return (tester.widget<UpNextRows>(rows).scene, scroll.controller!);
}

/// The pixels of the whole screen.
Future<Uint8List> _screen(WidgetTester tester) async {
  final view = tester.binding.renderViews.first;
  final image = (view.debugLayer! as OffsetLayer).toImageSync(view.paintBounds);
  addTearDown(image.dispose);
  final data = await tester.runAsync(image.toByteData);
  return data!.buffer.asUint8List();
}

void main() {
  group('retained queue covers', () {
    late final Directory folder;
    late final File file;
    const paths = MethodChannel('plugins.flutter.io/path_provider');
    late final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    setUpAll(() {
      folder = Directory.systemTemp.createTempSync('queue-covers-');
      file = File('${folder.path}/animated.gif')
        ..writeAsBytesSync(base64Decode(animatedCoverGif));
      messenger.setMockMethodCallHandler(paths, (_) async => folder.path);
      addTearDown(CoverCacheManager.instance.dispose);
    });
    tearDownAll(() {
      messenger.setMockMethodCallHandler(paths, null);
      folder.deleteSync(recursive: true);
    });

    // Deliver a particular decoded size without waiting for disk or network.
    Future<VoidCallback> hold(Uri uri, int width) async {
      final provider = coverImageProvider(uri.toString(), cacheWidth: width)!;
      final key = await provider.obtainKey(ImageConfiguration.empty);
      final cache = PaintingBinding.instance.imageCache;
      final image = Completer<ImageInfo>();
      cache.putIfAbsent(key, () => OneFrameImageStreamCompleter(image.future));
      addTearDown(() => cache.evict(key));
      return () {
        final recorder = ui.PictureRecorder();
        Canvas(recorder).drawColor(Colors.blue, BlendMode.src);
        final picture = recorder.endRecording();
        image.complete(ImageInfo(image: picture.toImageSync(8, 8)));
        picture.dispose();
      };
    }

    // The real player also asks for the palette and larger sizes. Only the
    // row size has a response for these synthetic URLs.
    Future<void> closePlayer(WidgetTester tester) async {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(seconds: 6));
      PaintingBinding.instance.imageCache
        ..clear()
        ..clearLiveImages();
    }

    Future<void> arrive(
      WidgetTester tester,
      UpNextCovers covers,
      Uri uri,
      int width,
    ) async {
      final release = await hold(uri, width);
      final song = queueSong('Late', cover: uri);
      expect(covers.of(song, width), isNull);
      release();
      await tester.pump();
      await tester.pump();
      expect(covers.known(song, width), isNotNull);
    }

    for (final where in ['waiting', 'playing', 'both', 'offscreen']) {
      testWidgets('late artwork repaints only its current layer ($where)', (
        tester,
      ) async {
        final uri = Uri.parse('https://example.invalid/queue-$where.png');
        final release = await hold(uri, 104);
        final lateSong = queueSong('Late', cover: uri);
        final player = QueuePlayer([
          if (where == 'waiting' || where == 'offscreen')
            queueSong('Now')
          else
            lateSong,
          if (where == 'playing') queueSong('Next') else lateSong,
          for (var i = 0; i < 40; i++) queueSong('Other $i'),
        ])..playing = false;
        await pumpQueuePlayer(tester, player);
        await openUpNext(tester);
        final (scene, scroll) = _list(tester);
        if (where == 'offscreen') {
          scroll.jumpTo(1300);
          await queueFrames(tester, 4);
        }
        final layers = _layers(tester);
        expect(layers, hasLength(2));
        release();
        await tester.pump();
        await tester.pump();
        var front = 0;
        var back = 0;
        var controls = 0;
        scene.addListener(() => controls++);
        final previous = debugOnProfilePaint;
        debugOnProfilePaint = (object) {
          if (identical(object, layers.first)) back++;
          if (identical(object, layers.last)) front++;
        };
        try {
          for (var i = 0; i < 12; i++) {
            await tester.pump(const Duration(microseconds: 8333));
          }
        } finally {
          debugOnProfilePaint = previous;
        }
        expect(
          scene.covers.known(lateSong, 104)?.shown,
          where == 'offscreen' ? equals(1) : inExclusiveRange(.5, .8),
        );
        expect(
          (back, front, controls),
          switch (where) {
            'playing' => (0, 12, 0),
            'waiting' => (12, 0, 0),
            'both' => (12, 12, 0),
            _ => (0, 0, 0),
          },
        );
        await queueFrames(tester, 6);
        expect(scene.covers.known(lateSong, 104)?.shown, 1);
        await closePlayer(tester);
      });
    }

    testWidgets('several local pictures arrive on a dense display', (
      tester,
    ) async {
      final songs = [
        queueSong('Now'),
        for (var i = 1; i < 1500; i++)
          queueSong(
            'Song $i',
            cover: i <= 4 ? Uri.file('/queue-fixture/row-$i.png') : null,
          ),
      ];
      final release = [
        for (final song in songs.skip(1).take(4)) await hold(song.artUri!, 208),
      ];
      final player = QueuePlayer(songs)..playing = false;
      await pumpQueuePlayer(
        tester,
        player,
        size: const Size(390, 844),
        pixelRatio: 2,
      );
      await openUpNext(tester);
      final (scene, _) = _list(tester);
      for (final arrive in release) {
        arrive();
        await queueFrames(tester, 4);
      }
      for (var i = 1; i <= 4; i++) {
        final shown = scene.covers.known(songs[i], 208)?.shown;
        expect(shown, i <= 2 ? equals(1) : inExclusiveRange(0, 1));
      }
      await queueFrames(tester, 12);
      for (var i = 1; i <= 4; i++) {
        expect(scene.covers.known(songs[i], 208)?.shown, 1);
      }
      await closePlayer(tester);
    });

    testWidgets('the fading cover follows a lifted row back to the list', (
      tester,
    ) async {
      final uri = Uri.parse('https://example.invalid/lift.png');
      final release = await hold(uri, 104);
      final song = queueSong('Late', cover: uri);
      final player = QueuePlayer([queueSong('Now'), song, queueSong('Other')])
        ..playing = false;
      await pumpQueuePlayer(tester, player);
      await openUpNext(tester);
      final (scene, _) = _list(tester);
      release();
      await tester.pump();
      await tester.pump();
      const frame = Duration(microseconds: 8333);
      await tester.pump(frame);
      final y = tester.getCenter(_row('Late')).dy;
      expect(scene.lift(scene.songs[1], y), isTrue);
      scene.carry(y + 4);
      await tester.pump(frame);
      await tester.pump(frame);
      var front = 0;
      var back = 0;
      scene.covers.front.addListener(() => front++);
      scene.covers.back.addListener(() => back++);
      for (var i = 0; i < 4; i++) {
        await tester.pump(frame);
      }
      expect((back, front), (0, 4));
      scene.letGo(commit: false);
      await tester.pump(frame);
      await tester.pump(frame);
      back = front = 0;
      for (var i = 0; i < 4; i++) {
        await tester.pump(frame);
      }
      expect((back, front), (4, 0));
      await queueFrames(tester, 10);
      expect(scene.covers.known(song, 104)?.shown, 1);
      await closePlayer(tester);
    });

    testWidgets('a queued song can acquire or replace an artwork reference', (
      tester,
    ) async {
      final covers = UpNextCovers();
      addTearDown(covers.dispose);
      final item = queueSong('Same');
      expect(covers.of(item, 104), isNull);
      for (final name in ['one', 'two']) {
        final uri = Uri.file('/queue-fixture/$name.png');
        final release = await hold(uri, 104);
        final updated = item.copyWith(
          extras: {...?item.extras, 'artworkRef': uri.toString()},
        );
        expect(covers.of(updated, 104), isNull);
        release();
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 200));
        expect(covers.of(updated, 104), isNotNull);
        expect(covers.known(item, 104), isNull);
      }
    });

    testWidgets('the queue keeps its cover while a sharper size arrives', (
      tester,
    ) async {
      final uri = Uri.parse('https://example.invalid/two-sizes.png');
      final song = queueSong('Late', cover: uri);
      var changes = 0;
      final covers = UpNextCovers()..back.addListener(() => changes++);
      addTearDown(covers.dispose);
      await arrive(tester, covers, uri, 104);
      await tester.pump(const Duration(milliseconds: 180));
      expect(covers.of(song, 104)!.shown, 1);
      changes = 0;
      await arrive(tester, covers, uri, 400);
      final shown = covers.of(song, 400)!.shown;
      for (var i = 0; i < 24; i++) {
        await tester.pump(const Duration(microseconds: 8333));
      }
      expect(changes, 1, reason: 'first opacity was $shown');
      expect(shown, 1);
    });

    testWidgets('both queue cover sizes finish the same 160 ms fade', (
      tester,
    ) async {
      final uri = Uri.parse('https://example.invalid/overlap.png');
      final song = queueSong('Late', cover: uri);
      final covers = UpNextCovers();
      addTearDown(covers.dispose);
      await arrive(tester, covers, uri, 400);
      await tester.pump(const Duration(milliseconds: 80));
      await arrive(tester, covers, uri, 104);
      expect(covers.of(song, 400)!.shown, closeTo(.5, .01));
      expect(covers.of(song, 104)!.shown, closeTo(.5, .01));
      await tester.pump(const Duration(milliseconds: 80));
      expect(covers.of(song, 400)!.shown, 1);
      expect(covers.of(song, 104)!.shown, 1);
    });

    testWidgets('quick scrolling drops fades evicted from the queue', (
      tester,
    ) async {
      var changes = 0;
      final covers = UpNextCovers()..back.addListener(() => changes++);
      addTearDown(covers.dispose);
      await arrive(
        tester,
        covers,
        Uri.parse('https://example.invalid/left.png'),
        104,
      );
      for (var i = 0; i < 45; i++) {
        covers.of(queueSong('Song $i'), 104);
      }
      changes = 0;
      await tester.pump(const Duration(milliseconds: 80));
      expect(changes, 0);
    });

    for (final hidden in [true, false]) {
      testWidgets(
        'a late queue cover settles when ${hidden ? 'covered' : 'motion is reduced'}',
        (tester) async {
          final uri = Uri.parse('https://example.invalid/paused-$hidden.png');
          final stage = UpNextStage(tester);
          addTearDown(stage.dispose);
          final scene = UpNextScene(stage);
          addTearDown(scene.dispose);
          Future<void> show(bool active) => tester.pumpWidget(
            MaterialApp(
              home: TickerMode(
                enabled: active || !hidden,
                child: MediaQuery(
                  data: MediaQueryData(disableAnimations: !active && !hidden),
                  child: Builder(
                    builder: (context) {
                      scene.dress(
                        context,
                        const UpNextMetrics(
                          size: Size(412, 915),
                          inset: 40,
                          scale: 1,
                        ),
                      );
                      return const SizedBox();
                    },
                  ),
                ),
              ),
            ),
          );

          await show(true);
          await arrive(tester, scene.covers, uri, 104);
          final song = queueSong('Late', cover: uri);
          await tester.pump(const Duration(milliseconds: 60));
          expect(scene.covers.of(song, 104)!.shown, inExclusiveRange(0, 1));
          await show(false);
          var changes = 0;
          scene.addListener(() => changes++);
          scene.covers.back.addListener(() => changes++);
          scene.covers.front.addListener(() => changes++);
          for (var i = 0; i < 16; i++) {
            await tester.pump(const Duration(microseconds: 8333));
          }
          expect(changes, 0);
          expect(scene.covers.of(song, 104)!.shown, 1);
          await show(true);
          expect(scene.covers.of(song, 104)!.shown, 1);
        },
      );
    }

    for (final source in ['local', 'HTTP', 'memory']) {
      testWidgets('$source GIF stops repainting after its poster', (
        tester,
      ) async {
        Future<void> frame() async {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 5)),
          );
          await tester.pump(const Duration(milliseconds: 120));
        }

        var uri = file.uri;
        if (source != 'local') {
          uri = Uri.parse('https://example.invalid/$source.gif');
          final image = coverImageProvider(uri.toString(), cacheWidth: 80)!;
          final codec = await tester.runAsync(
            () => ui.instantiateImageCodec(file.readAsBytesSync()),
          );
          final cache = PaintingBinding.instance.imageCache;
          cache.putIfAbsent(
            await image.obtainKey(ImageConfiguration.empty),
            () => MultiImageStreamCompleter(
              codec: Stream.value(codec!),
              scale: 1,
            ),
          );
          if (source == 'memory') {
            for (var i = 0; i < 100 && cache.pendingImageCount > 0; i++) {
              await frame();
            }
            expect(cache.pendingImageCount, 0);
          }
        }
        final song = queueSong('Animated', cover: uri);
        var paints = 0;
        final covers = UpNextCovers()..back.addListener(() => paints++);
        addTearDown(covers.dispose);
        for (var i = 0; i < 100 && covers.of(song, 80) == null; i++) {
          await frame();
        }
        final poster = covers.of(song, 80)?.image;
        expect(poster, isNotNull);
        // One that comes late fades in first.
        await frame();
        await frame();
        await frame();
        final before = paints;
        for (var i = 0; i < 8; i++) {
          await frame();
        }
        expect(paints, before);
        expect(covers.of(song, 80)?.image, same(poster));
      });
    }

    testWidgets('a cover that comes late fades in over its note', (
      tester,
    ) async {
      final song = queueSong('Late', cover: file.uri);
      final covers = UpNextCovers();
      addTearDown(covers.dispose);
      Future<UpNextPicture> load(int width) async {
        for (var i = 0; i < 100 && covers.of(song, width) == null; i++) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 5)),
          );
          await tester.pump(const Duration(milliseconds: 1));
        }
        return covers.of(song, width)!;
      }

      expect(covers.of(song, 91), isNull);
      expect((await load(91)).shown, lessThan(.2));
      await tester.pump(const Duration(milliseconds: 1));
      await tester.pump(const Duration(milliseconds: 80));
      expect(covers.of(song, 91)!.shown, inExclusiveRange(.2, .8));
      await tester.pump(const Duration(milliseconds: 120));
      expect(covers.of(song, 91)!.shown, 1);

      covers.still = true;
      expect((await load(92)).shown, 1);
    });

    for (final lyrics in [false, true]) {
      testWidgets('the fold starts as the player looks'
          '${lyrics ? ' over lyrics' : ''}', (tester) async {
        final player = QueuePlayer([
          for (final title in ['One', 'Two']) queueSong(title, cover: file.uri),
        ], position: const Duration(seconds: 20))..playing = false;
        await pumpQueuePlayer(
          tester,
          player,
          settings: const AppSettings(playerCoverStyle: 'fullscreen'),
        );
        Future<void> settle() async {
          Future<void> step() async {
            await tester.runAsync(
              () => Future<void>.delayed(const Duration(milliseconds: 5)),
            );
            await tester.pump(const Duration(milliseconds: 40));
          }

          for (var i = 0; i < 30; i++) {
            await step();
          }
          // A busy machine takes longer to decode the covers.
          bool waits() => tester
              .widgetList<RawImage>(find.byType(RawImage))
              .any((picture) => picture.image == null);
          for (var i = 0; i < 200 && waits(); i++) {
            await step();
          }
          for (var i = 0; i < 6; i++) {
            await step();
          }
        }

        if (lyrics) await tester.tap(_key('material-lyrics-toggle'));
        await settle();
        final before = await _screen(tester);
        // As far as nothing can be seen to move yet.
        upNextHost(tester).stage.pull(-.4);
        await settle();
        expect(find.byType(UpNextPage), findsOneWidget);
        final after = await _screen(tester);
        final width = tester.view.physicalSize.width.toInt();
        int changed(double from, double to) {
          var pixels = 0;
          for (
            var i = from.toInt() * width * 4;
            i < to.toInt() * width * 4;
            i += 4
          ) {
            if ((before[i] - after[i]).abs() > 40 ||
                (before[i + 1] - after[i + 1]).abs() > 40 ||
                (before[i + 2] - after[i + 2]).abs() > 40) {
              pixels++;
            }
          }
          return pixels;
        }

        final seek = tester.getRect(find.byType(ExpressiveSeekTrack));
        expect(changed(40, 80), lessThan(100), reason: 'the bar');
        expect(changed(100, 450), lessThan(500), reason: 'the cover');
        expect(changed(seek.top, seek.bottom), lessThan(80), reason: 'seek');
        expect(changed(830, 900), lessThan(200), reason: 'the modes');
        await tester.pumpWidget(const SizedBox());
        await tester.pump(const Duration(seconds: 1));
      });
    }
  });

  testWidgets('the queue wave leaves waiting rows alone between reports', (
    tester,
  ) async {
    final player = _player();
    await pumpQueuePlayer(tester, player);
    await openUpNext(tester);
    final layers = _layers(tester);
    expect(layers, hasLength(2));
    var front = 0;
    var back = 0;
    final previous = debugOnProfilePaint;
    debugOnProfilePaint = (object) {
      if (identical(object, layers.first)) back++;
      if (identical(object, layers.last)) front++;
    };
    try {
      for (var tick = 0; tick < 10; tick++) {
        await tester.pump(const Duration(milliseconds: 34));
      }
      expect(front, 10);
      expect(back, 0);
      player.report(const Duration(milliseconds: 20500));
      await queueFrames(tester, 2);
      expect(front, greaterThan(10));
      expect(back, 0);
      player.report(const Duration(milliseconds: 21500));
      await queueFrames(tester, 2);
      expect(back, greaterThan(0));
    } finally {
      debugOnProfilePaint = previous;
    }
  });

  testWidgets('a covered queue catches up once on return', (tester) async {
    final player = _player()..playing = false;
    await pumpQueuePlayer(
      tester,
      player,
      sleepAt: DateTime.now().add(const Duration(seconds: 130)),
    );
    await openUpNext(tester);
    final (scene, _) = _list(tester);
    final next = scene.waiting.first;
    expect(scene.slotOf(UpNextSlotKind.timer), 0);
    expect(next.y, scene.metrics.timer);
    final page = tester.element(find.byType(UpNextPage));
    final ticker = TickerMode.getValuesNotifier(page);
    final navigator = Navigator.of(page);
    navigator.push(
      PageRouteBuilder<void>(
        transitionDuration: Duration.zero,
        reverseTransitionDuration: Duration.zero,
        pageBuilder: (_, _, _) => const SizedBox.expand(),
      ),
    );
    await queueFrames(tester, 3);
    expect(ticker.value.enabled, isFalse);
    var updates = 0;
    void changed() => updates++;
    scene.position.addListener(changed);
    try {
      for (var tick = 1; tick <= 20; tick++) {
        player.report(Duration(milliseconds: 20000 + tick * 200));
        await tester.pump(const Duration(milliseconds: 200));
      }
      // A seek under the covering page moves the sleep marker past Four.
      player.report(const Duration(seconds: 140));
      await tester.pump(const Duration(seconds: 15));
      expect(updates, 0);
      navigator.pop();
      await queueFrames(tester, 3);
      expect(ticker.value.enabled, isTrue);
      expect(scene.position.value, player.position);
      expect(updates, 1);
      // The painter must already agree with the touch and semantics slot.
      expect(scene.slotOf(UpNextSlotKind.timer), 1);
      expect(next.y, next.top);
      expect(_row('Four').hitTestable(), findsOneWidget);
    } finally {
      scene.position.removeListener(changed);
    }
    player.report(const Duration(seconds: 25));
    await queueFrames(tester, 2);
    expect(scene.position.value, player.position);
    // A seek while visible still moves the row back on its spring.
    expect(scene.slotOf(UpNextSlotKind.timer), 0);
    expect(next.y, inExclusiveRange(0, next.top));
  });

  testWidgets('the sleep marker and playing card rest outside the viewport', (
    tester,
  ) async {
    final player = QueuePlayer(
      List.generate(80, (i) => queueSong('Song $i')),
      current: 35,
    );
    await pumpQueuePlayer(
      tester,
      player,
      sleepAt: DateTime.now().add(const Duration(hours: 1)),
    );
    await openUpNext(tester);
    final (scene, scroll) = _list(tester);
    final timer = scene.slots[scene.slotOf(UpNextSlotKind.timer)!];
    final back = _layers(tester).first;
    var paints = 0;
    final previous = debugOnProfilePaint;
    debugOnProfilePaint = (object) {
      if (identical(object, back)) paints++;
    };
    try {
      for (var i = 0; i < 5; i++) {
        await tester.pump(const Duration(milliseconds: 34));
      }
      expect(paints, 0);
      scroll.jumpTo(timer.top);
      await queueFrames(tester, 3);
      paints = 0;
      await tester.pump(const Duration(milliseconds: 34));
      expect(paints, 1);
    } finally {
      debugOnProfilePaint = previous;
    }
    scroll.jumpTo(0);
    await queueFrames(tester, 3);
    await tester.tap(_key('up-next-played'));
    await queueFrames(tester);
    scroll.jumpTo(-1400);
    await queueFrames(tester, 3);
    expect(scene.cardY, greaterThan(scene.metrics.size.height));
    final stopped = scene.flow;
    await tester.pump(const Duration(milliseconds: 68));
    expect(scene.flow, stopped);
    scroll.jumpTo(-180);
    await tester.pump(const Duration(milliseconds: 68));
    expect(scene.flow, greaterThan(stopped));
  });

  testWidgets('a finger holding the player shut sees its texts once', (
    tester,
  ) async {
    await pumpQueuePlayer(tester, _player()..playing = false);
    await tester.pump(const Duration(seconds: 1));
    final before = await _screen(tester);
    final stage = upNextHost(tester).stage..startPull();
    await tester.pump();
    expect(find.byType(UpNextPage), findsOneWidget);
    expect(await _screen(tester), before);
    stage.pull(-100);
    await tester.pump();
    expect(await _screen(tester), isNot(before));
    // Shut again, with the finger still down.
    stage.pull(100);
    await tester.pump();
    expect(stage.awake.value, isTrue);
    expect(await _screen(tester), before);
    stage.release(0);
    await queueFrames(tester);
  });

  testWidgets('a title of two lines keeps its light into the queue', (
    tester,
  ) async {
    const title = 'A song with a title that needs a second line here';
    await pumpQueuePlayer(
      tester,
      QueuePlayer([queueSong(title), queueSong('Two')])..playing = false,
    );
    await tester.pump(const Duration(seconds: 1));
    final stage = upNextHost(tester).stage..startPull();
    await tester.pump();
    final ink = Theme.of(
      tester.element(find.byType(UpNextPage)),
    ).colorScheme.onSurface.toARGB32();
    // Its glyphs are blocks in a test, in the ink of the title.
    Future<int> inked() async {
      final pixels = await _screen(tester);
      bool near(int channel, int shift) =>
          (channel - (ink >> shift & 255)).abs() < 30;
      var count = 0;
      for (var i = 0; i < pixels.length; i += 4) {
        if (near(pixels[i], 16) &&
            near(pixels[i + 1], 8) &&
            near(pixels[i + 2], 0)) {
          count++;
        }
      }
      return count;
    }

    final whole = await inked();
    for (var fold = .02; fold < .14; fold += .02) {
      stage.pull(-.02 * stage.travel);
      await tester.pump();
      expect(await inked(), greaterThan(whole / 5), reason: '$fold');
    }
    stage.release(0);
    await queueFrames(tester);
  });

  testWidgets('the queue rests the hidden player until a pull uncovers it', (
    tester,
  ) async {
    await pumpQueuePlayer(tester, _player());
    final track = find.byType(ExpressiveSeekTrack, skipOffstage: false);
    bool active() =>
        TickerMode.getValuesNotifier(tester.element(track)).value.enabled;
    expect(active(), isTrue);
    await openUpNext(tester);
    expect(active(), isFalse);
    final stage = upNextHost(tester).stage;
    stage.pull(70);
    await tester.pump();
    expect(active(), isTrue);
    stage.release(0);
    await queueFrames(tester);
    expect(active(), isFalse);
    stage.close();
    await queueFrames(tester);
    expect(active(), isTrue);
  });

  testWidgets('the touch target matches the painted song deep in a queue', (
    tester,
  ) async {
    final player = QueuePlayer(
      List.generate(4000, (i) => queueSong('Song $i')),
      current: 10,
    );
    await pumpQueuePlayer(
      tester,
      player,
      tier: MaterialMotionTier.low,
      direction: TextDirection.rtl,
    );
    await openUpNext(tester);
    final (scene, scroll) = _list(tester);
    scroll.jumpTo(scene.songs[3000].top);
    await queueFrames(tester, 3);
    final target = _row('Song 3000');
    expect(tester.getTopLeft(target).dy, closeTo(scene.metrics.listTop, .5));
    final slots = scene.slots;
    final menu = scene.upcoming;
    for (final playing in [false, true]) {
      player
        ..playing = playing
        ..report(player.position);
      await queueFrames(tester, 3);
      expect(scene.view.playing, playing);
    }
    expect(identical(scene.slots, slots), isTrue);
    expect(identical(scene.upcoming, menu), isTrue);
    await tester.tap(target);
    await queueFrames(tester);
    expect(player.log, ['play 3000']);
    expect(scene.playing?.item.title, 'Song 3000');
    expect(_row('Song 3001'), findsOne);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a low tier keeps queue gestures without a perpetual wave', (
    tester,
  ) async {
    final player = _player();
    await pumpQueuePlayer(tester, player, tier: MaterialMotionTier.low);
    await openUpNext(tester);
    await tester.binding.delayed(const Duration(milliseconds: 100));
    expect(tester.binding.hasScheduledFrame, isFalse);
    await tester.tap(_key('up-next-play'));
    await queueFrames(tester);
    expect(player.log, ['pause']);
    await tester.tap(_row('Five'));
    await queueFrames(tester);
    expect(player.log.last, 'play 4');
  });

  testWidgets('a phone opens its queue from More, not from the header', (
    tester,
  ) async {
    await pumpQueuePlayer(tester, _player());
    expect(find.byTooltip('Up next'), findsNothing);
    await tester.tap(find.byTooltip('More'));
    await queueFrames(tester);
    await tester.tap(find.text('Up next'));
    await queueFrames(tester);
    expect(find.byType(UpNextPage), findsOneWidget);
    expect(find.byType(PlayerQueueSheet), findsNothing);
    expect(_row('Four'), findsOneWidget);
  });

  testWidgets('the player folds under the finger and opens past halfway', (
    tester,
  ) async {
    await pumpQueuePlayer(tester, _player());
    final stage = upNextHost(tester).stage;
    final foot = tester.getCenter(find.byType(PlayerQueueSwipeRegion).last);
    final finger = await tester.startGesture(foot);
    await finger.moveBy(const Offset(0, -30));
    await finger.moveBy(const Offset(0, -60));
    await tester.pump();
    final first = stage.fold;
    expect(first, inExclusiveRange(0, .5));
    expect(stage.opened.value, isFalse);
    await finger.moveBy(const Offset(0, -200));
    await tester.pump();
    expect(stage.fold, greaterThan(first));
    expect(stage.opened.value, isTrue);
    await finger.up();
    await queueFrames(tester);
    expect(stage.fold, 1);
    expect(stage.covers.value, isTrue);
  });

  testWidgets('one long pull counts the first move and can be cancelled', (
    tester,
  ) async {
    await pumpQueuePlayer(tester, _player());
    final stage = upNextHost(tester).stage;
    for (final cancel in [true, false]) {
      final foot = tester.getCenter(find.byType(PlayerQueueSwipeRegion).last);
      final finger = await tester.startGesture(foot);
      await finger.moveBy(const Offset(0, -260));
      await tester.pump();
      expect(stage.fold, greaterThan(.5));
      expect(stage.pulling, isTrue);
      if (cancel) {
        await finger.cancel();
      } else {
        await finger.up();
      }
      await queueFrames(tester);
      expect(stage.pulling, isFalse);
      expect(stage.fold, cancel ? 0 : 1);
      expect(stage.covers.value, !cancel);
    }
  });

  testWidgets('a short pull lets the player come back', (tester) async {
    await pumpQueuePlayer(tester, _player());
    final stage = upNextHost(tester).stage;
    final foot = tester.getCenter(find.byType(PlayerQueueSwipeRegion).last);
    await tester.timedDragFrom(
      foot,
      const Offset(0, -80),
      const Duration(milliseconds: 600),
    );
    await queueFrames(tester);
    expect(stage.fold, 0);
    expect(find.byType(UpNextPage), findsNothing);
  });

  testWidgets('pulling the list down, the card and back all close it', (
    tester,
  ) async {
    await pumpQueuePlayer(tester, _player());
    final stage = upNextHost(tester).stage;
    for (final close in [
      () => tester.drag(_row('Four'), const Offset(0, 330)),
      () => tester.tap(_key('up-next-card')),
      () => tester.tap(_key('up-next-close')),
      () => tester.binding.handlePopRoute(),
    ]) {
      await openUpNext(tester);
      await close();
      await queueFrames(tester);
      expect(stage.fold, 0);
      expect(find.byType(UpNextPage), findsNothing);
    }
  });

  testWidgets('the first downward pull folds the queue from contact', (
    tester,
  ) async {
    await pumpQueuePlayer(tester, _player());
    await openUpNext(tester);
    final stage = upNextHost(tester).stage;
    final finger = await tester.startGesture(tester.getCenter(_row('Four')));
    await finger.moveBy(const Offset(0, 56));
    await tester.pump();
    expect(stage.fold, closeTo(1 - 56 / stage.travel, .002));
    await finger.cancel();
    await queueFrames(tester);
    expect(stage.fold, 1);
  });

  testWidgets('a second finger cannot cancel the first downward pull', (
    tester,
  ) async {
    await pumpQueuePlayer(tester, _player());
    await openUpNext(tester);
    final stage = upNextHost(tester).stage;
    final start = tester.getCenter(_row('Four'));
    final finger = await tester.startGesture(start);
    await finger.moveBy(const Offset(0, 56));
    await tester.pump();
    final caught = stage.fold;
    final second = await tester.startGesture(start);
    await second.cancel();
    await queueFrames(tester, 2);
    expect(stage.pulling, isTrue);
    expect(stage.fold, closeTo(caught, .001));
    await finger.moveBy(const Offset(0, 260));
    await tester.pump();
    expect(stage.fold, lessThan(.5));
    await finger.up();
    await queueFrames(tester);
    expect(stage.fold, 0);
  });

  for (final still in [false, true]) {
    testWidgets('a cancelled downward pull keeps Up next (still $still)', (
      tester,
    ) async {
      await pumpQueuePlayer(tester, _player(), still: still);
      await openUpNext(tester);
      final stage = upNextHost(tester).stage;
      final finger = await tester.startGesture(tester.getCenter(_row('Four')));
      await finger.moveBy(const Offset(0, 30));
      await finger.moveBy(const Offset(0, 260));
      await tester.pump();
      expect(stage.pulling, isTrue);
      if (!still) expect(stage.fold, lessThan(.5));
      await finger.cancel();
      await queueFrames(tester);
      expect(stage.opened.value, isTrue);
      expect(stage.covers.value, isTrue);
      expect(stage.fold, 1);
      await tester.tap(_key('up-next-close'));
      await queueFrames(tester);
      expect(stage.fold, 0);
    });
  }

  Future<void> back(
    WidgetTester tester,
    String method, [
    double progress = 0,
  ]) => tester.binding.defaultBinaryMessenger.handlePlatformMessage(
    'flutter/backgesture',
    const StandardMethodCodec().encodeMethodCall(
      MethodCall(
        method,
        method == 'startBackGesture' || method == 'updateBackGestureProgress'
            ? {
                'touchOffset': [5.0, 300.0],
                'progress': progress,
                'swipeEdge': 0,
              }
            : null,
      ),
    ),
    (_) {},
  );

  testWidgets('Back catches an opening queue where it is drawn', (
    tester,
  ) async {
    await pumpQueuePlayer(tester, _player());
    final stage = upNextHost(tester).stage..open();
    await queueFrames(tester, 6);
    final caught = stage.fold;
    expect(caught, inExclusiveRange(.1, .5));
    await back(tester, 'startBackGesture');
    await queueFrames(tester, 2);
    expect(stage.fold, closeTo(caught, .001));
    expect(stage.opened.value, isTrue);
    await back(tester, 'updateBackGestureProgress', .7);
    await tester.pump();
    expect(stage.fold, inExclusiveRange(0, caught));
    expect(stage.opened.value, isTrue);
    await back(tester, 'updateBackGestureProgress', 0);
    await tester.pump();
    expect(stage.fold, closeTo(caught, .001));
    await back(tester, 'cancelBackGesture');
    await queueFrames(tester);
    expect(stage.covers.value, isTrue);
    expect(stage.fold, 1);
  });

  testWidgets('a late list drag cannot interrupt Back or release it twice', (
    tester,
  ) async {
    await pumpQueuePlayer(tester, _player());
    await openUpNext(tester);
    final stage = upNextHost(tester).stage;
    final finger = await tester.startGesture(tester.getCenter(_row('Four')));
    final caught = stage.fold;
    await back(tester, 'startBackGesture');
    await back(tester, 'updateBackGestureProgress', .7);
    await tester.pump();
    final preview = stage.fold;
    expect(preview, inExclusiveRange(0, caught));
    await finger.moveBy(const Offset(0, 130));
    await tester.pump();
    expect(stage.fold, closeTo(preview, .001));
    await finger.cancel();
    await queueFrames(tester, 3);
    expect(stage.fold, closeTo(preview, .001));
    await back(tester, 'updateBackGestureProgress', .1);
    await tester.pump();
    expect(stage.fold, inExclusiveRange(preview, caught));
    await back(tester, 'commitBackGesture');
    await queueFrames(tester);
    expect(stage.fold, 0);
    expect(stage.covers.value, isFalse);
    expect(find.byType(UpNextPage), findsNothing);
  });

  testWidgets('the back gesture shows the player and may be taken back', (
    tester,
  ) async {
    await pumpQueuePlayer(tester, _player());
    await openUpNext(tester);
    final stage = upNextHost(tester).stage;
    await back(tester, 'startBackGesture');
    await back(tester, 'updateBackGestureProgress', 1);
    await tester.pump();
    expect(stage.fold, lessThan(1));
    expect(stage.covers.value, isFalse);
    await back(tester, 'cancelBackGesture');
    await queueFrames(tester);
    expect(stage.fold, 1);
    expect(stage.covers.value, isTrue);
    await back(tester, 'startBackGesture');
    await back(tester, 'commitBackGesture');
    await queueFrames(tester);
    expect(stage.fold, 0);
  });

  testWidgets(
    'a late back cancellation after rotation keeps the player visible',
    (tester) async {
      await pumpQueuePlayer(tester, _player());
      await openUpNext(tester);
      final stage = upNextHost(tester).stage;
      await back(tester, 'startBackGesture');
      await back(tester, 'updateBackGestureProgress', .5);
      await tester.pump();
      expect(stage.pulling, isTrue);
      final upright = tester.view.physicalSize;
      tester.view.physicalSize = Size(upright.height, upright.width);
      await queueFrames(tester);
      expect(stage.fold, 0);

      await back(tester, 'updateBackGestureProgress', .8);
      await back(tester, 'cancelBackGesture');
      await queueFrames(tester);
      expect(find.byType(UpNextPage), findsNothing);
      expect(find.byType(UpNextPart), findsWidgets);
      expect(stage.covers.value, isFalse);
      expect(stage.fold, 0);
    },
  );

  for (final end in ['cancelBackGesture', 'commitBackGesture']) {
    testWidgets('a late $end after disposal leaves the next page alone', (
      tester,
    ) async {
      await pumpQueuePlayer(tester, _player());
      await openUpNext(tester);
      final host = upNextHost(tester);
      final navigator = Navigator.of(host.context);
      await back(tester, 'startBackGesture');
      await back(tester, 'updateBackGestureProgress', .5);
      await tester.pump();
      expect(host.stage.pulling, isTrue);
      navigator.pushReplacement(
        MaterialPageRoute<void>(builder: (_) => const SizedBox()),
      );
      await queueFrames(tester);
      expect(host.mounted, isFalse);
      navigator.push(
        MaterialPageRoute<void>(builder: (_) => const Text('Next page')),
      );
      await tester.pumpAndSettle();

      await back(tester, 'updateBackGestureProgress', .8);
      await back(tester, end);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.text('Next page'), findsOneWidget);

      // Only a gesture begun on this page can close it.
      await back(tester, 'startBackGesture');
      await back(tester, 'commitBackGesture');
      await tester.pumpAndSettle();
      expect(find.text('Next page'), findsNothing);
    });
  }

  testWidgets(
    'a queue row responds before the tap wins and lets go on scroll',
    (tester) async {
      final player = _player();
      await pumpQueuePlayer(tester, player);
      await openUpNext(tester);
      final (scene, _) = _list(tester);
      final song = scene.songs[3];
      final finger = await tester.startGesture(tester.getCenter(_row('Four')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 32));
      expect(song.press, greaterThan(0));
      expect(player.log, isEmpty);
      await finger.moveBy(const Offset(0, -38));
      await finger.up();
      await queueFrames(tester);
      expect(song.press, 0);
      expect(player.log, isEmpty);
    },
  );

  testWidgets('tapping a song plays it and it takes the card', (tester) async {
    final player = _player();
    await pumpQueuePlayer(tester, player);
    await openUpNext(tester);
    await tester.tap(_row('Five'));
    await queueFrames(tester);
    expect(player.log, ['play 4']);
    expect(_row('Six'), findsOneWidget);
    expect(find.bySemanticsLabel('Five, Artist'), findsOneWidget);
    expect(
      tester.getRect(find.bySemanticsLabel('Five, Artist')).top,
      lessThan(tester.getRect(_row('Six')).top),
    );
  });

  for (final action in ['swipe', 'lift']) {
    testWidgets('a second finger cannot retarget a queue $action', (
      tester,
    ) async {
      final player = _player();
      await pumpQueuePlayer(tester, player);
      await openUpNext(tester);
      final (scene, _) = _list(tester);
      final five = scene.songs[4];
      final six = scene.songs[5];
      final first = await tester.startGesture(
        tester.getCenter(_row('Five')),
        pointer: 1,
      );
      // The first finger has not crossed the drag or hold threshold yet.
      final other = await tester.startGesture(
        tester.getCenter(_row('Six')),
        pointer: 2,
      );
      await other.cancel();
      if (action == 'swipe') {
        await first.moveBy(const Offset(-24, 0));
        await first.moveBy(const Offset(-130, 0));
        await first.up();
        await queueFrames(tester);
        expect(player.log, ['remove 4']);
        expect(player.titles[4], 'Six');
      } else {
        await queueFrames(tester, 30);
        expect(five.lift, greaterThan(0));
        expect(six.lift, 0);
        await first.cancel();
        await queueFrames(tester);
        expect(player.log, isEmpty);
      }
    });
  }

  testWidgets('reduced motion keeps edge scrolling while reordering', (
    tester,
  ) async {
    final player = QueuePlayer(List.generate(40, (i) => queueSong('Song $i')));
    await pumpQueuePlayer(tester, player, still: true);
    await openUpNext(tester);
    final (scene, scroll) = _list(tester);
    final row = tester.getCenter(_row('Song 2'));
    final finger = await tester.startGesture(row);
    await queueFrames(tester, 30);
    expect(scene.holds, isTrue);
    expect(scroll.offset, 0);
    await finger.moveTo(Offset(row.dx, scene.metrics.size.height - 10));
    await queueFrames(tester, 24);
    expect(scroll.offset, greaterThan(0));
    await finger.cancel();
    await queueFrames(tester);
    expect(scene.holds, isFalse);
    expect(player.log, isEmpty);
  });

  testWidgets('a held song moves with the finger', (tester) async {
    final player = _player();
    await pumpQueuePlayer(tester, player);
    await openUpNext(tester);
    final six = tester.getCenter(_row('Six'));
    final finger = await tester.startGesture(six);
    await queueFrames(tester, 30);
    for (var i = 0; i < 8; i++) {
      await finger.moveTo(
        Offset.lerp(six, tester.getCenter(_row('Four')), (i + 1) / 8)!,
      );
      await queueFrames(tester, 2);
    }
    await finger.up();
    await queueFrames(tester);
    expect(player.log, ['move 5 3']);
    expect(player.titles.sublist(3, 6), ['Six', 'Four', 'Five']);
  });

  testWidgets('the grip moves a song at once', (tester) async {
    final player = _player();
    await pumpQueuePlayer(tester, player);
    await openUpNext(tester);
    final row = tester.getRect(_row('Four'));
    final finger = await tester.startGesture(
      Offset(row.right - 20, row.center.dy),
    );
    for (var i = 0; i < 6; i++) {
      await finger.moveBy(const Offset(0, 15));
      await queueFrames(tester, 2);
    }
    await finger.up();
    await queueFrames(tester);
    expect(player.log, ['move 3 4']);
  });

  testWidgets('a similar song dragged up is chosen', (tester) async {
    final player = _player();
    await pumpQueuePlayer(
      tester,
      player,
      settings: const AppSettings(autoplay: true),
    );
    await openUpNext(tester);
    final row = tester.getRect(_row('Seven'));
    final finger = await tester.startGesture(
      Offset(row.right - 20, row.center.dy),
    );
    final to = tester.getCenter(_row('Five')).dy;
    for (var i = 0; i < 8; i++) {
      await finger.moveBy(Offset(0, (to - row.center.dy) / 8));
      await queueFrames(tester, 2);
    }
    await finger.up();
    await queueFrames(tester);
    expect(player.log.single, endsWith('chosen'));
    expect(player.titles.indexOf('Seven'), lessThan(6));
  });

  for (final title in ['Four', 'Seven']) {
    testWidgets('cancelling a grip puts $title back in its group', (
      tester,
    ) async {
      final player = _player();
      await pumpQueuePlayer(
        tester,
        player,
        settings: const AppSettings(autoplay: true),
      );
      await openUpNext(tester);
      final (scene, _) = _list(tester);
      final order = scene.songs.toList();
      final menu = scene.upcoming;
      final index = player.titles.indexOf(title);
      final song = order[index];
      final row = tester.getRect(_row(title));
      final finger = await tester.startGesture(
        Offset(row.right - 20, row.center.dy),
      );
      final to = tester.getCenter(_row('Five')).dy;
      for (var i = 0; i < 8; i++) {
        await finger.moveBy(Offset(0, (to - row.center.dy) / 8));
        await queueFrames(tester, 2);
      }
      expect(song.index, isNot(index));
      await finger.cancel();
      await queueFrames(tester);
      expect(player.log, isEmpty);
      expect(scene.holds, isFalse);
      expect(scene.songs, order);
      expect(song.chosen, isFalse);
      expect(song.index, index);
      expect(scene.upcoming, menu);
      expect(tester.getRect(_row(title)), row);
    });
  }

  for (final travel in [-130.0, 130.0]) {
    testWidgets('cancelling a $travel px swipe leaves the song in place', (
      tester,
    ) async {
      final player = _player();
      await pumpQueuePlayer(tester, player);
      await openUpNext(tester);
      final (scene, _) = _list(tester);
      final song = scene.songs[4];
      final finger = await tester.startGesture(tester.getCenter(_row('Five')));
      await finger.moveBy(Offset(travel.sign * 24, 0));
      await finger.moveBy(Offset(travel, 0));
      expect(song.swipe.abs(), greaterThan(UpNextScene.swipeAt));
      await finger.cancel();
      expect(player.log, isEmpty);
      expect(song.motion?.swipe.target, 0);
      await queueFrames(tester);
      expect(song.swipe, 0);
      await tester.tap(_row('Five'));
      expect(player.log, ['play 4']);
    });
  }

  for (final (phase, started, rebuilt) in [
    ('before acceptance', false, true),
    ('mid-drag', true, true),
    ('between frames', true, false),
  ]) {
    testWidgets('a swipe cannot move a replacement row $phase', (tester) async {
      final player = _player();
      await pumpQueuePlayer(tester, player);
      await openUpNext(tester);
      final (scene, _) = _list(tester);
      final song = scene.songs[4];
      final finger = await tester.startGesture(tester.getCenter(_row('Five')));
      if (started) {
        await finger.moveBy(const Offset(24, 0));
        await finger.moveBy(const Offset(130, 0));
        expect(song.swipe, greaterThan(UpNextScene.swipeAt));
      }
      player.songs.removeAt(4);
      player.send();
      if (rebuilt) {
        await queueFrames(tester, 2);
        expect(scene.songs[4].item.title, 'Six');
      } else {
        await tester.idle();
      }
      if (!started) {
        await finger.moveBy(const Offset(24, 0));
        await finger.moveBy(const Offset(130, 0));
      }
      await finger.up();
      await queueFrames(tester);
      expect(player.log, isEmpty);
      expect(player.titles[4], 'Six');
      expect(song.shown, lessThan(.01));
    });
  }

  testWidgets('a swipe removes a song and Undo brings it back', (tester) async {
    final player = _player();
    await pumpQueuePlayer(tester, player);
    await openUpNext(tester);
    await tester.drag(_row('Five'), const Offset(-160, 0));
    await queueFrames(tester);
    expect(player.log, ['remove 4']);
    expect(_row('Five'), findsNothing);
    expect(find.text('Removed Five'), findsOneWidget);
    await tester.tap(find.text('Undo'));
    await queueFrames(tester);
    expect(player.titles[4], 'Five');
    expect(_row('Five'), findsOneWidget);
  });

  testWidgets('the other way it plays next, without a second copy', (
    tester,
  ) async {
    final player = _player();
    await pumpQueuePlayer(tester, player);
    await openUpNext(tester);
    await tester.drag(_row('Six'), const Offset(160, 0));
    await queueFrames(tester);
    expect(player.log, ['move 5 3 chosen']);
    expect(player.titles.where((title) => title == 'Six'), hasLength(1));
    expect(find.text('Six plays next'), findsOneWidget);
  });

  testWidgets('a message leaves with the page', (tester) async {
    await pumpQueuePlayer(tester, _player());
    await openUpNext(tester);
    await tester.drag(_row('Five'), const Offset(-160, 0));
    await queueFrames(tester);
    expect(find.text('Undo'), findsOneWidget);
    final stage = upNextHost(tester).stage..close();
    while (stage.fold > .06) {
      await tester.pump(const Duration(milliseconds: 16));
    }
    expect(find.byType(UpNextPage), findsOneWidget);
    expect(find.text('Undo'), findsNothing);
    await queueFrames(tester);
    expect(tester.takeException(), isNull);
  });

  test('light and dark words never fade into what they lie on', () {
    double contrast(Color a, Color b) {
      final (x, y) = (a.computeLuminance(), b.computeLuminance());
      return (x > y ? x + .05 : y + .05) / (x > y ? y + .05 : x + .05);
    }

    const black = Color(0xFF000000);
    const white = Color(0xFFFFFFFF);
    const card = Color(0xFFD0D0D0);
    var faint = 0;
    for (var i = 0; i <= 100; i++) {
      final ground = Color.lerp(black, card, i / 100)!;
      if (contrast(inkOn(ground, white, black, i / 100), ground) < 3) faint++;
    }
    expect(faint, lessThan(6));
    expect(inkOn(black, white, black, 0), white);
    expect(inkOn(card, white, black, 1), black);
  });

  testWidgets('with Swipe songs to queue off, only removal swipes', (
    tester,
  ) async {
    final player = _player();
    await pumpQueuePlayer(
      tester,
      player,
      settings: const AppSettings(swipeToQueue: false),
    );
    await openUpNext(tester);
    await tester.drag(_row('Six'), const Offset(160, 0));
    await queueFrames(tester);
    expect(player.log, isEmpty);
    await tester.drag(_row('Six'), const Offset(-160, 0));
    await queueFrames(tester);
    expect(player.log, ['remove 5']);
  });

  testWidgets('a locked queue only plays', (tester) async {
    final player = _player();
    await pumpQueuePlayer(
      tester,
      player,
      settings: const AppSettings(queueLocked: true),
    );
    await openUpNext(tester);
    await tester.drag(_row('Five'), const Offset(-160, 0));
    await tester.timedDragFrom(
      tester.getCenter(_row('Five')),
      const Offset(150, 0),
      const Duration(seconds: 1),
    );
    await queueFrames(tester);
    expect(player.log, isEmpty);
    await tester.tap(_row('Five'));
    expect(player.log, ['play 4']);
  });

  testWidgets('the played songs wait behind their button', (tester) async {
    final player = _player();
    await pumpQueuePlayer(tester, player);
    await openUpNext(tester);
    expect(_row('One'), findsNothing);
    await tester.tap(_key('up-next-played'));
    await queueFrames(tester);
    expect(_row('One'), findsOneWidget);
    expect(
      tester.getRect(_row('Two')).bottom,
      lessThan(tester.getRect(_key('up-next-card')).top),
    );
    await tester.tap(_row('One'));
    expect(player.log, ['play 0']);
    await queueFrames(tester);
    // Nothing played before it.
    expect(_key('up-next-played'), findsNothing);
  });

  for (final (phase, advance, rebuilt) in [
    ('on resume', false, true),
    ('after a track change', true, true),
    ('between frames', true, false),
  ]) {
    testWidgets('a card seek stays with its original song $phase', (
      tester,
    ) async {
      final player = _player()..playing = false;
      await pumpQueuePlayer(tester, player);
      await openUpNext(tester);
      final line = tester.getRect(_key('up-next-seek'));
      final finger = await tester.startGesture(line.center);
      await finger.moveBy(Offset(line.width * .20, 0));
      await finger.moveBy(Offset(line.width * .05, 0));
      if (advance) player.current++;
      player.playing = true;
      player.send();
      if (rebuilt) {
        await queueFrames(tester, 2);
      } else {
        await tester.idle();
      }
      await finger.up();
      await queueFrames(tester, 2);
      expect(player.log, advance ? isEmpty : ['seek 150']);
      expect(_list(tester).$1.seeking, isNull);
    });
  }

  testWidgets('a cancelled card seek restores the reported position', (
    tester,
  ) async {
    final player = _player()..playing = false;
    await pumpQueuePlayer(tester, player);
    await openUpNext(tester);
    final line = tester.getRect(_key('up-next-seek'));
    final finger = await tester.startGesture(line.center);
    await finger.moveBy(Offset(line.width * .20, 0));
    await finger.moveBy(Offset(line.width * .05, 0));
    await finger.cancel();
    await queueFrames(tester, 2);
    expect(player.log, isEmpty);
    expect(player.position, const Duration(seconds: 20));
    expect(_list(tester).$1.seeking, isNull);
  });

  testWidgets('the card plays, pauses and seeks', (tester) async {
    final player = _player();
    await pumpQueuePlayer(tester, player);
    await openUpNext(tester);
    await tester.tap(_key('up-next-play'));
    await queueFrames(tester);
    final line = tester.getRect(_key('up-next-seek'));
    await tester.tapAt(line.center);
    await queueFrames(tester);
    expect(player.log, ['pause', 'seek 100']);
    // The bottom of the player has not taken either of them.
    expect(upNextHost(tester).stage.fold, 1);
  });

  testWidgets('the card slider follows reports for screen readers', (
    tester,
  ) async {
    final player = _player();
    await pumpQueuePlayer(tester, player, tier: MaterialMotionTier.low);
    await openUpNext(tester);
    player.report(const Duration(milliseconds: 23500));
    await queueFrames(tester, 2);
    final node = tester.getSemantics(_key('up-next-seek'));
    expect(node.value, '0:23');
    tester.binding.performSemanticsAction(
      SemanticsActionEvent(
        type: SemanticsAction.increase,
        viewId: tester.view.viewId,
        nodeId: node.id,
      ),
    );
    await queueFrames(tester, 2);
    expect(player.log, ['seek 28']);
  });

  testWidgets('the card slider seeks to the announced track boundaries', (
    tester,
  ) async {
    final player = _player()..playing = false;
    await pumpQueuePlayer(tester, player);
    await openUpNext(tester);
    for (final (at, action, label, target) in [
      (198500, SemanticsAction.increase, '3:20', 200),
      (1200, SemanticsAction.decrease, '0:00', 0),
    ]) {
      player.report(Duration(milliseconds: at));
      await queueFrames(tester, 2);
      final node = tester.getSemantics(_key('up-next-seek'));
      expect(
        action == SemanticsAction.increase
            ? node.increasedValue
            : node.decreasedValue,
        label,
      );
      tester.binding.performSemanticsAction(
        SemanticsActionEvent(
          type: action,
          viewId: tester.view.viewId,
          nodeId: node.id,
        ),
      );
      await queueFrames(tester, 2);
      expect(player.position, Duration(seconds: target));
    }
  });

  testWidgets('Autoplay has its switch between the songs', (tester) async {
    await pumpQueuePlayer(
      tester,
      _player(),
      settings: const AppSettings(autoplay: true),
    );
    await openUpNext(tester);
    expect(find.text('Similar songs follow'), findsOneWidget);
    final row = tester.getRect(find.byType(AppSwitch)).center.dy;
    expect(row, greaterThan(tester.getRect(_row('Six')).bottom));
    expect(row, lessThan(tester.getRect(_row('Seven')).top));
    await tester.tap(find.byType(AppSwitch));
    await queueFrames(tester);
    expect(tester.widget<AppSwitch>(find.byType(AppSwitch)).value, isFalse);
  });

  testWidgets('a queue without a next song offers the Library', (tester) async {
    await pumpQueuePlayer(tester, QueuePlayer([queueSong('Only')]));
    await openUpNext(tester);
    expect(find.text('Shuffle library'), findsOneWidget);
    expect(_key('up-next-played'), findsNothing);
    expect(
      find.bySemanticsLabel(RegExp('^Up next, Last song, ends at')),
      findsOneWidget,
    );
  });

  testWidgets('a screen reader moves and removes songs with actions', (
    tester,
  ) async {
    final player = _player();
    await pumpQueuePlayer(tester, player);
    await openUpNext(tester);
    void act(String title, String action) {
      final node = tester.getSemantics(_row(title));
      final id = CustomSemanticsAction.getIdentifier(
        CustomSemanticsAction(label: action),
      );
      expect(node.getSemanticsData().customSemanticsActionIds, contains(id));
      tester.binding.performSemanticsAction(
        SemanticsActionEvent(
          type: SemanticsAction.customAction,
          viewId: tester.view.viewId,
          nodeId: node.id,
          arguments: id,
        ),
      );
    }

    act('Five', 'Move up');
    await queueFrames(tester);
    act('Five', 'Move down');
    await queueFrames(tester);
    act('Six', 'Play next');
    await queueFrames(tester);
    act('Four', 'Remove from Queue');
    await queueFrames(tester);
    expect(player.log, ['move 4 3', 'move 3 4', 'move 5 3 chosen', 'remove 4']);
  });

  for (final closing in [false, true]) {
    testWidgets('reduced motion settles an ongoing queue fold '
        '(closing: $closing)', (tester) async {
      await pumpQueuePlayer(tester, _player());
      final stage = upNextHost(tester).stage;
      if (closing) {
        await openUpNext(tester);
        stage.close();
      } else {
        stage.open();
      }
      await queueFrames(tester, 4);
      expect(stage.fold, inExclusiveRange(0, 1));
      tester.platformDispatcher.accessibilityFeaturesTestValue =
          const FakeAccessibilityFeatures(reduceMotion: true);
      await tester.pump();
      expect(stage.fold, closing ? 0 : 1);
      expect(stage.covers.value, !closing);
      expect(find.byType(UpNextPage), closing ? findsNothing : findsOneWidget);
      await queueFrames(tester, 2);
      expect(stage.fold, closing ? 0 : 1);
    });
  }

  testWidgets('reduced motion swaps the pages at once', (tester) async {
    await pumpQueuePlayer(tester, _player(), still: true);
    final stage = upNextHost(tester).stage;
    upNextHost(tester).open();
    await tester.pump();
    expect(stage.fold, 1);
    expect(_row('Four'), findsOneWidget);
    await tester.tap(_key('up-next-close'));
    await tester.pump();
    expect(stage.fold, 0);
  });

  testWidgets(
    'Up Next honors reduced motion independently of disabled animations',
    (tester) async {
      await pumpQueuePlayer(tester, _player());
      tester.platformDispatcher.accessibilityFeaturesTestValue =
          const FakeAccessibilityFeatures(reduceMotion: true);
      await tester.pump();
      final host = upNextHost(tester);
      host.open();
      await tester.pump();
      expect(host.stage.fold, 1);
      expect(_row('Four'), findsOneWidget);
      await tester.tap(_key('up-next-close'));
      await tester.pump();
      expect(host.stage.fold, 0);
    },
  );

  testWidgets('an episode has no shuffle, Autoplay or Library offer', (
    tester,
  ) async {
    await pumpQueuePlayer(
      tester,
      QueuePlayer([
        for (final title in ['One', 'Two']) queueSong(title, kind: 'episode'),
      ]),
    );
    await openUpNext(tester);
    expect(find.byType(PlayerPlaybackModeToolbar), findsNothing);
    expect(find.byType(AppSwitch), findsNothing);
  });

  testWidgets('turning the phone gives every part back to the player', (
    tester,
  ) async {
    await pumpQueuePlayer(tester, _player());
    await openUpNext(tester);
    final upright = tester.view.physicalSize;
    tester.view.physicalSize = Size(upright.height, upright.width);
    await queueFrames(tester);
    expect(find.byType(UpNextPage), findsNothing);
    final parts = find.byType(UpNextPart);
    expect(parts, findsWidgets);
    for (var i = 0; i < parts.evaluate().length; i++) {
      expect(parts.at(i), isNot(paintsNothing));
    }
    tester.view.physicalSize = upright;
    await queueFrames(tester);
    expect(upNextHost(tester).stage.fold, 0);
    await openUpNext(tester);
    expect(_row('Four'), findsOneWidget);
  });

  testWidgets('a phone on its side and a tablet keep the sheet', (
    tester,
  ) async {
    for (final size in const [Size(915, 412), Size(800, 1280)]) {
      await pumpQueuePlayer(tester, _player(), size: size);
      expect(upNextHost(tester).open(), isFalse);
      await tester.tap(find.byTooltip('Up next'));
      await queueFrames(tester);
      expect(find.byType(PlayerQueueSheet), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 1));
    }
  });
}
