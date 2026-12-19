import 'dart:async';
import 'dart:convert';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/app_localizations.dart';
import 'package:mornye/providers/download_queue_provider.dart';
import 'package:mornye/providers/library_collections_provider.dart';
import 'package:mornye/providers/music_player_provider.dart';
import 'package:mornye/providers/recent_access_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/screens/album_screen.dart';
import 'package:mornye/screens/extension_collection_screens.dart';
import 'package:mornye/services/platform_bridge.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/theme/cover_palette.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/widgets/animation_utils.dart' show SkeletonCrossfade;
import 'package:mornye/widgets/cached_cover_image.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/fixed_settings.dart';

const _card = 'https://images.example.test/card.jpg';
const _detail = 'https://images.example.test/album.jpg';
const _missing = 'https://images.example.test/missing.jpg';
const _page = ValueKey('album-page');

class _Recent extends RecentAccessNotifier {
  @override
  RecentAccessState build() => const RecentAccessState(isLoaded: true);

  @override
  void recordAlbumAccess({
    required String id,
    required String name,
    String? artistName,
    String? imageUrl,
    String? providerId,
  }) {}
}

Future<ui.Image> _solid(Color color) async {
  final recorder = ui.PictureRecorder();
  Canvas(recorder).drawColor(color, BlendMode.src);
  final picture = recorder.endRecording();
  final image = await picture.toImage(16, 16);
  picture.dispose();
  return image;
}

ImageProvider<Object> _sample(String url) => ResizeImage(
  coverImageProvider(url)!,
  width: 112,
  height: 112,
  policy: ResizeImagePolicy.fit,
);

Future<void> _seed(ImageProvider<Object> provider, ui.Image image) async {
  PaintingBinding.instance.imageCache.putIfAbsent(
    await provider.obtainKey(ImageConfiguration.empty),
    () => OneFrameImageStreamCompleter(
      SynchronousFuture(ImageInfo(image: image.clone())),
    ),
  );
}

// A red card dissolves into a blue cover. Neither color contains green.
// A missing or partially transparent layer reveals the light page behind it.
Future<void> _checkCover(WidgetTester tester, Offset center) async {
  final boundary = tester.renderObject<RenderRepaintBoundary>(
    find.byKey(_page),
  );
  final layer = boundary.debugLayer! as OffsetLayer;
  final pixel = await tester.runAsync(() async {
    final image = await layer.toImage(center & const Size.square(1));
    final data = await image.toByteData();
    image.dispose();
    return data!.buffer.asUint8List();
  });
  expect(pixel![1], lessThanOrEqualTo(1));
  expect(pixel[0] + pixel[2], greaterThanOrEqualTo(253));
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late ui.Image thumbnail;
  late ui.Image full;

  setUpAll(() async {
    thumbnail = await _solid(const Color(0xffff0000));
    full = await _solid(const Color(0xff0000ff));
    // Resolve the opening and replacement tints without network or disk IO.
    for (final (url, image) in [(_card, thumbnail), (_detail, full)]) {
      await _seed(_sample(url), image);
      expect(await CoverPalette.resolve(url, Brightness.light), isNotNull);
    }
  });
  tearDownAll(() {
    thumbnail.dispose();
    full.dispose();
  });

  for (final mornye in [false, true]) {
    for (final (target, fails, outcome) in [
      (_detail, false, 'a different URL loads'),
      (_missing, true, 'a different URL fails'),
      (_card, false, 'a larger decode of the same URL loads'),
      (_card, true, 'a larger decode of the same URL fails'),
      ('/example/cover.jpg', false, 'a file loads'),
    ]) {
      testWidgets('the album keeps its card picture when $outcome '
          '(Mornye: $mornye)', (tester) async {
        SharedPreferences.setMockInitialValues({});
        final dense = target == _card;
        final missingTitle = dense && !fails;
        final thumbWidth = dense ? 264 : 132;
        tester.view.devicePixelRatio = dense ? 2 : 1;
        tester.view.physicalSize = dense
            ? const Size(780, 1840)
            : const Size(390, 920);
        addTearDown(tester.view.reset);
        const backend = MethodChannel('com.zarz.mornye/backend');
        final messenger = tester.binding.defaultBinaryMessenger;
        final metadata = Completer<String>();
        messenger.setMockMethodCallHandler(
          backend,
          (call) async =>
              call.method == 'getProviderMetadata' ? metadata.future : null,
        );
        final cache = PaintingBinding.instance.imageCache;
        addTearDown(() async {
          await PlatformBridge.clearTrackCache();
          messenger.setMockMethodCallHandler(backend, null);
          cache.clear();
          cache.clearLiveImages();
        });
        await _seed(
          coverImageProvider(_card, cacheWidth: thumbWidth)!,
          thumbnail,
        );
        final pending = Completer<ui.Image>();
        // Material also decodes a smaller copy for its blurred backdrop.
        for (final provider in [
          coverImageProvider(target, cacheWidth: dense ? 780 : 390)!,
          if (!mornye)
            coverImageProvider(target, cacheWidth: dense ? 273 : 192)!,
          if (target == _missing) _sample(target),
        ]) {
          cache.putIfAbsent(
            await provider.obtainKey(ImageConfiguration.empty),
            () => OneFrameImageStreamCompleter(
              pending.future.then((image) => ImageInfo(image: image.clone())),
            ),
          );
        }
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              settingsProvider.overrideWith(FixedSettingsNotifier.new),
              recentAccessProvider.overrideWith(_Recent.new),
              libraryCollectionsProvider.overrideWithBuild(
                (_, _) => LibraryCollectionsState(isLoaded: true),
              ),
              currentMediaItemProvider.overrideWithBuild(
                (_, _) => Stream.value(null),
              ),
              downloadQueueLookupProvider.overrideWithValue(
                const DownloadQueueLookup.empty(),
              ),
              downloadHistoryVisibleBatchExistsProvider.overrideWith(
                (_, _) => const <String>{},
              ),
            ],
            child: MaterialApp(
              theme: mornye
                  ? MornyeTheme.build(Brightness.light)
                  : AppTheme.light(),
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              home: RepaintBoundary(
                key: _page,
                child: ExtensionAlbumScreen(
                  extensionId: 'example-metadata',
                  albumId: 'record-$mornye',
                  albumName: missingTitle ? '' : 'Example Album',
                  coverUrl: _card,
                  previewCacheWidth: thumbWidth,
                ),
              ),
            ),
          ),
        );
        Finder picture(ui.Image source) => find.byWidgetPredicate(
          (w) => w is RawImage && (w.image?.isCloneOf(source) ?? false),
        );
        final preview = picture(thumbnail);
        expect(preview, findsWidgets);
        Color surface(Finder image) =>
            HeaderPalette.of(tester.element(image.last)).surface;
        final previewSurface = surface(preview);
        expect(previewSurface.r, greaterThan(previewSurface.b));
        final titleBone = find.byKey(
          const ValueKey('collection-title-skeleton'),
        );
        expect(titleBone, missingTitle ? findsOneWidget : findsNothing);
        if (!missingTitle) expect(find.text('Example Album'), findsWidgets);
        final area = tester.getRect(preview.last);
        expect(area.width, greaterThan(132));
        await _checkCover(tester, area.center);
        await tester.pump(const Duration(milliseconds: 250));
        expect(preview, findsWidgets);
        metadata.complete(
          jsonEncode({
            'album_info': {'cover_url': target, 'name': 'Example Album'},
            'track_list': [
              {'id': 'one', 'name': 'A Song', 'artists': 'Example Artist'},
            ],
          }),
        );
        await tester.pump();
        await tester.pump();
        expect(find.byType(AlbumScreen), findsOneWidget);
        // A Material phone dissolves the album over the loading page, whose
        // cover sits in the same place; Mornye switches at once.
        expect(
          find.byType(SkeletonCrossfade),
          mornye ? findsNothing : findsOneWidget,
        );
        expect(preview, findsWidgets);
        expect(tester.getRect(preview.last), area);
        await _checkCover(tester, area.center);
        if (!mornye) {
          for (var frame = 0; frame < 20; frame++) {
            await tester.pump(const Duration(milliseconds: 16));
            await _checkCover(tester, area.center);
          }
        }
        expect(titleBone, findsNothing);
        expect(find.text('Example Album'), findsWidgets);
        expect(preview, findsWidgets);
        expect(tester.getRect(preview.last), area);
        if (fails) expect(surface(preview), previewSurface);
        await _checkCover(tester, area.center);
        await tester.pump(const Duration(seconds: 1));
        expect(preview, findsWidgets);
        expect(picture(full), findsNothing);
        if (fails) {
          pending.completeError(StateError('No large image'));
        } else {
          pending.complete(full);
        }
        await tester.pump();
        await tester.pump();
        for (var frame = 0; frame < 24; frame++) {
          await _checkCover(tester, area.center);
          await tester.pump(const Duration(milliseconds: 16));
        }
        await tester.pump(const Duration(milliseconds: 600));
        expect(preview, fails ? findsWidgets : findsNothing);
        final visible = picture(fails ? thumbnail : full);
        expect(tester.getRect(visible.last), area);
        if (fails) expect(surface(visible), previewSurface);
        if (target == _detail) {
          final updated = surface(visible);
          expect(updated.b, greaterThan(updated.r));
        }
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(const Duration(seconds: 6));
        expect(tester.takeException(), isNull);
      });
    }
  }
}
