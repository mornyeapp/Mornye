import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:audio_service/audio_service.dart';
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/models/settings.dart';
import 'package:mornye/providers/music_player_provider.dart';
import 'package:mornye/providers/runtime_profile_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/theme/cover_palette.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/theme/player_artwork_theme.dart';
import 'package:mornye/widgets/cached_cover_image.dart';
import 'package:mornye/widgets/expressive_playback_transport.dart';
import 'package:mornye/widgets/mini_player.dart';
import 'package:mornye/widgets/material_player_backdrop.dart';
import 'package:mornye/widgets/mornye_player_background.dart';
import 'package:mornye/widgets/player_artwork.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/fixed_settings.dart';
import 'support/painted_objects.dart';
import 'support/player_surface.dart';

class _StaticPalette extends PlayerArtworkPalette {
  @override
  ColorScheme peek(String source, Brightness brightness) =>
      ColorScheme.fromSeed(seedColor: Colors.teal, brightness: brightness);

  @override
  Future<ColorScheme?> resolve(String source, Brightness brightness) async =>
      peek(source, brightness);
}

Widget _player(
  Stream<MediaItem?> items, {
  ValueListenable<bool>? shown,
  bool mornye = true,
  bool floating = false,
  String coverStyle = 'default',
  Stream<PlaybackState> states = const Stream.empty(),
}) => ProviderScope(
  overrides: [
    currentMediaItemProvider.overrideWithBuild((ref, notifier) => items),
    playbackStateProvider.overrideWith((ref) => states),
    mornyeLiquidGlassProvider.overrideWithValue(false),
    backdropBlurEnabledProvider.overrideWithValue(false),
    settingsProvider.overrideWith(
      () => FixedSettingsNotifier(AppSettings(playerCoverStyle: coverStyle)),
    ),
  ],
  child: MaterialApp(
    theme: mornye ? MornyeTheme.build(Brightness.dark) : AppTheme.light(),
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    home: Scaffold(
      bottomNavigationBar: ValueListenableBuilder(
        valueListenable: shown ?? const AlwaysStoppedAnimation(true),
        builder: (context, shown, _) => shown
            ? SizedBox(width: 360, child: MiniPlayer(floating: floating))
            : Consumer(
                builder: (context, ref, _) {
                  ref.watch(currentMediaItemProvider);
                  return const SizedBox.shrink();
                },
              ),
      ),
    ),
  ),
);

Future<File> _writeCover(WidgetTester tester, Color color) async {
  final directory = Directory.systemTemp.createTempSync('mini-cover-');
  addTearDown(() => directory.deleteSync(recursive: true));
  final cover = File('${directory.path}/cover.png');
  await tester.runAsync(() async {
    final recorder = ui.PictureRecorder();
    Canvas(recorder).drawColor(color, BlendMode.src);
    final picture = recorder.endRecording();
    final image = await picture.toImage(32, 32);
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();
    picture.dispose();
    await cover.writeAsBytes(bytes!.buffer.asUint8List());
  });
  return cover;
}

Future<Object> _fullCoverKey(WidgetTester tester, MediaItem item) {
  final context = tester.element(find.byType(MiniPlayer));
  return coverImageProvider(
    item.artUri.toString(),
    cacheWidth: PlayerArtwork.transitionCacheWidth(context),
  )!.obtainKey(ImageConfiguration.empty);
}

/// Lets background work finish without starting any palette job.
Future<Color?> _settledColor(WidgetTester tester, File cover) async {
  for (var i = 0; i < 100; i++) {
    final color = CoverPalette.peekSourceColor(cover.path);
    if (color != null) return color;
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 20)),
    );
    await tester.pump();
  }
  return null;
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  for (final coverStyle in ['default', 'fullscreen']) {
    testWidgets('Material $coverStyle prepares only the needed artwork '
        'before opening', (tester) async {
      PlayerArtworkTheme.debugPalette = _StaticPalette();
      addTearDown(() => PlayerArtworkTheme.debugPalette = null);
      tester.view.physicalSize = const Size(720, 1600);
      tester.view.devicePixelRatio = 2;
      addTearDown(tester.view.reset);
      final cover = await _writeCover(tester, Colors.teal);
      final item = MediaItem(
        id: 'track',
        title: 'Track',
        artUri: Uri.file(cover.path),
      );
      final miniKey = await coverImageProvider(
        item.artUri.toString(),
        cacheWidth: PlayerArtwork.miniCacheWidth,
      )!.obtainKey(ImageConfiguration.empty);
      final cache = PaintingBinding.instance.imageCache;
      await tester.pumpWidget(
        _player(Stream.value(item), mornye: false, coverStyle: coverStyle),
      );
      final key = await _fullCoverKey(tester, item);
      Future<void> decoded() async {
        for (
          var i = 0;
          i < 100 &&
              (!cache.statusForKey(miniKey).keepAlive ||
                  (coverStyle == 'fullscreen' &&
                      !cache.statusForKey(key).keepAlive));
          i++
        ) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 5)),
          );
          await tester.pump();
        }
      }

      await decoded();
      expect(cache.statusForKey(miniKey).keepAlive, isTrue);
      expect(cache.statusForKey(key).keepAlive, coverStyle == 'fullscreen');
      if (coverStyle == 'fullscreen') {
        // Pushed out by other covers, it is back once a finger comes down.
        cache.evict(key);
        final touch = await tester.startGesture(
          tester.getCenter(find.byType(MiniPlayer)),
        );
        await decoded();
        expect(cache.statusForKey(key).keepAlive, isTrue);
        await touch.cancel();
        await tester.pumpWidget(
          MaterialApp(
            home: MaterialPlayerBackdrop(
              mediaItem: item,
              colorScheme: AppTheme.light().colorScheme,
              showArtwork: true,
            ),
          ),
        );
        // Both the sharp cover (drawn above and inside its fade) and blur
        // render on the first player frame.
        expect(find.byType(ImageFiltered), findsNothing);
        expect(find.byIcon(Icons.music_note), findsNothing);
        expect(
          find.byWidgetPredicate(
            (widget) => widget is RawImage && widget.image != null,
          ),
          findsNWidgets(3),
        );
      }
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }

  testWidgets('the floating card keeps the app scheme while its buttons and '
      'progress line take the cover\'s', (tester) async {
    PlayerArtworkTheme.debugPalette = _StaticPalette();
    addTearDown(() => PlayerArtworkTheme.debugPalette = null);
    final cover = await _writeCover(tester, Colors.teal);
    await tester.pumpWidget(
      _player(
        Stream.value(
          MediaItem(id: 'track', title: 'Track', artUri: Uri.file(cover.path)),
        ),
        mornye: false,
        floating: true,
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));

    final app = AppTheme.light().colorScheme;
    final fromCover = ColorScheme.fromSeed(seedColor: Colors.teal);
    final pair = tester.widget<ExpressivePlaybackTransport>(
      find.byType(ExpressivePlaybackTransport),
    );
    expect(pair.mini, isTrue);
    expect(pair.colorScheme.primary, fromCover.primary);
    expect(pair.colorScheme.primary, isNot(app.primary));
    final line = find.byKey(const ValueKey('mini-player-progress-line'));
    expect(
      Theme.of(tester.element(line)).colorScheme.primary,
      fromCover.primary,
    );
    expect(
      Theme.of(tester.element(find.text('Track'))).colorScheme.primary,
      app.primary,
    );
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('a position report repaints the floating card\'s line only', (
    tester,
  ) async {
    final states = StreamController<PlaybackState>();
    addTearDown(states.close);
    PlaybackState at(int seconds) => PlaybackState(
      processingState: AudioProcessingState.ready,
      updatePosition: Duration(seconds: seconds),
    );
    await tester.pumpWidget(
      _player(
        Stream.value(
          const MediaItem(
            id: 'track',
            title: 'Track',
            duration: Duration(minutes: 1),
          ),
        ),
        mornye: false,
        floating: true,
        states: states.stream,
      ),
    );
    states.add(at(1));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));

    final line = find.byKey(const ValueKey('mini-player-progress-line'));
    final initialLine = tester.widget(line);
    final fill = tester.renderObject(
      find.descendant(of: line, matching: find.byType(CustomPaint)),
    );
    final width = tester.getSize(line).width;
    void expectFill(double fraction) {
      expect(
        fill,
        paints..rect(rect: Rect.fromLTWH(0, 0, width * fraction, 2)),
      );
    }

    expectFill(1 / 60);
    final painted = await paintedObjects(() async {
      states.add(at(30));
      // The line glides to a place the song jumps to.
      await tester.pumpAndSettle();
    });
    expectFill(0.5);
    expect(tester.widget(line), same(initialLine));
    expect(painted, isNotEmpty);
    expect(
      painted,
      isNot(
        contains(tester.renderObject(find.byType(ExpressivePlaybackTransport))),
      ),
    );
    final percentage = find.ancestor(
      of: line,
      matching: find.byWidgetPredicate(
        (widget) => widget is Semantics && widget.properties.value == '50%',
      ),
    );
    final label = tester.widget(percentage);
    states.add(
      PlaybackState(
        processingState: AudioProcessingState.ready,
        updatePosition: const Duration(milliseconds: 30100),
      ),
    );
    await tester.pump();
    await tester.pump();
    expectFill(30100 / 60000);
    expect(tester.widget(percentage), same(label));
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('Mornye prepares the full player\'s cover before opening', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(720, 1600);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    final cover = await _writeCover(tester, Colors.teal);
    final item = MediaItem(
      id: 'track',
      title: 'Track',
      artUri: Uri.file(cover.path),
    );
    final cache = PaintingBinding.instance.imageCache;
    await tester.pumpWidget(_player(Stream.value(item)));
    final key = await _fullCoverKey(tester, item);
    for (var i = 0; i < 100 && !cache.statusForKey(key).keepAlive; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 5)),
      );
      await tester.pump();
    }
    expect(cache.statusForKey(key).keepAlive, isTrue);
    // The cover colour resolves as well; let it finish.
    expect(await _settledColor(tester, cover), isNotNull);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('Mornye mini player resolves the cover colour on track change', (
    tester,
  ) async {
    final teal = await _writeCover(tester, Colors.teal);
    final orange = await _writeCover(tester, Colors.deepOrange);
    final items = StreamController<MediaItem?>();
    addTearDown(items.close);
    await tester.pumpWidget(_player(items.stream));
    for (final (index, cover) in [teal, orange].indexed) {
      expect(CoverPalette.peekSourceColor(cover.path), isNull);
      items.add(
        MediaItem(
          id: 'track $index',
          title: 'Track $index',
          artUri: Uri.file(cover.path),
        ),
      );
      await tester.pump();
      expect(await _settledColor(tester, cover), isNotNull);
    }
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('only the latest cover warms when the surface returns', (
    tester,
  ) async {
    await startPlayerSurface(displayed: false);
    final skipped = await _writeCover(tester, Colors.orange);
    final current = await _writeCover(tester, Colors.teal);
    final items = StreamController<MediaItem?>();
    addTearDown(items.close);
    await tester.pumpWidget(_player(items.stream));
    for (final cover in [skipped, current]) {
      items.add(MediaItem(id: cover.path, title: 'Track', artUri: cover.uri));
      await tester.pump();
    }

    await displayPlayerSurface(true);
    await tester.pump();
    expect(await _settledColor(tester, current), isNotNull);
    expect(CoverPalette.peekSourceColor(skipped.path), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('Mornye mini player resolves the cover colour of the track it '
      'mounts with', (tester) async {
    final cover = await _writeCover(tester, Colors.teal);
    final shown = ValueNotifier(false);
    addTearDown(shown.dispose);
    await tester.pumpWidget(
      _player(
        Stream.value(
          MediaItem(id: 'track', title: 'Track', artUri: Uri.file(cover.path)),
        ),
        shown: shown,
      ),
    );
    await tester.pump();
    expect(await _settledColor(tester, cover), isNull);

    shown.value = true;
    await tester.pump();
    expect(find.text('Track'), findsOneWidget);
    expect(await _settledColor(tester, cover), isNotNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('the full player then opens on the cover colour', (tester) async {
    final cover = await _writeCover(tester, Colors.teal);
    final artUri = Uri.file(cover.path);
    await tester.pumpWidget(
      _player(
        Stream.value(MediaItem(id: 'track', title: 'Track', artUri: artUri)),
      ),
    );
    final source = await _settledColor(tester, cover);
    expect(source, isNotNull);

    await tester.pumpWidget(
      MaterialApp(
        theme: MornyeTheme.build(Brightness.dark),
        home: MornyePlayerBackground(artUri: artUri),
      ),
    );
    final decoration =
        tester
                .widget<DecoratedBox>(
                  find
                      .descendant(
                        of: find.byType(MornyePlayerBackground),
                        matching: find.byType(DecoratedBox),
                      )
                      .first,
                )
                .decoration
            as BoxDecoration;
    final gradient = decoration.gradient! as LinearGradient;
    // The first frame already uses the cover's colour, not the gray of a
    // cover still being read.
    expect(
      gradient.colors.first.toARGB32(),
      mornyePlayerGradient(source, fullBleed: false).colors.first.toARGB32(),
    );
    expect(
      gradient.colors.first.toARGB32(),
      isNot(
        mornyePlayerGradient(null, fullBleed: false).colors.first.toARGB32(),
      ),
    );
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
