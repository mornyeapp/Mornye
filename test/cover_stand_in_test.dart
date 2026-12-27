import 'dart:async';
import 'dart:convert';
import 'dart:ui' as ui;

import 'package:cupertino_ui/cupertino_ui.dart' show CupertinoIcons;
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/app_localizations.dart';
import 'package:mornye/models/track.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/providers/track_provider.dart';
import 'package:mornye/screens/artist_screen.dart';
import 'package:mornye/screens/extension_collection_screens.dart';
import 'package:mornye/screens/playlist_screen.dart';
import 'package:mornye/services/platform_bridge.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/theme/cover_palette.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/cover_art_utils.dart';
import 'package:mornye/widgets/animation_utils.dart' show SkeletonBox;
import 'package:mornye/widgets/artist_featured_album_card.dart';
import 'package:mornye/widgets/cached_cover_image.dart';
import 'package:mornye/widgets/cover_stand_in.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/fixed_settings.dart';

const _card = 'https://images.example.test/stand-in/card.jpg';
const _large = 'https://images.example.test/stand-in/large.jpg';

Future<ui.Image> _solid() async {
  final recorder = ui.PictureRecorder();
  Canvas(recorder).drawColor(const Color(0xffff0000), BlendMode.src);
  final picture = recorder.endRecording();
  final image = await picture.toImage(16, 16);
  picture.dispose();
  return image;
}

Future<void> _seed(ImageProvider<Object> provider, ui.Image? image) async {
  PaintingBinding.instance.imageCache.putIfAbsent(
    await provider.obtainKey(ImageConfiguration.empty),
    () => OneFrameImageStreamCompleter(
      image == null
          ? Completer<ImageInfo>().future
          : SynchronousFuture(ImageInfo(image: image.clone())),
    ),
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late ui.Image shown;

  setUpAll(() async {
    shown = await _solid();
    for (final url in [_card, _large]) {
      await _seed(
        ResizeImage(
          coverImageProvider(url)!,
          width: 112,
          height: 112,
          policy: ResizeImagePolicy.fit,
        ),
        shown,
      );
      await CoverPalette.resolve(url, Brightness.light);
    }
  });
  tearDownAll(() => shown.dispose());
  tearDown(() {
    PaintingBinding.instance.imageCache
      ..clear()
      ..clearLiveImages();
  });

  test('the width of a cover is known only while its picture is', () async {
    expect(shownCoverWidth(_card), isNull);
    coverCacheKey(_card, width: 120);
    expect(shownCoverWidth(_card), isNull);
    await _seed(coverImageProvider(_card, cacheWidth: 120)!, shown);
    expect(shownCoverWidth(_card), 120);
    await _seed(coverImageProvider(_card, cacheWidth: 640)!, null);
    expect(shownCoverWidth(_card), 120, reason: 'the large one is on its way');
    await _seed(coverImageProvider(_card, cacheWidth: 264)!, shown);
    expect(shownCoverWidth(_card), 264);
    PaintingBinding.instance.imageCache.clear();
    expect(shownCoverWidth(_card), isNull);
  });

  testWidgets('the latest release shows its cover or a plain square, and its '
      'glyph only without a cover', (tester) async {
    Future<void> pump(String? cover) => tester.pumpWidget(
      MaterialApp(
        theme: MornyeTheme.build(Brightness.dark),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: ArtistFeaturedAlbumCard(
            key: ValueKey(cover),
            album: ArtistAlbum(
              id: 'one',
              name: 'An Album',
              releaseDate: '2025-01-02',
              totalTracks: 8,
              coverUrl: cover,
              albumType: 'album',
              artists: 'Example Artist',
            ),
            onTap: () {},
            onDownload: () {},
          ),
        ),
      ),
    );
    final glyph = find.byIcon(CupertinoIcons.square_stack);
    await pump(_large);
    expect(glyph, findsNothing);
    await _seed(coverImageProvider(_card, cacheWidth: 132)!, shown);
    await pump(_card);
    expect(glyph, findsNothing);
    expect(
      find.byWidgetPredicate(
        (w) => w is RawImage && (w.image?.isCloneOf(shown) ?? false),
      ),
      findsOneWidget,
    );
    await pump(null);
    expect(glyph, findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('the grid of an artist has the covers of its shelf from the '
      'first frame', (tester) async {
    SharedPreferences.setMockInitialValues({});
    tester.view
      ..devicePixelRatio = 1
      ..physicalSize = const Size(1280, 800);
    addTearDown(tester.view.reset);
    const cover = 'https://images.example.test/stand-in/shelf.jpg';
    await _seed(coverImageProvider(cover, cacheWidth: 132)!, shown);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [settingsProvider.overrideWith(FixedSettingsNotifier.new)],
        child: MaterialApp(
          theme: AppTheme.light(),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: ArtistScreen(
            extensionId: 'example-metadata',
            artistId: 'example-artist',
            artistName: 'Example Artist',
            topTracks: [
              Track.fromBackendMap(const {
                'id': 'one',
                'name': 'A Song',
                'artists': 'Example Artist',
              }),
            ],
            albums: [
              for (var i = 0; i < 6; i++)
                ArtistAlbum(
                  id: '$i',
                  name: 'Album $i',
                  releaseDate: '20${10 + i}-01-02',
                  totalTracks: 8,
                  coverUrl: cover,
                  albumType: 'album',
                  artists: 'Example Artist',
                ),
            ],
          ),
        ),
      ),
    );
    await tester.pump(const Duration(seconds: 1));
    await tester.tap(find.text('Albums'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 16));
    expect(
      find.descendant(
        of: find.byType(SliverGrid),
        matching: find.byWidgetPredicate(
          (w) => w is RawImage && (w.image?.isCloneOf(shown) ?? false),
        ),
      ),
      findsWidgets,
    );
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 6));
  });

  for (final mornye in [false, true]) {
    for (final artist in [false, true]) {
      testWidgets('${artist ? 'an artist' : 'a playlist'} page has the picture '
          'of its card from the first frame (Mornye: $mornye)', (tester) async {
        SharedPreferences.setMockInitialValues({});
        tester.view
          ..devicePixelRatio = 1
          ..physicalSize = const Size(390, 920);
        addTearDown(tester.view.reset);
        const backend = MethodChannel('com.zarz.mornye/backend');
        final messenger = tester.binding.defaultBinaryMessenger;
        final metadata = Completer<String>();
        messenger.setMockMethodCallHandler(
          backend,
          (call) async =>
              call.method == 'getProviderMetadata' ? metadata.future : null,
        );
        addTearDown(() async {
          await PlatformBridge.clearTrackCache();
          messenger.setMockMethodCallHandler(backend, null);
        });
        // The card's copy; every larger one never arrives.
        await _seed(coverImageProvider(_card, cacheWidth: 132)!, shown);
        for (final url in [_card, _large]) {
          for (final width in [390, 800]) {
            await _seed(coverImageProvider(url, cacheWidth: width)!, null);
          }
        }

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              settingsProvider.overrideWith(FixedSettingsNotifier.new),
            ],
            child: MaterialApp(
              theme: mornye
                  ? MornyeTheme.build(Brightness.light)
                  : AppTheme.light(),
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              home: artist
                  ? const ExtensionArtistScreen(
                      extensionId: 'example-metadata',
                      artistId: 'example-artist',
                      artistName: 'Example Artist',
                      coverUrl: _card,
                    )
                  : const ExtensionPlaylistScreen(
                      extensionId: 'example-metadata',
                      playlistId: 'example-list',
                      playlistName: 'Example List',
                      coverUrl: _card,
                    ),
            ),
          ),
        );
        final picture = find.byWidgetPredicate(
          (w) => w is RawImage && (w.image?.isCloneOf(shown) ?? false),
        );
        final title = find.text(artist ? 'Example Artist' : 'Example List');
        expect(picture, findsWidgets);
        expect(title, findsWidgets);
        // The header's title, not the toolbar's small one.
        Rect nameArea() => title
            .evaluate()
            .map((e) => tester.getRect(find.byElementPredicate((x) => x == e)))
            .reduce((a, b) => a.height > b.height ? a : b);
        final area = tester.getRect(picture.last);
        final name = nameArea();
        expect(area.width, greaterThan(200));

        metadata.complete(
          jsonEncode({
            'artist_info': {'images': _large, 'listeners': 1200},
            'albums': [
              {'id': 'one', 'name': 'An Album', 'album_type': 'album'},
            ],
            'top_tracks': [
              {'id': 'one', 'name': 'A Song', 'artists': 'Example Artist'},
            ],
            'track_list': [
              {'id': 'one', 'name': 'A Song', 'artists': 'Example Artist'},
            ],
          }),
        );
        await tester.pump();
        await tester.pump();
        expect(
          find.byType(artist ? ArtistScreen : PlaylistScreen),
          findsOneWidget,
        );
        await tester.pump(const Duration(seconds: 1));
        expect(tester.getRect(picture.last), area);
        expect(nameArea(), name);

        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(const Duration(seconds: 6));
        expect(tester.takeException(), isNull);
      });
    }

    for (final album in [false, true]) {
      testWidgets('${album ? 'an album' : 'a playlist'} that fails dissolves '
          'over its loading page, and back (Mornye: $mornye)', (tester) async {
        SharedPreferences.setMockInitialValues({});
        const backend = MethodChannel('com.zarz.mornye/backend');
        final messenger = tester.binding.defaultBinaryMessenger;
        var answer = Completer<String>();
        messenger.setMockMethodCallHandler(
          backend,
          (call) async =>
              call.method == 'getProviderMetadata' ? answer.future : null,
        );
        addTearDown(() async {
          await PlatformBridge.clearTrackCache();
          messenger.setMockMethodCallHandler(backend, null);
        });
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              settingsProvider.overrideWith(FixedSettingsNotifier.new),
            ],
            child: MaterialApp(
              theme: mornye
                  ? MornyeTheme.build(Brightness.light)
                  : AppTheme.light(),
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              home: album
                  ? const ExtensionAlbumScreen(
                      extensionId: 'example-metadata',
                      albumId: 'failing',
                      albumName: 'Example Album',
                    )
                  : const ExtensionPlaylistScreen(
                      extensionId: 'example-metadata',
                      playlistId: 'failing',
                      playlistName: 'Example List',
                    ),
            ),
          ),
        );
        Future<void> dissolve() async {
          for (var frame = 0; frame < 60; frame++) {
            await tester.pump(const Duration(milliseconds: 16));
          }
        }

        final bones = find.byType(SkeletonBox);
        expect(bones, findsWidgets);
        answer.completeError(PlatformException(code: 'example'));
        answer = Completer<String>();
        await tester.pump();
        await tester.pump();
        expect(find.text('Retry'), findsOneWidget);
        expect(bones, findsWidgets);
        await dissolve();
        expect(bones, findsNothing);
        await tester.tap(find.text('Retry'));
        await tester.pump();
        expect(find.text('Retry'), findsOneWidget);
        expect(bones, findsWidgets);
        await dissolve();
        expect(find.text('Retry'), findsNothing);
        await tester.pumpWidget(const SizedBox.shrink());
      });
    }
  }
}
