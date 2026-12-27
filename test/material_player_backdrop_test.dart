import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:audio_service/audio_service.dart';
import 'package:cached_network_image/cached_network_image.dart'
    show MultiImageStreamCompleter;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart'
    show
        ClipRectLayer,
        PictureLayer,
        RenderRepaintBoundary,
        ShaderMaskLayer,
        debugOnProfilePaint;
import 'package:flutter/services.dart' show MethodChannel;
import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/models/settings.dart';
import 'package:mornye/providers/music_player_provider.dart';
import 'package:mornye/providers/runtime_profile_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/routes/now_playing_route.dart';
import 'package:mornye/services/cover_cache_manager.dart';
import 'package:mornye/services/cover_store.dart';
import 'package:mornye/theme/app_motion.dart';
import 'package:mornye/theme/material_motion.dart';
import 'package:mornye/widgets/cached_cover_image.dart';
import 'package:mornye/widgets/decorative_phase.dart';
import 'package:mornye/widgets/material_player_backdrop.dart';
import 'package:mornye/widgets/mornye_moving_backdrop.dart';
import 'package:mornye/widgets/mornye_player_background.dart';
import 'package:mornye/widgets/player_artwork.dart';

import 'support/animated_cover.dart';
import 'support/fixed_settings.dart';

const _key = ValueKey('backdrop');
final _cached = find.byWidgetPredicate(
  (widget) => widget is RawImage && widget.fit == BoxFit.fill,
);
final _scheme = ColorScheme.fromSeed(seedColor: Colors.teal);

late File _cover;
late File _animated;
late File _noise;
late File _translucent;

MediaItem _item(File cover) =>
    MediaItem(id: cover.path, title: 'Track', artUri: Uri.file(cover.path));

/// One colour per pixel at an odd size, so any shift in how the cover is
/// sampled or masked shows up; [translucent] also varies the alpha.
Future<File> _writeNoise(Directory dir, {required bool translucent}) async {
  final random = math.Random(translucent ? 2 : 1);
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder);
  for (var y = 0; y < 89; y++) {
    for (var x = 0; x < 97; x++) {
      canvas.drawRect(
        Rect.fromLTWH(x.toDouble(), y.toDouble(), 1, 1),
        Paint()
          ..color = Color.fromARGB(
            translucent ? 64 + random.nextInt(192) : 255,
            random.nextInt(256),
            random.nextInt(256),
            random.nextInt(256),
          ),
      );
    }
  }
  final image = await recorder.endRecording().toImage(97, 89);
  final png = await image.toByteData(format: ui.ImageByteFormat.png);
  image.dispose();
  return File('${dir.path}/noise_$translucent.png')
    ..writeAsBytesSync(png!.buffer.asUint8List());
}

/// [MaterialPlayerBackdrop] as it drew the cover before the band mask: one
/// `ShaderMask` over the whole cover box. The blurred surface below it is
/// the widget's own.
class _WholeBoxMask extends StatelessWidget {
  const _WholeBoxMask({required this.mediaItem, required this.showArtwork});

  final MediaItem mediaItem;
  final bool showArtwork;

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final appBarHeight = MediaQuery.paddingOf(context).top + kToolbarHeight;
    // The same fade as the widget's own.
    final motion = AppMotion.effects(
      context,
      const AppMotionSpec(Duration.zero, Curves.linear),
    );
    return Stack(
      fit: StackFit.expand,
      children: [
        HeroMode(
          enabled: false,
          child: MaterialPlayerBackdrop(
            mediaItem: mediaItem,
            colorScheme: _scheme,
            showArtwork: false,
          ),
        ),
        Positioned(
          top: 0,
          left: 0,
          right: 0,
          height: size.width < size.height * 0.56
              ? size.height * 0.56
              : size.width.clamp(0.0, size.height * 0.62),
          child: AnimatedOpacity(
            opacity: showArtwork ? 1 : 0,
            duration: motion.duration,
            curve: motion.curve,
            child: Hero(
              tag: kNowPlayingArtworkHeroTag,
              curve: Curves.linear,
              transitionOnUserGestures: true,
              child: ShaderMask(
                blendMode: BlendMode.dstIn,
                shaderCallback: (bounds) => mornyeEasedGradient(
                  Colors.white,
                  Colors.white.withValues(alpha: 0),
                  start: 0.72,
                ).createShader(bounds),
                child: PlayerArtwork(
                  artUri: mediaItem.artUri?.toString(),
                  colorScheme: _scheme,
                  cacheWidth: PlayerArtwork.transitionCacheWidth(context),
                ),
              ),
            ),
          ),
        ),
        Positioned(
          top: 0,
          left: 0,
          right: 0,
          height: appBarHeight + 32,
          child: AnimatedOpacity(
            opacity: showArtwork ? 1 : 0,
            duration: motion.duration,
            curve: motion.curve,
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  stops: [0, appBarHeight / (appBarHeight + 32), 1],
                  colors: const [
                    Color(0x40000000),
                    Color(0x14000000),
                    Color(0x00000000),
                  ],
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

typedef _BuildBackdrop = Widget Function(MediaItem item, bool showArtwork);

/// Labels the frames captured while the cover fades for lyrics.
const _fading = 'fading to ';

Widget _bandMask(MediaItem item, bool showArtwork) => MaterialPlayerBackdrop(
  mediaItem: item,
  colorScheme: _scheme,
  showArtwork: showArtwork,
);

Widget _wholeBoxMask(MediaItem item, bool showArtwork) =>
    _WholeBoxMask(mediaItem: item, showArtwork: showArtwork);

/// Waits until the blur is cached and every image on screen has decoded and
/// faded in.
Future<void> _waitForImages(WidgetTester tester) async {
  bool ready() =>
      _cached.evaluate().isNotEmpty &&
      tester
          .widgetList<RawImage>(find.byType(RawImage))
          .every((image) => image.image != null);
  for (var i = 0; i < 200 && !ready(); i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 5)),
    );
    await tester.pump();
  }
  expect(ready(), isTrue);
  await tester.pump(const Duration(milliseconds: 200));
}

/// The largest channel difference between two captures, and how many
/// channels differ at all.
({int max, int count}) _difference(Uint8List a, Uint8List b) {
  expect(a.length, b.length);
  var max = 0;
  var count = 0;
  for (var i = 0; i < a.length; i++) {
    final difference = (a[i] - b[i]).abs();
    if (difference == 0) continue;
    count++;
    if (difference > max) max = difference;
  }
  return (max: max, count: count);
}

/// What drawing the cover directly instead of through an 8-bit offscreen
/// copy may change: rounding, by at most two levels in a channel (Linux
/// rasterizes the noise cover two levels apart, macOS one). With an
/// opaque cover only a few channels are left where the offscreen's origin
/// rounded a sample or the eased mask differently; a translucent cover
/// blends every pixel.
void _expectRounding(
  Uint8List band,
  Uint8List whole, {
  required bool opaque,
  String? reason,
}) {
  final difference = _difference(band, whole);
  expect(difference.max, lessThanOrEqualTo(2), reason: reason);
  if (opaque) {
    expect(difference.count, lessThan(band.length ~/ 200), reason: reason);
  }
}

Widget _app(Widget child) => MaterialApp(
  home: RepaintBoundary(key: _key, child: child),
);

Widget _backdrop({ColorScheme? scheme, File? cover}) => _app(
  MaterialPlayerBackdrop(
    mediaItem: MediaItem(
      id: 'cover',
      title: 'Track',
      artUri: Uri.file((cover ?? _cover).path),
    ),
    colorScheme: scheme ?? _scheme,
    showArtwork: false,
  ),
);

const _remote = 'https://covers.example.test/track';

Widget _remoteBlur({bool visible = true, String url = _remote}) => _app(
  TickerMode(
    enabled: visible,
    child: MaterialPlayerBackdrop(
      mediaItem: MediaItem(id: 'track', title: 'Track', artUri: Uri.parse(url)),
      colorScheme: _scheme,
      showArtwork: false,
    ),
  ),
);

Widget _moving(String url, {bool visible = true}) => ProviderScope(
  child: _app(
    TickerMode(
      enabled: visible,
      child: MaterialMotionScope(
        tier: MaterialMotionTier.low,
        child: MaterialMovingBackdrop(artUri: url, surface: _scheme.surface),
      ),
    ),
  ),
);

/// The moving backdrop draws a 192 px copy of the cover and two patches.
List<ui.Image> _watchFields() {
  final fields = <ui.Image>[];
  final previous = ui.Image.onCreate;
  ui.Image.onCreate = (image) {
    previous?.call(image);
    if (image.width == 192 && image.height == 192) fields.add(image);
  };
  addTearDown(() => ui.Image.onCreate = previous);
  return fields;
}

Future<void> _pumpImage(WidgetTester tester, {bool animate = false}) async {
  await tester.runAsync(
    () => Future<void>.delayed(const Duration(milliseconds: 5)),
  );
  // Each frame of the test GIF lasts 100 ms.
  await tester.pump(animate ? const Duration(milliseconds: 120) : null);
}

Future<void> _waitForDecode(WidgetTester tester, bool Function() ready) async {
  for (var i = 0; i < 200 && !ready(); i++) {
    await _pumpImage(tester);
  }
  expect(ready(), isTrue);
}

/// The mini player's HTTP cache entry. Each file is a separate response
/// for the same URL, each with its own frame count and timings.
Future<Future<void> Function(File)> _remoteCache(WidgetTester tester) async {
  final provider = coverImageProvider(
    _remote,
    cacheWidth: PlayerArtwork.miniCacheWidth,
  )!;
  final files = StreamController<ui.Codec>();
  addTearDown(files.close);
  PaintingBinding.instance.imageCache.putIfAbsent(
    await provider.obtainKey(ImageConfiguration.empty),
    () => MultiImageStreamCompleter(codec: files.stream, scale: 1),
  );
  return (File file) async {
    final codec = await tester.runAsync(
      () => ui.instantiateImageCodec(file.readAsBytesSync()),
    );
    files.add(codec!);
    await tester.pump();
  };
}

/// The look before caching: the surface, the cover blurred live, the tint.
Widget _liveBlur(double sigma) => _app(
  Stack(
    fit: StackFit.expand,
    children: [
      ColoredBox(color: _scheme.surface),
      ImageFiltered(
        imageFilter: ui.ImageFilter.blur(sigmaX: sigma, sigmaY: sigma),
        child: Image(
          image: ResizeImage(
            FileImage(_cover),
            width: PlayerArtwork.miniCacheWidth,
          ),
          fit: BoxFit.cover,
        ),
      ),
      ColoredBox(color: _scheme.surface.withValues(alpha: 0.72)),
    ],
  ),
);

Future<void> _waitForCover(WidgetTester tester, Finder done) async {
  await _waitForDecode(tester, () => done.evaluate().isNotEmpty);
  expect(done, findsOneWidget);
}

ui.Image _blur(WidgetTester tester) => tester.widget<RawImage>(_cached).image!;

Future<Uint8List> _capture(WidgetTester tester, double pixelRatio) async =>
    (await tester.runAsync(() async {
      final boundary = tester.renderObject<RenderRepaintBoundary>(
        find.byKey(_key),
      );
      final image = await boundary.toImage(pixelRatio: pixelRatio);
      try {
        return (await image.toByteData(
          format: ui.ImageByteFormat.rawRgba,
        ))!.buffer.asUint8List();
      } finally {
        image.dispose();
      }
    }))!;

double _meanDifference(Uint8List a, Uint8List b) {
  expect(a.length, b.length);
  var sum = 0;
  for (var i = 0; i < a.length; i++) {
    sum += (a[i] - b[i]).abs();
  }
  return sum / a.length;
}

void main() {
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    // Red and blue halves split by a white band: enough structure to show
    // how far the blur spreads.
    final recorder = ui.PictureRecorder();
    Canvas(recorder)
      ..drawRect(const Rect.fromLTWH(0, 0, 32, 64), Paint()..color = Colors.red)
      ..drawRect(
        const Rect.fromLTWH(32, 0, 32, 64),
        Paint()..color = Colors.blue,
      )
      ..drawRect(
        const Rect.fromLTWH(0, 28, 64, 8),
        Paint()..color = Colors.white,
      );
    final image = await recorder.endRecording().toImage(64, 64);
    final png = await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();
    final dir = Directory.systemTemp.createTempSync('backdrop_test');
    _cover = File('${dir.path}/cover.png')
      ..writeAsBytesSync(png!.buffer.asUint8List());
    _animated = File('${dir.path}/animated.gif')
      ..writeAsBytesSync(base64Decode(animatedCoverGif));
    _noise = await _writeNoise(dir, translucent: false);
    _translucent = await _writeNoise(dir, translucent: true);
  });

  tearDownAll(() => _cover.parent.deleteSync(recursive: true));

  setUp(() {
    PaintingBinding.instance.imageCache
      ..clear()
      ..clearLiveImages();
  });

  testWidgets('the full-screen gradient stays on the cover during opening', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(160, 320);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final navigator = GlobalKey<NavigatorState>();
    final artUri = Uri.file(_cover.path).toString();
    await tester.pumpWidget(
      RepaintBoundary(
        key: _key,
        child: MaterialApp(
          navigatorKey: navigator,
          home: Align(
            alignment: Alignment.bottomLeft,
            child: SizedBox.square(
              dimension: 44,
              child: Hero(
                tag: kNowPlayingArtworkHeroTag,
                child: PlayerArtwork(
                  artUri: artUri,
                  colorScheme: _scheme,
                  cacheWidth: PlayerArtwork.miniCacheWidth,
                ),
              ),
            ),
          ),
        ),
      ),
    );
    unawaited(
      navigator.currentState!.push(
        NowPlayingRoute(
          child: MaterialPlayerBackdrop(
            mediaItem: MediaItem(
              id: 'cover',
              title: 'Track',
              artUri: Uri.file(_cover.path),
            ),
            colorScheme: _scheme,
            showArtwork: true,
          ),
        ),
      ),
    );
    await tester.pump();
    await _waitForCover(tester, _cached);
    // Two copies of the cover share the box: one above the fade, one in it.
    final width = PlayerArtwork.transitionCacheWidth(
      tester.element(find.byType(MaterialPlayerBackdrop)),
    );
    final artwork = find
        .byWidgetPredicate(
          (widget) => widget is PlayerArtwork && widget.cacheWidth == width,
        )
        .first;
    await _waitForCover(
      tester,
      find.descendant(
        of: artwork,
        matching: find.byWidgetPredicate(
          (widget) => widget is RawImage && widget.image != null,
        ),
      ),
    );

    Future<List<int>> fadePixel() async {
      final bounds = tester.getRect(artwork);
      final x = (bounds.left + bounds.width * 0.25).floor();
      final y = (bounds.top + bounds.height * 0.9).floor();
      final pixels = await _capture(tester, 1);
      return pixels.sublist((y * 160 + x) * 4, (y * 160 + x) * 4 + 4);
    }

    // Frames that come on time: one long step would read as a late frame.
    Future<void> advance(int milliseconds) async {
      for (var left = milliseconds; left > 0; left -= 16) {
        await tester.pump(Duration(milliseconds: left < 16 ? left : 16));
      }
    }

    await advance(390);
    final flying = await fadePixel();
    await advance(50);
    final settled = await fadePixel();
    for (var channel = 0; channel < 4; channel++) {
      expect(flying[channel], closeTo(settled[channel], 5));
    }
    expect(tester.takeException(), isNull);
  });

  testWidgets('a phone cover keeps its fade while moving and updates it for '
      'a new song and size', (tester) async {
    tester.view.physicalSize = const Size(360, 808);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final navigator = GlobalKey<NavigatorState>();
    await tester.pumpWidget(
      RepaintBoundary(
        key: _key,
        child: MaterialApp(navigatorKey: navigator, home: const SizedBox()),
      ),
    );
    final song = ValueNotifier(_item(_cover));
    addTearDown(song.dispose);
    final route = NowPlayingRoute(
      morph: AppMotion.materialPage,
      miniPlayerCard: () =>
          (radius: 20, fill: _scheme.surface, coverRadius: 12),
      miniPlayerGeometry: () => (
        surface: const Rect.fromLTWH(12, 670, 336, 64),
        artwork: const Rect.fromLTWH(22, 680, 44, 44),
      ),
      child: ValueListenableBuilder(
        valueListenable: song,
        builder: (_, item, _) => _bandMask(item, true),
      ),
    );
    unawaited(navigator.currentState!.push(route));
    await tester.pump();
    await _waitForImages(tester);
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 16));
    }

    // The only mask in this player is the artwork's fade band.
    final band = tester.allRenderObjects.singleWhere(
      (object) => object.debugLayer is ShaderMaskLayer,
    );
    var paints = 0;
    final previous = debugOnProfilePaint;
    debugOnProfilePaint = (child) {
      previous?.call(child);
      if (child == band) paints++;
    };
    addTearDown(() => debugOnProfilePaint = previous);

    Future<void> move({bool drag = false}) async {
      final start = route.morphFrame!.window.top;
      paints = 0;
      for (var i = 0; i < 12; i++) {
        if (drag) {
          route.updateDrag(
            DragUpdateDetails(
              globalPosition: Offset(100, 230 + 10.0 * i),
              delta: const Offset(0, 10),
              primaryDelta: 10,
            ),
            808,
          );
        }
        await tester.pump(const Duration(microseconds: 8333));
      }
      expect(route.morphFrame!.window.top, isNot(closeTo(start, 1)));
      expect(paints, 0);
    }

    await move();
    await tester.pumpAndSettle();
    route.startDrag();
    await tester.pump();
    await move(drag: true);
    expect(route.morphFrame!.window.top, closeTo(120, 0.5));

    // A skip during a held drag still paints the next cover.
    final held = await _capture(tester, 1);
    final context = tester.element(find.byType(MaterialPlayerBackdrop));
    final width = PlayerArtwork.transitionCacheWidth(context);
    await tester.runAsync(
      () =>
          precacheImage(ResizeImage(FileImage(_noise), width: width), context),
    );
    song.value = _item(_noise);
    await tester.pumpAndSettle();
    expect(paints, greaterThan(0));
    expect(_meanDifference(held, await _capture(tester, 1)), greaterThan(5));

    final beforeResize = paints;
    final oldMask = (band.debugLayer! as ShaderMaskLayer).maskRect!;
    tester.view.physicalSize = const Size(384, 840);
    await tester.pump();
    await _waitForImages(tester);
    await tester.pumpAndSettle();
    expect(paints, greaterThan(beforeResize));
    final mask = (band.debugLayer! as ShaderMaskLayer).maskRect!;
    expect(mask.width, 384);
    expect(mask.top, greaterThan(oldMask.top));
    route.cancelDrag();
    await tester.pumpAndSettle();
    route.navigator!.pop();
    await tester.pump();
    await move();
    await tester.pumpAndSettle();
  });

  testWidgets('a covered player stops decoding custom motion artwork', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(360, 780);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final item = _item(
      _cover,
    ).copyWith(extras: {'trackArtworkAnimation': _animated.path});
    Widget page(bool visible, {bool enabled = true}) => ProviderScope(
      key: ValueKey(enabled),
      overrides: [
        lowEndDeviceProvider.overrideWithValue(false),
        playbackPlayingProvider.overrideWithValue(true),
        playbackLoadingProvider.overrideWithValue(false),
        settingsProvider.overrideWith(
          () =>
              FixedSettingsNotifier(AppSettings(motionArtworkEnabled: enabled)),
        ),
      ],
      child: _app(
        MaterialMotionScope(
          tier: MaterialMotionTier.high,
          child: MaterialPlayerBackdrop(
            mediaItem: item,
            colorScheme: _scheme,
            showArtwork: visible,
            movingBackground: true,
          ),
        ),
      ),
    );
    final animation = find.byKey(ValueKey(_animated.path));
    bool drifting() => tester
        .widget<MornyeMovingBackdrop>(find.byType(MornyeMovingBackdrop))
        .moving;
    await tester.pumpWidget(page(true));
    expect(animation, findsWidgets);
    expect(drifting(), isFalse);
    await tester.pumpWidget(page(false));
    expect(animation, findsNothing);
    expect(drifting(), isTrue);
    await tester.pumpWidget(page(true));
    expect(animation, findsWidgets);
    expect(drifting(), isFalse);
    await tester.pumpWidget(page(true, enabled: false));
    expect(animation, findsNothing);
    expect(drifting(), isTrue);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('a still blur freezes the first frame of a local GIF', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(200, 400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(_backdrop(cover: _animated));
    await _waitForCover(tester, _cached);
    final blur = _blur(tester);
    for (var frame = 0; frame < 5; frame++) {
      await _pumpImage(tester, animate: true);
      expect(_cached, findsOneWidget);
      expect(_blur(tester), same(blur));
    }
    await tester.pumpWidget(const SizedBox());
  });

  for (final style in ['Material', 'Mornye']) {
    testWidgets(
      'a low tier moving backdrop draws three fields per cover ($style)',
      (tester) async {
        final fields = _watchFields();
        final url = _animated.uri.toString();
        Widget backdrop(bool visible) => style == 'Material'
            ? _moving(url, visible: visible)
            : _app(
                MornyeMovingBackdrop(
                  artUri: url,
                  visible: visible,
                  moving: false,
                ),
              );
        await tester.pumpWidget(backdrop(true));
        await _waitForDecode(tester, () => fields.isNotEmpty);
        expect(fields.length, 3);
        for (final visible in [false, true]) {
          await tester.pumpWidget(backdrop(visible));
          for (var i = 0; i < 4; i++) {
            await _pumpImage(tester, animate: true);
          }
          expect(fields.length, 3, reason: 'visible: $visible');
          expect(DecorativePhase.debugClockRunning, isFalse);
        }
        await tester.pumpWidget(const SizedBox());
        expect(fields.every((image) => image.debugDisposed), isTrue);
      },
    );
  }

  for (final change in ['reduce motion', 'cover the player']) {
    testWidgets('moving fields release the previous cover on $change', (
      tester,
    ) async {
      addTearDown(
        tester.platformDispatcher.clearAccessibilityFeaturesTestValue,
      );
      final fields = _watchFields();
      await tester.pumpWidget(_moving(_cover.path));
      await _waitForDecode(tester, () => fields.length == 3);
      await tester.pumpAndSettle();
      await tester.pumpWidget(_moving(_noise.path));
      await _waitForDecode(tester, () => fields.length == 6);
      expect(fields.first.debugDisposed, isFalse);
      if (change == 'reduce motion') {
        tester.platformDispatcher.accessibilityFeaturesTestValue =
            const FakeAccessibilityFeatures(disableAnimations: true);
        await tester.pump();
      } else {
        await tester.pumpWidget(_moving(_noise.path, visible: false));
      }
      expect(fields.take(3).every((image) => image.debugDisposed), isTrue);
      expect(fields.skip(3).any((image) => image.debugDisposed), isFalse);
      await tester.pumpWidget(const SizedBox());
      expect(fields.every((image) => image.debugDisposed), isTrue);
    });
  }

  testWidgets('a covered Material backdrop defers its resume redraw', (
    tester,
  ) async {
    final fields = _watchFields();
    final url = _cover.uri.toString();
    await tester.pumpWidget(_moving(url));
    await _waitForDecode(tester, () => fields.isNotEmpty);
    expect(fields.length, 3);
    await tester.pumpWidget(_moving(url, visible: false));
    final lifecycle = tester.binding.handleAppLifecycleStateChanged;
    lifecycle(AppLifecycleState.hidden);
    lifecycle(AppLifecycleState.paused);
    lifecycle(AppLifecycleState.resumed);
    await tester.pump();
    expect(fields.length, 3);
    await tester.pumpWidget(_moving(url));
    await tester.pumpAndSettle();
    expect(fields.length, 6);
    await tester.pumpWidget(const SizedBox());
  });

  group('cached covers', () {
    const paths = MethodChannel('plugins.flutter.io/path_provider');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    setUpAll(() {
      messenger.setMockMethodCallHandler(
        paths,
        (_) async => _cover.parent.path,
      );
      // Create the shared cache outside the widget tests' fake clocks.
      addTearDown(CoverCacheManager.instance.dispose);
    });
    tearDownAll(() {
      messenger.setMockMethodCallHandler(paths, null);
    });

    testWidgets('both backdrops read the still image kept by CoverStore', (
      tester,
    ) async {
      const ref = 'network://example/track.flac#cover';
      messenger.setMockMethodCallHandler(
        paths,
        (_) async => _cover.parent.path,
      );
      final stored = await tester.runAsync(
        () => CoverStore.instance.adopt(ref, _animated.path),
      );
      expect(stored, isNotNull);
      await tester.pumpWidget(_remoteBlur(url: ref));
      await _waitForCover(tester, _cached);
      final fields = _watchFields();
      await tester.pumpWidget(_moving(ref));
      await _waitForDecode(tester, () => fields.isNotEmpty);
      await tester.pump(const Duration(milliseconds: 360));
      expect(fields.length, 3);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets(
      'a hidden moving backdrop waits to draw and follows a refresh',
      (tester) async {
        final fields = _watchFields();
        final deliver = await _remoteCache(tester);
        await tester.pumpWidget(_moving(_remote, visible: false));
        await deliver(_cover);
        final cache = PaintingBinding.instance.imageCache;
        await _waitForDecode(tester, () => cache.pendingImageCount == 0);
        expect(fields.length, 0);
        await tester.pumpWidget(_moving(_remote));
        await _waitForDecode(tester, () => fields.isNotEmpty);
        expect(fields.length, 3);
        await deliver(_noise);
        await _waitForDecode(tester, () => fields.length > 3);
        await tester.pumpAndSettle();
        expect(fields.length, 6);
        expect(fields.take(3).every((image) => image.debugDisposed), isTrue);
        await tester.pumpWidget(const SizedBox());
        expect(fields.every((image) => image.debugDisposed), isTrue);
      },
    );

    for (final loaded in [false, true]) {
      testWidgets('a cached HTTP animation keeps one blur (loaded: $loaded)', (
        tester,
      ) async {
        final deliver = await _remoteCache(tester);
        if (!loaded) await tester.pumpWidget(_remoteBlur());
        await deliver(_animated);
        if (loaded) {
          final cache = PaintingBinding.instance.imageCache;
          await _waitForDecode(tester, () => cache.pendingImageCount == 0);
          await tester.pumpWidget(_remoteBlur());
        }
        await _waitForCover(tester, _cached);
        final blur = _blur(tester);
        for (final visible in [true, false, true]) {
          await tester.pumpWidget(_remoteBlur(visible: visible));
          for (var i = 0; i < 4; i++) {
            await _pumpImage(tester, animate: true);
            expect(_cached, findsOneWidget);
            expect(_blur(tester), same(blur));
          }
          expect(tester.binding.hasScheduledFrame, isFalse);
        }
        await tester.pumpWidget(const SizedBox());
      });
    }

    testWidgets('the sharp cover can keep playing the same cached GIF', (
      tester,
    ) async {
      // The sharp cover and blur request the same 132 px decode.
      tester.view.physicalSize = const Size(120, 200);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final deliver = await _remoteCache(tester);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            settingsProvider.overrideWith(
              () => FixedSettingsNotifier(
                AppSettings(motionArtworkEnabled: true),
              ),
            ),
          ],
          child: _app(
            MaterialPlayerBackdrop(
              mediaItem: MediaItem(
                id: 'track',
                title: 'Track',
                artUri: Uri.parse(_remote),
                extras: const {'trackArtworkAnimation': _remote},
              ),
              colorScheme: _scheme,
              showArtwork: true,
            ),
          ),
        ),
      );
      await deliver(_animated);
      await _waitForCover(tester, _cached);
      final blur = _blur(tester);
      final sharp = find.descendant(
        of: find.byKey(const ValueKey(_remote)),
        matching: find.byType(RawImage),
      );
      ui.Image current() => tester.widget<RawImage>(sharp.first).image!;
      final start = current().clone();
      addTearDown(start.dispose);
      for (var i = 0; i < 100 && current().isCloneOf(start); i++) {
        await _pumpImage(tester, animate: true);
      }
      expect(current().isCloneOf(start), isFalse);
      expect(_blur(tester), same(blur));
      await tester.pumpWidget(const SizedBox());
    });

    // Animated replacements use the real cache in cover_effect_refresh_test.
    for (final visible in [true, false]) {
      testWidgets('a refreshed HTTP cover reaches the blur '
          '(visible: $visible)', (tester) async {
        final deliver = await _remoteCache(tester);
        await tester.pumpWidget(_remoteBlur());
        await deliver(_cover);
        await _waitForCover(tester, _cached);
        final first = _blur(tester);
        if (!visible) await tester.pumpWidget(_remoteBlur(visible: false));
        await deliver(_noise);
        if (!visible) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 20)),
          );
          await tester.pump();
          expect(_blur(tester), same(first));
          await tester.pumpWidget(_remoteBlur());
        }
        final replacement = find.byWidgetPredicate(
          (widget) =>
              widget is RawImage &&
              widget.fit == BoxFit.fill &&
              widget.image != first,
        );
        await _waitForCover(tester, replacement);
        await tester.pumpAndSettle();
        expect(_blur(tester), isNot(same(first)));
        expect(first.debugDisposed, isTrue);
        await tester.pumpWidget(const SizedBox());
      });
    }
  });

  testWidgets('smaller Material blur buffers preserve the displayed radius', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1080, 2340);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    Uint8List? reference;
    ui.Image? previous;
    for (final (tier, width, height) in [
      (MaterialMotionTier.high, 270, 585),
      (MaterialMotionTier.mid, 180, 390),
      (MaterialMotionTier.low, 135, 293),
    ]) {
      await tester.pumpWidget(
        MaterialMotionScope(tier: tier, child: _backdrop()),
      );
      await _waitForCover(tester, _cached);
      final blur = _blur(tester);
      expect((blur.width, blur.height), (width, height));
      if (previous != null) expect(previous.debugDisposed, isTrue);
      previous = blur;
      final image = await _capture(tester, 3);
      reference ??= image;
      expect(_meanDifference(image, reference), lessThan(1));
    }
    await tester.pumpWidget(const SizedBox());
    expect(previous!.debugDisposed, isTrue);
  });

  testWidgets('blurs live until the cover decodes, then draws it once', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(400, 800);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(_backdrop());
    expect(find.byType(ImageFiltered), findsOneWidget);
    await _waitForCover(tester, _cached);
    expect(find.byType(ImageFiltered), findsNothing);
    final first = _blur(tester);
    // A quarter of the 400 x 800 physical pixels in each direction.
    expect((first.width, first.height), (100, 200));

    // Frames and rebuilds with the same inputs reuse the image.
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpWidget(_backdrop(scheme: _scheme.copyWith()));
    expect(_blur(tester), same(first));
    expect(first.debugDisposed, isFalse);

    // The surface can follow the next track without redrawing the blur.
    await tester.pumpWidget(
      _backdrop(scheme: _scheme.copyWith(surface: Colors.black)),
    );
    expect(_blur(tester), same(first));
    expect(first.debugDisposed, isFalse);
    final surfaces = tester
        .widgetList<ColoredBox>(find.byType(ColoredBox))
        .map((box) => box.color);
    expect(surfaces, contains(Colors.black));
    expect(surfaces, isNot(contains(Colors.black.withValues(alpha: 0.72))));
    expect(
      tester.widget<RawImage>(_cached).opacity!.value,
      closeTo(0.28, 1e-6),
    );

    // A new size draws a new image and releases the old one.
    tester.view.physicalSize = const Size(800, 400);
    await tester.pump();
    final landscape = _blur(tester);
    expect((landscape.width, landscape.height), (200, 100));
    expect(first.debugDisposed, isTrue);
    expect(
      find.byType(Hero),
      findsNothing,
      reason: 'The landscape cover card owns the artwork Hero',
    );

    await tester.pumpWidget(const SizedBox());
    expect(landscape.debugDisposed, isTrue);
  });

  for (final surface in [Colors.black, Colors.white, const Color(0x805283b0)]) {
    testWidgets('the cached cover matches the two surface layers on $surface', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(160, 320);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        _backdrop(
          scheme: _scheme.copyWith(surface: surface),
          cover: _translucent,
        ),
      );
      await _waitForCover(tester, _cached);
      final actual = await _capture(tester, 1);
      final blur = _blur(tester).clone();
      addTearDown(blur.dispose);
      await tester.pumpWidget(
        _app(
          Stack(
            fit: StackFit.expand,
            children: [
              ColoredBox(color: surface),
              RawImage(
                image: blur,
                fit: BoxFit.fill,
                filterQuality: FilterQuality.low,
              ),
              ColoredBox(color: surface.withValues(alpha: surface.a * 0.72)),
            ],
          ),
        ),
      );
      final reference = await _capture(tester, 1);
      expect(_difference(actual, reference).max, lessThanOrEqualTo(2));
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }

  testWidgets('a window resize stretches the blur and draws it once settled', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(800, 600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(_backdrop());
    await _waitForCover(tester, _cached);
    final first = _blur(tester);
    expect((first.width, first.height), (200, 150));

    // Every frame of a live resize keeps the blur drawn for the first size.
    for (var frame = 1; frame <= 10; frame++) {
      tester.view.physicalSize = Size(800 + frame * 16, 600 + frame * 8);
      await tester.pump(const Duration(milliseconds: 16));
      expect(first.debugDisposed, isFalse, reason: 'frame $frame');
      expect(identical(_blur(tester), first), isTrue, reason: 'frame $frame');
    }
    expect(tester.getSize(_cached), const Size(960, 680));

    // Once the size settles, the blur is drawn for it.
    await tester.pump(const Duration(milliseconds: 200));
    final settled = _blur(tester);
    expect(settled, isNot(same(first)));
    expect((settled.width, settled.height), (240, 170));
    expect(first.debugDisposed, isTrue);
    await tester.pump(const Duration(seconds: 1));
    expect(_blur(tester), same(settled));

    await tester.pumpWidget(const SizedBox());
    expect(settled.debugDisposed, isTrue);
  });

  for (final dpr in [1.0, 3.0]) {
    testWidgets('cached blur matches the live blur at ${dpr}x', (tester) async {
      tester.view.physicalSize = Size(160 * dpr, 320 * dpr);
      tester.view.devicePixelRatio = dpr;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(_backdrop());
      await _waitForCover(tester, _cached);
      final cached = await _capture(tester, dpr);

      Future<Uint8List> live(double sigma) async {
        await tester.pumpWidget(_liveBlur(sigma));
        await _waitForCover(
          tester,
          find.byWidgetPredicate((w) => w is RawImage && w.image != null),
        );
        return _capture(tester, dpr);
      }

      final reference = await live(48);
      final difference = _meanDifference(cached, reference);
      // A blur a third smaller is a clearly different look; the cached
      // image stays well within that distance of the live blur.
      final smaller = _meanDifference(await live(32), reference);
      expect(difference, lessThan(1));
      expect(difference, lessThan(smaller / 4));
    });
  }

  for (final (physical, dpr) in [
    (const Size(160, 320), 1.0),
    (const Size(540, 1170), 3.0),
    (const Size(1080, 2340), 2.625),
    (const Size(800, 1000), 2.0),
  ]) {
    testWidgets('the band mask draws the whole-box mask at $physical, '
        '${dpr}x', (tester) async {
      tester.view.physicalSize = physical;
      tester.view.devicePixelRatio = dpr;
      addTearDown(tester.view.reset);

      for (final cover in [_cover, _noise, _translucent]) {
        Future<Uint8List> capture(_BuildBackdrop backdrop) async {
          await tester.pumpWidget(_app(backdrop(_item(cover), true)));
          await _waitForImages(tester);
          return _capture(tester, dpr);
        }

        _expectRounding(
          await capture(_bandMask),
          await capture(_wholeBoxMask),
          opaque: cover != _translucent,
          reason: cover.path,
        );
      }
    });
  }

  testWidgets('the last fractional artwork row fades into the background', (
    tester,
  ) async {
    // A 720 x 1560 screen with an 84 pixel navigation bar. The cover
    // ends at y = 826.56, so row 826 is inside the hard clip.
    const dpr = 2.0;
    tester.view.physicalSize = const Size(720, 1476);
    tester.view.devicePixelRatio = dpr;
    addTearDown(tester.view.reset);

    Future<Uint8List> lastRow(bool visible) async {
      await tester.pumpWidget(_app(_bandMask(_item(_cover), visible)));
      await _waitForImages(tester);
      await tester.pumpAndSettle();
      final pixels = await _capture(tester, dpr);
      return pixels.sublist(826 * 720 * 4, 827 * 720 * 4);
    }

    final cover = await lastRow(true);
    final mask = tester.layers.whereType<ShaderMaskLayer>().single;
    final clip = mask.firstChild! as ClipRectLayer;
    // A hard clip can include the last pixel even when the renderer
    // only partially applies a mask ending at the very same fraction.
    expect(clip.clipRect!.bottom * dpr, closeTo(826.56, 1e-6));
    expect(mask.maskRect!.bottom * dpr, greaterThanOrEqualTo(827));
    final background = await lastRow(false);
    expect(_difference(cover, background).max, lessThanOrEqualTo(2));
  });

  testWidgets('masks only the band of the cover the fade changes', (
    tester,
  ) async {
    const dpr = 2.625;
    tester.view.physicalSize = const Size(1080, 2340);
    tester.view.devicePixelRatio = dpr;
    addTearDown(tester.view.reset);
    final box = Rect.fromLTWH(0, 0, 1080 / dpr, 2340 / dpr * 0.56);

    Future<ShaderMaskLayer> mask(_BuildBackdrop backdrop) async {
      await tester.pumpWidget(_app(backdrop(_item(_noise), true)));
      await _waitForImages(tester);
      final masks = tester.layers.whereType<ShaderMaskLayer>();
      expect(masks, hasLength(1));
      return masks.single;
    }

    expect((await mask(_wholeBoxMask)).maskRect, box);
    final layer = await mask(_bandMask);
    final clip = layer.firstChild! as ClipRectLayer;
    final band = clip.clipRect!;
    expect(band.left, 0);
    expect(band.right, box.right);
    expect(band.bottom, box.bottom);
    // On a whole device pixel, one or two above the first faded row: the
    // offscreen layer covers 28% of the box instead of all of it.
    final top = band.top * dpr;
    expect(top, closeTo(top.roundToDouble(), 1e-9));
    expect(
      top,
      inInclusiveRange(
        box.height * 0.72 * dpr - 2,
        box.height * 0.72 * dpr - 1,
      ),
    );
    expect(band.height / box.height, lessThan(0.282));

    // The masked copy draws nothing above the band, so the offscreen
    // layer holds the band alone. The cover's track change fade gives it
    // a layer of its own, so a clip layer bounds it to the band.
    final maskRect = layer.maskRect!;
    expect(maskRect.topLeft, band.topLeft);
    expect(maskRect.right, band.right);
    expect(
      maskRect.bottom,
      inInclusiveRange(band.bottom, band.bottom + 1 / dpr),
    );
    expect(
      clip.depthFirstIterateChildren().whereType<PictureLayer>(),
      isNotEmpty,
    );

    // A longer Cover fade starts the band higher up the cover.
    final long = (await mask(
      (item, showArtwork) => MaterialPlayerBackdrop(
        mediaItem: item,
        colorScheme: _scheme,
        showArtwork: showArtwork,
        fadeStart: 0.608,
      ),
    )).maskRect!;
    expect(long.bottom, maskRect.bottom);
    expect(
      long.top * dpr,
      inInclusiveRange(
        box.height * 0.608 * dpr - 2,
        box.height * 0.608 * dpr - 1,
      ),
    );
  });

  testWidgets('a skip fades the sharp cover in without growing it', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(400, 800);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(_app(_bandMask(_item(_cover), true)));
    // Both copies of the cover, above the fade and in it, fade together.
    final width = PlayerArtwork.transitionCacheWidth(
      tester.element(find.byType(MaterialPlayerBackdrop)),
    );
    final covers = tester.widgetList<PlayerArtwork>(
      find.byWidgetPredicate(
        (widget) => widget is PlayerArtwork && widget.cacheWidth == width,
      ),
    );
    expect(covers, hasLength(2));
    for (final cover in covers) {
      expect(cover.crossfade?.duration, greaterThan(Duration.zero));
      expect(cover.crossfadeScale, isNull);
    }
  });

  testWidgets('a new cover fades its blur in over the previous one', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(400, 800);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(_backdrop());
    await _waitForCover(tester, _cached);
    final first = _blur(tester);

    await tester.pumpWidget(_backdrop(cover: _noise));
    // The previous blur stays alone until the next cover decodes.
    expect(_blur(tester), same(first));
    for (var i = 0; i < 200 && _cached.evaluate().length < 2; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 5)),
      );
      await tester.pump();
    }
    final layers = tester.widgetList<RawImage>(_cached).toList();
    expect(layers, hasLength(2));
    expect(layers.map((image) => image.opacity), everyElement(isNull));
    expect(
      tester
          .widgetList<ColoredBox>(find.byType(ColoredBox))
          .map((box) => box.color),
      contains(_scheme.surface.withValues(alpha: 0.72)),
    );
    expect(layers.first.image, same(first));
    final next = layers.last.image!;
    final fade = tester.widget<FadeTransition>(
      find
          .ancestor(
            of: find.byWidget(layers.last),
            matching: find.byType(FadeTransition),
          )
          .first,
    );
    expect(fade.opacity.value, lessThan(0.1));

    await tester.pump(const Duration(milliseconds: 100));
    expect(fade.opacity.value, inExclusiveRange(0.1, 1));
    expect(first.debugDisposed, isFalse);

    await tester.pumpAndSettle();
    expect(_blur(tester), same(next));
    expect(
      tester.widget<RawImage>(_cached).opacity!.value,
      closeTo(0.28, 1e-6),
    );
    expect(first.debugDisposed, isTrue);
    expect(tester.takeException(), isNull);
  });

  testWidgets('reducing motion mid-fade releases the old blur immediately', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(400, 800);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    await tester.pumpWidget(_backdrop());
    await _waitForCover(tester, _cached);
    final first = _blur(tester);
    await tester.pumpWidget(_backdrop(cover: _noise));
    await _waitForDecode(tester, () => _cached.evaluate().length == 2);
    final next = tester.widgetList<RawImage>(_cached).last.image!;
    await tester.pump(const Duration(milliseconds: 40));
    expect(first.debugDisposed, isFalse);
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    await tester.pump();
    expect(_cached, findsOneWidget);
    expect(_blur(tester), same(next));
    expect(first.debugDisposed, isTrue);
    expect(tester.takeException(), isNull);
  });

  testWidgets('reduced motion swaps the blur at once', (tester) async {
    tester.view.physicalSize = const Size(400, 800);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);

    await tester.pumpWidget(_backdrop());
    await _waitForCover(tester, _cached);
    final first = _blur(tester);

    await tester.pumpWidget(_backdrop(cover: _noise));
    for (var i = 0; i < 200 && identical(_blur(tester), first); i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 5)),
      );
      await tester.pump();
    }
    expect(_cached, findsOneWidget);
    expect(_blur(tester), isNot(same(first)));
    expect(first.debugDisposed, isTrue);
  });

  testWidgets('Material prioritizes video over backdrop drift until flagship', (
    tester,
  ) async {
    for (final (tier, video, loading, reduced, moves) in [
      (MaterialMotionTier.low, false, false, false, false),
      (MaterialMotionTier.mid, false, false, false, false),
      (MaterialMotionTier.high, false, false, false, true),
      (MaterialMotionTier.high, true, false, false, false),
      (MaterialMotionTier.flagship, true, false, false, true),
      (MaterialMotionTier.flagship, true, true, false, false),
      (MaterialMotionTier.flagship, true, false, true, false),
    ]) {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            lowEndDeviceProvider.overrideWithValue(false),
            playbackPlayingProvider.overrideWithValue(true),
            playbackLoadingProvider.overrideWithValue(loading),
            settingsProvider.overrideWith(
              () => FixedSettingsNotifier(
                const AppSettings(motionArtworkEnabled: true),
              ),
            ),
          ],
          child: _app(
            MediaQuery(
              data: MediaQueryData(disableAnimations: reduced),
              child: MaterialMotionScope(
                tier: tier,
                child: MaterialMovingBackdrop(
                  artUri: _cover.uri.toString(),
                  surface: _scheme.surface,
                  behindMotionArtwork: video,
                ),
              ),
            ),
          ),
        ),
      );
      final backdrop = tester.widget<MornyeMovingBackdrop>(
        find.byType(MornyeMovingBackdrop),
      );
      expect(backdrop.artUri, _cover.uri.toString());
      expect(backdrop.moving, moves);
    }
    await tester.pumpWidget(const SizedBox());
  });

  for (final surface in [Colors.black, Colors.white]) {
    testWidgets('the moving background drifts while playing and stays as '
        'close to $surface as the still blur', (tester) async {
      tester.view.physicalSize = const Size(200, 400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      addTearDown(DecorativePhase.debugResetClock);
      Widget page({required bool playing}) => ProviderScope(
        key: ValueKey(playing),
        overrides: [
          playbackPlayingProvider.overrideWithValue(playing),
          playbackLoadingProvider.overrideWithValue(false),
        ],
        child: _app(
          MaterialPlayerBackdrop(
            mediaItem: _item(_cover),
            colorScheme: _scheme.copyWith(surface: surface),
            showArtwork: false,
            movingBackground: true,
          ),
        ),
      );
      Future<void> shown() async {
        for (var i = 0; i < 40; i++) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 5)),
          );
          await tester.pump(const Duration(milliseconds: 40));
        }
      }

      await tester.pumpWidget(page(playing: true));
      await shown();
      expect(_cached, findsNothing, reason: 'it takes the still blur\'s place');
      final start = await _capture(tester, 1);
      await tester.pump(MornyeMovingBackdrop.loop ~/ 4);
      final later = await _capture(tester, 1);
      expect(_meanDifference(start, later), greaterThan(4));
      // The surface keeps 72% of every pixel, whatever the cover.
      final base = (surface.r * 255 * 0.72).round();
      for (final page in [start, later]) {
        for (var i = 0; i < page.length; i++) {
          if (i % 4 == 3) continue;
          expect(page[i], inInclusiveRange(base - 2, base + 73));
        }
      }

      await tester.pumpWidget(page(playing: false));
      await shown();
      final paused = await _capture(tester, 1);
      expect(DecorativePhase.debugClockRunning, isFalse);
      await tester.pump(MornyeMovingBackdrop.loop ~/ 4);
      expect(await _capture(tester, 1), paused);
      expect(tester.takeException(), isNull);
    });
  }

  for (final dpr in [1.0, 3.0]) {
    for (final dragToClose in [false, true]) {
      testWidgets('the band mask draws the whole-box mask while opening, '
          'dragging, showing lyrics and closing by '
          '${dragToClose ? 'drag' : 'button'} at ${dpr}x', (tester) async {
        final logical = dpr == 1 ? const Size(160, 320) : const Size(120, 260);
        tester.view.physicalSize = logical * dpr;
        tester.view.devicePixelRatio = dpr;
        addTearDown(tester.view.reset);

        final band = await _transitionFrames(
          tester,
          _bandMask,
          dpr: dpr,
          pageHeight: logical.height,
          dragToClose: dragToClose,
        );
        final whole = await _transitionFrames(
          tester,
          _wholeBoxMask,
          dpr: dpr,
          pageHeight: logical.height,
          dragToClose: dragToClose,
        );
        expect(band.map((frame) => frame.$1), whole.map((frame) => frame.$1));
        for (final (index, (label, pixels)) in band.indexed) {
          final (_, reference) = whole[index];
          if (label.startsWith(_fading)) {
            // The opacity reaches the rows above the band directly instead
            // of through the offscreen copy: two roundings become one.
            expect(
              _difference(pixels, reference).max,
              lessThanOrEqualTo(2),
              reason: label,
            );
          } else {
            _expectRounding(pixels, reference, opaque: true, reason: label);
          }
        }
        expect(tester.takeException(), isNull);
      });
    }
  }
}

/// Opens the player over a mini player cover, drags it, shows and hides
/// lyrics, and closes it, capturing the screen along the way.
Future<List<(String, Uint8List)>> _transitionFrames(
  WidgetTester tester,
  _BuildBackdrop backdrop, {
  required double dpr,
  required double pageHeight,
  required bool dragToClose,
}) async {
  final navigator = GlobalKey<NavigatorState>();
  final showArtwork = ValueNotifier(true);
  addTearDown(showArtwork.dispose);
  final item = _item(_noise);
  await tester.pumpWidget(
    RepaintBoundary(
      key: _key,
      child: MaterialApp(
        navigatorKey: navigator,
        home: Align(
          alignment: Alignment.bottomLeft,
          child: SizedBox.square(
            dimension: 44,
            child: Hero(
              tag: kNowPlayingArtworkHeroTag,
              child: PlayerArtwork(
                artUri: item.artUri.toString(),
                colorScheme: _scheme,
                cacheWidth: PlayerArtwork.miniCacheWidth,
              ),
            ),
          ),
        ),
      ),
    ),
  );
  final route = NowPlayingRoute(
    child: ValueListenableBuilder(
      valueListenable: showArtwork,
      builder: (_, show, _) => backdrop(item, show),
    ),
  );
  final frames = <(String, Uint8List)>[];
  Future<void> capture(String label) async =>
      frames.add((label, await _capture(tester, dpr)));
  Future<void> captureEvery(
    String label,
    int milliseconds,
    int end, {
    bool fading = false,
  }) async {
    for (var time = 0; time < end; time += milliseconds) {
      await capture('${fading ? _fading : ''}$label $time ms');
      await tester.pump(Duration(milliseconds: milliseconds));
    }
    await tester.pumpAndSettle();
    await capture('$label settled');
  }

  unawaited(navigator.currentState!.push(route));
  await tester.pump();
  await _waitForImages(tester);
  await captureEvery('opening', 40, 400);

  route
    ..startDrag()
    ..updateDrag(
      DragUpdateDetails(
        globalPosition: Offset.zero,
        delta: const Offset(0, 37.3),
        primaryDelta: 37.3,
      ),
      pageHeight,
    );
  await tester.pump();
  await capture('dragged');
  if (dragToClose) {
    route.endDrag(
      DragEndDetails(
        velocity: const Velocity(pixelsPerSecond: Offset(0, 2000)),
        primaryVelocity: 2000,
      ),
      pageHeight,
    );
  } else {
    route.cancelDrag();
    await captureEvery('settling', 55, 220);
    showArtwork.value = false;
    await captureEvery('lyrics', 50, 300, fading: true);
    showArtwork.value = true;
    await captureEvery('cover', 75, 300, fading: true);
    navigator.currentState!.pop();
  }
  await tester.pump();
  await captureEvery('closing', 40, 300);
  return frames;
}
