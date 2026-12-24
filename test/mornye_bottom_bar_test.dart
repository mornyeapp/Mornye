import 'dart:ui' as ui;

import 'package:audio_service/audio_service.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart'
    show AdaptiveGlass, GlassBackdropGroup;
import 'package:mornye/widgets/mornye_selection_pill.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/models/theme_settings.dart';
import 'package:mornye/providers/music_player_provider.dart';
import 'package:mornye/providers/runtime_profile_provider.dart';
import 'package:mornye/providers/theme_provider.dart';
import 'package:mornye/screens/settings/settings_tab.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/nav_bar_inset.dart';
import 'package:mornye/widgets/album_detail_header.dart';
import 'package:mornye/widgets/collection_scaffold.dart';
import 'package:mornye/widgets/mini_player.dart';
import 'package:mornye/widgets/mornye_artist_header.dart';
import 'package:mornye/widgets/mornye_bottom_bar.dart';
import 'package:mornye/widgets/mornye_chrome.dart';
import 'package:mornye/widgets/mornye_glass_press.dart';
import 'package:mornye/widgets/mornye_liquid_backdrop.dart';
import 'package:mornye/widgets/overflow_marquee.dart';
import 'package:mornye/widgets/player_track_swipe.dart';

import 'support/tooltip_finder.dart';

void main() {
  late MornyeChromeController chrome;
  late ScrollController scroll;
  late int searches;
  final capture = GlobalKey();

  setUp(() {
    chrome = MornyeChromeController();
    scroll = ScrollController();
    searches = 0;
  });
  tearDown(() {
    chrome.dispose();
    scroll.dispose();
  });

  Future<void> pumpShell(
    WidgetTester tester, {
    bool withPlayer = true,
    bool blur = false,
    bool liquidGlass = true,
    bool? lowEnd,
    bool fullLiquidGlass = false,
    Brightness brightness = Brightness.light,
    Color? backdrop,
    Color? chromeSurface,
    Widget? body,
    double glassClarity = 0.75,
    ValueNotifier<int>? activeTab,
  }) async {
    tester.view.physicalSize = const Size(393, 760);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    SharedPreferences.setMockInitialValues({
      kMornyeFullLiquidGlassKey: fullLiquidGlass,
    });
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          currentMediaItemProvider.overrideWithBuild(
            (ref, notifier) => Stream.value(
              withPlayer
                  ? const MediaItem(
                      id: 'track',
                      title: 'A song',
                      artist: 'Artist',
                    )
                  : null,
            ),
          ),
          playbackStateProvider.overrideWith((ref) => const Stream.empty()),
          lowEndDeviceProvider.overrideWithValue(lowEnd ?? !blur),
          backdropBlurEnabledProvider.overrideWithValue(
            blur && liquidGlass && lowEnd != true,
          ),
          deviceSupportsLiquidGlassProvider.overrideWithValue(liquidGlass),
        ],
        child: MaterialApp(
          theme: MornyeTheme.build(
            brightness,
            chromeSurface: chromeSurface,
            glassClarity: glassClarity,
          ),
          builder: (_, child) => RepaintBoundary(key: capture, child: child),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            backgroundColor: backdrop,
            extendBody: true,
            body: NotificationListener<ScrollNotification>(
              onNotification: chrome.handleScroll,
              child:
                  body ??
                  ListView.builder(
                    controller: scroll,
                    itemExtent: 60,
                    itemCount: 50,
                    itemBuilder: (_, index) => Text('Row $index'),
                  ),
            ),
            bottomNavigationBar: ListenableBuilder(
              listenable: Listenable.merge([chrome, ?activeTab]),
              builder: (_, _) => MornyeBottomBar(
                collapsed: chrome.value,
                destinations: const [
                  NavigationDestination(icon: Icon(Icons.home), label: 'Home'),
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
                selectedIndex: activeTab?.value ?? 0,
                onSelected: (index) {
                  activeTab?.value = index;
                  chrome.expand();
                },
                onHome: () {
                  activeTab?.value = 0;
                  chrome.expand();
                },
                onSearch: () {
                  searches++;
                  activeTab?.value = 3;
                },
                blurEnabled: blur,
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  const albumBlue = Color(0xff464566);

  for (final withPlayer in [true, false]) {
    testWidgets(
      'frosted capsules share the bar blur at rest (player: $withPlayer)',
      (tester) async {
        await pumpShell(
          tester,
          blur: true,
          liquidGlass: false,
          fullLiquidGlass: true,
          withPlayer: withPlayer,
        );
        List<BackdropKey?> filterKeys() => tester
            .renderObjectList<RenderBackdropFilter>(
              find.descendant(
                of: find.byType(MornyeBottomBar),
                matching: find.byType(BackdropFilter),
              ),
            )
            .map((filter) => filter.backdropKey)
            .toList();

        final expanded = filterKeys();
        final shared = expanded.first;
        expect(shared, isNotNull);
        expect(expanded, hasLength(withPlayer ? 2 : 1));
        expect(expanded, everyElement(same(shared)));

        for (final collapsed in [true, false]) {
          chrome.value = collapsed;
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 190));
          // Only the search circle crosses the tabs and needs a separate read.
          final moving = filterKeys();
          expect(moving, hasLength(expanded.length + 1));
          expect(moving.where((key) => key == null), hasLength(1));
          await tester.pumpAndSettle();
          final resting = filterKeys();
          expect(resting, hasLength(expanded.length + (collapsed ? 1 : 0)));
          expect(resting, everyElement(same(shared)));
          expect(moving.whereType<BackdropKey>(), everyElement(same(shared)));
        }
        expect(tester.takeException(), isNull);
      },
    );

    for (final (profile, lowEnd, liquidGlass, platforms) in [
      ('flagship', false, true, {TargetPlatform.android, TargetPlatform.iOS}),
      ('midrange', false, false, {TargetPlatform.android}),
      ('low end', true, false, {TargetPlatform.android}),
    ]) {
      for (final full in [false, true]) {
        testWidgets(
          'glass groups backdrop reads through a fold ($profile, full: $full, player: $withPlayer)',
          (tester) async {
            MornyeGlass.debugShaderFilterSupport = true;
            addTearDown(() => MornyeGlass.debugShaderFilterSupport = null);
            await pumpShell(
              tester,
              blur: true,
              withPlayer: withPlayer,
              lowEnd: lowEnd,
              liquidGlass: liquidGlass,
              fullLiquidGlass: full,
            );
            // Every lens of the bar sits in a backdrop group, and lenses with the
            // same key share one read.
            List<Element> lenses() => find
                .descendant(
                  of: find.byType(MornyeBottomBar),
                  matching: find.byType(AdaptiveGlass),
                )
                .evaluate()
                .toList();
            List<BackdropKey> keys(List<Element> lenses) => [
              for (final lens in lenses) GlassBackdropGroup.keyOf(lens)!,
            ];

            final adaptiveBlur = !full;
            List<BackdropKey> backdropKeys() {
              if (!adaptiveBlur) return keys(lenses());
              expect(lenses(), isEmpty);
              return tester
                  .renderObjectList<RenderBackdropFilter>(
                    find.descendant(
                      of: find.byType(MornyeBottomBar),
                      matching: find.byType(BackdropFilter),
                    ),
                  )
                  .map((filter) => filter.backdropKey!)
                  .toList();
            }

            final swipeRegion = find.byType(PlayerTrackSwipeRegion).first;
            final playerContent = withPlayer
                ? tester.element(swipeRegion)
                : null;
            final expanded = backdropKeys();
            expect(expanded, hasLength(withPlayer ? 2 : 1));
            expect(expanded.toSet(), hasLength(1));
            // At the default clarity the bar and the player are the material's
            // own glass, not a tint of the app's.
            for (final lens in lenses()) {
              final settings = (lens.widget as AdaptiveGlass).settings;
              final material = MornyeLiquidBackdrop.material(
                Theme.of(lens).brightness,
              );
              expect(settings.glassColor, material.glassColor);
              expect(settings.bodyMode, material.bodyMode);
              expect(settings.frost, material.frost);
            }

            chrome.value = true;
            await tester.pump();
            await tester.pump(const Duration(milliseconds: 190));
            final folding = lenses();
            void expectMovingPasses() {
              if (withPlayer) {
                expect(tester.element(swipeRegion), same(playerContent));
              }
              final movingKeys = backdropKeys();
              expect(movingKeys, hasLength(withPlayer ? 3 : 2));
              expect(movingKeys.toSet(), hasLength(withPlayer ? 3 : 2));
              expect(movingKeys.where(expanded.contains), hasLength(1));
            }

            expectMovingPasses();

            await tester.pumpAndSettle();
            final resting = backdropKeys();
            expect(resting, hasLength(withPlayer ? 3 : 2));
            expect(resting.toSet(), expanded.toSet());
            if (withPlayer) {
              expect(tester.element(swipeRegion), same(playerContent));
            }
            if (!adaptiveBlur) {
              // Switching groups reparents the search lens.
              expect(
                lenses().where(folding.contains),
                hasLength(withPlayer ? 2 : 1),
              );
            }

            chrome.expand();
            await tester.pump();
            await tester.pump(const Duration(milliseconds: 190));
            expectMovingPasses();
            await tester.pumpAndSettle();
            expect(backdropKeys(), expanded);
            expect(tester.takeException(), isNull);
          },
          variant: TargetPlatformVariant(platforms),
        );
      }
    }
  }

  for (final full in [false, true]) {
    testWidgets(
      'pressing a tab updates only the active glass effects (full: $full)',
      (tester) async {
        MornyeGlass.debugShaderFilterSupport = true;
        debugSelectionLensSupported = true;
        addTearDown(() {
          MornyeGlass.debugShaderFilterSupport = null;
          debugSelectionLensSupported = null;
        });
        await pumpShell(tester, blur: true, fullLiquidGlass: full);
        final glass = find.descendant(
          of: find.byType(MornyeTabBar),
          matching: find.byType(MornyeGlass),
        );
        final rest = tester.getTopLeft(glass);
        final gesture = await tester.startGesture(
          tester.getCenter(find.text('Home')),
        );
        await tester.pump();
        final initial = tester.widget<MornyeGlass>(glass);
        final capsule = tester
            .element(glass)
            .findAncestorRenderObjectOfType<RenderRepaintBoundary>()!;
        final shadow = capsule.debugLayer!.firstChild;
        await tester.pump(const Duration(milliseconds: 80));
        final pressed = tester.widget<MornyeGlass>(glass);
        expect(tester.getTopLeft(glass).dy, lessThan(rest.dy));
        if (full) {
          expect(pressed.refractionDepth, greaterThan(initial.refractionDepth));
        } else {
          expect(pressed, same(initial));
          expect(shadow, isA<PictureLayer>());
          expect(capsule.debugLayer!.firstChild, same(shadow));
        }
        await gesture.up();
        await tester.pumpAndSettle();
        expect(tester.getTopLeft(glass), rest);
      },
      variant: TargetPlatformVariant.only(TargetPlatform.android),
    );
  }

  testWidgets(
    'a flat phone bar lifts the selection and honours full glass in place',
    (tester) async {
      MornyeGlass.debugShaderFilterSupport = true;
      debugSelectionLensSupported = true;
      addTearDown(() {
        MornyeGlass.debugShaderFilterSupport = null;
        debugSelectionLensSupported = null;
      });
      await pumpShell(tester, lowEnd: true, liquidGlass: false);
      final bar = find.byType(MornyeBottomBar);
      final player = tester.state(find.byType(MiniPlayer));
      final lenses = find.descendant(
        of: bar,
        matching: find.byType(AdaptiveGlass),
      );
      final filters = find.descendant(
        of: bar,
        matching: find.byType(BackdropFilter),
      );
      final capsule = find.descendant(
        of: find.byType(MornyeTabBar),
        matching: find.byType(MornyeGlass),
      );
      final rest = tester.getRect(capsule);
      expect(lenses, findsNothing);
      expect(filters, findsNothing);
      final gesture = await tester.startGesture(
        tester.getCenter(find.text('Home')),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(tester.getTopLeft(capsule).dy, lessThan(rest.top));
      expect(lenses, findsNothing);
      expect(filters, findsNothing);
      await gesture.up();
      await tester.pumpAndSettle();
      final theme = ProviderScope.containerOf(
        tester.element(bar),
      ).read(themeProvider.notifier);
      await theme.setMornyeFullLiquidGlass(true);
      await tester.pumpAndSettle();
      expect(lenses, findsNWidgets(2));
      expect(tester.getRect(capsule), rest);
      expect(tester.state(find.byType(MiniPlayer)), same(player));
      await theme.setMornyeFullLiquidGlass(false);
      await tester.pumpAndSettle();
      expect(lenses, findsNothing);
      expect(filters, findsNothing);
    },
    variant: TargetPlatformVariant.only(TargetPlatform.android),
  );

  testWidgets(
    'full phone glass applies immediately without replacing the player',
    (tester) async {
      MornyeGlass.debugShaderFilterSupport = true;
      addTearDown(() => MornyeGlass.debugShaderFilterSupport = null);
      await pumpShell(tester, blur: true, lowEnd: true, liquidGlass: false);
      final bar = find.byType(MornyeBottomBar);
      final player = tester.state(find.byType(MiniPlayer));
      final lenses = find.descendant(
        of: bar,
        matching: find.byType(AdaptiveGlass),
      );
      final theme = ProviderScope.containerOf(
        tester.element(bar),
      ).read(themeProvider.notifier);
      expect(lenses, findsNothing);
      await theme.setMornyeFullLiquidGlass(true);
      await tester.pumpAndSettle();
      expect(lenses, findsNWidgets(2));
      expect(tester.state(find.byType(MiniPlayer)), same(player));
      await theme.setMornyeFullLiquidGlass(false);
      await tester.pumpAndSettle();
      expect(lenses, findsNothing);
      expect(tester.state(find.byType(MiniPlayer)), same(player));
    },
    variant: TargetPlatformVariant.only(TargetPlatform.android),
  );

  for (final liquidGlass in [false, true]) {
    testWidgets(
      'navbar keeps its backdrop blurred throughout motion (liquid: $liquidGlass)',
      (tester) async {
        await pumpShell(
          tester,
          blur: true,
          liquidGlass: liquidGlass,
          brightness: Brightness.dark,
          glassClarity: 1,
          body: const SizedBox.expand(
            child: CustomPaint(painter: _StripedBackdrop()),
          ),
        );

        Future<void> expectBlur(Offset center, String phase) async {
          final variation = await tester.runAsync(() async {
            final boundary = tester.renderObject<RenderRepaintBoundary>(
              find.byKey(capture),
            );
            final image = await boundary.toImage();
            final bytes = (await image.toByteData(
              format: ui.ImageByteFormat.rawRgba,
            ))!;
            final values = <int>[];
            for (var x = -9; x <= 9; x++) {
              final offset =
                  (center.dy.floor() * image.width + center.dx.floor() + x) * 4;
              values.add(bytes.getUint8(offset));
            }
            image.dispose();
            values.sort();
            return values.last - values.first;
          });
          expect(variation, lessThan(20), reason: phase);
        }

        const capsuleSample = Offset(196, 745);
        await expectBlur(capsuleSample, 'Expanded capsule');
        final gesture = await tester.startGesture(
          tester.getCenter(find.text('Home').first),
        );
        // Short of the sample: the dark selection well's edge is a step of
        // its own, which is not the backdrop showing through.
        await gesture.moveBy(const Offset(60, 0));
        await tester.pump(const Duration(milliseconds: 100));
        await expectBlur(capsuleSample, 'Dragging the selected tab');
        await gesture.up();
        await tester.pumpAndSettle();

        for (final collapsed in [true, false]) {
          chrome.value = collapsed;
          await tester.pump();
          if (collapsed) {
            await tester.pump(const Duration(milliseconds: 190));
            // The bar has narrowed past the middle by now.
            await expectBlur(
              tester.getCenter(
                    find.byKey(const ValueKey('mornye-compact-leading')),
                  ) +
                  const Offset(0, 18),
              'Bar halfway to collapsed=$collapsed',
            );
          }
          // Sample below the icons once the growing circles are large enough to
          // expose their backdrop; the page stripes must stay blurred while moving.
          await tester.pump(const Duration(milliseconds: 95));
          for (final key in [
            'mornye-compact-leading',
            'mornye-compact-search',
          ]) {
            final center = tester.getCenter(find.byKey(ValueKey(key)));
            // Just under the icon: a fast circle is squashed along its travel.
            await expectBlur(
              center + const Offset(0, 14),
              '$key moving to collapsed=$collapsed',
            );
          }
          if (!collapsed) {
            await tester.pump(const Duration(milliseconds: 95));
            await expectBlur(
              capsuleSample,
              'Capsule halfway to collapsed=$collapsed',
            );
          }
          await tester.pumpAndSettle();
        }
        expect(tester.takeException(), isNull);
      },
    );
  }

  for (final blur in [false, true]) {
    testWidgets('active edge icons and tabs stay synchronized (glass: $blur)', (
      tester,
    ) async {
      final activeTab = ValueNotifier(0);
      addTearDown(activeTab.dispose);
      await pumpShell(
        tester,
        blur: blur,
        activeTab: activeTab,
        brightness: Brightness.dark,
      );
      final scheme = MornyeTheme.build(Brightness.dark).colorScheme;
      final primary = scheme.primary;
      Color? iconColor(String key, IconData data) {
        final icon = find.descendant(
          of: find.byKey(ValueKey(key)),
          matching: find.byIcon(data),
        );
        return IconTheme.of(tester.element(icon)).color;
      }

      for (final (index, label) in [
        (1, 'Library'),
        (2, 'Repo'),
        (3, 'Search'),
        (0, 'Home'),
      ]) {
        await tester.tapAt(
          tester.getCenter(
            find
                .descendant(
                  of: find.byType(MornyeTabBar),
                  matching: find.text(label),
                )
                .first,
          ),
        );
        // The hidden button should already match the active tab when the
        // next scroll starts, even if the selection pill is still moving.
        await tester.pump();
        expect(
          iconColor('mornye-compact-search', Icons.search),
          index == 3 ? primary : scheme.onSurface,
        );
        await tester.pumpAndSettle();
        expect(activeTab.value, index);
        final tabIcons = find.descendant(
          of: find.byType(MornyeTabBar),
          matching: find.byIcon(Icons.home),
        );
        // Edge icons stay in the glass bar's selected/unselected layers at
        // rest, so the pill can reveal their red state during a held drag.
        for (final icon in tabIcons.evaluate()) {
          for (final opacity in tester.widgetList<Opacity>(
            find.ancestor(
              of: find.byElementPredicate((e) => e == icon),
              matching: find.byType(Opacity),
            ),
          )) {
            expect(opacity.opacity, 1);
          }
        }
        expect(
          iconColor('mornye-compact-leading', switch (index) {
            1 => Icons.music_note,
            2 => Icons.grid_view,
            _ => Icons.home,
          }),
          index == 3 ? scheme.onSurface : primary,
        );
        expect(
          iconColor('mornye-compact-search', Icons.search),
          index == 3 ? primary : scheme.onSurface,
        );
        final movingIcon = switch (index) {
          1 => Icons.music_note,
          2 => Icons.grid_view,
          _ => Icons.home,
        };
        final leading = find.byKey(const ValueKey('mornye-compact-leading'));
        final origin = tester.getCenter(
          find.descendant(of: leading, matching: find.byIcon(movingIcon)),
        );
        final originalTabIcon = find
            .descendant(
              of: find.byType(MornyeTabBar),
              matching: find.byIcon(movingIcon),
            )
            .first;
        expect(
          (origin - tester.getCenter(originalTabIcon)).distance,
          lessThan(0.5),
        );
        chrome.value = true;
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));
        expect(
          tester
              .widget<MornyeTabBar>(find.byType(MornyeTabBar))
              .hiddenIconIndices,
          {index == 3 ? 0 : index, 3},
        );
        await tester.pumpAndSettle();
        expect(
          iconColor('mornye-compact-leading', movingIcon),
          index == 3 ? scheme.onSurface : primary,
        );
        expect(
          iconColor('mornye-compact-search', Icons.search),
          index == 3 ? primary : scheme.onSurface,
        );
        expect(
          tester.widget<IconButton>(leading).tooltip,
          index == 3 ? 'Home' : label,
        );
        await tester.tap(leading);
        await tester.pumpAndSettle();
        expect(activeTab.value, index == 3 ? 0 : index);
        expect(chrome.value, isFalse);
        activeTab.value = index;
        chrome.expand();
        await tester.pumpAndSettle();
        expect(
          tester.widget<MornyeTabBar>(find.byType(MornyeTabBar)).selectedIndex,
          index,
        );
      }
    });

    testWidgets(
      'edge icons travel continuously without fading (glass: $blur)',
      (tester) async {
        await pumpShell(tester, blur: blur);
        final homeButton = find.byKey(const ValueKey('mornye-compact-leading'));
        final icon = find.descendant(
          of: homeButton,
          matching: find.byIcon(Icons.home),
        );
        final element = tester.element(icon);
        final tabIcon = find
            .descendant(
              of: find.byType(MornyeTabBar),
              matching: find.byIcon(Icons.home),
            )
            .first;
        final start = tester.getCenter(icon);
        expect((start - tester.getCenter(tabIcon)).distance, lessThan(0.5));
        chrome.value = true;
        await tester.pump();
        var previous = start;
        for (var frame = 0; frame < 12; frame++) {
          await tester.pump(const Duration(milliseconds: 16));
          expect(tester.element(icon), same(element));
          for (final opacity in tester.widgetList<Opacity>(
            find.ancestor(of: icon, matching: find.byType(Opacity)),
          )) {
            expect(opacity.opacity, 1);
          }
          final center = tester.getCenter(icon);
          expect((center - previous).distance, lessThan(8));
          previous = center;
        }
        expect(previous.dx, lessThan(start.dx));
        chrome.expand();
        await tester.pumpAndSettle();
        expect(tester.element(icon), same(element));
        expect((tester.getCenter(icon) - start).distance, lessThan(0.5));
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'Search joins full tabs and separates when compact (glass: $blur)',
      (tester) async {
        await pumpShell(tester, blur: blur);
        final tabs = find.byType(MornyeTabBar);
        final search = find.byKey(const ValueKey('mornye-compact-search'));
        final repo = find
            .descendant(of: tabs, matching: find.text('Repo'))
            .first;
        expect(tester.widget<MornyeTabBar>(tabs).destinations, hasLength(4));
        final searchLabel = find
            .descendant(of: tabs, matching: find.text('Search'))
            .first;
        expect(
          find.descendant(of: tabs, matching: find.text('Search')),
          findsWidgets,
        );
        expect(
          find.descendant(of: tabs, matching: find.text('Settings')),
          findsNothing,
        );
        expect(
          tester.getCenter(search).dx,
          greaterThan(tester.getCenter(repo).dx),
        );
        expect(
          tester.getSize(tabs).width,
          tester.getSize(find.byType(MornyeBottomBar)).width,
        );
        final searchIcon = find
            .descendant(of: tabs, matching: find.byIcon(Icons.search))
            .first;
        expect(
          (tester.getCenter(search) - tester.getCenter(searchIcon)).distance,
          lessThan(0.5),
        );
        // The glass renderer paints the labels under a gesture overlay.
        await tester.tapAt(tester.getCenter(searchLabel));
        await tester.pumpAndSettle();
        expect(searches, 1);
        chrome.value = true;
        await tester.pumpAndSettle();
        expect(tester.getSize(search), const Size(52, 52));
        await tester.tap(search);
        expect(searches, 2);
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets('a tab switch keeps the player as made', (tester) async {
    final activeTab = ValueNotifier(0);
    addTearDown(activeTab.dispose);
    await pumpShell(tester, activeTab: activeTab);
    final player = tester.widget<MiniPlayer>(find.byType(MiniPlayer));
    activeTab.value = 1;
    await tester.pumpAndSettle();
    expect(
      tester.widget<MornyeBottomBar>(find.byType(MornyeBottomBar)),
      isA<MornyeBottomBar>().having((bar) => bar.selectedIndex, 'tab', 1),
    );
    expect(tester.widget(find.byType(MiniPlayer)), same(player));

    // The fold still makes the compact player.
    chrome.value = true;
    await tester.pumpAndSettle();
    expect(tester.widget<MiniPlayer>(find.byType(MiniPlayer)).compact, isTrue);
    expect(tester.takeException(), isNull);
  });

  for (final withPlayer in [false, true]) {
    testWidgets('compact transition has no height jump (player: $withPlayer)', (
      tester,
    ) async {
      await pumpShell(tester, withPlayer: withPlayer);
      final bar = find.byType(MornyeBottomBar);
      var previousHeight = tester.getSize(bar).height;
      final playerState = withPlayer
          ? tester.state(find.byType(MiniPlayer))
          : null;
      chrome.value = true;
      await tester.pump();
      Offset? firstHomeCenter;
      for (var frame = 0; frame < 25; frame++) {
        await tester.pump(const Duration(milliseconds: 16));
        final height = tester.getSize(bar).height;
        expect(height, lessThanOrEqualTo(previousHeight + 0.01));
        previousHeight = height;
        firstHomeCenter ??= tester.getCenter(
          find.byKey(const ValueKey('mornye-compact-leading')),
        );
      }
      final homeCenter = tester.getCenter(
        find.byKey(const ValueKey('mornye-compact-leading')),
      );
      expect((homeCenter.dy - firstHomeCenter!.dy).abs(), lessThan(20));
      expect(findByTooltip('Home').hitTestable(), findsOneWidget);
      expect(findByTooltip('Search').hitTestable(), findsOneWidget);
      if (withPlayer) {
        expect(tester.state(find.byType(MiniPlayer)), same(playerState));
      }
      chrome.expand();
      await tester.pump();
      for (var frame = 0; frame < 25; frame++) {
        await tester.pump(const Duration(milliseconds: 16));
        final height = tester.getSize(bar).height;
        expect(height, greaterThanOrEqualTo(previousHeight - 0.01));
        previousHeight = height;
      }
      expect(tester.takeException(), isNull);
    });
  }

  for (final brightness in Brightness.values) {
    for (final clarity in [0.0, 0.75, 1.0]) {
      for (final backdrop in [
        Colors.white,
        Colors.black,
        if (brightness == Brightness.dark) albumBlue,
      ]) {
        testWidgets(
          'floating glass stays legible in $brightness over $backdrop (clarity: $clarity)',
          (tester) async {
            await pumpShell(
              tester,
              blur: true,
              brightness: brightness,
              glassClarity: clarity,
              backdrop: backdrop,
              chromeSurface: backdrop == albumBlue ? albumBlue : null,
            );
            final artist = find.text('Artist');
            final libraryIcon = find
                .descendant(
                  of: find.byType(MornyeTabBar),
                  matching: find.byIcon(Icons.music_note),
                )
                .first;
            final artistRect = tester.getRect(artist);
            final iconRect = tester.getRect(libraryIcon);
            final foregrounds = [
              tester.widget<Text>(artist).style!.color!,
              IconTheme.of(tester.element(libraryIcon)).color!,
            ];
            final samples = [
              Offset(artistRect.left + 8, artistRect.bottom + 2),
              Offset(iconRect.right + 8, iconRect.center.dy),
            ];
            final backgrounds = await tester.runAsync(() async {
              final boundary = tester.renderObject<RenderRepaintBoundary>(
                find.byKey(capture),
              );
              final image = await boundary.toImage();
              final bytes = (await image.toByteData(
                format: ui.ImageByteFormat.rawRgba,
              ))!;
              final colors = <Color>[];
              for (final point in samples) {
                final offset =
                    (point.dy.floor() * image.width + point.dx.floor()) * 4;
                colors.add(
                  Color.fromARGB(
                    bytes.getUint8(offset + 3),
                    bytes.getUint8(offset),
                    bytes.getUint8(offset + 1),
                    bytes.getUint8(offset + 2),
                  ),
                );
              }
              image.dispose();
              return colors;
            });
            for (var index = 0; index < foregrounds.length; index++) {
              if (backdrop == albumBlue) {
                final glass = HSLColor.fromColor(backgrounds![index]);
                final page = HSLColor.fromColor(albumBlue);
                expect(glass.hue, closeTo(page.hue, 8));
                expect(glass.saturation, greaterThan(page.saturation * 0.7));
              }
              final luminances = [
                foregrounds[index].computeLuminance(),
                backgrounds![index].computeLuminance(),
              ]..sort();
              final contrast =
                  (luminances.last + 0.05) / (luminances.first + 0.05);
              expect(
                contrast,
                greaterThanOrEqualTo(index == 0 ? 4.5 : 3),
                reason: index == 0 ? 'Mini-player artist' : 'Inactive tab icon',
              );
            }
            expect(tester.takeException(), isNull);
          },
        );
      }
    }
  }

  testWidgets('a fold moves the compact buttons without making them again', (
    tester,
  ) async {
    await pumpShell(tester);
    await tester.drag(find.byType(ListView), const Offset(0, -240));
    await tester.pump();
    expect(chrome.value, isTrue);
    await tester.pump(const Duration(milliseconds: 16));
    final buttons = [
      find.byKey(const ValueKey('mornye-compact-leading')),
      find.byKey(const ValueKey('mornye-compact-search')),
    ];
    final made = <Widget>{};
    final controls = <Widget>{};
    for (var i = 0; i < 20; i++) {
      await tester.pump(const Duration(milliseconds: 16));
      for (final button in buttons) {
        made.add(tester.widget(button));
        controls.add(
          tester.widget(
            find.ancestor(of: button, matching: find.byType(MornyeGlassPress)),
          ),
        );
      }
    }
    expect(made, hasLength(2));
    expect(
      controls.length,
      lessThanOrEqualTo(4),
      reason: 'Only the handoff from the tab glass changes the controls',
    );
    await tester.pumpAndSettle();

    // The kept buttons still act.
    await tester.tap(buttons.last);
    await tester.pumpAndSettle();
    expect(searches, 1);
    expect(tester.takeException(), isNull);
  });

  testWidgets('downward scroll folds the tabs without replacing the player', (
    tester,
  ) async {
    await pumpShell(tester);
    final playerState = tester.state(find.byType(MiniPlayer));
    final expandedHeight = tester.getSize(find.byType(MornyeBottomBar)).height;
    await tester.drag(find.byType(ListView), const Offset(0, -240));
    await tester.pumpAndSettle();
    expect(chrome.value, isTrue);
    expect(tester.state(find.byType(MiniPlayer)), same(playerState));
    expect(tester.widget<MiniPlayer>(find.byType(MiniPlayer)).compact, isTrue);
    expect(
      tester.getSize(find.byType(MornyeBottomBar)).height,
      lessThan(expandedHeight - 60),
    );
    expect(findByTooltip('Next track'), findsNothing);
    await tester.tap(findByTooltip('Home'));
    await tester.pumpAndSettle();
    expect(chrome.value, isFalse);
    expect(tester.getSize(find.byType(MornyeBottomBar)).height, expandedHeight);
    expect(tester.takeException(), isNull);
  });

  testWidgets('hidden tabs rest while the compact glass keeps settling', (
    tester,
  ) async {
    await pumpShell(tester, blur: true);
    chrome.value = true;
    await tester.pump();
    for (
      var i = 0;
      i < 40 && find.byType(MornyeTabBar).evaluate().isNotEmpty;
      i++
    ) {
      await tester.pump(const Duration(milliseconds: 16));
    }
    expect(find.byType(MornyeTabBar), findsNothing);
    final hidden = find.descendant(
      of: find.byType(MornyeTabBar, skipOffstage: false),
      matching: find.byType(MornyeGlass, skipOffstage: false),
      skipOffstage: false,
    );
    final search = find.descendant(
      of: find.ancestor(
        of: find.byKey(const ValueKey('mornye-compact-search')),
        matching: find.byType(MornyeGlassPress),
      ),
      matching: find.byType(MornyeGlass),
    );
    final tabs = tester.widget(hidden);
    final corner = tester.getTopLeft(search);
    await tester.pump(const Duration(milliseconds: 48));
    expect(tester.getTopLeft(search), isNot(corner));
    expect(tester.widget(hidden), same(tabs));
    // The buttons should finish settling within another third of a second.
    final frames = await tester.pumpAndSettle(
      const Duration(microseconds: 8333),
    );
    expect(frames, lessThanOrEqualTo(40));
    chrome.expand();
    await tester.pumpAndSettle();
    expect(find.byType(MornyeTabBar), findsOneWidget);
  });

  testWidgets(
    'collapse keeps the player and tab contents out of frame rebuilds',
    (tester) async {
      await pumpShell(tester);
      var tabBuilds = 0;
      var playerBuilds = 0;
      var marqueeBuilds = 0;
      final previous = debugOnRebuildDirtyWidget;
      debugOnRebuildDirtyWidget = (element, builtOnce) {
        previous?.call(element, builtOnce);
        if (element.widget is MornyeTabBar) tabBuilds++;
        if (element.widget is MiniPlayer) playerBuilds++;
        if (element.widget is OverflowMarquee) marqueeBuilds++;
      };
      addTearDown(() => debugOnRebuildDirtyWidget = previous);
      chrome.value = true;
      await tester.pump();
      expect(find.byType(OverflowMarquee), findsNWidgets(2));
      final compactBuilds = marqueeBuilds;
      for (var frame = 0; frame < 25; frame++) {
        await tester.pump(const Duration(milliseconds: 16));
      }
      expect(
        marqueeBuilds,
        compactBuilds,
        reason: 'The changing width only lays out the title and artist',
      );
      expect(
        tabBuilds,
        lessThanOrEqualTo(2),
        reason: 'Only the wrapper geometry animates each frame',
      );
      expect(
        playerBuilds,
        lessThanOrEqualTo(2),
        reason:
            'The player rebuilds for compact mode, not for every animation tick',
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('folding chrome updates the spacer without rebuilding Settings', (
    tester,
  ) async {
    await pumpShell(tester, body: const SettingsTab(), blur: true);
    var settingsBuilds = 0;
    var spacerBuilds = 0;
    final previous = debugOnRebuildDirtyWidget;
    debugOnRebuildDirtyWidget = (element, builtOnce) {
      previous?.call(element, builtOnce);
      if (element.widget is SettingsTab) settingsBuilds++;
      if (element.widget is NavBarSliverSpacer) spacerBuilds++;
    };
    addTearDown(() => debugOnRebuildDirtyWidget = previous);

    for (final collapsed in [true, false]) {
      chrome.value = collapsed;
      await tester.pump();
      for (var frame = 0; frame < 25; frame++) {
        await tester.pump(const Duration(milliseconds: 16));
      }
    }

    expect(settingsBuilds, 0);
    expect(spacerBuilds, greaterThan(20));
    expect(tester.takeException(), isNull);
  });

  for (final artist in [true, false]) {
    testWidgets('folding chrome isolates header insets (artist: $artist)', (
      tester,
    ) async {
      var pageBuilds = 0;
      await pumpShell(
        tester,
        body: Builder(
          builder: (context) {
            pageBuilds++;
            final tracks = SliverFixedExtentList.builder(
              itemExtent: 60,
              itemCount: 50,
              itemBuilder: (_, index) => Text('Track $index'),
            );
            if (artist) {
              return CustomScrollView(
                controller: scroll,
                slivers: [
                  ...const MornyeArtistHeader(
                    name: 'Artist',
                    showTitle: false,
                    artwork: ColoredBox(color: Colors.blue),
                    actions: [],
                  ).buildSlivers(context),
                  tracks,
                  const NavBarSliverSpacer(),
                ],
              );
            }
            return CollectionScaffold(
              scrollController: scroll,
              isSelectionMode: false,
              onExitSelectionMode: () {},
              appBar: const AlbumDetailHeader(
                title: 'Album',
                expandedHeight: 400,
                immersive: true,
                showTitleInAppBar: false,
                background: ColoredBox(color: Colors.blue),
              ),
              slivers: [tracks],
            );
          },
        ),
      );
      pageBuilds = 0;
      var collectionBuilds = 0;
      final previous = debugOnRebuildDirtyWidget;
      debugOnRebuildDirtyWidget = (element, builtOnce) {
        previous?.call(element, builtOnce);
        if (element.widget is CollectionScaffold) collectionBuilds++;
      };
      addTearDown(() => debugOnRebuildDirtyWidget = previous);
      for (final collapsed in [true, false]) {
        chrome.value = collapsed;
        await tester.pump();
        for (var frame = 0; frame < 25; frame++) {
          await tester.pump(const Duration(milliseconds: 16));
        }
      }
      expect(pageBuilds, 0);
      expect(collectionBuilds, 0);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets(
    'compact tabs survive upward scrolling until the page returns to the top',
    (tester) async {
      await pumpShell(tester);
      scroll.jumpTo(500);
      await tester.pumpAndSettle();
      expect(chrome.value, isFalse);
      await tester.drag(find.byType(ListView), const Offset(-120, 0));
      await tester.pumpAndSettle();
      expect(chrome.value, isFalse);
      await tester.drag(find.byType(ListView), const Offset(0, -160));
      await tester.pumpAndSettle();
      expect(chrome.value, isTrue);
      await tester.drag(find.byType(ListView), const Offset(0, 90));
      await tester.pumpAndSettle();
      expect(chrome.value, isTrue);
      await tester.drag(find.byType(ListView), const Offset(0, 900));
      await tester.pumpAndSettle();
      expect(chrome.value, isFalse);
    },
  );

  testWidgets('Library keeps compact tabs until the outer header returns', (
    tester,
  ) async {
    await pumpShell(
      tester,
      body: NestedScrollView(
        headerSliverBuilder: (_, _) => const [
          SliverAppBar(expandedHeight: 180, title: Text('Library')),
        ],
        body: PageView(
          children: [
            ListView.builder(
              itemExtent: 60,
              itemCount: 60,
              itemBuilder: (_, index) => Text('Track $index'),
            ),
          ],
        ),
      ),
    );
    await tester.drag(find.byType(ListView), const Offset(0, -600));
    await tester.pumpAndSettle();
    expect(chrome.value, isTrue);
    await tester.drag(find.byType(ListView), const Offset(0, 100));
    await tester.pumpAndSettle();
    expect(chrome.value, isTrue);
    await tester.drag(find.byType(ListView), const Offset(0, 900));
    await tester.pumpAndSettle();
    expect(chrome.value, isFalse);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'glass bar stays mounted and pauses its tickers while collapsed',
    (tester) async {
      await pumpShell(tester, blur: true);
      final glass = tester.element(find.byType(MornyeSelectionPill));
      final player = tester.state(find.byType(MiniPlayer));
      expect(TickerMode.valuesOf(glass).enabled, isTrue);
      chrome.value = true;
      await tester.pumpAndSettle();
      expect(find.byType(MornyeSelectionPill), findsNothing);
      expect(
        tester.element(find.byType(MornyeSelectionPill, skipOffstage: false)),
        same(glass),
      );
      expect(TickerMode.valuesOf(glass).enabled, isFalse);
      chrome.expand();
      await tester.pumpAndSettle();
      expect(tester.element(find.byType(MornyeSelectionPill)), same(glass));
      expect(tester.state(find.byType(MiniPlayer)), same(player));
      expect(TickerMode.valuesOf(glass).enabled, isTrue);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('compact navigation works without a playing track', (
    tester,
  ) async {
    await pumpShell(tester, withPlayer: false);
    await tester.drag(find.byType(ListView), const Offset(0, -240));
    await tester.pumpAndSettle();
    expect(chrome.value, isTrue);
    await tester.tap(findByTooltip('Search'));
    expect(searches, 1);
    await tester.tap(findByTooltip('Home'));
    await tester.pumpAndSettle();
    expect(chrome.value, isFalse);
    expect(tester.takeException(), isNull);
  });
}

class _StripedBackdrop extends CustomPainter {
  const _StripedBackdrop();

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint();
    // Clear glass uses a small blur; fine stripes still reveal a lost backdrop
    // during transforms without requiring the old heavily frosted appearance.
    for (var x = 0.0; x < size.width; x += 2) {
      paint.color = (x / 2).round().isEven ? Colors.white : Colors.black;
      canvas.drawRect(Rect.fromLTWH(x, 0, 2, size.height), paint);
    }
  }

  @override
  bool shouldRepaint(_StripedBackdrop oldDelegate) => false;
}
