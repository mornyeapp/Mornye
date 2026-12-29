import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/gestures.dart' show kDoubleTapTimeout;
import 'package:flutter/rendering.dart' show RenderClipRRect;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:mornye/l10n/app_localizations.dart';
import 'package:mornye/services/full_size_cover.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/utils/image_cache_utils.dart'
    show detailHeaderCoverCacheWidth;
import 'package:mornye/widgets/album_detail_header.dart'
    show HeaderCircleButton;
import 'package:mornye/widgets/cached_cover_image.dart' show coverImageProvider;
import 'package:mornye/widgets/cover_viewer.dart';
import 'package:mornye/widgets/top_bar_frost.dart';

import 'support/painted_objects.dart';
import 'support/tooltip_finder.dart';

const _cover = ValueKey('cover');

class _Frames extends ImageStreamCompleter {
  int listeners = 0;

  @override
  void addListener(ImageStreamListener listener) {
    super.addListener(listener);
    listeners++;
  }

  @override
  void removeListener(ImageStreamListener listener) {
    super.removeListener(listener);
    listeners--;
  }

  void show(ImageInfo frame) => setImage(frame);
}

/// A page whose cover opens the viewer, as a collection header's does.
Future<void> _pumpPage(
  WidgetTester tester, {
  required bool mornye,
  String cover = '/no/such/folder/cover.jpg',
  double corner = 0,
}) async {
  SharedPreferences.setMockInitialValues({});
  tester.view.physicalSize = const Size(420, 900);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      child: MaterialApp(
        theme: mornye ? MornyeTheme.build(Brightness.light) : AppTheme.light(),
        locale: const Locale('en'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: Center(
            child: ClipRRect(
              borderRadius: BorderRadius.circular(corner),
              child: CoverViewerTap(
                cover: cover,
                title: 'Album',
                artist: 'Artist',
                child: Container(
                  key: _cover,
                  width: 200,
                  height: 200,
                  color: Colors.teal,
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

Future<void> _open(WidgetTester tester) async {
  await tester.tap(find.byKey(_cover));
  // The page's cover is decoded first, for at most a quarter second.
  await tester.pump(const Duration(milliseconds: 300));
  await tester.pumpAndSettle();
}

AppLocalizations _l10n(WidgetTester tester) =>
    AppLocalizations.of(tester.element(find.byType(Scaffold).first));

void main() {
  testWidgets('a late preview cannot resize the loaded full cover', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final preview = FileImage(File('/viewer-preview.png'));
    const path = '/viewer-full.png';
    final full = ResizeImage(
      FileImage(File(path)),
      width: 4096,
      height: 4096,
      policy: ResizeImagePolicy.fit,
    );
    final cache = PaintingBinding.instance.imageCache;
    final key = await full.obtainKey(ImageConfiguration.empty);
    final small = _Frames();
    final large = _Frames();
    cache.putIfAbsent(preview, () => small);
    cache.putIfAbsent(key, () => large);
    addTearDown(() {
      cache.evict(preview);
      cache.evict(key);
    });
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          theme: AppTheme.light(),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: CoverViewer(
            title: 'Album',
            preview: preview,
            resolve: ({cover, songFile}) async => path,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final picture = find
        .descendant(
          of: find.byType(InteractiveViewer),
          matching: find.byType(Positioned),
        )
        .first;
    large.show(
      ImageInfo(
        image: (await tester.runAsync(() => createTestImage(width: 2)))!,
      ),
    );
    await tester.pumpAndSettle();
    final rect = tester.getRect(picture);
    expect(rect.size.aspectRatio, closeTo(2, 0.001));
    small.show(
      ImageInfo(image: (await tester.runAsync(() => createTestImage()))!),
    );
    await tester.pumpAndSettle();
    expect(tester.getRect(picture), rect);
    // Only the display widgets need subsequent frames.
    expect((small.listeners, large.listeners), (1, 1));
    await tester.pumpWidget(const SizedBox());
    expect((small.listeners, large.listeners), (0, 0));
  });

  for (final mornye in [false, true]) {
    final style = mornye ? 'Mornye' : 'Material';

    testWidgets('$style: a cover opens the viewer with Save and Share', (
      tester,
    ) async {
      await _pumpPage(tester, mornye: mornye);
      final l10n = _l10n(tester);
      await _open(tester);
      expect(find.byType(CoverViewer), findsOneWidget);
      expect(findByTooltip(l10n.coverViewerSave), findsOneWidget);
      expect(findByTooltip(l10n.trackMetadataShare), findsOneWidget);
      expect(find.byType(InteractiveViewer), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('$style: Save says why a missing picture was not saved', (
      tester,
    ) async {
      await _pumpPage(tester, mornye: mornye);
      final l10n = _l10n(tester);
      await _open(tester);
      await tester.tap(findByTooltip(l10n.coverViewerSave));
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(
        find.descendant(
          of: find.byType(CoverViewer),
          matching: find.textContaining('Failed'),
        ),
        findsOneWidget,
      );
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();
    });

    testWidgets('$style: the close button closes the viewer', (tester) async {
      await _pumpPage(tester, mornye: mornye);
      await _open(tester);
      await tester.tap(findByTooltip('Close'));
      await tester.pumpAndSettle();
      expect(find.byType(CoverViewer), findsNothing);
    });

    testWidgets('$style: Escape closes the viewer', (tester) async {
      await _pumpPage(tester, mornye: mornye);
      await _open(tester);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(find.byType(CoverViewer), findsNothing);
    });

    testWidgets('$style: a swipe down closes it on a phone', (tester) async {
      await _pumpPage(tester, mornye: mornye);
      await _open(tester);
      // A short drag springs back.
      await tester.timedDrag(
        find.byType(InteractiveViewer),
        const Offset(0, 60),
        const Duration(milliseconds: 600),
      );
      await tester.pumpAndSettle();
      expect(find.byType(CoverViewer), findsOneWidget);
      await tester.drag(find.byType(InteractiveViewer), const Offset(0, 300));
      await tester.pumpAndSettle();
      expect(find.byType(CoverViewer), findsNothing);
    });

    testWidgets('$style: a computer closes on a click beside the picture', (
      tester,
    ) async {
      debugDesktopPlatformOverride = true;
      addTearDown(() => debugDesktopPlatformOverride = null);
      await _pumpPage(tester, mornye: mornye);
      await _open(tester);
      // On the picture a click does nothing. A click waits out a double
      // click.
      await tester.tapAt(const Offset(210, 450));
      await tester.pump(kDoubleTapTimeout);
      await tester.pumpAndSettle();
      expect(find.byType(CoverViewer), findsOneWidget);
      await tester.tapAt(const Offset(20, 880));
      await tester.pump(kDoubleTapTimeout);
      await tester.pumpAndSettle();
      expect(find.byType(CoverViewer), findsNothing);
    });

    testWidgets('$style: a double tap zooms in and back out', (tester) async {
      await _pumpPage(tester, mornye: mornye);
      await _open(tester);
      final viewer = find.byType(InteractiveViewer);
      double scale() => tester
          .widget<InteractiveViewer>(viewer)
          .transformationController!
          .value
          .getMaxScaleOnAxis();
      Future<void> doubleTap() async {
        await tester.tapAt(const Offset(210, 450));
        await tester.pump(const Duration(milliseconds: 50));
        await tester.tapAt(const Offset(210, 450));
        await tester.pumpAndSettle();
      }

      await doubleTap();
      expect(scale(), closeTo(2.5, 0.01));
      // Zoomed, a drag pans instead of closing.
      await tester.drag(viewer, const Offset(0, 300));
      await tester.pumpAndSettle();
      expect(find.byType(CoverViewer), findsOneWidget);
      await doubleTap();
      expect(scale(), closeTo(1, 0.01));
    });

    testWidgets('$style: the bar frosts only over a zoomed picture', (
      tester,
    ) async {
      await _pumpPage(tester, mornye: mornye);
      await _open(tester);
      final viewer = find.byType(CoverViewer);
      // No gradient scrim: the bar's frost, as over a page.
      expect(
        find.descendant(
          of: viewer,
          matching: find.byWidgetPredicate(
            (widget) =>
                widget is DecoratedBox &&
                widget.decoration is BoxDecoration &&
                (widget.decoration as BoxDecoration).gradient != null,
          ),
        ),
        findsNothing,
      );
      double frost() => tester
          .widget<AnimatedOpacity>(
            find
                .ancestor(
                  of: find.byType(TopBarFrost),
                  matching: find.byType(AnimatedOpacity),
                )
                .first,
          )
          .opacity;
      expect(frost(), 0);
      await tester.tapAt(const Offset(210, 450));
      await tester.pump(const Duration(milliseconds: 50));
      await tester.tapAt(const Offset(210, 450));
      await tester.pumpAndSettle();
      expect(frost(), 1);
    });
  }

  testWidgets('a pending preview stays behind when leaving its page', (
    tester,
  ) async {
    await _pumpPage(tester, mornye: false);
    final navigator = Navigator.of(tester.element(find.byKey(_cover)));
    await tester.tap(find.byKey(_cover));
    expect(find.byType(CoverViewer), findsNothing);
    navigator.push(
      MaterialPageRoute<void>(
        builder: (_) => const Scaffold(body: Text('Next page')),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pumpAndSettle();
    expect(find.byType(CoverViewer), findsNothing);
    expect(find.text('Next page'), findsOneWidget);
  });

  testWidgets('the full cover moves without rebuilding its toolbar', (
    tester,
  ) async {
    await _pumpPage(tester, mornye: false);
    await tester.tap(find.byKey(_cover));
    await tester.pump(const Duration(milliseconds: 300));
    Future<void> checkFlight() async {
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 16));
      final viewer = find.byType(InteractiveViewer);
      final before = tester.getRect(viewer);
      final picture = tester.renderObject(
        find.descendant(of: viewer, matching: find.byType(Image)).first,
      );
      final painted = await paintedObjects(() async {
        final built = await builtWidgets(() async {
          for (var i = 0; i < 5; i++) {
            await tester.pump(const Duration(milliseconds: 16));
          }
        });
        expect(built.where((type) => type == HeaderCircleButton).length, 0);
      });
      expect(tester.getRect(viewer), isNot(before));
      expect(painted, isNotEmpty);
      expect(painted.where((object) => object == picture).length, 0);
    }

    await checkFlight();
    await tester.pumpAndSettle();
    await tester.tap(findByTooltip('Close'));
    await checkFlight();
    await tester.pumpAndSettle();
    expect(find.byType(CoverViewer), findsNothing);
  });

  testWidgets('the cover leaves its place with its own corners, unstretched', (
    tester,
  ) async {
    final folder = Directory.systemTemp.createTempSync('cover_flight_');
    addTearDown(() => folder.deleteSync(recursive: true));
    final file = File('${folder.path}/cover.png');
    // Wider than the square its page crops it to.
    await tester.runAsync(() async {
      final recorder = ui.PictureRecorder();
      Canvas(recorder).drawColor(Colors.teal, BlendMode.src);
      final image = await recorder.endRecording().toImage(80, 40);
      final data = await image.toByteData(format: ui.ImageByteFormat.png);
      image.dispose();
      file.writeAsBytesSync(data!.buffer.asUint8List());
    });
    await _pumpPage(tester, mornye: false, cover: file.path, corner: 28);
    final page = tester.element(find.byKey(_cover));
    await tester.runAsync(
      () => precacheImage(
        coverImageProvider(
          file.path,
          cacheWidth: detailHeaderCoverCacheWidth(page),
        )!,
        page,
      ),
    );
    double shown() => tester
        .widget<Opacity>(
          find.ancestor(
            of: find.byKey(_cover, skipOffstage: false),
            matching: find.byType(Opacity, skipOffstage: false),
          ),
        )
        .opacity;
    await tester.tap(find.byKey(_cover));
    for (
      var i = 0;
      i < 40 && find.byType(CoverViewer).evaluate().isEmpty;
      i++
    ) {
      await tester.pump(const Duration(milliseconds: 16));
    }
    expect(shown(), 0);
    final viewer = find.byType(InteractiveViewer);
    final clip = tester.renderObject<RenderClipRRect>(
      find.descendant(of: viewer, matching: find.byType(ClipRRect)).first,
    );
    final cut = clip.clipper!.getClip(clip.size);
    final place = clip.getTransformTo(null);
    expect(place.entry(0, 0), moreOrLessEquals(place.entry(1, 1)));
    expect(cut.tlRadiusX * place.entry(0, 0), moreOrLessEquals(28, epsilon: 1));
    expect(
      MatrixUtils.transformRect(place, cut.outerRect),
      rectMoreOrLessEquals(
        tester.getRect(find.byKey(_cover, skipOffstage: false)),
        epsilon: 8,
      ),
    );
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.byType(CoverViewer), findsNothing);
    expect(shown(), 1);
  });

  for (final reduced in [false, true]) {
    testWidgets(
      reduced
          ? 'reduced motion fades the viewer in without a flight'
          : 'the picture flies out of the tapped cover',
      (tester) async {
        await _pumpPage(tester, mornye: false);
        if (reduced) {
          tester.platformDispatcher.accessibilityFeaturesTestValue =
              const FakeAccessibilityFeatures(disableAnimations: true);
          addTearDown(
            tester.platformDispatcher.clearAccessibilityFeaturesTestValue,
          );
          await tester.pump();
        }
        await tester.tap(find.byKey(_cover));
        await tester.pump(const Duration(milliseconds: 300));
        for (var frame = 0; frame < 4; frame++) {
          await tester.pump(const Duration(milliseconds: 16));
        }
        final flight = tester.widget<Transform>(
          find.ancestor(
            of: find.byType(InteractiveViewer),
            matching: find.byWidgetPredicate(
              (widget) =>
                  widget is Transform && widget.child is GestureDetector,
            ),
          ),
        );
        expect(flight.transform.isIdentity(), reduced);
        await tester.pumpAndSettle();
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pumpAndSettle();
        expect(find.byType(CoverViewer), findsNothing);
      },
    );
  }

  group('resolveFullSizeCover', () {
    late Directory album;

    setUp(() {
      album = Directory.systemTemp.createTempSync('cover_viewer_');
    });
    tearDown(() => album.deleteSync(recursive: true));

    test('a web cover asks for its largest known size', () async {
      expect(
        await resolveFullSizeCover(
          cover: 'https://i.scdn.co/image/ab67616d00001e02abcdef',
        ),
        'https://i.scdn.co/image/ab67616d0000b273abcdef',
      );
      expect(
        await resolveFullSizeCover(cover: 'https://example.com/a.jpg'),
        'https://example.com/a.jpg',
      );
    });

    test('the picture inside a song wins over the page cover', () async {
      final song = File('${album.path}/01.flac')..writeAsStringSync('x');
      expect(
        await resolveFullSizeCover(
          cover: 'https://example.com/a.jpg',
          songFile: song.path,
          readEmbedded: (_) async => '/cache/embedded.jpg',
        ),
        '/cache/embedded.jpg',
      );
    });

    test('a song without a picture takes the folder image', () async {
      final disc = Directory('${album.path}/CD 2')..createSync();
      final song = File('${disc.path}/01.flac')..writeAsStringSync('x');
      File('${album.path}/back.jpg').writeAsStringSync('x');
      File('${album.path}/Folder.PNG').writeAsStringSync('x');
      File('${album.path}/cover.webp').writeAsStringSync('x');
      File('${album.path}/._cover.jpg').writeAsStringSync('x');
      expect(
        await resolveFullSizeCover(
          cover: '/thumbnails/small.jpg',
          songFile: song.path,
          readEmbedded: (_) async => null,
        ),
        '${album.path}/cover.webp',
      );
    });

    test('without a picture anywhere the page cover stays', () async {
      final song = File('${album.path}/01.flac')..writeAsStringSync('x');
      expect(
        await resolveFullSizeCover(
          cover: '/thumbnails/small.jpg',
          songFile: song.path,
          readEmbedded: (_) async => null,
        ),
        '/thumbnails/small.jpg',
      );
    });
  });
}
