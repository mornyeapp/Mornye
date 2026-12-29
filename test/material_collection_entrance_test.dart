import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/app_localizations.dart';
import 'package:mornye/theme/app_motion.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/theme/page_transitions.dart';
import 'package:mornye/utils/android_tv.dart';
import 'package:mornye/utils/image_cache_utils.dart';
import 'package:mornye/widgets/album_detail_header.dart';
import 'package:mornye/widgets/cached_cover_image.dart';

final _navigator = GlobalKey<NavigatorState>();

/// A cover in a file, decoded for real: only `runAsync` lets it arrive.
Future<String> _writeCover(Directory dir, String name) async {
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder);
  canvas.drawRect(
    const Rect.fromLTWH(0, 0, 600, 600),
    Paint()..color = const Color(0xFF2B4C8C),
  );
  canvas.drawCircle(
    const Offset(220, 380),
    160,
    Paint()..color = const Color(0xFFE8A060),
  );
  final image = await recorder.endRecording().toImage(600, 600);
  final png = await image.toByteData(format: ui.ImageByteFormat.png);
  image.dispose();
  final file = File('${dir.path}/$name.png');
  await file.writeAsBytes(png!.buffer.asUint8List());
  return file.path;
}

Widget _page(String cover) => Scaffold(
  body: CustomScrollView(
    slivers: [
      Builder(
        builder: (context) => AlbumDetailHeader(
          title: 'Evening Album',
          expandedHeight: 520,
          showTitleInAppBar: false,
          paletteSource: cover,
          background: LocalOrNetworkCoverImage(
            url: cover,
            localCacheWidth: metadataBackdropCacheExtent(context),
            placeholder: (_) => const SizedBox.shrink(),
          ),
          coverBuilder: (context, size) => Image.file(
            File(cover),
            width: size,
            height: size,
            cacheWidth: detailHeaderCoverCacheWidth(context),
            gaplessPlayback: true,
          ),
        ),
      ),
      const SliverToBoxAdapter(child: SizedBox(height: 900)),
    ],
  ),
);

Future<SteadyPageRoute<void>> _push(
  WidgetTester tester,
  Size size,
  String cover,
) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      child: MaterialApp(
        navigatorKey: _navigator,
        theme: AppTheme.dark(),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: const Scaffold(body: Text('Library')),
      ),
    ),
  );
  final route = SteadyPageRoute<void>(builder: (_) => _page(cover));
  unawaited(_navigator.currentState!.push(route));
  await tester.pump();
  return route;
}

Future<void> _frames(WidgetTester tester, int count) async {
  for (var i = 0; i < count; i++) {
    await tester.pump(const Duration(milliseconds: 16));
  }
}

/// Hands file reads and decodes their real time, without a frame.
Future<void> _decode(WidgetTester tester) async {
  for (var i = 0; i < 30; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 10)),
    );
    await tester.binding.delayed(Duration.zero);
  }
}

Future<void> _finish(WidgetTester tester) async {
  await tester.pumpAndSettle();
  // The palette's read keeps a timeout timer.
  await tester.pump(const Duration(seconds: 6));
  imageCache.clear();
}

void main() {
  late Directory dir;
  setUpAll(() => dir = Directory.systemTemp.createTempSync('entrance'));
  tearDownAll(() => dir.deleteSync(recursive: true));
  setUp(() => MotionPace.speed = 1);

  testWidgets('a Material phone collection page comes in with its cover, '
      'backdrop and colours', (tester) async {
    final cover = (await tester.runAsync(() => _writeCover(dir, 'phone')))!;
    final route = await _push(tester, const Size(412, 915), cover);

    // Nothing is decoded yet: the page stays at its start, unseen.
    await _frames(tester, 1);
    expect(route.animation!.value, 0);

    await _decode(tester);
    await _frames(tester, 2);
    expect(route.animation!.value, greaterThan(0));
    expect(route.animation!.value, lessThan(0.5));
    final images = tester.widgetList<RawImage>(find.byType(RawImage));
    expect(images, hasLength(2), reason: 'the cover and its backdrop');
    for (final image in images) {
      expect(image.image, isNotNull);
    }
    await _finish(tester);
  });

  testWidgets('a cover that takes longer does not hold the page', (
    tester,
  ) async {
    final cover = (await tester.runAsync(() => _writeCover(dir, 'slow')))!;
    final route = await _push(tester, const Size(412, 915), cover);
    // Two frames of head start, then the entrance.
    await _frames(tester, 5);
    expect(route.animation!.value, greaterThan(0));
    await _finish(tester);
  });

  testWidgets('a Material tablet page waits for its header as a phone does', (
    tester,
  ) async {
    final cover = (await tester.runAsync(() => _writeCover(dir, 'tablet')))!;
    final route = await _push(tester, const Size(1280, 800), cover);
    await _frames(tester, 1);
    expect(route.animation!.value, 0);
    await _decode(tester);
    await _frames(tester, 2);
    expect(route.animation!.value, greaterThan(0));
    await _finish(tester);
  });

  testWidgets('a TV page comes in at once', (tester) async {
    debugAndroidTvOverride = true;
    addTearDown(() => debugAndroidTvOverride = null);
    final cover = (await tester.runAsync(() => _writeCover(dir, 'tv')))!;
    final route = await _push(tester, const Size(960, 540), cover);
    await _frames(tester, 2);
    expect(route.animation!.value, greaterThan(0));
    await _finish(tester);
  });
}
