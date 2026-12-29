import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/theme/app_motion.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/utils/image_cache_utils.dart';
import 'package:mornye/widgets/cached_cover_image.dart';
import 'package:flutter_test/flutter_test.dart';

class _PendingImage extends OneFrameImageStreamCompleter {
  _PendingImage(super.image);

  int starts = 0;

  @override
  void addListener(ImageStreamListener listener) {
    starts++;
    super.addListener(listener);
  }
}

class _LocalFrames extends ImageStreamCompleter {
  int listeners = 0;
  int starts = 0;

  @override
  void addListener(ImageStreamListener listener) {
    starts++;
    listeners++;
    super.addListener(listener);
  }

  @override
  void removeListener(ImageStreamListener listener) {
    listeners--;
    super.removeListener(listener);
  }

  void frame(int width) {
    final recorder = ui.PictureRecorder();
    Canvas(recorder).drawColor(Colors.teal, BlendMode.src);
    final picture = recorder.endRecording();
    setImage(ImageInfo(image: picture.toImageSync(width, width)));
    picture.dispose();
  }

  void fail() => reportError(exception: StateError('unavailable cover'));
}

Future<_LocalFrames> _seedFile(String path, {int width = 64}) async {
  final provider = coverImageProvider(path, cacheWidth: width)!;
  final key = await provider.obtainKey(ImageConfiguration.empty);
  final cache = PaintingBinding.instance.imageCache;
  final frames = _LocalFrames();
  cache.putIfAbsent(key, () => frames);
  addTearDown(() => cache.evict(key));
  return frames;
}

Widget _openingAlbum(List<String> paths, VoidCallback onDecoded) => MaterialApp(
  home: OpeningCovers(
    child: Builder(
      builder: (context) {
        OpeningCovers.decoded(context)!.then((_) => onDecoded());
        return Column(
          children: [
            for (final path in paths)
              LocalOrNetworkCoverImage(
                url: path,
                localCacheWidth: 64,
                width: 32,
                height: 32,
                placeholder: (_) => const SizedBox.square(dimension: 32),
              ),
          ],
        );
      },
    ),
  ),
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  _desktopDecodeTests();
  for (final hz in [60.0, 120.0]) {
    testWidgets('a pending track cover releases navigation at $hz Hz', (
      tester,
    ) async {
      tester.view.display.refreshRate = hz;
      addTearDown(tester.view.display.resetRefreshRate);
      final frame = SteadyStartTicks.frameForRate(hz);
      await tester.pumpWidget(const MaterialApp(home: Scaffold()));
      final context = tester.element(find.byType(Scaffold));
      const source = 'https://example.invalid/cover.png';
      final provider = coverImageProvider(
        source,
        cacheWidth: detailHeaderCoverCacheWidth(context),
      )!;
      final key = await provider.obtainKey(ImageConfiguration.empty);
      final cache = PaintingBinding.instance.imageCache;
      final pending = Completer<ImageInfo>();
      cache.putIfAbsent(
        key,
        () => OneFrameImageStreamCompleter(pending.future),
      );
      addTearDown(() => cache.evict(key));
      var released = false;
      final warmup = prepareTrackDetailsCover(
        context,
        'network://track',
        fallback: source,
      ).then((_) => released = true);
      await tester.pump(frame);
      expect(released, isFalse);
      await tester.pump(frame);
      final onTime = released;
      // Let the separate colour sample time out on the fake clock.
      await tester.pump(const Duration(seconds: 6));
      await warmup;
      expect(onTime, isTrue);
    });
  }

  testWidgets('only a steady press starts the local album header decode', (
    tester,
  ) async {
    const source = '/album-under-finger.png';
    const center = Offset(50, 50);
    const delay = Duration(milliseconds: 50);
    Widget album(String path, {String? song}) => MaterialApp(
      home: AlbumCoverPress(
        source: path,
        embeddedFile: song,
        child: const ColoredBox(color: Colors.teal),
      ),
    );
    await tester.pumpWidget(album(source));
    final context = tester.element(find.byType(AlbumCoverPress));
    final provider = coverImageProvider(
      source,
      cacheWidth: detailHeaderCoverCacheWidth(context),
    )!;
    final key = await provider.obtainKey(ImageConfiguration.empty);
    final cache = PaintingBinding.instance.imageCache;
    final pending = Completer<ImageInfo>();
    final image = _PendingImage(pending.future);
    cache.putIfAbsent(key, () => image);
    addTearDown(() => cache.evict(key));
    final starts = image.starts;
    final scroll = await tester.startGesture(center);
    await scroll.moveBy(const Offset(0, 48));
    await tester.pump(delay);
    await scroll.up();
    await tester.tapAt(center);
    await tester.pump(delay);
    final cancelled = await tester.startGesture(center);
    await cancelled.cancel();
    await tester.pump(delay);
    final replaced = await tester.startGesture(center);
    await tester.pumpWidget(album('/another.png'));
    await tester.pump(delay);
    await replaced.up();
    await tester.pumpWidget(album(source, song: '/song-one.flac'));
    final recycled = await tester.startGesture(center);
    await tester.pumpWidget(album(source, song: '/song-two.flac'));
    await tester.pump(delay);
    await recycled.up();
    expect(image.starts, starts);
    await tester.pumpWidget(album(source));
    final press = await tester.startGesture(center);
    await tester.pump(delay);
    expect(image.starts, starts + 1);
    await tester.pump(delay);
    await press.up();
    expect(image.starts, starts + 1);
  });

  testWidgets('opening an album waits only once for its shared decode', (
    tester,
  ) async {
    const path = '/opening/shared.png';
    final shared = await _seedFile(path);
    final initial = shared.starts;
    const songs = 12;
    var decoded = false;
    final album = _openingAlbum(List.filled(songs, path), () => decoded = true);
    await tester.pumpWidget(album);
    final added = shared.starts - initial;
    expect(decoded, isFalse);
    shared.frame(64);
    await tester.pump();
    expect(decoded, isTrue);
    expect(added, lessThanOrEqualTo(songs + 1));

    await tester.pumpWidget(const SizedBox());
    decoded = false;
    final warm = shared.starts;
    await tester.pumpWidget(album);
    expect(decoded, isTrue);
    expect(shared.starts - warm, songs);
  });

  testWidgets('opening covers release replaced rows and wait for current art', (
    tester,
  ) async {
    const oldPath = '/opening/old.png';
    const newPath = '/opening/new.png';
    final old = await _seedFile(oldPath);
    final current = await _seedFile(newPath);
    final idle = old.listeners;
    var decoded = false;
    Widget page(List<String> paths) =>
        _openingAlbum(paths, () => decoded = true);
    await tester.pumpWidget(page([oldPath, oldPath]));
    await tester.pumpWidget(page([newPath, oldPath]));
    expect(decoded, isFalse);
    await tester.pumpWidget(page([newPath]));
    expect(decoded, isFalse);
    current.frame(64);
    await tester.pump();
    expect(decoded, isTrue);
    expect(old.listeners, idle);
  });

  testWidgets('a failed opening cover releases its shared wait', (
    tester,
  ) async {
    const path = '/opening/failed.png';
    final file = await _seedFile(path);
    var decoded = false;
    await tester.pumpWidget(_openingAlbum([path, path], () => decoded = true));
    expect(decoded, isFalse);
    file.fail();
    await tester.pump();
    expect(decoded, isTrue);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a settled animated local cover stops building its ground', (
    tester,
  ) async {
    const path = '/covers/moving.gif';
    final stream = await _seedFile(path);
    var builds = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: LocalOrNetworkCoverImage(
          url: path,
          localCacheWidth: 64,
          placeholder: (_) {
            builds++;
            return const SizedBox.expand();
          },
        ),
      ),
    );
    expect(builds, greaterThan(0));
    stream.frame(64);
    await tester.pumpAndSettle();
    final atRest = builds;
    for (var i = 0; i < 8; i++) {
      stream.frame(64 + i);
      await tester.pump(const Duration(milliseconds: 16));
    }
    expect(tester.widget<RawImage>(find.byType(RawImage)).image!.width, 71);
    expect(builds - atRest, 0);
  });

  testWidgets('a first frame arriving as fades resume drops its ground', (
    tester,
  ) async {
    const path = '/covers/resumed.gif';
    final stream = await _seedFile(path);
    var builds = 0;
    Widget cover(Duration fade) => MaterialApp(
      home: LocalOrNetworkCoverImage(
        url: path,
        localCacheWidth: 64,
        fadeInDuration: fade,
        placeholder: (_) {
          builds++;
          return const Text('ground');
        },
      ),
    );
    await tester.pumpWidget(cover(Duration.zero));
    expect(find.text('ground'), findsOneWidget);
    stream.frame(64);
    await tester.pumpWidget(cover(const Duration(milliseconds: 150)));
    await tester.pumpAndSettle();
    expect(find.text('ground'), findsNothing);
    final atRest = builds;
    stream.frame(65);
    await tester.pump();
    expect(tester.widget<RawImage>(find.byType(RawImage)).image!.width, 65);
    expect(builds, atRest);
  });

  for (final fade in [Duration.zero, const Duration(milliseconds: 150)]) {
    testWidgets('resizing a local cover keeps the same file in view ($fade)', (
      tester,
    ) async {
      const path = '/covers/resized.png';
      const other = '/covers/other.png';
      final first = await _seedFile(path);
      final large = await _seedFile(path, width: 128);
      await _seedFile(other, width: 128);
      Widget cover(String url, int width) => MaterialApp(
        home: LocalOrNetworkCoverImage(
          url: url,
          localCacheWidth: width,
          fadeInDuration: fade,
          placeholder: (_) => const Text('ground'),
        ),
      );
      first.frame(64);
      await tester.pumpWidget(cover(path, 64));
      expect(find.text('ground'), findsNothing);
      await tester.pumpWidget(cover(path, 128));
      expect(find.text('ground'), findsNothing);
      expect(tester.widget<RawImage>(find.byType(RawImage)).image!.width, 64);
      large.frame(128);
      await tester.pump();
      expect(find.text('ground'), findsNothing);
      expect(tester.widget<RawImage>(find.byType(RawImage)).image!.width, 128);
      await tester.pumpWidget(cover(other, 128));
      expect(find.text('ground'), findsOneWidget);
    });
  }

  for (final override in [false, true]) {
    testWidgets('local thumbnail fade keeps its size in a row ($override)', (
      tester,
    ) async {
      final directory = await tester.runAsync(() async {
        final directory = await Directory.systemTemp.createTemp('cover-row-');
        await _writeCover(directory, const Size(128, 64));
        return directory;
      });
      try {
        await tester.runAsync(() async {
          await tester.pumpWidget(
            MaterialApp(
              home: Center(
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    LocalOrNetworkCoverImage(
                      url: '${directory!.path}/cover.png',
                      width: 56,
                      height: 56,
                      localCacheWidth: override ? 112 : null,
                      fadeInDuration: const Duration(milliseconds: 180),
                      placeholder: (_) => const SizedBox.square(dimension: 56),
                    ),
                    const Text('Local song'),
                  ],
                ),
              ),
            ),
          );
          expect(tester.takeException(), isNull);
          expect(
            tester.getSize(find.byType(LocalOrNetworkCoverImage)),
            const Size(56, 56),
          );
          final provider = tester.widget<Image>(find.byType(Image)).image;
          await _decodedImageSize(provider);
        });
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(
          tester.getSize(find.byType(LocalOrNetworkCoverImage)),
          const Size(56, 56),
        );
      } finally {
        await tester.pumpWidget(const SizedBox());
        PaintingBinding.instance.imageCache.clear();
        PaintingBinding.instance.imageCache.clearLiveImages();
        await tester.runAsync(() => directory!.delete(recursive: true));
      }
    });
  }

  for (final page in [false, true]) {
    testWidgets('a local cover fades in over its ground (page: $page)', (
      tester,
    ) async {
      final directory = await tester.runAsync(() async {
        final directory = await Directory.systemTemp.createTemp('cover-soft-');
        await _writeCover(directory, const Size(64, 64));
        return directory;
      });
      try {
        final cover = LocalOrNetworkCoverImage(
          url: '${directory!.path}/cover.png',
          width: 56,
          height: 56,
          placeholder: (_) => const Text('ground'),
        );
        await tester.runAsync(() async {
          await tester.pumpWidget(
            MaterialApp(
              home: Center(child: page ? OpeningCovers(child: cover) : cover),
            ),
          );
          // The page draws a plain ground instead of each cover's own.
          expect(find.text('ground'), page ? findsNothing : findsOneWidget);
          await _decodedImageSize(
            tester.widget<Image>(find.byType(Image)).image,
          );
        });
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 30));
        final fade = find.descendant(
          of: find.byType(LocalOrNetworkCoverImage),
          matching: find.byType(FadeTransition),
        );
        expect(
          tester.widget<FadeTransition>(fade.first).opacity.value,
          inExclusiveRange(0, 1),
        );
        await tester.pumpAndSettle();
        expect(fade, findsNothing);
      } finally {
        await tester.pumpWidget(const SizedBox());
        PaintingBinding.instance.imageCache.clear();
        PaintingBinding.instance.imageCache.clearLiveImages();
        await tester.runAsync(() => directory!.delete(recursive: true));
      }
    });
  }

  for (final source in [
    'network cover',
    'network metadata',
    'local metadata',
  ]) {
    testWidgets('$source prewarm reuses the display bitmap', (tester) async {
      final cache = PaintingBinding.instance.imageCache;
      cache.clear();
      cache.clearLiveImages();
      late BuildContext context;
      await tester.pumpWidget(
        MaterialApp(
          home: MediaQuery(
            data: const MediaQueryData(
              size: Size(393, 852),
              devicePixelRatio: 2,
            ),
            child: Builder(
              builder: (value) {
                context = value;
                return const SizedBox();
              },
            ),
          ),
        ),
      );
      final network = source != 'local metadata';
      final metadata = source != 'network cover';
      const url = 'https://example.invalid/metadata-prewarm.png';
      final ImageProvider provider = network
          ? cachedCoverImageProvider(url)
          : FileImage(File('/metadata-prewarm.png'));
      // An upright phone shows the cover across the screen.
      final width = coverCacheWidthForViewport(context);
      final display = ResizeImage(provider, width: width);
      final key = await display.obtainKey(ImageConfiguration.empty);
      final image = await tester.runAsync(() async {
        final recorder = ui.PictureRecorder();
        Canvas(recorder).drawColor(Colors.blue, BlendMode.src);
        final picture = recorder.endRecording();
        final image = await picture.toImage(1, 1);
        picture.dispose();
        return image;
      });
      cache.putIfAbsent(
        key,
        () => OneFrameImageStreamCompleter(
          Future.value(ImageInfo(image: image!)),
        ),
      );
      await tester.pump();
      try {
        await tester.runAsync(() async {
          if (metadata) {
            await precacheMetadataCover(
              context,
              network ? url : '/metadata-prewarm.png',
            );
          } else {
            precacheCoverImage(context, url);
            await Future<void>.delayed(Duration.zero);
          }
        });
        expect(cache.statusForKey(key).live, isTrue);
        // The metadata prewarm also starts the header's palette, which
        // reads its own small sample of the cover; only the display
        // picture must not be decoded again.
        expect(cache.statusForKey(key).pending, isFalse);
        expect(cache.currentSize, 1);
        await tester.pumpWidget(
          MaterialApp(
            home: network
                ? CachedCoverImage(imageUrl: url, memCacheWidth: width)
                : Image.file(File('/metadata-prewarm.png'), cacheWidth: width),
          ),
        );
        expect(tester.widget<RawImage>(find.byType(RawImage)).image, isNotNull);
        expect(cache.currentSize, 1);
        expect(tester.takeException(), isNull);
      } finally {
        await tester.pumpWidget(const SizedBox());
        cache.clear();
        cache.clearLiveImages();
      }
    });
  }

  testWidgets('downloaded metadata warms one decode of the upgraded '
      'cover', (tester) async {
    const stored = 'https://i.scdn.co/image/ab67616d00001e02abcdef';
    const displayed = 'https://i.scdn.co/image/ab67616d0000b273abcdef';
    const home = SizedBox();
    await tester.pumpWidget(const MaterialApp(home: home));
    final context = tester.element(find.byWidget(home));
    final cache = PaintingBinding.instance.imageCache;
    final image = (await tester.runAsync(() => createTestImage()))!;
    addTearDown(() {
      image.dispose();
      cache.clear();
      cache.clearLiveImages();
    });
    final provider = cachedCoverImageProvider(displayed);
    Future<Object> seed(ResizeImage display) async {
      final key = await display.obtainKey(ImageConfiguration.empty);
      cache.putIfAbsent(
        key,
        () => OneFrameImageStreamCompleter(
          SynchronousFuture(ImageInfo(image: image.clone())),
        ),
      );
      return key;
    }

    final cover = await seed(
      ResizeImage(provider, width: detailHeaderCoverCacheWidth(context)),
    );
    final backdrop = await seed(
      ResizeImage(provider, width: metadataBackdropCacheExtent(context)),
    );
    // The palette reads a separate sample of the same URL.
    await seed(
      ResizeImage(
        provider,
        width: 112,
        height: 112,
        policy: ResizeImagePolicy.fit,
      ),
    );
    expect(cache.statusForKey(cover).live, isFalse);
    expect(cache.statusForKey(backdrop).live, isFalse);
    await tester.runAsync(
      () => precacheDownloadedTrackDetailsCover(
        context,
        embeddedCoverPath: null,
        coverUrl: stored,
      ),
    );
    expect(cache.statusForKey(cover).live, isTrue);
    expect(cache.statusForKey(backdrop).live, isFalse);
  });

  testWidgets('the metadata prewarm starts a file cover at the header size', (
    tester,
  ) async {
    final cache = PaintingBinding.instance.imageCache;
    cache.clear();
    cache.clearLiveImages();
    final directory = await tester.runAsync(() async {
      final directory = await Directory.systemTemp.createTemp('cover-head-');
      await _writeCover(directory, const Size(64, 64));
      return directory;
    });
    late BuildContext context;
    await tester.pumpWidget(
      MaterialApp(
        home: MediaQuery(
          data: const MediaQueryData(size: Size(393, 852), devicePixelRatio: 2),
          child: Builder(
            builder: (value) {
              context = value;
              return const SizedBox();
            },
          ),
        ),
      ),
    );
    final path = '${directory!.path}/cover.png';
    try {
      // What the header draws: the file at the viewport's width.
      final header = ResizeImage(
        FileImage(File(path)),
        width: coverCacheWidthForViewport(context),
      );
      final key = await header.obtainKey(ImageConfiguration.empty);
      expect(cache.statusForKey(key).tracked, isFalse);
      await tester.runAsync(() => precacheMetadataCover(context, path));
      expect(cache.statusForKey(key).tracked, isTrue);
      expect(tester.takeException(), isNull);
    } finally {
      await tester.pumpWidget(const SizedBox());
      cache.clear();
      cache.clearLiveImages();
      await tester.runAsync(() => directory.delete(recursive: true));
    }
  });

  testWidgets('a header cover decodes for the size its page shows it at', (
    tester,
  ) async {
    late int width;
    late int across;
    Future<void> show(Size size) => tester.pumpWidget(
      MaterialApp(
        home: MediaQuery(
          data: MediaQueryData(size: size, devicePixelRatio: 2),
          child: Builder(
            builder: (context) {
              width = detailHeaderCoverCacheWidth(context);
              across = coverCacheWidthForViewport(context);
              return const SizedBox();
            },
          ),
        ),
      ),
    );
    // Upright, the cover runs across the phone.
    await show(const Size(393, 852));
    expect(width, 786);
    // On its side the cover is 240 dp at most, and a 16:9 one fills it.
    await show(const Size(852, 393));
    expect(across, 1704);
    expect(width, inInclusiveRange(240 * 2, 240 * 2 * 16 / 9 + 1));
    await tester.pumpWidget(const SizedBox());
  });

  for (final explicit in [false, true]) {
    testWidgets(
      'grid decode follows constraints, explicit override=$explicit',
      (tester) async {
        await tester.pumpWidget(
          MaterialApp(
            home: MediaQuery(
              data: const MediaQueryData(devicePixelRatio: 2),
              child: Center(
                child: SizedBox.square(
                  dimension: 180,
                  child: CachedCoverImage(
                    imageUrl: 'https://example.invalid/cover.png',
                    memCacheWidth: explicit ? 1200 : null,
                    errorWidget: (_, _, _) => const SizedBox(),
                  ),
                ),
              ),
            ),
          ),
        );
        final image = tester.widget<CachedNetworkImage>(
          find.byType(CachedNetworkImage),
        );
        expect(image.memCacheWidth, explicit ? 1200 : 360);
        expect(image.memCacheHeight, isNull);
        expect(image.maxWidthDiskCache, isNull);
        expect(
          tester.getSize(find.byType(CachedCoverImage)),
          const Size(180, 180),
        );
        await tester.pumpWidget(const SizedBox());
      },
    );
  }

  testWidgets('explicit height decode keeps one axis even with square bounds', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Center(
          child: CachedCoverImage(
            imageUrl: 'https://example.invalid/height-cover.png',
            width: 56,
            height: 56,
            memCacheHeight: 128,
          ),
        ),
      ),
    );
    final image = tester.widget<CachedNetworkImage>(
      find.byType(CachedNetworkImage),
    );
    expect(image.memCacheWidth, isNull);
    expect(image.memCacheHeight, 128);
    await tester.pumpWidget(const SizedBox());
  });

  for (final override in [false, true]) {
    testWidgets(
      'playlist thumbnail preserves network proportions ($override)',
      (tester) async {
        await tester.pumpWidget(
          MaterialApp(
            home: MediaQuery(
              data: const MediaQueryData(devicePixelRatio: 2),
              child: Center(
                child: SizedBox.square(
                  dimension: 56,
                  child: LocalOrNetworkCoverImage(
                    url: 'https://example.invalid/playlist-cover.png',
                    width: 56,
                    height: 56,
                    networkCacheWidth: override ? 112 : null,
                    placeholder: (_) => const SizedBox(),
                  ),
                ),
              ),
            ),
          ),
        );
        final image = tester.widget<CachedNetworkImage>(
          find.byType(CachedNetworkImage),
        );
        expect(image.memCacheWidth, 112);
        expect(image.memCacheHeight, isNull);
        expect(image.fit, BoxFit.cover);
        expect(
          tester.getSize(find.byType(LocalOrNetworkCoverImage)),
          const Size(56, 56),
        );
        // Exercise the same Flutter decode sizing used by CachedNetworkImage,
        // with non-square artwork rather than checking only the widget bounds.
        final directory = await tester.runAsync(() async {
          final directory = await Directory.systemTemp.createTemp(
            'playlist-cover-',
          );
          await _writeCover(directory, const Size(320, 160));
          return directory;
        });
        try {
          final decoded = await tester.runAsync(() async {
            final bytes = await File(
              '${directory!.path}/cover.png',
            ).readAsBytes();
            return _decodedImageSize(
              ResizeImage.resizeIfNeeded(
                image.memCacheWidth,
                image.memCacheHeight,
                MemoryImage(bytes),
              ),
            );
          });
          expect(decoded, const Size(112, 56));
        } finally {
          await tester.runAsync(() => directory!.delete(recursive: true));
        }
        await tester.pumpWidget(const SizedBox());
      },
    );
  }

  for (final scenario in [
    (
      name: 'explicit row size',
      width: 64.0,
      height: 64.0,
      bound: 64.0,
      dpr: 2.0,
      override: null,
      fit: BoxFit.cover,
      source: const Size(2048, 1024),
      expected: const Size(256, 128),
    ),
    (
      name: 'grid constraints',
      width: null,
      height: null,
      bound: 96.0,
      dpr: 3.0,
      override: null,
      fit: BoxFit.cover,
      source: const Size(2048, 1024),
      expected: const Size(576, 288),
    ),
    (
      name: 'explicit decode override',
      width: 64.0,
      height: 64.0,
      bound: 64.0,
      dpr: 2.0,
      override: 640,
      fit: BoxFit.cover,
      source: const Size(2048, 1024),
      expected: const Size(640, 320),
    ),
    (
      name: 'tight constraints override requested height',
      width: null,
      height: 48.0,
      bound: 96.0,
      dpr: 2.0,
      override: null,
      fit: BoxFit.cover,
      source: const Size(2048, 1024),
      expected: const Size(384, 192),
    ),
    (
      name: 'unbounded artwork',
      width: null,
      height: null,
      bound: null,
      dpr: 2.0,
      override: null,
      fit: BoxFit.cover,
      source: const Size(2048, 1024),
      expected: const Size(2048, 1024),
    ),
    for (final fit in [BoxFit.contain, BoxFit.fitWidth, BoxFit.scaleDown])
      (
        name: '$fit uses visible source detail',
        width: 64.0,
        height: 64.0,
        bound: 64.0,
        dpr: 2.0,
        override: null,
        fit: fit,
        source: const Size(2048, 1024),
        expected: const Size(128, 64),
      ),
    for (final fit in [BoxFit.fill, BoxFit.fitHeight])
      (
        name: '$fit retains detail along both axes',
        width: 64.0,
        height: 64.0,
        bound: 64.0,
        dpr: 2.0,
        override: null,
        fit: fit,
        source: const Size(2048, 1024),
        expected: const Size(256, 128),
      ),
    (
      name: 'none keeps original pixel scale',
      width: 64.0,
      height: 64.0,
      bound: 64.0,
      dpr: 2.0,
      override: null,
      fit: BoxFit.none,
      source: const Size(2048, 1024),
      expected: const Size(2048, 1024),
    ),
    (
      name: 'portrait cover',
      width: 64.0,
      height: 64.0,
      bound: 64.0,
      dpr: 2.0,
      override: null,
      fit: BoxFit.cover,
      source: const Size(1024, 2048),
      expected: const Size(128, 256),
    ),
    (
      name: 'small source is never upscaled during decode',
      width: 64.0,
      height: 64.0,
      bound: 64.0,
      dpr: 2.0,
      override: null,
      fit: BoxFit.cover,
      source: const Size(32, 16),
      expected: const Size(32, 16),
    ),
  ]) {
    testWidgets(
      'local ${scenario.name} retains only the expected decoded bitmap',
      (tester) async {
        final cache = PaintingBinding.instance.imageCache;
        cache.clear();
        cache.clearLiveImages();
        final directory = await tester.runAsync(() async {
          final directory = await Directory.systemTemp.createTemp(
            'local-cover-decode-',
          );
          await _writeCover(directory, scenario.source);
          return directory;
        });
        try {
          final cover = LocalOrNetworkCoverImage(
            url: '${directory!.path}/cover.png',
            width: scenario.width,
            height: scenario.height,
            fit: scenario.fit,
            localCacheWidth: scenario.override,
            placeholder: (_) => const SizedBox(),
          );
          final decoded = await tester.runAsync(() async {
            await tester.pumpWidget(
              MaterialApp(
                home: MediaQuery(
                  data: MediaQueryData(devicePixelRatio: scenario.dpr),
                  child: Center(
                    child: scenario.bound == null
                        ? OverflowBox(
                            maxWidth: double.infinity,
                            maxHeight: double.infinity,
                            child: cover,
                          )
                        : SizedBox.square(
                            dimension: scenario.bound,
                            child: cover,
                          ),
                  ),
                ),
              ),
            );
            final imageWidget = tester.widget<Image>(find.byType(Image));
            return _decodedImageSize(imageWidget.image);
          });
          expect(decoded, scenario.expected);
          expect(
            cache.currentSizeBytes,
            scenario.expected.width.toInt() *
                scenario.expected.height.toInt() *
                4,
          );
          expect(
            decoded!.width / decoded.height,
            scenario.source.width / scenario.source.height,
          );
          await tester.pump();
          expect(tester.takeException(), isNull);
        } finally {
          await tester.pumpWidget(const SizedBox());
          cache.clear();
          cache.clearLiveImages();
          await tester.runAsync(() => directory!.delete(recursive: true));
        }
      },
    );
  }

  testWidgets('local cache keys distinguish bounds and fit symmetrically', (
    tester,
  ) async {
    final cache = PaintingBinding.instance.imageCache;
    cache.clear();
    cache.clearLiveImages();
    final directory = await tester.runAsync(() async {
      final directory = await Directory.systemTemp.createTemp(
        'local-cover-key-',
      );
      await _writeCover(directory, const Size(2048, 1024));
      return directory;
    });
    try {
      final keys = <Object>[];
      for (final scenario in [
        (
          bound: 64.0,
          extent: null,
          fit: BoxFit.cover,
          expected: const Size(256, 128),
        ),
        (
          bound: 64.0,
          extent: 128,
          fit: BoxFit.cover,
          expected: const Size(256, 128),
        ),
        (
          bound: 96.0,
          extent: null,
          fit: BoxFit.cover,
          expected: const Size(384, 192),
        ),
        (
          bound: 64.0,
          extent: null,
          fit: BoxFit.contain,
          expected: const Size(128, 64),
        ),
      ]) {
        final decoded = await tester.runAsync(() async {
          await tester.pumpWidget(
            MaterialApp(
              home: MediaQuery(
                data: const MediaQueryData(devicePixelRatio: 2),
                child: Center(
                  child: SizedBox.square(
                    dimension: scenario.bound,
                    child: LocalOrNetworkCoverImage(
                      url: '${directory!.path}/cover.png',
                      fit: scenario.fit,
                      localCacheWidth: scenario.extent,
                      localCacheHeight: scenario.extent,
                      placeholder: (_) => const SizedBox(),
                    ),
                  ),
                ),
              ),
            ),
          );
          final provider = tester.widget<Image>(find.byType(Image)).image;
          keys.add(await provider.obtainKey(ImageConfiguration.empty));
          return _decodedImageSize(provider);
        });
        expect(decoded, scenario.expected);
      }
      expect(keys[0], keys[1]);
      expect(keys[0].hashCode, keys[1].hashCode);
      expect(keys.toSet(), hasLength(3));
      final original = FileImage(File('${directory!.path}/cover.png'));
      for (final key in keys) {
        expect(key == original, isFalse);
        expect(original == key, isFalse);
      }
      expect(cache.currentSize, 3);
      expect(cache.currentSizeBytes, (256 * 128 + 384 * 192 + 128 * 64) * 4);
      await tester.pump();
      expect(tester.takeException(), isNull);
    } finally {
      await tester.pumpWidget(const SizedBox());
      cache.clear();
      cache.clearLiveImages();
      await tester.runAsync(() => directory!.delete(recursive: true));
    }
  });

  for (final override in [false, true]) {
    testWidgets('a file URI cover decodes the file it names ($override)', (
      tester,
    ) async {
      final directory = await tester.runAsync(() async {
        final directory = await Directory.systemTemp.createTemp('cover-uri-');
        await _writeCover(directory, const Size(128, 128));
        return directory;
      });
      final path = '${directory!.path}/cover.png';
      try {
        await tester.runAsync(() async {
          await tester.pumpWidget(
            MaterialApp(
              home: Center(
                child: LocalOrNetworkCoverImage(
                  url: Uri.file(path).toString(),
                  width: 56,
                  height: 56,
                  localCacheWidth: override ? 112 : null,
                  placeholder: (_) => const SizedBox.square(dimension: 56),
                ),
              ),
            ),
          );
          final provider = tester.widget<Image>(find.byType(Image)).image;
          final file = provider is ResizeImage
              ? provider.imageProvider
              : provider;
          expect((file as FileImage).file.path, path);
          await _decodedImageSize(provider);
        });
      } finally {
        await tester.pumpWidget(const SizedBox());
        PaintingBinding.instance.imageCache.clear();
        PaintingBinding.instance.imageCache.clearLiveImages();
        await tester.runAsync(() => directory.delete(recursive: true));
      }
    });
  }

  for (final form in ['path', 'file URI']) {
    testWidgets('metadata cover prewarm decodes a local $form', (tester) async {
      final cache = PaintingBinding.instance.imageCache;
      cache.clear();
      cache.clearLiveImages();
      late BuildContext context;
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (value) {
              context = value;
              return const SizedBox();
            },
          ),
        ),
      );
      final directory = await tester.runAsync(() async {
        final directory = await Directory.systemTemp.createTemp(
          'cover-prewarm-',
        );
        await _writeCover(directory, const Size(64, 64));
        return directory;
      });
      final path = '${directory!.path}/cover.png';
      // The Track Metadata hero decodes a local cover with this key.
      final key = await ResizeImage(
        FileImage(File(path)),
        width: coverCacheWidthForViewport(context),
      ).obtainKey(ImageConfiguration.empty);
      try {
        await tester.runAsync(() async {
          precacheCoverImage(
            context,
            form == 'path' ? path : Uri.file(path).toString(),
          );
          for (var i = 0; i < 200 && !cache.statusForKey(key).keepAlive; i++) {
            await Future<void>.delayed(const Duration(milliseconds: 5));
          }
        });
        expect(cache.statusForKey(key).keepAlive, isTrue);
      } finally {
        await tester.pumpWidget(const SizedBox());
        cache.clear();
        cache.clearLiveImages();
        await tester.runAsync(() => directory.delete(recursive: true));
      }
    });

    testWidgets('a missing local $form prewarms without an error report', (
      tester,
    ) async {
      final cache = PaintingBinding.instance.imageCache;
      late BuildContext context;
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (value) {
              context = value;
              return const SizedBox();
            },
          ),
        ),
      );
      final directory = await tester.runAsync(
        () => Directory.systemTemp.createTemp('cover-missing-'),
      );
      final missing = '${directory!.path}/missing.png';
      final control = '${directory.path}/control.png';
      final reports = <FlutterErrorDetails>[];
      final onError = FlutterError.onError;
      FlutterError.onError = reports.add;
      try {
        await tester.runAsync(() async {
          precacheCoverImage(
            context,
            form == 'path' ? missing : Uri.file(missing).toString(),
          );
          // A prewarm without an error listener shows reports are captured.
          await precacheImage(FileImage(File(control)), context);
          await Future<void>.delayed(const Duration(milliseconds: 100));
        });
      } finally {
        FlutterError.onError = onError;
        cache.clear();
        cache.clearLiveImages();
        await tester.runAsync(() => directory.delete(recursive: true));
      }
      expect(reports, hasLength(1));
      expect(reports.single.exception.toString(), contains('control.png'));
    });
  }

  testWidgets('download completion prewarm shares the grid decode safely', (
    tester,
  ) async {
    final cache = PaintingBinding.instance.imageCache;
    cache.clear();
    cache.clearLiveImages();
    late BuildContext context;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (value) {
            context = value;
            return const SizedBox();
          },
        ),
      ),
    );
    final directory = await tester.runAsync(() async {
      final directory = await Directory.systemTemp.createTemp('grid-prewarm-');
      await _writeCover(directory, const Size(512, 512));
      return directory;
    });
    final path = '${directory!.path}/cover.png';
    final key = await ResizeImage(
      FileImage(File(path)),
      width: 200,
      height: 200,
    ).obtainKey(ImageConfiguration.empty);
    final reports = <FlutterErrorDetails>[];
    final onError = FlutterError.onError;
    FlutterError.onError = reports.add;
    try {
      await tester.runAsync(() async {
        precacheCoverImage(context, path, cacheWidth: 200, cacheHeight: 200);
        for (var i = 0; i < 200 && !cache.statusForKey(key).keepAlive; i++) {
          await Future<void>.delayed(const Duration(milliseconds: 5));
        }
        expect(cache.statusForKey(key).keepAlive, isTrue);
        expect(cache.currentSizeBytes, 200 * 200 * 4);
        await File(path).delete();
        cache.clear();
        cache.clearLiveImages();
        // Clearing a cover cache after completion must not report an uncaught
        // Flutter error when the grid warms the old path again.
        precacheCoverImage(context, path, cacheWidth: 200, cacheHeight: 200);
        final control = '${directory.path}/control.png';
        await precacheImage(FileImage(File(control)), context);
        await Future<void>.delayed(const Duration(milliseconds: 100));
      });
      expect(reports, hasLength(1));
      expect(reports.single.exception.toString(), contains('control.png'));
    } finally {
      FlutterError.onError = onError;
      await tester.pumpWidget(const SizedBox());
      cache.clear();
      cache.clearLiveImages();
      await tester.runAsync(() => directory.delete(recursive: true));
    }
  });

  testWidgets('covers in other forms show the placeholder', (tester) async {
    for (final url in ['content://media/cover', 'network://nas/cover.jpg']) {
      await tester.pumpWidget(
        MaterialApp(
          home: Center(
            child: LocalOrNetworkCoverImage(
              url: url,
              width: 56,
              height: 56,
              borderRadius: BorderRadius.circular(8),
              placeholder: (_) => const SizedBox.square(
                key: ValueKey('placeholder'),
                dimension: 56,
              ),
            ),
          ),
        ),
      );
      final placeholder = find.byKey(const ValueKey('placeholder'));
      expect(placeholder, findsOneWidget);
      expect(
        find.ancestor(of: placeholder, matching: find.byType(ClipRRect)),
        findsOneWidget,
      );
      expect(find.byType(Image), findsNothing);
    }
    await tester.pumpWidget(const SizedBox());
  });
}

void _desktopDecodeTests() {
  testWidgets('desktop metadata warms the header size across window widths', (
    tester,
  ) async {
    debugDesktopPlatformOverride = true;
    addTearDown(() => debugDesktopPlatformOverride = null);
    final cache = PaintingBinding.instance.imageCache;
    final directory = (await tester.runAsync(() async {
      final dir = await Directory.systemTemp.createTemp('desktop-header-');
      await _writeCover(dir, const Size(64, 64));
      return dir;
    }))!;
    final path = '${directory.path}/cover.png';
    try {
      for (final width in [1440.0, 1024.0]) {
        tester.view.physicalSize = Size(width, 800);
        tester.view.devicePixelRatio = 1;
        await tester.pumpWidget(const MaterialApp(home: SizedBox()));
        final context = tester.element(find.byType(ScaffoldMessenger));
        final header = ResizeImage(
          FileImage(File(path)),
          width: detailHeaderCoverCacheWidth(context),
        );
        final window = ResizeImage(
          FileImage(File(path)),
          width: coverCacheWidthForViewport(context),
        );
        await tester.runAsync(() => precacheMetadataCover(context, path));
        final headerKey = await header.obtainKey(ImageConfiguration.empty);
        final windowKey = await window.obtainKey(ImageConfiguration.empty);
        expect(cache.statusForKey(headerKey).tracked, isTrue);
        expect(cache.statusForKey(windowKey).tracked, isFalse);
      }
    } finally {
      tester.view.reset();
      await tester.pumpWidget(const SizedBox());
      cache.clear();
      cache.clearLiveImages();
      await tester.runAsync(() => directory.delete(recursive: true));
    }
  });

  for (final network in [false, true]) {
    final kind = network ? 'network' : 'local';
    testWidgets('a desktop $kind cover decodes once its cell settles', (
      tester,
    ) async {
      debugDesktopPlatformOverride = true;
      addTearDown(() => debugDesktopPlatformOverride = null);
      Widget cell(double side) => MaterialApp(
        home: MediaQuery(
          data: const MediaQueryData(devicePixelRatio: 2),
          child: Center(
            child: SizedBox.square(
              dimension: side,
              child: network
                  ? const CachedCoverImage(
                      imageUrl: 'https://example.invalid/cell.png',
                    )
                  : const LocalOrNetworkCoverImage(
                      url: '/covers/cell.png',
                      placeholder: _empty,
                    ),
            ),
          ),
        ),
      );
      Object decode() => network
          ? tester
                .widget<CachedNetworkImage>(find.byType(CachedNetworkImage))
                .memCacheWidth!
          : tester.widget<Image>(find.byType(Image)).image;

      await tester.pumpWidget(cell(200));
      final first = decode();
      // A pane that narrows over several frames keeps the decode.
      for (var side = 199.0; side >= 180; side -= 1) {
        await tester.pumpWidget(cell(side));
        expect(decode(), first, reason: '$side');
      }
      await tester.pump(const Duration(milliseconds: 200));
      final settled = decode();
      expect(settled, isNot(first));
      if (network) expect(settled, 360);

      // A cell that grows by more than a quarter decodes at once.
      await tester.pumpWidget(cell(240));
      expect(decode(), isNot(settled));
      if (network) expect(decode(), 480);
      await tester.pumpWidget(const SizedBox());
    });
  }
}

Widget _empty(BuildContext context) => const SizedBox.expand();

Future<void> _writeCover(Directory directory, Size size) async {
  final recorder = ui.PictureRecorder();
  Canvas(recorder).drawRect(Offset.zero & size, Paint()..color = Colors.blue);
  final picture = recorder.endRecording();
  final image = await picture.toImage(size.width.toInt(), size.height.toInt());
  final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
  image.dispose();
  picture.dispose();
  await File(
    '${directory.path}/cover.png',
  ).writeAsBytes(bytes!.buffer.asUint8List());
}

Future<Size> _decodedImageSize(ImageProvider provider) async {
  final result = Completer<Size>();
  final stream = provider.resolve(ImageConfiguration.empty);
  final listener = ImageStreamListener((info, _) {
    if (!result.isCompleted) {
      result.complete(
        Size(info.image.width.toDouble(), info.image.height.toDouble()),
      );
    }
    info.dispose();
  }, onError: result.completeError);
  stream.addListener(listener);
  try {
    return await result.future.timeout(const Duration(seconds: 10));
  } finally {
    stream.removeListener(listener);
  }
}
