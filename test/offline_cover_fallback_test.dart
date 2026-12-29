import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/models/settings.dart';
import 'package:mornye/providers/download_history_provider.dart';
import 'package:mornye/providers/library_browse_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/screens/mornye_library_screen.dart';
import 'package:mornye/services/artwork_repair.dart';
import 'package:mornye/services/downloaded_embedded_cover_resolver.dart';
import 'package:mornye/theme/cover_palette.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/widgets/cached_cover_image.dart';
import 'package:mornye/widgets/genre_card.dart';
import 'package:mornye/widgets/player_artwork.dart';

import 'support/fixed_settings.dart';

class _History extends DownloadHistoryNotifier {
  @override
  DownloadHistoryState build() => DownloadHistoryState();
}

// A web cover that is not cached fails to load, as it does offline: the
// test binding answers every HTTP request with an error status.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const backend = MethodChannel('com.zarz.mornye/backend');
  const paths = MethodChannel('plugins.flutter.io/path_provider');
  const url = 'https://example.com/covers/album.jpg';
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  final png = base64Decode(
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+aRZkAAAAASUVORK5CYII=',
  );
  late Directory directory;
  late File audio;
  late int extractions;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    directory = await Directory.systemTemp.createTemp('offline_cover_');
    audio = await File('${directory.path}/song.flac').writeAsBytes([0, 1]);
    DownloadedEmbeddedCoverResolver.setPersistentCacheDirectoryForTesting(
      Directory('${directory.path}/previews'),
    );
    DownloadedEmbeddedCoverResolver.setValidationClockForTesting(
      () => DateTime(2026),
    );
    extractions = 0;
    messenger.setMockMethodCallHandler(backend, (call) async {
      if (call.method == 'runNativeDataJob') throw MissingPluginException();
      if (call.method == 'extractCoverToFile') {
        extractions++;
        final args = call.arguments as Map<Object?, Object?>;
        await File(args['output_path'] as String).writeAsBytes(png);
        return jsonEncode({'success': true});
      }
      return null;
    });
    messenger.setMockMethodCallHandler(paths, (_) async => directory.path);
  });

  tearDown(() async {
    await DownloadedEmbeddedCoverResolver.resetMemoryStateForTesting(
      preservePersistentFiles: false,
    );
    DownloadedEmbeddedCoverResolver.setPersistentCacheDirectoryForTesting(null);
    messenger.setMockMethodCallHandler(backend, null);
    messenger.setMockMethodCallHandler(paths, null);
    PaintingBinding.instance.imageCache
      ..clear()
      ..clearLiveImages();
    await directory.delete(recursive: true);
  });

  bool showsPreview(WidgetTester tester) =>
      tester.widgetList<Image>(find.byType(Image)).any((image) {
        var provider = image.image;
        if (provider is ResizeImage) provider = provider.imageProvider;
        return provider is FileImage &&
            provider.file.path.startsWith('${directory.path}/previews/');
      });

  // The player has read the song's art and a list has asked for a copy. File
  // work started under the fake clock never ends, so both are made here.
  Future<void> readSongArt(WidgetTester tester) async {
    final preview = await tester.runAsync(() async {
      final preview = await DownloadedEmbeddedCoverResolver.resolveOrExtract(
        audio.path,
      );
      await DownloadedEmbeddedCoverResolver.resolveOrExtract(audio.path);
      await DownloadedEmbeddedCoverResolver.waitForPreviewValidationForTesting();
      await DownloadedEmbeddedCoverResolver.listCoverForTesting(audio.path);
      return preview;
    });
    expect(preview, isNotNull);
  }

  // Network work and the thumbnail copy started by a rebuild need real I/O.
  Future<void> pumpUntilPreview(WidgetTester tester) async {
    await tester.runAsync(() async {
      for (var i = 0; i < 300 && !showsPreview(tester); i++) {
        await Future<void>.delayed(const Duration(milliseconds: 5));
        await tester.pump();
      }
    });
    expect(showsPreview(tester), isTrue);
  }

  Widget placeholder(BuildContext context) =>
      const ColoredBox(key: ValueKey('placeholder'), color: Colors.grey);

  testWidgets('a song without a stored cover shows its file art', (
    tester,
  ) async {
    await readSongArt(tester);
    await tester.pumpWidget(
      MaterialApp(
        home: Center(
          child: SizedBox.square(
            dimension: 56,
            child: PlayerArtwork(
              artUri: null,
              colorScheme: const ColorScheme.dark(),
              cacheWidth: 112,
              songFile: audio.path,
            ),
          ),
        ),
      ),
    );
    expect(showsPreview(tester), isTrue);
    expect(extractions, 1);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('a genre without stored covers reads them from its songs', (
    tester,
  ) async {
    await readSongArt(tester);
    var shown = const <String>[];
    var builds = 0;
    Future<void> pump(List<String> stored) => tester.pumpWidget(
      GenreCovers(
        entry: LibraryBrowseEntry(
          source: '',
          key: 'folk',
          name: 'Folk',
          artist: '',
          covers: stored,
          coverFiles: [audio.path, 'network://example/song.flac'],
          samplePath: audio.path,
          trackCount: 2,
        ),
        builder: (_, covers) {
          builds++;
          shown = covers;
          return const SizedBox();
        },
      ),
    );

    await pump(const []);
    expect(shown.single, startsWith('${directory.path}/previews/'));
    final before = builds;
    DownloadedEmbeddedCoverResolver.announcePreviewsCleared();
    await tester.pump();
    expect(builds, before + 1);
    await pump(const [url]);
    expect(shown, [url]);
    final stored = builds;
    DownloadedEmbeddedCoverResolver.announcePreviewsCleared();
    await tester.pump();
    expect(builds, stored);
    await pump(const []);
    expect(shown.single, startsWith('${directory.path}/previews/'));
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('a genre reuses its cover tones for the same brightness', (
    tester,
  ) async {
    final path = '${directory.path}/cover.png';
    await tester.runAsync(() async {
      final recorder = ui.PictureRecorder();
      Canvas(recorder).drawColor(Colors.green, BlendMode.src);
      final picture = recorder.endRecording();
      final image = await picture.toImage(16, 16);
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      image.dispose();
      picture.dispose();
      await File(path).writeAsBytes(bytes!.buffer.asUint8List());
      await CoverPalette.resolveSourceColor(path);
    });
    expect(CoverPalette.peekSourceColor(path), isNotNull);
    Future<Color> fill(Brightness brightness) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData(brightness: brightness),
          themeAnimationDuration: Duration.zero,
          home: GenreCard(
            name: 'Folk',
            songs: '2 songs',
            colorSource: path,
            covers: const [],
            onTap: () {},
          ),
        ),
      );
      // The colours ease over to the new brightness.
      await tester.pumpAndSettle();
      final card = find.descendant(
        of: find.byType(GenreCard),
        matching: find.byWidgetPredicate(
          (w) => w is Material && w.color != null,
        ),
      );
      return tester.widget<Material>(card).color!;
    }

    final light = await fill(Brightness.light);
    final dark = await fill(Brightness.dark);
    expect(dark, isNot(light));
    expect(await fill(Brightness.light), same(light));
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('a web cover that cannot load shows the song file art', (
    tester,
  ) async {
    await readSongArt(tester);
    await tester.runAsync(() async {
      await tester.pumpWidget(
        MaterialApp(
          home: Center(
            child: LocalOrNetworkCoverImage(
              url: url,
              width: 56,
              height: 56,
              networkCacheWidth: 112,
              placeholder: placeholder,
              songFile: audio.path,
            ),
          ),
        ),
      );
    });
    await pumpUntilPreview(tester);
    expect(extractions, 1);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });

  test(
    'repaired artwork survives preview eviction without writing the audio file',
    () async {
      final recovered = await recoverEmbeddedArtwork(audio.path);
      expect(recovered, isNotNull);
      expect(await recoverEmbeddedArtwork(audio.path), recovered);
      await DownloadedEmbeddedCoverResolver.clearPersistentCache();
      expect(await File(recovered!).readAsBytes(), png);
      expect(await audio.readAsBytes(), [0, 1]);
    },
  );

  testWidgets('an empty artwork URL shows the song file art', (tester) async {
    await readSongArt(tester);
    await tester.pumpWidget(
      MaterialApp(
        home: LocalOrNetworkCoverImage(
          url: '',
          width: 56,
          height: 56,
          placeholder: placeholder,
          songFile: audio.path,
        ),
      ),
    );
    await pumpUntilPreview(tester);
    expect(extractions, 1);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('a missing local cover shows the song file art', (tester) async {
    await readSongArt(tester);
    await tester.runAsync(() async {
      await tester.pumpWidget(
        MaterialApp(
          home: Center(
            child: LocalOrNetworkCoverImage(
              url: '${directory.path}/gone.jpg',
              width: 56,
              height: 56,
              localCacheWidth: 112,
              placeholder: placeholder,
              songFile: audio.path,
            ),
          ),
        ),
      );
    });
    await pumpUntilPreview(tester);
    expect(extractions, 1);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('a cover looks its song file up only once it fails', (
    tester,
  ) async {
    var lookups = 0;
    await readSongArt(tester);
    await tester.runAsync(() async {
      await tester.pumpWidget(
        MaterialApp(
          home: Center(
            child: LocalOrNetworkCoverImage(
              url: '${directory.path}/gone.jpg',
              width: 56,
              height: 56,
              placeholder: placeholder,
              findSongFile: () async {
                lookups++;
                return audio.path;
              },
            ),
          ),
        ),
      );
    });
    await pumpUntilPreview(tester);
    expect(lookups, 1);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('a song file on network storage keeps the placeholder', (
    tester,
  ) async {
    await tester.runAsync(() async {
      await tester.pumpWidget(
        MaterialApp(
          home: Center(
            child: LocalOrNetworkCoverImage(
              url: '${directory.path}/gone.jpg',
              width: 56,
              height: 56,
              placeholder: placeholder,
              songFile: 'network://nas/Album/song.flac',
            ),
          ),
        ),
      );
      await Future<void>.delayed(const Duration(milliseconds: 50));
    });
    await tester.pump();
    expect(find.byKey(const ValueKey('placeholder')), findsOneWidget);
    expect(extractions, 0);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('artist and genre rows show the song file art', (tester) async {
    await readSongArt(tester);
    await tester.runAsync(() async {
      await tester.pumpWidget(
        MaterialApp(
          home: Center(
            child: SizedBox.square(
              dimension: 52,
              child: PlayerArtwork(
                artUri: url,
                colorScheme: const ColorScheme.light(),
                cacheWidth: 52,
                songFile: audio.path,
              ),
            ),
          ),
        ),
      );
    });
    await pumpUntilPreview(tester);
    expect(extractions, 1);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('album grid prefers file art even when the stored cover loads', (
    tester,
  ) async {
    final stored = File('${directory.path}/old.png');
    Widget tile(String path) => MaterialApp(
      home: LibraryBrowseArtwork(
        entry: LibraryBrowseEntry(
          source: 'downloaded',
          key: 'album',
          name: 'Album',
          artist: 'Artist',
          cover: stored.path,
          samplePath: path,
          trackCount: 24,
        ),
      ),
    );

    await tester.runAsync(() async {
      await stored.writeAsBytes(png);
      await tester.pumpWidget(tile(audio.path));
    });
    expect(showsPreview(tester), isFalse);
    await pumpUntilPreview(tester);
    expect(extractions, 1);

    // Reusing the tile for a remote file must not show the previous song.
    await tester.pumpWidget(tile('network://example/song.flac'));
    expect(showsPreview(tester), isFalse);
    expect(
      tester
          .widget<LocalOrNetworkCoverImage>(
            find.byType(LocalOrNetworkCoverImage),
          )
          .url,
      stored.path,
    );
    await tester.pumpWidget(tile(audio.path));
    expect(showsPreview(tester), isTrue);
    expect(extractions, 1);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('Mornye album grid shows a download art offline', (tester) async {
    await readSongArt(tester);
    await tester.runAsync(() async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            settingsProvider.overrideWith(
              () => FixedSettingsNotifier(
                const AppSettings(localLibraryEnabled: false),
              ),
            ),
            downloadHistoryProvider.overrideWith(_History.new),
            libraryBrowsePageLoaderProvider.overrideWithValue(
              (request) async => LibraryBrowsePage([
                LibraryBrowseEntry(
                  source: 'downloaded',
                  key: 'album',
                  name: 'Album',
                  artist: 'Artist',
                  cover: url,
                  samplePath: audio.path,
                  trackCount: 1,
                ),
              ]),
            ),
          ],
          child: MaterialApp(
            theme: MornyeTheme.build(Brightness.light),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Scaffold(
              body: MornyeLibraryScreen(
                page: MornyeLibraryPage.albums,
                onOpenSection: (_) {},
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
    });
    await pumpUntilPreview(tester);
    expect(extractions, 1);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });
}
