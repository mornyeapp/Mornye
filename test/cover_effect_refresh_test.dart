import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/services.dart' show MethodChannel;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/services/cover_cache_manager.dart';
import 'package:mornye/utils/cover_art_utils.dart';
import 'package:mornye/widgets/cached_cover_image.dart';
import 'package:mornye/widgets/mornye_cover_effect.dart';
import 'package:mornye/widgets/player_artwork.dart';

import 'support/animated_cover.dart';

class _CacheBinding extends AutomatedTestWidgetsFlutterBinding {
  @override
  bool get overrideHttpClient => false;
}

/// The image reader shared by the two Material backdrops. Count each time
/// they would have to draw a new blur, independent of their own animations.
class _Backdrop extends StatefulWidget {
  const _Backdrop(this.url, this.width);

  final String url;
  final int width;

  @override
  State<_Backdrop> createState() => _BackdropState();
}

class _BackdropState extends MornyeCoverEffectState<_Backdrop> {
  @override
  String get coverSource => widget.url;

  @override
  int get coverWidth => widget.width;

  @override
  bool get stillCover => true;

  int draws = 0;

  @override
  void initState() {
    super.initState();
    resolveCover();
  }

  @override
  void didUpdateWidget(_Backdrop oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.url != oldWidget.url) resolveCover();
  }

  @override
  void coverChanged(ImageInfo? image) {
    if (image != null) draws++;
  }

  @override
  void surfaceReady({required bool redraw}) {}

  @override
  Widget build(BuildContext context) => const SizedBox.shrink();
}

/// Change the first frame's global palette entry from red to green while
/// leaving the second frame and both frames' size and timing alone.
Uint8List _replacement() => base64Decode(animatedCoverGif)
  ..[13] = 0
  ..[14] = 255;

Future<void> _pump(WidgetTester tester, {bool animate = false}) async {
  await tester.runAsync(
    () => Future<void>.delayed(const Duration(milliseconds: 5)),
  );
  // Let the I/O finish without also advancing the cache's save timer.
  await tester.pump(animate ? const Duration(milliseconds: 120) : null);
}

Future<void> _until(
  WidgetTester tester,
  bool Function() ready, {
  bool animate = false,
}) async {
  for (var i = 0; i < 200 && !ready(); i++) {
    await _pump(tester, animate: animate);
  }
  expect(ready(), isTrue);
}

Future<String> _refreshed(WidgetTester tester, String key) async {
  String? file;
  final changes = CoverCacheManager.replacements(
    key,
  ).listen((path) => file = path);
  try {
    await _until(tester, () => file != null);
    return file!;
  } finally {
    unawaited(changes.cancel());
  }
}

Future<int> _green(WidgetTester tester, ui.Image image) async {
  final data = await tester.runAsync(
    () => image.toByteData(format: ui.ImageByteFormat.rawRgba),
  );
  return data!.getUint8(1);
}

void main() {
  final binding = _CacheBinding();
  const channel = MethodChannel('plugins.flutter.io/path_provider');
  final messenger = binding.defaultBinaryMessenger;
  late Directory support;
  late HttpServer server;
  late String base;
  late Completer<void> release;
  late Completer<void> sent;
  final requests = <String>[];
  late Uint8List data;
  late Uint8List green;
  int? status;

  setUpAll(() async {
    support = await Directory.systemTemp.createTemp('cover-refresh-');
    messenger.setMockMethodCallHandler(channel, (_) async => support.path);
    final recorder = ui.PictureRecorder();
    Canvas(recorder).drawPaint(Paint()..color = const Color(0xff00ff00));
    final picture = recorder.endRecording();
    final image = await picture.toImage(2, 2);
    final png = await image.toByteData(format: ui.ImageByteFormat.png);
    green = png!.buffer.asUint8List();
    image.dispose();
    picture.dispose();
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    base = 'http://127.0.0.1:${server.port}';
    server.listen((request) async {
      requests.add(request.uri.path);
      await release.future;
      final code = status;
      if (code == null) {
        final socket = await request.response.detachSocket(writeHeaders: false);
        socket.destroy();
        if (!sent.isCompleted) sent.complete();
        return;
      }
      final response = request.response
        ..persistentConnection = false
        ..statusCode = code
        ..headers.contentType = ContentType(
          'image',
          data == green ? 'png' : 'gif',
        )
        ..headers.set(HttpHeaders.cacheControlHeader, 'max-age=3600');
      if (code == HttpStatus.ok) response.add(data);
      await response.close();
      if (!sent.isCompleted) sent.complete();
    });
    CoverCacheManager.instance.store.cleanupRunMinInterval = Duration.zero;
  });

  setUp(() {
    requests.clear();
    release = Completer<void>();
    sent = Completer<void>();
    status = HttpStatus.ok;
    data = _replacement();
    PaintingBinding.instance.imageCache
      ..clear()
      ..clearLiveImages();
  });

  tearDown(() async {
    if (!release.isCompleted) release.complete();
    await CoverCacheManager.flush();
  });

  tearDownAll(() async {
    await server.close(force: true);
    await CoverCacheManager.instance.dispose();
    messenger.setMockMethodCallHandler(channel, null);
    await support.delete(recursive: true);
  });

  Future<void> expire(
    WidgetTester tester,
    String url, {
    int? width,
    bool still = false,
  }) async {
    await tester.runAsync(() async {
      await CoverCacheManager.instance.putFile(
        url,
        still ? green : base64Decode(animatedCoverGif),
        key: coverCacheKey(url, width: width),
        eTag: '"old"',
        maxAge: const Duration(seconds: -1),
        fileExtension: still ? 'png' : 'gif',
      );
    });
  }

  Widget app(
    String url, {
    bool visible = true,
    bool sharp = false,
    int width = PlayerArtwork.miniCacheWidth,
  }) => TickerMode(
    enabled: visible,
    child: Stack(
      textDirection: TextDirection.ltr,
      children: [
        _Backdrop(url, width),
        if (sharp) Image(image: coverImageProvider(url, cacheWidth: width)!),
      ],
    ),
  );

  _BackdropState effect(WidgetTester tester) =>
      tester.state<_BackdropState>(find.byType(_Backdrop));

  Future<void> stopped(
    WidgetTester tester,
    int draws, {
    ImageInfo? kept,
  }) async {
    await tester.runAsync(CoverCacheManager.flush);
    for (var i = 0; i < 5; i++) {
      await _pump(tester, animate: true);
    }
    expect(effect(tester).draws, draws);
    expect(effect(tester).coverArt, isNotNull);
    if (kept != null) expect(effect(tester).coverArt, same(kept));
    expect(effect(tester).hasCoverStream, isFalse);
    expect(tester.binding.hasScheduledFrame, isFalse);
    expect(requests, hasLength(1));
    await tester.pumpWidget(const SizedBox());
    await tester.runAsync(CoverCacheManager.flush);
  }

  for (final (name, stored, requested) in [
    ('visible', null, 132),
    ('hidden', null, 132),
    ('sharp', null, 132),
    ('still', null, 132),
    ('larger', 1280, 132),
    ('original', null, 132),
    ('preview', 640, 1080),
  ]) {
    testWidgets('an expired GIF is replaced once ($name)', (tester) async {
      final path = stored == null && name != 'original'
          ? '/$name.gif'
          : '/$name/3000x3000bb.gif';
      final url = '$base$path';
      await expire(tester, url, width: stored);
      if (name == 'still') data = green;
      await tester.pumpWidget(
        app(url, sharp: name == 'sharp', width: requested),
      );
      await _until(tester, () => effect(tester).draws == 1);
      expect(await _green(tester, effect(tester).coverArt!.image), 0);
      final hidden = name == 'hidden';
      if (hidden) await tester.pumpWidget(app(url, visible: false));
      release.complete();
      await _until(tester, () => sent.isCompleted);
      if (hidden) {
        await _refreshed(tester, url);
        expect(effect(tester).draws, 1);
        await tester.pumpWidget(app(url));
      }
      await _until(tester, () => effect(tester).draws == 2);
      expect(requests, [stored == null ? path : '/$name/1280x1280bb.gif']);
      expect(await _green(tester, effect(tester).coverArt!.image), 255);
      if (name == 'sharp') {
        ui.Image sharp() =>
            tester.widget<RawImage>(find.byType(RawImage)).image!;
        // A shared decoder can finish its old loop before showing green.
        await tester.runAsync(CoverCacheManager.flush);
        for (var i = 0; i < 10 && await _green(tester, sharp()) != 255; i++) {
          await _pump(tester, animate: true);
        }
        expect(await _green(tester, sharp()), 255);
        final fresh = sharp().clone();
        addTearDown(fresh.dispose);
        await _until(tester, () => !sharp().isCloneOf(fresh), animate: true);
        await tester.pumpWidget(app(url));
      }
      await stopped(tester, 2);
    });
  }

  for (final code in [
    null,
    HttpStatus.notModified,
    HttpStatus.notFound,
    HttpStatus.serviceUnavailable,
  ]) {
    final reason = code == null ? 'a dropped connection' : 'HTTP $code';
    testWidgets('$reason leaves the stale GIF at rest', (tester) async {
      final url = '$base/status-$code.gif';
      await expire(tester, url);
      status = code;
      await tester.pumpWidget(app(url));
      await _until(tester, () => effect(tester).draws == 1);
      release.complete();
      await _until(tester, () => sent.isCompleted);
      await stopped(tester, 1);
    });
  }

  testWidgets('a refreshed GIF draws once after the image cache is emptied', (
    tester,
  ) async {
    final url = '$base/new-decode.gif';
    await expire(tester, url);
    await tester.pumpWidget(app(url));
    await _until(tester, () => effect(tester).draws == 1);
    release.complete();
    await _until(tester, () => effect(tester).draws == 2);
    await tester.pumpWidget(const SizedBox());
    PaintingBinding.instance.imageCache
      ..clear()
      ..clearLiveImages();
    await tester.pumpWidget(app(url));
    await _until(tester, () => effect(tester).draws == 1);
    expect(await _green(tester, effect(tester).coverArt!.image), 255);
    await stopped(tester, 1);
  });

  testWidgets('a GIF replacing a still draws one new blur', (tester) async {
    final url = '$base/still-to-gif.gif';
    await expire(tester, url, still: true);
    data = base64Decode(animatedCoverGif);
    await tester.pumpWidget(app(url));
    await _until(tester, () => effect(tester).draws == 1);
    expect(await _green(tester, effect(tester).coverArt!.image), 255);
    release.complete();
    await _until(tester, () => effect(tester).draws == 2);
    expect(await _green(tester, effect(tester).coverArt!.image), 0);
    await stopped(tester, 2);
  });

  testWidgets('a corrupt refresh keeps a valid HTTP still', (tester) async {
    final url = '$base/stale-still.png';
    await expire(tester, url, still: true);
    data = Uint8List.fromList([0, 1, 2]);
    await tester.pumpWidget(app(url));
    await _until(tester, () => effect(tester).draws == 1);
    final kept = effect(tester).coverArt!;
    release.complete();
    await _refreshed(tester, url);
    await stopped(tester, 1, kept: kept);
    expect(tester.takeException(), isNull);
  });

  testWidgets('an unreadable new track clears the previous poster', (
    tester,
  ) async {
    final url = '$base/old-still.png';
    await tester.runAsync(() => CoverCacheManager.instance.putFile(url, green));
    await tester.pumpWidget(app(url));
    await _until(tester, () => effect(tester).draws == 1);
    data = Uint8List.fromList([0, 1, 2]);
    await tester.pumpWidget(app('$base/broken.png'));
    release.complete();
    await _until(tester, () => effect(tester).coverArt == null);
    expect(effect(tester).draws, 1);
    expect(requests, ['/broken.png']);
    await tester.pumpWidget(const SizedBox(), duration: Duration.zero);
    await tester.runAsync(CoverCacheManager.flush);
    expect(tester.takeException(), isNull);
  });

  for (final issue in ['removed', 'corrupt']) {
    testWidgets('a $issue replacement keeps the last good frame', (
      tester,
    ) async {
      final url = '$base/$issue.gif';
      await expire(tester, url);
      await tester.pumpWidget(app(url));
      await _until(tester, () => effect(tester).draws == 1);
      final first = effect(tester).coverArt!;
      await tester.pumpWidget(app(url, visible: false));
      if (issue == 'corrupt') data = Uint8List.fromList([0, 1, 2]);
      release.complete();
      final path = await _refreshed(tester, url);
      if (issue == 'removed') await tester.runAsync(() => File(path).delete());
      await tester.pumpWidget(app(url));
      await _until(tester, () => !effect(tester).hasCoverStream);
      await stopped(tester, 1, kept: first);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('a late refresh leaves the next track alone', (tester) async {
    final url = '$base/leaving.gif';
    await expire(tester, url);
    await tester.pumpWidget(app(url));
    await _until(tester, () => effect(tester).draws == 1);
    final next = '$base/next.gif';
    await tester.runAsync(
      () => CoverCacheManager.instance.putFile(
        next,
        base64Decode(animatedCoverGif),
      ),
    );
    await tester.pumpWidget(app(next));
    await _until(tester, () => effect(tester).draws == 2);
    final kept = effect(tester).coverArt!;
    release.complete();
    await _refreshed(tester, url);
    await stopped(tester, 2, kept: kept);
  });

  testWidgets('a prefetch can finish refreshing before the backdrop mounts', (
    tester,
  ) async {
    final url = '$base/warm.gif';
    await expire(tester, url);
    final provider = coverImageProvider(
      url,
      cacheWidth: PlayerArtwork.miniCacheWidth,
    )!;
    final stream = provider.resolve(ImageConfiguration.empty);
    var loaded = false;
    late ImageStreamListener once;
    once = ImageStreamListener((image, _) {
      image.dispose();
      loaded = true;
      stream.removeListener(once);
    });
    stream.addListener(once);
    await _until(tester, () => loaded);
    release.complete();
    await _refreshed(tester, url);
    await tester.pumpWidget(app(url));
    await _until(tester, () => effect(tester).draws == 2, animate: true);
    expect(await _green(tester, effect(tester).coverArt!.image), 255);
    await stopped(tester, 2);
  });
}
