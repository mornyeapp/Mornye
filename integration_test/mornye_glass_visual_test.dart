import 'dart:io';
import 'dart:ui' as ui;

import 'package:audio_service/audio_service.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart'
    show
        AdaptiveGlass,
        GlassBackdropGroup,
        GlassQuality,
        LiquidGlassLayer,
        LiquidGlassSettings,
        LiquidGlassWidgets;
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/models/settings.dart';
import 'package:mornye/models/theme_settings.dart';
import 'package:mornye/providers/music_player_provider.dart';
import 'package:mornye/providers/runtime_profile_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/services/music_player_runtime.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/widgets/mini_player.dart';
import 'package:mornye/widgets/mornye_bottom_bar.dart';
import 'package:mornye/widgets/mornye_chrome.dart';
import 'package:mornye/widgets/mornye_liquid_backdrop.dart';
import 'package:mornye/widgets/mornye_motion_glass.dart';

class _Settings extends SettingsNotifier {
  @override
  AppSettings build() => const AppSettings(motionArtworkEnabled: false);
}

void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets('native Mornye glass visual poses and attached layers', (
    tester,
  ) async {
    expect(Platform.isAndroid || Platform.isIOS, isTrue);
    expect(ui.ImageFilter.isShaderFilterSupported, isTrue);
    binding.framePolicy = LiveTestWidgetsFlutterBindingFramePolicy.fullyLive;
    final directory = (await tester.runAsync(() async {
      return (await getTemporaryDirectory()).createTemp('mornye-glass-visual-');
    }))!;
    final cover = File('${directory.path}/cover.png');
    await tester.runAsync(() async {
      final recorder = ui.PictureRecorder();
      const _Pattern().paint(Canvas(recorder), const Size(192, 192));
      final picture = recorder.endRecording();
      final image = await picture.toImage(192, 192);
      try {
        final bytes = (await image.toByteData(format: ui.ImageByteFormat.png))!;
        await cover.writeAsBytes(bytes.buffer.asUint8List());
      } finally {
        image.dispose();
        picture.dispose();
      }
    });
    final chrome = MornyeChromeController();
    final selected = ValueNotifier(0);
    final runtime = MusicPlayerRuntime();
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      await runtime.dispose();
      await ResizeImage.resizeIfNeeded(132, null, FileImage(cover)).evict();
      chrome.dispose();
      selected.dispose();
      await directory.delete(recursive: true);
    });
    final item = MediaItem(
      id: 'glass-visual-fixture',
      title: 'Color study',
      artist: 'Fixture artist',
      duration: const Duration(minutes: 4),
      artUri: cover.uri,
    );
    final poses = <String, Object?>{};
    final screenshots = <Map<String, Object>>[];
    final scene = GlobalKey();
    const flatBackdrop = bool.fromEnvironment('MORNYE_GLASS_FLAT_BACKDROP');
    const foldOnly = bool.fromEnvironment('MORNYE_GLASS_FOLD_VISUAL_ONLY');
    const tier = String.fromEnvironment(
      'MORNYE_GLASS_ANDROID_TIER',
      defaultValue: 'high',
    );
    final lowEnd = Platform.isAndroid && tier == 'low';
    var adaptiveChrome = false;
    Future<void> wait(int milliseconds) async {
      await tester.runAsync(
        () => Future<void>.delayed(Duration(milliseconds: milliseconds)),
      );
    }

    AnimationController fold() =>
        tester
                .widget<MornyeTabBar>(
                  find.byType(MornyeTabBar, skipOffstage: false),
                )
                .fold
            as AnimationController;

    Future<void> capture(
      String name, {
      required int reads,
      bool heldSelection = false,
      Map<String, Object?> details = const {},
    }) async {
      await tester.pump();
      final histogram = <String, int>{};
      // Backdrop keys go into the report as small numbers, in order seen.
      final keyIds = <BackdropKey, int>{};
      int? keyId(BackdropKey? key) =>
          key == null ? null : keyIds.putIfAbsent(key, () => keyIds.length);
      final layerKeys = <int?>[];
      void visit(Layer layer) {
        histogram.update(
          layer.runtimeType.toString(),
          (count) => count + 1,
          ifAbsent: () => 1,
        );
        if (layer is BackdropFilterLayer) {
          layerKeys.add(keyId(layer.backdropKey));
        }
        if (layer is ContainerLayer) {
          for (
            var child = layer.firstChild;
            child != null;
            child = child.nextSibling
          ) {
            visit(child);
          }
        }
      }

      // Profile builds need the retained layer, since debugLayer is debug-only.
      // ignore: invalid_use_of_protected_member
      visit(tester.binding.renderViews.first.layer!);
      final lenses = find.byType(AdaptiveGlass).evaluate().toList();
      expect(
        find.byType(LiquidGlassLayer),
        findsNWidgets(lenses.length),
        reason: name,
      );
      final filters = find.byType(BackdropFilter);
      if (adaptiveChrome) {
        final progress = fold().value;
        expect(filters, findsNWidgets(progress == 0 ? 2 : 3), reason: name);
        final keys = tester
            .renderObjectList<RenderBackdropFilter>(filters)
            .map((filter) => filter.backdropKey)
            .toSet();
        expect(keys, hasLength(progress == 0 || progress == 1 ? 1 : 3));
      } else {
        expect(filters, findsNothing, reason: name);
      }
      // Each group key shares one blur and frost read; a lens outside any
      // group reads alone.
      final lensKeys = [
        for (final lens in lenses) GlassBackdropGroup.keyOf(lens),
      ];
      expect(
        lensKeys.nonNulls.toSet().length +
            lensKeys.where((key) => key == null).length,
        adaptiveChrome ? (heldSelection ? 1 : 0) : reads,
        reason: name,
      );
      poses[name] = {
        ...details,
        'collapseProgress': fold().value,
        'backdropFilterLayers': histogram['BackdropFilterLayer'] ?? 0,
        // A layer with a lens's group key took the group's shared read.
        'backdropFilterLayerKeys': layerKeys,
        'lensGroupKeys': [for (final key in lensKeys) keyId(key)],
        'attachedLayerTypes': histogram,
      };
      await tester.runAsync(() async {
        final boundary = tester.renderObject<RenderRepaintBoundary>(
          find.byKey(scene),
        );
        final image = await boundary.toImage(
          pixelRatio: tester.view.devicePixelRatio,
        );
        try {
          final png = (await image.toByteData(format: ui.ImageByteFormat.png))!;
          screenshots.add({
            'screenshotName': name,
            'bytes': png.buffer.asUint8List(
              png.offsetInBytes,
              png.lengthInBytes,
            ),
          });
        } finally {
          image.dispose();
        }
      });
    }

    Future<void> pauseFold(bool collapsed, double progress) async {
      chrome.value = collapsed;
      await tester.pump();
      fold()
        ..stop()
        ..value = progress;
      await tester.pump();
    }

    final appearances = foldOnly
        ? [
            for (final brightness in Brightness.values)
              for (final full in [false, true]) (brightness, 0.75, true, full),
          ]
        : [
            (Brightness.dark, 0.6, true, true),
            (Brightness.dark, 1.0, true, true),
            (Brightness.light, 0.75, true, true),
            (Brightness.light, 0.75, false, true),
            (Brightness.dark, 0.75, false, true),
          ];
    for (final (brightness, clarity, outlines, full) in appearances) {
      await tester.pumpWidget(const SizedBox.shrink());
      SharedPreferences.setMockInitialValues({
        if (full) kMornyeFullLiquidGlassKey: true,
      });
      adaptiveChrome = !full;
      chrome.expand();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            settingsProvider.overrideWith(_Settings.new),
            currentMediaItemProvider.overrideWithBuild(
              (ref, notifier) => Stream.value(item),
            ),
            playbackStateProvider.overrideWith(
              (ref) => Stream.value(PlaybackState()),
            ),
            musicPlayerControllerProvider.overrideWithValue(
              MusicPlayerController(runtime: runtime),
            ),
            lowEndDeviceProvider.overrideWithValue(lowEnd),
            deviceSupportsLiquidGlassProvider.overrideWithValue(
              !Platform.isAndroid || tier == 'high',
            ),
            backdropBlurEnabledProvider.overrideWithValue(tier == 'high'),
          ],
          child: MaterialApp(
            theme: MornyeTheme.build(
              brightness,
              glassClarity: clarity,
              glassOutlines: outlines,
            ),
            locale: const Locale('en'),
            builder: (_, child) => RepaintBoundary(key: scene, child: child),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Scaffold(
              extendBody: true,
              body: flatBackdrop
                  ? ColoredBox(
                      color: brightness == Brightness.dark
                          ? Colors.black
                          : Colors.white,
                      child: const SizedBox.expand(),
                    )
                  : const CustomPaint(
                      painter: _Pattern(),
                      child: SizedBox.expand(),
                    ),
              bottomNavigationBar: SafeArea(
                top: false,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                  child: ListenableBuilder(
                    listenable: Listenable.merge([chrome, selected]),
                    builder: (_, _) => MornyeBottomBar(
                      collapsed: chrome.value,
                      destinations: const [
                        NavigationDestination(
                          icon: Icon(Icons.home),
                          label: 'Home',
                        ),
                        NavigationDestination(
                          icon: Icon(Icons.music_note),
                          label: 'Library',
                        ),
                        NavigationDestination(
                          icon: Icon(Icons.grid_view),
                          label: 'Repo',
                        ),
                        NavigationDestination(
                          icon: Icon(Icons.search),
                          label: 'Search',
                        ),
                      ],
                      selectedIndex: selected.value,
                      onSelected: (value) => selected.value = value,
                      onHome: () => selected.value = 0,
                      onSearch: () => selected.value = 3,
                      blurEnabled: true,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.runAsync(() async {
        await LiquidGlassWidgets.initialize(enablePerformanceMonitor: false);
        await MornyeMotionGlass.prepare();
        await ui.FragmentProgram.fromAsset(
          'assets/shaders/mornye_selection_mask.frag',
        );
      });
      await wait(600);
      expect(find.byType(MiniPlayer), findsOneWidget);
      final player = tester.state(find.byType(MiniPlayer));
      final prefix =
          '${foldOnly ? (full ? 'full_' : 'adaptive_') : ''}'
          '${brightness.name}_clarity_${(clarity * 100).round()}_outlines_$outlines';
      final lenses = find.byType(AdaptiveGlass).evaluate();
      expect(lenses, adaptiveChrome ? isEmpty : isNotEmpty);
      // The outlines setting lights the rim, scaled by each surface's
      // highlight; without it the rim is off.
      for (final lens in lenses) {
        final glass = lens.widget as AdaptiveGlass;
        final backdrop = lens
            .findAncestorWidgetOfExactType<MornyeLiquidBackdrop>()!;
        expect(glass.quality, GlassQuality.premium);
        final base = backdrop.interaction
            ? LiquidGlassSettings.ios27Indicator
            : MornyeLiquidBackdrop.material(brightness);
        final rim = outlines ? backdrop.highlightIntensity : 0.0;
        expect(glass.settings.rimLight, closeTo(base.rimLight * rim, 1e-9));
        expect(glass.settings.rimShade, closeTo(base.rimShade * rim, 1e-9));
        if (outlines) expect(glass.settings.rimLight, greaterThan(0));
      }
      await capture('${prefix}_expanded', reads: 1);
      if (foldOnly && adaptiveChrome) {
        // Compare idle and moving flags with the same geometry and backdrop.
        await pauseFold(true, 0);
        await capture('${prefix}_expanded_moving', reads: 1);
      }
      await pauseFold(true, 0.5);
      await capture('${prefix}_folding_half', reads: 3);
      fold().value = 1;
      await capture('${prefix}_compact', reads: 1);
      if (foldOnly && adaptiveChrome) {
        await pauseFold(false, 1);
        await capture('${prefix}_compact_moving', reads: 1);
      }
      await pauseFold(false, 0.5);
      await capture('${prefix}_reopening_half', reads: 3);
      fold().value = 0;
      if (foldOnly) continue;
      await tester.pump();
      Offset tab(String label) => tester.getCenter(
        find
            .descendant(
              of: find.byType(MornyeTabBar),
              matching: find.text(label),
            )
            .hitTestable(),
      );
      final home = tab('Home');
      final search = tab('Search');
      Rect capsule() => tester.getRect(
        find.descendant(
          of: find.byType(MornyeTabBar),
          matching: find.byType(MornyeGlass),
        ),
      );
      Map<String, Rect> foreground() => {
        for (final entry in const {
          'Home': Icons.home,
          'Library': Icons.music_note,
          'Repo': Icons.grid_view,
          'Search': Icons.search,
        }.entries) ...{
          '${entry.key}_icon': tester.getRect(
            find.descendant(
              of: find.byType(MornyeTabBar),
              matching: find.byIcon(entry.value),
            ),
          ),
          '${entry.key}_label': tester.getRect(
            find.descendant(
              of: find.byType(MornyeTabBar),
              matching: find.text(entry.key),
            ),
          ),
        },
      };
      List<double> bounds(Rect rect) => [
        rect.left,
        rect.top,
        rect.width,
        rect.height,
      ];
      final restingCapsule = capsule();
      final restingForeground = foreground();
      final touch = await tester.startGesture(home);
      try {
        await wait(320);
        await touch.moveTo(Offset.lerp(home, search, 0.5)!);
        await wait(100);
        final lens = find.byWidgetPredicate(
          (widget) => widget is MornyeLiquidBackdrop && widget.interaction,
        );
        for (
          var attempt = 0;
          tester.widget<MornyeLiquidBackdrop>(lens).progress < 1 &&
              attempt < 20;
          attempt++
        ) {
          await wait(100);
        }
        expect(tester.widget<MornyeLiquidBackdrop>(lens).progress, 1);
        final heldCapsule = capsule();
        expect(heldCapsule.width, closeTo(restingCapsule.width * 1.025, 0.01));
        expect(heldCapsule.height, closeTo(restingCapsule.height * 1.06, 0.01));
        expect(foreground(), restingForeground);
        double? barRefractionDepth;
        if (!adaptiveChrome) {
          final glass = tester.widget<MornyeLiquidBackdrop>(
            find.descendant(
              of: find.byType(MornyeTabBar),
              matching: find.byWidgetPredicate(
                (widget) =>
                    widget is MornyeLiquidBackdrop && !widget.interaction,
              ),
            ),
          );
          barRefractionDepth = glass.refractionDepth;
          expect(barRefractionDepth, closeTo(0.60, 0.001));
        }
        await capture(
          '${prefix}_held_halfway',
          // The held selection lens refracts the bar, so it reads alone.
          reads: 2,
          heldSelection: true,
          details: {
            'restingCapsule': bounds(restingCapsule),
            'heldCapsule': bounds(heldCapsule),
            'fixedForegroundBounds': {
              for (final entry in restingForeground.entries)
                entry.key: bounds(entry.value),
            },
            'heldRefractionDepth': ?barRefractionDepth,
          },
        );
      } finally {
        await touch.cancel();
      }
      await wait(300);
      // Live emulator frames can lag behind the release animation's duration.
      for (
        var attempt = 0;
        capsule() != restingCapsule && attempt < 20;
        attempt++
      ) {
        await wait(100);
        await tester.pump();
      }
      expect(capsule(), restingCapsule);
      expect(foreground(), restingForeground);
      expect(tester.state(find.byType(MiniPlayer)), same(player));
      expect(tester.takeException(), isNull);
    }
    final report = binding.reportData ??= <String, dynamic>{};
    report['screenshots'] = [
      if (report['screenshots'] case final List<Object?> existing) ...existing,
      ...screenshots,
    ];
    report['mornye_glass_visual'] = {
      'scope':
          'Production MornyeBottomBar/MiniPlayer over '
          '${flatBackdrop ? 'flat light/dark surfaces' : 'generated stripes/grid'}; '
          'paused in-memory playback and settings, no persistent data or network.',
      'captureSurface': 'Flutter scene repaint boundary, visual-only.',
      'halfPose':
          'Production animation controller stopped at linear progress 0.5.',
      'physicalSize': [
        tester.view.physicalSize.width,
        tester.view.physicalSize.height,
      ],
      'devicePixelRatio': tester.view.devicePixelRatio,
      'poses': poses,
    };
  });
}

class _Pattern extends CustomPainter {
  const _Pattern();

  @override
  void paint(Canvas canvas, Size size) {
    const colors = [Colors.deepPurple, Colors.cyan, Colors.amber, Colors.pink];
    canvas.drawRect(
      Offset.zero & size,
      Paint()..color = const Color(0xff102038),
    );
    for (var y = 0.0; y < size.height; y += 48) {
      for (var x = 0.0; x < size.width; x += 48) {
        final color = colors[((x + y) / 48).toInt() % colors.length];
        canvas.drawRect(
          Rect.fromLTWH(x, y, 47, 47),
          Paint()..color = color.withValues(alpha: 0.65),
        );
        canvas.drawRect(
          Rect.fromLTWH(x, y + 16, 47, 4),
          Paint()..color = Colors.white.withValues(alpha: 0.5),
        );
      }
    }
  }

  @override
  bool shouldRepaint(_Pattern oldDelegate) => false;
}
