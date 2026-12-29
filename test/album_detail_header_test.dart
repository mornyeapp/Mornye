import 'dart:async';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/theme/app_motion.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/theme/page_transitions.dart';
import 'package:mornye/utils/image_cache_utils.dart';
import 'package:mornye/widgets/album_detail_header.dart';
import 'package:mornye/widgets/cached_cover_image.dart';
import 'package:mornye/widgets/settled_blur.dart';

const _page = ValueKey('page');
const _list = ValueKey('list');

late ui.Image _cover;

class _CoverPainter extends CustomPainter {
  _CoverPainter({required super.repaint});

  int paints = 0;

  @override
  void paint(Canvas canvas, Size size) => paints++;

  @override
  bool shouldRepaint(_CoverPainter oldDelegate) => false;
}

/// A collection page on a 411 x 891 dp phone with a blurred cover header.
/// [playing] stands in for the mini player, which draws a frame every 33 ms.
Widget _collection(
  ScrollController controller, {
  ThemeData? theme,
  bool playing = false,
  Widget? cover,
}) => MaterialApp(
  theme: theme ?? AppTheme.light(),
  home: RepaintBoundary(
    key: _page,
    child: Scaffold(
      body: CustomScrollView(
        controller: controller,
        slivers: [
          AlbumDetailHeader(
            title: 'Album',
            expandedHeight: 534,
            showTitleInAppBar: false,
            background: RawImage(image: _cover, fit: BoxFit.cover),
            coverBuilder: (context, size) =>
                cover ?? RawImage(image: _cover, fit: BoxFit.cover),
          ),
          const SliverToBoxAdapter(child: SizedBox(key: _list, height: 2000)),
        ],
      ),
      bottomNavigationBar: playing ? const LinearProgressIndicator() : null,
    ),
  ),
);

void _phone(WidgetTester tester) {
  // The header settles its blur only in a resumed app.
  tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
  tester.view.physicalSize = const Size(1079, 2339);
  tester.view.devicePixelRatio = 2.625;
  addTearDown(tester.view.reset);
}

bool _blursLive(WidgetTester tester) => tester.layers
    .whereType<ImageFilterLayer>()
    .any((layer) => layer.imageFilter.toString().contains('blur'));

ui.Image? _image(WidgetTester tester) =>
    tester.renderObject<RenderSettledBlur>(find.byType(SettledBlur)).debugImage;

Future<Uint8List> _pixels(WidgetTester tester) async =>
    (await tester.runAsync(() async {
      final boundary = tester.renderObject<RenderRepaintBoundary>(
        find.byKey(_page),
      );
      final image = await boundary.toImage(pixelRatio: 2.625);
      try {
        return (await image.toByteData(
          format: ui.ImageByteFormat.rawRgba,
        ))!.buffer.asUint8List();
      } finally {
        image.dispose();
      }
    }))!;

void main() {
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    // Colour blocks and a bright band, so the blur has edges to soften.
    final recorder = ui.PictureRecorder();
    Canvas(recorder)
      ..drawRect(
        const Rect.fromLTWH(0, 0, 300, 300),
        Paint()..color = const Color(0xFF283593),
      )
      ..drawRect(
        const Rect.fromLTWH(0, 0, 150, 180),
        Paint()..color = const Color(0xFFE64A19),
      )
      ..drawCircle(
        const Offset(210, 110),
        60,
        Paint()..color = const Color(0xFFFFD54F),
      )
      ..drawRect(
        const Rect.fromLTWH(0, 200, 300, 30),
        Paint()..color = Colors.white,
      );
    _cover = await recorder.endRecording().toImage(300, 300);
  });

  tearDownAll(() => _cover.dispose());

  for (final hz in [60.0, 120.0]) {
    testWidgets('a slow local cover only holds two frames at $hz Hz', (
      tester,
    ) async {
      _phone(tester);
      tester.view.display.refreshRate = hz;
      addTearDown(tester.view.display.resetRefreshRate);
      final frame = SteadyStartTicks.frameForRate(hz);
      final navigator = GlobalKey<NavigatorState>();
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          navigatorKey: navigator,
          home: const SizedBox(),
        ),
      );
      final cover = '/album-$hz.png';
      final width = detailHeaderCoverCacheWidth(navigator.currentContext!);
      final provider = coverImageProvider(cover, cacheWidth: width)!;
      final key = await provider.obtainKey(ImageConfiguration.empty);
      final image = Completer<ImageInfo>();
      final cache = PaintingBinding.instance.imageCache;
      cache.putIfAbsent(key, () => OneFrameImageStreamCompleter(image.future));
      addTearDown(() => cache.evict(key));
      final route = SteadyPageRoute<void>(
        builder: (_) => Scaffold(
          body: CustomScrollView(
            slivers: [
              AlbumDetailHeader(
                title: 'Album',
                expandedHeight: 534,
                showTitleInAppBar: false,
                paletteSource: cover,
                background: const SizedBox.expand(),
                coverBuilder: (_, _) => const SizedBox.expand(),
              ),
            ],
          ),
        ),
      );
      navigator.currentState!.push(route);
      await tester.pump();
      await tester.pump(frame);
      expect(route.entranceAnimation!.value, 0);
      await tester.pump(frame);
      await tester.pump(frame);
      final started = route.entranceAnimation!.value;
      image.complete(ImageInfo(image: _cover.clone()));
      await tester.pump(frame);
      expect(started, greaterThan(0));
      expect(route.entranceAnimation!.value, greaterThan(started));
      await tester.pumpAndSettle(frame);
    });
  }

  testWidgets('a collapsing Material header scales the live cover without '
      'repainting it at each size', (tester) async {
    _phone(tester);
    final controller = ScrollController();
    addTearDown(controller.dispose);
    final changed = ValueNotifier(false);
    addTearDown(changed.dispose);
    final painter = _CoverPainter(repaint: changed);
    final cover = CustomPaint(painter: painter);
    await tester.pumpWidget(_collection(controller, cover: cover));
    await tester.pumpAndSettle();
    final before = painter.paints;
    expect(before, greaterThan(0));
    final width = tester.getRect(find.byWidget(cover)).width;
    for (var frame = 1; frame <= 20; frame++) {
      controller.jumpTo(frame * 8);
      await tester.pump(const Duration(milliseconds: 16));
    }
    expect(tester.getRect(find.byWidget(cover)).width, lessThan(width));
    expect(painter.paints, before);

    // An artwork update while the header is still shrunk remains live.
    changed.value = true;
    await tester.pump();
    expect(painter.paints, before + 1);
  });

  testWidgets('the Material header blurs its cover once, not per scroll or '
      'playback frame', (tester) async {
    _phone(tester);
    final controller = ScrollController();
    addTearDown(controller.dispose);
    await tester.pumpWidget(_collection(controller, playing: true));
    var liveFrames = _blursLive(tester) ? 1 : 0;
    final images = <ui.Image?>{};
    for (var frame = 1; frame <= 90; frame++) {
      // Collapses the header part way while the mini player keeps drawing.
      if (frame >= 10 && frame < 40) controller.jumpTo((frame - 9) * 8.0);
      await tester.pump(const Duration(milliseconds: 16));
      if (_blursLive(tester)) liveFrames++;
      if (frame > 2) images.add(_image(tester));
    }
    // The page's first frame and the unchanged one after it, then never.
    expect(liveFrames, 2);
    expect(images, hasLength(1));
    expect(images.single!.debugDisposed, isFalse);
  });

  testWidgets('a Material header fits its content and fades into the page '
      'with room for the list below', (tester) async {
    _phone(tester);
    final controller = ScrollController();
    addTearDown(controller.dispose);
    await tester.pumpWidget(_collection(controller));
    // No raised band between the header and the list.
    expect(find.byKey(const ValueKey('header-sheet-edge')), findsNothing);
    final fade = tester.widget<DecoratedBox>(
      find.byKey(const ValueKey('header-bottom-fade')),
    );
    final gradient =
        (fade.decoration as BoxDecoration).gradient! as LinearGradient;
    expect(gradient.colors.last, AppTheme.light().colorScheme.surface);

    // The cover stays large, and the list starts with three rows in view.
    final cover = tester.getSize(find.byType(RawImage).last);
    expect(cover.width, greaterThanOrEqualTo(200));
    final listTop = tester.getTopLeft(find.byKey(_list)).dy;
    expect(listTop, lessThan(534));
    expect(891 - listTop, greaterThan(3 * 72));
  });

  testWidgets('a Material header keeps its full height for a backdrop shown '
      'whole, as a moving cover is', (tester) async {
    _phone(tester);
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: Scaffold(
          body: CustomScrollView(
            slivers: [
              AlbumDetailHeader(
                title: 'Album',
                expandedHeight: 534,
                showTitleInAppBar: false,
                squareArtwork: false,
                blurAndScrimBackground: false,
                background: RawImage(image: _cover, fit: BoxFit.cover),
              ),
              const SliverToBoxAdapter(
                child: SizedBox(key: _list, height: 2000),
              ),
            ],
          ),
        ),
      ),
    );
    // The backdrop fills the header, and the list starts under all of it.
    expect(tester.getSize(find.byType(RawImage)).height, 534);
    expect(tester.getTopLeft(find.byKey(_list)).dy, 534);
    expect(tester.takeException(), isNull);
  });

  testWidgets('docking and leaving the toolbar keep the header and its '
      'settled blur', (tester) async {
    _phone(tester);
    final controller = ScrollController();
    addTearDown(controller.dispose);
    await tester.pumpWidget(_collection(controller));
    await tester.pump(const Duration(milliseconds: 16));
    final blur = find.byType(SettledBlur);
    final settled = tester.renderObject<RenderSettledBlur>(blur);
    final image = _image(tester);
    expect(image, isNotNull);
    for (final offset in [600.0, 0.0, 600.0, 100.0]) {
      controller.jumpTo(offset);
      await tester.pump();
      expect(tester.renderObject<RenderSettledBlur>(blur), same(settled));
    }
    expect(_image(tester), same(image));
  });

  testWidgets('a loading header can leave the shadow off its cover', (
    tester,
  ) async {
    _phone(tester);
    const cover = ValueKey('cover');
    for (final loading in [false, true]) {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          home: Scaffold(
            body: CustomScrollView(
              slivers: [
                AlbumDetailHeader(
                  title: 'Album',
                  expandedHeight: 534,
                  showTitleInAppBar: false,
                  blurAndScrimBackground: false,
                  background: const SizedBox.expand(),
                  coverShadow: !loading,
                  coverBuilder: (context, size) =>
                      SizedBox.square(key: cover, dimension: size),
                ),
              ],
            ),
          ),
        ),
      );
      await tester.pump();
      final frame = tester.widget<Container>(
        find
            .ancestor(of: find.byKey(cover), matching: find.byType(Container))
            .first,
      );
      expect(
        (frame.decoration! as BoxDecoration).boxShadow,
        loading ? isEmpty : isNotEmpty,
      );
    }
  });

  testWidgets('a placeholder background stays out from behind the cover', (
    tester,
  ) async {
    _phone(tester);
    Widget page({required bool coverBlock}) => MaterialApp(
      theme: AppTheme.light(),
      home: Scaffold(
        body: CustomScrollView(
          slivers: [
            AlbumDetailHeader(
              title: 'Playlist',
              expandedHeight: 534,
              showTitleInAppBar: false,
              blurAndScrimBackground: false,
              background: const Icon(Icons.queue_music, size: 80),
              coverBuilder: coverBlock
                  ? (context, size) => const Icon(Icons.queue_music, size: 48)
                  : null,
            ),
          ],
        ),
      ),
    );
    await tester.pumpWidget(page(coverBlock: true));
    await tester.pump();
    // Only the cover block's icon: none peeks out above it.
    expect(
      tester
          .widgetList<Icon>(find.byIcon(Icons.queue_music))
          .map((i) => i.size),
      [48],
    );

    // Without a cover block the background is the artwork.
    await tester.pumpWidget(page(coverBlock: false));
    await tester.pump();
    expect(
      tester
          .widgetList<Icon>(find.byIcon(Icons.queue_music))
          .map((i) => i.size),
      [80],
    );
  });

  testWidgets('a new window size or theme blurs the header cover again', (
    tester,
  ) async {
    _phone(tester);
    final controller = ScrollController();
    addTearDown(controller.dispose);
    Future<ui.Image> settle() async {
      expect(_blursLive(tester), isTrue);
      tester.binding.scheduleFrame();
      await tester.pump();
      await tester.pump();
      expect(_blursLive(tester), isFalse);
      return _image(tester)!;
    }

    await tester.pumpWidget(_collection(controller));
    final portrait = await settle();

    tester.view.physicalSize = const Size(2339, 1079);
    await tester.pump();
    expect(portrait.debugDisposed, isTrue);
    final landscape = await settle();
    expect((
      landscape.width,
      landscape.height,
    ), isNot((portrait.width, portrait.height)));

    await tester.pumpWidget(_collection(controller, theme: AppTheme.dark()));
    await tester.pump();
    expect(landscape.debugDisposed, isTrue);
    await settle();

    await tester.pumpWidget(const SizedBox());
    expect(_blursLive(tester), isFalse);
  });

  testWidgets('the settled header matches its live blur', (tester) async {
    _phone(tester);
    final controller = ScrollController();
    addTearDown(controller.dispose);
    await tester.pumpWidget(_collection(controller));
    // The first frame draws the blur live, as the header did before.
    expect(_blursLive(tester), isTrue);
    final live = await _pixels(tester);

    tester.binding.scheduleFrame();
    await tester.pump();
    await tester.pump();
    expect(_blursLive(tester), isFalse);
    final settled = await _pixels(tester);

    expect(settled.length, live.length);
    var sum = 0;
    var largest = 0;
    for (var i = 0; i < live.length; i++) {
      final difference = (settled[i] - live[i]).abs();
      sum += difference;
      if (difference > largest) largest = difference;
    }
    // Mean and largest channel difference out of 255 over the whole page.
    expect(sum / live.length, lessThan(0.5));
    expect(largest, lessThan(8));
  });
}
