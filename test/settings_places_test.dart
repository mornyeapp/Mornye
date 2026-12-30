import 'dart:ui' as ui;

import 'package:flutter/rendering.dart' show RenderRepaintBoundary;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/models/settings.dart';
import 'package:mornye/providers/runtime_profile_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/providers/theme_provider.dart';
import 'package:mornye/screens/settings/appearance_settings_page.dart';
import 'package:mornye/screens/settings/places/pictures/picture_facts.dart';
import 'package:mornye/screens/settings/places/pictures/picture_facts_provider.dart';
import 'package:mornye/screens/settings/places/pictures/small_app.dart';
import 'package:mornye/screens/settings/places/place_motion.dart';
import 'package:mornye/screens/settings/places/place_parts.dart';
import 'package:mornye/screens/settings/places/place_tabs.dart';
import 'package:mornye/screens/settings/places/place_tile.dart';
import 'package:mornye/screens/settings/places/settings_place.dart';
import 'package:mornye/screens/settings/places/settings_place_page.dart';
import 'package:mornye/screens/settings/places/settings_place_route.dart';
import 'package:mornye/screens/settings/places/settings_place_search.dart';
import 'package:mornye/screens/settings/places/settings_profile_card.dart';
import 'package:mornye/screens/settings/profile_settings_page.dart';
import 'package:mornye/screens/settings/settings_tab.dart';
import 'package:mornye/services/shell_navigation_service.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/theme/material_motion.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/utils/settings_search_catalog.dart';
import 'package:mornye/widgets/app_sliver_header.dart';
import 'package:mornye/widgets/repainting_slide_transition.dart';
import 'package:mornye/widgets/settings_group.dart';
import 'package:mornye/widgets/settings_part_scope.dart';
import 'package:mornye/widgets/top_bar_frost.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/page_back.dart';
import 'support/tooltip_finder.dart';

const _phone = Size(412, 915);
const _tablet = Size(1280, 800);
const _computer = Size(1160, 760);

final _l10n = lookupAppLocalizations(const Locale('en'));

class _MovingTile implements PlaceTiles {
  Rect rect = const Rect.fromLTWH(16, 190, 180, 166);
  int reads = 0;

  @override
  Rect rectOf(SettingsPlace place, RenderObject within) {
    reads++;
    return rect;
  }

  @override
  Size sizeOf(SettingsPlace place) => rect.size;

  @override
  bool isBroad(SettingsPlace place) => false;

  @override
  double arrivalOf(SettingsPlace place) => 1;

  @override
  void opened(SettingsPlaceRoute route) {}
}

Future<ProviderContainer> _pump(
  WidgetTester tester, {
  Size size = _phone,
  double density = 1,
  AppSettings settings = const AppSettings(),
  bool mornye = false,
  ValueNotifier<bool>? style,
  bool computer = false,
  bool still = true,
  bool settle = true,
  bool blur = false,
  MaterialMotionTier tier = MaterialMotionTier.flagship,
  double text = 1,
  TextDirection? direction,
  Widget body = const SettingsTab(),
}) async {
  SharedPreferences.setMockInitialValues({});
  tester.view.physicalSize = size * density;
  tester.view.devicePixelRatio = density;
  addTearDown(tester.view.reset);
  final platform = tester.platformDispatcher
    ..textScaleFactorTestValue = text
    ..accessibilityFeaturesTestValue = FakeAccessibilityFeatures(
      disableAnimations: still,
    );
  addTearDown(platform.clearAllTestValues);
  if (computer) {
    debugDesktopPlatformOverride = true;
    addTearDown(() => debugDesktopPlatformOverride = null);
  }
  final container = ProviderContainer(
    overrides: [
      initialSettingsProvider.overrideWithValue(settings),
      settingsLinkInUseProvider.overrideWithValue(false),
      if (blur) backdropBlurEnabledProvider.overrideWithValue(true),
      pictureSongsProvider.overrideWith((ref) => const []),
      pictureFilesProvider.overrideWith((ref) => const PictureFiles()),
    ],
  );
  addTearDown(container.dispose);
  style ??= ValueNotifier(mornye);
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: ValueListenableBuilder(
        valueListenable: style,
        builder: (context, mornye, _) => MaterialApp(
          theme: mornye ? MornyeTheme.build(Brightness.dark) : AppTheme.light(),
          locale: const Locale('en'),
          localizationsDelegates: appLocalizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          builder: (_, child) => MaterialMotionScope(
            tier: tier,
            child: direction == null
                ? child!
                : Directionality(textDirection: direction, child: child!),
          ),
          home: Scaffold(body: body),
        ),
      ),
    ),
  );
  if (settle) await _settle(tester);
  return container;
}

/// Past the entrance, while the pictures can still be drifting.
Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 24; i++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
}

Finder _tile(SettingsPlace place) => find.byWidgetPredicate(
  (widget) =>
      widget is Semantics &&
      // Storage has no line of its own before it is measured.
      widget.properties.label?.split(', ').first == place.title(_l10n),
);

Finder _tab(SettingsPart part) => find.descendant(
  of: find.byType(PlaceTabs),
  matching: find.text(part.title(_l10n)),
);

Future<void> _tap(WidgetTester tester, Finder finder) async {
  await tester.tap(finder);
  await _settle(tester);
}

Future<void> _open(WidgetTester tester, SettingsPlace place) async {
  await tester.ensureVisible(_tile(place));
  await tester.pump();
  await _tap(tester, _tile(place));
}

Future<void> _searchFor(WidgetTester tester, String words) async {
  await tester.enterText(find.byType(TextField), words);
  await _settle(tester);
}

Future<int> _changedTiles(
  WidgetTester tester,
  Finder boxes, {
  ScrollPosition? scroll,
}) async {
  var before = tester.widgetList<PlaceTileBox>(boxes).toList();
  expect(before.length, greaterThan(2));
  var changed = 0;
  for (var frame = 0; frame < 10; frame++) {
    if (scroll != null) scroll.jumpTo(scroll.pixels + 2);
    await tester.pump(const Duration(milliseconds: 16));
    final after = tester.widgetList<PlaceTileBox>(boxes).toList();
    expect(after.length, before.length);
    for (final (index, tile) in after.indexed) {
      if (!identical(tile, before[index])) changed++;
    }
    before = after;
  }
  return changed;
}

SettingsSearchCatalog _catalog({bool computer = false}) =>
    SettingsSearchCatalog(
      _l10n,
      androidAudio: !computer,
      builtInPlayer: true,
      showsRadioTab: true,
      holidaySeason: true,
      mornye: false,
    );

void main() {
  for (final hz in [60.0, 120.0]) {
    testWidgets('the first tile stays smooth after a late frame at $hz Hz', (
      tester,
    ) async {
      tester.view.display.refreshRate = hz;
      addTearDown(tester.view.display.resetRefreshRate);
      await _pump(tester, still: false, settle: false);
      await tester.pump();
      final tile = _tile(SettingsPlace.appearance);
      final from = tester.getTopLeft(tile).dy;
      await tester.pump(const Duration(milliseconds: 96));
      final step = from - tester.getTopLeft(tile).dy;
      expect(step, inExclusiveRange(0, 5 * 60 / hz));
      await _settle(tester);
      expect(tester.getTopLeft(tile).dy, closeTo(from - 34, .01));
    });
  }

  testWidgets('the grid stays built as its tiles arrive and move aside', (
    tester,
  ) async {
    await _pump(tester, still: false, settle: false);
    await tester.pump();
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 16));
    }
    final cells = find.byWidgetPredicate(
      (widget) =>
          widget is PositionedDirectional &&
          widget.key is ValueKey<SettingsPlace>,
    );
    List<Widget> grid() => tester.widgetList<Widget>(cells).toList();
    Future<int> replacements() async {
      var before = grid();
      expect(before.length, SettingsPlace.values.length);
      var count = 0;
      for (var frame = 0; frame < 8; frame++) {
        await tester.pump(const Duration(milliseconds: 16));
        final after = grid();
        expect(after.length, before.length);
        for (final (index, cell) in after.indexed) {
          if (!identical(cell, before[index])) count++;
        }
        before = after;
      }
      return count;
    }

    final other = _tile(SettingsPlace.playback);
    final from = tester.getTopLeft(other);
    final arriving = await replacements();
    final to = tester.getTopLeft(other);
    expect(to.dy, lessThan(from.dy));
    await tester.tap(_tile(SettingsPlace.appearance));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 16));
    final opening = await replacements();
    expect(tester.getTopLeft(other), isNot(to));
    await _settle(tester);
    expect((arriving, opening), (0, 0));
  });

  testWidgets('a moving tile opens from its painted position', (tester) async {
    await _pump(tester, still: false, settle: false);
    await tester.pump();
    for (var i = 0; i < 13; i++) {
      await tester.pump(const Duration(milliseconds: 16));
    }
    final tile = _tile(SettingsPlace.playback);
    final from = tester.getRect(tile);
    await tester.tap(tile);
    await tester.pump();
    await tester.pump();
    final page = find.byType(SettingsPlacePage);
    final picture = find.descendant(
      of: page,
      matching: find.byType(PlaceTileBox),
    );
    expect(tester.getRect(picture), from);
    await _settle(tester);
  });

  for (final ms in [65, 180]) {
    testWidgets('a place starts at the pressed tile after $ms ms', (
      tester,
    ) async {
      await _pump(tester, still: false, tier: MaterialMotionTier.mid);
      final tile = _tile(SettingsPlace.playback);
      final surface = find.descendant(
        of: tile,
        matching: find.byType(PlaceTileBox),
      );
      final resting = tester.getRect(surface);
      final finger = await tester.startGesture(resting.center);
      await tester.pump();
      for (var elapsed = 8; elapsed <= ms; elapsed += 8) {
        await tester.pump(const Duration(milliseconds: 8));
      }
      final pressed = tester.getRect(surface);
      expect(pressed.width, lessThan(resting.width));
      await finger.up();
      await tester.pump();
      await tester.pump();
      final picture = find.descendant(
        of: find.byType(SettingsPlacePage),
        matching: find.byType(PlaceTileBox),
      );
      expect(tester.getRect(picture), rectMoreOrLessEquals(pressed));
      await _settle(tester);
      final page = tester.widget<SettingsPlacePage>(
        find.byType(SettingsPlacePage),
      );
      expect(
        page.route.tileRect(SettingsPlace.playback),
        rectMoreOrLessEquals(resting),
      );
    });
  }

  testWidgets('Lyrics waits for motion to allocate the word mask', (
    tester,
  ) async {
    await _pump(
      tester,
      density: 2.625,
      still: false,
      tier: MaterialMotionTier.mid,
    );
    final center = tester.getCenter(_tile(SettingsPlace.lyrics));
    final previous = ui.Image.onCreate;
    var masks = 0;
    ui.Image.onCreate = (image) {
      previous?.call(image);
      if (image.width > 512 && image.height > 256) masks++;
    };
    addTearDown(() => ui.Image.onCreate = previous);
    final cancelled = await tester.startGesture(center);
    await tester.pump(const Duration(milliseconds: 90));
    await cancelled.cancel();
    await tester.pump(const Duration(milliseconds: 120));
    expect(masks, 0);
    final finger = await tester.startGesture(center);
    await tester.pump(const Duration(milliseconds: 60));
    expect(masks, 0);
    expect(find.byType(SettingsPlacePage), findsNothing);
    await finger.up();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 32));
    expect(find.byType(SettingsPlacePage), findsOneWidget);
    expect(masks, 1);
    await _settle(tester);
  });

  testWidgets('the Lyrics picture keeps its pressed type size on handoff', (
    tester,
  ) async {
    await _pump(tester, size: const Size(360, 850), still: false);
    final paint = find.byWidgetPredicate(
      (widget) => widget is CustomPaint && widget.painter is PlaceTilePainter,
    );
    final source = find.descendant(
      of: _tile(SettingsPlace.lyrics),
      matching: paint,
    );
    await tester.ensureVisible(source);
    await _settle(tester);
    final rest = tester.getSize(source);
    final finger = await tester.startGesture(tester.getCenter(source));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 85));

    double firstWordScale(Finder picture) {
      final size = tester.getSize(picture);
      final canvas = TestRecordingCanvas();
      tester.widget<CustomPaint>(picture).painter!.paint(canvas, size);
      var scale = tester.getRect(picture).width / size.width;
      for (final call in canvas.invocations) {
        final op = call.invocation;
        if (op.memberName == #drawParagraph) return scale;
        if (op.memberName == #scale) {
          scale *= op.positionalArguments.first as double;
        }
      }
      fail('Missing preview text');
    }

    final pressed = firstWordScale(source);
    expect(tester.getRect(source).width, lessThan(rest.width));
    await finger.up();
    await tester.pump();
    await tester.pump();
    final page = find.byType(SettingsPlacePage);
    final moving = find.descendant(of: page, matching: paint);
    expect(firstWordScale(moving), closeTo(pressed, .0001));
    final route = tester.widget<SettingsPlacePage>(page).route;
    for (final open in [.12, .51, .92, .51, .12]) {
      route.holdAt(open);
      await tester.pump();
      final painter =
          tester.widget<CustomPaint>(moving).painter! as PlaceTilePainter;
      expect(painter.pose.tileSize, rest);
    }
    route.letGo(close: false);
    await _settle(tester);
  });

  for (final direction in TextDirection.values) {
    testWidgets('a wide place starts at its tile in $direction', (
      tester,
    ) async {
      await _pump(tester, size: _tablet, direction: direction, still: false);
      final tile = _tile(SettingsPlace.appearance);
      final start = tester.getRect(tile);
      expect((start.center.dx - _tablet.width / 2).abs(), greaterThan(10));
      await tester.tap(tile);
      await tester.pump();
      await tester.pump();
      final target = find.descendant(
        of: find.byType(SettingsPlacePage),
        matching: find.byWidgetPredicate(
          (widget) =>
              widget is PlaceTileBox &&
              widget.place == SettingsPlace.appearance,
        ),
      );
      final from = tester.getRect(target);
      await _settle(tester);
      expect(from, rectMoreOrLessEquals(start));
    });
  }

  testWidgets('opening Appearance keeps the grid tiles already on screen', (
    tester,
  ) async {
    await _pump(tester, still: false, tier: MaterialMotionTier.mid);
    final tiles = {
      for (final element in tester.elementList(find.byType(PlaceTileBox)))
        element: element.widget,
    };
    expect(tiles.length, SettingsPlace.values.length);
    await tester.tap(_tile(SettingsPlace.appearance));
    await tester.pump();
    await tester.pump(const Duration(microseconds: 8333));
    expect(find.byType(SettingsPlacePage), findsOneWidget);
    final changed = tiles.entries.where(
      (e) => !e.key.mounted || !identical(e.key.widget, e.value),
    );
    expect(changed.length, 0);
    await _settle(tester);
    await tester.binding.handlePopRoute();
    await _settle(tester);
    await _open(tester, SettingsPlace.general);
    expect(find.byType(SettingsPlacePage), findsOneWidget);
  });

  testWidgets('the tiles are built one a frame, each before it shows', (
    tester,
  ) async {
    await _pump(tester, still: false, settle: false);
    final cells = find.byWidgetPredicate(
      (widget) =>
          widget is PositionedDirectional &&
          widget.key is ValueKey<SettingsPlace>,
    );
    expect(cells, findsNWidgets(SettingsPlace.values.length));
    var built = 0;
    for (var frame = 0; frame < 24; frame++) {
      final now = find.byType(PlaceTileBox).evaluate().length;
      expect(now - built, inInclusiveRange(0, 1));
      built = now;
      for (final cell in cells.evaluate()) {
        final inside = find.byElementPredicate((e) => e == cell);
        final fade = tester.widget<FadeTransition>(
          find
              .descendant(of: inside, matching: find.byType(FadeTransition))
              .first,
        );
        if (fade.opacity.value == 0) continue;
        expect(
          find.descendant(of: inside, matching: find.byType(PlaceTileBox)),
          findsOneWidget,
        );
      }
      await tester.pump(const Duration(milliseconds: 8));
    }
    expect(built, SettingsPlace.values.length);
  });

  testWidgets('a late frame builds every tile that is due', (tester) async {
    await _pump(tester, still: false, settle: false);
    await tester.pump();
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(
      find.byType(PlaceTileBox),
      findsNWidgets(SettingsPlace.values.length),
    );
  });

  testWidgets('an opening place moves without building its head or the page '
      'below again', (tester) async {
    await _pump(tester, still: false);
    final card = find.byType(SettingsProfileCard, skipOffstage: false);
    final below = tester.widget(card);
    await tester.tap(_tile(SettingsPlace.appearance));
    await tester.pump();
    await tester.pump();
    final tabs = find.byType(PlaceTabs);
    final first = tester.widget(tabs);
    for (var frame = 0; frame < 30; frame++) {
      await tester.pump(const Duration(milliseconds: 8));
      expect(tester.widget(tabs), same(first));
      expect(tester.widget(card), same(below));
    }
  });

  testWidgets('tabs keep one slide and follow a moving tile through Back', (
    tester,
  ) async {
    await _pump(tester, still: false);
    final tile = _MovingTile();
    final route = SettingsPlaceRoute(place: SettingsPlace.lyrics, tiles: tile);
    Navigator.of(tester.element(_tile(SettingsPlace.lyrics))).push(route);
    await _settle(tester);
    final tabs = find.byType(PlaceTabs);
    final slide = find.ancestor(
      of: tabs,
      matching: find.byType(RepaintingTranslation),
    );
    final top = tester.getTopLeft(tabs).dy;
    final frames = <Widget>{};
    for (final open in [.92, .73, .66, .73, .92]) {
      tile.rect = tile.rect.translate(0, 4);
      route.holdAt(open);
      await tester.pump(const Duration(microseconds: 8333));
      frames.add(tester.widget(slide));
      final travel = tile.rect.bottom - (top - 10);
      expect(
        tester.getTopLeft(tabs).dy,
        closeTo(top + (1 - open) * travel, .01),
      );
    }
    var reads = 0;
    for (final open in [.42, .3, .22, .12, .07, .14, .2]) {
      tile.reads = 0;
      route.holdAt(open);
      await tester.pump(const Duration(microseconds: 8333));
      reads += tile.reads;
    }
    // Only the picture needs its origin once the tabs have faded out.
    expect((reads, frames.length), (7, 1));
    route.letGo(close: false);
    await _settle(tester);
    expect(tester.getTopLeft(tabs).dy, closeTo(top, .01));
  });

  testWidgets('the groups of a place are all there before they fade in', (
    tester,
  ) async {
    await _pump(tester, still: false);
    await tester.tap(_tile(SettingsPlace.playback));
    await tester.pump();
    final page = find.byType(SettingsPlacePage, skipOffstage: false);
    final route = tester.widget<SettingsPlacePage>(page).route;
    final groups = find.descendant(
      of: page,
      matching: find.byType(SettingsGroup, skipOffstage: false),
      skipOffstage: false,
    );
    final steps = <int>{};
    while (route.opening.value < .5) {
      steps.add(groups.evaluate().length);
      await tester.pump(const Duration(milliseconds: 8));
    }
    final shown = groups.evaluate().length;
    expect(steps.length, greaterThan(2));
    await _settle(tester);
    expect(groups.evaluate().length, shown);
  });

  testWidgets('the entrance and scrolling keep the same tile contents', (
    tester,
  ) async {
    await _pump(tester, still: false, settle: false);
    for (var i = 0; i < 20; i++) {
      await tester.pump(const Duration(milliseconds: 10));
    }
    final boxes = find.byType(PlaceTileBox);
    expect(boxes, findsNWidgets(SettingsPlace.values.length));
    final entrance = await _changedTiles(tester, boxes);
    await _settle(tester);
    final scroll = Scrollable.of(tester.element(_tile(SettingsPlace.lyrics)));
    final scrolling = await _changedTiles(
      tester,
      boxes,
      scroll: scroll.position,
    );
    expect((entrance, scrolling), (0, 0));
  });

  testWidgets('the settings pictures rest while the profile owns the photo', (
    tester,
  ) async {
    final container = await _pump(tester, still: false);
    final motion = container.read(placeMotionProvider);
    expect(motion.isMoving, isTrue);
    await tester.tap(find.byTooltip(_l10n.profileTitle));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 80));
    final page = find.byType(ProfileSettingsPage);
    expect(page, findsOneWidget);
    expect(motion.isMoving, isFalse);
    final tiles = tester
        .renderObjectList<RenderRepaintBoundary>(
          find.byWidgetPredicate((widget) {
            if (widget is! RepaintBoundary) return false;
            final child = widget.child;
            if (child is! CustomPaint) return false;
            return child.painter is PlaceTilePainter;
          }),
        )
        .toList();
    final tile = tiles.first;
    int drawn() => tiles.where((t) => t.debugLayer?.attached == true).length;
    final picture = tile.debugLayer!.firstChild;
    expect(picture, isNotNull);
    await _settle(tester);
    final route = tester.widget<ProfileSettingsPage>(page).route!;
    // The back gesture exposes the page in the navigator before the
    // background actually starts revealing the tiles.
    route.holdAt(.6);
    await tester.pump();
    expect(drawn(), 0);
    route.holdAt(.4);
    await tester.pump();
    final all = drawn();
    expect(all, greaterThan(1));
    expect(tile.debugLayer!.attached, isTrue);
    expect(tile.debugLayer!.firstChild, same(picture));
    route.letGo(close: false);
    await _settle(tester);
    expect(motion.isMoving, isFalse);
    Navigator.of(tester.element(page)).pop();
    await tester.pump();
    expect(drawn(), 0);
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 16));
    }
    expect(page, findsOneWidget);
    expect(motion.isMoving, isFalse);
    expect(tile.debugLayer!.firstChild, same(picture));
    // While the page is opaque, spread the returning pictures over
    // several frames. All are back when the fade becomes visible.
    expect(drawn(), inExclusiveRange(0, all));
    await tester.pump(const Duration(milliseconds: 120));
    expect(drawn(), all);
    expect(tile.debugLayer!.firstChild, same(picture));
    await _settle(tester);
    expect(page, findsNothing);
    expect(motion.isMoving, isTrue);
    expect(tile.debugLayer!.firstChild, isNot(same(picture)));
    expect(tester.takeException(), isNull);
  });

  testWidgets('the pictures stop when motion is reduced during their drift', (
    tester,
  ) async {
    final container = await _pump(tester, still: false);
    final motion = container.read(placeMotionProvider);
    expect(motion.isMoving, isTrue);
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    await tester.pump();
    await tester.pump();
    expect(motion.isMoving, isFalse);
    expect(motion.pictures.look.still, isTrue);
  });

  testWidgets(
    'reducing motion mid-opening settles both the place and its rows',
    (tester) async {
      await _pump(tester, still: false);
      await tester.tap(_tile(SettingsPlace.appearance));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 60));
      final route = tester
          .widget<SettingsPlacePage>(find.byType(SettingsPlacePage))
          .route;
      expect(route.opening.value, inExclusiveRange(0, 1));
      tester.platformDispatcher.accessibilityFeaturesTestValue =
          const FakeAccessibilityFeatures(disableAnimations: true);
      await tester.pump();
      await tester.pump();
      expect(route.opening.isCompleted, isTrue);
      final rows = find.byType(SettingsRowEntrance);
      expect(
        tester.widget<SettingsRowEntrance>(rows.first).entrance.isCompleted,
        isTrue,
      );
      await tester.binding.handlePopRoute();
      await tester.pump();
      await tester.pump();
      expect(find.byType(SettingsPlacePage), findsNothing);
    },
  );

  // Recorded first openings. Lyrics did not see a regular tick
  // until the seventh frame. Appearance stalled after several shorter gaps.
  for (final (place, hz, intervals) in const [
    (
      SettingsPlace.lyrics,
      120,
      [33333, 25000, 33334, 33333, 50000, 16666, 8333],
    ),
    // A long gap followed a regular frame. The card used to jump from
    // 18% to 73% on the last tick.
    (SettingsPlace.lyrics, 120, [16667, 33333, 58334, 33333, 8333, 116673]),
    (
      SettingsPlace.appearance,
      120,
      [8334, 8333, 16667, 8333, 16667, 16666, 58334],
    ),
    // Two stalls can straddle the opening even if the first ticks came
    // on time. Keep the motion continuous while the page is catching up.
    (
      SettingsPlace.lyrics,
      120,
      [8334, 8333, 25000, 25000, 8333, 16667, 16667, 33333, 33333, 25000],
    ),
    (
      SettingsPlace.appearance,
      120,
      [
        8333,
        8334,
        8333,
        16667,
        8333,
        33333,
        16667,
        33333,
        8334,
        16666,
        8334,
        25000,
      ],
    ),
    // The second 83 ms frame arrives near the fastest part of the curve.
    (
      SettingsPlace.appearance,
      60,
      [16667, 33333, 83333, 33334, 33333, 16667, 83333, 33333, 33334],
    ),
  ]) {
    testWidgets('${place.name} opens steadily through consecutive cold frames '
        '($hz Hz, ${intervals.length} steps)', (tester) async {
      tester.view.display.refreshRate = hz.toDouble();
      addTearDown(tester.view.display.resetRefreshRate);
      await _pump(tester, still: false, tier: MaterialMotionTier.mid);
      await tester.tap(_tile(place));
      await tester.pump();
      final page = find.byType(SettingsPlacePage, skipOffstage: false);
      final route = tester.widget<SettingsPlacePage>(page).route;
      var largest = 0.0;
      final tail = hz == 120
          ? const [8333, 16667, 8333, 16667]
          : const [16667, 16666, 16667, 16666];
      for (final us in [...intervals, ...tail]) {
        final before = route.opening.value;
        await tester.pump(Duration(microseconds: us));
        final step = route.opening.value - before;
        expect(step, isPositive);
        if (step > largest) largest = step;
      }
      expect(largest, lessThan(hz == 120 ? .14 : .21));
      await _settle(tester);
      expect(route.opening.isCompleted, isTrue);
    });
  }

  // Twelve 120 Hz intervals can be just shy of 100 ms after rounding.
  for (final gap in [99996, 100000]) {
    testWidgets('a late frame halfway back to Lyrics keeps moving ($gap us)', (
      tester,
    ) async {
      tester.view.display.refreshRate = 120;
      addTearDown(tester.view.display.resetRefreshRate);
      await _pump(tester, still: false);
      await _open(tester, SettingsPlace.lyrics);
      final page = find.byType(SettingsPlacePage);
      final route = tester.widget<SettingsPlacePage>(page).route;
      route.navigator!.pop();
      await tester.pump();
      const tick = Duration(microseconds: 8333);
      for (var i = 0; i < 13; i++) {
        await tester.pump(tick);
      }
      await tester.pump(tick * 2);
      final before = route.opening.value;
      expect(before, inInclusiveRange(.45, .55));
      await tester.pump(Duration(microseconds: gap));
      final after = route.opening.value;
      expect(before - after, inExclusiveRange(0, .1));
      for (var i = 0; i < 50; i++) {
        await tester.pump(tick);
      }
      expect(page, findsNothing);
    });
  }

  for (final place in [SettingsPlace.lyrics, SettingsPlace.general]) {
    testWidgets('${place.name} picture and card share every 120 Hz step', (
      tester,
    ) async {
      tester.view.display.refreshRate = 120;
      addTearDown(tester.view.display.resetRefreshRate);
      final container = await _pump(tester, still: false, density: 2);
      final motion = container.read(placeMotionProvider);
      final tile = _tile(place);
      await tester.ensureVisible(tile);
      await tester.pump();
      await tester.tap(tile);
      await tester.pump();
      final page = find.byType(SettingsPlacePage, skipOffstage: false);
      final route = tester.widget<SettingsPlacePage>(page).route;
      const step = Duration(microseconds: 8333);
      var gridTicks = 0;
      motion.addListener(() => gridTicks++);
      Future<void> sample() async {
        await tester.pump(step);
        await tester.pump(step);
        final deltas = <int>[];
        gridTicks = 0;
        for (var i = 0; i < 16; i++) {
          final before = motion.pictures.pictureTime;
          final open = route.opening.value;
          await tester.pump(step);
          expect(route.opening.value, isNot(open));
          deltas.add(((motion.pictures.pictureTime - before) * 1e6).round());
        }
        expect(deltas, everyElement(step.inMicroseconds));
        // Background decoration still gets only the shared idle ticks.
        expect(gridTicks, lessThanOrEqualTo(5));
      }

      await sample();
      await _settle(tester);
      route.holdAt(.48);
      await tester.pump(step);
      route.letGo(close: false);
      await sample();
      await _settle(tester);
      route.navigator!.pop();
      await sample();
      await _settle(tester);
    });
  }

  testWidgets('a phone lays out its hidden options after the first movement', (
    tester,
  ) async {
    await _pump(tester, still: false, tier: MaterialMotionTier.mid);
    await tester.tap(_tile(SettingsPlace.lyrics));
    await tester.pump();
    final page = find.byType(SettingsPlacePage, skipOffstage: false);
    final route = tester.widget<SettingsPlacePage>(page).route;
    final rows = find.descendant(
      of: page,
      matching: find.byType(SettingsRowEntrance, skipOffstage: false),
      skipOffstage: false,
    );
    expect(rows, findsNothing);
    for (var i = 0; i < 12 && route.opening.value < .15; i++) {
      await tester.pump(const Duration(milliseconds: 8));
    }
    // The controls fade in from halfway. They have room to lay out by now.
    expect(route.opening.value, inExclusiveRange(0, .5));
    expect(rows, findsWidgets);
    final first = tester.element(rows.first);
    await _settle(tester);
    expect(tester.element(rows.first), same(first));
    route.holdAt(.01);
    await tester.pump();
    expect(tester.element(rows.first), same(first));
    route.letGo(close: true);
    await _settle(tester);
    expect(page, findsNothing);
  });

  testWidgets('the low tier opens the picture and its rows together', (
    tester,
  ) async {
    await _pump(tester, tier: MaterialMotionTier.low, still: false);
    await tester.tap(_tile(SettingsPlace.appearance));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 16));
    final picture = find.descendant(
      of: find.byType(SettingsPlacePage),
      matching: find.byType(PlaceTileBox),
    );
    // The page slides whole over tiles that stay where they are.
    final page = find.byType(SettingsPlacePage);
    final route = ModalRoute.of(tester.element(page))! as SettingsPlaceRoute;
    expect(route.animation!.value, inExclusiveRange(0, 1));
    expect(route.taken.value, 0);
    expect(tester.widget<PlaceTileBox>(picture).pose.open, 1);
    final rows = find.byType(SettingsRowEntrance);
    expect(rows, findsWidgets);
    expect(
      tester.widget<SettingsRowEntrance>(rows.first).entrance.isCompleted,
      isTrue,
    );
    await tester.tap(_tab(SettingsPart.text));
    await tester.pump();
    expect(find.text(_l10n.appearanceCustomFont), findsOneWidget);
    expect(
      tester.widget<SettingsRowEntrance>(rows.first).entrance.isCompleted,
      isTrue,
    );
  });

  testWidgets('the note of the library comes in with its rows', (tester) async {
    await _pump(tester);
    await _open(tester, SettingsPlace.library);
    final note = find.text(_l10n.libraryAboutDescription);
    expect(note, findsOneWidget);
    expect(
      find.ancestor(of: note, matching: find.byType(SettingsRowEntrance)),
      findsOneWidget,
    );
  });

  testWidgets('only the two moving tiles rebuild on a wide place switch', (
    tester,
  ) async {
    await _pump(tester, size: _computer, computer: true, still: false);
    await _open(tester, SettingsPlace.appearance);
    await tester.sendKeyEvent(LogicalKeyboardKey.digit6);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 60));
    final boxes = find.descendant(
      of: find.byType(SettingsPlacePage),
      matching: find.byType(PlaceTileBox),
    );
    expect(await _changedTiles(tester, boxes), 20);
  });

  for (final tier in [MaterialMotionTier.low, MaterialMotionTier.mid]) {
    testWidgets('the pictures rest after opening Settings on ${tier.name}', (
      tester,
    ) async {
      final container = await _pump(tester, still: false, tier: tier);
      final motion = container.read(placeMotionProvider);
      expect(motion.isMoving, isFalse);
      await _open(tester, SettingsPlace.appearance);
      await _tap(tester, _tab(SettingsPart.text));
      expect(find.text(_l10n.appearanceCustomFont), findsOneWidget);
      expect(motion.isMoving, isFalse);
    });
  }

  testWidgets(
    'the mid tier settles a resized Downloads picture after a scroll',
    (tester) async {
      final container = await _pump(
        tester,
        still: false,
        tier: MaterialMotionTier.mid,
      );
      final motion = container.read(placeMotionProvider);
      await _open(tester, SettingsPlace.downloads);
      await _settle(tester);
      expect(motion.isMoving, isFalse);
      expect(motion.pictures.isSettling, isFalse);
      final list = find.descendant(
        of: find.byType(SettingsPlacePage),
        matching: find.byType(CustomScrollView),
      );
      await tester.drag(list, const Offset(0, -150));
      await tester.pump();
      // The picture is laid out for its tile and its page ahead, so a new
      // size leaves nothing to run on.
      await _settle(tester);
      expect(motion.isMoving, isFalse);
      expect(motion.pictures.isSettling, isFalse);
    },
  );

  testWidgets('places say how they are set and open at their first part', (
    tester,
  ) async {
    await _pump(tester);
    for (final place in SettingsPlace.values) {
      expect(_tile(place), findsOneWidget, reason: place.name);
      // Each part belongs to one place alone.
      for (final part in place.parts) {
        expect(part.place, place, reason: part.name);
      }
    }
    expect(find.text(_l10n.settingsFactNoSongs), findsOneWidget);
    expect(find.text(_l10n.settingsFactThemeSystem), findsOneWidget);

    await _open(tester, SettingsPlace.appearance);
    expect(find.byType(SettingsPlacePage), findsOneWidget);
    expect(find.text(_l10n.appearanceDynamicColor), findsOneWidget);
    expect(find.text(_l10n.appearanceCustomFont), findsNothing);

    // One part at a time, under the same picture.
    await _tap(tester, _tab(SettingsPart.text));
    expect(find.text(_l10n.appearanceCustomFont), findsOneWidget);
    expect(find.text(_l10n.appearanceDynamicColor), findsNothing);

    await pageBack(tester);
    await _settle(tester);
    expect(find.byType(SettingsPlacePage), findsNothing);
    expect(_tile(SettingsPlace.general), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a place of one part has no tabs and says its name once', (
    tester,
  ) async {
    await _pump(tester);
    await _open(tester, SettingsPlace.layout);
    expect(find.byType(PlaceTabs), findsNothing);
    expect(find.text(_l10n.appearanceInterfaceSize), findsOneWidget);
    expect(
      find.descendant(
        of: find.byType(SettingsPlacePage),
        matching: find.text(SettingsPlace.layout.title(_l10n)),
      ),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });

  for (final (name, size, computer) in [
    ('phone', _phone, false),
    ('tablet', _tablet, false),
    ('computer', _computer, true),
  ]) {
    testWidgets('the other style takes over an open place on a $name', (
      tester,
    ) async {
      final style = ValueNotifier(false);
      addTearDown(style.dispose);
      await _pump(tester, size: size, computer: computer, style: style);
      await _open(tester, SettingsPlace.appearance);
      style.value = true;
      await _settle(tester);
      expect(find.byType(SettingsPlacePage), findsNothing);
      expect(find.byType(AppearanceSettingsPage), findsOneWidget);
      expect(tester.takeException(), isNull);
      if (!computer) await pageBack(tester);
      await _settle(tester);
      // The categories of that style are below it, or beside it.
      expect(find.text(_l10n.settingsAppearance), findsWidgets);
      expect(find.text(_l10n.libraryPlayback), findsOneWidget);

      style.value = false;
      await _settle(tester);
      expect(_tile(SettingsPlace.appearance), findsOneWidget);
      expect(tester.takeException(), isNull);

      // A search closes, as that style has its own.
      await _tap(
        tester,
        find.byType(computer ? SettingsSearchField : SettingsSearchButton),
      );
      style.value = true;
      await _settle(tester);
      expect(find.text(_l10n.libraryPlayback), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  for (final size in [_phone, const Size(800, 1280)]) {
    testWidgets(
      'a returning tile can open again from the same bounds on $size',
      (tester) async {
        await _pump(tester, still: false, size: size);
        final tile = _tile(SettingsPlace.playback);
        final spot = tester.getCenter(tile);
        final page = find.byType(SettingsPlacePage);
        final card = find.descendant(
          of: page,
          matching: find.byType(PlaceTileBox),
        );
        await _tap(tester, tile);
        const frame = Duration(microseconds: 8333);
        for (final until in [.3, .09, .008]) {
          final old = tester.widget<SettingsPlacePage>(page).route;
          old.navigator!.pop();
          await tester.pump();
          for (var i = 0; i < 100 && old.opening.value > until; i++) {
            await tester.pump(frame);
          }
          final before = old.opening.value;
          expect(before, inExclusiveRange(0, until + .001));
          final rect = tester.getRect(card);
          await tester.tapAt(spot);
          await tester.pump();
          await tester.pump();
          expect(page, findsOneWidget);
          final next = tester.widget<SettingsPlacePage>(page).route;
          expect(next.isCurrent, isTrue);
          expect(next.opening.value, closeTo(before, .001));
          expect(tester.getRect(card), rectMoreOrLessEquals(rect, epsilon: .1));
          await tester.pump(frame);
          expect(next.opening.value, greaterThan(before));
          await _settle(tester);
        }
        await tester.binding.handlePopRoute();
        await _settle(tester);
        expect(page, findsNothing);
        expect(tile.hitTestable(), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets('a hidden grid tile cannot open under a closing page', (
    tester,
  ) async {
    await _pump(tester, still: false);
    final tile = _tile(SettingsPlace.playback);
    final spot = tester.getCenter(tile);
    await _tap(tester, tile);
    final page = find.byType(SettingsPlacePage);
    final old = tester.widget<SettingsPlacePage>(page).route;
    old.navigator!.pop();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 48));
    expect(old.opening.value, greaterThan(.6));
    await tester.tapAt(spot);
    await _settle(tester);
    expect(page, findsNothing);
    expect(tile.hitTestable(), findsOneWidget);
  });

  testWidgets('a press starting before the tiles return stays out', (
    tester,
  ) async {
    await _pump(tester, still: false);
    final spot = tester.getCenter(_tile(SettingsPlace.layout));
    await _tap(tester, _tile(SettingsPlace.playback));
    final page = find.byType(SettingsPlacePage);
    final old = tester.widget<SettingsPlacePage>(page).route;
    old.navigator!.pop();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 48));
    expect(old.opening.value, greaterThan(.6));
    final finger = await tester.startGesture(spot);
    for (var i = 0; i < 14; i++) {
      await tester.pump(const Duration(milliseconds: 16));
    }
    expect(old.opening.value, inExclusiveRange(0, .3));
    await finger.up();
    await _settle(tester);
    expect(page, findsNothing);
    await _tap(tester, _tile(SettingsPlace.layout));
    expect(
      tester.widget<SettingsPlacePage>(page).route.place.value,
      SettingsPlace.layout,
    );
  });

  testWidgets('a returning tile keeps the tab and the scrolled header', (
    tester,
  ) async {
    await _pump(tester, still: false, size: const Size(380, 700));
    final tile = _tile(SettingsPlace.appearance);
    final spot = tester.getCenter(tile);
    final page = find.byType(SettingsPlacePage);
    final card = find.descendant(of: page, matching: find.byType(PlaceTileBox));
    await _tap(tester, tile);
    await _tap(tester, _tab(SettingsPart.text));
    final list = find.descendant(
      of: page,
      matching: find.byType(CustomScrollView),
    );
    ScrollPosition scroll() =>
        tester.widget<CustomScrollView>(list).controller!.position;
    scroll().jumpTo(130);
    await _settle(tester);
    final scrolled = scroll().pixels;
    expect(scrolled, greaterThan(0));
    final old = tester.widget<SettingsPlacePage>(page).route;
    old.navigator!.pop();
    await tester.pump();
    const frame = Duration(milliseconds: 16);
    for (var i = 0; i < 50 && old.opening.value > .4; i++) {
      await tester.pump(frame);
    }
    final finger = await tester.startGesture(spot);
    for (var i = 0; i < 4; i++) {
      await tester.pump(frame);
    }
    final rect = tester.getRect(card);
    final before = old.opening.value;
    expect(before, inExclusiveRange(0, .4));
    await finger.up();
    await tester.pump();
    await tester.pump();
    expect(page, findsOneWidget);
    expect(tester.getRect(card), rectMoreOrLessEquals(rect, epsilon: .1));
    await _settle(tester);
    expect(scroll().pixels, closeTo(scrolled, .1));
    expect(
      tester.widget<PlaceTabs>(find.byType(PlaceTabs)).selected,
      SettingsPart.text,
    );
    await tester.binding.handlePopRoute();
    await _settle(tester);
    await _tap(tester, tile);
    expect(
      tester.widget<PlaceTabs>(find.byType(PlaceTabs)).selected,
      SettingsPart.theme,
    );
    expect(scroll().pixels, 0);
  });

  testWidgets('a page goes back into its tile, however far down it is', (
    tester,
  ) async {
    await _pump(tester, size: _computer, computer: true);
    // Its tile is above the edge once another place took the turn.
    await _open(tester, SettingsPlace.about);
    await tester.sendKeyEvent(LogicalKeyboardKey.digit6);
    await _settle(tester);
    await tester.sendKeyEvent(LogicalKeyboardKey.digit1);
    await _settle(tester);
    expect(find.text(_l10n.appearanceDynamicColor), findsOneWidget);
    await tester.binding.handlePopRoute();
    await _settle(tester);
    final tile = tester.getRect(_tile(SettingsPlace.appearance));
    expect(tile.top, greaterThanOrEqualTo(0));
    expect(tile.bottom, lessThanOrEqualTo(_computer.height));
    expect(tester.takeException(), isNull);
  });

  testWidgets('a taller viewport wakes pictures without needing a scroll', (
    tester,
  ) async {
    const tall = Size(412, 1250);
    final height = ValueNotifier(520.0);
    addTearDown(height.dispose);
    await _pump(
      tester,
      size: tall,
      body: ValueListenableBuilder(
        valueListenable: height,
        builder: (_, h, child) => SizedBox(height: h, child: child),
        child: const SettingsTab(),
      ),
    );
    Set<SettingsPlace> seen() => {
      for (final box in tester.widgetList<PlaceTileBox>(
        find.byType(PlaceTileBox),
      ))
        if (box.seen) box.place,
    };
    final before = seen();
    expect(before.length, lessThan(SettingsPlace.values.length));
    height.value = tall.height;
    await _settle(tester);
    final visible = {
      for (final box in tester.widgetList<PlaceTileBox>(
        find.byType(PlaceTileBox),
      ))
        if (tester.getRect(find.byWidget(box)).overlaps(Offset.zero & tall))
          box.place,
    };
    expect(visible.difference(before), isNotEmpty);
    expect(seen(), containsAll(visible));
    height.value = 520;
    await _settle(tester);
    expect(seen(), before);
  });

  testWidgets('tiles in view have their pictures after a search led away', (
    tester,
  ) async {
    await _pump(tester);
    List<SettingsPlace> resting() => [
      for (final box in find.byType(PlaceTileBox).evaluate())
        if (tester
            .getRect(find.byWidget(box.widget))
            .overlaps(Offset.zero & _phone))
          if (!(box.widget as PlaceTileBox).seen)
            (box.widget as PlaceTileBox).place,
    ];
    await tester.ensureVisible(_tile(SettingsPlace.about));
    await _settle(tester);
    expect(resting(), isEmpty);
    // The list jumps up to Playback while its page covers it.
    await _tap(tester, find.byType(SettingsSearchButton));
    await _searchFor(tester, 'gapless');
    await _tap(tester, find.text(_l10n.gaplessPlayback));
    await tester.binding.handlePopRoute();
    await _settle(tester);
    if (find.byType(TextField).evaluate().isNotEmpty) {
      await tester.binding.handlePopRoute();
      await _settle(tester);
    }
    final tile = tester.getRect(_tile(SettingsPlace.playback));
    expect(tile.overlaps(Offset.zero & _phone), isTrue);
    expect(resting(), isEmpty);
    expect(tester.takeException(), isNull);
  });

  for (final (name, size, computer) in [
    ('phone', _phone, false),
    ('tablet', _tablet, false),
    ('computer', _computer, true),
  ]) {
    testWidgets('the words of Appearance end before its picture on a $name', (
      tester,
    ) async {
      await _pump(tester, size: size, computer: computer, text: 1.35);
      final tile = tester.getRect(
        find.byWidgetPredicate(
          (widget) =>
              widget is PlaceTileBox &&
              widget.place == SettingsPlace.appearance,
        ),
      );
      final picture =
          tile.left + SmallApp.before(tile.size, computer: computer);
      for (final words in [
        _l10n.settingsAppearance,
        _l10n.settingsFactThemeSystem,
      ]) {
        final text = find.text(words);
        expect(tester.getRect(text).right, lessThan(picture), reason: words);
      }
    });
  }

  // The painter translates the outgoing picture before it draws its parts.
  // Check that position across handoffs, even when the drag has ended.
  double firstPictureShift(WidgetTester tester) {
    final picture = find.descendant(
      of: find.byType(SettingsPlacePage),
      matching: find.byWidgetPredicate(
        (widget) => widget is CustomPaint && widget.painter is PlaceTilePainter,
      ),
    );
    final canvas = TestRecordingCanvas();
    final painter = tester.widget<CustomPaint>(picture).painter!;
    painter.paint(canvas, tester.getSize(picture));
    final shift = canvas.invocations.firstWhere(
      (call) => call.invocation.memberName == #translate,
    );
    return shift.invocation.positionalArguments.first as double;
  }

  for (final direction in TextDirection.values) {
    testWidgets('the first picture movement can change part in $direction', (
      tester,
    ) async {
      await _pump(tester, direction: direction, still: false);
      await _open(tester, SettingsPlace.appearance);
      final picture = find.descendant(
        of: find.byType(SettingsPlacePage),
        matching: find.byType(PlaceTileBox),
      );
      final finger = await tester.startGesture(tester.getCenter(picture));
      final dx = direction == TextDirection.ltr ? -76.0 : 76.0;
      await finger.moveBy(Offset(dx, 0));
      await tester.pump();
      final shift = firstPictureShift(tester);
      await finger.up();
      await _settle(tester);
      expect(shift, closeTo(dx * .8, .001));
      final tabs = tester.widget<PlaceTabs>(find.byType(PlaceTabs));
      expect(tabs.selected, SettingsPart.text);
    });
  }

  testWidgets('a touch holds a returning picture before the next move', (
    tester,
  ) async {
    await _pump(tester, still: false);
    await _open(tester, SettingsPlace.appearance);
    final picture = find.descendant(
      of: find.byType(SettingsPlacePage),
      matching: find.byType(PlaceTileBox),
    );
    final centre = tester.getCenter(picture);
    final finger = await tester.startGesture(centre);
    await finger.moveBy(const Offset(-36, 0));
    await finger.moveBy(const Offset(-48, 0));
    await finger.cancel();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 24));
    final caught = firstPictureShift(tester);
    final next = await tester.startGesture(centre);
    await tester.pump(const Duration(milliseconds: 64));
    final held = firstPictureShift(tester);
    await next.up();
    await _settle(tester);
    expect(caught, lessThan(-20));
    expect(held, closeTo(caught, .001));
    expect(firstPictureShift(tester), 0);
    final tabs = tester.widget<PlaceTabs>(find.byType(PlaceTabs));
    expect(tabs.selected, SettingsPart.theme);
  });

  for (final release in [true, false]) {
    testWidgets('a picture swipe keeps its position on '
        '${release ? 'release' : 'catching the spring'}', (tester) async {
      await _pump(tester, still: false, tier: MaterialMotionTier.mid);
      await _open(tester, SettingsPlace.appearance);
      final picture = find.descendant(
        of: find.byType(SettingsPlacePage),
        matching: find.byType(PlaceTileBox),
      );
      final centre = tester.getCenter(picture);
      final finger = await tester.startGesture(centre);
      await finger.moveBy(const Offset(-40, 0));
      await tester.pump();
      await finger.moveBy(const Offset(-85, 0));
      await tester.pump(const Duration(milliseconds: 150));
      final held = firstPictureShift(tester);
      expect(held, lessThan(-60));
      if (release) {
        await finger.up();
        await tester.pump();
        expect(firstPictureShift(tester), closeTo(held, .001));
      } else {
        await finger.cancel();
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 16));
        final returning = firstPictureShift(tester);
        expect(returning, inExclusiveRange(held, -44));
        final next = await tester.startGesture(centre);
        await next.moveBy(const Offset(40, 0));
        await next.moveBy(const Offset(2, 0));
        await tester.pump();
        expect(
          firstPictureShift(tester),
          inExclusiveRange(returning, returning + 42),
        );
        await next.up();
      }
      await _settle(tester);
      expect(firstPictureShift(tester), 0);
      final tabs = tester.widget<PlaceTabs>(find.byType(PlaceTabs));
      expect(tabs.selected, release ? SettingsPart.text : SettingsPart.theme);
    });
  }

  testWidgets('Back during a tab change keeps the moving picture', (
    tester,
  ) async {
    await _pump(tester, still: false, tier: MaterialMotionTier.mid);
    await _open(tester, SettingsPlace.appearance);
    final route = tester
        .widget<SettingsPlacePage>(find.byType(SettingsPlacePage))
        .route;
    await tester.tap(_tab(SettingsPart.text));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 24));
    final shift = firstPictureShift(tester);
    expect(shift, lessThan(0));
    // Cross the old .98 cutoff both ways without advancing the tab clock.
    for (final open in [.979, .99]) {
      route.holdAt(open);
      await tester.pump();
      expect(firstPictureShift(tester), closeTo(shift, .001));
    }
    route.letGo(close: false);
    await _settle(tester);
    expect(
      tester.widget<PlaceTabs>(find.byType(PlaceTabs)).selected,
      SettingsPart.text,
    );
    expect(firstPictureShift(tester), 0);
  });

  for (final cancel in [true, false]) {
    testWidgets(
      'a picture swipe respects ${cancel ? 'cancellation' : 'a resize'}',
      (tester) async {
        await _pump(tester, still: false, tier: MaterialMotionTier.mid);
        await _open(tester, SettingsPlace.appearance);
        final picture = find.descendant(
          of: find.byType(SettingsPlacePage),
          matching: find.byType(PlaceTileBox),
        );
        final finger = await tester.startGesture(tester.getCenter(picture));
        await finger.moveBy(const Offset(-40, 0));
        await tester.pump();
        await finger.moveBy(const Offset(-85, 0));
        await tester.pump(const Duration(milliseconds: 150));
        if (cancel) {
          await finger.cancel();
        } else {
          tester.view.physicalSize = const Size(422, 915);
          await tester.pump();
          await finger.moveBy(const Offset(-1, 0));
          await tester.pump(const Duration(milliseconds: 150));
          await finger.up();
        }
        await _settle(tester);
        final tabs = tester.widget<PlaceTabs>(find.byType(PlaceTabs));
        expect(tabs.selected, cancel ? SettingsPart.theme : SettingsPart.text);
      },
    );
  }

  testWidgets('small finger steps always move a Settings card', (tester) async {
    await _pump(tester, still: false);
    await _open(tester, SettingsPlace.appearance);
    final route = tester
        .widget<SettingsPlacePage>(find.byType(SettingsPlacePage))
        .route;
    final finger = await tester.startGesture(const Offset(206, 525));
    await finger.moveBy(const Offset(0, 52));
    await tester.pump();
    final held = route.opening.value;
    final steps = <double>[];
    final edge = <double>[];
    // Half a logical pixel per sample, as on a slow pull at 120 Hz.
    for (var i = 1; i <= 32; i++) {
      final previous = route.opening.value;
      await finger.moveBy(const Offset(0, .5));
      await tester.pump(const Duration(microseconds: 8333));
      steps.add(previous - route.opening.value);
      final start = .12 + (i - 1) / 1000;
      edge.add(
        route.backSwipeValue(start) - route.backSwipeValue(start + .001),
      );
    }
    await finger.moveBy(const Offset(0, -16));
    await tester.pump();
    final returned = route.opening.value;
    await finger.cancel();
    await _settle(tester);

    expect(returned, closeTo(held, .000001));
    expect(route.opening.value, 1);
    for (final path in [steps, edge]) {
      final mean = path.reduce((a, b) => a + b) / path.length;
      expect(mean, greaterThan(0));
      expect(path, everyElement(closeTo(mean, mean * .15)));
    }
  });

  testWidgets('the first pull moves Settings and a second can catch it', (
    tester,
  ) async {
    await _pump(tester, still: false);
    await _open(tester, SettingsPlace.appearance);
    final route = tester
        .widget<SettingsPlacePage>(find.byType(SettingsPlacePage))
        .route;
    const point = Offset(206, 525);
    final first = await tester.startGesture(point);
    await first.moveBy(const Offset(0, 52));
    await tester.pump();
    final start = route.opening.value;
    await first.moveBy(const Offset(0, 110));
    await tester.pump();
    await first.cancel();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 32));
    final returning = route.opening.value;
    final next = await tester.startGesture(point);
    await next.moveBy(const Offset(0, 44));
    await tester.pump();
    final again = route.opening.value;
    await next.up();
    await _settle(tester);
    expect(start, inExclusiveRange(.5, 1));
    expect(returning, inExclusiveRange(.5, start));
    expect(again, inExclusiveRange(returning - .2, returning));
    expect(route.navigator!.userGestureInProgress, isFalse);
    expect(route.opening.value, 1);
  });

  testWidgets('a pull can reverse an opening Settings card', (tester) async {
    await _pump(tester, still: false);
    await tester.tap(_tile(SettingsPlace.appearance));
    await tester.pump();
    for (var i = 0; i < 9; i++) {
      await tester.pump(const Duration(milliseconds: 16));
    }
    final route = tester
        .widget<SettingsPlacePage>(find.byType(SettingsPlacePage))
        .route;
    final rising = route.opening.value;
    final finger = await tester.startGesture(const Offset(206, 525));
    await finger.moveBy(const Offset(0, 50));
    await tester.pump();
    final pulled = route.opening.value;
    await finger.moveBy(const Offset(0, 90));
    await tester.pump();
    await finger.up();
    await _settle(tester);
    expect(rising, inExclusiveRange(.2, .9));
    expect(pulled, inExclusiveRange(rising - .2, rising));
    expect(find.byType(SettingsPlacePage), findsNothing);
  });

  for (final action in ['release', 'cancel', 'rotate']) {
    testWidgets('a pull from the top of Settings can $action', (tester) async {
      await _pump(tester, still: false, tier: MaterialMotionTier.mid);
      await _open(tester, SettingsPlace.appearance);
      final route = tester
          .widget<SettingsPlacePage>(find.byType(SettingsPlacePage))
          .route;
      final navigator = route.navigator!;
      final finger = await tester.startGesture(const Offset(206, 525));
      await finger.moveBy(const Offset(0, 44));
      await tester.pump();
      await finger.moveBy(const Offset(0, 145));
      await tester.pump();
      expect(route.opening.value, lessThan(1));
      if (action == 'cancel') {
        await finger.cancel();
      } else {
        if (action == 'rotate') {
          tester.view.physicalSize = _tablet;
          await tester.pump();
        }
        await finger.up();
      }
      await _settle(tester);
      expect(navigator.userGestureInProgress, isFalse);
      if (action == 'release') {
        expect(find.byType(SettingsPlacePage), findsNothing);
      } else {
        expect(find.byType(SettingsPlacePage), findsOneWidget);
        expect(route.opening.value, 1);
      }
    });
  }

  testWidgets('a quick tab return brings the same rows back in place', (
    tester,
  ) async {
    await _pump(tester, still: false, tier: MaterialMotionTier.mid);
    await _open(tester, SettingsPlace.appearance);
    final rows = find.descendant(
      of: find.byType(SettingsPlacePage),
      matching: find.byType(SettingsRowEntrance),
    );
    final first = tester.element(rows.first);
    final fades = find.ancestor(
      of: rows.first,
      matching: find.byType(SliverFadeTransition),
    );
    double opacity() =>
        tester.widget<SliverFadeTransition>(fades.first).opacity.value;
    await tester.tap(_tab(SettingsPart.text));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 24));
    final partial = opacity();
    expect(partial, inExclusiveRange(0, 1));
    await tester.tap(_tab(SettingsPart.theme));
    await tester.pump();
    expect(opacity(), partial);
    await tester.pump(const Duration(milliseconds: 16));
    expect(opacity(), greaterThan(partial));
    await _settle(tester);
    expect(opacity(), 1);
    expect(tester.element(rows.first), same(first));
  });

  for (final (gap, limit) in const [(41665, .10), (50000, .14), (83333, .29)]) {
    testWidgets('a late frame during the rise of Appearance ($gap us)', (
      tester,
    ) async {
      tester.view.display.refreshRate = 120;
      addTearDown(tester.view.display.resetRefreshRate);
      await _pump(tester, still: false, tier: MaterialMotionTier.mid);
      await tester.tap(_tile(SettingsPlace.appearance));
      await tester.pump();
      await tester.pump();
      final route = tester
          .widget<SettingsPlacePage>(find.byType(SettingsPlacePage))
          .route;
      const frame = Duration(microseconds: 8333);
      for (var i = 0; i < 12; i++) {
        await tester.pump(frame);
      }
      final before = route.opening.value;
      expect(before, inExclusiveRange(.30, .6));
      await tester.pump(Duration(microseconds: gap));
      expect(route.opening.value - before, inExclusiveRange(.01, limit));
      // A direct drag remains exact even during the recovery.
      route.holdAt(.27);
      await tester.pump(frame);
      expect(route.opening.value, .27);
      route.letGo(close: false);
      await _settle(tester);
      expect(route.opening.value, 1);
    });
  }

  for (final size in [_phone, _tablet]) {
    testWidgets('opening a place hides its unseen Search control on $size', (
      tester,
    ) async {
      await _pump(
        tester,
        size: size,
        still: false,
        tier: MaterialMotionTier.mid,
      );
      await tester.tap(_tile(SettingsPlace.appearance));
      await tester.pump();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 32));
      final page = find.byType(SettingsPlacePage);
      final route = tester.widget<SettingsPlacePage>(page).route;
      expect(route.opening.value, inExclusiveRange(0, .46));
      final search = find.descendant(
        of: page,
        matching: find.byType(SettingsSearchButton),
      );
      expect(search, findsOneWidget);
      expect(search.hitTestable(), findsNothing);
      expect(_tab(SettingsPart.text).hitTestable(), findsNothing);
      await _settle(tester);
      expect(search.hitTestable(), findsOneWidget);
      expect(_tab(SettingsPart.text).hitTestable(), findsOneWidget);
    });
  }

  testWidgets('a held switch cannot change a fading settings part', (
    tester,
  ) async {
    final container = await _pump(
      tester,
      still: false,
      tier: MaterialMotionTier.mid,
    );
    await _open(tester, SettingsPlace.appearance);
    final option = find.text(_l10n.appearanceDynamicColor);
    bool setting() => container.read(themeProvider).useDynamicColor;
    final initial = setting();
    final held = await tester.startGesture(tester.getCenter(option));
    await tester.tap(_tab(SettingsPart.text));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 24));
    expect(option, findsOneWidget);
    await held.up();
    await tester.pump();
    expect(setting(), initial);
    await tester.tap(_tab(SettingsPart.theme));
    await _settle(tester);
    await tester.tap(option);
    await tester.pump();
    expect(setting(), !initial);
    await _settle(tester);
  });

  testWidgets('a fading part stops accepting taps until it returns', (
    tester,
  ) async {
    await _pump(tester, still: false, tier: MaterialMotionTier.mid);
    await _open(tester, SettingsPlace.appearance);
    final first = find
        .descendant(
          of: find.byType(SettingsPlacePage),
          matching: find.byType(SettingsRowEntrance),
        )
        .first;
    final row = tester.element(first);
    final label = find.semantics.byLabel(
      RegExp(RegExp.escape(_l10n.appearanceDynamicColor)),
    );
    expect(label, findsWidgets);
    expect(first.hitTestable(), findsOneWidget);
    await tester.tap(_tab(SettingsPart.text));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 24));
    expect(tester.element(first), same(row));
    expect(first.hitTestable(), findsNothing);
    expect(label, findsNothing);
    await tester.tap(_tab(SettingsPart.theme));
    await tester.pump();
    expect(first.hitTestable(), findsOneWidget);
    expect(label, findsWidgets);
    expect(tester.element(first), same(row));
    await _settle(tester);
  });

  testWidgets('the search buttons trade places without a double outline', (
    tester,
  ) async {
    await _pump(tester, still: false, tier: MaterialMotionTier.mid);
    final key = tester
        .widget<SettingsSearchButton>(find.byType(SettingsSearchButton))
        .key!;
    final fade = find.descendant(
      of: find.byType(AppSliverHeader),
      matching: find.ancestor(
        of: find.byKey(key),
        matching: find.byType(FadeTransition),
      ),
    );
    double opacity() => tester.widget<FadeTransition>(fade).opacity.value;
    expect(opacity(), 1);
    await tester.tap(_tile(SettingsPlace.appearance));
    await tester.pump();
    await tester.pump();
    final route = tester
        .widget<SettingsPlacePage>(find.byType(SettingsPlacePage))
        .route;
    route.holdAt(.65);
    await tester.pump();
    expect(find.byType(SettingsSearchButton), findsNWidgets(2));
    expect(opacity(), 0);
    route.holdAt(.25);
    await tester.pump();
    expect(opacity(), inExclusiveRange(0, 1));
    route.letGo(close: true);
    await _settle(tester);
    expect(opacity(), 1);
    expect(find.byKey(key).hitTestable(), findsOneWidget);
  });

  for (final (name, size, what) in [
    ('the card with the profile', _phone, find.byType(SettingsProfileCard)),
    ('the first tile', const Size(700, 1000), _tile(SettingsPlace.appearance)),
  ]) {
    testWidgets('the title leaves $name whole as it moves up', (tester) async {
      await _pump(
        tester,
        size: size,
        still: false,
        tier: MaterialMotionTier.mid,
      );
      final header = find.byType(AppSliverHeader);
      double ground() => tester.widget<AppSliverHeader>(header).ground.value;
      final edge = tester.getTopLeft(what).dy - 8;
      expect(ground(), 1);
      await tester.tap(_tile(SettingsPlace.playback));
      await tester.pump();
      await tester.pump();
      final route = tester
          .widget<SettingsPlacePage>(find.byType(SettingsPlacePage))
          .route;
      var under = 0;
      for (var opened = .5; opened > 0; opened -= .02) {
        route.holdAt(opened);
        await tester.pump();
        if (tester.getTopLeft(what).dy >= edge) continue;
        expect(ground(), 0, reason: '$opened open');
        under++;
      }
      expect(under, greaterThan(8));
      route.letGo(close: true);
      await _settle(tester);
      expect(ground(), 1);
    });
  }

  for (final (name, size) in [('phone', _phone), ('tablet', _tablet)]) {
    testWidgets('a scrolled place on a $name goes back without blurring the '
        'tiles', (tester) async {
      await _pump(tester, size: size, still: false, blur: true);
      await _open(tester, SettingsPlace.appearance);
      final page = find.byType(SettingsPlacePage);
      final list = find.descendant(
        of: page,
        matching: find.byType(CustomScrollView),
      );
      await tester.drag(list, const Offset(0, -400));
      await _settle(tester);
      bool frosts() => tester
          .renderObjectList(
            find.descendant(
              of: page,
              matching: find.byWidgetPredicate(
                (w) => w is LeafRenderObjectWidget,
              ),
            ),
          )
          .whereType<RenderTopBarFrost>()
          .any((frost) => frost.filtering);
      expect(frosts(), isTrue);
      final route = tester.widget<SettingsPlacePage>(page).route;
      for (final (opened, frosted) in [(.8, true), (.5, false), (.1, false)]) {
        route.holdAt(opened);
        await tester.pump();
        expect(frosts(), frosted, reason: '$opened open');
      }
      route.letGo(close: false);
      await _settle(tester);
      expect(frosts(), isTrue);
    });
  }

  testWidgets('the Appearance tabs clear the growing picture as they fade in', (
    tester,
  ) async {
    await _pump(tester, still: false, tier: MaterialMotionTier.mid);
    await tester.tap(_tile(SettingsPlace.appearance));
    await tester.pump();
    await tester.pump();
    final page = find.byType(SettingsPlacePage);
    final opening = tester.widget<SettingsPlacePage>(page).route.opening;
    final picture = find.descendant(
      of: page,
      matching: find.byType(PlaceTileBox),
    );
    final tabs = find.byType(PlaceTabs);
    var samples = 0;
    for (var i = 0; i < 90 && !opening.isCompleted; i++) {
      await tester.pump(const Duration(milliseconds: 8));
      if (opening.value < .55 || opening.value >= 1) continue;
      final gap = tester.getTopLeft(tabs).dy - tester.getBottomLeft(picture).dy;
      expect(gap, greaterThanOrEqualTo(0), reason: 'opening ${opening.value}');
      samples++;
    }
    expect(samples, greaterThan(4));
    await _settle(tester);
    expect(tester.getTopLeft(tabs).dy - tester.getBottomLeft(picture).dy, 10);
    expect(_tab(SettingsPart.text).hitTestable(), findsOneWidget);
  });

  testWidgets('the tab strip stays tappable when a visible tab is picked', (
    tester,
  ) async {
    await _pump(tester, still: false, tier: MaterialMotionTier.mid);
    await _open(tester, SettingsPlace.lyrics);
    final last = _tab(SettingsPart.sources);
    expect(last.hitTestable(), findsOneWidget);
    await tester.tap(_tab(SettingsPart.language));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 24));
    expect(last.hitTestable(), findsOneWidget);
    await tester.tap(last);
    await tester.pump();
    expect(
      tester.widget<PlaceTabs>(find.byType(PlaceTabs)).selected,
      SettingsPart.sources,
    );
    await _settle(tester);
  });

  testWidgets('a third tab keeps both moving pictures where they were', (
    tester,
  ) async {
    await _pump(
      tester,
      still: false,
      tier: MaterialMotionTier.mid,
      size: const Size(540, 915),
    );
    await _open(tester, SettingsPlace.lyrics);
    final picture = find.descendant(
      of: find.byType(SettingsPlacePage),
      matching: find.byWidgetPredicate(
        (widget) => widget is CustomPaint && widget.painter is PlaceTilePainter,
      ),
    );
    List<(double, Offset)> layers() {
      final canvas = TestRecordingCanvas();
      final painter = tester.widget<CustomPaint>(picture).painter!;
      painter.paint(canvas, tester.getSize(picture));
      final layers = <(double, Offset)>[];
      final calls = canvas.invocations;
      for (var i = 1; i < calls.length; i++) {
        final layer = calls[i - 1].invocation;
        final shift = calls[i].invocation;
        if (layer.memberName != #saveLayer || shift.memberName != #translate) {
          continue;
        }
        final alpha = (layer.positionalArguments.last as Paint).color.a;
        final args = shift.positionalArguments;
        layers.add((alpha, Offset(args.first as double, args.last as double)));
      }
      return layers;
    }

    await tester.tap(_tab(SettingsPart.language));
    await tester.pump();
    for (final next in [
      SettingsPart.sources,
      SettingsPart.language,
      SettingsPart.reading,
    ]) {
      await tester.pump(const Duration(milliseconds: 24));
      final before = layers();
      expect(before.length, greaterThanOrEqualTo(2));
      await tester.tap(_tab(next));
      await tester.pump();
      expect(tester.widget<PlaceTabs>(find.byType(PlaceTabs)).selected, next);
      expect(layers(), before, reason: 'No time passed on the tap');
      await tester.pump(const Duration(milliseconds: 16));
      expect(layers(), isNot(before));
    }
    await _settle(tester);
    final tile = tester.widget<PlaceTileBox>(
      find.ancestor(of: picture, matching: find.byType(PlaceTileBox)),
    );
    expect(tile.part, SettingsPart.reading);
  });

  testWidgets('changing players during a tab switch keeps Controls visible', (
    tester,
  ) async {
    final container = await _pump(
      tester,
      still: false,
      tier: MaterialMotionTier.mid,
    );
    await _open(tester, SettingsPlace.playback);
    await _tap(tester, _tab(SettingsPart.controls));
    await tester.tap(_tab(SettingsPart.upNext));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 20));
    // The outgoing controls can still change the player and remove Up Next.
    container.read(settingsProvider.notifier).setPlayerMode('external');
    await tester.pump();
    await _settle(tester);
    expect(_tab(SettingsPart.upNext), findsNothing);
    final fades = find.ancestor(
      of: find.text(_l10n.libraryBuiltInPreviewPlayer).first,
      matching: find.byType(SliverFadeTransition),
    );
    expect(fades, findsWidgets);
    for (final fade in tester.widgetList<SliverFadeTransition>(fades)) {
      expect(fade.opacity.value, 1);
    }
  });

  testWidgets('resizing during a tab switch reveals the new rows', (
    tester,
  ) async {
    await _pump(tester, still: false, tier: MaterialMotionTier.mid);
    await _open(tester, SettingsPlace.appearance);
    await tester.tap(_tab(SettingsPart.text));
    await tester.pump();
    // Rebuild beside the picture in the frame the old rows finish fading.
    tester.view.physicalSize = _tablet;
    await tester.pump(const Duration(milliseconds: 120));
    await _settle(tester);
    final tabs = tester.widget<PlaceTabs>(find.byType(PlaceTabs));
    expect(tabs.selected, SettingsPart.text);
    final rows = find.descendant(
      of: find.byType(SettingsPlacePage),
      matching: find.byType(SettingsRowEntrance),
    );
    expect(
      tester.widget<SettingsRowEntrance>(rows.first).entrance.isCompleted,
      isTrue,
    );
  });

  testWidgets('resizing keeps the active tab and its controls together', (
    tester,
  ) async {
    await _pump(tester, still: false, tier: MaterialMotionTier.mid);
    await _open(tester, SettingsPlace.appearance);
    expect(find.text(_l10n.appearanceDynamicColor), findsOneWidget);
    tester.view.physicalSize = _tablet;
    await _settle(tester);
    await _tap(tester, _tab(SettingsPart.text));
    expect(find.text(_l10n.appearanceCustomFont), findsOneWidget);
    tester.view.physicalSize = _phone;
    await _settle(tester);
    final tabs = tester.widget<PlaceTabs>(find.byType(PlaceTabs));
    expect(tabs.selected, SettingsPart.text);
    expect(find.text(_l10n.appearanceCustomFont), findsOneWidget);
    expect(find.text(_l10n.appearanceDynamicColor), findsNothing);
  });

  testWidgets('system back leaves a place, whichever part is open', (
    tester,
  ) async {
    await _pump(tester);
    await _open(tester, SettingsPlace.lyrics);
    await _tap(tester, _tab(SettingsPart.language));
    await tester.binding.handlePopRoute();
    await _settle(tester);
    expect(find.byType(SettingsPlacePage), findsNothing);
  });

  testWidgets('the round button turns day to night and back', (tester) async {
    final container = await _pump(tester);
    await _tap(tester, findByTooltip(_l10n.settingsUseDark));
    expect(container.read(themeProvider).themeMode, ThemeMode.dark);
    // It never opens the place it lies on.
    expect(find.byType(SettingsPlacePage), findsNothing);
  });

  testWidgets('a place opened early continues the arriving tile fade', (
    tester,
  ) async {
    await _pump(tester, still: false, settle: false);
    await tester.pump();
    const frame = Duration(milliseconds: 16);
    for (var i = 0; i < 3; i++) {
      await tester.pump(frame);
    }
    final tile = _tile(SettingsPlace.appearance);
    await tester.tap(tile);
    await tester.pump();
    await tester.pump();
    await tester.pump(frame);
    final picture = find.descendant(
      of: find.byType(SettingsPlacePage),
      matching: find.byType(PlaceTileBox),
    );
    double exposure() => tester
        .widget<Opacity>(
          find.ancestor(of: picture, matching: find.byType(Opacity)).first,
        )
        .opacity;
    final first = exposure();
    expect(first, inExclusiveRange(0, 1));
    await tester.pump(frame);
    expect(exposure(), greaterThan(first));
    await _settle(tester);
    expect(exposure(), 1);
  });

  for (final direction in TextDirection.values) {
    testWidgets('the theme button follows the closing cutout in $direction', (
      tester,
    ) async {
      await _pump(tester, still: false, direction: direction);
      final button = findByTooltip(_l10n.settingsUseDark);
      final before = tester.getRect(button);
      await tester.tap(_tile(SettingsPlace.appearance));
      await tester.pump();
      await tester.pump();
      const frame = Duration(milliseconds: 16);
      await tester.pump(frame);
      final first = tester.getRect(button);
      expect(first.width, inExclusiveRange(before.width * .8, before.width));
      await tester.pump(frame);
      final second = tester.getRect(button);
      expect(second.width, inExclusiveRange(0, first.width));
      expect(second.bottom, closeTo(before.bottom, .01));
      if (direction == TextDirection.rtl) {
        expect(second.left, closeTo(before.left, .01));
      } else {
        expect(second.right, closeTo(before.right, .01));
      }
      await _settle(tester);
      await pageBack(tester);
      await _settle(tester);
      expect(tester.getRect(button), rectMoreOrLessEquals(before));
    });
  }

  testWidgets('a wide page has every part of its place in one list', (
    tester,
  ) async {
    await _pump(tester, size: _tablet);
    await _open(tester, SettingsPlace.lyrics);
    final list = find.descendant(
      of: find.byType(SettingsPlacePage),
      matching: find.byType(CustomScrollView),
    );
    expect(list, findsOneWidget);
    expect(find.text(_l10n.lyricsKeepScreenOn), findsOneWidget);
    // The tabs lead to a part further down the same list.
    await _tap(tester, _tab(SettingsPart.sources));
    expect(find.text(_l10n.lyricsPreferBestTiming), findsOneWidget);
    expect(find.byType(SettingsPlacePage), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  for (final byHand in [false, true]) {
    final action = byHand ? 'respects a drag' : 'reaches the heading';
    testWidgets('Reduce Motion during a tab scroll $action', (tester) async {
      await _pump(
        tester,
        size: _tablet,
        still: false,
        tier: MaterialMotionTier.mid,
      );
      await _open(tester, SettingsPlace.lyrics);
      final list = find.descendant(
        of: find.byType(SettingsPlacePage),
        matching: find.byType(CustomScrollView),
      );
      final scroll = tester.widget<CustomScrollView>(list).controller!;
      final position = scroll.position;
      await tester.tap(_tab(SettingsPart.sources));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 32));
      expect(position.pixels, inExclusiveRange(0, position.maxScrollExtent));
      TestGesture? finger;
      if (byHand) {
        finger = await tester.startGesture(tester.getCenter(list));
        await finger.moveBy(const Offset(0, -32));
        await finger.moveBy(const Offset(0, -44));
        await tester.pump();
      }
      final before = position.pixels;
      tester.platformDispatcher.accessibilityFeaturesTestValue =
          const FakeAccessibilityFeatures(disableAnimations: true);
      await tester.pump();
      await tester.pump();
      if (finger != null) {
        expect(position.pixels, before);
        await finger.moveBy(const Offset(0, -32));
        await tester.pump();
        expect(position.pixels, greaterThan(before));
        await finger.up();
      } else {
        final arrived = position.pixels;
        expect(arrived, greaterThan(before));
        expect(position.isScrollingNotifier.value, isFalse);
        await tester.pump(const Duration(milliseconds: 100));
        expect(position.pixels, arrived);
        // Compare with a fresh jump to the same heading under Reduce Motion.
        await _tap(tester, _tab(SettingsPart.reading));
        await _tap(tester, _tab(SettingsPart.sources));
        expect(position.pixels, closeTo(arrived, .01));
      }
    });
  }

  testWidgets('a computer opens places by 1 to 9, one in the turn of another', (
    tester,
  ) async {
    await _pump(tester, size: _computer, computer: true);
    await tester.sendKeyEvent(LogicalKeyboardKey.digit6);
    await _settle(tester);
    expect(find.text(_l10n.lyricsKeepScreenOn), findsOneWidget);
    // Another number takes the turn of the open place.
    await tester.sendKeyEvent(LogicalKeyboardKey.digit1);
    await _settle(tester);
    expect(find.byType(SettingsPlacePage), findsOneWidget);
    expect(find.text(_l10n.appearanceDynamicColor), findsOneWidget);
    await tester.binding.handlePopRoute();
    await _settle(tester);
    expect(find.byType(SettingsPlacePage), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a phone keeps the number keys to itself', (tester) async {
    await _pump(tester);
    await tester.sendKeyEvent(LogicalKeyboardKey.digit3);
    await _settle(tester);
    expect(find.byType(SettingsPlacePage), findsNothing);
  });

  testWidgets('typing and a sliding keyboard leave the current results alone', (
    tester,
  ) async {
    await _pump(tester, still: false, tier: MaterialMotionTier.mid);
    await _tap(tester, find.byType(SettingsSearchButton));
    final list = find.ancestor(
      of: find.text(_l10n.settingsSearchMostChanged),
      matching: find.byType(CustomScrollView),
    );
    final before = tester.widget<CustomScrollView>(list);
    var changes = 0;
    for (final word in ['g', 'ga', 'gap', 'gapl', 'gaple', 'gapless']) {
      await tester.enterText(find.byType(TextField), word);
      tester.view.viewInsets = FakeViewPadding(bottom: word.length * 40.0);
      await tester.pump(const Duration(milliseconds: 16));
      if (before != tester.widget<CustomScrollView>(list)) changes++;
    }
    expect(changes, 0);
    await _settle(tester);
    expect(find.text(_l10n.gaplessPlayback), findsOneWidget);
    await _tap(tester, findByTooltip(_l10n.dialogClear));
    expect(find.text(_l10n.settingsSearchMostChanged), findsOneWidget);
  });

  testWidgets('reducing motion during search settles both directions', (
    tester,
  ) async {
    await _pump(tester, still: false);
    await tester.tap(find.byType(SettingsSearchButton));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 70));
    final route = ModalRoute.of(tester.element(find.byType(TextField)))!;
    expect(route.animation!.value, inExclusiveRange(0, 1));
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    await tester.pump();
    await tester.pump();
    expect(route.animation!.isCompleted, isTrue);
    await tester.binding.handlePopRoute();
    await tester.pump();
    await tester.pump();
    expect(find.byType(TextField), findsNothing);
  });

  testWidgets('a search shows the switch itself and leads to its part', (
    tester,
  ) async {
    final container = await _pump(tester);
    await _tap(tester, find.byType(SettingsSearchButton));
    expect(find.text(_l10n.settingsSearchMostChanged), findsOneWidget);
    // Sound has a part of the same name, which is said once.
    expect(find.text(SettingsPlace.sound.title(_l10n)), findsOneWidget);
    expect(find.textContaining('Sound · '), findsNothing);
    await _searchFor(tester, 'gapless');
    final row = find.ancestor(
      of: find.text(_l10n.gaplessPlayback),
      matching: find.byType(SettingsSwitchItem),
    );
    expect(row, findsOneWidget);

    final before = container.read(settingsProvider).gaplessPlayback;
    final toggle = find.descendant(of: row, matching: find.byType(Switch));
    // Apart from the words, the switch says its name itself.
    expect(tester.getSemantics(toggle).label, _l10n.gaplessPlayback);
    await _tap(tester, toggle);
    expect(container.read(settingsProvider).gaplessPlayback, !before);
    expect(find.byType(SettingsPlacePage), findsNothing);

    // The row's own words lead to it, marked.
    await _tap(tester, find.text(_l10n.gaplessPlayback));
    expect(find.byType(SettingsPlacePage), findsOneWidget);
    expect(find.text(_l10n.queueAutoMix), findsOneWidget);
    expect(container.read(settingsProvider).gaplessPlayback, !before);
    expect(
      find.byKey(ValueKey('settings-highlight:${_l10n.gaplessPlayback}')),
      findsOneWidget,
    );
  });

  testWidgets('a search says when nothing matches and closes with Back', (
    tester,
  ) async {
    await _pump(tester);
    await _tap(tester, find.byType(SettingsSearchButton));
    await _searchFor(tester, 'zzz');
    expect(find.text(_l10n.settingsSearchNoResults('zzz')), findsOneWidget);
    await tester.binding.handlePopRoute();
    await _settle(tester);
    expect(find.byType(TextField), findsNothing);
    expect(_tile(SettingsPlace.appearance), findsOneWidget);
  });

  testWidgets('the search command of the app opens the search of Settings', (
    tester,
  ) async {
    await _pump(tester, size: _computer, computer: true);
    expect(ShellNavigationService.openPageSearch(), isTrue);
    await _settle(tester);
    expect(find.byType(TextField), findsOneWidget);
  });

  testWidgets('a part past the edge has its tab in view when it opens', (
    tester,
  ) async {
    await _pump(tester, size: const Size(320, 700));
    await _tap(tester, find.byType(SettingsSearchButton));
    await _searchFor(tester, _l10n.lyricsPreferBestTiming);
    await _tap(
      tester,
      find.text('Lyrics · ${SettingsPart.sources.title(_l10n)}'),
    );
    final tab = tester.getRect(_tab(SettingsPart.sources));
    expect(tab.right, lessThanOrEqualTo(320));
    // Only the strip moved, not the page it sits on.
    final list = tester.state<ScrollableState>(
      find
          .descendant(
            of: find.byType(SettingsPlacePage),
            matching: find.byWidgetPredicate(
              (widget) => widget is Scrollable && widget.axis == Axis.vertical,
            ),
          )
          .first,
    );
    expect(list.position.pixels, 0);
  });

  testWidgets('an outside player leaves out what shapes the own one', (
    tester,
  ) async {
    const outside = AppSettings(playerMode: 'external');
    final container = await _pump(tester, settings: outside);
    expect(find.text(_l10n.libraryExternalPlayer), findsOneWidget);
    // Nothing of the sound can be set for another app.
    expect(_tile(SettingsPlace.sound), findsNothing);
    expect(_tile(SettingsPlace.lyrics), findsOneWidget);
    await _open(tester, SettingsPlace.playback);
    expect(_tab(SettingsPart.upNext), findsNothing);
    // The way back to the own player stays.
    await _tap(tester, find.text(_l10n.libraryBuiltInPreviewPlayer).first);
    expect(container.read(settingsProvider).usesBuiltInPlayer, isTrue);
    expect(tester.takeException(), isNull);
  });

  for (final computer in [false, true]) {
    test('every searched setting has a part (computer: $computer)', () {
      debugDesktopPlatformOverride = computer;
      addTearDown(() => debugDesktopPlatformOverride = null);
      final catalog = _catalog(computer: computer);
      final parts = settingsPartEntries(_l10n, catalog);
      final placed = {
        for (final entries in parts.values)
          for (final entry in entries) entry.title,
      };
      for (final entries in [
        catalog.appearance,
        catalog.playback,
        catalog.lyrics,
        catalog.library,
        catalog.spoken,
        catalog.download,
        catalog.extensions,
        catalog.files,
        catalog.metadata,
        catalog.cache,
        catalog.app,
        catalog.backup,
        catalog.about,
        catalog.logs,
      ]) {
        expect(placed, containsAll([for (final e in entries) e.title]));
      }
    });
  }

  testWidgets('rows with a control of their own are found on their pages', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    tester.view.physicalSize = const Size(412, 4000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    for (final (part, labels) in [
      (SettingsPart.theme, [_l10n.sectionTheme, _l10n.appearanceLanguage]),
      (
        SettingsPart.layout,
        [_l10n.appearanceInterfaceSize, _l10n.appearanceHistoryView],
      ),
      (
        SettingsPart.text,
        [_l10n.appearanceCustomFont, _l10n.appearanceAnimationSpeed],
      ),
      (SettingsPart.player, [_l10n.playerCoverSize, _l10n.playerCoverFade]),
      (SettingsPart.upNext, [_l10n.autoplayRandomness]),
      (SettingsPart.reading, [_l10n.lyricsTextSize]),
      (SettingsPart.sources, [_l10n.downloadAppleQqMultiPerson]),
      (SettingsPart.folders, [_l10n.librarySongTap]),
      (SettingsPart.general, [_l10n.optionsUpdateChannel]),
    ]) {
      final found = SettingsFoundRows();
      addTearDown(found.dispose);
      await tester.pumpWidget(
        ProviderScope(
          key: ValueKey(part),
          child: MaterialApp(
            theme: AppTheme.light(),
            localizationsDelegates: appLocalizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Scaffold(
              body: CustomScrollView(
                slivers: [
                  SettingsPartScope(
                    only: labels.toSet(),
                    found: found,
                    child: MornyeSettingsTheme(child: settingsPartSliver(part)),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
      await _settle(tester);
      for (final label in labels) {
        expect(found.contains(label), isTrue, reason: '${part.name}: $label');
      }
      // Nothing else of the page comes along.
      expect(find.byType(SettingsSectionHeader), findsNothing);
    }
  });

  testWidgets('a narrow phone with large text fits every place', (
    tester,
  ) async {
    await _pump(tester, size: const Size(320, 640), text: 1.6);
    expect(tester.takeException(), isNull);
    for (final place in [
      SettingsPlace.appearance,
      SettingsPlace.layout,
      SettingsPlace.lyrics,
      SettingsPlace.about,
    ]) {
      await _open(tester, place);
      for (final part in place.parts) {
        if (_tab(part).evaluate().isEmpty) continue;
        await tester.ensureVisible(_tab(part));
        await _tap(tester, _tab(part));
        expect(tester.takeException(), isNull, reason: part.name);
      }
      await pageBack(tester);
      await _settle(tester);
    }
  });

  testWidgets('a tile grows into the picture of its page', (tester) async {
    await _pump(tester, still: false);
    final from = tester.getRect(_tile(SettingsPlace.lyrics));
    await tester.tap(_tile(SettingsPlace.lyrics));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 60));
    final picture = find.descendant(
      of: find.byType(SettingsPlacePage),
      matching: find.byType(PlaceTileBox),
    );
    final growing = tester.getRect(picture);
    await _settle(tester);
    final open = tester.getRect(picture);
    expect(growing.width, inExclusiveRange(from.width, open.width));
    expect(open.width, greaterThan(from.width));
    expect(tester.takeException(), isNull);
  });

  for (final size in [_phone, const Size(1280, 800)]) {
    testWidgets('a field stays above the keyboard at ${size.width.round()}', (
      tester,
    ) async {
      final container = await _pump(tester, size: size);
      await container.read(themeProvider.notifier).setUseDynamicColor(false);
      await _open(tester, SettingsPlace.appearance);
      final own = find.byKey(const ValueKey('accent-own'));
      // Clear of the picture and the tabs, which stay over the rows.
      await Scrollable.ensureVisible(tester.element(own), alignment: .8);
      await tester.pump();
      await _tap(tester, own);
      final field = find.byType(EditableText);
      // At the lower edge, where a keyboard would cover it.
      await Scrollable.ensureVisible(tester.element(field), alignment: 1);
      await _settle(tester);
      const keyboard = 320.0;
      expect(tester.getRect(field).bottom, greaterThan(size.height - keyboard));

      await tester.tap(field);
      await tester.pump();
      final text = tester.widget<EditableText>(field).controller;
      expect(text.selection.textInside(text.text), text.text);
      for (final height in [80.0, 200.0, keyboard]) {
        tester.view.viewInsets = FakeViewPadding(bottom: height);
        await tester.pump(const Duration(milliseconds: 50));
      }
      await _settle(tester);
      expect(tester.getRect(field).bottom, lessThan(size.height - keyboard));
      expect(tester.takeException(), isNull);
    });
  }

  for (final size in [_phone, _tablet]) {
    testWidgets('Mornye keeps its own list at ${size.width.round()}', (
      tester,
    ) async {
      await _pump(tester, size: size, mornye: true);
      expect(find.byType(PlaceTileBox), findsNothing);
      expect(find.text(_l10n.libraryPlayback), findsWidgets);
      expect(find.byType(TextField), findsOneWidget);
    });
  }
}
